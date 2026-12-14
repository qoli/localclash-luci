#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="$repo_root/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
init_script="$repo_root/openwrt/luci-app-localclash/root/etc/init.d/localclash-pool-scheduler"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
export test_dir
awk '/^method="\$\{1:-\}"/ { exit } { print }' "$helper" > "$test_dir/helper.sh"
. "$test_dir/helper.sh"
LOG="$test_dir/log"

mkdir "$test_dir/workspace"
STATE_DIR="$(cd "$test_dir/workspace" && pwd -P)"
arch="$(router_arch)"
worker="$STATE_DIR/bin/linux-$arch/localclash-pools"
mkdir -p "$(dirname "$worker")" "$test_dir/uci"
uci() {
	shift
	local action="$1" key="${2%%=*}"
	case "$action:$key" in
		get:system.*) printf 'Asia/Shanghai\n' ;;
		get:*) cat "$test_dir/uci/$key" ;;
		set:*) printf '%s\n' "${2#*=}" > "$test_dir/uci/$key" ;;
		delete:localclash.pool_schedule) rm -f "$test_dir"/uci/localclash.pool_schedule* ;;
		delete:*) rm -f "$test_dir/uci/$key" ;;
		commit:localclash) : ;;
		*) return 1 ;;
	esac
}
jsonfilter() {
	local value="$2" expression="$4"
	if [ "$1" = -i ]; then
		jq -er ".${expression#@.} | select(. != null) | tostring" "$value"
	else
		printf '%s\n' "$value" | jq -er ".${expression#@.} | select(. != null) | tostring"
	fi
}
POOL_SCHEDULER_SERVICE="$test_dir/service"
cat > "$POOL_SCHEDULER_SERVICE" <<'SERVICE'
#!/bin/sh
case "$1" in
	running) [ -f "$test_dir/running" ] ;;
	enable) touch "$test_dir/enabled" ;;
	disable) rm -f "$test_dir/enabled" ;;
	stop) rm -f "$test_dir/running" ;;
	restart)
		if [ -f "$test_dir/fail-once" ]; then
			rm "$test_dir/fail-once"
			exit 1
		fi
		if [ -f "$test_dir/no-start-once" ]; then
			rm -f "$test_dir/no-start-once" "$test_dir/running"
			exit 0
		fi
		touch "$test_dir/running"
		;;
	*) exit 1 ;;
esac
SERVICE
chmod +x "$POOL_SCHEDULER_SERVICE"

CORE="$test_dir/localclash"
cat > "$CORE" <<'CORE'
#!/bin/sh
set -eu
[ "$1:$2" = config:pools ] || exit 1
[ "${LOCALCLASH_TEST_POOL_READ_FAIL:-0}" = 0 ] || exit 1
profile="$LOCALCLASH_WORKDIR/localclash-runtime.json"
enabled="${LOCALCLASH_TEST_POOL_DEFAULT:-false}"
enhanced=false
[ ! -f "$profile" ] || enhanced="$(jq -r '.enhanced_filter // false' "$profile")"
if [ "$3" = --enabled ]; then
	enabled="$4"
	[ "${5:-}" != --enhanced-filter ] || enhanced="$6"
	jq -n --argjson enabled "$enabled" --argjson enhanced "$enhanced" '{pools_disabled: ($enabled | not),enhanced_filter:$enhanced}' > "$profile"
elif [ -f "$profile" ]; then
	enabled="$(jq -r --argjson default "$enabled" 'if .pools_disabled == null then $default else (.pools_disabled | not) end' "$profile")"
fi
if [ "$3" = --enhanced-filter ]; then
	enhanced="$4"
	jq -n --argjson enabled "$enabled" --argjson enhanced "$enhanced" '{pools_disabled:($enabled|not),enhanced_filter:$enhanced}' > "$profile"
fi
if [ "${LOCALCLASH_TEST_META:-0}" = 1 ]; then
	printf '{"ok":true,"status":{"core":"meta","supported":false,"enabled":false}}\n'
else
	jq -n --argjson enabled "$enabled" --argjson enhanced "$enhanced" '{ok:true,status:{core:"smart",supported:true,enabled:$enabled,enhanced_filter:$enhanced}}'
fi
CORE
chmod +x "$CORE"
export LOCALCLASH_CORE="$CORE"

pool_schedule_get | jq -e '.schedule == {"enabled":false,"period":"15m","enhanced_filter":false} and .available == false and .enhanced_filter_available == false' >/dev/null
pool_capability_get | jq -e '.status.enabled == false' >/dev/null
if result="$(apply_pool_capability true)"; then
	echo "Enabled without pool worker" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_worker_missing"' >/dev/null
pool_capability_get | jq -e '.status.enabled == false' >/dev/null
touch "$worker"
chmod +x "$worker"
for fault in fail-once no-start-once; do
	touch "$test_dir/$fault"
	if result="$(apply_pool_capability true)"; then
		echo "Enabled without a running scheduler ($fault)" >&2
		exit 1
	fi
	printf '%s\n' "$result" | jq -e '.code == "pool_activation_failed"' >/dev/null
	pool_capability_get | jq -e '.status.enabled == false' >/dev/null
	[ ! -f "$test_dir/enabled" ] && [ ! -f "$test_dir/running" ]
done
# A disabled schedule left by an older LuCI version must not suppress activation.
printf '0\n' > "$test_dir/uci/localclash.pool_schedule.enabled"
apply_pool_capability true | jq -e '.status.enabled == true' >/dev/null
[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]
pool_schedule_get | jq -e '.schedule.enabled and .schedule_running and .schedule.period == "15m"' >/dev/null
if result="$(printf '{"enabled":true,"period":"10m"}\n' | pool_schedule_set)"; then
	echo "Accepted an unsupported period" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_schedule_period_invalid"' >/dev/null

touch "$test_dir/fail-once"
if result="$(printf '{"enabled":true,"period":"5m"}\n' | pool_schedule_set)"; then
	echo "Ignored failure to start the service" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_schedule_save_failed"' >/dev/null
[ ! -f "$test_dir/uci/localclash.pool_schedule" ] && [ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]

for period in 5m 15m 30m 1h daily-08; do
	result="$(printf '{"period":"%s"}\n' "$period" | pool_schedule_set)"
	printf '%s\n' "$result" | jq -e --arg period "$period" '.ok and .schedule == {"enabled":true,"period":$period,"enhanced_filter":false}' >/dev/null
	[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]
done
touch "$test_dir/fail-once"
if result="$(printf '{"enabled":true,"period":"30m"}\n' | pool_schedule_set)"; then
	echo "Ignored failure to change the service period" >&2
	exit 1
fi
pool_schedule_get | jq -e '.schedule == {"enabled":true,"period":"daily-08","enhanced_filter":false}' >/dev/null

if result="$(printf '{"enabled":true,"period":"daily-08","enhanced_filter":true}\n' | pool_schedule_set)"; then
	echo "Enabled enhanced filtering with an unsupported worker" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_enhanced_filter_unavailable"' >/dev/null
cat > "$worker" <<'WORKER'
#!/bin/sh
[ "$1" = features ] || exit 1
printf '{"enhanced_filter":true}\n'
WORKER
pool_schedule_get | jq -e '.enhanced_filter_available == true and .enhanced_chatgpt_streaming == false and .smtp_pool == false and .communication_test_protocol == 0' >/dev/null
cat > "$worker" <<'WORKER'
#!/bin/sh
[ "$1" = features ] || exit 1
printf '{"enhanced_filter":true,"enhanced_chatgpt_streaming":true,"youtube_bulk":false,"smtp_pool":true,"communication_test_protocol":1,"default_test_seconds":600,"smart_auto_pool":true}\n'
WORKER
pool_schedule_get | jq -e '.enhanced_filter_available == true and .enhanced_chatgpt_streaming == true and .smtp_pool == true and .communication_test_protocol == 1 and .smart_auto_pool and .default_test_seconds == 600' >/dev/null
if result="$(printf '{"enabled":true,"period":"daily-08","enhanced_filter":2}\n' | pool_schedule_set)"; then
	echo "Accepted an invalid enhanced filtering setting" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_enhanced_filter_invalid"' >/dev/null
touch "$test_dir/fail-once"
if result="$(printf '{"enabled":true,"period":"5m","enhanced_filter":true}\n' | pool_schedule_set)"; then
	echo "Ignored enhanced scheduler restart failure" >&2
	exit 1
fi
pool_capability_get | jq -e '.status.enhanced_filter == false' >/dev/null
pool_schedule_get | jq -e '.schedule.period == "daily-08" and .schedule.enhanced_filter == false' >/dev/null
printf '{"enabled":true,"period":"daily-08","enhanced_filter":true}\n' | pool_schedule_set | jq -e '.schedule.enhanced_filter == true' >/dev/null
printf '{"enabled":true,"period":"daily-08"}\n' | pool_schedule_set | jq -e '.schedule.enhanced_filter == true' >/dev/null
if result="$(printf '{"enabled":true,"period":"30m"}\n' | LOCALCLASH_TEST_POOL_READ_FAIL=1 pool_schedule_set)"; then
	echo "Saved a new schedule without reading the pool setting" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_capability_unavailable"' >/dev/null
if LOCALCLASH_TEST_POOL_READ_FAIL=1 pool_schedule_service_apply; then
	echo "Reconciled the scheduler without reading the pool setting" >&2
	exit 1
fi
[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]
pool_schedule_get | jq -e '.schedule.period == "daily-08"' >/dev/null

pool_capability_get | jq -e '.status.enhanced_filter == true' >/dev/null
procd_open_instance() { printf '%s\n' "$1" > "$test_dir/instance"; }
procd_set_param() {
	case "$1" in command|env) printf '%s\n' "$@" > "$test_dir/$1" ;; esac
}
procd_append_param() { shift; printf '%s\n' "$@" >> "$test_dir/command"; }
procd_close_instance() { :; }
. "$init_script"
export LOCALCLASH_STATE_DIR="$STATE_DIR"
start_service
grep -qx pool_scheduler "$test_dir/instance"
printf '%s\n' command "$worker" schedule --runtime "$STATE_DIR/.runtime/mihomo" --period daily-08 --enhanced-filter | cmp - "$test_dir/command"
grep -qx 'TZ=Asia/Shanghai' "$test_dir/env"
printf '{"enabled":true,"period":"daily-08","enhanced_filter":false}\n' | pool_schedule_set | jq -e '.schedule.enhanced_filter == false' >/dev/null
start_service
printf '%s\n' command "$worker" schedule --runtime "$STATE_DIR/.runtime/mihomo" --period daily-08 | cmp - "$test_dir/command"

mkdir -p "$STATE_DIR/.runtime/mihomo/qualified-pools"
printf '{"state":"ready","eligible":"1:2","selected":0}\n' > "$STATE_DIR/.runtime/mihomo/qualified-pools/automatic.json"
pool_schedule_get | jq -e '.automatic == null' >/dev/null
printf '{"state":"ready","eligible":663,"selected":200}\n' > "$STATE_DIR/.runtime/mihomo/qualified-pools/automatic.json"
pool_schedule_get | jq -e '.automatic == {"state":"ready","eligible":663,"selected":200}' >/dev/null
printf '{"next_run_at":"2026-11-13T08:00:00+08:00","youtube_bulk":{"measured":4,"reserves":26}}\n' > "$STATE_DIR/.runtime/mihomo/qualified-pools/schedule.json"
pool_schedule_get | jq -e '.next_run_at == "2026-11-13T08:00:00+08:00" and .bulk_measured == 4 and .bulk_reserves == 26' >/dev/null
printf '0\n' > "$test_dir/uci/localclash.pool_schedule.enabled"
rm "$test_dir/instance"
LOCALCLASH_TEST_META=1 start_service
[ ! -f "$test_dir/instance" ]
LOCALCLASH_TEST_META=1 pool_schedule_reconcile
if result="$(printf '{"period":"5m"}\n' | LOCALCLASH_TEST_META=1 pool_schedule_set)"; then
	echo "Changed a Smart schedule on Meta" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_smart_required"' >/dev/null
[ ! -f "$test_dir/running" ] && [ ! -f "$test_dir/enabled" ]
LOCALCLASH_TEST_META=1 pool_schedule_get | jq -e '.schedule.enabled == false and .automatic == null and .next_run_at == ""' >/dev/null
if result="$(LOCALCLASH_TEST_META=1 apply_pool_capability true)"; then
	echo "Activated pools on Meta" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_smart_required"' >/dev/null
pool_schedule_reconcile
[ -f "$test_dir/running" ] && [ -f "$test_dir/enabled" ]
start_service
grep -qx pool_scheduler "$test_dir/instance"

apply_pool_capability false | jq -e '.status.enabled == false' >/dev/null
[ ! -f "$test_dir/enabled" ] && [ ! -f "$test_dir/running" ]
pool_schedule_get | jq -e '.schedule == {"enabled":false,"period":"daily-08","enhanced_filter":false} and .next_run_at == ""' >/dev/null
rm "$test_dir/instance"
start_service
[ ! -f "$test_dir/instance" ]
printf '{"enabled":true,"period":"30m"}\n' | pool_schedule_set | jq -e '.schedule.period == "30m"' >/dev/null
[ ! -f "$test_dir/running" ]
apply_pool_capability true | jq -e '.status.enabled == true' >/dev/null
[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]
pool_schedule_get | jq -e '.schedule == {"enabled":true,"period":"30m","enhanced_filter":false}' >/dev/null

if result="$(printf '{"enabled":false,"period":"15m"}\n' | pool_schedule_set)"; then
	echo "Allowed disabling the mandatory schedule" >&2
	exit 1
fi
printf '%s\n' "$result" | jq -e '.code == "pool_schedule_required"' >/dev/null
pool_schedule_get | jq -e '.schedule.enabled and .schedule.period == "30m" and .schedule_running' >/dev/null
[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]
apply_pool_capability true | jq -e '.status.enabled == true' >/dev/null
[ -f "$test_dir/enabled" ] && [ -f "$test_dir/running" ]

TASK_STATUS="$test_dir/pool-task.json"
for requested in true false; do
	write_task_running "线路池后台任务" pool_capability pool-test "$requested"
	jq -e --argjson requested "$requested" '.task_id == "pool-test" and .running and .requested_enabled == $requested' "$TASK_STATUS" >/dev/null
	write_task_done 0 '{"ok":true}'
	jq -e '.task == "pool_capability" and .task_id == "pool-test" and .done and .result.ok' "$TASK_STATUS" >/dev/null
done

write_task_running "正在后台保存线路池定时设置。" pool_schedule schedule-test true
jq -e '.running and .task == "pool_schedule" and .task_id == "schedule-test" and .cancellable == false' "$TASK_STATUS" >/dev/null
write_task_done 0 '{"ok":true,"schedule":{"enabled":true,"enhanced_filter":true,"period":"15m"}}'
jq -e '.done and .task_id == "schedule-test" and .result.schedule.enhanced_filter' "$TASK_STATUS" >/dev/null

printf 'pool scheduler service tests passed\n'
