#!/bin/bash
# Installs MPC Element Control, and starts it now and at every login. Run it again after rebuilding.
#   ./install.sh          install or update
#   ./install.sh remove   undo
set -euo pipefail
cd "$(dirname "$0")"

BUILT="mpc-element-control"
NAME="MPC Element Control"  # shown in System Settings > Login Items
LABEL="local.mpc-element-control"
FOLDER="$HOME/Library/Application Support/$NAME"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

stop_app() {
    launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
    pkill -f "/$BUILT( |\$)" || true  # a copy started by hand
    for _ in {1..50}; do  # it turns the lights off before it exits
        pgrep -f "$FOLDER/$NAME" > /dev/null || pgrep -f "/$BUILT( |\$)" > /dev/null || return 0
        sleep 0.1
    done
}

if [ "${1:-}" = remove ]; then
    stop_app
    rm -f "$AGENT" "$FOLDER/$NAME"
    rmdir "$FOLDER" 2>/dev/null || true
    echo "Removed."
    exit
fi

[ -x "$BUILT" ] || { echo "Run make first."; exit 1; }
stop_app
mkdir -p "$FOLDER" "$(dirname "$AGENT")"
cp "$BUILT" "$FOLDER/$NAME.new"
mv -f "$FOLDER/$NAME.new" "$FOLDER/$NAME"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array><string>$FOLDER/$NAME</string></array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict><key>SuccessfulExit</key><false/></dict>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
PLIST
plutil -lint -s "$AGENT"
launchctl bootstrap "gui/$UID" "$AGENT"
echo "Installed and started."
