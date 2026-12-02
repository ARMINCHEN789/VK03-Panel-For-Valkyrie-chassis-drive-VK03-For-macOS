#!/bin/bash
# Install the local metrics exporter as a per-user LaunchAgent.
# User space only: no root, no kext, no EFI / OpenCore changes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$HOME/Library/Application Support/VK03Panel"
BINARY="$DEST/VK03MetricsExporter"
PLIST="$HOME/Library/LaunchAgents/local.codex.VK03Panel.Metrics.plist"
LABEL="local.codex.VK03Panel.Metrics"

mkdir -p "$DEST" "$HOME/Library/LaunchAgents"

echo "Building $BINARY"
xcrun swiftc -O -swift-version 5 -framework IOKit \
    "$ROOT/tools/VK03MetricsExporter.swift" -o "$BINARY"

cat > "$PLIST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$BINARY</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>ProcessType</key>
	<string>Background</string>
	<key>StandardOutPath</key>
	<string>$DEST/metrics-exporter.log</string>
	<key>StandardErrorPath</key>
	<string>$DEST/metrics-exporter-error.log</string>
</dict>
</plist>
XML

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed and started $LABEL"
