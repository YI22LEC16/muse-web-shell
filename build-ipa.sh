#!/bin/bash
# 手工编译未签名 IPA，不依赖 Xcode 工程签名配置。
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Muse"
EXEC_NAME="MuseWeb"
BUNDLE_ID="dev.lec.museweb"
OUT_DIR="build"
PAYLOAD="$OUT_DIR/Payload"
APP_DIR="$PAYLOAD/$APP_NAME.app"
IPA="$OUT_DIR/Muse-web-unsigned.ipa"

rm -rf "$OUT_DIR"
mkdir -p "$APP_DIR"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "SDK: $SDK_PATH"

xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK_PATH" \
  -module-name "$EXEC_NAME" \
  -O \
  -o "$APP_DIR/$EXEC_NAME" \
  MuseWeb/AppDelegate.swift MuseWeb/SceneDelegate.swift MuseWeb/ViewController.swift \
  -framework UIKit -framework WebKit

cp MuseWeb/Info.plist "$APP_DIR/Info.plist"

# 图标以 base64 文本随源码推送，构建时还原 PNG
ICON_PNG="MuseWeb/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
if [ ! -f "$ICON_PNG" ] && [ -f "$ICON_PNG.b64" ]; then
  base64 -D -i "$ICON_PNG.b64" -o "$ICON_PNG" 2>/dev/null || base64 -d "$ICON_PNG.b64" > "$ICON_PNG"
fi

# 编译图标资产（Assets.car + 各尺寸图标），并把图标键合并进 Info.plist
xcrun actool MuseWeb/Assets.xcassets \
  --compile "$APP_DIR" \
  --platform iphoneos \
  --minimum-deployment-target 16.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$OUT_DIR/partial-info.plist" >/dev/null

if [ -f "$OUT_DIR/partial-info.plist" ]; then
  /usr/libexec/PlistBuddy -c "Merge $OUT_DIR/partial-info.plist" "$APP_DIR/Info.plist" || true
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP_DIR/Info.plist"

# ad-hoc 签名占位，侧载工具安装时会用个人证书重签
codesign --force --sign - "$APP_DIR" || true

(cd "$OUT_DIR" && zip -qr "Muse-web-unsigned.ipa" Payload)
echo "IPA: $IPA"
ls -lh "$IPA"
unzip -l "$IPA"
