'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const source = fs.readFileSync(path.resolve(__dirname, '../openwrt/luci-app-localclash/htdocs/luci-static/resources/view/localclash/overview.js'), 'utf8');
const restart = () => {};
const start = () => {};
const context = vm.createContext({
	_: text => text,
	productStatus: data => data.status,
	subscriptionConfigured: () => true,
	componentInstalled: () => true,
	takeoverState: () => '已生效',
	dashboardURL: '',
	callRuntimeRestart: restart,
	callRuntimeStartTakeover: start,
	liveTaskButton: (label, action) => ({ label, action }),
	runtimeStopButton: () => ({ label: '停止' })
});
for (const name of ['formatText', 'runtimeRunning', 'classify', 'statePanelActions']) {
	const match = source.match(new RegExp('^function ' + name + '\\([^]*?^}', 'm'));
	assert(match, 'missing ' + name);
	vm.runInContext(match[0], context);
}
const data = { core: { installed: true }, base_assets: { installed: true }, status: { runtime: {
	running: true, selected_core: 'smart', running_core: 'meta', core_switch_pending: true
} } };
let state = context.classify(data, {}, {});
assert.strictEqual(state.id, 'running');
assert.strictEqual(state.title, '运行中 · 核心待切换');
assert(state.coreMessage.includes('当前运行 Meta，已选择 Smart'));
let actions = context.statePanelActions(state);
assert.strictEqual(actions[0].label, '应用所选核心');
assert.strictEqual(actions[0].action, restart, 'pending selection must use coordinated process restart');
assert(!actions.some(action => action.action === start), 'must not offer start while the previous core runs');
data.status.runtime = { running: true, selected_core: 'smart', running_core: 'smart', core_switch_pending: false };
state = context.classify(data, {}, {});
assert.strictEqual(state.title, '运行中');
assert.strictEqual(context.statePanelActions(state)[0].label, '重启');
data.status.runtime = { running: false, selected_core: 'smart', core_switch_pending: false };
state = context.classify(data, {}, {});
assert.strictEqual(state.id, 'runtime_stopped');
assert.strictEqual(context.statePanelActions(state)[0].action, start);
process.stdout.write('Core selection UI tests passed\n');
