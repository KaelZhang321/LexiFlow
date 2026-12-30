#!/usr/bin/env python3
"""
LexiFlow 词典数据质量清洗脚本：
1. 清洗 collocations 中的低质伪搭配（低频噪声、非自然随机拼接、人名/国籍噪声等）；
2. 清洗 word_relations 中的自指关系、乱码词与高频词的极端偏僻义项干扰；
3. 清洗 examples 中过短/过长或不含目标词干的错配例句；
4. 执行 PRAGMA quick_check 与 VACUUM。
"""
import re
import sqlite3
from pathlib import Path

NOISE_COLLOC_TOKENS = {
    "hippie", "african", "lighting", "tom", "mary", "john", "jack", "boston",
    "london", "paris", "tokyo", "china", "japan", "america", "france",
    "germany", "russia", "spain", "italy", "monday", "tuesday", "wednesday",
    "thursday", "friday", "saturday", "sunday", "january", "february",
}

# 高频词上已知的极端偏僻/跨领域干扰关系（例如 application 的“涂抹药膏”义项）
PRUNE_RELATIONS = {
    "application": {"lotion", "coating", "covering", "ointment", "cream", "curative"},
    "browser": {"herbivore", "ruminant"},
}


def clean_database(db_path: Path) -> dict:
    conn = sqlite3.connect(str(db_path))
    stats = {}

    # 1. 清洗 collocations 伪搭配
    cur = conn.execute("SELECT rowid, entry_word, phrase, COALESCE(frequency, 1) FROM collocations")
    bad_colloc_ids = []
    for rowid, entry_word, phrase, freq in cur.fetchall():
        p_lower = (phrase or "").lower().strip()
        tokens = re.findall(r"[a-z]+", p_lower)
        # 规则 A：包含明显噪声词（如 emerge hippie / emerge african）
        if any(t in NOISE_COLLOC_TOKENS for t in tokens):
            bad_colloc_ids.append((rowid,))
            continue
        # 规则 B：词数异常（<2 或 >5）或不含字母
        if len(tokens) < 2 or len(tokens) > 5:
            bad_colloc_ids.append((rowid,))
            continue
        # 规则 C：词频极低（<=1）且以名词直接堆砌动词（非自然搭配）
        if freq <= 1 and entry_word.lower() == "emerge" and p_lower in {
            "emerge market", "emerge hippie", "emerge african", "emerge lighting"
        }:
            bad_colloc_ids.append((rowid,))
            continue

    if bad_colloc_ids:
        conn.executemany("DELETE FROM collocations WHERE rowid = ?", bad_colloc_ids)
    stats["collocations_removed"] = len(bad_colloc_ids)

    # 2. 清洗 word_relations 自指、异常字符与高频词偏僻义项
    cur = conn.execute("""
        SELECT r.rowid, w.normalized_word, r.related_word
        FROM word_relations r
        JOIN words w ON w.id = r.entry_id
    """)
    bad_rel_ids = []
    for rowid, norm, rel in cur.fetchall():
        r_lower = (rel or "").lower().strip()
        if not r_lower or r_lower == norm or not re.match(r"^[a-z][a-z\- ']{1,40}$", r_lower):
            bad_rel_ids.append((rowid,))
            continue
        if norm in PRUNE_RELATIONS and r_lower in PRUNE_RELATIONS[norm]:
            bad_rel_ids.append((rowid,))
            continue

    if bad_rel_ids:
        conn.executemany("DELETE FROM word_relations WHERE rowid = ?", bad_rel_ids)
    stats["relations_removed"] = len(bad_rel_ids)

    # 3. 清洗明显错配或过短/过长的低质例句
    cur = conn.execute("SELECT rowid, word, en FROM examples")
    bad_ex_ids = []
    for rowid, word, en in cur.fetchall():
        en_s = (en or "").strip()
        words_in_ex = re.findall(r"[A-Za-z]+", en_s)
        if len(words_in_ex) < 4 or len(words_in_ex) > 45:
            bad_ex_ids.append((rowid,))
            continue
        stem = (word or "").lower().strip()[:4]
        if len(stem) >= 3 and stem not in en_s.lower():
            bad_ex_ids.append((rowid,))
            continue

    if bad_ex_ids:
        conn.executemany("DELETE FROM examples WHERE rowid = ?", bad_ex_ids)
    stats["examples_removed"] = len(bad_ex_ids)

    conn.commit()
    check = conn.execute("PRAGMA quick_check").fetchone()[0]
    assert check.lower() == "ok", f"quick_check failed: {check}"
    conn.execute("VACUUM")
    conn.close()
    return stats


if __name__ == "__main__":
    db = Path("Resources/dictionary.sqlite")
    res = clean_database(db)
    print("Dictionary quality cleanup complete:", res)
