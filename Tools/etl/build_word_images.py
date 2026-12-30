#!/usr/bin/env python3
"""Build Resources/word_images.json from Unicode CLDR English annotations.

Maps English headwords to a single pictographic emoji. Exact keyword matches
take priority; simple plural / verb-form variants extend coverage to more words.
Only pictographic emojis are accepted (ASCII symbols and skin-tone modifiers are
excluded) to keep illustrations meaningful.
"""

from __future__ import annotations

import json
import re
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANNOTATIONS = ROOT / "Tools/etl/.cache/cldr/annotations.json"
DB = ROOT / "Resources/dictionary.sqlite"
OUT = ROOT / "Resources/word_images.json"

PICT_RANGES = ((0x1F000, 0x1FAFF), (0x2600, 0x27BF), (0x2300, 0x23FF))


def is_pictographic(emoji: str) -> bool:
    if not emoji or len(emoji) > 16:
        return False
    for ch in emoji:
        code = ord(ch)
        if 0x1F3FB <= code <= 0x1F3FF:  # skin tone modifiers
            return False
    return any(lo <= ord(ch) <= hi for ch in emoji for lo, hi in PICT_RANGES)


def word_variants(keyword: str) -> list[str]:
    """Simple plural / verb-form variants of an emoji keyword."""
    out: list[str] = []
    if keyword.endswith("ies") and len(keyword) > 4:
        out.append(keyword[:-3] + "y")
    if keyword.endswith("es") and len(keyword) > 3:
        out.append(keyword[:-2])
    if keyword.endswith("s") and len(keyword) > 2:
        out.append(keyword[:-1])
    if keyword.endswith("y") and len(keyword) > 2:
        out.append(keyword[:-1] + "ies")
        out.append(keyword[:-1] + "ied")
    out.append(keyword + "s")
    out.append(keyword + "es")
    if keyword.endswith("e"):
        out.append(keyword + "d")
        out.append(keyword[:-1] + "ing")
    else:
        out.append(keyword + "ed")
        out.append(keyword + "ing")
    return out


def main() -> int:
    data = json.loads(ANNOTATIONS.read_text(encoding="utf-8"))
    annotations = data.get("annotations", {}).get("annotations", {})
    conn = sqlite3.connect(str(DB))
    words = {
        row[0]
        for row in conn.execute(
            "SELECT normalized_word FROM dictionary_entries WHERE language='en'"
        )
    }
    conn.close()

    # candidates[word] = (score_tuple, emoji)
    candidates: dict[str, tuple[tuple[int, int, int, int], str]] = {}

    def consider(
        word: str, variant_penalty: int, idx: int, emoji: str, info: dict
    ) -> None:
        tts = " ".join(info.get("tts", [])).strip().lower()
        base = 0 if tts == word else 4
        score = (base + variant_penalty, idx, len(tts), len(emoji))
        current = candidates.get(word)
        if current is None or score < current[0]:
            candidates[word] = (score, emoji)

    for emoji in sorted(annotations):
        if not is_pictographic(emoji):
            continue
        info = annotations[emoji]
        keywords = info.get("default", [])
        for idx, keyword in enumerate(keywords):
            kw = keyword.strip().lower()
            if len(kw) < 2 or not re.fullmatch(r"[a-z]+", kw):
                continue
            if kw in words:
                consider(kw, 0, idx, emoji, info)
            for variant in word_variants(kw):
                if variant in words and variant not in words:
                    continue
                if variant in words:
                    consider(variant, 10, idx, emoji, info)

    mapping = {word: item[1] for word, item in sorted(candidates.items())}
    OUT.write_text(json.dumps(mapping, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"word_images: {len(mapping)} words -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
