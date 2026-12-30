#!/usr/bin/env python3
"""Download Kaikki English Wiktionary JSONL.gz and extract examples/etymology for known headwords."""

from __future__ import annotations
import argparse, gzip, json, re, sqlite3, sys, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
URL = "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"
GZ = ROOT / "Tools/etl/.cache/kaikki/kaikki.org-dictionary-English.jsonl.gz"
OUT = ROOT / "Tools/etl/.cache/kaikki/kaikki_filtered.jsonl"
DB = ROOT / "Resources/dictionary.sqlite"


def ensure_download() -> None:
    GZ.parent.mkdir(parents=True, exist_ok=True)
    if GZ.exists() and GZ.stat().st_size > 500_000_000:
        return
    part = GZ.with_suffix(".gz.part")
    print(f"[download] {URL}", flush=True)
    req = urllib.request.Request(URL, headers={"User-Agent": "LexiFlow-ETL/2.0"})
    with urllib.request.urlopen(req, timeout=600) as resp, part.open("wb") as fh:
        total = int(resp.headers.get("Content-Length") or 0)
        done = 0
        last = time.time()
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            fh.write(chunk)
            done += len(chunk)
            if time.time() - last > 15:
                print(f"[download] {done / 1e6:.0f}/{total / 1e6:.0f} MB", flush=True)
                last = time.time()
    part.replace(GZ)
    print(f"[download] done {GZ.stat().st_size} bytes", flush=True)


def clean(s: str) -> str:
    s = re.sub(r"<[^>]+>", "", s)
    s = re.sub(r"\{\{[^}]*\}\}", "", s)
    s = re.sub(r"\[\[([^\]|]*\|)?([^\]]*)\]\]", r"\2", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s.strip('"').strip("'").strip()


def extract() -> int:
    ensure_download()
    conn = sqlite3.connect(str(DB))
    words = {
        r[0] for r in conn.execute("SELECT normalized_word FROM dictionary_entries")
    }
    conn.close()
    word_re = re.compile(r'^\{"word":\s*"((?:[^"\\]|\\.)*)"')
    OUT.parent.mkdir(parents=True, exist_ok=True)
    count = 0
    matched = 0
    ex_count = 0
    ety_count = 0
    posmap = {
        "noun": "n.",
        "verb": "v.",
        "adj": "adj.",
        "adv": "adv.",
        "pron": "pron.",
        "prep": "prep.",
        "conj": "conj.",
        "num": "num.",
        "intj": "interj.",
        "det": "det.",
        "particle": "part.",
        "phrase": "phr.",
        "proverb": "prov.",
    }
    with (
        gzip.open(GZ, "rt", encoding="utf-8", errors="ignore") as fh,
        OUT.open("w", encoding="utf-8") as out,
    ):
        for line in fh:
            count += 1
            if count % 250000 == 0:
                print(
                    f"[extract] lines={count} matched={matched} examples={ex_count} ety={ety_count}",
                    flush=True,
                )
            try:
                entry = json.loads(line)
            except Exception:
                continue
            if entry.get("lang_code") not in (None, "en"):
                continue
            word = entry.get("word") or ""
            norm = word.strip().lower()
            if not norm or norm not in words:
                continue
            matched += 1
            pos = entry.get("pos") or ""
            pos_short = posmap.get(pos, pos)
            examples = []
            seen = set()
            for sense in entry.get("senses") or []:
                for ex in sense.get("examples") or []:
                    text = (
                        (ex.get("text") or ex.get("example"))
                        if isinstance(ex, dict)
                        else str(ex)
                    )
                    if not text:
                        continue
                    text = clean(text)
                    if len(text) < 15 or len(text) > 220:
                        continue
                    if "{{" in text or "[[" in text or "http" in text:
                        continue
                    low = text.lower()
                    if norm not in low or low in seen:
                        continue
                    seen.add(low)
                    examples.append({"en": text, "pos": pos_short})
                    if len(examples) >= 4:
                        break
                if len(examples) >= 4:
                    break
            ety = clean(entry.get("etymology_text") or "")
            if examples or ety:
                out.write(
                    json.dumps(
                        {
                            "word": norm,
                            "pos": pos_short,
                            "etymology": ety or None,
                            "examples": examples,
                        },
                        ensure_ascii=False,
                    )
                    + "\n"
                )
                ex_count += len(examples)
                ety_count += 1 if ety else 0
    print(
        f"[extract] done lines={count} matched={matched} examples={ex_count} ety={ety_count} out={OUT}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(extract())
