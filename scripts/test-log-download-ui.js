'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '../openwrt/luci-app-localclash');
const source = fs.readFileSync(path.join(root, 'htdocs/luci-static/resources/localclash/log-download.js'), 'utf8');
const acl = JSON.parse(fs.readFileSync(path.join(root, 'root/usr/share/rpcd/acl.d/luci-app-localclash.json')))['luci-app-localclash'];
assert(acl.read.ubus.localclash.includes('logs_export_info'));
assert(!acl.read.ubus.localclash.includes('logs_export_stream'));
assert.deepEqual(acl.read.file, { '/usr/libexec/localclash/log-download': [ 'exec' ] });
assert.deepEqual(acl.read['cgi-io'], [ 'exec' ]);
assert(!acl.read.ubus.file);
assert(!source.includes('new Blob'));

async function test() {
	let info = { ok: true, filename: 'localclash-logs-20261210T120000Z.zip', max_window_seconds: 43200 };
	const forms = [];
	const children = [];
	let submissions = 0;
	const document = { body: {
		appendChild: node => children.push(node),
		removeChild: node => { children.splice(children.indexOf(node), 1); }
	} };
	function E(tag, attrs = {}, nodes = []) {
		const node = { tag, ...attrs, children: nodes, textContent: '' };
		if (tag === 'form') {
			node.submit = () => { submissions++; forms.push(node); };
		}
		return node;
	}
	const api = new Function('baseclass', 'rpc', 'E', '_', 'L', 'document', source)(
		{ extend: x => x },
		{ declare: spec => {
			assert.equal(spec.method, 'logs_export_info');
			assert.equal(spec.reject, true);
			return async () => { if (info instanceof Error) throw info; return info; };
		} }, E, s => s,
		{ env: { cgi_base: '/cgi-bin', sessionid: 'test-session' } }, document
	);
	const controls = api.controls();
	const [message, button, status] = controls.children;
	assert.match(message.children[0], /仍留存/);
	assert.match(message.children[0], /无需建立 GitHub Issue/);
	const click = () => button.click({ preventDefault() {} });
	await click();
	assert.equal(submissions, 1);
	assert.equal(button.disabled, false);
	assert.equal(children.length, 0);
	assert.match(status.textContent, /已请求下载/);
	assert.equal(forms[0].action, '/cgi-bin/cgi-exec');
	const fields = Object.fromEntries(forms[0].children.map(n => [n.name, n.value]));
	assert.deepEqual(fields, {
		sessionid: 'test-session', command: '/usr/libexec/localclash/log-download',
		filename: 'localclash-logs-20261210T120000Z.zip', mimetype: 'application/zip'
	});
	await click();
	assert.equal(submissions, 2);
	for (const failure of [
		{ ok: false, message: 'Core 不支持 ZIP' },
		{ ...info, max_window_seconds: 86400 },
		{ ...info, filename: '../unsafe.zip' },
		new Error('Permission denied'),
		null
	]) {
		info = failure;
		await click();
		assert.equal(submissions, 2);
		assert.equal(button.disabled, false);
		assert.match(status.textContent, /下载准备失败/);
	}
	button.disabled = true;
	await click();
	assert.equal(submissions, 2);
	console.log('ZIP download UI, capability errors and narrow ACL tests passed');
}

test().catch(err => { console.error(err); process.exitCode = 1; });
