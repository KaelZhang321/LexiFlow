"""Parse ipa-dict word -> IPA files (MIT licensed, en_US / en_UK)."""

from __future__ import annotations

from pathlib import Path

from normalizers.word import normalize_word


def parse_ipa_file(path: Path) -> dict[str, str]:
    """Return {normalized_word: first_ipa} from an ipa-dict tab-separated file."""
    result: dict[str, str] = {}
    if not path or not path.exists():
        return result
    with path.open("r", encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            parts = raw.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            word = normalize_word(parts[0])
            if not word:
                continue
            first = parts[1].split(",")[0].strip().strip("/").strip()
            if first and word not in result:
                result[word] = first
    return result
