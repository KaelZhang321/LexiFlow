#!/usr/bin/env python3
"""LexiFlow offline dictionary builder.

Downloads / reuses cached open data sources, normalizes and merges them into a
single read-only SQLite dictionary database plus manifest, notices and license
audit metadata. This tool is a build-time pipeline only; it never ships inside
the macOS app bundle.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sqlite3
import sys
import tarfile
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path

BUILDER_DIR = Path(__file__).resolve().parent
if str(BUILDER_DIR) not in sys.path:
    sys.path.insert(0, str(BUILDER_DIR))

from license_audit.audit import audit_registry  # noqa: E402
from normalizers.word import normalize_word  # noqa: E402
from parsers.cmudict import parse_cmudict  # noqa: E402
from parsers.ecdict import parse_ecdict  # noqa: E402
from parsers.morphemes import load_morphemes  # noqa: E402
from parsers.tatoeba import parse_tatoeba  # noqa: E402
from parsers.wordnet import parse_wordnet  # noqa: E402
from validators.validate import validate_database  # noqa: E402

ROOT = BUILDER_DIR.parent
CACHE = BUILDER_DIR / ".cache"
REGISTRY_PATH = BUILDER_DIR / "sources" / "source_registry.json"
AFFIXES_PATH = BUILDER_DIR / "sources" / "morphemes" / "affixes.json"

ECDICT_URL = "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv"
TATOEBA_URL = "https://www.manythings.org/anki/cmn-eng.zip"
WORDNET_URL = "https://wordnetcode.princeton.edu/wn3.1.dict.tar.gz"
CMUDICT_URL = "https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict"
CMUDICT_LICENSE_URL = (
    "https://raw.githubusercontent.com/cmusphinx/cmudict/master/LICENSE"
)

BUILDER_VERSION = "2.0.0"
SCHEMA_VERSION = 2

LEGACY_SCHEMA = """
CREATE TABLE dictionary_sources (
    id INTEGER PRIMARY KEY,
    pack_id TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    version TEXT NOT NULL,
    license TEXT NOT NULL,
    attribution TEXT NOT NULL,
    homepage TEXT,
    is_bundled INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE dictionary_entries (
    id INTEGER PRIMARY KEY,
    word TEXT NOT NULL,
    normalized_word TEXT NOT NULL,
    language TEXT NOT NULL DEFAULT 'en',
    phonetic_us TEXT,
    phonetic_uk TEXT,
    definition_zh TEXT,
    definition_en TEXT,
    exchange_raw TEXT,
    collins_level INTEGER,
    oxford_3000 INTEGER NOT NULL DEFAULT 0,
    bnc_rank INTEGER,
    frq_rank INTEGER,
    exam_tags TEXT,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id)
);
CREATE INDEX idx_entries_norm ON dictionary_entries(language, normalized_word);
CREATE INDEX idx_entries_bnc ON dictionary_entries(bnc_rank);

CREATE TABLE word_forms (
    inflected_word TEXT NOT NULL,
    normalized_inflected TEXT NOT NULL,
    lemma TEXT NOT NULL,
    normalized_lemma TEXT NOT NULL,
    form_type TEXT,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id),
    PRIMARY KEY (normalized_inflected, normalized_lemma, source_id)
);
CREATE INDEX idx_forms_lemma ON word_forms(normalized_lemma);

CREATE TABLE word_relations (
    entry_id INTEGER NOT NULL,
    relation_type TEXT NOT NULL,
    related_word TEXT NOT NULL,
    source_id INTEGER NOT NULL REFERENCES dictionary_sources(id),
    PRIMARY KEY (entry_id, relation_type, related_word, source_id)
);

CREATE TABLE example_sentences (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    entry_word TEXT NOT NULL,
    en TEXT NOT NULL,
    zh TEXT NOT NULL,
    source TEXT NOT NULL DEFAULT 'tatoeba-cmn'
);
CREATE INDEX idx_examples_word ON example_sentences(entry_word);

CREATE TABLE collocations (
    entry_word TEXT NOT NULL,
    phrase TEXT NOT NULL,
    frequency INTEGER DEFAULT 1,
    source TEXT DEFAULT 'tatoeba-cmn',
    PRIMARY KEY (entry_word, phrase)
);
CREATE INDEX idx_collocations_word ON collocations(entry_word);
"""

MODEL_SCHEMA = """
CREATE TABLE source_licenses (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    source_id TEXT NOT NULL UNIQUE,
    source_name TEXT NOT NULL,
    source_url TEXT,
    license_name TEXT NOT NULL,
    attribution TEXT,
    share_alike INTEGER NOT NULL DEFAULT 0,
    commercial_use INTEGER NOT NULL DEFAULT 0,
    redistribution_allowed INTEGER NOT NULL DEFAULT 0,
    version TEXT,
    downloaded_at TEXT,
    notes TEXT
);

CREATE TABLE words (
    id INTEGER PRIMARY KEY,
    word TEXT NOT NULL,
    normalized_word TEXT NOT NULL,
    language TEXT NOT NULL DEFAULT 'en',
    phonetic_us TEXT,
    phonetic_uk TEXT,
    exchange_raw TEXT,
    collins_level INTEGER,
    oxford_3000 INTEGER NOT NULL DEFAULT 0,
    bnc_rank INTEGER,
    frq_rank INTEGER,
    exam_tags TEXT,
    source_id INTEGER NOT NULL
);
CREATE INDEX idx_words_norm ON words(language, normalized_word);

CREATE TABLE definitions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word_id INTEGER NOT NULL,
    word TEXT NOT NULL,
    pos TEXT,
    definition_zh TEXT,
    definition_en TEXT,
    definition_order INTEGER NOT NULL DEFAULT 0,
    source_id INTEGER NOT NULL DEFAULT 1
);
CREATE INDEX idx_definitions_word ON definitions(word);
CREATE INDEX idx_definitions_word_id ON definitions(word_id);

CREATE TABLE pronunciations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL,
    normalized_word TEXT NOT NULL,
    accent TEXT NOT NULL,               -- 'us' | 'uk' | 'generic'
    ipa TEXT,
    arpabet TEXT,
    syllables INTEGER,
    source_id INTEGER,
    source_name TEXT NOT NULL,
    is_human INTEGER NOT NULL DEFAULT 0,
    is_synthetic INTEGER NOT NULL DEFAULT 0,
    notes TEXT
);
CREATE INDEX idx_pronunciations_word ON pronunciations(normalized_word);

CREATE TABLE etymologies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL,
    normalized_word TEXT NOT NULL,
    etymology TEXT NOT NULL,
    source_name TEXT NOT NULL,
    source_id INTEGER,
    confidence TEXT NOT NULL DEFAULT 'medium'
);
CREATE UNIQUE INDEX idx_etymologies_word ON etymologies(normalized_word);

CREATE TABLE morphemes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    affix TEXT NOT NULL,
    type TEXT NOT NULL,                 -- prefix | suffix | root
    meaning TEXT NOT NULL,
    chinese TEXT,
    examples TEXT,
    source TEXT,
    confidence TEXT NOT NULL DEFAULT 'medium',
    notes TEXT
);
CREATE INDEX idx_morphemes_affix ON morphemes(affix);

CREATE TABLE examples (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL,
    en TEXT NOT NULL,
    zh TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL,
    license TEXT NOT NULL DEFAULT 'CC BY 2.0 FR',
    word_id INTEGER,
    lemma TEXT,
    pos TEXT,
    sense_id TEXT,
    category TEXT,
    source_id INTEGER,
    author TEXT,
    quality_score REAL NOT NULL DEFAULT 0.8,
    is_ai_generated INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER
);
CREATE INDEX idx_examples_v2_word ON examples(word);
CREATE UNIQUE INDEX idx_examples_word_en ON examples(word, en);

CREATE TABLE media_resources (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT,
    kind TEXT NOT NULL,                 -- video | audio | article
    title TEXT NOT NULL,
    provider TEXT NOT NULL,
    url TEXT NOT NULL,
    license TEXT,
    attribution TEXT,
    is_external INTEGER NOT NULL DEFAULT 1,
    notes TEXT
);
CREATE INDEX idx_media_word ON media_resources(word);

CREATE VIRTUAL TABLE dictionary_fts USING fts5(
    word,
    definition_zh,
    definition_en,
    content='dictionary_entries',
    content_rowid='id',
    tokenize='unicode61 remove_diacritics 2'
);
"""


# ---------------------------------------------------------------------------
# Acquisition helpers
# ---------------------------------------------------------------------------


def _download(
    url: str, target: Path, min_bytes: int = 1024, timeout: int = 180
) -> Path:
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and target.stat().st_size >= min_bytes:
        return target
    part = target.with_suffix(target.suffix + ".part")
    print(f"[download] {url} -> {target}")
    req = urllib.request.Request(
        url, headers={"User-Agent": "LexiFlow-DictionaryBuilder/2.0"}
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp, part.open("wb") as out:
        shutil.copyfileobj(resp, out)
    part.replace(target)
    return target


def _existing(*candidates: Path) -> Path | None:
    for path in candidates:
        if path.exists() and path.stat().st_size > 0:
            return path
    return None


def ensure_ecdict() -> Path:
    cached = _existing(ROOT / "Tools/etl/.cache/ecdict.csv", CACHE / "ecdict.csv")
    if cached:
        return cached
    return _download(ECDICT_URL, CACHE / "ecdict.csv", min_bytes=1_000_000)


def ensure_tatoeba() -> Path:
    full = _existing(
        ROOT / "Tools/etl/.cache/tatoeba_full/cmn.txt",
        CACHE / "tatoeba_full/cmn.txt",
    )
    if full:
        return full
    cached = _existing(
        ROOT / "Tools/etl/.cache/cmn-eng/cmn.txt",
        CACHE / "cmn-eng/cmn.txt",
    )
    if cached:
        return cached
    zip_path = _download(TATOEBA_URL, CACHE / "cmn-eng.zip", min_bytes=100_000)
    out_dir = CACHE / "cmn-eng"
    out_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path) as zf:
        for member in zf.namelist():
            name = Path(member).name
            if name.endswith(".txt") or name == "cmn.txt":
                with zf.open(member) as src, (out_dir / "cmn.txt").open("wb") as dst:
                    shutil.copyfileobj(src, dst)
                break
    return out_dir / "cmn.txt"


def ensure_wordnet() -> Path:
    cached = _existing(
        ROOT / "Tools/etl/.cache/wn3.1.dict/dict",
        CACHE / "wn3.1.dict/dict",
    )
    if cached:
        return cached
    archive = _download(WORDNET_URL, CACHE / "wn3.1.dict.tar.gz", min_bytes=1_000_000)
    with tarfile.open(archive, "r:gz") as tf:
        tf.extractall(CACHE)
    return CACHE / "wn3.1.dict/dict"


def ensure_cmudict() -> Path:
    cached = _existing(CACHE / "cmudict.dict", ROOT / "Tools/etl/.cache/cmudict.dict")
    if cached:
        return cached
    return _download(CMUDICT_URL, CACHE / "cmudict.dict", min_bytes=500_000)


def ensure_cmudict_license() -> Path:
    target = CACHE / "CMUdict-LICENSE.txt"
    if target.exists() and target.stat().st_size > 100:
        return target
    try:
        return _download(CMUDICT_LICENSE_URL, target, min_bytes=100)
    except Exception as exc:  # pragma: no cover - network failure fallback
        target.write_text(
            "CMU Pronouncing Dictionary\nCopyright (C) 1993-2015 Carnegie Mellon University.\n"
            "BSD-2-Clause style license. See https://github.com/cmusphinx/cmudict/blob/master/LICENSE\n",
            encoding="utf-8",
        )
        print(f"[warn] CMUdict license download failed ({exc}); wrote short notice")
        return target


# ---------------------------------------------------------------------------
# Database build
# ---------------------------------------------------------------------------


def _read_registry() -> dict:
    return json.loads(REGISTRY_PATH.read_text(encoding="utf-8"))


def _load_entries_with_ids(
    ecdict_path: Path, limit_rank: int
) -> tuple[list, dict, list]:
    parsed = parse_ecdict(ecdict_path, limit_rank=limit_rank)
    entries = parsed["entries"]
    for idx, entry in enumerate(entries, start=1):
        entry = tuple(entry)
        entries[idx - 1] = entry
    # parse_ecdict already stores word ids starting at 1 in definitions and forms.
    return entries, parsed["definitions"], parsed["forms"]


def build(
    out_path: Path,
    manifest_path: Path,
    notices_path: Path,
    limit_rank: int = 30000,
    quiet: bool = False,
) -> dict:
    def log(msg: str) -> None:
        if not quiet:
            print(msg)

    ecdict_path = ensure_ecdict()
    tatoeba_path = ensure_tatoeba()
    wordnet_dir = ensure_wordnet()
    cmudict_path = ensure_cmudict()
    cmudict_license = ensure_cmudict_license()

    registry = _read_registry()
    registry_by_id = {item["id"]: item for item in registry["sources"]}
    audit_summary, audit_issues = audit_registry(REGISTRY_PATH)

    log("[parse] ECDICT ...")
    parsed = parse_ecdict(ecdict_path, limit_rank=limit_rank)
    entries = parsed["entries"]
    definitions_rows = parsed["definitions"]
    forms = parsed["forms"]

    known_words = {entry[1] for entry in entries}  # normalized words
    log(
        f"[parse] entries={len(entries)} definitions={len(definitions_rows)} forms={len(forms)}"
    )

    log("[parse] WordNet relations ...")
    wordnet_pairs = parse_wordnet(wordnet_dir, known_words, max_synonyms=10)
    log(f"[parse] relations pairs={len(wordnet_pairs)}")

    log("[parse] Tatoeba examples/collocations ...")
    tatoeba = parse_tatoeba(
        tatoeba_path, known_words, max_examples=4, max_collocations=6
    )
    log(
        f"[parse] examples={len(tatoeba['examples'])} collocations={len(tatoeba['collocations'])}"
    )

    log("[parse] CMUdict pronunciations ...")
    cmudict = parse_cmudict(cmudict_path)
    log(f"[parse] cmudict words={len(cmudict)}")

    morphemes = load_morphemes(AFFIXES_PATH)
    log(f"[parse] morphemes={len(morphemes)}")

    if out_path.exists():
        out_path.unlink()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(out_path))
    conn.executescript(LEGACY_SCHEMA)
    conn.executescript(MODEL_SCHEMA)
    conn.execute("PRAGMA application_id = 0x4C46584C")
    conn.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")

    # dictionary_sources (legacy/UI sources) -- keep stable ids 1..4.
    legacy_source_rows = []
    for sid, pack_id in enumerate(
        ("ecdict-mini", "tatoeba-cmn", "wordnet", "cmudict"), start=1
    ):
        item = registry_by_id.get(pack_id, {})
        legacy_source_rows.append(
            (
                sid,
                pack_id,
                item.get("name", pack_id),
                item.get("version", "unknown"),
                item.get("license", ""),
                item.get("attribution", ""),
                item.get("url"),
                1,
            )
        )
    conn.executemany(
        "INSERT INTO dictionary_sources(id, pack_id, name, version, license, attribution, homepage, is_bundled) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        legacy_source_rows,
    )
    kaikki_item = registry_by_id.get("kaikki-wiktionary", {})
    conn.execute(
        "INSERT OR IGNORE INTO dictionary_sources(id, pack_id, name, version, license, attribution, homepage, is_bundled) "
        "VALUES (5, 'kaikki-wiktionary', ?, ?, ?, ?, ?, 1)",
        (
            kaikki_item.get("name", "Wiktionary (Kaikki)"),
            kaikki_item.get("version", "2026.01"),
            kaikki_item.get("license", "CC BY-SA 4.0 AND GFDL"),
            kaikki_item.get("attribution", "Wiktionary contributors — CC BY-SA 4.0 / GFDL; extracted by Kaikki.org"),
            kaikki_item.get("url", "https://kaikki.org/dictionary/English/"),
        ),
    )

    # source_licenses -- complete registry incl. planned/external sources.
    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    download_times = {
        "ecdict-mini": datetime.fromtimestamp(
            ecdict_path.stat().st_mtime, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "tatoeba-cmn": datetime.fromtimestamp(
            tatoeba_path.stat().st_mtime, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "wordnet": datetime.fromtimestamp(
            wordnet_dir.stat().st_mtime, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "cmudict": datetime.fromtimestamp(
            cmudict_path.stat().st_mtime, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    conn.executemany(
        "INSERT INTO source_licenses(source_id, source_name, source_url, license_name, attribution, "
        "share_alike, commercial_use, redistribution_allowed, version, downloaded_at, notes) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        [
            (
                item.get("id"),
                item.get("name", ""),
                item.get("url"),
                item.get("license", ""),
                item.get("attribution", ""),
                int(item.get("share_alike", 0)),
                int(item.get("commercial_use", 0)),
                int(item.get("redistribution_allowed", 0)),
                item.get("version"),
                download_times.get(item.get("id")),
                item.get("notes", ""),
            )
            for item in registry["sources"]
        ],
    )

    # Entries + words + definitions
    entry_to_id: dict[str, int] = {}
    entry_rows = []
    word_rows = []
    for idx, entry in enumerate(entries, start=1):
        row = tuple(entry)
        word = row[0]
        norm = row[1]
        entry_to_id[norm] = idx
        # dictionary_entries columns: id, word, normalized_word, language,
        # phonetic_us, phonetic_uk, definition_zh, definition_en, exchange_raw,
        # collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id
        entry_rows.append((idx,) + row)
        # words: id, word, normalized_word, language, phonetic_us, phonetic_uk,
        # exchange_raw, collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id
        word_rows.append(
            (
                idx,
                row[0],
                row[1],
                row[2],
                row[3],
                row[4],
                row[7],
                row[8],
                row[9],
                row[10],
                row[11],
                row[12],
                row[13],
            )
        )
    conn.executemany(
        "INSERT INTO dictionary_entries(id, word, normalized_word, language, phonetic_us, phonetic_uk, "
        "definition_zh, definition_en, exchange_raw, collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        entry_rows,
    )
    conn.executemany(
        "INSERT INTO words(id, word, normalized_word, language, phonetic_us, phonetic_uk, exchange_raw, "
        "collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        word_rows,
    )

    # definitions rows are (word_id, pos, zh, en, order)
    def_rows = []
    for row in definitions_rows:
        word_id, pos, zh, en, order = row
        word = ""
        if 1 <= int(word_id) <= len(entries):
            word = entries[int(word_id) - 1][0]
        def_rows.append((int(word_id), word, pos, zh, en, int(order or 0), 1))
    conn.executemany(
        "INSERT INTO definitions(word_id, word, pos, definition_zh, definition_en, definition_order, source_id) "
        "VALUES (?, ?, ?, ?, ?, ?, ?)",
        def_rows,
    )

    conn.executemany(
        "INSERT OR IGNORE INTO word_forms(inflected_word, normalized_inflected, lemma, normalized_lemma, form_type, source_id) "
        "VALUES (?, ?, ?, ?, ?, ?)",
        [tuple(row) for row in forms],
    )

    # word relations (avoid duplicates via INSERT OR IGNORE)
    relation_rows = []
    for word, rel_type, related in wordnet_pairs:
        norm = normalize_word(word)
        entry_id = entry_to_id.get(norm)
        if entry_id is None:
            continue
        relation_rows.append((entry_id, rel_type, normalize_word(related), 3))
    conn.executemany(
        "INSERT OR IGNORE INTO word_relations(entry_id, relation_type, related_word, source_id) VALUES (?, ?, ?, ?)",
        relation_rows,
    )

    # examples + legacy example_sentences
    conn.executemany(
        "INSERT INTO example_sentences(entry_word, en, zh, source) VALUES (?, ?, ?, ?)",
        [(normalize_word(w), en, zh, src) for (w, en, zh, src) in tatoeba["examples"]],
    )
    now_unix = int(datetime.now(timezone.utc).timestamp())
    conn.executemany(
        "INSERT OR IGNORE INTO examples(word, en, zh, source, license, lemma, pos, category, source_id, author, quality_score, is_ai_generated, created_at) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        [
            (normalize_word(w), en, zh, src, "CC BY 2.0 FR", normalize_word(w), None,
             "双语例句", 2, "Tatoeba contributors", 0.8, 0, now_unix)
            for (w, en, zh, src) in tatoeba["examples"]
        ],
    )

    # Optional Wiktionary/Kaikki examples + etymology (cached JSONL filtered to known headwords).
    kaikki_path = _existing(
        ROOT / "Tools/etl/.cache/kaikki/kaikki_filtered.jsonl",
        CACHE / "kaikki/kaikki_filtered.jsonl",
    )
    kaikki_example_count = 0
    kaikki_etymology_count = 0
    if kaikki_path:
        per_word: dict[str, int] = {}
        seen_examples: set[tuple[str, str]] = set()
        etymology_words: set[str] = set()
        kaikki_example_rows = []
        kaikki_etymology_rows = []
        with kaikki_path.open(encoding="utf-8") as kfh:
            for line in kfh:
                try:
                    record = json.loads(line)
                except Exception:
                    continue
                word = record.get("word") or ""
                if word not in known_words:
                    continue
                ety = record.get("etymology")
                if ety and len(ety) > 140:
                    ety = ety[:140] + "…"
                if ety and word not in etymology_words:
                    etymology_words.add(word)
                    kaikki_etymology_rows.append((word, word, ety, "Wiktionary (Kaikki)", 5, "medium"))
                for ex in record.get("examples") or []:
                    en = (ex.get("en") or "").strip()
                    if not en or (word, en) in seen_examples:
                        continue
                    if per_word.get(word, 0) >= 4:
                        continue
                    seen_examples.add((word, en))
                    per_word[word] = per_word.get(word, 0) + 1
                    kaikki_example_rows.append((
                        word, en, "", "kaikki-wiktionary", "CC BY-SA 4.0",
                        None, word, ex.get("pos"), None, "词典例句", 5,
                        "Wiktionary contributors", 0.9, 0, now_unix,
                    ))
        conn.executemany(
            "INSERT OR IGNORE INTO examples(word, en, zh, source, license, word_id, lemma, pos, sense_id, category, source_id, author, quality_score, is_ai_generated, created_at) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            kaikki_example_rows,
        )
        conn.executemany(
            "INSERT OR IGNORE INTO etymologies(word, normalized_word, etymology, source_name, source_id, confidence) VALUES (?, ?, ?, ?, ?, ?)",
            kaikki_etymology_rows,
        )
        kaikki_example_count = len(kaikki_example_rows)
        kaikki_etymology_count = len(kaikki_etymology_rows)
        log(f"[kaikki] examples={kaikki_example_count} etymologies={kaikki_etymology_count}")

    conn.executemany(
        "INSERT OR IGNORE INTO collocations(entry_word, phrase, frequency, source) VALUES (?, ?, ?, ?)",
        [
            (normalize_word(w), phrase, int(freq), "tatoeba-cmn")
            for (w, phrase, freq) in tatoeba["collocations"]
        ],
    )

    # pronunciations: CMU (US) + ECDICT phonetic (generic) rows max 2 per word
    pron_rows = []
    for idx, entry in enumerate(entries, start=1):
        word = entry[0]
        norm = entry[1]
        ecdict_phonetic = entry[3]
        cmu = cmudict.get(norm)
        if cmu:
            pron_rows.append(
                (
                    word,
                    norm,
                    "us",
                    cmu.get("ipa"),
                    cmu.get("arpabet"),
                    cmu.get("syllables"),
                    4,
                    "CMU Pronouncing Dictionary",
                    0,
                    0,
                    "CMUdict 北美发音音素转写；非音频，朗读由系统 TTS 提供",
                )
            )
        if ecdict_phonetic:
            pron_rows.append(
                (
                    word,
                    norm,
                    "generic",
                    ecdict_phonetic,
                    None,
                    None,
                    1,
                    "ECDICT",
                    0,
                    0,
                    "音标来源 ECDICT，未区分英美口音；音频由系统 TTS 提供",
                )
            )
        if cmu and ecdict_phonetic and ecdict_phonetic == cmu.get("ipa"):
            pron_rows.pop()
    conn.executemany(
        "INSERT INTO pronunciations(word, normalized_word, accent, ipa, arpabet, syllables, source_id, "
        "source_name, is_human, is_synthetic, notes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        pron_rows,
    )

    conn.executemany(
        "INSERT INTO morphemes(affix, type, meaning, chinese, examples, source, confidence, notes) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        [
            (
                item.get("affix", ""),
                item.get("type", "root"),
                item.get("meaning", ""),
                item.get("chinese", ""),
                json.dumps(item.get("examples", []), ensure_ascii=False),
                item.get("source", "LexiFlow curated"),
                item.get("confidence", "medium"),
                item.get("notes", ""),
            )
            for item in morphemes
        ],
    )

    # FTS5 populate (external content table)
    conn.execute(
        "INSERT INTO dictionary_fts(rowid, word, definition_zh, definition_en) "
        "SELECT id, word, definition_zh, definition_en FROM dictionary_entries"
    )

    conn.commit()

    # Validation
    ok, issues, counts = validate_database(conn)
    log(f"[validate] ok={ok} issues={len(issues)} counts={counts}")
    if issues:
        for issue in issues:
            log(f"  [issue] {issue}")

    conn.execute("ANALYZE")
    conn.execute("VACUUM")
    conn.close()

    size_bytes = out_path.stat().st_size
    sha256 = _sha256(out_path)
    generated_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    manifest = {
        "schema_version": SCHEMA_VERSION,
        "builder_version": BUILDER_VERSION,
        "generated_at": generated_at,
        "database_file": out_path.name,
        "database_sha256": sha256,
        "size_bytes": size_bytes,
        "counts": counts,
        "sources": [
            {
                "id": item.get("id"),
                "name": item.get("name"),
                "url": item.get("url"),
                "license": item.get("license"),
                "attribution": item.get("attribution"),
                "share_alike": bool(item.get("share_alike")),
                "commercial_use": bool(item.get("commercial_use")),
                "redistribution_allowed": bool(item.get("redistribution_allowed")),
                "version": item.get("version"),
                "bundled": bool(item.get("bundled")),
                "notes": item.get("notes", ""),
            }
            for item in registry["sources"]
        ],
        "license_audit": {
            "summary": audit_summary,
            "issues": audit_issues,
        },
        "validation": {"ok": ok, "issues": issues},
        "compatibility": {
            "min_app_version": "1.0.0",
            "legacy_tables": [
                "dictionary_sources",
                "dictionary_entries",
                "word_forms",
                "word_relations",
                "example_sentences",
                "collocations",
            ],
            "notes": "字典库独立于 App 版本发布；支持整库离线替换，旧版 App 仍可读取 legacy 表。",
        },
    }
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    notices = _render_notices(
        registry, counts, generated_at, audit_summary, audit_issues
    )
    notices_path.parent.mkdir(parents=True, exist_ok=True)
    notices_path.write_text(notices, encoding="utf-8")

    # Copy CMU license into Resources/Licenses
    licenses_dir = notices_path.parent / "Licenses"
    licenses_dir.mkdir(parents=True, exist_ok=True)
    if cmudict_license.exists():
        shutil.copyfile(cmudict_license, licenses_dir / "CMUdict-LICENSE.txt")

    log(f"[done] {out_path} size={size_bytes / 1024 / 1024:.2f}MB sha256={sha256}")
    return manifest


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _render_notices(
    registry: dict,
    counts: dict,
    generated_at: str,
    audit_summary: dict,
    audit_issues: list[str],
) -> str:
    lines = [
        "# LexiFlow Third-Party Data Notices",
        "",
        f"Generated at: {generated_at}  ",
        f"Builder: {BUILDER_VERSION}  ",
        f"License audit: bundled={audit_summary.get('bundled_sources')} "
        f"planned={audit_summary.get('planned_sources')} issues={len(audit_issues)}",
        "",
        "本文档汇总 LexiFlow 离线词典数据库所使用的开放数据来源与许可信息。",
        "CC BY-SA / GFDL 来源的数据与 LexiFlow 自有用户数据分层存储；详情见",
        "`docs/LexiFlow-Open-Dictionary-Data-Specification.md`。",
        "",
    ]
    for item in registry["sources"]:
        lines.extend(
            [
                f"## {item.get('name')} (`{item.get('id')}`)",
                "",
                f"- 来源：{item.get('url')}",
                f"- 许可：{item.get('license')}",
                f"- 版本：{item.get('version')}",
                f"- 随应用打包：{'是' if item.get('bundled') else '否（规划 / 外部）'}",
                f"- 商业使用：{'允许' if item.get('commercial_use') else '未确认'}；"
                f"再分发：{'允许' if item.get('redistribution_allowed') else '未确认'}；"
                f"相同方式共享：{'是' if item.get('share_alike') else '否'}",
                f"- 署名：{item.get('attribution')}",
                f"- 备注：{item.get('notes', '')}",
                "",
            ]
        )
    lines.extend(
        [
            "## 数据分层声明",
            "",
            f"- ECDICT：{counts.get('dictionary_entries', 0)} 词条（英汉释义、音标、词频、词形、考试标签）",
            f"- Tatoeba：{counts.get('example_sentences', 0)} 条中英例句，{counts.get('collocations', 0)} 条搭配",
            f"- Princeton WordNet 3.1：{counts.get('word_relations', 0)} 条同义/反义关系",
            f"- CMUdict / ECDICT 音标：{counts.get('pronunciations', 0)} 条发音记录（均非真人录音，朗读由系统 TTS 提供）",
            f"- 词根词缀：{counts.get('morphemes', 0)} 条（LexiFlow 人工整理 + Wiktionary 交叉校对，仅作现代构词提示）",
            "- 词源（etymologies）与媒体资源（media_resources）：当前表结构已就绪，Kaikki/Wiktionary 词源与视频资源将在后续阶段导入；外部视频仅提供官方链接与元信息。",
            "",
            "## 许可合规提示",
            "",
            "- ECDICT 仓库标注 MIT，但原始词条汇编版权需在商业发布前复核（见 registry notes）。",
            "- Tatoeba 文本为 CC BY 2.0 FR，必须保留署名；音频许可需单独审核（当前未导入 Tatoeba 音频）。",
            "- WordNet 使用 WordNet License，分发需保留版权声明与免责声明。",
            "- CMUdict 使用 BSD-2-Clause 式许可，分发需保留版权与免责声明。",
            "- 规划中的 Wiktionary/Kaikki（CC BY-SA / GFDL）须保留署名并处理相同方式共享义务；FreeDict 各词典单独审核（可能为 GPL）。",
            "",
        ]
    )
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Build LexiFlow offline dictionary database"
    )
    parser.add_argument("--out", default=str(ROOT / "Resources/dictionary.sqlite"))
    parser.add_argument(
        "--manifest", default=str(ROOT / "Resources/dictionary_manifest.json")
    )
    parser.add_argument(
        "--notices", default=str(ROOT / "Resources/THIRD_PARTY_NOTICES.md")
    )
    parser.add_argument("--limit-rank", type=int, default=30000)
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()

    build(
        Path(args.out),
        Path(args.manifest),
        Path(args.notices),
        limit_rank=args.limit_rank,
        quiet=args.quiet,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
