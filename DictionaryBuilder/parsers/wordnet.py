"""Parse Princeton WordNet data.* files into (word, relation_type, related_word).

Robust to header/comment lines and follows the classic WordNet pointer layout:
- synset head:  offset lex_filenum ss_type w_cnt w1 lex_id1 w2 lex_id2 ... p_cnt ...
- pointers:     4 tokens each: symbol target_offset target_pos source_target
Only single-word alphabetic lemmas are kept (matching LexiFlow's English word
dictionary). Antonym pointers (`!`) are resolved against the target synset's
lemmas with the target_pos recorded by the pointer (including `s` satellite
adjectives aliasing `a`), and emitted in both directions.
"""

from __future__ import annotations

import re
from pathlib import Path

_DATA_FILES = (
    ("data.noun", "n"),
    ("data.verb", "v"),
    ("data.adj", "a"),
    ("data.adv", "r"),
)

_WORD_RE = re.compile(r"^[a-z]+$")


def _clean_word(raw: str) -> str:
    return raw.lower()


def _parse_file(
    path: Path, pos: str, synsets: dict, lemmas_by_key: dict, pointers_by_key: dict
) -> None:
    with path.open("r", encoding="latin-1") as fh:
        for line in fh:
            head = line.partition(" | ")[0].strip()
            if not head:
                continue
            tokens = head.split()
            if len(tokens) < 5 or not tokens[0].isdigit():
                continue
            try:
                w_cnt = int(tokens[3], 16)
            except ValueError:
                continue
            offset = tokens[0]

            lemmas: list[str] = []
            idx = 4
            for _ in range(w_cnt):
                if idx + 1 >= len(tokens):
                    break
                lemma = _clean_word(tokens[idx])
                idx += 2
                if _WORD_RE.match(lemma):
                    lemmas.append(lemma)

            # Skip pointer parsing when the line is truncated.
            if idx >= len(tokens):
                continue
            try:
                p_cnt = int(tokens[idx], 16)
            except ValueError:
                continue
            idx += 1

            pointers: list[tuple[str, int]] = []
            for _ in range(p_cnt):
                if idx + 3 >= len(tokens):
                    break
                symbol = tokens[idx]
                target_offset = tokens[idx + 1]
                target_pos = tokens[idx + 2]
                idx += 4
                if symbol == "!" and target_offset.isdigit():
                    pointers.append((target_pos, target_offset))

            key = (pos, offset)
            unique = list(dict.fromkeys(lemmas))
            synsets[key] = unique
            lemmas_by_key[key] = unique
            pointers_by_key[key] = pointers

    # WordNet uses "s" for satellite adjectives; they live in data.adj and
    # must also be reachable when a pointer's target_pos is "s".
    if pos == "a":
        for (p, off), lemmas in list(synsets.items()):
            if p == "a":
                lemmas_by_key[("s", off)] = lemmas


def parse_wordnet(
    data_dir: Path, known_words: set[str], max_synonyms: int = 10, max_antonyms: int = 4
) -> list[tuple[str, str, str]]:
    synsets: dict[tuple[str, str], list[str]] = {}
    lemmas_by_key: dict[tuple[str, str], list[str]] = {}
    pointers_by_key: dict[tuple[str, str], list[tuple[str, int]]] = {}

    for filename, pos in _DATA_FILES:
        path = data_dir / filename
        if path.exists():
            _parse_file(path, pos, synsets, lemmas_by_key, pointers_by_key)

    relations: set[tuple[str, str, str]] = set()
    synonym_counts: dict[str, int] = {}

    for lemmas in synsets.values():
        present = [l for l in lemmas if l in known_words]
        if len(present) < 2:
            continue
        for a in present:
            for b in present:
                if a == b:
                    continue
                if synonym_counts.get(a, 0) >= max_synonyms:
                    break
                rel = (a, "synonym", b)
                if rel not in relations:
                    relations.add(rel)
                    synonym_counts[a] = synonym_counts.get(a, 0) + 1

    antonym_counts: dict[str, int] = {}
    for key, lemmas in synsets.items():
        present = [l for l in lemmas if l in known_words]
        if not present:
            continue
        for target_pos, target_offset in pointers_by_key.get(key, []):
            targets = lemmas_by_key.get((target_pos, target_offset))
            if not targets and target_pos == "s":
                targets = lemmas_by_key.get(("a", target_offset))
            if not targets:
                continue
            target_present = [
                l for l in targets if l in known_words and l not in present
            ]
            for a in present:
                for b in target_present:
                    if antonym_counts.get(a, 0) < max_antonyms:
                        rel = (a, "antonym", b)
                        if rel not in relations:
                            relations.add(rel)
                            antonym_counts[a] = antonym_counts.get(a, 0) + 1
                    if antonym_counts.get(b, 0) < max_antonyms:
                        rel = (b, "antonym", a)
                        if rel not in relations:
                            relations.add(rel)
                            antonym_counts[b] = antonym_counts.get(b, 0) + 1

    return sorted(relations)
