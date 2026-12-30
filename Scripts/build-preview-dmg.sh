#!/bin/bash
# 使用 SwiftPM Release 构建 LexiFlow（arm64），手动组装 .app，签名并打包 DMG。
# 用法：KAELTALK_CODESIGN_IDENTITY="kaelShot Local Signing" ./Scripts/build-preview-dmg.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP_NAME="LexiFlow"
PROJECT_VERSION="$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' project.yml 2>/dev/null || true)"
PROJECT_BUILD="$(awk -F'"' '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' project.yml 2>/dev/null || true)"
VERSION="${MARKETING_VERSION:-${PROJECT_VERSION:-1.0.0}}"
BUILD_NUMBER="${CURRENT_PROJECT_VERSION:-${PROJECT_BUILD:-1}}"
IDENTITY="${KAELTALK_CODESIGN_IDENTITY:-${LEXIFLOW_CODESIGN_IDENTITY:-kaelShot Local Signing}}"

mkdir -p build

if [ "$IDENTITY" != "-" ]; then
  if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    echo "warning: 未找到签名身份 '$IDENTITY'，回退为 ad-hoc 签名" >&2
    IDENTITY="-"
  fi
fi

# 清理历史产物，保证 build/ 仅保留最新 DMG 与校验文件
rm -f build/LexiFlow-*.dmg build/LexiFlow-*.dmg.sha256
rm -rf build/dmg-staging build/$APP_NAME.app

echo "[1/4] swift build -c release --product LexiFlowApp"
swift build -c release --product LexiFlowApp 2>&1 | tail -n 8

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/LexiFlowApp"
if [ ! -x "$BIN" ]; then
  echo "error: 未找到 SwiftPM 构建产物 $BIN" >&2
  exit 1
fi

APP="$ROOT/build/$APP_NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
chmod +x "$APP/Contents/MacOS/$APP_NAME"

# 嵌入 llama.cpp XCFramework（macOS 动态库，瘦身为纯 arm64 节省 ~15 MB）
LLAMA_FW="$ROOT/.build/artifacts/llama.swift/llama-cpp/llama.xcframework/macos-arm64_x86_64/llama.framework"
if [ -d "$LLAMA_FW" ]; then
  ditto "$LLAMA_FW" "$APP/Contents/Frameworks/llama.framework"
  LLAMA_BIN="$APP/Contents/Frameworks/llama.framework/Versions/A/llama"
  if [ -f "$LLAMA_BIN" ] && lipo -archs "$LLAMA_BIN" 2>/dev/null | grep -q "x86_64"; then
    lipo -thin arm64 "$LLAMA_BIN" -output "$LLAMA_BIN.arm64" && mv "$LLAMA_BIN.arm64" "$LLAMA_BIN"
  fi
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
else
  echo "error: 未找到 llama.framework ($LLAMA_FW)" >&2
  exit 1
fi

ditto "Resources/" "$APP/Contents/Resources/"
# License 文件保持平铺在 Resources 根目录（与历史 Xcode 构建产物兼容）
cp Resources/Licenses/*.txt "$APP/Contents/Resources/"

cp "Config/Info.plist" "$APP/Contents/Info.plist"
PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $APP_NAME" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.lexiflow.app" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$PLIST"
if ! /usr/libexec/PlistBuddy -c "Print :CFBundleDisplayName" "$PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $APP_NAME" "$PLIST"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "[2/4] codesign $APP"
SIGN_OPTS=(--force --timestamp=none --sign "$IDENTITY")
if [[ "$IDENTITY" == *"Developer ID"* ]] || [[ "$IDENTITY" == *"Apple Development"* ]]; then
  SIGN_OPTS+=(--options runtime)
fi
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -type d -name "*.framework" -print0 2>/dev/null | while IFS= read -r -d '' fw; do
    codesign "${SIGN_OPTS[@]}" "$fw"
  done
fi
codesign "${SIGN_OPTS[@]}" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "[3/4] create DMG"
STAGING="build/dmg-staging"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"
DMG="build/$APP_NAME-$VERSION.dmg"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
if [ "$IDENTITY" != "-" ]; then
  codesign --force --timestamp=none --sign "$IDENTITY" "$DMG" >/dev/null 2>&1 || true
fi
shasum -a 256 "$DMG" > "$DMG.sha256"

echo "[4/4] cleanup"
rm -rf "$STAGING" "$APP" build/PreviewDerivedData
echo "Built: $ROOT/$DMG"
cat "$DMG.sha256"
