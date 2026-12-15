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

# 简体中文本地化：系统文件选择/权限菜单跟随中文
cp -R MuseWeb/zh-Hans.lproj "$APP_DIR/zh-Hans.lproj"
test -d "$APP_DIR/zh-Hans.lproj"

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

# 兜底：直接把奶龙图标 PNG 塞进 .app 并写 CFBundleIcons，确保图标资产在包内
cp "$ICON_PNG" "$APP_DIR/AppIcon1024.png"
cp "$ICON_PNG" "$APP_DIR/AppIcon60x60@2x.png"
cp "$ICON_PNG" "$APP_DIR/AppIcon60x60@3x.png"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons" "$APP_DIR/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons dict" "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon dict" "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles array" "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:0 string AppIcon60x60" "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName string AppIcon" "$APP_DIR/Info.plist"
# 验证图标资产存在，缺失直接失败不产出空白图标包
test -f "$APP_DIR/AppIcon1024.png"
ls -lh "$APP_DIR"

# ad-hoc 签名占位，侧载工具安装时会用个人证书重签
codesign --force --sign - "$APP_DIR" || true

(cd "$OUT_DIR" && zip -qr "Muse-web-unsigned.ipa" Payload)
echo "IPA: $IPA"
ls -lh "$IPA"
unzip -l "$IPA"
