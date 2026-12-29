"""Curated morpheme (prefix/root/suffix) data loader."""

from __future__ import annotations
import json
from pathlib import Path


def load_morphemes(path: Path) -> list[dict]:
    if not path.exists():
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        items = data.get("items", [])
        return items if isinstance(items, list) else []
    return []
