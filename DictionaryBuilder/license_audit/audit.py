"""License audit for dictionary sources.

Validates that every bundled source has complete attribution and compatible
commercial/redistribution flags before a dictionary build is published.
"""

from __future__ import annotations

import json
from pathlib import Path

REQUIRED_SOURCE_IDS = ("ecdict-mini", "tatoeba-cmn", "wordnet", "cmudict")


def audit_registry(registry_path: Path) -> tuple[dict, list[str]]:
    data = json.loads(registry_path.read_text(encoding="utf-8"))
    sources = data.get("sources", [])
    issues: list[str] = []
    by_id = {source.get("id"): source for source in sources}
    for source_id in REQUIRED_SOURCE_IDS:
        source = by_id.get(source_id)
        if source is None:
            issues.append(f"缺少必需数据源：{source_id}")
            continue
        for field in ("name", "url", "license", "attribution"):
            if not str(source.get(field) or "").strip():
                issues.append(f"{source_id} 缺少字段 {field}")
        if not source.get("commercial_use"):
            issues.append(f"{source_id} 标记为不可商用，但被设为随包分发")
        if not source.get("redistribution_allowed"):
            issues.append(f"{source_id} 标记为不可再分发，但被设为随包分发")
        if source.get("license") in ("", "Unknown", "NOASSERTION"):
            issues.append(f"{source_id} 许可不明确")
    for source in sources:
        if source.get("share_alike"):
            # CC BY-SA / GPL sources require explicit notice in THIRD_PARTY_NOTICES.
            if not str(source.get("notes") or "").strip():
                issues.append(
                    f"{source.get('id')} 为相同方式共享许可，但缺少 notes 说明"
                )
    summary = {
        "total_sources": len(sources),
        "bundled_sources": [s.get("id") for s in sources if s.get("bundled")],
        "planned_sources": [s.get("id") for s in sources if not s.get("bundled")],
        "issues": len(issues),
    }
    return summary, issues
