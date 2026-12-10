#!/usr/bin/env bash
# Installs the Media tab into your own copy of the Caelestia shell, plus the mpv script it needs.
#   ./install.sh                     Media tab + mpv
#   ./install.sh --surround <sink>   also the virtual surround (sink from `pactl list short sinks`)
# Files it replaces are kept next to the new ones as <name>.bak-<date>.
set -euo pipefail

cd "$(dirname "$0")"
STOCK=/etc/xdg/quickshell/caelestia
SHELL_DIR="$HOME/.config/quickshell/caelestia"
DASH="$SHELL_DIR/modules/dashboard"
STAMP=$(date +%Y%m%d-%H%M%S)

SINK=""
if [ "${1:-}" = "--surround" ]; then
    SINK="${2:-}"
    [ -n "$SINK" ] || { echo "Usage: ./install.sh --surround <sink name from 'pactl list short sinks'>"; exit 1; }
    HRIR="$HOME/.local/share/hesuvi"
    for w in dtshx atmos dolby-headphone; do
        [ -f "$HRIR/$w.wav" ] || { echo "Missing $HRIR/$w.wav, get it from HeSuVi first (see the README)"; exit 1; }
    done
    [ -d /usr/lib/lv2/lsp-plugins.lv2 ] || { echo "Missing lsp-plugins-lv2 (sudo pacman -S lsp-plugins-lv2)"; exit 1; }
elif [ -n "${1:-}" ]; then
    echo "Usage: ./install.sh [--surround <sink>]"
    exit 1
fi

# copy $1 to $2, keeping a dated backup if $2 already exists and differs
put() {
    if [ -e "$2" ] && ! cmp -s "$1" "$2"; then
        cp -P "$2" "$2.bak-$STAMP"
        rm -f "$2" # may be a symlink into /etc
    fi
    cp "$1" "$2"
}

for cmd in mpv ffprobe ffmpeg python3 pactl qs; do
    command -v "$cmd" >/dev/null || { echo "Missing: $cmd (see Needs in the README)"; exit 1; }
done
[ -e /etc/mpv/scripts/mpris.so ] || [ -e /usr/lib/mpv-mpris/mpris.so ] || echo "Note: mpv-mpris doesn't seem to be installed, mpv won't show up in the dashboard without it"

# 1. own copy of the shell
if [ ! -d "$SHELL_DIR" ]; then
    [ -d "$STOCK" ] || { echo "Caelestia shell not found in $STOCK"; exit 1; }
    mkdir -p "$(dirname "$SHELL_DIR")"
    cp -r "$STOCK" "$SHELL_DIR"
    echo "Copied the shell to $SHELL_DIR"
fi

# 2. the Media tab
put dashboard/Media.qml "$DASH/Media.qml"
for f in dashboard/media/*; do
    case "$f" in *__pycache__*) continue ;; esac
    put "$f" "$DASH/media/$(basename "$f")"
done
echo "Media tab installed"

# 3. mpv
mkdir -p "$HOME/.config/mpv/scripts"
put mpv/scripts/ipc-socket.lua "$HOME/.config/mpv/scripts/ipc-socket.lua"
touch "$HOME/.config/mpv/mpv.conf"
for line in save-position-on-quit write-filename-in-watch-later-config; do
    grep -qx "$line" "$HOME/.config/mpv/mpv.conf" || echo "$line" >> "$HOME/.config/mpv/mpv.conf"
done
echo "mpv set up"

# optional: virtual surround
if [ -n "$SINK" ]; then
    pactl list short sinks | cut -f2 | grep -qx "$SINK" || echo "Note: no sink called $SINK right now, is it plugged in?"

    tmp=$(mktemp)
    sed -e "s|/home/YOUR_USER|$HOME|g" -e "s|YOUR_HEADPHONE_SINK|$SINK|g" pipewire/virtual-surround.conf > "$tmp"
    mkdir -p "$HOME/.config/pipewire/filter-chain.conf.d"
    put "$tmp" "$HOME/.config/pipewire/filter-chain.conf.d/virtual-surround.conf"
    sed "s|YOUR_HEADPHONE_SINK|$SINK|" mpv/scripts/surround.lua > "$tmp"
    put "$tmp" "$HOME/.config/mpv/scripts/surround.lua"
    rm -f "$tmp"
    systemctl --user enable filter-chain
    systemctl --user restart filter-chain
    echo "Surround set up for $SINK"
fi

echo
echo "Done. Restart the shell:  qs kill -c caelestia; qs -c caelestia -n -d"
echo "Movies go in ~/Videos/Movies. Already-open mpv windows need a restart."
