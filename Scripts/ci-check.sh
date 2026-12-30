#!/bin/bash
# LexiFlow 一键防回退质量门禁脚本
# 串联：编译、单元测试（含备份恢复与性能基线）、隐私审计、Design System 审计、仓库体积与词典完整性校验。
set -euo pipefail

cd "$(dirname "$0")/.."

echo "=== [1/6] Swift Build ==="
swift build --product LexiFlowApp 2>&1 | tail -n 10

echo "=== [2/6] Swift Test (Unit + Backup/Restore + Perf Baseline) ==="
swift test 2>&1 | grep -E "Test Suite|Executed [0-9]+ tests|\[Perf\]|error:|failed" | tail -n 20

echo "=== [3/6] Privacy Audit ==="
python3 Scripts/audit-privacy.py

echo "=== [4/6] Design System Audit ==="
python3 Scripts/audit-design.py

echo "=== [5/6] Git Tracked Large-File Guard (< 100 MiB) ==="
python3 - <<'PY'
import os, subprocess, sys
out = subprocess.check_output(["git", "ls-files"], text=True).splitlines()
over_hard = []
over_warn = []
for f in out:
    if not os.path.isfile(f):
        continue
    sz = os.path.getsize(f)
    mb = sz / (1024 * 1024)
    if mb >= 100.0:
        over_hard.append((f, mb))
    elif mb >= 50.0:
        over_warn.append((f, mb))
for f, mb in over_warn:
    print(f"WARNING: {f} is {mb:.2f} MiB (>= 50 MiB; consider externalizing to Release assets)")
if over_hard:
    for f, mb in over_hard:
        print(f"ERROR: {f} is {mb:.2f} MiB (>= 100 MiB GitHub hard limit)", file=sys.stderr)
    sys.exit(1)
print("Large-file guard passed (0 files >= 100 MiB).")
PY

echo "=== [6/6] Dictionary, Golden Quality Audit & Localization Check ==="
python3 Scripts/audit-dictionary-quality.py
python3 - <<'PY'
import json, sqlite3, os, sys

db = "Resources/dictionary.sqlite"
if os.path.isfile(db):
    conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    res = conn.execute("PRAGMA quick_check").fetchone()[0]
    assert res.lower() == "ok", f"dictionary.sqlite quick_check failed: {res}"
    words = conn.execute("SELECT COUNT(*) FROM words").fetchone()[0]
    conn.close()
    print(f"dictionary.sqlite OK ({words} words)")

xc = "Resources/Localizable.xcstrings"
if os.path.isfile(xc):
    d = json.load(open(xc))
    s = d.get("strings", {})
    zh = sum(1 for v in s.values() if "zh-Hans" in v.get("localizations", {}))
    en = sum(1 for v in s.values() if "en" in v.get("localizations", {}))
    print(f"Localizable.xcstrings: total={len(s)}, zh-Hans={zh}, en={en}")
PY

echo "=== ALL CI CHECKS PASSED ==="
