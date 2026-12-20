#!/bin/bash
# 编译并打包成 MemLens.app,可拖进「应用程序」
set -euo pipefail
cd "$(dirname "$0")"
VERSION="0.1.0"
# 编译产物放在项目目录之外,避免 iCloud 同步拖慢编译
BUILD_DIR="${MEMLENS_BUILD_DIR:-$HOME/Library/Caches/memlens-build}"
swift build -c release --scratch-path "$BUILD_DIR"
BIN_DIR="$(swift build -c release --scratch-path "$BUILD_DIR" --show-bin-path)"

# 先在临时目录里组装并签名(iCloud / File Provider 加的扩展属性会让 codesign 报错),签完再拷回来
OUT=MemLens.app
STAGE="$(mktemp -d)"
APP="$STAGE/MemLens.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MemLens" "$APP/Contents/MacOS/MemLens"

ICON_KEY=""
if [ -f Resources/AppIcon.png ]; then
  ICONSET="$STAGE/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 0)
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MemLens</string>
  <key>CFBundleIdentifier</key><string>local.memlens</string>
  <key>CFBundleName</key><string>MemLens</string>
  $ICON_KEY
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
xattr -cr "$APP"
# MemLens 不需要「完全磁盘访问权限」,临时签名就够用;想用固定证书:
#   MEMLENS_SIGN_IDENTITY="<证书 SHA-1>" ./make_app.sh
SIGN_ID="${MEMLENS_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_ID" "$APP"

rm -rf "$OUT"
ditto --norsrc --noextattr "$APP" "$OUT"
rm -rf "$STAGE"
echo "完成: $(pwd)/$OUT  (版本 $VERSION, build $BUILD)"
