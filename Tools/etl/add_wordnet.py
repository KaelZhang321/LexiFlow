#!/usr/bin/env python3
"""为 LexiFlow 词典库补充 WordNet 同反义词关系与 Tatoeba 语料搭配。"""

from __future__ import annotations

import argparse
import re
import sqlite3
import tarfile
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = Path(__file__).resolve().parent / ".cache"
WN_URL = "https://wordnetcode.princeton.edu/wn3.1.dict.tar.gz"
WN_TAR = CACHE / "wn3.1.dict.tar.gz"
WN_DIR = CACHE / "wn3.1.dict"
CMN_FILE = CACHE / "cmn-eng" / "cmn.txt"
DEFAULT_DB = ROOT / "Resources" / "dictionary.sqlite"

ALLOWED_PREPOSITIONS = {
    "in",
    "on",
    "at",
    "for",
    "with",
    "from",
    "by",
    "about",
    "of",
    "to",
    "into",
    "over",
    "under",
    "between",
    "through",
    "against",
    "without",
    "after",
    "before",
    "as",
    "up",
    "out",
    "off",
    "down",
    "around",
    "across",
}


STOPWORDS = {
    "the",
    "a",
    "an",
    "this",
    "that",
    "these",
    "those",
    "it",
    "its",
    "is",
    "was",
    "are",
    "were",
    "be",
    "been",
    "being",
    "am",
    "to",
    "of",
    "and",
    "or",
    "but",
    "in",
    "on",
    "at",
    "for",
    "with",
    "from",
    "by",
    "as",
    "not",
    "so",
    "do",
    "did",
    "does",
    "have",
    "has",
    "had",
    "will",
    "would",
    "can",
    "could",
    "should",
    "may",
    "might",
    "must",
    "i",
    "you",
    "he",
    "she",
    "we",
    "they",
    "my",
    "your",
    "his",
    "her",
    "our",
    "their",
    "me",
    "him",
    "us",
    "them",
    "there",
    "here",
    "what",
    "which",
    "who",
    "whom",
    "whose",
    "when",
    "where",
    "why",
    "how",
    "if",
    "than",
    "then",
    "too",
    "very",
    "just",
    "also",
    "about",
    "into",
    "over",
    "after",
    "before",
    "out",
    "up",
    "down",
    "off",
    "no",
    "yes",
    "all",
    "any",
    "some",
    "more",
    "most",
    "other",
    "such",
    "only",
    "own",
    "same",
    "each",
    "every",
    "both",
}


def ensure_wordnet() -> Path:
    if WN_DIR.exists() and (WN_DIR / "dict").exists():
        return WN_DIR / "dict"
    CACHE.mkdir(parents=True, exist_ok=True)
    if not WN_TAR.exists() or WN_TAR.stat().st_size < 1_000_000:
        print("下载 WordNet 3.1 ...")
        tmp = WN_TAR.with_suffix(".part")
        urllib.request.urlretrieve(WN_URL, tmp)
        tmp.replace(WN_TAR)
    with tarfile.open(WN_TAR, "r:gz") as tf:
        tf.extractall(WN_DIR)
    dict_dir = WN_DIR / "dict"
    if not dict_dir.exists():
        candidates = list(WN_DIR.rglob("data.noun"))
        if not candidates:
            raise SystemExit("WordNet 解压后未找到 data.noun")
        dict_dir = candidates[0].parent
    return dict_dir


def parse_wordnet(dict_dir: Path):
    offset_lemmas: dict[tuple[str, int], list[str]] = {}
    synsets: list[tuple[str, int, list[str], list[tuple[str, str, int]]]] = []
    for pos_key, filename in [
        ("n", "data.noun"),
        ("v", "data.verb"),
        ("a", "data.adj"),
        ("r", "data.adv"),
    ]:
        path = dict_dir / filename
        if not path.exists():
            continue
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if not line or line.startswith(" "):
                continue
            tokens = line.split()
            if len(tokens) < 6 or not tokens[0].isdigit():
                continue
            offset = int(tokens[0])
            pos = tokens[2]
            try:
                w_cnt = int(tokens[3], 16)
            except ValueError:
                continue
            idx = 4
            lemmas: list[str] = []
            for _ in range(w_cnt):
                if idx + 1 >= len(tokens):
                    break
                word = tokens[idx].lower()
                idx += 2
                if "_" in word or "-" in word:
                    continue
                if re.fullmatch(r"[a-z]+", word):
                    lemmas.append(word)
            if idx >= len(tokens):
                continue
            try:
                p_cnt = int(tokens[idx], 16)
            except ValueError:
                continue
            idx += 1
            pointers: list[tuple[str, str, int]] = []
            for _ in range(p_cnt):
                if idx + 3 >= len(tokens):
                    break
                symbol = tokens[idx]
                target_offset = tokens[idx + 1]
                target_pos = tokens[idx + 2]
                idx += 4
                if symbol == "!" and target_offset.isdigit():
                    pointers.append((symbol, target_pos, int(target_offset)))
            key = (pos, offset)
            offset_lemmas[key] = lemmas
            synsets.append((pos, offset, lemmas, pointers))
    # 卫星形容词（s）与 a 共用偏移表，补齐映射
    for pos, offset, lemmas, pointers in list(synsets):
        if pos == "a":
            offset_lemmas[("s", offset)] = lemmas
    return offset_lemmas, synsets


def add_wordnet(conn: sqlite3.Connection, dict_dir: Path) -> int:
    conn.execute(
        "INSERT OR IGNORE INTO dictionary_sources (id, pack_id, name, version, license, attribution, homepage, is_bundled) "
        "VALUES (3, 'wordnet', 'Princeton WordNet 3.1', '3.1', 'WordNet License', "
        "'Princeton WordNet 3.1 — Copyright © 2011 Princeton University. Licensed under the WordNet License. https://wordnet.princeton.edu/', "
        "'https://wordnet.princeton.edu/', 1)"
    )
    entry_rows = conn.execute(
        "SELECT id, normalized_word, word FROM dictionary_entries"
    ).fetchall()
    entry_id = {norm: (eid, word) for eid, norm, word in entry_rows}
    entry_set = set(entry_id.keys())

    offset_lemmas, synsets = parse_wordnet(dict_dir)
    synonym_counts: dict[str, int] = defaultdict(int)
    antonym_counts: dict[str, int] = defaultdict(int)
    inserts: set[tuple[int, str, str, int]] = set()

    def add_relation(lemma: str, rel: str, other: str, counter, cap: int):
        if lemma == other or lemma not in entry_id or other not in entry_id:
            return
        if counter[lemma] >= cap:
            return
        eid = entry_id[lemma][0]
        key = (eid, rel, other, 3)
        if key in inserts:
            return
        inserts.add(key)
        counter[lemma] += 1

    for pos, offset, lemmas, pointers in synsets:
        present = [l for l in dict.fromkeys(lemmas) if l in entry_set]
        if len(present) > 1:
            for a in present:
                for b in present:
                    if a != b:
                        add_relation(a, "synonym", b, synonym_counts, 8)
        for symbol, target_pos, target_offset in pointers:
            targets = offset_lemmas.get((target_pos, target_offset), [])
            target_present = [l for l in dict.fromkeys(targets) if l in entry_set]
            for a in present:
                for b in target_present:
                    add_relation(a, "antonym", b, antonym_counts, 4)
                    add_relation(b, "antonym", a, antonym_counts, 4)

    conn.executemany(
        "INSERT OR IGNORE INTO word_relations (entry_id, relation_type, related_word, source_id) VALUES (?, ?, ?, ?)",
        list(inserts),
    )
    return len(inserts)


def build_collocations(
    conn: sqlite3.Connection, examples: list[tuple[str, str]]
) -> int:
    conn.execute(
        "CREATE TABLE IF NOT EXISTS collocations ("
        "entry_word TEXT NOT NULL, phrase TEXT NOT NULL, frequency INTEGER NOT NULL DEFAULT 1, "
        "PRIMARY KEY (entry_word, phrase))"
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_collocations_word ON collocations(entry_word)"
    )
    conn.execute("DELETE FROM collocations")
    entries = {
        norm: word
        for norm, word in conn.execute(
            "SELECT normalized_word, word FROM dictionary_entries"
        )
    }
    word_set = set(entries.keys())
    counts: dict[str, Counter] = defaultdict(Counter)

    def norm_tokens(sentence: str) -> list[str]:
        low = sentence.lower().replace("’", "'")
        return re.findall(r"[a-z]+(?:'[a-z]+)?", low)

    for en, _zh in examples:
        tokens = norm_tokens(en)
        for i, tok in enumerate(tokens):
            base = tok
            if base.endswith("'s"):
                base = base[:-2]
            if base not in word_set:
                continue
            for j in (i - 1, i + 1):
                if not (0 <= j < len(tokens)):
                    continue
                partner = tokens[j]
                if (
                    (partner in STOPWORDS and partner not in ALLOWED_PREPOSITIONS)
                    or partner == tok
                    or len(partner) < 2
                    or partner not in word_set
                ):
                    continue
                if j < i:
                    phrase = f"{partner} {base}"
                else:
                    phrase = f"{base} {partner}"
                counts[base][phrase] += 1

    rows = []
    for word, counter in counts.items():
        for phrase, freq in counter.most_common(6):
            rows.append((word, phrase, freq))
    conn.executemany(
        "INSERT OR REPLACE INTO collocations (entry_word, phrase, frequency) VALUES (?, ?, ?)",
        rows,
    )
    return len(rows)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    args = parser.parse_args()
    if not args.db.exists():
        raise SystemExit(f"数据库不存在: {args.db}")
    dict_dir = ensure_wordnet()
    conn = sqlite3.connect(args.db)
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("DELETE FROM word_relations WHERE source_id = 3")
    rel_count = add_wordnet(conn, dict_dir)
    examples: list[tuple[str, str]] = []
    if CMN_FILE.exists():
        for line in CMN_FILE.read_text(encoding="utf-8", errors="replace").splitlines():
            parts = line.split("\t")
            if len(parts) >= 2 and parts[0].strip():
                examples.append((parts[0].strip(), parts[1].strip()))
    coll_count = build_collocations(conn, examples)
    conn.execute("ANALYZE")
    conn.commit()
    conn.execute("VACUUM")
    conn.close()
    print(f"wordnet relations: {rel_count}, collocations: {coll_count}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
