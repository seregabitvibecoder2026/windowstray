#!/usr/bin/env bash
# WindowsTray installer: builds the plasmoid, installs it, drops it into your panel.
#
#   ./install.sh               build + install + add to panel + restart plasmashell
#   ./install.sh --no-panel    don't touch the panel layout
#   ./install.sh --no-restart  don't restart plasmashell
#   ./install.sh --local       force the non-Nix path (cmake → ~/.local) even if nix exists
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ID="org.windowstray"
ADD_TO_PANEL=1
RESTART=1
FORCE_LOCAL=0

for a in "$@"; do
    case "$a" in
        --no-panel) ADD_TO_PANEL=0 ;;
        --no-restart) RESTART=0 ;;
        --local) FORCE_LOCAL=1 ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1;34m::\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m✓\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31m✗\033[0m  %s\n' "$*" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

qdbus_bin() {
    for q in qdbus6 qdbus-qt6 qdbus; do have "$q" && { echo "$q"; return; }; done
    return 1
}

[ "${XDG_CURRENT_DESKTOP:-}" = "KDE" ] || warn "Похоже, это не KDE Plasma (XDG_CURRENT_DESKTOP=${XDG_CURRENT_DESKTOP:-?}). Продолжаю всё равно."

# --------------------------------------------------------------------- install
install_nix() {
    say "Собираю через Nix (используется <nixpkgs> — тот же Qt, что у plasmashell)…"
    if [ -e "$HOME/.nix-profile/manifest.json" ]; then
        # new-style `nix profile`
        nix --extra-experimental-features nix-command profile remove windowstray >/dev/null 2>&1 || true
        nix --extra-experimental-features nix-command profile install --impure --expr "import $DIR/default.nix {}"
    else
        nix-env -f "$DIR/default.nix" -i
    fi
    ok "Установлено в ~/.nix-profile"

    # NixOS puts ~/.nix-profile/lib/qt-6/qml into the session's QML path; check anyway.
    if have systemctl && ! systemctl --user show-environment 2>/dev/null | grep -q 'nix-profile/lib/qt-6/qml'; then
        warn "~/.nix-profile/lib/qt-6/qml нет в QML_IMPORT_PATH сессии — прописываю."
        write_env "$HOME/.nix-profile/lib/qt-6/qml"
    fi
}

install_local() {
    have cmake || die "Нужен cmake. Arch: sudo pacman -S cmake qt6-declarative kwindowsystem extra-cmake-modules
  Fedora: sudo dnf install cmake gcc-c++ qt6-qtdeclarative-devel kf6-kwindowsystem-devel
  Debian/Ubuntu: sudo apt install cmake g++ qt6-declarative-dev libkf6windowsystem-dev
  openSUSE: sudo zypper in cmake gcc-c++ qt6-declarative-devel kf6-kwindowsystem-devel"

    local build="$DIR/build"
    local qmldir="$HOME/.local/lib/qt6/qml"
    say "Собираю через cmake…"
    cmake -S "$DIR" -B "$build" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$HOME/.local" \
        -DQML_INSTALL_DIR="$qmldir" >/dev/null \
        || die "cmake не нашёл зависимости (Qt6 Quick/DBus/Widgets, KF6WindowSystem). Подсказка: ./install.sh --help"
    cmake --build "$build" --parallel
    cmake --install "$build" >/dev/null
    ok "Установлено в ~/.local"
    write_env "$qmldir"
}

# Make plasmashell see a QML import dir: now (systemd user env) and on every login.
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
            *) systemctl --user set-environment "QML_IMPORT_PATH=$qmldir${cur:+:$cur}" || true ;;
        esac
    fi
}

if [ "$FORCE_LOCAL" = 0 ] && have nix && { [ -e /etc/NIXOS ] || have nix-env; }; then
    install_nix
else
    install_local
fi

# ----------------------------------------------------------------------- panel
add_to_panel() {
    local q
    q="$(qdbus_bin)" || { warn "qdbus не найден — добавь виджет вручную: ПКМ по панели → Добавить виджеты → WindowsTray"; return; }
    "$q" org.kde.plasmashell >/dev/null 2>&1 || { warn "plasmashell не запущен — пропускаю добавление на панель"; return; }

    say "Добавляю виджет на панель (перед системным треем/часами)…"
    local out
    out="$("$q" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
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
}" 2>/dev/null | grep -vE 'libEGL|MESA' || true)"
    case "$out" in
        *already*) ok "Виджет уже на панели" ;;
        *added*)   ok "Виджет добавлен на панель" ;;
        *nopanel*) warn "Панелей не нашёл — добавь виджет вручную" ;;
        *)         warn "Не получилось добавить автоматически: ${out:-нет ответа}. Добавь вручную: ПКМ по панели → Добавить виджеты → WindowsTray" ;;
    esac
}

restart_plasma() {
    say "Перезапускаю plasmashell…"
    if have systemctl && systemctl --user is-active -q plasma-plasmashell.service 2>/dev/null; then
        systemctl --user restart plasma-plasmashell.service
    else
        if have kquitapp6; then kquitapp6 plasmashell >/dev/null 2>&1 || true; else pkill -x plasmashell || true; fi
        sleep 1
        (setsid plasmashell >/dev/null 2>&1 &)
    fi
    ok "Готово"
}

[ "$ADD_TO_PANEL" = 1 ] && add_to_panel
[ "$RESTART" = 1 ] && restart_plasma

cat <<'EOF'

  WindowsTray установлен.
  ЛКМ по значку — открыть приложение, ПКМ — его меню, СКМ — доп. действие, колесо — прокрутка.
  Настройки: ПКМ по стрелочке → «Настроить WindowsTray…».
EOF
