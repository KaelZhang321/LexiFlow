#!/usr/bin/env bash
# LexiFlow 整体使用与功能性自动化冒烟测试脚本
# 用法：
#   ./Scripts/system-functional-test.sh                 # 全量（单测 + 审计 + 词典 + App + 用户库 + 启动 + DMG）
#   ./Scripts/system-functional-test.sh --skip-unit     # 跳过 swift test（已跑过单测时）
#   ./Scripts/system-functional-test.sh --skip-launch   # 不启动 App
#   ./Scripts/system-functional-test.sh --app /path/to/LexiFlow.app --dict /path/to/dictionary.sqlite
# 退出码：0 = 全部通过（无 FAIL），1 = 有失败项。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${APP_PATH:-/Applications/LexiFlow.app}"
DICT="${DICT_PATH:-$ROOT/Resources/dictionary.sqlite}"
MANIFEST="${MANIFEST_PATH:-$ROOT/Resources/dictionary_manifest.json}"
USER_DB="${USER_DB_PATH:-$HOME/Library/Application Support/LexiFlow/user_data.sqlite}"
DMG="${DMG_PATH:-$ROOT/build/LexiFlow-1.0.0.dmg}"
SKIP_UNIT=0
SKIP_LAUNCH=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    --dict) DICT="$2"; shift 2 ;;
    --manifest) MANIFEST="$2"; shift 2 ;;
    --user-db) USER_DB="$2"; shift 2 ;;
    --dmg) DMG="$2"; shift 2 ;;
    --skip-unit) SKIP_UNIT=1; shift ;;
    --skip-launch) SKIP_LAUNCH=1; shift ;;
    -h|--help)
      sed -n '2,10p' "$0"
      exit 0
      ;;
    *) echo "未知参数：${1}（使用 --help 查看用法）" >&2; exit 2 ;;
  esac
done

PASS=0; FAIL=0; WARN=0
declare -a FAILED_ITEMS=()

section() { printf '\n\033[1m%s\033[0m\n' "$1"; }
pass() { PASS=$((PASS+1)); printf '  \033[32m✅ PASS\033[0m %s\n' "$1"; }
fail() { FAIL=$((FAIL+1)); FAILED_ITEMS+=("$1"); printf '  \033[31m❌ FAIL\033[0m %s\n' "$1"; }
warn() { WARN=$((WARN+1)); printf '  \033[33m⚠️  WARN\033[0m %s\n' "$1"; }

# ---------------------------------------------------------------------------
# 1. 环境
# ---------------------------------------------------------------------------
section "1. 运行环境"
OS_VERSION="$(sw_vers -productVersion 2>/dev/null || echo 0)"
ARCH="$(uname -m)"
echo "  macOS $OS_VERSION · $ARCH · $(date '+%Y-%m-%d %H:%M:%S')"
if python3 - "$OS_VERSION" <<'PY'
import sys
parts = [int(x) for x in sys.argv[1].split('.')[:2]]
sys.exit(0 if tuple(parts) >= (15, 0) else 1)
PY
then pass "macOS 版本 ≥ 15.0"; else fail "macOS 版本 < 15.0（最低要求 15.0）"; fi
if [[ "$ARCH" == "arm64" ]]; then pass "Apple Silicon (arm64)"; else warn "当前架构为 ${ARCH}（发布目标为 arm64，Intel 未验证）"; fi
command -v swift >/dev/null && pass "swift 可用 ($(swift --version 2>/dev/null | head -1))" || fail "未找到 swift"
command -v python3 >/dev/null && pass "python3 可用" || fail "未找到 python3"

# ---------------------------------------------------------------------------
# 2. 单元测试与隐私审计
# ---------------------------------------------------------------------------
section "2. 单元测试与隐私审计"
if [[ "$SKIP_UNIT" -eq 0 ]]; then
  LOG="$(mktemp -t lexiflow-unit-test).log"
  if (cd "$ROOT" && swift test >"$LOG" 2>&1); then
    COUNT="$(grep -Eo 'Executed [0-9]+ tests' "$LOG" | head -1 || true)"
    pass "swift test 通过${COUNT:+（${COUNT}）}"
  else
    fail "swift test 失败（日志：${LOG}）"
    tail -30 "$LOG" | sed 's/^/      /'
  fi
else
  warn "已跳过 swift test（--skip-unit）"
fi

if [[ -f "$ROOT/Scripts/audit-privacy.py" ]]; then
  if OUT="$(cd "$ROOT" && python3 Scripts/audit-privacy.py 2>&1)"; then
    pass "隐私审计通过（Scripts/audit-privacy.py）"
  else
    fail "隐私审计未通过：$OUT"
  fi
else
  fail "缺少 Scripts/audit-privacy.py"
fi

# ---------------------------------------------------------------------------
# 3. 词库数据完整性
# ---------------------------------------------------------------------------
section "3. 词库数据（dictionary.sqlite / manifest）"
if [[ ! -f "$DICT" ]]; then
  fail "未找到词库：$DICT"
else
  if python3 - "$DICT" "$MANIFEST" <<'PY'
import hashlib, json, sqlite3, sys
from pathlib import Path

dict_path = Path(sys.argv[1])
manifest_path = Path(sys.argv[2])
errors = []
info = []

conn = sqlite3.connect(f"file:{dict_path}?mode=ro", uri=True)
try:
    integrity = conn.execute("PRAGMA integrity_check").fetchone()[0]
    if integrity != "ok":
        errors.append(f"integrity_check={integrity}")
    counts = {}
    for table in ["dictionary_entries", "definitions", "word_forms", "word_relations",
                  "example_sentences", "collocations", "pronunciations", "morphemes",
                  "source_licenses", "dictionary_fts"]:
        try:
            counts[table] = conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        except Exception as exc:
            errors.append(f"缺少表 {table}: {exc}")
            counts[table] = 0
    info.append("entries=%d defs=%d forms=%d rel=%d ex=%d colloc=%d pron=%d morph=%d" % (
        counts.get("dictionary_entries", 0), counts.get("definitions", 0),
        counts.get("word_forms", 0), counts.get("word_relations", 0),
        counts.get("example_sentences", 0), counts.get("collocations", 0),
        counts.get("pronunciations", 0), counts.get("morphemes", 0)))

    if counts["dictionary_entries"] < 30000: errors.append("词条数 < 30000")
    if counts["definitions"] < 30000: errors.append("definitions < 30000")
    if counts["pronunciations"] < 30000: errors.append("pronunciations < 30000")
    if counts["morphemes"] < 100: errors.append("morphemes < 100")
    if counts["example_sentences"] < 5000: errors.append("examples < 5000")
    if counts["source_licenses"] < 4: errors.append("source_licenses < 4")
    if counts["dictionary_fts"] != counts["dictionary_entries"]:
        errors.append("FTS 行数与词条数不一致")

    # 代表性查询：精确、词形归并、例句、关系、FTS
    row = conn.execute("SELECT word, definition_zh FROM dictionary_entries WHERE normalized_word='efficient' LIMIT 1").fetchone()
    if not row:
        errors.append("精确查询 efficient 失败")
    fts = conn.execute("SELECT COUNT(*) FROM dictionary_fts WHERE dictionary_fts MATCH 'efficient*'").fetchone()[0]
    if fts <= 0:
        errors.append("FTS5 查询 efficient* 无结果")
    forms = conn.execute("SELECT lemma FROM word_forms WHERE normalized_inflected='running' LIMIT 3").fetchall()
    if not any(f[0] == "run" for f in forms):
        errors.append("词形归并 running→run 失败")
    ex = conn.execute("SELECT COUNT(*) FROM example_sentences WHERE entry_word='efficient'").fetchone()[0]
    ex_abandon = conn.execute("SELECT COUNT(*) FROM example_sentences WHERE entry_word='abandon'").fetchone()[0]
    if ex + ex_abandon <= 0:
        errors.append("例句库无代表性词条例句")
    rels = conn.execute("SELECT related_word, relation_type FROM word_relations r JOIN dictionary_entries e ON e.id=r.entry_id WHERE e.normalized_word='efficient'").fetchall()
    if not any(r[0] == "inefficient" for r in rels):
        errors.append("WordNet 关系缺少 efficient→inefficient")

    # source_licenses 必填字段
    bad_license = conn.execute("SELECT COUNT(*) FROM source_licenses WHERE COALESCE(license_name,'')='' OR COALESCE(attribution,'')=''").fetchone()[0]
    if bad_license > 0:
        errors.append("存在缺少 license/attribution 的来源")
    info.append("fts(efficient*)=%d relations(efficient)=%d" % (fts, len(rels)))
finally:
    conn.close()

sha = hashlib.sha256(dict_path.read_bytes()).hexdigest()
if not manifest_path.exists():
    errors.append(f"缺少 manifest: {manifest_path}")
else:
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("database_sha256") != sha:
        errors.append("manifest 中 database_sha256 与实际词库不一致（请先重新构建词库）")
    if manifest.get("validation", {}).get("ok") is not True:
        errors.append("manifest validation.ok 不为 true")
    info.append("manifest validation=%s sha=%s..." % (manifest.get("validation", {}).get("ok"), sha[:12]))

print("  " + " · ".join(info))
if errors:
    for e in errors:
        print("  [词库失败]", e)
    sys.exit(1)
PY
  then pass "词库完整性、行数阈值、FTS5、代表查询与 manifest 校验通过"
  else fail "词库校验失败（详见上方输出）"
  fi
fi

# ---------------------------------------------------------------------------
# 4. App Bundle
# ---------------------------------------------------------------------------
section "4. 应用包结构与签名（${APP}）"
if [[ ! -d "$APP" ]]; then
  fail "未找到已安装应用：$APP"
else
  INFO="$APP/Contents/Info.plist"
  RES="$APP/Contents/Resources"
  EXE="$APP/Contents/MacOS/LexiFlow"
  PLIST_BUDDY=/usr/libexec/PlistBuddy

  BID="$($PLIST_BUDDY -c 'Print :CFBundleIdentifier' "$INFO" 2>/dev/null || true)"
  [[ "$BID" == "com.lexiflow.app" ]] && pass "Bundle ID = com.lexiflow.app" || fail "Bundle ID 异常：$BID"
  MINOS="$($PLIST_BUDDY -c 'Print :LSMinimumSystemVersion' "$INFO" 2>/dev/null || true)"
  [[ "$MINOS" == "15.0" ]] && pass "LSMinimumSystemVersion = 15.0" || warn "LSMinimumSystemVersion = $MINOS"
  VER="$($PLIST_BUDDY -c 'Print :CFBundleShortVersionString' "$INFO" 2>/dev/null || true)"
  echo "  App 版本：$VER"

  if "$PLIST_BUDDY" -c 'Print :NSAppTransportSecurity' "$INFO" >/dev/null 2>&1; then
    fail "Info.plist 存在 NSAppTransportSecurity（应保持严格 ATS，不放开任意加载）"
  else
    pass "ATS 严格（无 NSAppTransportSecurity 例外）"
  fi
  for key in NSAccessibilityUsageDescription NSAppleEventsUsageDescription NSScreenCaptureUsageDescription; do
    VAL="$($PLIST_BUDDY -c "Print :$key" "$INFO" 2>/dev/null || true)"
    [[ -n "$VAL" ]] && pass "Info.plist 包含用途说明 $key" || fail "Info.plist 缺少用途说明 $key"
  done

  for file in dictionary.sqlite dictionary_manifest.json THIRD_PARTY_NOTICES.md ECDICT-LICENSE.txt CMUdict-LICENSE.txt PrivacyInfo.xcprivacy extension-catalog.json; do
    [[ -f "$RES/$file" ]] && pass "Resources 包含 $file" || fail "Resources 缺少 $file"
  done

  if find "$APP" -maxdepth 4 \( -iname '[E]lectron Framework*' -o -iname '*[W]ebView*' \) | grep -q .; then
    fail "应用包中发现嵌入式浏览器框架痕迹"
  else
    pass "无嵌入式浏览器框架"
  fi

  if codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
    pass "codesign --verify --deep --strict 通过"
  else
    fail "codesign 校验失败"
  fi

  if strings -a "$EXE" 2>/dev/null | grep -E -q 'hm\.baidu\.com|fanyi-service\.baidu\.com|google-analytics\.com|mixpanel|amplitude\.com|sentry\.io'; then
    fail "可执行文件中发现统计/遥测域名"
  else
    pass "可执行文件未发现遥测/统计域名"
  fi
fi

# ---------------------------------------------------------------------------
# 5. 用户数据库
# ---------------------------------------------------------------------------
section "5. 用户数据（user_data.sqlite）"
if [[ -f "$USER_DB" ]]; then
  if python3 - "$USER_DB" <<'PY'
import sqlite3, sys
conn = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
try:
    errors = []
    if conn.execute("PRAGMA quick_check").fetchone()[0] != "ok":
        errors.append("quick_check 失败")
    version = conn.execute("PRAGMA user_version").fetchone()[0]
    if version < 3:
        errors.append(f"user_version={version} < 3")
    for table in ["vocab_items", "vocab_contexts", "fsrs_cards", "review_logs",
                  "lookup_logs", "saved_sentences", "translation_cache"]:
        try:
            conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()
        except Exception as exc:
            errors.append(f"缺少表 {table}: {exc}")
    # 约束：review_logs 的 mode 允许 choice（通过插入回滚验证太侵入，仅检查 schema SQL）
    sql = conn.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='review_logs'").fetchone()
    if not sql or "choice" not in (sql[0] or ""):
        errors.append("review_logs schema 未包含 choice 模式")
    if errors:
        for e in errors: print("  [用户库失败]", e)
        sys.exit(1)
    print(f"  user_version={version} quick_check=ok")
finally:
    conn.close()
PY
  then pass "用户库 quick_check、schema v3、表完整性与 choice 模式约束通过"
  else fail "用户库校验失败"
  fi
else
  warn "尚未生成用户库：${USER_DB}（首次启动应用后生成）"
fi

# ---------------------------------------------------------------------------
# 6. 启动存活检查
# ---------------------------------------------------------------------------
section "6. 应用启动与存活"
if [[ "$SKIP_LAUNCH" -eq 0 && -d "$APP" ]]; then
  open -a "$APP" >/dev/null 2>&1 || true
  sleep 2
  if pgrep -f "$APP/Contents/MacOS/LexiFlow" >/dev/null 2>&1; then
    pass "应用已启动并存活（pid $(pgrep -f "$APP/Contents/MacOS/LexiFlow" | head -1)）"
  else
    fail "应用未存活"
  fi
  WIN="$(osascript -e 'tell application "System Events" to get name of every window of process "LexiFlow"' 2>/dev/null || true)"
  if [[ -n "$WIN" ]]; then
    pass "窗口可访问：$WIN"
  else
    warn "无法通过 System Events 读取窗口（可能未授予终端辅助功能权限），请手工确认窗口显示"
  fi
else
  warn "已跳过应用启动检查"
fi

# ---------------------------------------------------------------------------
# 7. DMG 与校验值
# ---------------------------------------------------------------------------
section "7. 发布产物（DMG）"
if [[ -f "$DMG" ]]; then
  SHA_FILE="$DMG.sha256"
  if [[ -f "$SHA_FILE" ]]; then
    expected_sha=$(awk '{print $1}' "$SHA_FILE")
    actual_sha=$(shasum -a 256 "$DMG" | awk '{print $1}')
    if [[ -n "$expected_sha" && "$expected_sha" == "$actual_sha" ]]; then
      pass "DMG sha256 校验通过（$(basename "$DMG")）"
    else
      fail "DMG sha256 校验失败（期望 ${expected_sha}，实际 ${actual_sha}）"
    fi
  else
    fail "DMG sha256 校验失败或缺少 .sha256 文件"
  fi
  if hdiutil verify "$DMG" >/dev/null 2>&1; then
    pass "hdiutil verify 通过"
  else
    fail "hdiutil verify 失败"
  fi
else
  warn "未找到 DMG：${DMG}（可先运行 Scripts/build-preview-dmg.sh）"
fi

# ---------------------------------------------------------------------------
# 汇总
# ---------------------------------------------------------------------------
printf '\n\033[1m测试汇总\033[0m\n'
printf '  通过 %d 项 · 失败 %d 项 · 警告 %d 项\n' "$PASS" "$FAIL" "$WARN"
if [[ "$FAIL" -gt 0 ]]; then
  printf '  失败项：\n'
  for item in "${FAILED_ITEMS[@]}"; do printf '    - %s\n' "$item"; done
  exit 1
fi
printf '  \033[32m全部自动化检查通过。\033[0m 手工交互用例请按 docs/LexiFlow-系统使用与功能测试脚本.md 执行。\n'
exit 0
