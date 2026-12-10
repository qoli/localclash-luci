#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="${repo_root}/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

awk '/^method="\$\{1:-\}"/ { exit } { print }' "${helper}" > "${tmp_dir}/functions.sh"
# shellcheck disable=SC1090
. "${tmp_dir}/functions.sh"

CORE="${tmp_dir}/localclash"
STATE_DIR="${tmp_dir}/state"
SERVICE="${tmp_dir}/init.d/localclash-mcp"
LOG="${tmp_dir}/helper.log"

fail_test() {
	printf 'test-rpcd-service-ensure: %s\n' "$*" >&2
	exit 1
}

capture_service_ensure() {
	set +e
	result="$(service_ensure 2>"${tmp_dir}/ensure.stderr")"
	result_rc=$?
	set -e
}

result="$(service_ensure)"
printf '%s\n' "$result" | grep -q '"ok":true' || fail_test "service ensure failed: $result"
[ -x "$SERVICE" ] || fail_test "service script was not installed executable"
sh -n "$SERVICE" || fail_test "generated service script has invalid shell syntax"
grep -q 'procd_open_instance mcp' "$SERVICE" || fail_test "generated service script is missing the mcp instance"
grep -q 'procd_open_instance boot_restore' "$SERVICE" || fail_test "generated service script is missing the boot_restore instance"
grep -q 'procd_open_instance dns_guard' "$SERVICE" || fail_test "generated service script is missing the DNS guard instance"
grep -q 'procd_set_param command "$DNS_GUARD" run' "$SERVICE" || fail_test "generated service script does not run the LuCI-owned DNS guard"
[ ! -e "$SERVICE.tmp.$$" ] || fail_test "service ensure left its temporary file behind"

# Exercise the generated command, including paths with spaces and unavailable
# explicitly linked storage. This does not run a fake collector as acceptance.
COLLECTOR_TRACE="${tmp_dir}/collector.trace"
export COLLECTOR_TRACE
cat > "$CORE" <<'EOF'
#!/bin/sh
printf '%s\000' "$LOCALCLASH_WORKDIR" "$@" > "$COLLECTOR_TRACE"
EOF
chmod +x "$CORE"
STATE_DIR="${tmp_dir}/state with spaces"
service_ensure >/dev/null
collector_command=()
collector_respawn=()
mcp_respawn=()
current_instance=""
procd_open_instance() { current_instance="$1"; }
procd_set_param() {
	if [ "$current_instance" = log_collector ] && [ "$1" = command ]; then
		shift
		collector_command=("$@")
	fi
	if [ "$1" = respawn ]; then
		shift
		if [ "$current_instance" = log_collector ]; then
			collector_respawn=("$@")
		elif [ "$current_instance" = mcp ]; then
			mcp_respawn=("$@")
		fi
	fi
}
procd_close_instance() { :; }
# shellcheck disable=SC1090
. "$SERVICE"
HELPER="${tmp_dir}/absent-helper"
DNS_GUARD="${tmp_dir}/absent-guard"
start_service
[ "${#collector_command[@]}" -gt 0 ] || fail_test "collector procd instance missing"
[ "${collector_respawn[*]}" = '3600 5 0' ] || fail_test "collector must keep restarting after repeated I/O exits"
[ "${#mcp_respawn[@]}" -eq 0 ] || fail_test "collector recovery changed MCP supervision"
"${collector_command[@]}"
python3 - "$COLLECTOR_TRACE" "$STATE_DIR" <<'PY'
import pathlib, sys
trace = pathlib.Path(sys.argv[1]).read_bytes().decode().rstrip('\0').split('\0')
state = sys.argv[2]
assert trace == [state, 'logs', 'collect', '--config', state + '/.runtime/mihomo/config.yaml',
                 '--output-dir', state + '/.runtime/observations/archive',
                 '--observations-dir', state + '/.runtime/observations/smart'], trace
PY
mkdir -p "$STATE_DIR/.runtime" "${tmp_dir}/persistent-observations"
ln -s "${tmp_dir}/persistent-observations" "$STATE_DIR/.runtime/observations"
"${collector_command[@]}" || fail_test "configured available storage was rejected"
rm -f "$COLLECTOR_TRACE"
rmdir "${tmp_dir}/persistent-observations"
if "${collector_command[@]}" 2>"${tmp_dir}/storage.err"; then
	fail_test "missing linked storage silently launched the collector"
fi
[ ! -e "$COLLECTOR_TRACE" ] || fail_test "collector ran without its configured storage"
[ ! -e "${tmp_dir}/persistent-observations" ] || fail_test "missing storage was replaced"
grep -q '日志存储目录不可用' "${tmp_dir}/storage.err" || fail_test "missing storage error not reported"

blocked="${tmp_dir}/blocked"
printf 'not-a-directory\n' > "$blocked"
SERVICE="$blocked/localclash-mcp"
capture_service_ensure
[ "$result_rc" -ne 0 ] || fail_test "service directory failure returned success"
printf '%s\n' "$result" | grep -q '"code":"service_script_dir_failed"' || fail_test "service directory failure was not explicit: $result"

SERVICE="${tmp_dir}/service-directory"
mkdir -p "$SERVICE"
capture_service_ensure
[ "$result_rc" -ne 0 ] || fail_test "invalid service path type returned success"
printf '%s\n' "$result" | grep -q '"code":"service_script_path_invalid"' || fail_test "invalid service path type was not explicit: $result"
[ -d "$SERVICE" ] || fail_test "invalid service path was replaced"

printf 'rpcd service ensure tests passed\n'
