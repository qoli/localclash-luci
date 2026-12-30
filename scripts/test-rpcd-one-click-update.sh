#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="${repo_root}/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
tmp_dir="$(mktemp -d)"
state_handoff_dir="/tmp/localclash-one-click-update.$$"
trap 'rm -rf "${tmp_dir}" "${state_handoff_dir}"' EXIT

mkdir -p "${tmp_dir}/bin"
PATH="${tmp_dir}/bin:${PATH}"

cat > "${tmp_dir}/bin/jsonfilter" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
input=""
expr=""
mode=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		-i) input="$2"; mode="file"; shift 2 ;;
		-s) input="$2"; mode="string"; shift 2 ;;
		-e) expr="$2"; shift 2 ;;
		*) shift ;;
	esac
done
if [ "$mode" = "string" ]; then
	content="$input"
else
	content="$(cat "$input")"
fi
json_bool() {
	field="$1"
	if printf '%s\n' "$content" | grep -q "\"$field\"[[:space:]]*:[[:space:]]*true"; then
		printf 'true\n'
		return 0
	fi
	if printf '%s\n' "$content" | grep -q "\"$field\"[[:space:]]*:[[:space:]]*false"; then
		printf 'false\n'
		return 0
	fi
	return 1
}
case "$expr" in
	@.already_applied) json_bool already_applied ;;
	@.status.core_switch_pending) json_bool core_switch_pending ;;
	'@.warnings'|'@.warnings[*]')
		printf '%s\n' "$content" | python3 -c 'import json,sys; value=json.load(sys.stdin); warnings=value.get("warnings", []) if isinstance(value, dict) else []; print((json.dumps(warnings) if warnings else "[ ]") if sys.argv[1] == "@.warnings" else "\n".join(warnings))' "$expr"
		;;
	@.sync_default_policy)
		json_bool sync_default_policy
		;;
	@.runtime_was_running)
		json_bool runtime_was_running
		;;
	@.takeover_was_effective)
		json_bool takeover_was_effective
		;;
	@.version)
		printf '%s\n' "$content" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p'
		;;
	@.owner_pid)
		printf '%s\n' "$content" | sed -n 's/.*"owner_pid"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p'
		;;
	@.task)
		printf '%s\n' "$content" | sed -n 's/.*"task"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.phase)
		printf '%s\n' "$content" | sed -n 's/.*"phase"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.profile_mode)
		printf '%s\n' "$content" | sed -n 's/.*"profile_mode"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.one_click_update.sync_default_policy)
		if printf '%s\n' "$content" | grep -q '"one_click_update"[[:space:]]*:[[:space:]]*{[^}]*"sync_default_policy"[[:space:]]*:[[:space:]]*true'; then
			printf 'true\n'
		elif printf '%s\n' "$content" | grep -q '"one_click_update"[[:space:]]*:[[:space:]]*{[^}]*"sync_default_policy"[[:space:]]*:[[:space:]]*false'; then
			printf 'false\n'
		else
			exit 1
		fi
		;;
	@.preferences.one_click_update.sync_default_policy)
		if printf '%s\n' "$content" | grep -q '"preferences"[[:space:]]*:[[:space:]]*{[^}]*"one_click_update"[[:space:]]*:[[:space:]]*{[^}]*"sync_default_policy"[[:space:]]*:[[:space:]]*true'; then
			printf 'true\n'
		elif printf '%s\n' "$content" | grep -q '"preferences"[[:space:]]*:[[:space:]]*{[^}]*"one_click_update"[[:space:]]*:[[:space:]]*{[^}]*"sync_default_policy"[[:space:]]*:[[:space:]]*false'; then
			printf 'false\n'
		else
			exit 1
		fi
		;;
	@.changed)
		json_bool changed
		;;
	@.status.staged_core)
		printf '%s\n' "$content" | sed -n 's/.*"staged_core"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.luci.changed)
		printf '%s\n' "$content" | grep -q '"luci"[[:space:]]*:[[:space:]]*{[^}]*"changed"[[:space:]]*:[[:space:]]*true' && printf 'true\n' || printf 'false\n'
		;;
	@.status.running)
		json_bool running
		;;
	@.status.runtime_running)
		json_bool runtime_running
		;;
	@.status.effective)
		json_bool effective
		;;
	@.custom_sites.initialized)
		json_bool initialized
		;;
	@.custom_sites.proxy_count)
		printf '%s\n' "$content" | sed -n 's/.*"proxy_count"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p'
		;;
	@.custom_sites.direct_count)
		printf '%s\n' "$content" | sed -n 's/.*"direct_count"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p'
		;;
	@.custom_sites.reject_count)
		printf '%s\n' "$content" | sed -n 's/.*"reject_count"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p'
		;;
	@.custom_sites.proxy_sha256)
		printf '%s\n' "$content" | sed -n 's/.*"proxy_sha256"[[:space:]]*:[[:space:]]*"\([0-9a-f]*\)".*/\1/p'
		;;
	@.custom_sites.direct_sha256)
		printf '%s\n' "$content" | sed -n 's/.*"direct_sha256"[[:space:]]*:[[:space:]]*"\([0-9a-f]*\)".*/\1/p'
		;;
	@.custom_sites.reject_sha256)
		printf '%s\n' "$content" | sed -n 's/.*"reject_sha256"[[:space:]]*:[[:space:]]*"\([0-9a-f]*\)".*/\1/p'
		;;
	@.status.configured)
		json_bool configured
		;;
	@.mcp.healthy)
		json_bool healthy
		;;
	@.status.profile_mode)
		printf '%s\n' "$content" | sed -n 's/.*"profile_mode"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.status.compiled_intent.policy_template)
		printf '%s\n' "$content" | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"]["compiled_intent"].get("policy_template",""))'
		;;
	@.status.compiled_intent.exists) json_bool exists ;;
	@.status.runtime_profile.mode)
		printf '%s\n' "$content" | sed -n 's/.*"runtime_profile"[[:space:]]*:[[:space:]]*{[^}]*"mode"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.status.runtime_profile.core)
		printf '%s\n' "$content" | sed -n 's/.*"runtime_profile"[[:space:]]*:[[:space:]]*{[^}]*"core"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.after.runtime_running)
		printf '%s\n' "$content" | grep -q '"after"[[:space:]]*:[[:space:]]*{[^}]*"runtime_running"[[:space:]]*:[[:space:]]*true' && printf 'true\n' || printf 'false\n'
		;;
	@.after.takeover_effective)
		printf '%s\n' "$content" | grep -q '"after"[[:space:]]*:[[:space:]]*{[^}]*"takeover_effective"[[:space:]]*:[[:space:]]*true' && printf 'true\n' || printf 'false\n'
		;;
	@.ok)
		json_bool ok
		;;
	@.outcome|@.strategy|@.task_id)
		printf '%s\n' "$content" | python3 -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1][2:], ""))' "$expr"
		;;
	@.code)
		printf '%s\n' "$content" | sed -n 's/.*"code"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	@.message)
		printf '%s\n' "$content" | sed -n 's/.*"message"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
		;;
	*) exit 1 ;;
esac
EOF
chmod +x "${tmp_dir}/bin/jsonfilter"

awk '/^method="\$\{1:-\}"/ { exit } { print }' "${helper}" > "${tmp_dir}/functions.sh"
# shellcheck disable=SC1090
. "${tmp_dir}/functions.sh"

LOG="${tmp_dir}/helper.log"
LOCK_DIR="${tmp_dir}/helper.lock"
STATE_DIR="${tmp_dir}/state"
TASK_INPUT="${tmp_dir}/task-input.json"
TAKEOVER_LOG="${tmp_dir}/takeover-events.jsonl"
TAKEOVER_LOG_LOCK_DIR="${tmp_dir}/takeover-events.lock"
TAKEOVER_REPAIR_TICKET="${tmp_dir}/takeover/repair-ticket"
TAKEOVER_STATE_STATUS="${tmp_dir}/takeover/status"
TASK_STEP_TIMEOUT=0
mkdir -p "$STATE_DIR/.runtime"

# iStoreOS jsonfilter prints "[ ]" and its BusyBox tr does not expand [:space:].
tr() {
	if [ "$*" = "-d [:space:]" ]; then
		cat
	else
		command tr "$@"
	fi
}

trace() {
	printf '%s\n' "$1" >> "${tmp_dir}/trace"
}

fail_test() {
	printf 'test-rpcd-one-click-update: %s\n' "$*" >&2
	exit 1
}

assert_json() {
	local payload="$1"
	printf '%s\n' "$payload" | python3 -m json.tool >/dev/null || fail_test "invalid JSON: ${payload}"
}

set_task_input() {
	printf '%s\n' "$1" > "$TASK_INPUT"
}

clear_task_input() {
	rm -f "$TASK_INPUT"
}

(
	LOG="${tmp_dir}/mirror-switch.log"
	MIRROR_CACHE_DIR="${tmp_dir}/mirror-cache"
	GITHUB_RELEASE_MIRRORS="https://mirror.example/https://github.com"
	downloaded="${tmp_dir}/mirror-download.out"
	stderr="${tmp_dir}/mirror-switch.stderr"
	: > "$LOG"
	fetch_single_url() {
		case "$1" in
			https://github.com/*)
				printf 'Failed to send request: Operation not permitted\n' >&2
				return 1
				;;
			https://mirror.example/*)
				printf '%064d\n' 0 > "$2"
				return 0
				;;
		esac
		return 1
	}
	fetch_url_direct_first "https://github.com/qoli/localclash-luci/releases/download/v-test/luci-app-localclash_0.1.0-test_all.ipk.sha256" "$downloaded" 2>"$stderr" || fail_test "direct-first mirror fallback failed"
	grep -q 'Failed to send request: Operation not permitted' "$stderr" || fail_test "raw fetch stderr was not preserved"
	grep -q '下载：正在切换 GitHub 镜像' "$LOG" || fail_test "mirror switch log was not written"
	grep -Eq '^0{64}$' "$downloaded" || fail_test "mirror download output mismatch"
)

core_installed() {
	return 0
}

(
	prefer_mihomo_update=1
	url='https://github.com/example/package'
	out="$tmp_dir/verified-package"
	expected="$(printf package | sha256sum | cut -d ' ' -f 1)"
	fetch_single_url() {
		printf '%s %s\n' "${3:-ordinary}" "$1" >> "$tmp_dir/fetch-order"
		case "${3:-ordinary}" in
			mihomo) printf '%s' "$proxied" > "$2" ;;
			ordinary) printf package > "$2" ;;
		esac
	}
	github_download_candidates() { printf 'https://mirror.example/package\n'; }
	for proxied in package corrupt; do
		: > "$tmp_dir/fetch-order"
		fetch_url_verified_direct_first "$url" "$out" "$expected" || fail_test "preferred verified fetch failed"
		[ "$(cat "$out")" = package ] || fail_test "incorrect package committed"
		[ "$(head -1 "$tmp_dir/fetch-order")" = "mihomo $url" ] || fail_test "original URL did not use Mihomo first"
		if [ "$proxied" = corrupt ]; then
			grep -qx 'ordinary https://mirror.example/package' "$tmp_dir/fetch-order" || fail_test "bad checksum did not use independent mirror"
		else
			[ "$(wc -l < "$tmp_dir/fetch-order" | tr -d ' ')" = 1 ] || fail_test "verified proxy response made an extra request"
		fi
	done
)

mihomo_core_installed() {
	trace "mihomo_core_installed"
	[ -f "${tmp_dir}/mihomo-core" ]
}

sleep() {
	:
}

luci_update() {
	trace "luci_update"
	case "${MOCK_LUCI_CHANGED:-true}" in
		true|false) printf '{"ok":true,"changed":%s,"summary":"LuCI updated"}\n' "${MOCK_LUCI_CHANGED:-true}" ;;
		missing) printf '{"ok":true,"summary":"LuCI updated"}\n' ;;
		*) printf '{"ok":true,"changed":"invalid","summary":"LuCI updated"}\n' ;;
	esac
}

one_click_update_reexec() {
	trace "one_click_update_reexec"
	one_click_update_resume
	exit $?
}

bootstrap_core() {
	trace "bootstrap_core"
	printf '{"ok":true,"changed":%s,"summary":"core updated"}\n' "${MOCK_SOFTWARE_CHANGED:-true}"
}

service_status() {
	trace "service_status"
	if [ "${MOCK_SERVICE_STATUS_FAIL:-0}" = "1" ]; then
		printf '{"ok":false,"code":"service_status_failed","message":"service unavailable"}\n'
		return 1
	fi
	printf '{"ok":true,"mcp":{"healthy":true},"summary":"service running"}\n'
}

run_one_click_update() {
	with_lock one_click_update_run
}

capture_one_click_update() {
	set +e
	result="$(run_one_click_update)"
	result_rc=$?
	set -e
	return 0
}

capture_resume_failure() {
	set +e
	result="$(one_click_update_resume)"
	result_rc=$?
	set -e
	return 0
}

takeover_apply() {
	trace "takeover_apply"
	if [ "${MOCK_TAKEOVER_APPLY_FAIL:-0}" = "1" ]; then
		printf '{"ok":false,"code":"takeover_apply_failed","message":"apply failed"}\n'
		return 1
	fi
	if [ "${MOCK_TAKEOVER_LOST_AFTER_FAILURE:-0}" = "1" ]; then
		: > "${tmp_dir}/takeover-recovered"
	fi
	printf '{"ok":true,"changed":true,"summary":"takeover applied"}\n'
}

assert_material_core() {
	local candidate
	candidate="${LOCALCLASH_STAGED_MIHOMO:-}"
	if [ "${MOCK_INITIAL_RUNTIME_STOPPED:-0}" = "1" ] || [ "${MOCK_MIHOMO_UNCHANGED:-0}" = "1" ]; then
		[ -z "$candidate" ] || fail_test "unexpected staged executable at $*"
	else
		[ "$candidate" = "$(cat "${tmp_dir}/staged-core")" ] && [ -f "$candidate" ] || fail_test "missing staged executable at $*"
	fi
}

call_core() {
	if [ "$1 ${2:-} ${3:-} ${4:-}" = "component update mihomo --stage-dir" ]; then
		trace 'call_core component update mihomo --stage-dir <stage> --json'
	else
		trace "call_core $*"
	fi
	case "$*" in
		"runtime status --json")
			if [ "${MOCK_INITIAL_RUNTIME_STOPPED:-0}" = "1" ]; then
				printf '{"status":{"running":false}}\n'
			else
				printf '{"status":{"running":true}}\n'
			fi
			;;
		"takeover status --json")
			printf '{"status":{"effective":true,"runtime_running":true,"profile_mode":"router"}}\n'
			;;
		"component update mihomo --json"|component\ update\ mihomo\ --stage-dir\ *\ --json)
			if [ "${MOCK_INITIAL_RUNTIME_STOPPED:-0}" = "1" ]; then
				[ "$4" = "--json" ] || fail_test "stopped runtime should install immediately"
			else
				[ "$4" = "--stage-dir" ] || fail_test "running runtime should stage the candidate"
			fi
			if [ "${MOCK_MIHOMO_UPDATE_FAIL:-0}" = "1" ]; then
				printf '{"ok":false,"code":"mihomo_download_failed","message":"download unavailable"}\n'
				return 1
			elif [ "${MOCK_MIHOMO_UNCHANGED:-0}" = "1" ]; then
				printf '{"ok":true,"changed":false,"summary":"mihomo already current"}\n'
			elif [ "${MOCK_MIHOMO_CHANGED_MISSING:-0}" = "1" ]; then
				printf '{"ok":true,"summary":"mihomo updated"}\n'
			elif [ "$4" = "--stage-dir" ]; then
				local candidate="$5/lc-mihomo-smart"
				: > "$candidate"
				printf '%s\n' "$candidate" > "${tmp_dir}/staged-core"
				printf '{"ok":true,"changed":true,"status":{"staged_core":"%s"}}\n' "$candidate"
			else
				printf '{"ok":true,"changed":true,"summary":"mihomo updated"}\n'
			fi
			;;
		"component update dashboard --json")
			printf '{"ok":true,"changed":%s,"summary":"dashboard updated","warnings":%s}\n' "${MOCK_SOFTWARE_CHANGED:-true}" "${MOCK_DASHBOARD_WARNINGS:-[]}"
			;;
		"custom-sites list --json")
			if [ "${MOCK_CUSTOM_SITES_INVALID:-0}" = "1" ]; then
				printf '{"ok":true,"custom_sites":{"initialized":true,"proxy":[],"direct":[],"reject":[],"proxy_count":1,"direct_count":1}}\n'
				return 0
			fi
			custom_sites_read_count="$(cat "${tmp_dir}/custom-sites-read-count" 2>/dev/null || printf '0')"
			custom_sites_read_count=$((custom_sites_read_count + 1))
			printf '%s\n' "$custom_sites_read_count" > "${tmp_dir}/custom-sites-read-count"
			if [ "${MOCK_CUSTOM_SITES_CHANGED_AFTER_SYNC:-0}" = "1" ] && [ "$custom_sites_read_count" -gt 1 ]; then
				printf '{"ok":true,"custom_sites":{"initialized":true,"proxy":[],"direct":[],"reject":[],"proxy_count":2,"direct_count":1,"reject_count":1,"proxy_sha256":"%064d","direct_sha256":"%064d","reject_sha256":"%064d"}}\n' 3 2 3
			elif [ "${MOCK_REJECT_CHANGED_AFTER_SYNC:-0}" = "1" ] && [ "$custom_sites_read_count" -gt 1 ]; then
				printf '{"ok":true,"custom_sites":{"initialized":true,"proxy":[],"direct":[],"reject":[],"proxy_count":1,"direct_count":1,"reject_count":1,"proxy_sha256":"%064d","direct_sha256":"%064d","reject_sha256":"%064d"}}\n' 1 2 4
			elif [ "${MOCK_REJECT_FIELDS_MISSING:-0}" = "1" ]; then
				printf '{"ok":true,"custom_sites":{"initialized":true,"proxy":[],"direct":[],"proxy_count":1,"direct_count":1,"proxy_sha256":"%064d","direct_sha256":"%064d"}}\n' 1 2
			else
				printf '{"ok":true,"custom_sites":{"initialized":true,"proxy":[],"direct":[],"reject":[],"proxy_count":1,"direct_count":1,"reject_count":1,"proxy_sha256":"%064d","direct_sha256":"%064d","reject_sha256":"%064d"}}\n' 1 2 3
			fi
			;;
		"subscription status --json")
			printf '{"status":{"configured":%s}}\n' "${MOCK_CONFIGURED:-true}"
			;;
		"subscription refresh --json")
			[ "${LOCALCLASH_KEEP_POLICY_PATCHES:-0}" = 1 ] || fail_test "unchecked sync must retain the installed policy"
			assert_material_core "$*"
			if [ "${MOCK_SUBSCRIPTION_REFRESH_FAIL:-0}" = "1" ]; then
				printf 'provider timeout\n' >&2
				printf '{"ok":false,"code":"subscription_fetch_failed","message":"subscription source unavailable"}\n'
				return 1
			elif [ "${MOCK_SUBSCRIPTION_CACHE_WARNING:-0}" = "1" ]; then
				printf '{"ok":true,"changed":true,"warnings":["source test: HTTP 522; using validated subscription cache"],"summary":"subscription refreshed"}\n'
			else
				printf '{"ok":true,"changed":true,"summary":"subscription refreshed"}\n'
			fi
			;;
		"config status --json")
			printf '{"status":{"compiled_intent":{"exists":true,"policy_template":"%s"},"runtime_profile":{"mode":"router","core":"smart"}}}\n' "${MOCK_CURRENT_TEMPLATE:-localclash-default}"
			;;
		config\ apply-template\ --input\ *\ --json)
			assert_material_core "$*"
			cp "$4" "${tmp_dir}/template-sync-input.json"
			if [ "${MOCK_TEMPLATE_TRANSACTION_FAIL:-0}" = "1" ]; then
				printf '{"ok":false,"code":"command_failed","message":"material transaction failed and prior state was restored: capability probe failed"}\n'
				return 1
			fi
			if [ "${MOCK_SUBSCRIPTION_CACHE_WARNING:-0}" = "1" ]; then
				printf '{"ok":true,"changed":true,"warnings":["source test: HTTP 522; using validated subscription cache"],"summary":"default policy synced","status":{"transaction":{"committed":true}}}\n'
				return 0
			fi
			printf '{"ok":true,"changed":true,"summary":"default policy synced","status":{"transaction":{"committed":true}}}\n'
			;;
		"config render --json")
			assert_material_core "$*"
			if [ "${MOCK_CONFIG_RENDER_FAIL:-0}" = "1" ]; then
				printf '{"ok":false,"code":"cached_subscription_invalid","message":"cached subscription cannot render"}\n'
				return 1
			else
				printf '{"ok":true,"changed":true,"summary":"config rendered"}\n'
			fi
			;;
		"mihomo config-test --json")
			assert_material_core "$*"
			if [ "${MOCK_CONFIG_TEST_FAIL:-0}" = "1" ]; then
				printf '{"ok":false,"code":"mihomo_config_invalid","message":"candidate config invalid"}\n'
				return 1
			fi
			printf '{"ok":true,"changed":false,"already_applied":%s,"summary":"config valid"}\n' "${MOCK_APPLIED:-false}"
			;;
		"runtime restart --strategy process_restart --json"|"runtime restart --strategy hot_reload --json")
			assert_material_core "$*"
			printf '{"ok":true,"changed":true,"summary":"runtime restarted"}\n'
			;;
		*)
			printf '{"ok":false,"code":"unexpected_call","message":"%s"}\n' "$*"
			return 1
			;;
	esac
}

call_takeover() {
	[ -z "${LOCALCLASH_STAGED_MIHOMO:-}" ] || fail_test "takeover must observe the installed runtime"
	trace "call_takeover $*"
	case "$*" in
		"status --json")
			if [ "${MOCK_TAKEOVER_STATUS_FAIL:-0}" = "1" ]; then
				printf '{"ok":false,"code":"runtime_facts_failed","message":"Core runtime facts could not be read."}\n'
				return 1
			fi
			if [ "${MOCK_LOST_INACTIVE:-0}" = 1 ]; then
				local live=true
				if [ -f "$tmp_dir/inactive" ]; then live=false; fi
				: > "$tmp_dir/inactive"
				printf '{"status":{"effective":false,"runtime_running":%s,"profile_mode":"router"}}\n' "$live"
			elif [ "${MOCK_PENDING:-0}" = 1 ]; then
				printf '{"status":{"effective":true,"runtime_running":true,"profile_mode":"router","core_switch_pending":true}}\n'
			elif [ "${MOCK_TAKEOVER_INITIAL_INACTIVE:-0}" = "1" ]; then
				printf '{"status":{"effective":false,"runtime_running":true,"profile_mode":"router"}}\n'
			elif [ "${MOCK_RUNTIME_NOT_RECOVERED:-0}" = "1" ]; then
				takeover_status_count="$(cat "${tmp_dir}/takeover-status-count" 2>/dev/null || printf '0')"
				takeover_status_count=$((takeover_status_count + 1))
				printf '%s\n' "$takeover_status_count" > "${tmp_dir}/takeover-status-count"
				if [ "$takeover_status_count" -eq 1 ]; then
					printf '{"status":{"effective":true,"runtime_running":true,"profile_mode":"router"}}\n'
				else
					printf '{"status":{"effective":false,"runtime_running":false,"profile_mode":"router"}}\n'
				fi
			elif [ "${MOCK_TAKEOVER_LOST_AFTER_FAILURE:-0}" = "1" ]; then
				takeover_status_count="$(cat "${tmp_dir}/takeover-status-count" 2>/dev/null || printf '0')"
				takeover_status_count=$((takeover_status_count + 1))
				printf '%s\n' "$takeover_status_count" > "${tmp_dir}/takeover-status-count"
				if [ "$takeover_status_count" -eq 1 ] || [ -f "${tmp_dir}/takeover-recovered" ]; then
					printf '{"status":{"effective":true,"runtime_running":true,"profile_mode":"router"}}\n'
				else
					printf '{"status":{"effective":false,"runtime_running":true,"profile_mode":"router"}}\n'
				fi
			else
				printf '{"status":{"effective":true,"runtime_running":true,"profile_mode":"router"}}\n'
			fi
			;;
		"apply --json") takeover_apply ;;
		"stop --json") printf '{"ok":true,"changed":true,"summary":"stopped"}\n' ;;
		*) return 1 ;;
	esac
}

: > "${tmp_dir}/trace"
result="$(one_click_update_preferences)"
assert_json "$result"
printf '%s\n' "$result" | grep -q '"sync_default_policy":true' || fail_test "default sync preference should be true: ${result}"

result="$(printf '{"sync_default_policy":false}' | one_click_update_preferences_set)"
assert_json "$result"
printf '%s\n' "$result" | grep -q '"sync_default_policy":false' || fail_test "sync preference false was not saved: ${result}"
grep -q '"sync_default_policy":false' "${STATE_DIR}/luci-preferences.json" || fail_test "sync preference file was not persisted"

set_task_input '{"version":1,"sync_default_policy":false}'
result="$(run_one_click_update)"
clear_task_input
assert_json "$result"
printf '%s\n' "$result" | grep -q '"ok":true' || fail_test "one_click_update_run failed: ${result}"
printf '%s\n' "$result" | grep -q '"checkpoints":{"software":' || fail_test "software checkpoint missing: ${result}"
printf '%s\n' "$result" | grep -q '"material":' || fail_test "material checkpoint missing: ${result}"
printf '%s\n' "$result" | grep -q '"takeover":{"desired_enabled":true,"recovered":true}' || fail_test "takeover was not recovered: ${result}"
printf '%s\n' "$result" | grep -q 'dnsqualify' && fail_test "retired dnsqualify result remained: ${result}"
printf '%s\n' "$result" | grep -q '"luci":{"ok":true,"changed":true' || fail_test "LuCI package change was not retained in the result"
[ ! -e "$LOCK_DIR" ] || fail_test "successful handoff did not clean the task lock"
[ ! -e "$state_handoff_dir" ] || fail_test "successful handoff did not clean the state directory"

expected="${tmp_dir}/expected-trace"
cat > "$expected" <<EOF
call_core runtime status --json
call_takeover status --json
luci_update
one_click_update_reexec
bootstrap_core
service_status
call_core component update mihomo --stage-dir <stage> --json
call_core component update dashboard --json
call_core subscription status --json
call_core subscription refresh --json
call_core config render --json
call_core mihomo config-test --json
call_takeover status --json
call_core runtime restart --strategy process_restart --json
call_core runtime status --json
takeover_apply
call_takeover status --json
service_status
EOF

if ! diff -u "$expected" "${tmp_dir}/trace"; then
	fail_test "one-click update order mismatch"
fi
[ ! -e "$(cat "${tmp_dir}/staged-core")" ] || fail_test "successful update left a staged executable"
grep -q 'dnsqualify' "${tmp_dir}/trace" && fail_test "retired dnsqualify step remained in one-click trace"
grep -q 'custom-sites list' "${tmp_dir}/trace" && fail_test "unchecked policy sync must not read custom-site preservation snapshots"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_MIHOMO_UNCHANGED=1
export MOCK_MIHOMO_UNCHANGED
capture_one_click_update
clear_task_input
unset MOCK_MIHOMO_UNCHANGED
assert_json "$result"
[ "$result_rc" -eq 0 ] || fail_test "unchanged Mihomo material failed one-click update: ${result}"
[ "$(grep -c '^call_core runtime restart --strategy hot_reload --json$' "${tmp_dir}/trace")" -eq 1 ] || fail_test "unchanged Mihomo material did not use exactly one final hot reload"
grep -q '^call_core runtime restart --strategy process_restart --json$' "${tmp_dir}/trace" && fail_test "byte-identical Mihomo material caused a process restart"

(
	export MOCK_LUCI_CHANGED=false MOCK_MIHOMO_UNCHANGED=1 MOCK_SOFTWARE_CHANGED=false MOCK_APPLIED=true
	set_task_input '{"version":1,"sync_default_policy":false}'
	: > "${tmp_dir}/trace"
	capture_one_click_update
	assert_json "$result"
	printf '%s' "$result" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["ok"] and not r["changed"] and r["outcome"]=="unchanged" and r["strategy"]=="none"'
	! grep -q 'runtime restart' "${tmp_dir}/trace" || fail_test "unchanged inputs caused reload"
	export MOCK_DASHBOARD_WARNINGS='["dashboard skipped"]'
	capture_one_click_update
	printf '%s' "$result" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["warnings"]==["dashboard skipped"] and r["outcome"]=="warnings"'
	unset MOCK_DASHBOARD_WARNINGS
	export MOCK_PENDING=1
	capture_one_click_update
	assert_json "$result"
	[ "$result_rc" = 0 ] && grep -q 'runtime restart --strategy process_restart' "${tmp_dir}/trace" || fail_test "pending selection did not restart: $result"
	unset MOCK_PENDING
	export MOCK_LOST_INACTIVE=1 MOCK_CONFIGURED=false
	capture_one_click_update
	printf '%s' "$result" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert not r["ok"] and r["outcome"]=="attention_required" and r["cause"]["code"]=="runtime_not_running"'
	clear_task_input
)

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_LUCI_CHANGED=false
export MOCK_LUCI_CHANGED
result="$(run_one_click_update)"
clear_task_input
unset MOCK_LUCI_CHANGED
assert_json "$result"
printf '%s\n' "$result" | grep -q '"ok":true' || fail_test "unchanged LuCI update failed: ${result}"
grep -q '^one_click_update_reexec$' "${tmp_dir}/trace" && fail_test "unchanged LuCI update must not re-exec the helper"
grep -q '^bootstrap_core$' "${tmp_dir}/trace" || fail_test "unchanged LuCI update did not continue to core update"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_LUCI_CHANGED=missing
export MOCK_LUCI_CHANGED
capture_one_click_update
clear_task_input
unset MOCK_LUCI_CHANGED
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "invalid LuCI update result returned success"
printf '%s\n' "$result" | grep -q '"code":"luci_update_result_invalid"' || fail_test "missing LuCI changed state was not explicit: ${result}"
grep -q '^bootstrap_core$' "${tmp_dir}/trace" && fail_test "core update ran after invalid LuCI update result"

rm -rf "$LOCK_DIR" "$state_handoff_dir"
mkdir -p "$LOCK_DIR" "$state_handoff_dir"
printf '%s\n' "$(( $$ + 1 ))" > "$LOCK_DIR/pid"
printf '{"version":1,"task":"one_click_update","owner_pid":%s,"phase":"awaiting_resume"}\n' "$$" > "$state_handoff_dir/state.json"
printf '{"version":1,"sync_default_policy":false,"runtime_was_running":true,"takeover_was_effective":true,"profile_mode":"router"}\n' > "$state_handoff_dir/snapshot.json"
printf '{"ok":true,"changed":true}\n' > "$state_handoff_dir/luci.json"
capture_resume_failure
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "foreign task lock returned success"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_lock_owner_mismatch"' || fail_test "resume accepted a foreign task lock: ${result}"
[ -d "$LOCK_DIR" ] || fail_test "resume removed a foreign task lock"
rm -rf "$LOCK_DIR" "$state_handoff_dir"

mkdir -p "$LOCK_DIR" "$state_handoff_dir"
printf '%s\n' "$$" > "$LOCK_DIR/pid"
printf '{"version":2,"task":"one_click_update","owner_pid":%s,"phase":"awaiting_resume"}\n' "$$" > "$state_handoff_dir/state.json"
printf '{"version":1,"sync_default_policy":false,"runtime_was_running":true,"takeover_was_effective":true,"profile_mode":"router"}\n' > "$state_handoff_dir/snapshot.json"
printf '{"ok":true,"changed":true}\n' > "$state_handoff_dir/luci.json"
capture_resume_failure
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "unsupported state version returned success"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_state_version_unsupported"' || fail_test "resume accepted an unsupported state version: ${result}"
[ ! -e "$LOCK_DIR" ] || fail_test "unsupported state version did not clean the owned task lock"
[ ! -e "$state_handoff_dir" ] || fail_test "unsupported state version did not clean the handoff state"
rm -rf "$LOCK_DIR" "$state_handoff_dir"

mkdir -p "$LOCK_DIR" "$state_handoff_dir"
printf '%s\n' "$$" > "$LOCK_DIR/pid"
printf '{"version":1,"task":"one_click_update","owner_pid":%s,"phase":"continuing"}\n' "$$" > "$state_handoff_dir/state.json"
printf '{"version":1,"sync_default_policy":false,"runtime_was_running":true,"takeover_was_effective":true,"profile_mode":"router"}\n' > "$state_handoff_dir/snapshot.json"
printf '{"ok":true,"changed":true}\n' > "$state_handoff_dir/luci.json"
capture_resume_failure
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "invalid resume phase returned success"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_resume_phase_invalid"' || fail_test "resume accepted an invalid phase: ${result}"
[ ! -e "$LOCK_DIR" ] || fail_test "invalid resume phase did not clean the owned task lock"
[ ! -e "$state_handoff_dir" ] || fail_test "invalid resume phase did not clean the handoff state"
rm -rf "$LOCK_DIR" "$state_handoff_dir"

mkdir -p "$LOCK_DIR" "$state_handoff_dir"
printf '%s\n' "$$" > "$LOCK_DIR/pid"
printf 'sentinel\n' > "${tmp_dir}/state-target"
ln -s "${tmp_dir}/state-target" "$state_handoff_dir/state.json"
printf '{"version":1,"sync_default_policy":false,"runtime_was_running":true,"takeover_was_effective":true,"profile_mode":"router"}\n' > "$state_handoff_dir/snapshot.json"
printf '{"ok":true,"changed":true}\n' > "$state_handoff_dir/luci.json"
capture_resume_failure
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "symlinked state returned success"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_state_missing"' || fail_test "resume accepted a symlinked state file: ${result}"
grep -qx 'sentinel' "${tmp_dir}/state-target" || fail_test "handoff cleanup followed a state symlink"
[ ! -e "$LOCK_DIR" ] || fail_test "symlinked state failure did not clean the owned task lock"
[ ! -e "$state_handoff_dir" ] || fail_test "symlinked state failure did not clean the handoff directory"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_MIHOMO_CHANGED_MISSING=1
capture_one_click_update
clear_task_input
assert_json "$result"
unset MOCK_MIHOMO_CHANGED_MISSING
[ "$result_rc" -ne 0 ] || fail_test "invalid Mihomo update result returned success"
printf '%s\n' "$result" | grep -q '"ok":false' || fail_test "missing changed did not fail: ${result}"
printf '%s\n' "$result" | grep -q '"code":"component_update_result_invalid"' || fail_test "missing changed code mismatch: ${result}"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SUBSCRIPTION_REFRESH_FAIL=1
capture_one_click_update
clear_task_input
assert_json "$result"
unset MOCK_SUBSCRIPTION_REFRESH_FAIL
[ "$result_rc" -ne 0 ] || fail_test "subscription refresh failure returned success: ${result}"
printf '%s\n' "$result" | grep -q '"code":"subscription_fetch_failed"' || fail_test "subscription refresh failure was not explicit: ${result}"

cat > "$expected" <<EOF
call_core runtime status --json
call_takeover status --json
luci_update
one_click_update_reexec
bootstrap_core
service_status
call_core component update mihomo --stage-dir <stage> --json
call_core component update dashboard --json
call_core subscription status --json
call_core subscription refresh --json
call_takeover status --json
EOF

if ! diff -u "$expected" "${tmp_dir}/trace"; then
	fail_test "subscription refresh failure boundary mismatch"
fi
grep -q '^call_core runtime restart ' "${tmp_dir}/trace" && fail_test "subscription refresh failure restarted Mihomo before all materials were ready"
[ ! -e "$(cat "${tmp_dir}/staged-core")" ] || fail_test "subscription failure left a staged executable"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SERVICE_STATUS_FAIL=1
MOCK_TAKEOVER_LOST_AFTER_FAILURE=1
export MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_LOST_AFTER_FAILURE
capture_one_click_update
clear_task_input
unset MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_LOST_AFTER_FAILURE
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "service status failure with takeover loss returned success"
printf '%s\n' "$result" | grep -q '"outcome":"failed_recovered"' || fail_test "recovered failure outcome missing: ${result}"
printf '%s\n' "$result" | grep -q '"code":"service_status_failed"' || fail_test "original service failure was not preserved: ${result}"
printf '%s\n' "$result" | grep -q '"action":"takeover_applied"' || fail_test "takeover recovery evidence missing: ${result}"
cat > "$expected" <<EOF
call_core runtime status --json
call_takeover status --json
luci_update
one_click_update_reexec
bootstrap_core
service_status
call_takeover status --json
takeover_apply
call_takeover status --json
EOF
if ! diff -u "$expected" "${tmp_dir}/trace"; then
	fail_test "service failure recovery order mismatch"
fi

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SERVICE_STATUS_FAIL=1
MOCK_TAKEOVER_LOST_AFTER_FAILURE=1
MOCK_TAKEOVER_APPLY_FAIL=1
export MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_LOST_AFTER_FAILURE MOCK_TAKEOVER_APPLY_FAIL
capture_one_click_update
clear_task_input
unset MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_LOST_AFTER_FAILURE MOCK_TAKEOVER_APPLY_FAIL
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "failed takeover recovery returned success"
printf '%s\n' "$result" | grep -q '"outcome":"attention_required"' || fail_test "attention-required outcome missing: ${result}"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_recovery_failed"' || fail_test "recovery failure code missing: ${result}"
printf '%s\n' "$result" | grep -q '"cause":{"ok":false,"code":"service_status_failed"' || fail_test "nested original error missing: ${result}"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SERVICE_STATUS_FAIL=1
MOCK_RUNTIME_NOT_RECOVERED=1
export MOCK_SERVICE_STATUS_FAIL MOCK_RUNTIME_NOT_RECOVERED
capture_one_click_update
clear_task_input
unset MOCK_SERVICE_STATUS_FAIL MOCK_RUNTIME_NOT_RECOVERED
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "missing runtime recovery returned success"
printf '%s\n' "$result" | grep -q '"outcome":"attention_required"' || fail_test "runtime recovery failure should require attention: ${result}"
printf '%s\n' "$result" | grep -q '"code":"one_click_update_runtime_not_recovered"' || fail_test "runtime recovery failure detail missing: ${result}"
printf '%s\n' "$result" | grep -q '"attempts":6' || fail_test "runtime recovery attempts were not bounded at six: ${result}"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered" "$TAKEOVER_REPAIR_TICKET" "$TAKEOVER_STATE_STATUS"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SERVICE_STATUS_FAIL=1
MOCK_TAKEOVER_INITIAL_INACTIVE=1
export MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_INITIAL_INACTIVE
capture_one_click_update
clear_task_input
unset MOCK_SERVICE_STATUS_FAIL MOCK_TAKEOVER_INITIAL_INACTIVE
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "inactive takeover service failure returned success"
printf '%s\n' "$result" | grep -q '"action":"not_required"' || fail_test "inactive takeover recovery should be unnecessary: ${result}"
grep -q '^takeover_apply$' "${tmp_dir}/trace" && fail_test "inactive takeover failure unexpectedly applied takeover"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SERVICE_STATUS_FAIL=1
MOCK_INITIAL_RUNTIME_STOPPED=1
export MOCK_SERVICE_STATUS_FAIL MOCK_INITIAL_RUNTIME_STOPPED
capture_one_click_update
clear_task_input
unset MOCK_SERVICE_STATUS_FAIL MOCK_INITIAL_RUNTIME_STOPPED
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "stopped-runtime service failure returned success"
printf '%s\n' "$result" | grep -q '"outcome":"failed_recovered"' || fail_test "stopped-runtime failure should need no recovery: ${result}"
printf '%s\n' "$result" | grep -q '"action":"not_required"' || fail_test "stopped-runtime failure unexpectedly required takeover recovery: ${result}"
grep -q '^call_takeover status --json$' "${tmp_dir}/trace" && fail_test "stopped runtime unexpectedly requested takeover facts"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_INITIAL_RUNTIME_STOPPED=1
MOCK_TAKEOVER_STATUS_FAIL=1
export MOCK_INITIAL_RUNTIME_STOPPED MOCK_TAKEOVER_STATUS_FAIL
result="$(run_one_click_update)"
clear_task_input
unset MOCK_INITIAL_RUNTIME_STOPPED MOCK_TAKEOVER_STATUS_FAIL
assert_json "$result"
printf '%s\n' "$result" | grep -q '"ok":true' || fail_test "stopped runtime was blocked by unavailable takeover facts: ${result}"
printf '%s\n' "$result" | grep -q '"runtime":{"was_running":false' || fail_test "stopped runtime snapshot was not preserved: ${result}"
grep -q '^call_takeover status --json$' "${tmp_dir}/trace" && fail_test "stopped runtime update called takeover status"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/custom-sites-read-count"
set_task_input '{"version":1,"sync_default_policy":true}'
result="$(run_one_click_update)"
clear_task_input
assert_json "$result"
printf '%s\n' "$result" | grep -q '"ok":true' || fail_test "sync default policy run failed: ${result}"
printf '%s\n' "$result" | grep -q '"policy_template_sync"' || fail_test "policy sync result missing: ${result}"
printf '%s\n' "$result" | grep -q '"custom_sites_preservation":{"verified":true' || fail_test "custom-site preservation evidence missing: ${result}"
printf '%s\n' "$result" | grep -q '"proxy_count":1' || fail_test "custom-site proxy count evidence missing: ${result}"
printf '%s\n' "$result" | grep -q '"direct_count":1' || fail_test "custom-site direct count evidence missing: ${result}"
printf '%s\n' "$result" | grep -q '"reject_count":1' || fail_test "custom-site reject count evidence missing: ${result}"
printf '%s\n' "$result" | grep -q '"reject_sha256"' || fail_test "custom-site reject hash evidence missing: ${result}"
grep -q '"sync_default_policy":true' "${STATE_DIR}/luci-preferences.json" || fail_test "one-click run did not persist true sync preference"
grep -q '"reset_patches":[[:space:]]*true' "${tmp_dir}/template-sync-input.json" && fail_test "template sync must not erase user patches"
grep -q '"refresh_subscription":[[:space:]]*true' "${tmp_dir}/template-sync-input.json" || fail_test "template sync did not request an atomic subscription refresh"
grep -q '"refresh_policy_template_patches":[[:space:]]*true' "${tmp_dir}/template-sync-input.json" || fail_test "template sync did not preserve user patches"
grep -q '"template":[[:space:]]*"localclash-default"' "${tmp_dir}/template-sync-input.json" || fail_test "default template changed"
grep -q '"core":[[:space:]]*"smart"' "${tmp_dir}/template-sync-input.json" || fail_test "template sync did not preserve current smart core"

sed -E 's#--input /tmp/localclash-one-click-update[.][^ ]+/template-sync[.]json#--input <template-sync>#' "${tmp_dir}/trace" > "${tmp_dir}/trace.normalized"
cat > "$expected" <<EOF
call_core runtime status --json
call_takeover status --json
luci_update
one_click_update_reexec
bootstrap_core
service_status
call_core component update mihomo --stage-dir <stage> --json
call_core component update dashboard --json
call_core subscription status --json
call_core custom-sites list --json
call_core config status --json
call_core config apply-template --input <template-sync> --json
call_core custom-sites list --json
call_core config render --json
call_core mihomo config-test --json
call_takeover status --json
call_core runtime restart --strategy process_restart --json
call_core runtime status --json
takeover_apply
call_takeover status --json
service_status
EOF

if ! diff -u "$expected" "${tmp_dir}/trace.normalized"; then
	fail_test "sync default policy order mismatch"
fi

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/custom-sites-read-count"
set_task_input '{"version":1,"sync_default_policy":true}'
export MOCK_CURRENT_TEMPLATE=minimal
result="$(run_one_click_update)"
unset MOCK_CURRENT_TEMPLATE
clear_task_input
assert_json "$result"
grep -q '"template":[[:space:]]*"minimal"' "${tmp_dir}/template-sync-input.json" || fail_test "sync replaced the selected minimal template"
grep -q '"allow_overwrite_modified":[[:space:]]*false' "${tmp_dir}/template-sync-input.json" || fail_test "unexpected template switch override"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/custom-sites-read-count"
set_task_input '{"version":1,"sync_default_policy":true}'
MOCK_CUSTOM_SITES_CHANGED_AFTER_SYNC=1
export MOCK_CUSTOM_SITES_CHANGED_AFTER_SYNC
capture_one_click_update
clear_task_input
unset MOCK_CUSTOM_SITES_CHANGED_AFTER_SYNC
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "changed custom-site snapshot returned success"
printf '%s\n' "$result" | grep -q '"code":"custom_sites_preservation_failed"' || fail_test "custom-site preservation mismatch was not explicit: ${result}"

for reject_case in MOCK_REJECT_CHANGED_AFTER_SYNC MOCK_REJECT_FIELDS_MISSING; do
	: > "${tmp_dir}/trace"
	rm -f "${tmp_dir}/custom-sites-read-count"
	set_task_input '{"version":1,"sync_default_policy":true}'
	export "$reject_case=1"
	capture_one_click_update
	clear_task_input
	unset "$reject_case"
	assert_json "$result"
	[ "$result_rc" -ne 0 ] || fail_test "$reject_case returned success"
	case "$reject_case" in
		MOCK_REJECT_CHANGED_AFTER_SYNC) expected_code=custom_sites_preservation_failed ;;
		MOCK_REJECT_FIELDS_MISSING) expected_code=custom_sites_preservation_snapshot_invalid ;;
	esac
	printf '%s\n' "$result" | grep -q "\"code\":\"$expected_code\"" || fail_test "$reject_case was not explicit: ${result}"
done

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/custom-sites-read-count"
set_task_input '{"version":1,"sync_default_policy":true}'
MOCK_CUSTOM_SITES_INVALID=1
export MOCK_CUSTOM_SITES_INVALID
capture_one_click_update
clear_task_input
unset MOCK_CUSTOM_SITES_INVALID
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "invalid custom-site snapshot returned success"
printf '%s\n' "$result" | grep -q '"code":"custom_sites_preservation_snapshot_invalid"' || fail_test "invalid custom-site snapshot was not explicit: ${result}"

: > "${tmp_dir}/trace"
rm -f "${tmp_dir}/custom-sites-read-count"
set_task_input '{"version":1,"sync_default_policy":true}'
MOCK_TEMPLATE_TRANSACTION_FAIL=1
export MOCK_TEMPLATE_TRANSACTION_FAIL
capture_one_click_update
clear_task_input
unset MOCK_TEMPLATE_TRANSACTION_FAIL
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "failed material transaction returned success"
printf '%s\n' "$result" | grep -q 'prior state was restored' || fail_test "material rollback evidence missing: ${result}"
grep -q '^call_core subscription refresh --json$' "${tmp_dir}/trace" && fail_test "policy transaction unexpectedly used a separate subscription refresh"
grep -q '^call_core config render --json$' "${tmp_dir}/trace" && fail_test "failed policy transaction reached post-transaction render"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SUBSCRIPTION_REFRESH_FAIL=1
MOCK_CONFIG_RENDER_FAIL=1
set +e
result="$(run_one_click_update 2>"${tmp_dir}/subscription-cache-invalid.stderr")"
result_rc=$?
set -e
clear_task_input
assert_json "$result"
unset MOCK_SUBSCRIPTION_REFRESH_FAIL MOCK_CONFIG_RENDER_FAIL
[ "$result_rc" -ne 0 ] || fail_test "subscription failure unexpectedly reached cached material"
printf '%s\n' "$result" | grep -q '"ok":false' || fail_test "subscription failure did not fail: ${result}"
printf '%s\n' "$result" | grep -q '"code":"subscription_fetch_failed"' || fail_test "subscription failure code mismatch: ${result}"
grep -q 'config render' "${tmp_dir}/trace" && fail_test "subscription failure reached config rendering"

for sync_default_policy in false true; do
	: > "${tmp_dir}/trace"
	: > "$LOG"
	rm -f "${tmp_dir}/custom-sites-read-count"
	set_task_input "{\"version\":1,\"sync_default_policy\":${sync_default_policy}}"
	MOCK_SUBSCRIPTION_CACHE_WARNING=1
	export MOCK_SUBSCRIPTION_CACHE_WARNING
	capture_one_click_update
	clear_task_input
	unset MOCK_SUBSCRIPTION_CACHE_WARNING
	assert_json "$result"
	[ "$result_rc" -eq 0 ] || fail_test "validated cache warning failed task: ${result}"
	printf '%s\n' "$result" | python3 -c 'import json,sys; result=json.load(sys.stdin); assert result["ok"] is True; assert result["warnings"] == ["source test: HTTP 522; using validated subscription cache"]; assert result["subscription"]["refresh"]["warnings"] == result["warnings"]; assert "警告" in result["summary"]; assert result["checkpoints"]["material"]["ok"] is True' || fail_test "cache warning was not preserved in completion envelope"
	grep -q '一键更新：警告：.*HTTP 522' "$LOG" || fail_test "cache warning missing from log"
	grep -q '^call_core config render --json$' "${tmp_dir}/trace" || fail_test "cache warning skipped render"
	[ "$(grep -c '^call_core runtime restart --strategy process_restart --json$' "${tmp_dir}/trace")" -eq 1 ] || fail_test "cache warning did not use exactly one batched process restart"
	grep -q '^call_core runtime restart --strategy hot_reload --json$' "${tmp_dir}/trace" && fail_test "cache warning caused a second hot reload"
done

# A failed Mihomo download must end the task before any material validation,
# runtime switch or takeover reconciliation, regardless of the old disk file.
for runtime_stopped in 0 1; do
	for disk_core_present in 0 1; do
		for sync_default_policy in false true; do
			for luci_changed in false true; do
				: > "${tmp_dir}/trace"
				: > "$LOG"
				rm -f "${tmp_dir}/mihomo-core"
				if [ "$disk_core_present" = 1 ]; then
					printf 'old disk binary may be corrupt\n' > "${tmp_dir}/mihomo-core"
				fi
				set_task_input "{\"version\":1,\"sync_default_policy\":${sync_default_policy}}"
				MOCK_MIHOMO_UPDATE_FAIL=1
				MOCK_INITIAL_RUNTIME_STOPPED="$runtime_stopped"
				MOCK_LUCI_CHANGED="$luci_changed"
				# Even if takeover status would trigger recovery, this failure
				# must not read that status or attempt to repair it.
				MOCK_TAKEOVER_LOST_AFTER_FAILURE=1
				rm -f "${tmp_dir}/takeover-status-count" "${tmp_dir}/takeover-recovered"
				export MOCK_MIHOMO_UPDATE_FAIL MOCK_INITIAL_RUNTIME_STOPPED MOCK_LUCI_CHANGED MOCK_TAKEOVER_LOST_AFTER_FAILURE
				capture_one_click_update
				clear_task_input
				unset MOCK_MIHOMO_UPDATE_FAIL MOCK_INITIAL_RUNTIME_STOPPED MOCK_LUCI_CHANGED MOCK_TAKEOVER_LOST_AFTER_FAILURE
				assert_json "$result"
				[ "$result_rc" -ne 0 ] || fail_test "Mihomo download failure returned success: ${result}"
				printf '%s\n' "$result" | python3 -c 'import json,sys; result=json.load(sys.stdin); assert result == {"ok":False,"code":"mihomo_download_failed","message":"download unavailable"}' || fail_test "original download failure was not preserved: ${result}"
				[ ! -e "$LOCK_DIR" ] || fail_test "download failure left the task lock"
				[ ! -e "$state_handoff_dir" ] || fail_test "download failure left the handoff state"
				grep -q '不执行 Mihomo 重启或网络接管恢复' "$LOG" || fail_test "download failure boundary missing from log"
				{
					printf 'call_core runtime status --json\n'
					if [ "$runtime_stopped" = 0 ]; then
						printf 'call_takeover status --json\n'
					fi
					printf 'luci_update\n'
					if [ "$luci_changed" = true ]; then
						printf 'one_click_update_reexec\n'
					fi
					printf 'bootstrap_core\nservice_status\n'
					if [ "$runtime_stopped" = 0 ]; then
						printf 'call_core component update mihomo --stage-dir <stage> --json\n'
					else
						printf 'call_core component update mihomo --json\n'
					fi
				} > "$expected"
				if ! diff -u "$expected" "${tmp_dir}/trace"; then
					fail_test "download failure reached downstream operations (stopped=${runtime_stopped}, disk=${disk_core_present}, policy=${sync_default_policy}, luci_changed=${luci_changed})"
				fi
			done
		done
	done
done
rm -f "${tmp_dir}/mihomo-core"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_SUBSCRIPTION_CACHE_WARNING=1
MOCK_CONFIG_RENDER_FAIL=1
export MOCK_SUBSCRIPTION_CACHE_WARNING MOCK_CONFIG_RENDER_FAIL
capture_one_click_update
clear_task_input
unset MOCK_SUBSCRIPTION_CACHE_WARNING MOCK_CONFIG_RENDER_FAIL
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "cache warning masked a subsequent render failure"
printf '%s\n' "$result" | grep -q '"code":"cached_subscription_invalid"' || fail_test "cache warning replaced render failure: ${result}"
grep -q '^call_core runtime restart ' "${tmp_dir}/trace" && fail_test "render failure activated incomplete material"

: > "${tmp_dir}/trace"
set_task_input '{"version":1,"sync_default_policy":false}'
MOCK_CONFIG_TEST_FAIL=1
export MOCK_CONFIG_TEST_FAIL
capture_one_click_update
clear_task_input
unset MOCK_CONFIG_TEST_FAIL
assert_json "$result"
[ "$result_rc" -ne 0 ] || fail_test "invalid final Mihomo material returned success"
printf '%s\n' "$result" | grep -q '"code":"mihomo_config_invalid"' || fail_test "final material validation failure was not preserved: ${result}"
grep -q '^call_core runtime restart ' "${tmp_dir}/trace" && fail_test "invalid final Mihomo material restarted the runtime"
[ ! -e "$(cat "${tmp_dir}/staged-core")" ] || fail_test "final validation failure left a staged executable"

# The public history must be bounded and must never copy payloads, URLs or errors.
(
	TASK_STATUS="$tmp_dir/task-status"
	printf '%s\n' '{"task_id":"one-click.712.983"}' > "$TASK_STATUS"
	task_started_at() { printf '%s\n' "$seq"; }
	now_epoch() { printf '%s\n' "$((seq+2))"; }
	printf '%s\n' validating > "$TASK_STATUS.phase"
	for seq in {1..11}; do
		printf '%s\n' '{"outcome":"unchanged","strategy":"none","message":"private"}' > "$tmp_dir/result.json"
		one_click_history_record "$tmp_dir/result.json"
	done
	seq=12
	printf '%s\n' 'unexpected private phase' > "$TASK_STATUS.phase"
	printf '%s\n' '{"outcome":"private","strategy":"private","code":"https://private","details":"private"}' > "$tmp_dir/result.json"
	one_click_history_record "$tmp_dir/result.json"
	one_click_update_history | python3 -c '
import json,sys
result = json.load(sys.stdin)
assert result["ok"] and "private" not in json.dumps(result)
entries = result["entries"]
assert [e["started"] for e in entries] == list(range(12, 2, -1))
assert entries[0] == dict(id="712.983", started=12, completed=14, outcome="failed", strategy="unknown", phase="preparing", code="unknown")
assert entries[1] == dict(id="712.983", started=11, completed=13, outcome="unchanged", strategy="none", phase="validating", code="")
'
	TASK_RESULT="$tmp_dir/result.json"
	task_name() { printf 'one_click_update\n'; }
	seq=13
	for code in task_interrupted task_cancelled; do
		printf '{"ok":false,"code":"%s"}\n' "$code" > "$TASK_RESULT"
		write_task_done 130 "$(cat "$TASK_RESULT")"
	done
	one_click_update_history | python3 -c '
import json,sys
entries=json.load(sys.stdin)["entries"]
assert len(entries)==10 and [e["started"] for e in entries]==list(range(13,3,-1))
assert entries[0]["outcome"]=="cancelled" and entries[0]["code"]=="task_cancelled"
'

)

printf 'rpcd one-click update tests passed\n'
