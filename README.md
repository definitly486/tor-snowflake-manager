# Tor Snowflake Manager — Debian 13

Python 3/Tkinter GUI + POSIX shell engine. The original FreeBSD version remains in the repository root; this directory contains the Debian 13 port.

## Dependencies

```sh
sudo apt update
sudo apt install python3 python3-tk tor tmux curl git golang-go iproute2
```

Mode 2 also requires a package providing `snowflake-client` if available in your configured repositories. Mode 1 builds it from upstream source and requires Git and Go.

## Install

```sh
sudo sh install.sh
```

Root is needed only for installation. Run the GUI as your regular desktop user.

## Run

```sh
tor-snowflake-manager
```

A graphical desktop session is required.

## Controls

- Choose the Snowflake client mode and press **Подключить**.
- The GUI attaches to an existing `tor-snowflake` tmux session instead of starting a duplicate.
- Tor Bootstrap progress is shown in the progress bar.
- **Остановить** sends Ctrl+C to the managed tmux session. The engine stops only the Tor process it started.
- Closing the GUI leaves tmux running; reopening the GUI reconnects to it.
- SOCKS5: `127.0.0.1:19050`.

## Files

- `~/.config/tor-snowflake/torrc`
- `~/.config/tor-snowflake/torrc.working`
- `~/.local/share/tor-snowflake/tor.log`
- Manual session view: `tmux attach -t tor-snowflake`

The Debian engine uses `ss` (from `iproute2`) to detect an occupied SOCKS port. It does not kill unrelated Tor processes. Network behavior still needs validation on a Debian 13 host.
