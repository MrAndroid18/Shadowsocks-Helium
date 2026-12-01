# Shadowsocks + Helium Proxy Launcher

Launch [Helium Browser](https://heliumbrowser.app) through a Shadowsocks proxy from the [Shadowmere](https://shadowmere.xyz) free proxy list.

A simple macOS shell script that:
1. Fetches active Shadowsocks proxies from Shadowmere's public API
2. Starts a local SOCKS5 tunnel via `ss-local` (shadowsocks-libev)
3. Tests the tunnel to confirm it works
4. Launches Helium Browser pointing at that SOCKS5 proxy
5. Cleans up the tunnel when you're done

## Requirements

- **macOS** (Ventura 13+ recommended)
- **[Homebrew](https://brew.sh)** — to install shadowsocks-libev
- **[Helium Browser](https://heliumbrowser.app)** — a privacy-focused Chromium browser
- **curl, python3, lsof** — built into macOS

## Installation

### 1. Install shadowsocks-libev
```bash
brew install shadowsocks-libev
```
This gives you the `ss-local` command, which creates a local SOCKS5 tunnel from the Shadowmere config.

### 2. Install Helium Browser

Download the `.dmg` from [heliumbrowser.app](https://heliumbrowser.app) and extract it using 7zip. Then, drag it to your user Applications folder (/Users/r2d2/Applications).

If you installed it elsewhere, set the `HELIUM_PATH` environment variable:
```bash
export HELIUM_PATH="/path/to/Helium.app/Contents/MacOS/Helium"
```
### 3. Download the script
```bash
curl -O https://raw.githubusercontent.com/MrAndroid18/shadowsocks-helium/main/shadowsocks_helium.sh
chmod +x shadowsocks_helium.sh
```
## Usage

### List available proxies
```bash
./shadowsocks_helium.sh
```
This fetches and displays the currently active proxies from Shadowmere:
ID Location IP Port
229044 Paris, France 185.xxx.xxx.xxx 443
228910 Frankfurt, Germany 45.xxx.xxx.xxx 443
…

Total active: 142 proxies

### Launch Helium through a specific proxy
```bash
./shadowsocks_helium.sh 229044
```
- Fetches the Shadowsocks config for proxy ID `229044`
- Resolves the server hostname and checks that the port is reachable
- Starts `ss-local` on `127.0.0.1:18899` (default local port)
- Tests the tunnel by fetching your exit IP from ifconfig.me
- Opens Helium Browser with a dedicated profile and the SOCKS5 proxy configured

### Use a custom local port
```bash
./shadowsocks_helium.sh 229044 19999
```
Useful if port `18899` is already in use on your system.

### Cleanup

Press **Ctrl+C** in the terminal to stop `ss-local` and clean up the temp config file. Helium stays open — just close its window when you're done browsing.

## How it works
┌─────────────────────┐ SOCKS5 ┌──────────────────┐ Shadowsocks ┌──────────────────┐
│ Helium Browser │ ◄──── 127.0.0.1 ──│ ss-local │ ◄─────────────────│ Shadowmere │
│ (your browser) │ :18899 │ (your machine) │ encrypted │ proxy server │
└─────────────────────┘ └──────────────────┘ └──────────────────┘

1. **Shadowmere** is a free, community-maintained list of Shadowsocks proxies. Its API returns active proxy configurations as JSON.
2. **ss-local** (from shadowsocks-libev) decrypts the incoming Shadowsocks stream and presents a standard SOCKS5 proxy on your local machine.
3. **Helium** is launched with the `--proxy-server=socks5://127.0.0.1:18899` flag, so all its traffic goes through the tunnel.

## Script overview

| Step | What it does |
|------|-------------|
| `[1]` | Fetches the Shadowsocks config (`server`, `server_port`, `method`, `password`) from Shadowmere for the given proxy ID |
| `[2]` | Resolves the server hostname and tests TCP connectivity to the remote port |
| `[3]` | Kills any process already listening on the local SOCKS5 port |
| `[4]` | Starts `ss-local` with the fetched config |
| `[5]` | Verifies the tunnel works by fetching your public IP through it |
| `[6]` | Creates a persistent Helium profile directory (bookmarks, extensions, settings survive across sessions) |
| `[7]` | Launches Helium with the SOCKS5 proxy configured |

## Configuration

Set these environment variables to customise behaviour:

| Variable | Default | Description |
|----------|---------|-------------|
| `HELIUM_PATH` | *(auto-detected)* | Path to the Helium executable |
| `SS_LOCAL_PORT` | `18899` | Local SOCKS5 port (also settable as 2nd argument) |

## Troubleshooting

**`ss-local: command not found`**
brew install shadowsocks-libev

**`Helium.app not found`**
- Make sure you dragged Helium to your Applications folder
- Or set `export HELIUM_PATH=/path/to/Helium`

**`Invalid proxy ID?`**
The proxy you picked may have gone offline. Run the script without arguments to see currently active proxies, then try another one.

**`Port is CLOSED` or `not reachable`**
The Shadowmere proxy server may be temporarily down. Try a different proxy ID.

**`Proxy test FAILED`**
The tunnel started but couldn't fetch a remote IP. The proxy may be slow or rate-limiting. Try again or pick another proxy.

## License

This project is licensed under the MIT License.

## Acknowledgements

- [Shadowmere](https://shadowmere.xyz) — Free Shadowsocks proxy list ([source](https://github.com/shadowmere-xyz/shadowmere))
- [Helium Browser](https://heliumbrowser.app) — Privacy-focused Chromium browser ([source](https://github.com/imputnet/helium))
- [shadowsocks-libev](https://github.com/shadowsocks/shadowsocks-libev) — Lightweight Shadowsocks imple
