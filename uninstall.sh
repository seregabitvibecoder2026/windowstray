#!/usr/bin/env bash
# Removes WindowsTray: panel widgets, installed files, env snippets.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ID="org.windowstray"
have() { command -v "$1" >/dev/null 2>&1; }
say()  { printf '\033[1;34m::\033[0m %s\n' "$*"; }

q=""
for c in qdbus6 qdbus-qt6 qdbus; do have "$c" && { q="$c"; break; }; done
if [ -n "$q" ] && "$q" org.kde.plasmashell >/dev/null 2>&1; then
    say "Убираю виджет с панелей…"
    "$q" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
var ps = panels();
for (var i = 0; i < ps.length; ++i) { var ws = ps[i].widgets('$ID'); for (var j = 0; j < ws.length; ++j) ws[j].remove(); }
" >/dev/null 2>&1
fi

if have nix; then
    say "Удаляю из nix-профиля…"
    if [ -e "$HOME/.nix-profile/manifest.json" ]; then
        nix --extra-experimental-features nix-command profile remove windowstray 2>/dev/null
    else
        nix-env -e windowstray 2>/dev/null
    fi
fi

say "Удаляю локальные файлы…"
rm -rf "$HOME/.local/share/plasma/plasmoids/$ID" \
       "$HOME/.local/lib/qt6/qml/org/windowstray" \
       "$HOME/.config/plasma-workspace/env/windowstray.sh" \
       "$HOME/.config/environment.d/60-windowstray.conf" \
       "$DIR/build"

if have systemctl && systemctl --user is-active -q plasma-plasmashell.service 2>/dev/null; then
    say "Перезапускаю plasmashell…"
    systemctl --user restart plasma-plasmashell.service
fi
say "Удалено."
