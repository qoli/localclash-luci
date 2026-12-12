#!/bin/sh
# POSIX shell test. Can also run inside an offline BusyBox ash container.
set -eu
helper="$(dirname "$0")/../openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
awk '/^method="\$\{1:-\}"/ { exit } { print }' "$helper" > "$tmp_dir/helper"
. "$tmp_dir/helper"
MIRROR_CACHE_DIR="$tmp_dir/cache"
LOG="$tmp_dir/log"
GITHUB_MIRROR=auto
GITHUB_RELEASE_MIRRORS="https://invalid.test https://good.test"
export PATH="$tmp_dir:$PATH" TRACE="$tmp_dir/requests"
cat > "$tmp_dir/curl" <<'CURL'
#!/bin/sh
set -eu
while [ "$#" -gt 0 ]; do
	case "$1" in
		https://*) url="$1" ;;
		-o) shift; file="$1" ;;
	esac
	shift
done
printf '%s\n' "$url" >> "$TRACE"
case "$url" in
	https://github.com/*manifest) echo "$$" > "$TRACE.pid"; exec sleep 8 ;;
	https://invalid.test/*manifest) echo '<html>not a manifest</html>' > "$file" ;;
	https://good.test/*manifest) sleep 1; echo valid > "$file" ;;
	https://good.test/*asset) echo corrupt > "$file" ;;
	https://github.com/*asset) echo verified > "$file" ;;
	*) exit 22 ;;
esac
CURL
chmod +x "$tmp_dir/curl"
check_content() { grep -qx valid "$1"; }
start="$(now_epoch)"
fetch_checked_metadata https://github.com/example/manifest "$tmp_dir/meta" check_content unused
[ "$(( $(now_epoch) - start ))" -lt 5 ]
[ "$(wc -l < "$TRACE")" -eq 3 ]
[ -s "$TRACE.pid" ]
if kill -0 "$(cat "$TRACE.pid")" 2>/dev/null; then echo "slow curl survived" >&2; exit 1; fi
[ "$(mirror_health release https://good.test)" = ok ]
[ "$(mirror_health release https://invalid.test)" = bad ]
[ -z "$(mirror_health release https://github.com)" ]
expected="$(echo verified | sha256sum | cut -d ' ' -f 1)"
fetch_url_verified https://github.com/example/asset "$tmp_dir/result" "$expected"
grep -qx verified "$tmp_dir/result"
[ "$(wc -l < "$TRACE")" -eq 5 ]
[ "$(mirror_health release https://good.test)" = bad ]
[ "$(mirror_health release https://github.com)" = ok ]
printf 'rpcd mirror failover tests passed\n'
