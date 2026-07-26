#!/bin/bash
# NetSpeed 卸载脚本
set -e
launchctl bootout "gui/$(id -u)/com.user.netspeed" 2>/dev/null || true
pkill -f "NetSpeed.app/Contents/MacOS/NetSpeed" 2>/dev/null || true
rm -rf "$HOME/Applications/NetSpeed.app"
rm -f "$HOME/Library/LaunchAgents/com.user.netspeed.plist"
echo "✅ NetSpeed 已卸载干净"
