"""Parse Open English WordNet (OEWN 2026) WN-LMF XML: definitions + synonym/antonym.

OEWN is CC BY 4.0. This parser streams the gzip XML (no full DOM in memory) and
returns only data relevant to the known English headwords in LexiFlow.
"""

from __future__ import annotations

import gzip
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path

from normalizers.word import normalize_word

_ALPHA_WORD = lambda w: bool(w) and w.isalpha()


def _tag(elem: ET.Element) -> str:
    return elem.tag.rsplit("}", 1)[-1]


def parse_oewn(path: Path, known_words: set[str]) -> dict:
    """Return {"relations": [(word, type, related)], "definitions": {norm: (pos, text)}}."""
    if not path or not path.exists():
        return {"relations": [], "definitions": {}}

    entry_lemma: dict[str, str] = {}
    entry_pos: dict[str, str] = {}
    sense_owner: dict[str, str] = {}
    sense_synset: dict[str, str] = {}
    word_senses: dict[str, list[tuple[str, str]]] = defaultdict(list)
    antonym_raw: list[tuple[str, str]] = []
    synset_members: dict[str, list[str]] = {}
    synset_def: dict[str, str] = {}
    synset_pos: dict[str, str] = {}

    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rb") as handle:
        for _event, elem in ET.iterparse(handle, events=("end",)):
            tag = _tag(elem)
            if tag == "LexicalEntry":
                entry_id = elem.get("id") or ""
                lemma = ""
                pos = ""
                for child in elem:
                    ctag = _tag(child)
                    if ctag == "Lemma":
                        lemma = child.get("writtenForm") or ""
                        pos = child.get("partOfSpeech") or ""
                    elif ctag == "Sense":
                        sid = child.get("id") or ""
                        synset_id = child.get("synset") or ""
                        if lemma:
                            norm_lemma = normalize_word(lemma)
                            sense_owner[sid] = norm_lemma
                            if norm_lemma in known_words:
                                entry_lemma[entry_id] = norm_lemma
                                entry_pos[entry_id] = pos
                                if synset_id:
                                    word_senses[norm_lemma].append((synset_id, pos))
                        if sid and synset_id:
                            sense_synset[sid] = synset_id
                        for sr in child:
                            if (
                                _tag(sr) == "SenseRelation"
                                and sr.get("relType") == "antonym"
                            ):
                                target = sr.get("target") or ""
                                if lemma and target:
                                    antonym_raw.append((normalize_word(lemma), target))
                elem.clear()
            elif tag == "Synset":
                sid = elem.get("id") or ""
                if sid:
                    synset_members[sid] = (elem.get("members") or "").split()
                    synset_pos[sid] = elem.get("partOfSpeech") or ""
                    for child in elem:
                        if _tag(child) == "Definition":
                            text = (child.text or "").strip()
                            if text and sid not in synset_def:
                                synset_def[sid] = text
                elem.clear()

    # Synonyms: all known single-word members of the same synset.
    synonyms_by_word: dict[str, set[str]] = defaultdict(set)
    for sid, members in synset_members.items():
        words: list[str] = []
        for eid in members:
            w = entry_lemma.get(eid)
            if w and w in known_words and _ALPHA_WORD(w) and w not in words:
                words.append(w)
        if len(words) < 2:
            continue
        for a in words[:10]:
            for b in words[:10]:
                if a != b:
                    synonyms_by_word[a].add(b)

    # Antonyms: resolve target sense -> target lemma, emit both directions.
    antonyms_by_word: dict[str, set[str]] = defaultdict(set)
    for source_word, target_sense in antonym_raw:
        if source_word not in known_words or not _ALPHA_WORD(source_word):
            continue
        target_word = sense_owner.get(target_sense)
        if (
            target_word
            and target_word in known_words
            and _ALPHA_WORD(target_word)
            and target_word != source_word
        ):
            antonyms_by_word[source_word].add(target_word)
            antonyms_by_word[target_word].add(source_word)

    relations: list[tuple[str, str, str]] = []
    for word in sorted(synonyms_by_word):
        for related in sorted(synonyms_by_word[word])[:12]:
            relations.append((word, "synonym", related))
    for word in sorted(antonyms_by_word):
        for related in sorted(antonyms_by_word[word])[:8]:
            relations.append((word, "antonym", related))

    # English definitions for words lacking an English gloss in ECDICT.
    definitions: dict[str, tuple[str, str]] = {}
    for word in sorted(word_senses):
        for synset_id, pos in word_senses[word]:
            text = synset_def.get(synset_id)
            if text:
                if len(text) > 240:
                    text = text[:240].rstrip() + "…"
                definitions[word] = (pos, text)
                break

    return {"relations": relations, "definitions": definitions}
