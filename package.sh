#!/bin/bash
# Packs what a user needs into dist/, ready for a release. Run `make` first.   ./package.sh 1.2.3
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: ./package.sh 1.2.3"; exit 2; }

NAME="MPC-Element-Control-$VERSION"
OUT="dist/$NAME"
[ ! -e "$OUT" ] || { echo "$OUT exists already. Delete it to pack this version again."; exit 1; }
mkdir -p "$OUT/Live device"
cp mpc-element-control install.sh LICENSE "$OUT/"
cp "live-device/MPC Element.amxd" live-device/mpc-element-panel.js live-device/mpc-element-link.js "$OUT/Live device/"
sed "s/@VERSION@/$VERSION/" release/README.txt > "$OUT/README.txt"
xattr -cr "$OUT"
(cd dist && zip -q -r -X "$NAME.zip" "$NAME" && shasum -a 256 "$NAME.zip" > "$NAME.zip.sha256")
cat "$OUT.zip.sha256"
