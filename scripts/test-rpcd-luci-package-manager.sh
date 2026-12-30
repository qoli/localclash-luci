#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="$repo_root/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
awk '/^method="\$\{1:-\}"/ { exit } { print }' "$helper" > "$tmp_dir/functions.sh"
. "$tmp_dir/functions.sh"

OPENWRT_RELEASE_FILE="$tmp_dir/openwrt_release"
LOG="$tmp_dir/log"
trace="$tmp_dir/trace"
apk() {
	echo "apk $*" >> "$trace"
	case "$*" in
		'info -e base-files') [ "$has_apk" = yes ] ;;
		'list -I luci-app-localclash') echo "luci-app-localclash-$mock_apk_version noarch [installed]" ;;
		'version -t 0.118-r1 0.117-r1') echo '>' ;;
		'add --allow-untrusted --force-overwrite '*/luci-app-localclash.apk)
			[ "$install_ok" = yes ] || return 1
			mock_apk_version=0.118-r1 ;;
		*) return 2 ;;
	esac
}
opkg() {
	echo "opkg $*" >> "$trace"
	[ "$*" = 'status base-files' ] && [ "$has_opkg" = yes ] || return 1
	echo 'Status: install ok installed'
}

while read -r release has_apk has_opkg expected; do
	echo "DISTRIB_RELEASE=$release" > "$OPENWRT_RELEASE_FILE"
	actual="$(luci_package_manager)" || actual=unknown
	if [ "$actual" != "$expected" ]; then
		echo "$release apk=$has_apk opkg=$has_opkg expected $expected, got $actual" >&2
		exit 1
	fi
done <<'CASES'
'24.10.8' yes yes opkg
25.9 yes yes opkg
"25.12" yes yes apk
25.12.0-rc1 yes yes apk
26.01.1 yes yes apk
25.12.6 no yes unknown
24.10 yes no unknown
SNAPSHOT yes no apk
25.12-SNAPSHOT no yes opkg
SNAPSHOT yes yes unknown
custom no no unknown
CASES
rm "$OPENWRT_RELEASE_FILE"
has_apk=yes
[ "$(luci_package_manager)" = apk ]

apk_url=https://example.org/luci-app-localclash-0.118-r1.apk
jsonfilter() {
	case "$4" in
		'@.tag_name') echo v0.118 ;;
		'@.assets[*].browser_download_url')
			echo https://example.org/luci-app-localclash_0.118-1_all.ipk
			echo "$apk_url" ;;
	esac
}
fetch_update_metadata() { "$3" "$2" "$4"; }
fetch_url() { echo "metadata $3" >> "$trace"; }
luci_update_asset_digest() { printf 'sha256:%s\n' "$(printf package | sha256sum | cut -d ' ' -f1)"; }
fetch_url_verified_direct_first() {
	echo "download $1" >> "$trace"
	printf package > "$2"
}
luci_clear_cache() { :; }

# Issue #13: a working stale opkg database must never be consulted on 25.12.
echo "DISTRIB_RELEASE='25.12.6'" > "$OPENWRT_RELEASE_FILE"
has_opkg=yes
mock_apk_version=0.117-r1
install_ok=no
: > "$trace"
result="$(luci_update_check)"
grep -q '"manager":"apk"' <<< "$result"
grep -q '"latest_version":"0.118-r1"' <<< "$result"
if result="$(luci_update)"; then exit 1; fi
grep -q '"code":"luci_package_install_failed"' <<< "$result"
grep -Fxq "download $apk_url" "$trace"
[ "$(grep -c '^apk add ' "$trace")" = 1 ]
install_ok=yes
result="$(luci_update)"
grep -q '"changed":true' <<< "$result"
grep -q '"version":"0.118-r1","manager":"apk"' <<< "$result"
if grep -q '^opkg ' "$trace"; then exit 1; fi

# No download or fallback if the expected database is unavailable.
has_apk=no
: > "$trace"
for action in luci_update_check luci_update; do
	if result="$("$action")"; then exit 1; fi
	grep -q '"code":"package_manager_unavailable"' <<< "$result"
	grep -q 'apk' <<< "$result"
done
grep -q '"manager":"unknown"' <<< "$(luci_package_json)"
if grep -v '^apk info -e base-files$' "$trace"; then exit 1; fi
echo 'rpcd LuCI package manager tests passed'
