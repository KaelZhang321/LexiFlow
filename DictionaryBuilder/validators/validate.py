"""Quality checks for the built dictionary database."""

from __future__ import annotations

import sqlite3

REQUIRED_TABLES = (
    "dictionary_sources",
    "dictionary_entries",
    "word_forms",
    "word_relations",
    "example_sentences",
    "collocations",
    "source_licenses",
    "words",
    "definitions",
    "pronunciations",
    "etymologies",
    "morphemes",
    "examples",
    "media_resources",
    "dictionary_fts",
)

THRESHOLDS = {
    "dictionary_entries": 30000,
    "definitions": 30000,
    "pronunciations": 30000,
    "morphemes": 100,
    "example_sentences": 5000,
    "source_licenses": 4,
}


def validate_database(
    conn: sqlite3.Connection,
) -> tuple[bool, list[str], dict[str, int]]:
    issues: list[str] = []
    counts: dict[str, int] = {}

    integrity = conn.execute("PRAGMA integrity_check").fetchone()
    if not integrity or integrity[0] != "ok":
        issues.append(
            f"integrity_check 失败：{integrity[0] if integrity else 'unknown'}"
        )

    existing = {
        row[0]
        for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type IN ('table','view')"
        )
    }
    for table in REQUIRED_TABLES:
        if table not in existing:
            issues.append(f"缺少表：{table}")

    for table in REQUIRED_TABLES:
        if table in existing:
            try:
                counts[table] = conn.execute(
                    f"SELECT COUNT(*) FROM {table}"
                ).fetchone()[0]
            except sqlite3.Error as exc:  # pragma: no cover - defensive
                issues.append(f"无法统计表 {table}：{exc}")

    for table, minimum in THRESHOLDS.items():
        actual = counts.get(table, 0)
        if actual < minimum:
            issues.append(f"{table} 数量不足：{actual} < {minimum}")

    if counts.get("dictionary_fts", 0) != counts.get("dictionary_entries", -1):
        issues.append("FTS5 索引条数与 dictionary_entries 不一致")

    # Empty / suspicious rows
    empty_words = conn.execute(
        "SELECT COUNT(*) FROM dictionary_entries WHERE word IS NULL OR TRIM(word) = ''"
    ).fetchone()[0]
    if empty_words:
        issues.append(f"存在 {empty_words} 条空词条")

    missing_pos = conn.execute(
        "SELECT COUNT(*) FROM dictionary_entries WHERE COALESCE(definition_zh, definition_en, '') = ''"
    ).fetchone()[0]
    if (
        missing_pos == counts.get("dictionary_entries", 0)
        and counts.get("dictionary_entries", 0) > 0
    ):
        issues.append("所有词条均缺少释义")

    # FTS smoke test
    if "dictionary_fts" in existing:
        try:
            hit = conn.execute(
                "SELECT COUNT(*) FROM dictionary_fts WHERE dictionary_fts MATCH 'efficient*'"
            ).fetchone()[0]
            if hit == 0:
                issues.append("FTS5 查询 'efficient*' 无结果")
        except sqlite3.Error as exc:
            issues.append(f"FTS5 查询失败：{exc}")

    # Every source license row must carry attribution and license.
    try:
        bad_licenses = conn.execute(
            "SELECT COUNT(*) FROM source_licenses WHERE TRIM(COALESCE(attribution,'')) = '' OR TRIM(COALESCE(license_name,'')) = ''"
        ).fetchone()[0]
        if bad_licenses:
            issues.append(f"{bad_licenses} 条 source_licenses 缺少许可或署名")
    except sqlite3.Error:
        pass

    return len(issues) == 0, issues, counts
