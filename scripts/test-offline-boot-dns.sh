#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
helper="$root/openwrt/luci-app-localclash/root/usr/libexec/localclash/takeover-apply"
awk '/^require_dnsmasq_wan_baseline[(]/ {copy=1} copy {print} copy && /^}/ {exit}' "$helper" > "$tmp/check"
. "$tmp/check"
STATE_DIR="$tmp"
WAN_RESOLV_FILES="$tmp/auto"
uci() { case "$3" in *.noresolv) echo "$noresolv";; *.server) echo "$server";; *) return 1;; esac; }
noresolv=0
server=""
check() {
	local result=deny
	if require_dnsmasq_wan_baseline 2>/dev/null; then result=allow; fi
	[ "$result" = "$1" ] || { echo "Expected $1 got $result at line ${BASH_LINENO[0]}" >&2; exit 1; }
}
check deny
LOCALCLASH_OFFLINE_BOOT=1 check allow
echo '# Interface wan' > "$WAN_RESOLV_FILES"
LOCALCLASH_OFFLINE_BOOT=1 check allow
echo applied > "$STATE_DIR/repair-ticket"
check allow
echo 'nameserver 127.0.0.1' > "$WAN_RESOLV_FILES"
LOCALCLASH_OFFLINE_BOOT=1 check deny
rm "$STATE_DIR/repair-ticket"
echo 'nameserver 192.0.2.53' > "$WAN_RESOLV_FILES"
check allow
noresolv=1
server=127.0.0.1
LOCALCLASH_OFFLINE_BOOT=1 check deny
server=/lan/192.0.2.53
LOCALCLASH_OFFLINE_BOOT=1 check deny
server=192.0.2.53
check allow
echo "offline dnsmasq baseline tests passed"
