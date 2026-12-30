'use strict';

const fs = require('fs');
const path = require('path');
const assert = require('assert').strict;
const base = path.join(__dirname, '../openwrt/luci-app-localclash');
const source = fs.readFileSync(path.join(base, 'htdocs/luci-static/resources/view/localclash/groups.js'), 'utf8');
const menu = require(path.join(base, 'root/usr/share/luci/menu.d/luci-app-localclash.json'));
const acl = require(path.join(base, 'root/usr/share/rpcd/acl.d/luci-app-localclash.json'))['luci-app-localclash'];

assert.equal(menu['admin/services/localclash/groups'].action.path, 'localclash/groups');
assert(acl.read.ubus.localclash.includes('policy_groups_get'));
assert(!acl.read.ubus.localclash.includes('policy_group_set_async'));
assert(acl.write.ubus.localclash.includes('policy_group_set_async'));
assert(!acl.write.ubus.localclash.includes('config_setting_run'));

function harness(mode) {
	const nodes = {}, calls = [], notifications = [];
	const groups = [
		{ id: 'chatgpt', name: 'ChatGPT', required: true, enabled: true },
		{ id: 'smtp', name: 'SMTP', required: true, enabled: true },
		{ id: 'media', name: '影音', enabled: true, fallback: '代理出口' },
		{ id: 'netflix', name: 'Netflix', enabled: false, fallback: '影音' }
	];
	let pending;
	const rpc = { declare: ({ method }) => async (...args) => {
		calls.push([ method, ...args ]);
		if (method === 'policy_groups_get') {
			if (mode === 'old') return { ok: false, message: '请更新核心' };
			if (mode === 'minimal') return { ok: true, status: { template: 'minimal', supported: false, groups: [] } };
			if (mode === 'outofsync') return { ok: true, status: { template: 'localclash-default', supported: false, groups: [] } };
			return { ok: true, status: { template: 'localclash-default', supported: true, groups: JSON.parse(JSON.stringify(groups)) } };
		}
		if (method === 'policy_group_set_async') {
			pending = args;
			return { ok: true, started: true, task_id: 'test' };
		}
		assert.equal(method, 'task_status');
		if (!pending && mode === 'resume') {
			pending = [ 'add', 'netflix' ];
			return { task: 'policy_group', task_id: 'test', running: true };
		}
		if (!pending) return { running: false };
		const [ operation, id ] = pending;
		if (!mode || mode === 'resume') groups.find(g => g.id === id).enabled = operation === 'add';
		if (mode === 'dependent') return { task: 'policy_group', task_id: 'test', done: true,
			result: { ok: false, code: 'policy_group_in_use', details: { patch_id: 'user.office', group: '影音' } } };
		return { task: 'policy_group', task_id: mode === 'stale' ? 'other' : 'test', done: true,
			result: { ok: mode !== 'failed', message: '验证失败', status: { reloaded: true, id, operation } } };
	}};
	function E(tag, attrs, children) {
		const el = { tag, attrs, children, disabled: !!attrs.disabled, replaceChildren(...next) { this.children = next; } };
		if (attrs.id) nodes[attrs.id] = el;
		return el;
	}
	const view = new Function('view', 'rpc', 'ui', 'localclashStyle', 'E', '_', 'document', source)(
		{ extend: methods => methods }, rpc, { addNotification: (_, text) => notifications.push(text) },
		{ stylesheet: () => '' }, E, text => text, { getElementById: id => nodes[id] }
	);
	function elements(root) {
		return typeof root === 'object' ? [ root ].concat(root.children.flatMap(elements)) : [];
	}
	return { calls, notifications, view, items: () => elements(nodes['localclash-group-panel']) };
}

async function render(mode) {
	const h = harness(mode);
	h.view.render(await h.view.load());
	return h;
}

(async function() {
	for (const mode of [ 'minimal', 'old', 'outofsync' ]) {
		const h = await render(mode);
		assert(!h.items().some(e => e.tag === 'button' || e.tag === 'select'));
	}
	const resumed = await render('resume');
	await new Promise(resolve => setImmediate(resolve));
	assert.equal(resumed.notifications.length, 1);
	assert(!resumed.calls.some(c => c[0] === 'policy_group_set_async'));
	assert(resumed.items().some(e => e.attrs['aria-label'] === '删除 Netflix'));
	const blocked = await render('dependent');
	await blocked.items().find(e => e.attrs['aria-label'] === '删除 影音').attrs.click();
	assert.equal(blocked.notifications.length, 0);
	assert(blocked.items().find(e => e.attrs.role === 'status').textContent.includes('user.office'));
	for (const mode of [ '', 'failed', 'stale', 'nochange' ]) {
		const h = await render(mode);
		const select = h.items().find(e => e.tag === 'select');
		assert.deepEqual(select.children.map(c => c.attrs.value), [ '', 'netflix' ]);
		assert.equal(h.items().filter(e => e.tag === 'button').length, 2);
		const add = h.items().find(e => e.tag === 'button');
		assert(add.disabled);
		select.value = 'netflix';
		select.attrs.change();
		assert(!add.disabled);
		assert(h.items().some(el => (el.textContent || '').includes('当前使用 影音')));
		await add.attrs.click();
		assert.deepEqual(h.calls[2], [ 'policy_group_set_async', 'add', 'netflix' ]);
		if (mode) {
			assert.equal(h.notifications.length, 0);
			assert(h.items().find(e => e.attrs.role === 'status').className === 'localclash-error');
			assert(!add.disabled);
			continue;
		}
		assert.equal(h.notifications.length, 1);
		assert.equal(h.calls.at(-1)[0], 'policy_groups_get');
		assert(!h.items().some(e => e.tag === 'select'));
		const remove = h.items().find(e => e.attrs['aria-label'] === '删除 Netflix');
		await remove.attrs.click();
		assert.deepEqual(h.calls.at(-3), [ 'policy_group_set_async', 'remove', 'netflix' ]);
		assert.equal(h.notifications.length, 2);
		assert(h.items().some(e => e.tag === 'select'));
		assert(!h.items().some(e => /删除 (ChatGPT|SMTP)/.test(e.attrs['aria-label'])));
	}
	console.log('policy group view tests passed');
})().catch(err => { console.error(err); process.exitCode = 1; });
