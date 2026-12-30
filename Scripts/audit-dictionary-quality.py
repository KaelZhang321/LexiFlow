#!/usr/bin/env python3
"""
LexiFlow 词典黄金测试集（Golden Dataset）自动化准确性门禁。
验证核心高频词的释义准确性、音标合法性、搭配无已知脏数据、偏僻义项已清理。
"""
import re
import sqlite3
import sys
from pathlib import Path

GOLDEN_WORDS = {
    "emerge": ["出现", "浮现"],
    "genius": ["天才", "天赋"],
    "reputation": ["声誉", "名声"],
    "efficient": ["高效", "有效率"],
    "architecture": ["建筑", "架构"],
    "application": ["申请", "应用"],
    "pragmatic": ["务实", "实用"],
    "resilient": ["恢复", "韧性", "弹"],
    "abandon": ["放弃", "抛弃"],
    "curriculum": ["课程"],
}

FORBIDDEN_COLLOCATIONS = {
    "emerge hippie",
    "emerge african",
    "emerge lighting",
}

FORBIDDEN_RELATIONS = {
    ("application", "lotion"),
    ("application", "coating"),
}


def main() -> int:
    db = Path("Resources/dictionary.sqlite")
    if not db.is_file():
        print("SKIP: Resources/dictionary.sqlite not found")
        return 0

    conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    issues = []

    # 1. 黄金词释义与音标断言
    for word, expected_keywords in GOLDEN_WORDS.items():
        row = conn.execute(
            "SELECT id, phonetic_us, phonetic_uk FROM words WHERE normalized_word = ? AND language = 'en' LIMIT 1",
            (word,),
        ).fetchone()
        if not row:
            issues.append(f"缺失黄金词条: {word}")
            continue
        entry_id, ipa_us, ipa_uk = row
        if not (ipa_us or ipa_uk):
            issues.append(f"黄金词条缺少音标: {word}")
        if any("<" in (p or "") for p in (ipa_us, ipa_uk)):
            issues.append(f"黄金词条音标含非法 HTML: {word}")

        defs = conn.execute(
            "SELECT COALESCE(definition_zh, '') FROM definitions WHERE word_id = ?",
            (entry_id,),
        ).fetchall()
        merged_zh = " ".join(d[0] for d in defs)
        if not any(kw in merged_zh for kw in expected_keywords):
            issues.append(f"黄金词条释义不准确 ({word}): 未命中 {expected_keywords}")

    # 2. 伪搭配黑名单断言
    for bad in FORBIDDEN_COLLOCATIONS:
        cnt = conn.execute("SELECT COUNT(*) FROM collocations WHERE lower(phrase) = ?", (bad,)).fetchone()[0]
        if cnt > 0:
            issues.append(f"发现禁止的伪搭配: {bad}")

    # 3. 偏僻干扰关系断言
    for w, rel in FORBIDDEN_RELATIONS:
        cnt = conn.execute("""
            SELECT COUNT(*) FROM word_relations r
            JOIN words w ON w.id = r.entry_id
            WHERE w.normalized_word = ? AND lower(r.related_word) = ?
        """, (w, rel)).fetchone()[0]
        if cnt > 0:
            issues.append(f"发现未清理的偏僻干扰关系: {w} -> {rel}")

    conn.close()

    if issues:
        for item in issues:
            print(f"ERROR: {item}", file=sys.stderr)
        return 1

    print(f"词典黄金集质量审计通过：校验 {len(GOLDEN_WORDS)} 个核心词条、黑名单搭配与关系，0 异常。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
