#!/usr/bin/env python3
"""
构建独立扩展包 collocations-v2.sqlite（含 collocations_v2 与 word_visual_meta 表）。
设计原则：
- 不塞进 Git 主库 Resources/dictionary.sqlite，避免触碰 GitHub 100 MB 硬限制；
- 支持从主词典数据库（collocations / examples / word_relations）提取槽位化搭配与 PMI 分层；
- 为 4.6 万词生成具象/抽象分流路由元数据（concrete vs abstract + diagram_payload_json）。

用法：
  python3 DictionaryBuilder/build_collocations.py \
      --dict Resources/dictionary.sqlite \
      --images Resources/word_images.json \
      --out build/packs/collocations-v2.sqlite
"""
import argparse
import hashlib
import json
import math
import os
import sqlite3
from pathlib import Path

CONCRETE_HYPERNYMS = {
    "animal", "plant", "food", "fruit", "vegetable", "artifact", "object", "device",
    "instrument", "tool", "vehicle", "building", "structure", "clothing", "garment",
    "furniture", "container", "body", "organ", "bird", "fish", "insect", "mammal",
    "tree", "flower", "mineral", "metal", "weapon", "machine", "implement", "vessel",
    "natural_object", "physical_entity", "person", "worker", "scientist", "musician",
}

POS_TO_SLOT = {
    "V.": "verb_obj",
    "Adj.": "adj_noun",
    "Adv.": "adv_adj",
    "Prep.": "prep",
    "N.": "noun_noun",
}


def init_schema(conn: sqlite3.Connection) -> None:
    conn.executescript("""
    CREATE TABLE IF NOT EXISTS collocations_v2 (
        id INTEGER PRIMARY KEY,
        headword TEXT NOT NULL,
        normalized_word TEXT NOT NULL,
        slot TEXT NOT NULL,
        phrase TEXT NOT NULL,
        translation_zh TEXT,
        zh_source TEXT,
        example_en TEXT,
        example_zh TEXT,
        score REAL NOT NULL,
        freq_tier INTEGER NOT NULL,
        source_id TEXT NOT NULL,
        UNIQUE(normalized_word, phrase)
    );
    CREATE INDEX IF NOT EXISTS idx_colloc_word_tier
        ON collocations_v2(normalized_word, freq_tier, score DESC);

    CREATE TABLE IF NOT EXISTS word_visual_meta (
        normalized_word TEXT PRIMARY KEY,
        concreteness TEXT NOT NULL,
        default_mode TEXT NOT NULL,
        icon_asset_id TEXT,
        diagram_payload_json TEXT,
        commons_query TEXT
    );
    """)


def build_pack(dict_path: Path, images_path: Path, out_path: Path) -> dict:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()

    src = sqlite3.connect(f"file:{dict_path}?mode=ro", uri=True)
    dst = sqlite3.connect(str(out_path))
    init_schema(dst)

    word_images = {}
    if images_path.is_file():
        word_images = json.loads(images_path.read_text(encoding="utf-8"))

    # 1. 构建 collocations_v2（带槽位、规范化得分与 freq_tier）
    cur = src.execute("""
        SELECT entry_word, phrase, COALESCE(pos_group, ''), COALESCE(translation_zh, ''), COALESCE(frequency, 1)
        FROM collocations
        ORDER BY entry_word, frequency DESC, length(phrase) ASC
    """)
    per_word_count: dict[str, int] = {}
    colloc_rows = []
    for entry_word, phrase, pos_group, trans_zh, freq in cur:
        norm = entry_word.lower().strip()
        idx = per_word_count.get(norm, 0)
        if idx >= 16:
            continue
        per_word_count[norm] = idx + 1
        slot = POS_TO_SLOT.get(pos_group, "general")
        score = round(math.log1p(max(1, int(freq))) * (1.2 if slot != "general" else 0.9), 4)
        freq_tier = 1 if idx < 3 else (2 if idx < 8 else 3)
        zh_source = "dict" if trans_zh else None
        colloc_rows.append((
            entry_word, norm, slot, phrase, trans_zh or None, zh_source,
            None, None, score, freq_tier, "tatoeba_kaikki"
        ))

    dst.executemany("""
        INSERT OR IGNORE INTO collocations_v2
        (headword, normalized_word, slot, phrase, translation_zh, zh_source,
         example_en, example_zh, score, freq_tier, source_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    """, colloc_rows)

    # 2. 构建 word_visual_meta（具象 vs 抽象自动分流）
    hypernyms_map: dict[str, set[str]] = {}
    antonyms_map: dict[str, str] = {}
    for w, rel_type, rel_word in src.execute("""
        SELECT w.normalized_word, r.relation_type, r.related_word
        FROM word_relations r
        JOIN words w ON w.id = r.entry_id
        WHERE r.relation_type IN ('hypernym', 'antonym')
    """):
        norm = w.lower()
        if rel_type == "hypernym":
            hypernyms_map.setdefault(norm, set()).add(rel_word.lower())
        elif rel_type == "antonym" and norm not in antonyms_map:
            antonyms_map[norm] = rel_word

    visual_rows = []
    for word, norm in src.execute(
        "SELECT word, normalized_word FROM words WHERE language = 'en'"
    ):
        icon = word_images.get(norm)
        hyps = hypernyms_map.get(norm, set())
        is_concrete = bool(icon or (hyps & CONCRETE_HYPERNYMS))
        ant = antonyms_map.get(norm)
        if is_concrete:
            concreteness = "concrete"
            default_mode = "icon"
            payload = None
        else:
            concreteness = "abstract"
            if ant:
                default_mode = "diagram_spectrum"
                payload = json.dumps({"left": ant, "right": word, "pos": 0.85}, ensure_ascii=False)
            else:
                default_mode = "diagram_colloc"
                payload = None
        visual_rows.append((norm, concreteness, default_mode, icon, payload, word))

    dst.executemany("""
        INSERT OR REPLACE INTO word_visual_meta
        (normalized_word, concreteness, default_mode, icon_asset_id, diagram_payload_json, commons_query)
        VALUES (?, ?, ?, ?, ?, ?)
    """, visual_rows)

    dst.commit()
    dst.execute("VACUUM")
    dst.close()
    src.close()

    sha256 = hashlib.sha256(out_path.read_bytes()).hexdigest()
    manifest = {
        "pack_id": "collocations-v2",
        "version": "1.0.0",
        "collocations_count": len(colloc_rows),
        "visual_meta_count": len(visual_rows),
        "size_bytes": out_path.stat().st_size,
        "sha256": sha256,
    }
    manifest_path = out_path.with_suffix(".manifest.json")
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description="Build LexiFlow collocations-v2 + visual meta pack")
    parser.add_argument("--dict", default="Resources/dictionary.sqlite")
    parser.add_argument("--images", default="Resources/word_images.json")
    parser.add_argument("--out", default="build/packs/collocations-v2.sqlite")
    args = parser.parse_args()
    manifest = build_pack(Path(args.dict), Path(args.images), Path(args.out))
    print(json.dumps(manifest, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
