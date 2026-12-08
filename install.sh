#!/usr/bin/env bash
# WindowsTray installer for KDE Plasma 6.
#
# One-liner (no clone needed):
#   curl -fsSL https://raw.githubusercontent.com/seregabitvibecoder2026/windowstray/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/seregabitvibecoder2026/windowstray/main/install.sh | bash -s -- --reinstall
#   curl -fsSL https://raw.githubusercontent.com/seregabitvibecoder2026/windowstray/main/install.sh | bash -s -- --uninstall
#
# From a clone (any working directory):
#   bash path/to/windowstray/install.sh [options]
#
# Options:
#   --reinstall    wipe any previous install (widget, package, env files), then install
#   --uninstall    remove the widget, the package and all env snippets
#   --no-panel     don't add the widget to the panel
#   --no-restart   don't restart plasmashell
#   --local        force the cmake -> ~/.local path even if Nix is available
#   -h, --help     show this help

# Re-exec under bash when started as `sh install.sh`.
if [ -z "${BASH_VERSION:-}" ]; then
    if [ -f "$0" ]; then exec bash "$0" "$@"; fi
    echo "Please run this script with bash: curl -fsSL <url> | bash" >&2
    exit 1
fi

set -euo pipefail

REPO="seregabitvibecoder2026/windowstray"
BRANCH="main"
ID="org.windowstray"
PKG="windowstray"

MODE="install"
ADD_TO_PANEL=1
RESTART=1
FORCE_LOCAL=0

usage() { sed -n '2,18p' "${BASH_SOURCE[0]:-/dev/null}" 2>/dev/null | sed 's/^# \{0,1\}//' || true; }

for a in "$@"; do
    case "$a" in
        --uninstall) MODE="uninstall" ;;
        --reinstall) MODE="reinstall" ;;
        --no-panel) ADD_TO_PANEL=0 ;;
        --no-restart) RESTART=0 ;;
        --local) FORCE_LOCAL=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $a (see --help)" >&2; exit 2 ;;
    esac
done

if [ -t 1 ]; then
    C_B=$'\033[1;34m' C_G=$'\033[1;32m' C_Y=$'\033[1;33m' C_R=$'\033[1;31m' C_0=$'\033[0m'
else
    C_B="" C_G="" C_Y="" C_R="" C_0=""
fi
say()  { printf '%s::%s %s\n' "$C_B" "$C_0" "$*"; }
ok()   { printf '%s OK%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%sWARN%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%sFAIL%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

if [ "$(id -u)" = 0 ]; then
    die "Don't run this as root/sudo: the widget is installed for your user."
fi

QDBUS=""
for q in qdbus6 qdbus-qt6 qdbus; do have "$q" && { QDBUS="$q"; break; }; done

plasma_up() { [ -n "$QDBUS" ] && "$QDBUS" org.kde.plasmashell >/dev/null 2>&1; }
plasma_js() { "$QDBUS" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1" 2>/dev/null | grep -vE 'libEGL|MESA' || true; }

use_nix() { [ "$FORCE_LOCAL" = 0 ] && have nix && { [ -e /etc/NIXOS ] || have nix-env; }; }
nix_new_profile() { [ -e "$HOME/.nix-profile/manifest.json" ]; }

# ---------------------------------------------------------------- source tree
# Use the directory the script lives in if it is a full checkout; otherwise
# (curl | bash, or a lone copy of the script) download the sources.
SRC=""
TMP=""
cleanup() { [ -n "$TMP" ] && rm -rf "$TMP"; }
trap cleanup EXIT

get_sources() {
    local self="${BASH_SOURCE[0]:-}"
    if [ -n "$self" ] && [ -f "$self" ]; then
        local d
        d="$(cd "$(dirname "$self")" && pwd)"
        if [ -f "$d/default.nix" ] && [ -f "$d/CMakeLists.txt" ]; then
            SRC="$d"
            return
        fi
    fi
    say "Downloading sources from github.com/$REPO ($BRANCH)..."
    TMP="$(mktemp -d)"
    local url="https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz"
    if have curl; then
        curl -fsSL "$url" | tar -xz -C "$TMP" --strip-components=1
    elif have wget; then
        wget -qO- "$url" | tar -xz -C "$TMP" --strip-components=1
    else
        die "Need curl or wget to download the sources."
    fi
    [ -f "$TMP/default.nix" ] || die "Download looks broken: $TMP/default.nix is missing."
    SRC="$TMP"
}

# ---------------------------------------------------------------- environment
# Make plasmashell see a QML import dir: right now (systemd user env) and on every login.
write_env() {
    local qmldir="$1"
    mkdir -p "$HOME/.config/plasma-workspace/env" "$HOME/.config/environment.d"
    cat > "$HOME/.config/plasma-workspace/env/windowstray.sh" <<EOF
# added by windowstray/install.sh
export QML_IMPORT_PATH="$qmldir\${QML_IMPORT_PATH:+:\$QML_IMPORT_PATH}"
EOF
    cat > "$HOME/.config/environment.d/60-windowstray.conf" <<EOF
# added by windowstray/install.sh
QML_IMPORT_PATH=$qmldir\${QML_IMPORT_PATH:+:\$QML_IMPORT_PATH}
EOF
    if have systemctl; then
        local cur
        cur="$(systemctl --user show-environment 2>/dev/null | sed -n 's/^QML_IMPORT_PATH=//p')"
        case ":$cur:" in
            *":$qmldir:"*) ;;
            *) systemctl --user set-environment "QML_IMPORT_PATH=$qmldir${cur:+:$cur}" 2>/dev/null || true ;;
        esac
    fi
}

session_has_qml_dir() {
    have systemctl || return 0
    systemctl --user show-environment 2>/dev/null | grep -E '^(QML2?_IMPORT_PATH|NIXPKGS_QT6_QML_IMPORT_PATH)=' | grep -q "$1"
}

# Qt version plasmashell is actually running with (NixOS store path in its memory map).
running_qt_version() {
    local pid
    for pid in $(pgrep -u "$(id -u)" -x '.plasmashell-wr' 2>/dev/null) $(pgrep -u "$(id -u)" -x plasmashell 2>/dev/null); do
        grep -o -m1 'qtbase-[0-9][0-9.]*/lib/libQt6Core' "/proc/$pid/maps" 2>/dev/null \
            | sed 's/qtbase-\([0-9.]*\)\/.*/\1/' && return
    done
}

# Remove every copy of the package from the user's Nix profile, whatever it was named.
nix_remove_pkg() {
    have nix || return 0
    if nix_new_profile; then
        local p
        for p in $(nix --extra-experimental-features nix-command profile list 2>/dev/null \
                   | grep -oE "/nix/store/[a-z0-9]{32}-$PKG-[^ ]*" | sort -u); do
            nix --extra-experimental-features nix-command profile remove "$p" >/dev/null 2>&1 || true
        done
        nix --extra-experimental-features nix-command profile remove "$PKG" >/dev/null 2>&1 || true
    fi
    if have nix-env && nix-env -q 2>/dev/null | grep -q "^$PKG"; then
        nix-env -e "$PKG" >/dev/null 2>&1 || true
    fi
}

# ---------------------------------------------------------------- install
install_nix() {
    local want have_qt
    want="$(nix-instantiate --eval -E '(import <nixpkgs> {}).kdePackages.qtbase.version' 2>/dev/null | tr -d '"' || true)"
    have_qt="$(running_qt_version || true)"
    if [ -n "$want" ] && [ -n "$have_qt" ] && [ "$want" != "$have_qt" ]; then
        warn "Your <nixpkgs> channel has Qt $want but plasmashell runs Qt $have_qt."
        warn "The plugin must match plasmashell. Run 'sudo nixos-rebuild switch' (or update the channel) first, then re-run this script."
        die "Qt version mismatch."
    fi

    say "Building with Nix against <nixpkgs> (Qt ${want:-?})..."
    if nix_new_profile; then
        nix_remove_pkg
        nix --extra-experimental-features nix-command profile install --impure --expr "import $SRC/default.nix {}"
    else
        nix-env -f "$SRC/default.nix" -i "$PKG"
    fi
    ok "Installed into ~/.nix-profile"

    if ! session_has_qml_dir "nix-profile/lib/qt-6/qml"; then
        warn "~/.nix-profile/lib/qt-6/qml is not in plasmashell's QML path, adding it."
        write_env "$HOME/.nix-profile/lib/qt-6/qml"
    fi
}

install_local() {
    have cmake || die "cmake not found. Install the build deps:
    Arch:          sudo pacman -S --needed cmake base-devel qt6-declarative kwindowsystem
    Fedora:        sudo dnf install cmake gcc-c++ qt6-qtdeclarative-devel kf6-kwindowsystem-devel
    Debian/Ubuntu: sudo apt install cmake g++ qt6-declarative-dev libkf6windowsystem-dev
    openSUSE:      sudo zypper in cmake gcc-c++ qt6-declarative-devel kf6-kwindowsystem-devel"

    local build qmldir
    build="$(mktemp -d)"
    qmldir="$HOME/.local/lib/qt6/qml"
    say "Building with cmake..."
    cmake -S "$SRC" -B "$build" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DQML_INSTALL_DIR="$qmldir" >/dev/null \
        || die "cmake could not find Qt6 (Quick, DBus, Widgets) or KF6WindowSystem dev packages."
    cmake --build "$build" --parallel
    cmake --install "$build" >/dev/null
    rm -rf "$build"
    ok "Installed into ~/.local"
    write_env "$qmldir"
}

add_to_panel() {
    plasma_up || { warn "plasmashell is not reachable over D-Bus; add the widget by hand: right-click panel > Add Widgets > WindowsTray"; return; }
    say "Adding the widget to the panel (next to the system tray)..."
    local out
    out="$(plasma_js "
var id = '$ID';
var ps = panels();
var done = false;
for (var i = 0; i < ps.length; ++i) {
    if (ps[i].widgets(id).length) { print('already'); done = true; break; }
}
if (!done) {
    var panel = null;
    for (var i = 0; i < ps.length && !panel; ++i) {
        if (ps[i].widgets('org.kde.plasma.systemtray').length || ps[i].widgets('org.kde.plasma.digitalclock').length) panel = ps[i];
    }
    if (!panel && ps.length) panel = ps[0];
    if (!panel) {
        print('nopanel');
    } else {
        var w = panel.addWidget(id);
        var anchor = panel.widgets('org.kde.plasma.systemtray')[0] || panel.widgets('org.kde.plasma.digitalclock')[0];
        if (anchor) {
            panel.currentConfigGroup = ['General'];
            var order = String(panel.readConfig('AppletOrder', '')).split(';').filter(function (s) { return s.length; });
            if (!order.length) order = String(panel.widgetIds).split(',');
            order = order.filter(function (s) { return s != String(w.id); });
            var pos = order.indexOf(String(anchor.id));
            order.splice(pos < 0 ? order.length : pos, 0, String(w.id));
            panel.writeConfig('AppletOrder', order.join(';'));
        }
        print('added');
    }
}")"
    case "$out" in
        *already*) ok "Widget is already on the panel" ;;
        *added*)   ok "Widget added to the panel" ;;
        *nopanel*) warn "No panel found; add the widget by hand" ;;
        *)         warn "Could not add the widget automatically (${out:-no reply}). Right-click panel > Add Widgets > WindowsTray" ;;
    esac
}

restart_plasma() {
    say "Restarting plasmashell..."
    if have systemctl && systemctl --user is-active -q plasma-plasmashell.service 2>/dev/null; then
        systemctl --user restart plasma-plasmashell.service
    else
        if have kquitapp6; then kquitapp6 plasmashell >/dev/null 2>&1 || true; else pkill -u "$(id -u)" -x plasmashell || true; fi
        sleep 1
        (setsid plasmashell >/dev/null 2>&1 &)
    fi
    local i
    for i in $(seq 1 30); do plasma_up && break; sleep 0.5; done
    ok "plasmashell is up"
}

# Show anything plasmashell logged about the widget after the restart.
check_logs() {
    have journalctl || return 0
    sleep 3
    local errs
    errs="$(journalctl --user -b --since "-20s" --no-pager -o cat 2>/dev/null | grep -iE 'windowstray' | grep -iE 'error|fail|not installed|cannot|unavailable' | tail -n 8 || true)"
    if [ -n "$errs" ]; then
        warn "plasmashell reported problems with the widget:"
        printf '     %s\n' "$errs" >&2
        warn "Send this output to the developer."
    else
        ok "No widget errors in the plasmashell log"
    fi
}

# ---------------------------------------------------------------- uninstall
do_uninstall() {
    if plasma_up; then
        say "Removing the widget from all panels..."
        plasma_js "
var ps = panels();
for (var i = 0; i < ps.length; ++i) { var ws = ps[i].widgets('$ID'); for (var j = 0; j < ws.length; ++j) ws[j].remove(); }" >/dev/null
    fi
    if have nix; then
        say "Removing the Nix package..."
        nix_remove_pkg
    fi
    say "Removing local files..."
    rm -rf "$HOME/.local/share/plasma/plasmoids/$ID" \
           "$HOME/.local/lib/qt6/qml/org/windowstray" \
           "$HOME/.config/plasma-workspace/env/windowstray.sh" \
           "$HOME/.config/environment.d/60-windowstray.conf"
    if [ "$MODE" = "uninstall" ]; then
        [ "$RESTART" = 1 ] && restart_plasma
        ok "WindowsTray removed."
    else
        ok "Previous version removed."
    fi
}

# ---------------------------------------------------------------- main
[ "${XDG_CURRENT_DESKTOP:-}" = "KDE" ] || warn "This doesn't look like KDE Plasma (XDG_CURRENT_DESKTOP=${XDG_CURRENT_DESKTOP:-unset}); continuing anyway."

if [ "$MODE" = "uninstall" ]; then
    do_uninstall
    exit 0
fi
if [ "$MODE" = "reinstall" ]; then
    say "Reinstall: wiping the previous version first"
    do_uninstall
fi

get_sources
if use_nix; then install_nix; else install_local; fi
[ "$ADD_TO_PANEL" = 1 ] && add_to_panel
if [ "$RESTART" = 1 ]; then
    restart_plasma
    check_logs
fi

cat <<'EOF'

  WindowsTray is installed. The sources are no longer needed; you can delete the folder.
  Left click an icon: open the app.  Right click: its menu.  Middle click: secondary action.
  Settings: right-click the arrow > Configure WindowsTray...
  Uninstall: curl -fsSL https://raw.githubusercontent.com/seregabitvibecoder2026/windowstray/main/install.sh | bash -s -- --uninstall
EOF
