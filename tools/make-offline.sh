#!/usr/bin/env bash
# Builds dist/windowstray-offline-install.sh: one self-contained file with the
# prebuilt plugin + plasmoid + sources. Copy it to any machine and run it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/dist/windowstray-offline-install.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo ":: building with nix..."
RESULT="$(nix-build "$ROOT/default.nix" --no-out-link)"
QT="$(nix-instantiate --eval -E '(import <nixpkgs> {}).kdePackages.qtbase.version' | tr -d '"' | cut -d. -f1,2)"

mkdir -p "$WORK/payload/prebuilt/plasmoid" "$WORK/payload/prebuilt/qml" "$WORK/payload/src"
cp -r "$RESULT/share/plasma/plasmoids/org.windowstray" "$WORK/payload/prebuilt/plasmoid/"
cp -r "$RESULT/lib/qt-6/qml/org" "$WORK/payload/prebuilt/qml/"
(cd "$ROOT" && cp -r CMakeLists.txt default.nix src package LICENSE README.md "$WORK/payload/src/")

mkdir -p "$ROOT/dist"
sed "s/@BUILT_QT@/$QT/g" "$ROOT/tools/offline-installer.sh" > "$OUT"
chmod -R u+w "$WORK/payload"
tar -C "$WORK/payload" --owner=0 --group=0 -czf - . | base64 -w 76 >> "$OUT"
chmod +x "$OUT"
echo ":: done: $OUT ($(du -h "$OUT" | cut -f1), prebuilt for Qt >= $QT)"
