#!/usr/bin/env python3
"""Build the standalone CC-CEDICT compressed pack (Chinese -> English) without
inflating the main dictionary.sqlite past GitHub's file size limit.

Output: Resources/packs/cc-cedict.jsonl.gz
Each line: {"word": "你好", "pinyin": "nǐ hǎo", "definition_en": "hello; hi", "source": "CC-CEDICT", "license": "CC BY-SA 4.0"}
"""

from __future__ import annotations

import gzip
import json
import sys
from pathlib import Path

BUILDER_DIR = Path(__file__).resolve().parent
ROOT = BUILDER_DIR.parent
if str(BUILDER_DIR) not in sys.path:
    sys.path.insert(0, str(BUILDER_DIR))

from build_database import ensure_cedict  # noqa: E402
from parsers.cedict import parse_cedict  # noqa: E402

OUT = ROOT / "Resources/packs/cc-cedict.jsonl.gz"


def main() -> int:
    rows = parse_cedict(ensure_cedict())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(OUT, "wt", encoding="utf-8", compresslevel=9) as fh:
        for word, _norm, pinyin, _def_zh, def_en in rows:
            fh.write(
                json.dumps(
                    {
                        "word": word,
                        "pinyin": pinyin,
                        "definition_en": def_en,
                        "source": "CC-CEDICT",
                        "license": "CC BY-SA 4.0",
                    },
                    ensure_ascii=False,
                )
                + "\n"
            )
    print(
        f"[cedict-pack] rows={len(rows)} size={OUT.stat().st_size / 1024 / 1024:.2f}MB -> {OUT}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
