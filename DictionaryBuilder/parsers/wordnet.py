"""Parser for Princeton WordNet 3.1 ``data.*`` files.

Only synonyms/antonyms between words present in ``known_words`` are emitted, so
the resulting dictionary stays focused on the set of entries that LexiFlow ships.
"""

from __future__ import annotations

from pathlib import Path

_DATA_FILES = ("data.noun", "data.verb", "data.adj", "data.adv")
_POS_BY_FILE = {"data.noun": "n", "data.verb": "v", "data.adj": "a", "data.adv": "r"}


def _clean_word(raw: str) -> str:
    return raw.replace("_", " ").strip().lower()


def parse_wordnet(
    data_dir: Path, known_words: set[str], max_synonyms: int = 10
) -> list[tuple[str, str, str]]:
    """Return ``(word, relation_type, related_word)`` rows."""
    synsets: dict[tuple[str, str], list[str]] = {}
    offset_words: dict[str, list[str]] = {}
    antonym_ptrs: list[tuple[str, str, str, int, int]] = []

    for filename in _DATA_FILES:
        path = data_dir / filename
        if not path.exists():
            continue
        pos = _POS_BY_FILE[filename]
        for line in path.read_text(encoding="latin-1").splitlines():
            if not line or line.startswith(" "):
                continue
            head, _, _ = line.partition(" | ")
            tokens = head.split()
            if len(tokens) < 5:
                continue
            offset = tokens[0]
            try:
                w_cnt = int(tokens[3], 16)
            except ValueError:
                continue
            if len(tokens) < 4 + 2 * w_cnt + 1:
                continue
            words: list[str] = []
            for i in range(w_cnt):
                word = _clean_word(tokens[4 + 2 * i])
                if word and word not in words:
                    words.append(word)
            synsets[(pos, offset)] = words
            offset_words[offset] = words
            idx = 4 + 2 * w_cnt
            try:
                p_cnt = int(tokens[idx], 16)
            except ValueError:
                continue
            idx += 1
            for _ in range(p_cnt):
                if idx + 3 >= len(tokens):
                    break
                symbol = tokens[idx]
                target_offset = tokens[idx + 1]
                src_tgt = tokens[idx + 3]
                idx += 4
                if symbol != "!" or len(src_tgt) != 4:
                    continue
                try:
                    src_i = int(src_tgt[0:2], 16)
                    tgt_i = int(src_tgt[2:4], 16)
                except ValueError:
                    continue
                antonym_ptrs.append((pos, offset, target_offset, src_i, tgt_i))

    relations: set[tuple[str, str, str]] = set()
    for words in synsets.values():
        present = [w for w in words if w in known_words]
        if len(present) < 2:
            continue
        for word in present:
            for other in [w for w in present if w != word][:max_synonyms]:
                relations.add((word, "synonym", other))

    for pos, offset, target_offset, src_i, tgt_i in antonym_ptrs:
        src_words = synsets.get((pos, offset), [])
        tgt_words = offset_words.get(target_offset, [])
        if not src_words or not tgt_words:
            continue
        src_word = src_words[src_i] if src_i < len(src_words) else None
        tgt_word = tgt_words[tgt_i] if tgt_i < len(tgt_words) else None
        if (
            src_word
            and tgt_word
            and src_word in known_words
            and tgt_word in known_words
            and src_word != tgt_word
        ):
            relations.add((src_word, "antonym", tgt_word))

    return sorted(relations)
