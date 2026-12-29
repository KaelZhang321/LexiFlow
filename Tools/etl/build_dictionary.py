#!/usr/bin/env python3
"""Build LexiFlow's bundled mini dictionary from ECDICT (MIT).

Usage:
  python3 Tools/etl/build_dictionary.py --csv Tools/etl/.cache/ecdict.csv --out Resources/dictionary.sqlite
If --csv is missing, the official ECDICT CSV is downloaded into Tools/etl/.cache/.
"""

from __future__ import annotations

import argparse
import csv
import os
import sqlite3
import sys
import unicodedata
import urllib.request
from pathlib import Path

ECDICT_URL = "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv"
DEFAULT_CACHE = Path(__file__).resolve().parent / ".cache" / "ecdict.csv"
PLACEHOLDER = "\\n"

SCHEMA = """
PRAGMA application_id = 0x4C46584C;
PRAGMA user_version = 1;

CREATE TABLE dictionary_sources (
    id INTEGER PRIMARY KEY,
    pack_id TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    version TEXT NOT NULL,
    license TEXT NOT NULL,
    attribution TEXT NOT NULL,
    homepage TEXT,
    is_bundled INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE dictionary_entries (
    id INTEGER PRIMARY KEY,
    word TEXT NOT NULL,
    normalized_word TEXT NOT NULL,
    language TEXT NOT NULL DEFAULT 'en',
    phonetic_us TEXT,
    phonetic_uk TEXT,
    definition_zh TEXT,
    definition_en TEXT,
    exchange_raw TEXT,
    collins_level INTEGER,
    oxford_3000 INTEGER NOT NULL DEFAULT 0,
    bnc_rank INTEGER,
    frq_rank INTEGER,
    exam_tags TEXT,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id)
);

CREATE TABLE word_forms (
    inflected_word TEXT NOT NULL,
    normalized_inflected TEXT NOT NULL,
    lemma TEXT NOT NULL,
    normalized_lemma TEXT NOT NULL,
    form_type TEXT,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id),
    PRIMARY KEY (normalized_inflected, normalized_lemma, source_id)
);

CREATE TABLE word_relations (
    entry_id INTEGER NOT NULL REFERENCES dictionary_entries(id) ON DELETE CASCADE,
    relation_type TEXT NOT NULL,
    related_word TEXT NOT NULL,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id),
    PRIMARY KEY (entry_id, relation_type, related_word, source_id)
);

CREATE INDEX idx_entries_norm ON dictionary_entries(language, normalized_word);
CREATE INDEX idx_entries_bnc ON dictionary_entries(bnc_rank);
CREATE INDEX idx_forms_lemma ON word_forms(normalized_lemma);
"""


def normalize(word: str) -> str:
    return unicodedata.normalize("NFC", " ".join(word.strip().split())).lower()


def parse_int(value: str) -> int | None:
    value = (value or "").strip()
    if not value or value == "0":
        return None
    try:
        n = int(float(value))
        return n if n > 0 else None
    except ValueError:
        return None


def normalize_tags(raw: str) -> str:
    tokens = [
        t.strip().lower() for t in (raw or "").replace(",", " ").split() if t.strip()
    ]
    seen: list[str] = []
    for t in tokens:
        if t not in seen:
            seen.append(t)
    return ",".join(seen)


def clean_field(value: str) -> str | None:
    if not value:
        return None
    value = value.replace(PLACEHOLDER, "\n").strip()
    return value or None


def select_entry(row: dict[str, str]) -> bool:
    word = (row.get("word") or "").strip()
    if not word or len(word) > 64:
        return False
    if any(ch.isdigit() for ch in word):
        return False
    if (row.get("oxford") or "").strip() == "1":
        return True
    if (row.get("tag") or "").strip():
        return True
    bnc = parse_int(row.get("bnc", ""))
    frq = parse_int(row.get("frq", ""))
    if (bnc and bnc <= LIMIT_RANK) or (frq and frq <= LIMIT_RANK):
        return True
    if len(word) <= 3 and word.isalpha():
        return True
    if len(word) <= 2:
        return True
    return False


LIMIT_RANK = 30000

def build(csv_path: Path, out_path: Path, limit_rank: int, quiet: bool) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()
    conn = sqlite3.connect(out_path)
    conn.executescript(SCHEMA)
    conn.execute(
        "INSERT INTO dictionary_sources (id, pack_id, name, version, license, attribution, homepage, is_bundled) "
        "VALUES (1, 'ecdict-mini', 'ECDICT (精简)', '2026.01', 'MIT', "
        "'ECDICT — Copyright (c) skywind3000, licensed under the MIT License. https://github.com/skywind3000/ECDICT', "
        "'https://github.com/skywind3000/ECDICT', 1)"
    )
    seen: set[str] = set()
    entries = []
    forms = []
    total = 0
    with csv_path.open("r", encoding="utf-8", errors="replace", newline="") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            total += 1
            if not quiet and total % 100000 == 0:
                print(f"  scanned {total} rows, kept {len(entries)}", file=sys.stderr)
            if not select_entry(row):
                continue
            word = (row.get("word") or "").strip()
            norm = normalize(word)
            if not norm or norm in seen:
                continue
            seen.add(norm)
            tags = normalize_tags(row.get("tag", ""))
            exchange = (row.get("exchange") or "").strip() or None
            definition_zh = clean_field(row.get("translation", ""))
            definition_en = clean_field(row.get("definition", ""))
            if not definition_zh and not definition_en:
                continue
            phonetic = clean_field(row.get("phonetic", ""))
            collins = parse_int(row.get("collins", ""))
            oxford = 1 if (row.get("oxford") or "").strip() == "1" else 0
            bnc = parse_int(row.get("bnc", ""))
            frq = parse_int(row.get("frq", ""))
            entries.append(
                (
                    word,
                    norm,
                    "en",
                    phonetic,
                    None,
                    definition_zh,
                    definition_en,
                    exchange,
                    collins,
                    oxford,
                    bnc,
                    frq,
                    tags,
                    1,
                )
            )
            if exchange:
                for token in exchange.split("/"):
                    if ":" not in token:
                        continue
                    key, val = token.split(":", 1)
                    key, val = key.strip(), val.strip()
                    if not val:
                        continue
                    if key == "0":
                        inflected, lemma, ftype = word, val, "lemma"
                    elif key in {"p", "d", "i", "3", "r", "t", "s"}:
                        inflected, lemma, ftype = val, word, key
                    else:
                        continue
                    inf_norm = normalize(inflected)
                    lemma_norm = normalize(lemma)
                    if inf_norm and lemma_norm:
                        forms.append((inflected, inf_norm, lemma, lemma_norm, ftype, 1))
    conn.executemany(
        "INSERT INTO dictionary_entries (word, normalized_word, language, phonetic_us, phonetic_uk, "
        "definition_zh, definition_en, exchange_raw, collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id) "
        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        entries,
    )
    conn.executemany(
        "INSERT OR IGNORE INTO word_forms (inflected_word, normalized_inflected, lemma, normalized_lemma, form_type, source_id) "
        "VALUES (?,?,?,?,?,?)",
        forms,
    )
    conn.commit()
    conn.execute("ANALYZE")
    conn.execute("VACUUM")
    conn.close()
    size = out_path.stat().st_size
    print(
        f"entries={len(entries)} forms={len(forms)} scanned={total} size={size / 1024 / 1024:.2f}MB -> {out_path}"
    )


def ensure_csv(cache: Path) -> Path:
    if cache.exists() and cache.stat().st_size > 1_000_000:
        return cache
    cache.parent.mkdir(parents=True, exist_ok=True)
    print(f"downloading ECDICT CSV -> {cache}", file=sys.stderr)
    tmp = cache.with_suffix(".part")
    with urllib.request.urlopen(ECDICT_URL, timeout=120) as resp, tmp.open("wb") as out:
        total = 0
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            out.write(chunk)
            total += len(chunk)
    tmp.replace(cache)
    print(f"downloaded {total / 1024 / 1024:.1f}MB", file=sys.stderr)
    return cache


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--csv", type=Path, default=DEFAULT_CACHE)
    parser.add_argument("--out", type=Path, default=Path("Resources/dictionary.sqlite"))
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()
    csv_path = ensure_csv(args.csv)
    build(csv_path, args.out, LIMIT_RANK, args.quiet)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
