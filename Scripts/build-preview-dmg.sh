#!/bin/bash
# 构建 LexiFlow Release App（arm64）、签名并打包 DMG。
# 用法：KAELTALK_CODESIGN_IDENTITY="kaelShot Local Signing" ./Scripts/build-preview-dmg.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP_NAME="LexiFlow"
VERSION="${MARKETING_VERSION:-1.0.0}"
BUILD_NUMBER="${CURRENT_PROJECT_VERSION:-1}"
IDENTITY="${KAELTALK_CODESIGN_IDENTITY:-${LEXIFLOW_CODESIGN_IDENTITY:-kaelShot Local Signing}}"

mkdir -p build

if [ "$IDENTITY" != "-" ]; then
  if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    echo "warning: 未找到签名身份 '$IDENTITY'，回退为 ad-hoc 签名" >&2
    IDENTITY="-"
  fi
fi

if command -v xcodegen >/dev/null 2>&1; then
  USER="${USER:-kael}" xcodegen generate >/dev/null
else
  echo "error: 未安装 xcodegen（需生成 LexiFlow.xcodeproj）" >&2
  exit 1
fi

# 清理历史产物，保证 build/ 仅保留最新 DMG 与校验文件
rm -f build/LexiFlow-*.dmg build/LexiFlow-*.dmg.sha256
rm -rf build/dmg-staging

DERIVED="build/PreviewDerivedData"
xcodebuild build \
  -project LexiFlow.xcodeproj \
  -scheme LexiFlow \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$DERIVED" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_ENTITLEMENTS=Config/LexiFlow.entitlements \
  CODE_SIGN_IDENTITY="$IDENTITY" \
  DEVELOPMENT_TEAM="" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  2>&1 | tail -n 25

APP="$DERIVED/Build/Products/Release/$APP_NAME.app"
if [ ! -d "$APP" ]; then
  echo "error: 未找到构建产物 $APP" >&2
  exit 1
fi

# 内嵌框架 inside-out 重签名（当前无第三方框架，保留通用逻辑）
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -type d -name "*.framework" -print0 2>/dev/null | while IFS= read -r -d '' fw; do
    codesign --force --deep --options runtime --timestamp=none --sign "$IDENTITY" "$fw"
  done
fi

codesign --force --deep --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

STAGING="build/dmg-staging"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

DMG="build/$APP_NAME-$VERSION.dmg"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null

# 签名 DMG（若使用真实身份）
if [ "$IDENTITY" != "-" ]; then
  codesign --force --timestamp=none --sign "$IDENTITY" "$DMG" >/dev/null 2>&1 || true
fi
shasum -a 256 "$DMG" > "$DMG.sha256"

rm -rf "$STAGING" "$DERIVED"
echo "Built: $ROOT/$DMG"
cat "$DMG.sha256"
