#!/usr/bin/env python3
"""Add bilingual example sentences (Tatoeba cmn-eng, CC BY 2.0) to dictionary.sqlite."""

import argparse
import re
import sqlite3
import urllib.request
import zipfile
from collections import defaultdict
from pathlib import Path

CACHE_DIR = Path(__file__).parent / ".cache"
ZIP_URL = "https://www.manythings.org/anki/cmn-eng.zip"
ZIP_PATH = CACHE_DIR / "cmn-eng.zip"
TXT_PATH = CACHE_DIR / "cmn-eng" / "cmn.txt"
ATTR = "Tatoeba 中英例句 — CC BY 2.0 (France), https://tatoeba.org (via manythings.org/anki)"


def ensure_corpus(quiet=False):
    if TXT_PATH.exists() and TXT_PATH.stat().st_size > 100_000:
        return
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    if not ZIP_PATH.exists() or ZIP_PATH.stat().st_size < 100_000:
        if not quiet:
            print("Downloading Tatoeba cmn-eng corpus...")
        req = urllib.request.Request(
            ZIP_URL, headers={"User-Agent": "LexiFlow-ETL/1.0"}
        )
        with urllib.request.urlopen(req, timeout=120) as resp:
            data = resp.read()
        ZIP_PATH.write_bytes(data)
    with zipfile.ZipFile(ZIP_PATH) as zf:
        zf.extractall(CACHE_DIR / "cmn-eng")


def tokenize(text):
    return {w.lower() for w in re.findall(r"[A-Za-z][A-Za-z'-]{1,30}", text)}


def add_examples(db_path, quiet=False):
    ensure_corpus(quiet)
    conn = sqlite3.connect(db_path)
    cur = conn.cursor()
    cur.executescript(
        """
        CREATE TABLE IF NOT EXISTS example_sentences (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entry_word TEXT NOT NULL,
            en TEXT NOT NULL,
            zh TEXT NOT NULL,
            source TEXT NOT NULL DEFAULT 'tatoeba-cmn'
        );
        CREATE INDEX IF NOT EXISTS idx_examples_word ON example_sentences(entry_word);
        """
    )
    cur.execute(
        "INSERT OR IGNORE INTO dictionary_sources(id, pack_id, name, version, license, attribution, homepage, is_bundled) VALUES (2, 'tatoeba-cmn', 'Tatoeba 中英例句', '2026.01', 'CC BY 2.0', ?, 'https://tatoeba.org', 1)",
        (ATTR,),
    )

    known = set()
    for (w,) in cur.execute("SELECT normalized_word FROM dictionary_entries"):
        known.add(w)
    for (w,) in cur.execute("SELECT normalized_lemma FROM word_forms"):
        known.add(w)

    examples = defaultdict(list)
    with open(TXT_PATH, "r", encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            en, zh = parts[0].strip(), parts[1].strip()
            if not en or not zh or len(en) > 170 or len(en) < 8:
                continue
            words = tokenize(en)
            for w in words:
                if w in known and len(examples[w]) < 3:
                    examples[w].append((w, en, zh, "tatoeba-cmn"))

    rows = [row for word_rows in examples.values() for row in word_rows]
    cur.execute("DELETE FROM example_sentences")
    cur.executemany(
        "INSERT INTO example_sentences(entry_word, en, zh, source) VALUES (?, ?, ?, ?)",
        rows,
    )
    conn.commit()
    cur.execute("ANALYZE")
    cur.execute("VACUUM")
    conn.close()
    if not quiet:
        print(
            f"examples={len(rows)} words={len(examples)} size={Path(db_path).stat().st_size / 1024 / 1024:.2f}MB"
        )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--out",
        default=str(
            Path(__file__).resolve().parents[2] / "Resources" / "dictionary.sqlite"
        ),
    )
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()
    add_examples(args.out, args.quiet)


if __name__ == "__main__":
    raise SystemExit(main())
