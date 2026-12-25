#!/bin/bash
# Runs all tests. Needs nothing but macOS, Xcode's command line tools and python3; the Element is not used.
cd "$(dirname "$0")"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
APP=${APP:-../app}
clang -fobjc-arc -g -Wall -fsanitize=address,undefined -fno-sanitize-recover=undefined -I "$APP" \
  -framework Foundation -framework CoreMIDI -framework IOKit -framework IOUSBHost app_test.m $(ls "$APP"/*.m | grep -v /main.m) -o "$T/app" > "$T/build.txt" 2>&1 & B=$!
python3 device_test.py > "$T/device.txt" 2>&1 & D=$!
# Node comes with Ableton Live Suite, inside Max.
NODE=$(command -v node || ls "/Applications/"*"/Contents/App-Resources/Max/Max.app/Contents/Resources/C74/packages/Node for Max/source/bin/osx/node/node" 2>/dev/null | head -1)
{ if [ -n "$NODE" ]; then "$NODE" link_test.js "${LINK:-../live-device/mpc-element-link.js}"; else echo "link: SKIPPED, Node was not found"; [ -z "$REQUIRE_ALL" ]; fi; } > "$T/link.txt" 2>&1 & L=$!
cat panel_shim.js "${PANEL:-../live-device/mpc-element-panel.js}" panel_test.js > "$T/panel.js"
osascript -l JavaScript "$T/panel.js" > "$T/panel.txt" 2>&1; bad=0
grep -v '^FACTORY' "$T/panel.txt"; grep -q '^panel: .* 0 failed$' "$T/panel.txt" || bad=1
sed -n 's/^FACTORY //p' "$T/panel.txt" > "$T/factory.json"
if wait $B; then cat "$T/build.txt"; "$T/app" "$T/factory.json" 2>&1 || bad=1; else cat "$T/build.txt"; bad=1; fi
wait $L || bad=1; cat "$T/link.txt"
./install_test.sh || bad=1
wait $D || bad=1; sed 's/^/device: /' "$T/device.txt" | grep -E 'Ran|OK|FAIL|Error'
[ $bad = 0 ] && echo "All tests passed." || echo "Some tests FAILED."; exit $bad
