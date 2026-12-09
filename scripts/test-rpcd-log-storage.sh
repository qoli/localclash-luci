#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="${repo_root}/openwrt/luci-app-localclash/root/usr/libexec/rpcd/localclash"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
awk '/^method="\$\{1:-\}"/ { exit } { print }' "$helper" > "$test_dir/functions.sh"
# shellcheck disable=SC1090
. "$test_dir/functions.sh"

jsonfilter() {
	python3 -c 'import json,sys; args=sys.argv[1:]; value=json.load(sys.stdin)[args[args.index("-e")+1][2:]]; print(json.dumps(value,separators=(",",":")) if not isinstance(value,str) else value)' "$@"
}

printf 'false\n' > "$test_dir/raw"
call_core() {
	[ "$1 $2" = 'logs storage' ] || return 64
	if [ "${3:-}" = --developer-raw ]; then
		[ "${WRITE_FAILURE:-false}" != true ] || return 1
		printf '%s\n' "$4" > "$test_dir/raw"
	fi
	[ "${READ_FAILURE:-false}" != true ] || return 1
	local value budget
	value="$(cat "$test_dir/raw")"
	[ "${READBACK_MISMATCH:-false}" != true ] || value=false
	budget=67108864
	[ "$value" != true ] || budget=16106127360
	printf '{"schema_version":1,"developer_raw":%s,"budget_bytes":%s}\n' "$value" "$budget"
}

log_storage_get > "$test_dir/default.json"
for value in true false; do
	printf '{"developer_raw":%s}\n' "$value" | log_storage_set > "$test_dir/set-$value.json"
	log_storage_get > "$test_dir/get-$value.json"
done
if printf '{}' | log_storage_set > "$test_dir/invalid.json"; then
	printf 'missing boolean accepted\n' >&2; exit 1
fi
if printf '{"developer_raw":true}' | WRITE_FAILURE=true log_storage_set > "$test_dir/write-failure.json"; then
	printf 'write failure reported success\n' >&2; exit 1
fi
if printf '{"developer_raw":true}' | READBACK_MISMATCH=true log_storage_set > "$test_dir/mismatch.json"; then
	printf 'readback mismatch reported success\n' >&2; exit 1
fi
if READ_FAILURE=true log_storage_get > "$test_dir/read-failure.json"; then
	printf 'unsupported Core reported success\n' >&2; exit 1
fi

python3 - "$test_dir" "$repo_root" <<'PY'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1]); root=pathlib.Path(sys.argv[2])
assert json.loads((p/'default.json').read_text())['storage']['developer_raw'] is False
for value,budget in [(True,16106127360),(False,67108864)]:
    for method in ['set','get']:
        result=json.loads((p/f'{method}-{str(value).lower()}.json').read_text())
        assert result['ok'] is True and result['storage']['developer_raw'] is value
        assert result['storage']['budget_bytes']==budget
for file,code in [('invalid','log_storage_invalid'),('write-failure','log_storage_write_failed'),('mismatch','log_storage_readback_mismatch'),('read-failure','log_storage_read_failed')]:
    result=json.loads((p/f'{file}.json').read_text()); assert result['ok'] is False and result['code']==code, result
acl=json.loads((root/'openwrt/luci-app-localclash/root/usr/share/rpcd/acl.d/luci-app-localclash.json').read_text())['luci-app-localclash']
assert 'log_storage_get' in acl['read']['ubus']['localclash']
assert 'log_storage_set' not in acl['read']['ubus']['localclash']
assert 'log_storage_set' in acl['write']['ubus']['localclash']
PY
printf 'rpcd log storage tests passed\n'
