"""Tatoeba English-Chinese sentence pair parser: examples + collocations."""
from __future__ import annotations
import re
from collections import defaultdict
from pathlib import Path

TOKEN_RE = re.compile(r"[a-z]+(?:'[a-z]+)?")
STOPWORDS = {
    "the", "a", "an", "this", "that", "these", "those", "it", "its", "is", "am", "are", "was", "were",
    "be", "been", "being", "to", "of", "and", "or", "but", "in", "on", "at", "for", "with", "from",
    "by", "as", "i", "you", "he", "she", "we", "they", "me", "him", "her", "us", "them", "my", "your",
    "his", "our", "their", "not", "no", "do", "does", "did", "have", "has", "had", "will", "would",
    "can", "could", "should", "may", "might", "there", "here", "so", "if", "then", "than", "very",
    "too", "just", "also", "more", "most", "some", "any", "all", "one", "two", "about", "up", "out",
    "what", "which", "who", "whom", "whose", "when", "where", "why", "how",
}
ALLOWED_PREPOSITIONS = {
    "in", "on", "at", "for", "with", "from", "by", "about", "of", "to", "into", "over", "under",
    "between", "through", "against", "without", "after", "before", "as", "up", "out",
}


def _base(token: str) -> str:
    if token.endswith("'s"):
        return token[:-2]
    return token


def parse_tatoeba(cmn_path: Path, known_words: set[str], max_examples: int = 3, max_collocations: int = 6) -> dict:
    """Return {"examples": [(word, en, zh, "tatoeba-cmn")], "collocations": [(word, phrase, freq)]}."""
    examples: dict[str, list[tuple[str, str]]] = defaultdict(list)
    collocation_counts: dict[str, dict[str, int]] = defaultdict(lambda: defaultdict(int))
    seen_examples: set[tuple[str, str]] = set()
    if not cmn_path.exists():
        return {"examples": [], "collocations": []}
    with cmn_path.open("r", encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            parts = raw.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            en, zh = parts[0].strip(), parts[1].strip()
            if not en or not zh or not (8 <= len(en) <= 170):
                continue
            low = en.lower().replace("’", "'")
            tokens = TOKEN_RE.findall(low)
            if len(tokens) < 2:
                continue
            for i, token in enumerate(tokens):
                base = _base(token)
                if base not in known_words:
                    continue
                if len(examples[base]) < max_examples and (base, en) not in seen_examples:
                    examples[base].append((en, zh))
                    seen_examples.add((base, en))
                for j in (i - 1, i + 1):
                    if j < 0 or j >= len(tokens):
                        continue
                    partner = tokens[j]
                    if (
                        (partner in STOPWORDS and partner not in ALLOWED_PREPOSITIONS)
                        or partner == token
                        or len(partner) < 2
                        or partner not in known_words
                    ):
                        continue
                    phrase = f"{partner} {base}" if j < i else f"{base} {partner}"
                    collocation_counts[base][phrase] += 1
    rows: list[tuple[str, str, str, str]] = []
    for word, items in examples.items():
        for en, zh in items:
            rows.append((word, en, zh, "tatoeba-cmn"))
    collocations: list[tuple[str, str, int]] = []
    for word, counts in collocation_counts.items():
        top = sorted(counts.items(), key=lambda kv: (-kv[1], len(kv[0]), kv[0]))[:max_collocations]
        for phrase, freq in top:
            collocations.append((word, phrase, freq))
    return {"examples": rows, "collocations": collocations}
