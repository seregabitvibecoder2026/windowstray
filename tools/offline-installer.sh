#!/usr/bin/env bash
# WindowsTray offline installer (self-contained, no internet needed).
#
#   bash windowstray-offline-install.sh            wipe any old version, install, add to panel
#   bash windowstray-offline-install.sh --uninstall
#
# Options: --no-panel  --no-restart  --uninstall  -h
#
# Contains a prebuilt plugin (Qt @BUILT_QT@, KF6) and the full sources as a fallback.

if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi
set -euo pipefail

ID="org.windowstray"
PKG="windowstray"
BUILT_QT="@BUILT_QT@"
SELF="$(readlink -f "${BASH_SOURCE[0]}")"

MODE="install"; ADD_TO_PANEL=1; RESTART=1
for a in "$@"; do
    case "$a" in
        --uninstall) MODE="uninstall" ;;
        --no-panel) ADD_TO_PANEL=0 ;;
        --no-restart) RESTART=0 ;;
        -h|--help) sed -n '2,9p' "$SELF" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $a" >&2; exit 2 ;;
    esac
done

if [ -t 1 ]; then B=$'\033[1;34m' G=$'\033[1;32m' Y=$'\033[1;33m' R=$'\033[1;31m' N=$'\033[0m'; else B= G= Y= R= N=; fi
say()  { printf '%s::%s %s\n' "$B" "$N" "$*"; }
ok()   { printf '%s OK%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%sWARN%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%sFAIL%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

[ "$(id -u)" != 0 ] || die "Run it as your normal user, not root/sudo."

QML_DIR="$HOME/.local/lib/qt6/qml"
PLASMOID_DIR="$HOME/.local/share/plasma/plasmoids"

QDBUS=""
for q in qdbus6 qdbus-qt6 qdbus; do have "$q" && { QDBUS="$q"; break; }; done
plasma_up() { [ -n "$QDBUS" ] && "$QDBUS" org.kde.plasmashell >/dev/null 2>&1; }
plasma_js() { "$QDBUS" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1" 2>/dev/null | grep -vE 'libEGL|MESA' || true; }

TMP=""
trap '[ -n "$TMP" ] && { chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP"; }' EXIT

# ------------------------------------------------------------------ cleanup
wipe_old() {
    if plasma_up; then
        say "Removing old widget from panels..."
        plasma_js "var ps = panels(); for (var i = 0; i < ps.length; ++i) { var ws = ps[i].widgets('$ID'); for (var j = 0; j < ws.length; ++j) ws[j].remove(); }" >/dev/null
    fi
    if have nix; then
        if [ -e "$HOME/.nix-profile/manifest.json" ]; then
            local p
            for p in $(nix --extra-experimental-features nix-command profile list 2>/dev/null | grep -oE "/nix/store/[a-z0-9]{32}-$PKG-[^ ]*" | sort -u); do
                nix --extra-experimental-features nix-command profile remove "$p" >/dev/null 2>&1 || true
            done
            nix --extra-experimental-features nix-command profile remove "$PKG" >/dev/null 2>&1 || true
        fi
        if have nix-env && nix-env -q 2>/dev/null | grep -q "^$PKG"; then
            say "Removing old Nix package..."
            nix-env -e "$PKG" >/dev/null 2>&1 || true
        fi
    fi
    rm -rf "$PLASMOID_DIR/$ID" "$QML_DIR/org/windowstray" \
           "$HOME/.local/lib/qt-6/qml/org/windowstray" \
           "$HOME/.config/plasma-workspace/env/windowstray.sh" \
           "$HOME/.config/environment.d/60-windowstray.conf"
    ok "Old version removed (if there was one)"
}

# ------------------------------------------------------------------ env
write_env() {
    mkdir -p "$HOME/.config/plasma-workspace/env" "$HOME/.config/environment.d"
    cat > "$HOME/.config/plasma-workspace/env/windowstray.sh" <<EOF
# added by windowstray installer
export QML_IMPORT_PATH="$QML_DIR\${QML_IMPORT_PATH:+:\$QML_IMPORT_PATH}"
EOF
    cat > "$HOME/.config/environment.d/60-windowstray.conf" <<EOF
# added by windowstray installer
QML_IMPORT_PATH=$QML_DIR\${QML_IMPORT_PATH:+:\$QML_IMPORT_PATH}
EOF
    # current session: systemd user env (plasmashell service) and our own env (manual restart)
    local cur=""
    if have systemctl; then
        cur="$(systemctl --user show-environment 2>/dev/null | sed -n 's/^QML_IMPORT_PATH=//p' || true)"
        case ":$cur:" in
            *":$QML_DIR:"*) ;;
            *) systemctl --user set-environment "QML_IMPORT_PATH=$QML_DIR${cur:+:$cur}" 2>/dev/null || true ;;
        esac
    fi
    case ":${QML_IMPORT_PATH:-}:" in *":$QML_DIR:"*) ;; *) export QML_IMPORT_PATH="$QML_DIR${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}" ;; esac
}

# Qt version plasmashell runs with, e.g. "6.11"
running_qt() {
    local pid
    for pid in $(pgrep -u "$(id -u)" -x '.plasmashell-wr' 2>/dev/null) $(pgrep -u "$(id -u)" -x plasmashell 2>/dev/null); do
        grep -oE -m1 'libQt6Gui\.so\.6\.[0-9]+' "/proc/$pid/maps" 2>/dev/null | sed 's/.*\.so\.//' && return 0
    done
    return 1
}

# true if version $1 >= $2 (major.minor)
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]; }

# ------------------------------------------------------------------ install
install_prebuilt() {
    say "Installing prebuilt files..."
    mkdir -p "$PLASMOID_DIR" "$QML_DIR/org/windowstray"
    cp -r "$TMP/prebuilt/plasmoid/$ID" "$PLASMOID_DIR/$ID"
    cp -r "$TMP/prebuilt/qml/org/windowstray/private" "$QML_DIR/org/windowstray/private"
    chmod -R u+w "$PLASMOID_DIR/$ID" "$QML_DIR/org/windowstray"
    ok "Installed into ~/.local"
}

install_from_source() {
    local build
    build="$(mktemp -d)"
    if have cmake && cmake -S "$TMP/src" -B "$build" -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DQML_INSTALL_DIR="$QML_DIR" >/dev/null 2>&1; then
        say "Building from bundled sources with cmake..."
        cmake --build "$build" --parallel >/dev/null
        cmake --install "$build" >/dev/null
    elif have nix-build; then
        say "Building from bundled sources with Nix..."
        local out
        out="$(nix-build "$TMP/src/default.nix" --no-out-link)" || die "nix-build failed."
        mkdir -p "$PLASMOID_DIR" "$QML_DIR/org/windowstray"
        cp -r "$out/share/plasma/plasmoids/$ID" "$PLASMOID_DIR/$ID"
        cp -r "$out/lib/qt-6/qml/org/windowstray/private" "$QML_DIR/org/windowstray/private"
        chmod -R u+w "$PLASMOID_DIR/$ID" "$QML_DIR/org/windowstray"
    else
        die "Can't build: need cmake + Qt6/KF6WindowSystem dev packages, or Nix."
    fi
    rm -rf "$build"
    ok "Built and installed into ~/.local"
}

add_to_panel() {
    plasma_up || { warn "plasmashell not reachable; add it by hand: right-click panel > Add Widgets > WindowsTray"; return; }
    say "Adding the widget to the panel (before the system tray)..."
    local out
    out="$(plasma_js "
var id = '$ID', ps = panels(), panel = null;
for (var i = 0; i < ps.length && !panel; ++i)
    if (ps[i].widgets('org.kde.plasma.systemtray').length || ps[i].widgets('org.kde.plasma.digitalclock').length) panel = ps[i];
if (!panel && ps.length) panel = ps[0];
if (!panel) { print('nopanel'); } else {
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
}")"
    case "$out" in
        *added*) ok "Widget added to the panel" ;;
        *) warn "Couldn't add automatically (${out:-no reply}). Right-click panel > Add Widgets > WindowsTray" ;;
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
}

check_logs() {
    have journalctl || return 0
    sleep 3
    local errs
    errs="$(journalctl --user -b --since "-25s" --no-pager -o cat 2>/dev/null | grep -i 'windowstray' | grep -iE 'error|fail|not installed|cannot|unavailable|incompatible' | tail -n 8 || true)"
    if [ -n "$errs" ]; then
        warn "plasmashell reported problems with the widget:"
        printf '     %s\n' "$errs" >&2
    else
        ok "No widget errors in the plasmashell log"
    fi
}

# ------------------------------------------------------------------ main
wipe_old
if [ "$MODE" = "uninstall" ]; then
    [ "$RESTART" = 1 ] && restart_plasma
    ok "WindowsTray removed."
    exit 0
fi

say "Unpacking..."
TMP="$(mktemp -d)"
sed -n '/^__WINDOWSTRAY_PAYLOAD__$/,$p' "$SELF" | tail -n +2 | base64 -d | tar -xz -C "$TMP" \
    || die "The installer file is damaged (payload didn't unpack). Copy it again."

QT="$(running_qt || true)"
if [ -z "$QT" ] || ver_ge "$QT" "$BUILT_QT"; then
    install_prebuilt
else
    warn "plasmashell runs Qt $QT, the prebuilt plugin needs Qt >= $BUILT_QT; building from source instead."
    install_from_source
fi
write_env

[ "$ADD_TO_PANEL" = 1 ] && add_to_panel
if [ "$RESTART" = 1 ]; then
    restart_plasma
    check_logs
fi

cat <<'EOF'

  WindowsTray is installed. You can delete this installer file.
  Left click an icon: open the app.  Right click: its menu.  Middle click: secondary action.
  Settings: right-click the arrow > Configure WindowsTray...
  Uninstall: bash windowstray-offline-install.sh --uninstall
EOF
exit 0
__WINDOWSTRAY_PAYLOAD__
