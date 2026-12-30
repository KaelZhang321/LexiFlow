"""Parse CC-CEDICT (CC BY-SA 4.0) Chinese -> English entries for reverse lookup."""

from __future__ import annotations

import re
from pathlib import Path

from normalizers.word import normalize_word

LINE_RE = re.compile(r"^(\S+)\s+(\S+)\s+\[([^\]]+)\]\s+/(.+)/$")
_TONE_INDEX = {"a": 0, "o": 1, "e": 2, "i": 3, "u": 4, "ü": 5}
_TONE_MARKS = {
    "a": "āáǎà",
    "o": "ōóǒò",
    "e": "ēéěè",
    "i": "īíǐì",
    "u": "ūúǔù",
    "ü": "ǖǘǚǜ",
}


def pinyin_to_marks(raw: str) -> str:
    syllables: list[str] = []
    for token in raw.split():
        syl = token.strip().lower()
        if not syl:
            continue
        tone = 5
        if syl[-1].isdigit():
            tone = int(syl[-1])
            syl = syl[:-1]
        if tone in (1, 2, 3, 4):
            target = -1
            if "a" in syl:
                target = syl.index("a")
            elif "o" in syl:
                target = syl.index("o")
            elif "e" in syl:
                target = syl.index("e")
            elif "ui" in syl:
                target = syl.index("i")
            elif "iu" in syl:
                target = syl.index("u")
            elif "i" in syl:
                target = syl.index("i")
            elif "u" in syl:
                target = syl.index("u")
            elif "ü" in syl:
                target = syl.index("ü")
            if target >= 0:
                base = syl[target]
                if base in _TONE_MARKS:
                    syl = syl[:target] + _TONE_MARKS[base][tone - 1] + syl[target + 1 :]
        syllables.append(syl)
    return " ".join(syllables)


def parse_cedict(path: Path) -> list[tuple[str, str, str, str, str]]:
    """Return rows: (word, normalized_word, pinyin, definition_zh, definition_en)."""
    if not path or not path.exists():
        return []
    merged: dict[str, dict] = {}
    order: list[str] = []
    with path.open("r", encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            match = LINE_RE.match(line)
            if not match:
                continue
            traditional, simplified, numbered_pinyin, gloss_raw = match.groups()
            word = simplified.strip()
            norm = normalize_word(word)
            if not word or not norm:
                continue
            glosses = [g.strip() for g in gloss_raw.split("/") if g.strip()]
            if not glosses:
                continue
            gloss = "; ".join(glosses)
            if len(gloss) > 420:
                gloss = gloss[:420].rstrip() + "…"
            pinyin = pinyin_to_marks(numbered_pinyin)
            if norm not in merged:
                merged[norm] = {
                    "word": word,
                    "pinyin": pinyin,
                    "gloss": gloss,
                }
                order.append(norm)
            else:
                item = merged[norm]
                if not item["pinyin"] and pinyin:
                    item["pinyin"] = pinyin
                if gloss not in item["gloss"]:
                    item["gloss"] = (item["gloss"] + "; " + gloss)[:520]
    rows: list[tuple[str, str, str, str, str]] = []
    for norm in order:
        item = merged[norm]
        pinyin = item["pinyin"]
        definition_zh = f"拼音：{pinyin}" if pinyin else "中文词条"
        rows.append((item["word"], norm, pinyin, definition_zh, item["gloss"]))
    return rows
