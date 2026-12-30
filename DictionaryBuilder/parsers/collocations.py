"""Derive POS-grouped bilingual collocations from local example sentence corpora.

The output feeds the `collocations` table:
(entry_word, phrase, frequency, source, pos_group, translation_zh).
Translations are composed from ECDICT headword glosses (with small common-word
overrides) so the Chinese side is a reference gloss rather than a full sentence.
"""

from __future__ import annotations

import re
from collections import Counter, defaultdict

TOKEN_RE = re.compile(r"[a-z]+(?:'[a-z]+)?")
POS_RE = re.compile(
    r"^(n|v|vt|vi|a|adj|ad|adv|prep|conj|pron|num|int|art|aux)\.\s*(.*)"
)

DET = {"a", "an", "the"}
POSS = {
    "someone's",
    "somebody's",
    "one's",
    "his",
    "her",
    "their",
    "its",
    "our",
    "my",
    "your",
    "whose",
}
PARTICLES = {"up", "out", "off", "down", "through", "over", "back", "away", "along"}
PREPS = {
    "for",
    "of",
    "in",
    "to",
    "with",
    "on",
    "at",
    "from",
    "by",
    "as",
    "about",
    "into",
    "under",
    "between",
    "against",
    "without",
    "after",
    "before",
    "among",
    "upon",
}
FUNCTION_WORDS = {
    "that",
    "this",
    "these",
    "those",
    "such",
    "no",
    "any",
    "every",
    "some",
    "all",
    "more",
    "most",
    "many",
    "few",
    "other",
    "another",
    "each",
    "both",
    "either",
    "neither",
}
ADV_STOP = {
    "not",
    "also",
    "just",
    "only",
    "too",
    "still",
    "even",
    "already",
    "always",
    "never",
    "often",
    "sometimes",
    "then",
    "now",
    "here",
    "there",
    "very",
    "really",
    "so",
    "quite",
}
SPECIAL_TRANSLATION = {
    "a": "",
    "an": "",
    "the": "",
    "someone's": "某人的",
    "somebody's": "某人的",
    "one's": "自己的",
    "his": "他的",
    "her": "她的",
    "their": "他们的",
    "its": "它的",
    "our": "我们的",
    "my": "我的",
    "your": "你的",
    "up": "起",
    "out": "出",
    "off": "掉",
    "down": "下",
    "through": "通过",
    "over": "过",
    "back": "回",
    "away": "离开",
    "along": "沿",
}
PREP_TRANSLATION = {
    "for": "为",
    "of": "的",
    "in": "于",
    "to": "于",
    "with": "与",
    "on": "于",
    "at": "于",
    "from": "自",
    "by": "通过",
    "as": "作为",
    "about": "关于",
    "into": "进入",
    "under": "在…下",
    "between": "在…之间",
    "against": "反对",
    "without": "没有",
    "after": "之后",
    "before": "之前",
    "among": "在…之中",
    "upon": "于",
}
GLOSS_OVERRIDES = {
    "make": "做",
    "have": "有",
    "take": "进行",
    "get": "获得",
    "give": "给予",
    "do": "做",
    "keep": "保持",
    "build": "建立",
    "acquire": "获得",
    "earn": "赢得",
    "damage": "损害",
    "establish": "建立",
    "develop": "培养",
    "maintain": "保持",
    "lose": "失去",
    "gain": "获得",
    "form": "形成",
    "improve": "改善",
    "increase": "增加",
    "reduce": "减少",
    "raise": "提高",
    "achieve": "取得",
    "create": "创造",
    "provide": "提供",
    "offer": "提供",
    "meet": "满足",
    "pay": "支付",
    "hold": "持有",
    "play": "起",
    "draw": "吸引",
    "attract": "吸引",
    "cause": "导致",
    "avoid": "避免",
    "prevent": "防止",
    "solve": "解决",
    "face": "面对",
    "accept": "接受",
    "support": "支持",
    "express": "表达",
    "show": "表现",
    "tell": "告诉",
    "ask": "询问",
    "seek": "寻求",
    "find": "找到",
    "share": "分享",
    "protect": "保护",
    "reputation": "声誉",
    "efficient": "高效的",
    "effective": "有效的",
    "accurate": "准确的",
    "way": "方式",
    "measurement": "测量",
    "decision": "决定",
    "ability": "能力",
    "aid": "帮助",
    "develop": "树立",
    "establish": "树立",
    "build": "树立",
}
GROUP_PRIORITY = {"V.": 0, "N.": 1, "Adj.": 2, "Adv.": 3, "Prep.": 4}
GROUP_CAP = 4
MAX_ROWS = 20000


def _build_word_maps(
    entries: list[tuple],
) -> tuple[dict[str, str], dict[str, str], dict[str, int]]:
    pos_map: dict[str, str] = {}
    gloss_map: dict[str, str] = {}
    rank_map: dict[str, int] = {}
    for entry in entries:
        if len(entry) < 14 or entry[2] != "en":
            continue
        norm = entry[1]
        zh = entry[5] or ""
        bnc = entry[10]
        frq = entry[11]
        candidates = [int(x) for x in (bnc, frq) if isinstance(x, int) and x > 0]
        if candidates:
            rank_map[norm] = min(candidates)
        if not zh:
            continue
        first = zh.splitlines()[0].strip()
        match = POS_RE.match(first)
        if not match:
            continue
        prefix, rest = match.group(1), match.group(2)
        if prefix in ("v", "vt", "vi", "aux"):
            pos_map[norm] = "V."
        elif prefix in ("a", "adj"):
            pos_map[norm] = "Adj."
        elif prefix in ("ad", "adv"):
            pos_map[norm] = "Adv."
        elif prefix == "n":
            pos_map[norm] = "N."
        elif prefix == "prep":
            pos_map[norm] = "Prep."
        pieces = [p.strip() for p in re.split(r"[,，;；、]", rest) if p.strip()]
        if pieces:
            gloss = re.sub(r"[（(].*?[)）]", "", pieces[0]).strip()
            gloss = re.sub(r"^(使|把)", "", gloss)
            if gloss:
                gloss_map[norm] = gloss[:10]
    return pos_map, gloss_map, rank_map


def _translate(
    tokens: list[str], group: str, gloss_map: dict[str, str], target: str
) -> str:
    target_gloss = GLOSS_OVERRIDES.get(target) or gloss_map.get(target, "")
    if group == "Prep.":
        prep = tokens[-1] if tokens else ""
        if prep in PREPS:
            return f"常与 {prep} 连用" + (f"（{target_gloss}）" if target_gloss else "")
        return ""
    parts: list[str] = []
    for token in tokens:
        if token in SPECIAL_TRANSLATION:
            value = SPECIAL_TRANSLATION[token]
            if value:
                parts.append(value)
            continue
        if token in PREP_TRANSLATION:
            parts.append(PREP_TRANSLATION[token])
            continue
        gloss = GLOSS_OVERRIDES.get(token) or gloss_map.get(token)
        if not gloss:
            return ""
        if gloss.endswith("地") and len(gloss) > 1:
            gloss = gloss[:-1]
        parts.append(gloss)
    return "".join(parts)


def build_collocations(
    entries: list[tuple],
    forms_rows: list[tuple],
    sentences: list[str],
    max_rows: int = MAX_ROWS,
) -> list[tuple[str, str, int, str, str, str]]:
    """Return [(entry_word, phrase, frequency, source, pos_group, translation_zh)]."""
    pos_map, gloss_map, rank_map = _build_word_maps(entries)
    known = set(pos_map)
    inflect_map: dict[str, str] = {}
    for row in forms_rows:
        if len(row) >= 4 and row[1] and row[3]:
            inflect_map.setdefault(row[1], row[3])

    def lemma(token: str) -> str:
        return inflect_map.get(token, token)

    # canonical key (without articles) -> Counter(display phrase -> count)
    patterns: dict[str, dict[tuple[str, str], Counter]] = defaultdict(
        lambda: defaultdict(Counter)
    )

    canonical_drop = DET | {"that", "this", "these", "those"}

    def add_pattern(target: str, group: str, tokens: list[str]) -> None:
        if len(tokens) < 2:
            return
        canonical = " ".join(
            tok for tok in tokens if tok not in canonical_drop
        ) or " ".join(tokens)
        display = " ".join(tokens)
        patterns[target][(group, canonical)][display] += 1

    seen_sentences: set[str] = set()
    for raw in sentences:
        sentence = raw.strip()
        if not sentence or sentence in seen_sentences or len(sentence) > 240:
            continue
        seen_sentences.add(sentence)
        tokens = TOKEN_RE.findall(sentence.lower().replace("’", "'"))
        if not tokens:
            continue
        lemmas = [lemma(t) for t in tokens]
        for i, target in enumerate(lemmas):
            group = pos_map.get(target)
            if not group:
                continue
            if group == "N.":
                # V. + [particle/article/possessive/adj] + target
                j = i - 1
                between: list[str] = []
                while j >= 0 and len(between) < 3:
                    tok = tokens[j]
                    lem = lemmas[j]
                    if (
                        tok in DET
                        or tok in POSS
                        or tok in PARTICLES
                        or pos_map.get(lem) == "Adj."
                    ):
                        between.insert(0, tok)
                        j -= 1
                        continue
                    break
                if j >= 0 and pos_map.get(lemmas[j]) == "V." and lemmas[j] != "be":
                    phrase_tokens = [lemmas[j]] + between + [target]
                    if 2 <= len(phrase_tokens) <= 5:
                        add_pattern(target, "V.", phrase_tokens)
                # Adj. + target
                if (
                    i > 0
                    and pos_map.get(lemmas[i - 1]) == "Adj."
                    and tokens[i - 1] not in FUNCTION_WORDS
                ):
                    add_pattern(target, "Adj.", [lemmas[i - 1], target])
                # target + prep
                if i + 1 < len(tokens) and tokens[i + 1] in PREPS:
                    add_pattern(target, "Prep.", [target, tokens[i + 1]])
            elif group == "V.":
                # V. + [article/adj] + object noun
                j = i + 1
                if j < len(tokens) and tokens[j] in DET:
                    j += 1
                if j < len(tokens) and pos_map.get(lemmas[j]) == "Adj.":
                    j += 1
                if (
                    j < len(tokens)
                    and pos_map.get(lemmas[j]) == "N."
                    and lemmas[j] != target
                    and lemmas[j] not in FUNCTION_WORDS
                ):
                    phrase_tokens = [target] + tokens[i + 1 : j + 1]
                    if len(phrase_tokens) <= 4:
                        add_pattern(target, "N.", phrase_tokens)
                if i + 1 < len(tokens) and (
                    tokens[i + 1] in PREPS or tokens[i + 1] in PARTICLES
                ):
                    add_pattern(target, "Prep.", [target, tokens[i + 1]])
                if (
                    i > 0
                    and pos_map.get(lemmas[i - 1]) == "Adv."
                    and tokens[i - 1] not in ADV_STOP
                ):
                    add_pattern(target, "Adv.", [lemmas[i - 1], target])
            elif group == "Adj.":
                if (
                    i > 0
                    and pos_map.get(lemmas[i - 1]) == "Adv."
                    and tokens[i - 1] not in ADV_STOP
                ):
                    add_pattern(target, "Adv.", [lemmas[i - 1], target])
                if (
                    i + 1 < len(tokens)
                    and pos_map.get(lemmas[i + 1]) == "N."
                    and lemmas[i + 1] not in FUNCTION_WORDS
                ):
                    add_pattern(target, "N.", [target, lemmas[i + 1]])
                if i + 1 < len(tokens) and tokens[i + 1] in PREPS:
                    add_pattern(target, "Prep.", [target, tokens[i + 1]])
            elif group == "Adv.":
                if i + 1 < len(tokens) and pos_map.get(lemmas[i + 1]) in ("V.", "Adj."):
                    add_pattern(target, "V.", [target, lemmas[i + 1]])

    ranked_targets = sorted(patterns.keys(), key=lambda w: (rank_map.get(w, 10**9), w))
    rows: list[tuple[str, str, int, str, str, str]] = []
    for target in ranked_targets:
        if len(rows) >= max_rows:
            break
        candidates: list[tuple[str, str, int, str]] = []
        top_word = rank_map.get(target, 10**9) <= 3000
        for (group, _canonical), variant_counter in patterns[target].items():
            total_count = sum(variant_counter.values())
            min_count = 1 if (group == "V." and top_word) else 2
            if total_count < min_count:
                continue
            phrase = max(
                variant_counter.items(),
                key=lambda kv: (
                    kv[1]
                    + (
                        0.5 if any(tok in ("a", "an") for tok in kv[0].split()) else 0.0
                    ),
                    -len(kv[0]),
                    kv[0],
                ),
            )[0]
            translation = _translate(phrase.split(), group, gloss_map, target)
            if not translation:
                continue
            candidates.append((group, phrase, total_count, translation))
        candidates.sort(
            key=lambda item: (
                GROUP_PRIORITY.get(item[0], 9),
                -item[2],
                rank_map.get(item[1].split()[0], 10**9),
                len(item[1]),
                item[1],
            )
        )
        for group, phrase, count, translation in candidates[:GROUP_CAP]:
            if len(rows) >= max_rows:
                break
            rows.append(
                (
                    target,
                    phrase,
                    int(count),
                    "lexiflow-collocations",
                    group,
                    translation,
                )
            )
    return rows
