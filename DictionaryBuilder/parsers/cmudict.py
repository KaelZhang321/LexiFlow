"""CMU Pronouncing Dictionary parser (American English ARPAbet -> IPA)."""
from __future__ import annotations
import re
from pathlib import Path

from normalizers.word import arpabet_to_ipa, is_english_word, normalize_word, syllable_count

VARIANT_RE = re.compile(r"\(\d+\)$")


def parse_cmudict(path: Path) -> dict:
    """Return {word: {"arpabet": str, "ipa": str, "syllables": int}}."""
    result: dict[str, dict] = {}
    if not path.exists():
        return result
    with path.open("r", encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            line = raw.strip()
            if not line or line.startswith(";;;"):
                continue
            parts = line.split()
            if len(parts) < 2:
                continue
            word = normalize_word(VARIANT_RE.sub("", parts[0]))
            if not word or not is_english_word(word) or word in result:
                continue
            phonemes = [p for p in parts[1:] if not p.startswith("#")]
            if not phonemes:
                continue
            result[word] = {
                "arpabet": " ".join(phonemes),
                "ipa": arpabet_to_ipa(phonemes),
                "syllables": syllable_count(phonemes),
            }
    return result
