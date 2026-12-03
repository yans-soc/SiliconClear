#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_APP="$ROOT_DIR/dist/SiliconClear.app"
DEST_APP="/Applications/SiliconClear.app"
LAUNCH_AGENT="$HOME/Library/LaunchAgents/com.siliconclear.app.plist"

if [[ ! -d "$SOURCE_APP" ]]; then
    echo "Bundle belum ada di $SOURCE_APP. Menjalankan build_app.sh terlebih dahulu..."
    "$ROOT_DIR/scripts/build_app.sh"
fi

if [[ -e "$DEST_APP" ]]; then
    INSTALLED_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$DEST_APP/Contents/Info.plist" 2>/dev/null || echo "unknown")
    echo "PERINGATAN: SiliconClear (v$INSTALLED_VER) sudah terinstall di $DEST_APP."
    echo "Untuk mencegah timpa-menimpa file, instalasi sebelumnya harus dihapus dulu sebelum reinstall."

    # Send macOS notification safely via positional argv (no AppleScript interpolation)
    osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "SiliconClear Installer"' -e 'end run' -- "SiliconClear (v$INSTALLED_VER) sudah terinstall. Konfirmasi reinstall diperlukan." 2>/dev/null || true

    read -r -p "Hapus $DEST_APP dan lanjutkan reinstall? [y/N]: " REPLY
    case "$REPLY" in
        [yY]|[yY][eE][sS])
            echo "Menutup SiliconClear yang sedang berjalan..."
            pkill -x SiliconClear 2>/dev/null || true
            if [[ -f "$LAUNCH_AGENT" ]]; then
                launchctl bootout "gui/$(id -u)" "$LAUNCH_AGENT" 2>/dev/null || launchctl unload "$LAUNCH_AGENT" 2>/dev/null || true
            fi
            echo "Menghapus instalasi lama: $DEST_APP"
            rm -rf "$DEST_APP"
            ;;
        *)
            echo "Reinstall dibatalkan. Instalasi lama tetap dipertahankan."
            exit 1
            ;;
    esac
fi

echo "Memasang SiliconClear.app ke $DEST_APP..."
cp -R "$SOURCE_APP" "$DEST_APP"
echo "Selesai. SiliconClear terinstall bersih di $DEST_APP."
