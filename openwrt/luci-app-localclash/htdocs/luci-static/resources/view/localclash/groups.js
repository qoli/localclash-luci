'use strict';
'require view';
'require rpc';
'require ui';
'require localclash.style as localclashStyle';

var getGroups = rpc.declare({
	object: 'localclash', method: 'policy_groups_get', expect: { '': {} }
});
var changeGroup = rpc.declare({
	object: 'localclash', method: 'policy_group_set_async', params: [ 'operation', 'id' ], expect: { '': {} }
});
var getTask = rpc.declare({
	object: 'localclash', method: 'task_status', expect: { '': {} }
});

function readGroups() {
	return getGroups().then(function(result) {
		var status = result && result.status;
		if (result && result.code === 'command_failed')
			throw new Error(_('无法读取出口分组。请检查核心版本、基础资源和当前模板。'));
		if (!result || result.ok !== true || !status || typeof status.supported !== 'boolean' || !Array.isArray(status.groups))
			throw new Error(result && result.message || _('请先更新 localClash 核心和基础资源。'));
		return status;
	});
}

async function waitForGroupChange(taskId) {
	for (;;) {
		var task = await getTask();
		if (!task || !taskId || task.task !== 'policy_group' || task.task_id !== taskId)
			throw new Error(_('任务已变化，请刷新页面核对出口分组。'));
		if (task.done) {
			if (task.result && task.result.code === 'policy_group_in_use' && task.result.details)
				throw new Error(_('自定义补丁“') + task.result.details.patch_id + _('”仍在使用“') +
					task.result.details.group + _('”。请先在 MCP 中调整该补丁。'));
			if (task.result && task.result.code === 'command_failed')
				throw new Error(_('分组应用失败，请在概览中查看最近任务的详细信息。'));
			if (!task.result || task.result.ok !== true)
				throw new Error(task.result && task.result.message || _('未能应用出口分组，请检查任务日志。'));
			return task.result;
		}
		if (!task.running)
			throw new Error(_('任务状态不可用，请刷新页面重试。'));
		await new Promise(function(resolve) { window.setTimeout(resolve, 1000); });
	}
}

function groupPanel(status) {
	if (!status.supported) {
		var message = !status.template ? _('请先在概览中完成初始化。') :
			status.template === 'minimal' ?
				_('当前使用基础模板，已包含完整分流规则。代理服务共用“代理出口”，不提供独立服务分组。') :
				_('请更新核心和基础资源，并在概览中同步当前策略模板。');
		return E('p', { 'class': 'localclash-muted' }, [ message ]);
	}

	var fixed = status.groups.filter(function(g) { return g.required; });
	var active = status.groups.filter(function(g) { return !g.required && g.enabled; });
	var available = status.groups.filter(function(g) { return !g.required && !g.enabled; });
	var progress = E('p', { 'class': 'localclash-muted', 'role': 'status' }, []);
	var controls = [];
	var busy = false;

	async function apply(operation, group, pendingId) {
		if (busy)
			return;
		busy = true;
		controls.forEach(function(el) { el.disabled = true; });
		progress.className = 'localclash-muted';
		progress.textContent = _('正在验证配置并应用分组，关闭页面后任务会继续执行。');
		try {
			if (!pendingId) {
				var started = await changeGroup(operation, group.id);
				if (!started || !started.started || !started.task_id)
					throw new Error(started && (started.message || started.summary) || _('无法启动分组任务。'));
				pendingId = started.task_id;
			}
			var result = await waitForGroupChange(pendingId);
			var expectedId = group ? group.id : result.status && result.status.id;
			var expectedOperation = operation || result.status && result.status.operation;
			var updated = await readGroups();
			if (!updated.supported || ![ 'add', 'remove' ].includes(expectedOperation) || !updated.groups.some(function(item) {
				return !item.required && item.id === expectedId && item.enabled === (expectedOperation === 'add');
			}))
				throw new Error(_('回读的分组与选择不一致，请刷新页面核对。'));
			var container = document.getElementById('localclash-group-panel');
			if (container)
				container.replaceChildren(groupPanel(updated));
			var text = result.status && result.status.reloaded ? _('分组已保存，运行中的 Mihomo 已重新加载配置。') : _('出口分组已保存。');
			ui.addNotification(null, E('p', {}, [ text ]), 'info');
		} catch (err) {
			progress.textContent = err.message || String(err);
			progress.className = 'localclash-error';
			controls.forEach(function(el) { el.disabled = false; });
			busy = false;
			if (selector)
				showSelection();
		}
	}

	var content = [];
	var selector, add, hint;
	function showSelection() {
		var selected = available.find(function(g) { return g.id === selector.value; });
		add.disabled = busy || !selected;
		hint.textContent = selected ? _('当前使用 ') + selected.fallback + _('，添加后可在 Dashboard 单独选择出口。') : '';
	}

	if (available.length) {
		selector = E('select', {
			'class': 'cbi-input-select', 'aria-label': _('选择服务'), 'change': showSelection
		}, [ E('option', { 'value': '' }, [ _('选择服务…') ]) ].concat(available.map(function(g) {
			return E('option', { 'value': g.id }, [ g.name ]);
		})));
		add = E('button', {
			'type': 'button', 'class': 'btn cbi-button cbi-button-add', 'disabled': 'disabled',
			'click': function() {
				var selected = available.find(function(g) { return g.id === selector.value; });
				if (selected)
					return apply('add', selected);
			}
		}, [ _('添加分组') ]);
		hint = E('small', { 'class': 'localclash-group-hint', 'aria-live': 'polite' }, []);
		controls.push(selector, add);
		content.push(E('div', { 'class': 'localclash-group-picker' }, [ selector, add ]), hint);
	}

	var rows = active.map(function(group) {
		var remove = E('button', {
			'type': 'button', 'class': 'btn cbi-button cbi-button-remove',
			'aria-label': _('删除 ') + group.name, 'click': function() { return apply('remove', group); }
		}, [ _('删除') ]);
		controls.push(remove);
		return E('div', { 'class': 'localclash-group-row' }, [
			E('div', {}, [
				E('strong', {}, [ group.name ]),
				E('small', {}, [ _('删除后使用 ') + group.fallback ])
			]),
			remove
		]);
	});
	content.push(progress, E('section', { 'class': 'cbi-section' }, [
		E('h3', {}, [ _('已添加的服务分组') ]),
		rows.length ? E('div', {}, rows) :
			E('p', { 'class': 'localclash-muted' }, [ _('当前没有独立服务分组，所有服务规则仍然生效。') ])
	]), E('section', { 'class': 'cbi-section' }, [
		E('h3', {}, [ _('线路池分组') ]),
		E('p', { 'class': 'localclash-muted' }, [ _('这些分组由系统保留，不能删除。可用线路由当前核心和线路池设置决定。') ]),
		E('strong', {}, [ fixed.map(function(g) { return g.name; }).join('　') ])
	]));
	if (status.pendingTask)
		apply(null, null, status.pendingTask);
	return E('div', {}, content);
}

return view.extend({
	load: async function() {
		try {
			var data = await Promise.all([ readGroups(), getTask() ]);
			if (data[1] && data[1].task === 'policy_group' && data[1].running && data[1].task_id)
				data[0].pendingTask = data[1].task_id;
			return data[0];
		} catch (err) {
			return { error: err.message || String(err) };
		}
	},
	render: function(status) {
		return E('main', { 'class': 'cbi-map localclash-view localclash-groups', 'role': 'main' }, [
			localclashStyle.stylesheet(),
			E('h2', {}, [ _('出口分组') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('给服务添加独立出口后，可在 Dashboard 选择线路。删除分组会保留分流规则。更新时会保留你的选择。')
			]),
			E('div', { 'id': 'localclash-group-panel' }, [
				status.error ? E('p', { 'class': 'localclash-error' }, [ status.error ]) : groupPanel(status)
			])
		]);
	}
});
