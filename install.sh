#!/bin/sh
set -eu
cd "$(dirname "$0")"
base="${PREFIX:-/usr}"
[ "$(id -u)" -eq 0 ] || { echo 'Run: sudo sh install-arch.sh' >&2; exit 1; }

if [ -r /etc/os-release ]; then
    . /etc/os-release
else
    echo "Cannot detect Linux distribution (/etc/os-release missing)." >&2
    exit 1
fi

case "${ID:-}" in
    arch|archlinux)
        pacman -Sy --needed --noconfirm python tk tor tmux curl git go iproute2
        ;;
    *)
        if command -v apt-get >/dev/null 2>&1; then
            apt-get update
            apt-get install -y python3 python3-tk tor tmux curl git golang-go iproute2
        elif command -v pacman >/dev/null 2>&1 && \
             printf '%s\n' "${ID_LIKE:-}" | grep -Eq '(^| )arch( |$)'; then
            pacman -Sy --needed --noconfirm python tk tor tmux curl git go iproute2
        else
            echo "Unsupported distribution: ${ID:-unknown}" >&2
            exit 1
        fi
        ;;
esac
install -d "$base/bin" "$base/libexec/tor-snowflake-manager" "$base/share/applications" "$base/share/icons/hicolor/scalable/apps"
install -m 755 tor_snowflake_manager.py tor-bridges-debian.sh "$base/libexec/tor-snowflake-manager/"
install -m 644 tor-snowflake-manager.svg "$base/share/icons/hicolor/scalable/apps/"
install -m 644 tor-snowflake-manager.png "$base/libexec/tor-snowflake-manager/"
install -d "$base/share/pixmaps"
install -m 644 tor-snowflake-manager.png "$base/share/pixmaps/tor-snowflake-manager.png"
sed "s|Exec=/usr/local/bin/|Exec=$base/bin/|" tor-snowflake-manager.desktop > "$base/share/applications/tor-snowflake-manager.desktop"
printf '%s\n' '#!/bin/sh' "exec python3 '$base/libexec/tor-snowflake-manager/tor_snowflake_manager.py' \"\$@\"" > "$base/bin/tor-snowflake-manager"
chmod 755 "$base/bin/tor-snowflake-manager"
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$base/share/icons/hicolor" || :
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$base/share/applications" || :
echo 'Installed. Launch Tor Snowflake Manager from the Network menu as a normal user.'

