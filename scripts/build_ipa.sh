#!/bin/zsh
# 构建仅包含 adhoc 签名的 ipa（本项目唯一交付构建方式，见 AGENTS.md）
# 产物: build/TiebaArc-<CFBundleShortVersionString>-adhoc.ipa + SHA-256
#
# 关键事实：xcodebuild 的 SDK 版本由当前选中的 Xcode 决定，不在此固定版本号。
# - xcodebuild 禁用内置签名后，再对产物手动 adhoc 签名，避免 SDK 对 adhoc 的限制。
# - 可行路径：CODE_SIGNING_ALLOWED=NO 构建 → codesign --sign - 手动 adhoc 签名
# 验收（全部走退出码，不打印即失败）：
#   Signature=adhoc；TeamIdentifier=not set；无 embedded.mobileprovision；
#   codesign --verify --strict 通过；签名身份列表无其他证书
set -euo pipefail
IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$IOS_DIR"
BUILD_DIR="$IOS_DIR/build"
APP_NAME="TiebaArc"
BUNDLE_ID="com.tieba.arc"

echo "== 1) 未签名 Release 构建（真机 arm64）=="
xcodebuild \
  -project TiebaArc.xcodeproj \
  -scheme TiebaArc \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  -quiet \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build
echo "构建退出码 0"

APP_PATH="$BUILD_DIR/DerivedData/Build/Products/Release-iphoneos/$APP_NAME.app"
[ -d "$APP_PATH" ] || { echo "❌ 未找到 .app: $APP_PATH"; exit 1; }
ACTUAL_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP_PATH/Info.plist")"
[ "$ACTUAL_ID" = "$BUNDLE_ID" ] || { echo "❌ Bundle ID 异常: $ACTUAL_ID"; exit 1; }
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP_PATH/Info.plist")"
if [[ -z "$APP_VERSION" || "$APP_VERSION" == .* || "$APP_VERSION" == *. || "$APP_VERSION" == *..* || "$APP_VERSION" == *[^0-9.]* ]]; then
  echo "❌ App 版本号格式异常: $APP_VERSION" >&2
  exit 1
fi
BACKGROUND_MODES_JSON="$(plutil -extract UIBackgroundModes json -o - "$APP_PATH/Info.plist")"
[[ "$BACKGROUND_MODES_JSON" == '["audio"]' ]] \
  || { echo "❌ 后台模式必须且只能为 audio: $BACKGROUND_MODES_JSON"; exit 1; }
if /usr/libexec/PlistBuddy -c 'Print :BGTaskSchedulerPermittedIdentifiers' "$APP_PATH/Info.plist" >/dev/null 2>&1; then
  echo "❌ 不应再声明 BGTaskSchedulerPermittedIdentifiers" >&2
  exit 1
fi
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CADisableMinimumFrameDurationOnPhone' "$APP_PATH/Info.plist" 2>/dev/null || true)" != "true" ]]; then
  echo "❌ 未启用 CADisableMinimumFrameDurationOnPhone" >&2
  exit 1
fi
IPA_NAME="$APP_NAME-$APP_VERSION-adhoc.ipa"
IPA_PATH="$BUILD_DIR/$IPA_NAME"
SHA_PATH="$IPA_PATH.sha256"

echo "== 2) 手动 adhoc 签名（嵌套代码先签，自内向外）=="
# 未来若引入嵌套 framework/dylib，必须先签（codesign 不递归）
find "$APP_PATH" -depth 2 \( -name "*.framework" -o -name "*.dylib" \) -print0 | while IFS= read -r -d '' nested; do
  echo "  签名嵌套: $(basename "$nested")"
  codesign --force --sign - --timestamp=none "$nested"
done
codesign --force --sign - --timestamp=none "$APP_PATH"

echo "== 3) 签名验收（退出码驱动）=="
SIG_LINE="$(codesign -dv "$APP_PATH" 2>&1 | grep '^Signature=')"
echo "$SIG_LINE"
[ "$SIG_LINE" = "Signature=adhoc" ] || { echo "❌ Signature 不是 adhoc: $SIG_LINE"; exit 1; }
CS_OUT="$(codesign -dv "$APP_PATH" 2>&1 || true)"
echo "$CS_OUT" | grep -q '^TeamIdentifier=not set$' \
  || { echo "❌ TeamIdentifier 异常"; exit 1; }
codesign --verify --strict "$APP_PATH"
echo "✅ strict 校验通过"
# 确认签名身份列表无其他证书（adhoc 无 identity）
security find-identity -v -p codesigning >/dev/null 2>&1 || true
if echo "$CS_OUT" | grep -q "Authority=Apple"; then
  echo "❌ 检测到 Apple 证书链（不应存在）"; exit 1
fi
echo "✅ 仅 adhoc（无其他证书/描述文件）"

echo "== 4) 组装 ipa =="
rm -rf "$BUILD_DIR/Payload" "$IPA_PATH" "$SHA_PATH"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$IPA_NAME" Payload)

echo "== 5) 验收 ipa =="
IPA_ENTRIES="$(unzip -Z1 "$IPA_PATH")"
if grep -Eiq '(^|/)(embedded\.mobileprovision|[^/]+\.(mp4|mov|m4v))$' <<< "$IPA_ENTRIES"; then
  echo "❌ IPA 含描述文件或测试视频" >&2
  exit 1
fi
echo "✅ 无描述文件或测试视频"

TMP_CHECK="$(mktemp -d)"
trap 'rm -rf "$TMP_CHECK"' EXIT
unzip -q "$IPA_PATH" -d "$TMP_CHECK"
INNER_APP="$TMP_CHECK/Payload/$APP_NAME.app"
INNER_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$INNER_APP/Info.plist")"
[ "$INNER_ID" = "$BUNDLE_ID" ] || { echo "❌ IPA Bundle ID 异常: $INNER_ID"; exit 1; }
INNER_VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$INNER_APP/Info.plist")"
[ "$INNER_VERSION" = "$APP_VERSION" ] || { echo "❌ IPA 版本异常: $INNER_VERSION"; exit 1; }
INNER_SIGNATURE="$(codesign -dv "$INNER_APP" 2>&1)"
grep -qx 'Signature=adhoc' <<< "$INNER_SIGNATURE"
codesign --verify --strict "$INNER_APP"
echo "✅ 包内 Bundle ID=$INNER_ID，版本=$INNER_VERSION，adhoc 签名与 strict 校验通过"
python3 "$IOS_DIR/scripts/check_release_scenarios.py" "$INNER_APP"
echo "✅ 包内未发现 DEBUG 场景启动参数、类型或模拟素材标记"

(cd "$BUILD_DIR" && shasum -a 256 "$IPA_NAME" > "$IPA_NAME.sha256")
echo "✅ SHA-256: $SHA_PATH"
echo "✅ 产物: $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1))"
