"""ECDICT parser: extracts entries, word forms and normalized definitions."""
from __future__ import annotations
import csv
import re
from pathlib import Path

from normalizers.word import clean_field, normalize_tags, normalize_word, parse_exchange, parse_int

POS_PREFIX_RE = re.compile(r"^([a-zA-Z]{1,5}\.)\s*(.*)$")


def _select_entry(row: dict, limit_rank: int) -> bool:
    word = (row.get("word") or "").strip()
    if not word or len(word) > 64 or any(ch.isdigit() for ch in word):
        return False
    if row.get("oxford") == "1" or (row.get("tag") or "").strip():
        return True
    bnc = parse_int(row.get("bnc"))
    frq = parse_int(row.get("frq"))
    if (bnc is not None and bnc <= limit_rank) or (frq is not None and frq <= limit_rank):
        return True
    return word.isalpha() and len(word) <= 3 or len(word) <= 2


def parse_definitions(translation: str | None, definition: str | None) -> list[tuple[str | None, str | None, str | None]]:
    """Split ECDICT translation/definition into (pos, zh, en) rows."""
    rows: list[tuple[str | None, str | None, str | None]] = []
    zh_lines = [line.strip() for line in (translation or "").replace("\\n", "\n").splitlines() if line.strip()]
    for line in zh_lines:
        match = POS_PREFIX_RE.match(line)
        if match:
            rows.append((match.group(1), match.group(2).strip(), None))
        else:
            rows.append((None, line, None))
    en_lines = [line.strip() for line in (definition or "").replace("\\n", "\n").splitlines() if line.strip()]
    for line in en_lines:
        rows.append((None, None, line))
    if not rows:
        rows.append((None, None, None))
    return rows


def parse_ecdict(csv_path: Path, limit_rank: int = 30000) -> dict:
    entries: list[tuple] = []
    forms: list[tuple] = []
    definitions: list[tuple[int, str | None, str | None, str | None, int]] = []
    seen: set[str] = set()
    scanned = 0
    with csv_path.open("r", encoding="utf-8", errors="replace", newline="") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            scanned += 1
            if not _select_entry(row, limit_rank):
                continue
            word = (row.get("word") or "").strip()
            norm = normalize_word(word)
            if not norm or norm in seen:
                continue
            seen.add(norm)
            tags = normalize_tags(row.get("tag"))
            exchange = (row.get("exchange") or "").strip() or None
            phonetic = clean_field(row.get("phonetic"))
            definition_zh = clean_field(row.get("translation"))
            definition_en = clean_field(row.get("definition"))
            collins = parse_int(row.get("collins"))
            oxford = 1 if row.get("oxford") == "1" else 0
            bnc = parse_int(row.get("bnc"))
            frq = parse_int(row.get("frq"))
            entries.append((word, norm, "en", phonetic, None, definition_zh, definition_en, exchange,
                            collins, oxford, bnc, frq, tags, 1))
            word_id = len(entries)  # 1-based id matching insertion order
            for order, (pos, zh, en) in enumerate(parse_definitions(definition_zh, definition_en), start=1):
                definitions.append((word_id, pos, zh, en, order))
            if exchange:
                for form_key, form_value, form_type in parse_exchange(exchange):
                    if form_key == "lemma":
                        inflected, lemma = word, form_value
                    else:
                        inflected, lemma = form_value, word
                    forms.append((inflected, normalize_word(inflected), lemma, normalize_word(lemma), form_type, 1))
    return {
        "entries": entries,
        "forms": forms,
        "definitions": definitions,
        "scanned": scanned,
    }
