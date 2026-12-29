#!/usr/bin/env python3
"""Build Resources/word_images.json from Unicode CLDR English annotations."""
import json
import re
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANNOTATIONS = ROOT / "Tools/etl/.cache/cldr/annotations.json"
DB = ROOT / "Resources/dictionary.sqlite"
OUT = ROOT / "Resources/word_images.json"

def main() -> int:
    data = json.loads(ANNOTATIONS.read_text(encoding="utf-8"))
    annotations = data.get("annotations", {}).get("annotations", {})
    conn = sqlite3.connect(str(DB))
    words = {row[0] for row in conn.execute("SELECT normalized_word FROM dictionary_entries")}
    conn.close()
    mapping = {}
    for emoji, info in annotations.items():
        if len(emoji) > 16:
            continue
        keywords = []
        for key in ("default",):
            keywords.extend(info.get(key, []))
        for keyword in keywords:
            kw = keyword.strip().lower()
            if len(kw) < 2 or not re.fullmatch(r"[a-z]+", kw):
                continue
            if kw in words and kw not in mapping:
                mapping[kw] = emoji
    OUT.write_text(json.dumps(dict(sorted(mapping.items())), ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"word_images: {len(mapping)} words -> {OUT}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
