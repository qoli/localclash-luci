'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '../openwrt/luci-app-localclash');
const source = fs.readFileSync(path.join(root, 'htdocs/luci-static/resources/view/localclash/index.js'), 'utf8');
const acl = JSON.parse(fs.readFileSync(path.join(root, 'root/usr/share/rpcd/acl.d/luci-app-localclash.json')))['luci-app-localclash'];
assert(acl.read.ubus.localclash.includes('reward_policy_get'));
assert(!acl.read.ubus.localclash.includes('reward_policy_set'));
assert(acl.write.ubus.localclash.includes('reward_policy_set'));

async function test() {
	let policy = { configured: true, applied: true, snapshot_revision: 0, runtime: 'ready' };
	let writes = 0;
	const controls = vm.runInNewContext('(function(){' + source.replace('return view.extend({', 'return rewardPolicyControls; return view.extend({') + '})()', {
		_: text => text,
		E: (tag, attrs, children) => Object.assign({ children }, attrs),
		rpc: { declare: spec => async requested => {
			if (spec.method === 'reward_policy_set') {
				writes++;
				assert.equal(requested, false);
				policy = { configured: false, applied: null, snapshot_revision: 0, runtime: 'unavailable' };
			} else {
				assert.equal(spec.method, 'reward_policy_get');
			}
			return { ok: true, policy };
		} }
	});
	const { children: [label, status] } = controls();
	const checkbox = label.children[0];
	await new Promise(resolve => setImmediate(resolve));
	assert.equal(checkbox.checked, true);
	assert.match(status.textContent, /等待首份/);
	assert.equal(writes, 0);
	checkbox.checked = false;
	checkbox.change();
	await new Promise(resolve => setImmediate(resolve));
	assert.equal(writes, 1);
	assert.equal(checkbox.checked, false);
	assert.match(status.textContent, /控制器不可用/);
}
test().catch(err => { console.error(err); process.exitCode = 1; });
