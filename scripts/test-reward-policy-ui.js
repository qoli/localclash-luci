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
	let policy = { configured: true, applied: false, snapshot_revision: 0, runtime: 'ready' };
	let writes = 0;
	let readOverride = null;
	let writeOverride = null;
	const polls = [];
	const controls = vm.runInNewContext('(function(){ String.prototype.format = function(value) { return this.replace("%s", value); };' + source.replace('return view.extend({', 'return rewardPolicyControls; return view.extend({') + '})()', {
		_: text => text,
		E: (tag, attrs, children) => Object.assign({ children }, attrs),
		poll: { add: fn => polls.push(fn) },
		rpc: { declare: spec => async requested => {
			if (spec.method === 'reward_policy_set') {
				writes++;
				if (writeOverride) return writeOverride(requested);
				policy = { configured: requested, applied: null, snapshot_revision: 0, runtime: 'unavailable' };
			} else {
				assert.equal(spec.method, 'reward_policy_get');
				if (readOverride) return readOverride();
			}
			return { ok: true, policy };
		} }
	});
	const { children: [label, status] } = controls();
	const checkbox = label.children[0];
	await new Promise(resolve => setImmediate(resolve));
	assert.equal(checkbox.checked, true);
	assert.match(status.textContent, /等待 LocalClash 发布 apply 快照/);
	assert.equal(writes, 0);
	assert.equal(polls.length, 1);
	policy = { configured: true, applied: true, snapshot_revision: 81, runtime: 'ready' };
	await polls[0]();
	assert.match(status.textContent, /已开启.*81/);
	checkbox.checked = false;
	checkbox.change();
	await new Promise(resolve => setImmediate(resolve));
	assert.equal(writes, 1);
	assert.equal(checkbox.checked, false);
	assert.match(status.textContent, /控制器不可用/);
	assert.doesNotMatch(status.textContent, /Mihomo.*启动时读取|更新/);
	policy = { configured: false, applied: false, snapshot_revision: 82, runtime: 'ready' };
	await polls[0]();
	assert.match(status.textContent, /已关闭.*继续采集/);
	assert.equal(checkbox.checked, false);

	for (const configured of [true, false]) {
		policy = { configured, applied: null, snapshot_revision: 0, runtime: 'unsupported' };
		const { children: [setting, message] } = controls();
		await new Promise(resolve => setImmediate(resolve));
		assert.equal(setting.children[0].checked, configured);
		assert.match(message.textContent, configured ? /已设为开启/ : /已设为关闭/);
		assert.match(message.textContent, /外部权重快照能力/);
		assert.doesNotMatch(message.textContent, /请更新|开关接口|启动时会读取|核心已启用|核心已停用/);
	}
	assert.equal(writes, 1);

	// A read started before a click must not overwrite the completed write.
	let finishOldRead;
	readOverride = () => new Promise(resolve => { finishOldRead = resolve; });
	const staleRead = polls[0]();
	writeOverride = async requested => ({ ok: true, policy: { configured: requested, applied: requested, snapshot_revision: 83, runtime: 'ready' } });
	checkbox.checked = true;
	checkbox.change();
	await new Promise(resolve => setImmediate(resolve));
	finishOldRead({ ok: true, policy: { configured: false, applied: false, snapshot_revision: 82, runtime: 'ready' } });
	await staleRead;
	assert.equal(checkbox.checked, true);
	assert.match(status.textContent, /已开启.*83/);
	assert.equal(writes, 2);
}
test().catch(err => { console.error(err); process.exitCode = 1; });
