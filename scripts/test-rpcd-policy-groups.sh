#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export LOCALCLASH_STATE_DIR="$tmp/state"
export LOCALCLASH_CORE="$tmp/core"
export PATH="$tmp:$PATH"
mkdir "$LOCALCLASH_STATE_DIR"

# Exercise real rpcd dispatch and the detached worker with isolated host files.
sed "s|/tmp/localclash-|$tmp/localclash-|g" "$root/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash" > "$tmp/helper"
cat > "$tmp/jsonfilter" <<'FILTER'
#!/bin/sh
expression="${4:-}"
case "$1" in
	-i) jq -r ".${expression#@.} | select(. != null)" "$2" ;;
	-s) printf '%s\n' "$2" | jq -r ".${expression#@.} | select(. != null)" ;;
	*) exit 1 ;;
esac
FILTER
cat > "$tmp/core" <<'CORE'
#!/bin/sh
set -eu
cd "$LOCALCLASH_WORKDIR"
printf '%s\n' "$*" >> calls
case "$*" in
	"config groups --json") ;;
	"config groups --add netflix --json") touch netflix ;;
	"config groups --remove netflix --json") rm netflix ;;
	"config groups --remove smtp --json") printf '{"ok":false,"message":"required"}\n'; exit 1 ;;
	*) exit 1 ;;
esac
enabled=false
if [ -e netflix ]; then enabled=true; fi
printf '{"ok":true,"changed":true,"status":{"supported":true,"reloaded":false,"groups":[{"id":"netflix","enabled":%s}]}}\n' "$enabled"
CORE
chmod +x "$tmp/helper" "$tmp/core" "$tmp/jsonfilter"
"$tmp/helper" list | jq -e '.policy_groups_get and .policy_group_set_async and (has("config_setting_run") | not)' >/dev/null
"$tmp/helper" call policy_groups_get | jq -e '.status.groups[0].enabled == false' >/dev/null
for bad in '{"operation":"edit","id":"netflix"}' '{"operation":"add","id":"../media"}' '{"operation":"add","id":"-unsafe"}' '{"operation":"remove","id":"x y"}'; do
	if printf '%s\n' "$bad" | "$tmp/helper" call policy_group_set_async > "$tmp/error"; then
		echo "unexpectedly accepted $bad" >&2
		exit 1
	fi
	jq -e '.code == "policy_group_invalid"' "$tmp/error" >/dev/null
done
test "$(wc -l < "$tmp/state/calls")" -eq 1

change() {
	local operation="$1" group="$2" expected="$3" task_id
	task_id="$(printf '{"ubus_rpc_session":"private","extra":"private","operation":"%s","id":"%s"}\n' "$operation" "$group" | "$tmp/helper" call policy_group_set_async | jq -er 'select(.started and .cancellable == false) | .task_id')"
	for attempt in {1..120}; do
		if [ ! -d "$tmp/localclash-helper.lock" ] && [ -s "$tmp/localclash-task-status.json" ]; then break; fi
		sleep 0.1
	done
	jq -e --arg id "$task_id" --argjson success "$expected" '.task == "policy_group" and .task_id == $id and .done and .cancellable == false and .result.ok == $success' "$tmp/localclash-task-status.json" >/dev/null
	if [ "$expected" = true ]; then
		jq -e --arg id "$group" --arg operation "$operation" '.result.status.id == $id and .result.status.operation == $operation and .result.status.reloaded == false' "$tmp/localclash-task-status.json" >/dev/null
	fi
	if grep -q 'private' "$tmp/localclash-task-input.json" "$tmp/state/calls" 2>/dev/null; then exit 1; fi
}
change add netflix true
"$tmp/helper" call policy_groups_get | jq -e '.status.groups[0].enabled' >/dev/null
change remove smtp false
"$tmp/helper" call policy_groups_get | jq -e '.status.groups[0].enabled' >/dev/null
change remove netflix true
"$tmp/helper" call policy_groups_get | jq -e '.status.groups[0].enabled == false' >/dev/null
echo 'rpcd policy group tests passed'
