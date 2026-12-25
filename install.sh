#!/bin/bash
# Installs MPC Element Control, and starts it now and at every login. Needs nothing but macOS.
# Works from a release as well as from the source folder, after `make`.
set -euo pipefail

BUILT="mpc-element-control"
NAME="MPC Element Control"  # shown in System Settings > Login Items
LABEL="local.mpc-element-control"
FOLDER="${HOME:?}/Library/Application Support/$NAME"
AGENT="${HOME:?}/Library/LaunchAgents/$LABEL.plist"

usage() {
    echo "usage: bash install.sh          install or update, and start at every login"
    echo "       bash install.sh remove   stop and uninstall"
}

stop_app() {
    launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
    pkill -f "/$BUILT( |\$)" || true  # a copy started by hand
    for _ in {1..50}; do  # it turns the lights off before it exits
        pgrep -f "$FOLDER/$NAME" > /dev/null || pgrep -f "/$BUILT( |\$)" > /dev/null || return 0
        sleep 0.1
    done
}

# macOS marks downloaded files and refuses to run them unless Apple has checked them, which costs a paid developer
# account. Whether to trust this program anyway is up to the person installing it.
confirm_download() {
    xattr -p com.apple.quarantine "$BUILT" > /dev/null 2>&1 || return 0
    echo "macOS marked this program as downloaded, and Apple has not checked it. macOS will not run it like this."
    echo "Continue only if you got it from https://github.com/kmutafchiev/mpc-element-control/releases and trust it."
    local answer=""
    read -r -p "Remove the mark from the installed copy and continue? [y/N] " answer || true
    case "$answer" in
        [yY] | [yY][eE][sS]) ;;
        *) echo "Nothing was installed."; exit 1 ;;
    esac
}

remove_app() {
    stop_app
    rm -f "${AGENT:?}" "${FOLDER:?}/${NAME:?}"
    rmdir "$FOLDER" 2>/dev/null || true
    echo "Removed. The Live device is yours to delete."
}

install_app() {
    if [ "$(uname -m)" != arm64 ]; then
        echo "This app is for Macs with Apple silicon. On an Intel Mac, use Akai's driver."
        exit 1
    fi
    [ -x "$BUILT" ] || { echo "$BUILT is missing. In the source folder, run make first."; exit 1; }
    confirm_download

    stop_app
    mkdir -p "$FOLDER" "$(dirname "$AGENT")"
    cp "$BUILT" "$FOLDER/$NAME.new"
    xattr -d com.apple.quarantine "$FOLDER/$NAME.new" 2>/dev/null || true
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
    echo "Installed and started. It will start at every login."
}

cd "$(dirname "$0")"
case "$#:${1:-}" in
    0:) install_app ;;
    1:remove) remove_app ;;
    *) usage; exit 2 ;;
esac
