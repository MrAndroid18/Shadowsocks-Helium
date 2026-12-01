#!/bin/bash
# =========================================================
# Shadowsocks Proxy Launcher for Helium Browser (macOS)
# =========================================================
# Usage: ./shadowsocks_helium.sh <proxy_id> [local_port]
#
# Examples:
#   ./shadowsocks_helium.sh                  # List proxies
#   ./shadowsocks_helium.sh 229044           # Use Paris proxy (default port 18899)
#   ./shadowsocks_helium.sh 229044 19999     # Paris proxy on port 19999
# =========================================================

set -e

# ---- Colors ----
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}  Shadowsocks + Helium Proxy Launcher${NC}"
echo -e "${BLUE}========================================${NC}"

# ---- Locate Helium Browser ----
# Try common locations in order, or use HELIUM_PATH env var if set.
if [ -n "$HELIUM_PATH" ]; then
    HELIUM_BIN="$HELIUM_PATH"
elif [ -f "/Applications/Helium.app/Contents/MacOS/Helium" ]; then
    HELIUM_BIN="/Applications/Helium.app/Contents/MacOS/Helium"
elif [ -f "$HOME/Applications/Helium.app/Contents/MacOS/Helium" ]; then
    HELIUM_BIN="$HOME/Applications/Helium.app/Contents/MacOS/Helium"
else
    echo -e "${RED}Error: Helium.app not found.${NC}"
    echo -e "${YELLOW}  Install from: https://heliumbrowser.app${NC}"
    echo -e "${YELLOW}  Or set HELIUM_PATH env var, e.g.:${NC}"
    echo -e "${YELLOW}    export HELIUM_PATH=\"/path/to/Helium.app/Contents/MacOS/Helium\"${NC}"
    exit 1
fi

HELIUM_PROFILE_DIR="$HOME/Library/Application Support/Helium-Shadowsocks"
PROXY_ID="$1"
SS_LOCAL_PORT="${2:-18899}"

# ---- Validate port is in range ----
if [ "$SS_LOCAL_PORT" -lt 1024 ] 2>/dev/null || [ "$SS_LOCAL_PORT" -gt 65535 ] 2>/dev/null; then
    echo "Error: Port must be between 1024 and 65535. Got: $SS_LOCAL_PORT"
    echo "(Did you accidentally pass two proxy IDs?)"
    exit 1
fi

# ---- Check prerequisites ----
if ! command -v ss-local &> /dev/null; then
    echo -e "${RED}Error: ss-local not found. Install: brew install shadowsocks-libev${NC}"
    exit 1
fi

# ---- No args → list proxies ----
if [ -z "$PROXY_ID" ]; then
    echo -e "${YELLOW}Fetching active proxies from Shadowmere...${NC}\n"
    echo -e "${GREEN}ID       Location                          IP               Port${NC}"
    echo "--------------------------------------------------------------------------------"
    curl -s "https://shadowmere.xyz/api/proxies/?format=json&is_active=true&page=1&page_size=20" | \
        python3 -c "
import sys, json
data = json.load(sys.stdin)
for r in data['results']:
    loc = (r['location'] or 'Unknown')[:33]
    print(f\"{r['id']:<8} {loc:<33} {r['ip_address']:<16} {r['port']}\")
print(f\"\nTotal active: {data['count']} proxies\")
"
    echo ""
    echo -e "${YELLOW}Usage:${NC} $0 <proxy_id> [local_port]"
    echo -e "${YELLOW}Example:${NC} $0 229044"
    exit 0
fi

# ---- Fetch config ----
echo -e "${BLUE}[1] Fetching proxy config (ID: $PROXY_ID)...${NC}"
CONFIG_JSON=$(curl -s --max-time 10 "https://shadowmere.xyz/$PROXY_ID/config" 2>/dev/null)

if [ -z "$CONFIG_JSON" ] || [ "$CONFIG_JSON" = "{}" ]; then
    echo -e "${RED}Error: Could not fetch config. Invalid proxy ID?${NC}"
    exit 1
fi

SERVER=$(echo "$CONFIG_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['server'])")
SERVER_PORT=$(echo "$CONFIG_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['server_port'])")
METHOD=$(echo "$CONFIG_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['method'])")

echo "  Server: $SERVER:$SERVER_PORT  |  Method: $METHOD"

# ---- Resolve hostname ahead of time to check connectivity ----
echo -e "${BLUE}[2] Checking if server is reachable...${NC}"
RESOLVED_IP=$(python3 -c "
import socket
try:
    ip = socket.getaddrinfo('$SERVER', $SERVER_PORT, socket.AF_INET, socket.SOCK_STREAM)[0][4][0]
    print(ip)
except Exception as e:
    print(f'FAILED: {e}')
" 2>/dev/null)

if echo "$RESOLVED_IP" | grep -q "FAILED"; then
    echo -e "${RED}  Hostname resolution failed. The proxy server might be down.${NC}"
    echo -e "${YELLOW}  Try a different proxy ID. Run the script with no args to see options.${NC}"
    exit 1
fi
echo -e "${GREEN}  Resolved to $RESOLVED_IP${NC}"

# Quick TCP check
python3 -c "
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.settimeout(5)
r = s.connect_ex(('$RESOLVED_IP', $SERVER_PORT))
s.close()
if r != 0:
    print(f'TCP: port $SERVER_PORT is CLOSED (error {r})')
    exit(1)
print('TCP: port is OPEN')
" 2>/dev/null && echo -e "${GREEN}  Port $SERVER_PORT is reachable${NC}" || {
    echo -e "${RED}  Port $SERVER_PORT is not reachable. Server may be down.${NC}"
    exit 1
}

# ---- Save config to temp file ----
CONFIG_FILE=$(mktemp /tmp/shadowmere_config_XXXXXX.json)
echo "$CONFIG_JSON" > "$CONFIG_FILE"

# ---- Kill anything on our local port ----
echo -e "${BLUE}[3] Cleaning up port $SS_LOCAL_PORT...${NC}"
lsof -ti:$SS_LOCAL_PORT 2>/dev/null | xargs kill -9 2>/dev/null || true
sleep 1

# ---- Start ss-local ----
echo -e "${BLUE}[4] Starting Shadowsocks proxy on 127.0.0.1:$SS_LOCAL_PORT...${NC}"
ss-local -c "$CONFIG_FILE" -l "$SS_LOCAL_PORT" -b "127.0.0.1" &
SS_PID=$!

sleep 2
if ! kill -0 $SS_PID 2>/dev/null; then
    echo -e "${RED}Error: ss-local failed to start.${NC}"
    rm -f "$CONFIG_FILE"
    exit 1
fi
echo -e "${GREEN}  ss-local running (PID: $SS_PID)${NC}"

# ---- Test the tunnel ----
echo -e "${BLUE}[5] Testing proxy connection (this may take a few seconds)...${NC}"
TEST_IP=""
for i in 1 2 3; do
    TEST_IP=$(curl -s --max-time 8 --socks5 "127.0.0.1:$SS_LOCAL_PORT" https://ifconfig.me 2>/dev/null)
    if [ -n "$TEST_IP" ] && [ "$TEST_IP" != "FAILED" ]; then
        break
    fi
    sleep 1
done

if [ -z "$TEST_IP" ]; then
    echo -e "${RED}  Proxy test FAILED. The proxy server might not be responding.${NC}"
    echo -e "${YELLOW}  Killing ss-local. Try a different proxy ID.${NC}"
    kill $SS_PID 2>/dev/null
    rm -f "$CONFIG_FILE"
    exit 1
fi
echo -e "${GREEN}  Proxy working! Exit IP: $TEST_IP${NC}"

# ---- Set up persistent Helium profile ----
echo -e "${BLUE}[6] Setting up persistent Helium profile...${NC}"
mkdir -p "$HELIUM_PROFILE_DIR"
echo -e "${GREEN}  Profile: $HELIUM_PROFILE_DIR${NC}"
echo -e "${GREEN}  (Bookmarks, extensions, and settings persist here)${NC}"

# ---- Launch Helium ----
echo -e "${BLUE}[7] Launching Helium Browser through proxy...${NC}"
echo -e "${CYAN}  Helium is opening now with a proxied connection.${NC}"
echo -e "${CYAN}  Press Ctrl+C in this terminal to stop the proxy when done.${NC}"
echo ""

echo $SS_PID > /tmp/shadowmere_ss_pid.txt

"$HELIUM_BIN" \
    --proxy-server="socks5://127.0.0.1:$SS_LOCAL_PORT" \
    --user-data-dir="$HELIUM_PROFILE_DIR" \
    --no-first-run \
    --disable-features=ChromeWhatsNewUI \
    --disable-background-networking 2>/dev/null &

HELIUM_PID=$!

# ---- Cleanup handler ----
cleanup() {
    echo ""
    echo -e "${YELLOW}Shutting down proxy...${NC}"
    kill $SS_PID 2>/dev/null || true
    rm -f "$CONFIG_FILE" /tmp/shadowmere_ss_pid.txt
    echo -e "${GREEN}Proxy stopped. Helium may stay open — just close its window.${NC}"
}

trap cleanup EXIT INT TERM

wait $HELIUM_PID 2>/dev/null

echo -e "${YELLOW}Helium window closed. Press Ctrl+C to kill the proxy.${NC}"
while true; do sleep 10; done