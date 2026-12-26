#!/bin/bash
# Smoke test against the real mihomo: the behaviour the app relies on.
# Usage: scripts/core-smoke.sh [path/to/mihomo]. No root, no TUN, test ports only.
set -u
BIN="${1:-Waypoint/Resources/mihomo}"
PROXY=17890; API=127.0.0.1:19090; DNS=127.0.0.1:15353; WEB=18080
DIR=$(mktemp -d); CORE=""; SERVER=""
trap 'kill $CORE $SERVER 2>/dev/null; rm -rf "$DIR"' EXIT

fail() { echo "FAIL: $1"; [ -f "$DIR/core.log" ] && tail -20 "$DIR/core.log"; exit 1; }
api() { curl -s -m 5 --noproxy '*' -H "Authorization: Bearer smoke" "$@"; }
proxied() { curl -s -m 5 --noproxy '' -x http://127.0.0.1:$PROXY http://127.0.0.1:$WEB/ok.txt; }

cat > "$DIR/config.yaml" <<YAML
mixed-port: $PROXY
external-controller: $API
secret: smoke
mode: direct
dns:
  enable: true
  listen: $DNS
  enhanced-mode: fake-ip
  nameserver: [1.1.1.1]
YAML
printf 'mixed-port: [broken\n' > "$DIR/bad.yaml"
echo ok > "$DIR/ok.txt"

"$BIN" -t -d "$DIR" -f "$DIR/config.yaml" > /dev/null 2>&1 || fail "valid config rejected"
OUT=$("$BIN" -t -d "$DIR" -f "$DIR/bad.yaml" 2>&1) && fail "broken config accepted"
# The app reads both streams and shows these lines to the user.
echo "$OUT" | grep -qE "level=(error|fatal)|test failed" || fail "no reason given for broken config"

python3 -m http.server $WEB --bind 127.0.0.1 --directory "$DIR" > /dev/null 2>&1 & SERVER=$!
"$BIN" -d "$DIR" -f "$DIR/config.yaml" > "$DIR/core.log" 2>&1 & CORE=$!
for _ in $(seq 1 50); do api "http://$API/version" | grep -q version && break; sleep 0.2; done
api "http://$API/version" | grep -q version || fail "controller not ready"
CODE=$(curl -s -m 5 --noproxy '*' -o /dev/null -w '%{http_code}' "http://$API/configs")
[ "$CODE" = 401 ] || fail "controller answered without the secret ($CODE)"
sleep 1
[ "$(proxied)" = ok ] || fail "proxy port not working"

CODE=$(api -o /dev/null -w '%{http_code}' -X PUT "http://$API/configs?force=true" -d "{\"path\":\"$DIR/config.yaml\"}")
[ "$CODE" = 204 ] || fail "reload returned $CODE"
sleep 1
[ "$(proxied)" = ok ] || fail "proxy port broken after reload"
api "http://$API/configs" | grep -q "\"mixed-port\":$PROXY" || fail "reload lost the proxy port"

# The app reads endpoint details from "metadata"; check the core still sends it.
python3 -c 'import socket,time;s=socket.socket();s.bind(("127.0.0.1",18192));s.listen();c,_=s.accept();time.sleep(8)' & HOLD=$!
sleep 1
curl -s -m 6 -p --noproxy '' -x http://127.0.0.1:$PROXY http://127.0.0.1:18192/ > /dev/null 2>&1 & TUNNEL=$!
sleep 1
api "http://$API/connections" | grep -q '"metadata":{"network"' || fail "connection format changed"
kill $HOLD $TUNNEL 2>/dev/null

# A port held by someone else reads back as 0; another port then works. The
# app relies on this to recover after a relaunch.
python3 -m http.server 17891 --bind 127.0.0.1 --directory "$DIR" > /dev/null 2>&1 & BUSY=$!
sleep 1
patch_port() { api -o /dev/null -X PATCH "http://$API/configs" -d "{\"mixed-port\":$1}"; sleep 1; }
patch_port 17891
api "http://$API/configs" | grep -q '"mixed-port":0' || fail "a busy port was not reported as 0"
patch_port $PROXY
[ "$(proxied)" = ok ] || fail "proxy port did not reopen"
kill $BUSY

kill $CORE; wait $CORE 2>/dev/null; CORE=""
[ -z "$(proxied)" ] || fail "proxy still answering after stop"
echo "core smoke test passed"
