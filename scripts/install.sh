#!/bin/bash
# NetSpeed 一键安装脚本 (macOS only)
# 编译 -> 打包 .app -> ad-hoc 签名 -> LaunchAgent 开机自启
set -e

SRC_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HOME/Applications/NetSpeed.app"
PLIST="$HOME/Library/LaunchAgents/com.user.netspeed.plist"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "❌ 仅支持 macOS"; exit 1
fi

echo "==> 编译 netspeed.swift ..."
TMP_BIN="$(mktemp -d)/NetSpeed"
swiftc -O -o "$TMP_BIN" "$SRC_DIR/netspeed.swift"

echo "==> 打包 NetSpeed.app ..."
# 先停掉旧实例
launchctl bootout "gui/$(id -u)/com.user.netspeed" 2>/dev/null || true
pkill -f "NetSpeed.app/Contents/MacOS/NetSpeed" 2>/dev/null || true
sleep 1

mkdir -p "$APP/Contents/MacOS"
cp "$TMP_BIN" "$APP/Contents/MacOS/NetSpeed"
chmod +x "$APP/Contents/MacOS/NetSpeed"

cat > "$APP/Contents/Info.plist" <<'PLIST_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>NetSpeed</string>
    <key>CFBundleDisplayName</key>
    <string>NetSpeed</string>
    <key>CFBundleIdentifier</key>
    <string>com.user.netspeed</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleExecutable</key>
    <string>NetSpeed</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST_EOF

codesign --force --deep --sign - "$APP"

echo "==> 配置开机自启 LaunchAgent ..."
mkdir -p "$(dirname "$PLIST")"
cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.user.netspeed</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP/Contents/MacOS/NetSpeed</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
PLIST_EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST"

sleep 2
if pgrep -f "NetSpeed.app/Contents/MacOS/NetSpeed" >/dev/null; then
  echo "✅ 安装完成！菜单栏右上角应已显示实时网速（形如 ↓1.2M ↑340K）"
else
  echo "⚠️ 进程未检测到，请手动执行: open \"$APP\""
fi
