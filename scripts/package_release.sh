#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LumaQuota"
BUNDLE_ID="dev.lumaquota.app"
VERSION="1.1.0"

DIST_DIR="$ROOT_DIR/dist"
RELEASE_DIR="$ROOT_DIR/release"
BUILD_TMP="$ROOT_DIR/.build/universal"
STAGE_APP="$BUILD_TMP/$APP_NAME.app"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
SDK_PATH="$(xcrun --show-sdk-path)"

rm -rf "$BUILD_TMP"
mkdir -p "$BUILD_TMP" "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Resources"

SWIFT_FILES=()
while IFS= read -r file; do
  SWIFT_FILES+=("$file")
done < <(find "$ROOT_DIR/Sources/LumaQuota" -name '*.swift' | sort)

COMMON_FLAGS=(
  -O
  -parse-as-library
  -sdk "$SDK_PATH"
  -module-name LumaQuota
  -framework AppKit
  -framework SwiftUI
  -framework Combine
  -framework CFNetwork
  -framework QuartzCore
  -framework Security
  -framework ServiceManagement
)

echo "==> [1/6] Compiling arm64 release slice..."
swiftc "${SWIFT_FILES[@]}" "${COMMON_FLAGS[@]}" -target arm64-apple-macosx14.0 -o "$BUILD_TMP/${APP_NAME}-arm64"

echo "==> [2/6] Compiling x86_64 release slice..."
swiftc "${SWIFT_FILES[@]}" "${COMMON_FLAGS[@]}" -target x86_64-apple-macosx14.0 -o "$BUILD_TMP/${APP_NAME}-x86_64"

echo "==> [3/6] Merging Universal binary (arm64 + x86_64)..."
lipo -create "$BUILD_TMP/${APP_NAME}-arm64" "$BUILD_TMP/${APP_NAME}-x86_64" -output "$STAGE_APP/Contents/MacOS/$APP_NAME"
strip -x "$STAGE_APP/Contents/MacOS/$APP_NAME"
chmod +x "$STAGE_APP/Contents/MacOS/$APP_NAME"

echo "==> [4/6] Generating AppIcon.icns..."
ICON_PNG="$BUILD_TMP/icon_1024.png"
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/make_icon.swift" "$ICON_PNG"

for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z "$sz2" "$sz2" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$STAGE_APP/Contents/Resources/AppIcon.icns"

echo "==> [5/6] Writing Info.plist & ad-hoc signing..."
cat > "$STAGE_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.developer-tools</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>LumaQuota 需要调用“终端”来执行各 AI 平台的官方 CLI 登录命令。</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright © 2026 LumaQuota Contributors. MIT License.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

codesign --force --sign - "$STAGE_APP"

echo "==> [6/6] Promoting dist bundle & packaging Universal DMG / ZIP..."
mkdir -p "$DIST_DIR" "$RELEASE_DIR"
rm -rf "$APP_BUNDLE"
mv "$STAGE_APP" "$APP_BUNDLE"

DMG_STAGE="$BUILD_TMP/dmg_stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/$APP_NAME.app"
ln -s /Applications "$DMG_STAGE/Applications"

cat > "$DMG_STAGE/使用说明.txt" <<'EOF'
LumaQuota v1.1.0 — 多平台多账号 AI 订阅额度悬浮监控工具 (macOS 14+ Universal)

【安装方式】
1. 将 LumaQuota.app 拖入右侧 Applications 文件夹。
2. 首次打开若 macOS 提示"无法验证开发者"，请右键点击 LumaQuota.app -> 打开，或在终端执行：
   xattr -cr /Applications/LumaQuota.app

【核心交互】
- 随平台生长的同心圆：1~4 环动态变大（上限 4 环，超出部分仍在展开卡片中完整展示）。
- 单轨双层透明度：实色渐变 = 5h 短期额度，半透明底色 = 周额度。
- 背后毛玻璃抽屉：多环模式下鼠标划过任意圆环，圆球背后丝滑滑出独立毛玻璃抽屉展示详细 5h / 周额度与倒计时；移入圆心可查看全部平台概览。
- 贴边自动隐身：拖动浮窗至屏幕左/右边缘自动缩进为 14pt 半透明状态条（按启用平台数等分占满竖条），鼠标移入自动液态弹出。
- 自定义低额度报警：可在设置中分别设定周额度 / 5h 额度阈值，触发红光呼吸闪烁提醒，点击或移入查看自动关闭。
EOF

DMG_TMP="$BUILD_TMP/${APP_NAME}-macOS-Universal.dmg"
ZIP_TMP="$BUILD_TMP/${APP_NAME}-macOS-Universal.zip"
DMG_OUT="$RELEASE_DIR/${APP_NAME}-macOS-Universal.dmg"
ZIP_OUT="$RELEASE_DIR/${APP_NAME}-macOS-Universal.zip"

hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_TMP" >/dev/null
(cd "$DIST_DIR" && ditto -c -k --sequesterRsrc --keepParent "$APP_NAME.app" "$ZIP_TMP")
mv -f "$DMG_TMP" "$DMG_OUT"
mv -f "$ZIP_TMP" "$ZIP_OUT"

echo ""
echo "Build complete!"
lipo -info "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
ls -lh "$DMG_OUT" "$ZIP_OUT"
