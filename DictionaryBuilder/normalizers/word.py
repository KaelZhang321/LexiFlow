"""词条、字段与发音规范化工具（纯函数，离线 ETL 使用）。"""

from __future__ import annotations

import re
import unicodedata
from typing import Optional

PLACEHOLDER = "\\n"
CJK_RE = re.compile(r"[\u4e00-\u9fff]")
ALPHA_WORD_RE = re.compile(r"^[a-zA-Z][a-zA-Z'\-\. ]*$")


def normalize_word(word: str) -> str:
    """NFC 归一、折叠空白、转小写，用于查询键。"""
    text = unicodedata.normalize("NFC", (word or "").strip())
    text = re.sub(r"\s+", " ", text)
    return text.lower()


def clean_field(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    text = value.replace(PLACEHOLDER, "\n").strip()
    return text or None


def parse_int(value: Optional[str]) -> Optional[int]:
    if value is None:
        return None
    value = str(value).strip()
    if not value:
        return None
    try:
        number = int(float(value))
    except ValueError:
        return None
    return number if number > 0 else None


def normalize_tags(value: Optional[str]) -> str:
    if not value:
        return ""
    parts = [p.strip().lower() for p in re.split(r"[,\s]+", value) if p.strip()]
    seen: list[str] = []
    for part in parts:
        if part not in seen:
            seen.append(part)
    return ",".join(seen)


def parse_exchange(exchange: Optional[str]) -> list[tuple[str, str, str]]:
    """解析 ECDICT exchange 字段。

    返回 [(form_key, form_value, form_type)]。
    - `0:lemma` 表示当前词条的原形是 lemma（form_type='lemma'）
    - p/d/i/3/r/t/s 表示当前词条的屈折/派生形式（form_type 为对应键）
    """
    if not exchange:
        return []
    result: list[tuple[str, str, str]] = []
    for part in exchange.split("/"):
        if ":" not in part:
            continue
        key, value = part.split(":", 1)
        key = key.strip()
        value = value.strip()
        if not value:
            continue
        if key == "0":
            for lemma in value.split(","):
                lemma = lemma.strip()
                if lemma:
                    result.append((lemma, "lemma", "lemma"))
        elif key in {"p", "d", "i", "3", "r", "t", "s"}:
            for form in value.split(","):
                form = form.strip()
                if form:
                    result.append((form, key, key))
    return result


# MARK: - ARPAbet → IPA

ARPABET_TO_IPA = {
    "AA": "ɑ",
    "AE": "æ",
    "AH": "ʌ",
    "AO": "ɔ",
    "AW": "aʊ",
    "AY": "aɪ",
    "B": "b",
    "CH": "tʃ",
    "D": "d",
    "DH": "ð",
    "EH": "ɛ",
    "ER": "ɝ",
    "EY": "eɪ",
    "F": "f",
    "G": "ɡ",
    "HH": "h",
    "IH": "ɪ",
    "IY": "i",
    "JH": "dʒ",
    "K": "k",
    "L": "l",
    "M": "m",
    "N": "n",
    "NG": "ŋ",
    "OW": "oʊ",
    "OY": "ɔɪ",
    "P": "p",
    "R": "ɹ",
    "S": "s",
    "SH": "ʃ",
    "T": "t",
    "TH": "θ",
    "UH": "ʊ",
    "UW": "u",
    "V": "v",
    "W": "w",
    "Y": "j",
    "Z": "z",
    "ZH": "ʒ",
}

STRESS_MARKS = {"1": "ˈ", "2": "ˌ"}


def arpabet_to_ipa(phonemes: list[str]) -> str:
    """把 CMUdict 的 ARPAbet 音素序列（可带 0/1/2 重音）转为简化 IPA。"""
    out: list[str] = []
    for token in phonemes:
        raw = token.strip().upper()
        if not raw:
            continue
        stress = ""
        if raw[-1] in {"0", "1", "2"}:
            stress = raw[-1]
            raw = raw[:-1]
        if raw not in ARPABET_TO_IPA:
            continue
        if stress in STRESS_MARKS:
            out.append(STRESS_MARKS[stress])
        out.append(ARPABET_TO_IPA[raw])
    return "".join(out)


def syllable_count(phonemes: list[str]) -> int:
    """以带重音数字的元音音素近似统计音节数。"""
    count = 0
    for token in phonemes:
        raw = token.strip().upper()
        if raw and raw[-1] in {"0", "1", "2"}:
            count += 1
    return count


def is_english_word(word: str) -> bool:
    return (
        bool(word)
        and len(word) <= 64
        and bool(ALPHA_WORD_RE.match(word))
        and not any(ch.isdigit() for ch in word)
    )


def has_cjk(text: str) -> bool:
    return bool(CJK_RE.search(text or ""))
