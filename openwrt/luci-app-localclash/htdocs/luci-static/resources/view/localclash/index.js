'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require localclash.style as localclashStyle';
'require localclash.task-logs as taskLogs';
'require localclash.log-download as logDownload';
'require localclash.dashboard as dashboardAccess';

var callStatus = rpc.declare({
	object: 'localclash',
	method: 'status',
	expect: { '': {} }
});

var dashboardURL = null;
var callRewardPolicyGet = rpc.declare({
	object: 'localclash', method: 'reward_policy_get', expect: { '': {} }
});
var callRewardPolicySet = rpc.declare({
	object: 'localclash', method: 'reward_policy_set', params: [ 'applied' ], expect: { '': {} }
});
var callLogStorageGet = rpc.declare({
	object: 'localclash', method: 'log_storage_get', expect: { '': {} }
});
var callLogStorageSet = rpc.declare({
	object: 'localclash', method: 'log_storage_set', params: [ 'developer_raw' ], expect: { '': {} }
});
var callBootstrapCoreAsync = rpc.declare({
	object: 'localclash',
	method: 'bootstrap_core_async',
	expect: { '': {} }
});

var callTaskStatus = rpc.declare({
	object: 'localclash',
	method: 'task_status',
	expect: { '': {} }
});

var callTaskCancel = rpc.declare({
	object: 'localclash',
	method: 'task_cancel',
	expect: { '': {} }
});

var callServiceEnsure = rpc.declare({
	object: 'localclash',
	method: 'service_ensure',
	expect: { '': {} }
});

var callServiceStart = rpc.declare({
	object: 'localclash',
	method: 'service_start',
	expect: { '': {} }
});

var callServiceStop = rpc.declare({
	object: 'localclash',
	method: 'service_stop',
	expect: { '': {} }
});

var callRuntimeStart = rpc.declare({
	object: 'localclash',
	method: 'runtime_start',
	expect: { '': {} }
});

var callRuntimeStartTakeover = rpc.declare({
	object: 'localclash',
	method: 'runtime_start_takeover',
	expect: { '': {} }
});

var callRuntimeRestart = rpc.declare({
	object: 'localclash',
	method: 'runtime_restart',
	expect: { '': {} }
});

var callRuntimeStop = rpc.declare({
	object: 'localclash',
	method: 'runtime_stop',
	expect: { '': {} }
});

var callComponentUpdateAsync = rpc.declare({
	object: 'localclash',
	method: 'component_update_async',
	params: [ 'component' ],
	expect: { '': {} }
});

var callTakeoverStatus = rpc.declare({
	object: 'localclash',
	method: 'takeover_status',
	expect: { '': {} }
});

var callTakeoverLogs = rpc.declare({
	object: 'localclash',
	method: 'takeover_logs',
	expect: { '': {} }
});

var callTakeoverApply = rpc.declare({
	object: 'localclash',
	method: 'takeover_apply',
	expect: { '': {} }
});

var callTakeoverStop = rpc.declare({
	object: 'localclash',
	method: 'takeover_stop',
	expect: { '': {} }
});

var callBootRestoreEnable = rpc.declare({
	object: 'localclash',
	method: 'boot_restore_enable',
	expect: { '': {} }
});

var callBootRestoreDisable = rpc.declare({
	object: 'localclash',
	method: 'boot_restore_disable',
	expect: { '': {} }
});

var callLuciUpdate = rpc.declare({
	object: 'localclash',
	method: 'luci_update_async',
	expect: { '': {} }
});

var callLuciUpdateCheck = rpc.declare({
	object: 'localclash',
	method: 'luci_update_check',
	nobatch: true,
	reject: true,
	expect: { '': {} }
});

var callReset = rpc.declare({
	object: 'localclash',
	method: 'reset',
	expect: { '': {} }
});

function statusText(value) {
	if (value === null || value === undefined || value === '')
		return '-';

	if (typeof value === 'boolean')
		return value ? _('是') : _('否');

	return String(value);
}

function replaceContent(id, content) {
	var node = document.getElementById(id);
	var items = Array.isArray(content) ? content : [ content ];

	if (!node)
		return;

	while (node.firstChild)
		node.removeChild(node.firstChild);

	items.forEach(function(item) {
		if (item === null || item === undefined)
			return;
		if (typeof item === 'string')
			node.appendChild(document.createTextNode(item));
		else
			node.appendChild(item);
	});
}

function coreFlavorText(value) {
	if (value === 'meta')
		return 'Meta';
	if (value === 'smart')
		return 'Smart';
	return statusText(value);
}

function defaultTemplateText(value) {
	if (value === 'patch_set')
		return _('Patch 集合');
	if (value === 'legacy')
		return _('传统单文件');
	if (value === 'missing')
		return _('缺失');
	if (value)
		return _('已安装');
	return statusText(value);
}

function defaultPatchStatusText(baseAssets) {
	if (!baseAssets || !baseAssets.default_template)
		return '-';
	if (baseAssets.default_patches_installed && baseAssets.default_patch_count)
		return formatText(_('已安装（%s 个）'), baseAssets.default_patch_count || 0);
	if (baseAssets.default_patches_installed)
		return _('已安装');
	if (baseAssets.default_patch_count)
		return formatText(_('缺失（清单 %s 个）'), baseAssets.default_patch_count || 0);
	return _('缺失');
}

function takeoverFailureText(failure) {
	var code = failure && failure.code ? String(failure.code) : '';
	var message = failure && failure.message ? String(failure.message) : String(failure || '');

	if (/timeout|timed out|takeover_status_timeout/i.test(code + ' ' + message))
		return _('状态查询超时（实际接管状态未知，请重试）');

	return formatText(_('状态查询失败（实际接管状态未知）：%s'), message || code || _('未知错误'));
}

function takeoverSummary(takeover) {
	if (takeover && takeover.pending === true)
		return _('检查中…');

	var status = takeover && takeover.status ? takeover.status : takeover;

	if (takeover && takeover.ok === false)
		return takeoverFailureText(takeover);

	if (status && typeof status === 'object') {
		if (status.effective === true)
			return _('已生效');
		if (status.effective === false)
			return _('未生效');
		if (status.active === true || status.running === true || status.enabled === true)
			return _('已生效');
		if (status.active === false || status.running === false || status.enabled === false)
			return _('未生效');
		if (status.profile_mode || status.runtime_running !== undefined)
			return [
				status.effective ? _('已生效') : _('未生效'),
				status.profile_mode ? 'profile=' + status.profile_mode : null,
				status.runtime_running !== undefined ? 'runtime=' + status.runtime_running : null
			].filter(Boolean).join(', ');
	}

	return statusText(takeover);
}

function productStatus(data) {
	var status = data && data.status ? data.status : {};

	if (status.status)
		return status.status;
	return status;
}

function boolState(value, trueText, falseText) {
	if (value === true)
		return trueText || _('是');
	if (value === false)
		return falseText || _('否');
	return '-';
}

function detailList(items) {
	return items.filter(function(item) {
		return item !== null && item !== undefined && item !== '';
	}).map(statusText).join(' · ');
}

function statusWithDetails(summary, details) {
	var detail = detailList(details || []);

	if (!detail)
		return statusText(summary);
	return statusText(summary) + ' · ' + detail;
}

function componentInstalled(status, name) {
	var components = status.components || {};
	var component = components[name] || {};

	return component.installed === true;
}

function subscriptionConfigured(status) {
	var subscription = status.subscription || {};

	return subscription.configured === true;
}

function runtimeRunning(status) {
	var runtime = status.runtime || {};

	return runtime.running === true;
}

function luciPackageSummary(data, updateCheck) {
	var luciPackage = data.luci_package || {};
	var current = updateCheck && updateCheck.current_version ? updateCheck.current_version : luciPackage.version;
	var latest = updateCheck && updateCheck.latest_version ? updateCheck.latest_version : null;

	if (updateCheck && updateCheck.update_available === true)
		return statusWithDetails(formatText(_('%s → %s'), current, latest), [
			luciPackage.manager ? 'manager=' + luciPackage.manager : null,
			updateCheck.release_tag ? 'release=' + updateCheck.release_tag : null,
			luciPackage.latest_url
		]);

	if (updateCheck && updateCheck.relation === 'equal')
		return statusWithDetails(formatText(_('%s（已是最新）'), current || latest || '-'), [
			luciPackage.manager ? 'manager=' + luciPackage.manager : null,
			updateCheck.release_tag ? 'release=' + updateCheck.release_tag : null,
			luciPackage.latest_url
		]);

	if (updateCheck && updateCheck.relation === 'target_older')
		return statusWithDetails(formatText(_('%s（高于最新 Release %s）'), current, latest), [
			luciPackage.manager ? 'manager=' + luciPackage.manager : null,
			updateCheck.release_tag ? 'release=' + updateCheck.release_tag : null,
			luciPackage.latest_url
		]);

	if (updateCheck && updateCheck.ok === false)
		return statusWithDetails(formatText(_('%s（更新检查失败：%s）'), luciPackage.version || '-', updateCheck.message || updateCheck.code || _('未知错误')), [
			luciPackage.manager ? 'manager=' + luciPackage.manager : null,
			luciPackage.latest_url
		]);

	if (luciPackage.version)
		return statusWithDetails(luciPackage.version, [
			luciPackage.manager ? 'manager=' + luciPackage.manager : null,
			luciPackage.latest_url
		]);
	if (luciPackage.installed === false)
		return _('缺失');
	return statusWithDetails(_('已安装'), [
		luciPackage.manager ? 'manager=' + luciPackage.manager : null
	]);
}

function takeoverDetails(takeover) {
	var status = takeover && takeover.status ? takeover.status : {};

	if (!status || typeof status !== 'object')
		return [];

	return [
		status.profile_mode ? 'profile=' + status.profile_mode : null,
		status.runtime_running !== undefined ? 'runtime=' + status.runtime_running : null,
		status.tun_device ? 'tun=' + status.tun_device : null,
		status.dns_port ? 'dns=' + status.dns_port : null,
		status.dns && status.dns.path ? 'dns-path=' + status.dns.path : null,
		status.dns && status.dns.fallback ? 'dns-fallback=' + status.dns.fallback : null,
		status.redir_port ? 'redir=' + status.redir_port : null
	];
}

function statusRow(item, value, id) {
	return E('tr', { 'class': 'tr cbi-rowstyle-1' }, [
		E('td', { 'class': 'td', 'data-title': _('项目') }, [ item ]),
		E('td', { 'id': id, 'class': 'td', 'data-title': _('目前状态') }, [ statusText(value) ])
	]);
}

function advancedStatusTable(data, takeover) {
	var core = data.core || {};
	var baseAssets = data.base_assets || {};
	var runtimeProfile = data.runtime_profile || {};
	var service = (data.mcp_service && data.mcp_service.service) || {};
	var mcp = (data.mcp_service && data.mcp_service.mcp) || {};
	var status = productStatus(data);
	var bootRestore = data.boot_auto_restore || {};

	return E('table', { 'class': 'table cbi-section-table localclash-status-table' }, [
		E('tbody', {}, [
			E('tr', { 'class': 'tr' }, [
				E('th', { 'class': 'th' }, [ _('项目') ]),
				E('th', { 'class': 'th' }, [ _('目前状态') ])
			]),
			statusRow(_('localClash 核心'), statusWithDetails(core.installed ? _('已安装') : _('缺失'), [
				core.path
			])),
			statusRow(_('LuCI 界面'), luciPackageSummary(data), 'localclash-advanced-luci-version'),
			statusRow(_('基础文件'), statusWithDetails(baseAssets.installed ? _('已安装') : _('缺失'), [
				baseAssets.path,
				baseAssets.missing ? 'missing=' + baseAssets.missing : null
			])),
			statusRow(_('默认配置'), statusWithDetails(defaultTemplateText(baseAssets.default_template), [
				defaultPatchStatusText(baseAssets),
				baseAssets.policy ? 'policy=' + baseAssets.policy : null,
				baseAssets.rule_source_dir ? 'rules=' + baseAssets.rule_source_dir : null
			])),
			statusRow(_('Runtime Profile'), statusWithDetails(boolState(runtimeProfile.exists, _('已配置'), _('缺失')), [
				runtimeProfile.mode ? 'mode=' + runtimeProfile.mode : null,
				runtimeProfile.runtime_source ? 'source=' + runtimeProfile.runtime_source : null,
				runtimeProfile.path
			])),
			statusRow(_('用户 Profile'), statusWithDetails(boolState(runtimeProfile.user_profile_exists, _('存在'), _('不存在')), [
				runtimeProfile.user_profile_path
			])),
			statusRow(_('Mihomo 核心'), statusWithDetails(componentInstalled(status, 'mihomo') ? _('已安装') : _('缺失'), [
				runtimeProfile.core ? 'type=' + coreFlavorText(runtimeProfile.core) : null,
				runtimeProfile.core_path
			])),
			statusRow(_('Dashboard'), statusWithDetails(componentInstalled(status, 'dashboard') ? _('已安装') : _('缺失'), [
				dashboardURL
			])),
			statusRow(_('订阅'), subscriptionConfigured(status) ? _('已配置') : _('缺失')),
			statusRow(_('Mihomo 运行时'), runtimeRunning(status) ? _('运行中') : _('未运行')),
			statusRow(_('网络接管'), statusWithDetails(takeoverSummary(takeover), takeoverDetails(takeover))),
			statusRow(_('MCP 服务'), statusWithDetails(boolState(service.running, _('运行中'), _('未运行')), [
				service.installed !== undefined ? 'installed=' + service.installed : null,
				service.enabled !== undefined ? 'enabled=' + service.enabled : null,
				service.pid ? 'pid=' + service.pid : null
			])),
			statusRow(_('MCP 端点'), statusWithDetails(mcp.endpoint, [
				mcp.health_endpoint,
				mcp.healthy !== undefined ? 'healthy=' + mcp.healthy : null,
				mcp.last_error ? 'error=' + mcp.last_error : null
			])),
			statusRow(_('开机自动恢复'), statusWithDetails(bootRestoreSummary(bootRestore), [
				bootRestore.path,
				bootRestore.legacy_marker_present ? 'legacy=' + bootRestore.legacy_path : null
			]))
		])
	]);
}

function advancedStatusLoadingTable() {
	var pending = _('加载中…');
	var rows = [
		'localClash 核心',
		'LuCI 界面',
		'基础文件',
		'默认配置',
		'Runtime Profile',
		'用户 Profile',
		'Mihomo 核心',
		'Dashboard',
		'订阅',
		'Mihomo 运行时',
		'网络接管',
		'MCP 服务',
		'MCP 端点',
		'开机自动恢复'
	];

	return E('table', { 'class': 'table cbi-section-table localclash-status-table' }, [
		E('tbody', {}, [
			E('tr', { 'class': 'tr' }, [
				E('th', { 'class': 'th' }, [ _('项目') ]),
				E('th', { 'class': 'th' }, [ _('目前状态') ])
			])
		].concat(rows.map(function(item) {
			return statusRow(_(item), pending);
		})))
	]);
}

function advancedStatusErrorTable(message) {
	return E('table', { 'class': 'table cbi-section-table localclash-status-table' }, [
		E('tbody', {}, [
			E('tr', { 'class': 'tr' }, [
				E('th', { 'class': 'th' }, [ _('项目') ]),
				E('th', { 'class': 'th' }, [ _('目前状态') ])
			]),
			statusRow(_('状态'), _('读取失败')),
			statusRow(_('错误'), message || '-')
		])
	]);
}

function statusFailureMessage(data) {
	var message = (data && (data.error || data.message || data.code)) || _('未知错误');
	var core = data && data.details && data.details.core;
	var details = [];

	if (!core)
		return message;
	if (core.state)
		details.push('state=' + core.state);
	if (core.exit_code !== null && core.exit_code !== undefined)
		details.push('exit=' + core.exit_code);
	if (core.error_excerpt)
		details.push(core.error_excerpt);
	return details.length ? message + ' · ' + details.join(' · ') : message;
}

function refreshStatus() {
	return Promise.all([
		callStatus().catch(function(err) {
			return { ok: false, error: err.message || String(err) };
		}),
		callTakeoverStatus().catch(function(err) {
			return { ok: false, message: err.message || String(err) };
		})
	]).then(function(results) {
		var data = results[0] || {};
		var takeover = results[1] || {};

		replaceContent('localclash-advanced-status-body', data.ok === false ? advancedStatusErrorTable(statusFailureMessage(data)) : advancedStatusTable(data, takeover));
		if (data.ok === false)
			return;

		return callLuciUpdateCheck().catch(function(err) {
			return { ok: false, message: err.message || String(err) };
		}).then(function(updateCheck) {
			var version = document.getElementById('localclash-advanced-luci-version');
			if (version)
				version.textContent = luciPackageSummary(data, updateCheck);
		});
	});
}

function section(title, body) {
	return E('div', { 'class': 'cbi-section localclash-section' }, [
		E('h3', {}, [ title ]),
		body
	]);
}

function showResult(title, result, options) {
	var shouldAutoClose = result && result.ok === true && !(options && options.keepOpen);
	var resultText = JSON.stringify(result, null, 2);
	var actions = [];

	if (options && options.copyResult) {
		actions.push(E('button', {
			'type': 'button',
			'class': 'btn cbi-button',
			'click': function(ev) {
				var button = ev.currentTarget;
				if (options.privacyConfirm && !window.confirm(_('接管诊断可能包含接口名、主机名或网络地址。确认复制？')))
					return;
				copyText(resultText).then(function() {
					button.textContent = _('已复制');
				}).catch(function() {
					button.textContent = _('复制失败');
				});
			}
		}, [ _('复制接管诊断') ]));
	}
	actions.push(E('button', {
		'type': 'button',
		'class': 'btn',
		'click': function() {
			ui.hideModal();
			window.location.reload();
		}
	}, [ _('关闭') ]));

	ui.showModal(title, [
		E('pre', { 'class': 'localclash-result' }, [ resultText ]),
		E('div', { 'class': 'right' }, actions)
	]);

	if (shouldAutoClose)
		window.setTimeout(function() {
			ui.hideModal();
			window.location.reload();
		}, 900);
}

function showError(err) {
	ui.addNotification(null, E('p', {}, [ err.message || String(err) ]), 'danger');
}

function formatText(text) {
	var args = Array.prototype.slice.call(arguments, 1);
	var index = 0;

	text = String(text);
	if (typeof text.format === 'function')
		return text.format.apply(text, args);

	return text.replace(/%s/g, function() {
		var value = args[index++];
		return value === null || value === undefined ? '' : String(value);
	});
}

function delay(ms) {
	return new Promise(function(resolve) {
		window.setTimeout(resolve, ms);
	});
}

function transientTaskRpcError(err) {
	var message = err && err.message ? err.message : String(err || '');

	return message.indexOf('Object not found') !== -1 ||
		message.indexOf('Access denied') !== -1 ||
		message.indexOf('Request timed out') !== -1 ||
		message.indexOf('XHR request timed out') !== -1 ||
		message.indexOf('NetworkError') !== -1;
}

function copyText(text) {
	if (navigator.clipboard && navigator.clipboard.writeText)
		return navigator.clipboard.writeText(text);

	var textarea = document.createElement('textarea');
	textarea.value = text;
	document.body.appendChild(textarea);
	textarea.select();
	document.execCommand('copy');
	document.body.removeChild(textarea);
	return Promise.resolve();
}

function taskLogClipboardText(title, statusLine, logOutput, resultOutput) {
	return [
		'# ' + String(title || _('localClash 任务日志')),
		'',
		'## ' + _('状态'),
		statusLine.textContent || '-',
		'',
		'## ' + _('完整日志'),
		logOutput.textContent || '-',
		'',
		'## ' + _('任务结果'),
		resultOutput.textContent || '-'
	].join('\n');
}

function showTaskModal(title, cancellable, options) {
	var logOutput = E('pre', { 'class': 'localclash-task-log' }, [ _('等待任务输出…') ]);
	var statusLine = E('p', { 'class': 'localclash-task-status' }, [ _('正在启动任务…') ]);
	var resultOutput = E('pre', { 'class': 'localclash-result localclash-task-result' }, []);
	var copyButton = E('button', {
		'type': 'button',
		'class': 'btn cbi-button',
		'click': function() {
			var originalLabel = _('复制日志');
			if (options && options.privacyConfirm && !window.confirm(_('接管诊断可能包含接口名、主机名或网络地址。确认复制？')))
				return;
			copyText(taskLogClipboardText(title, statusLine, logOutput, resultOutput)).then(function() {
				copyButton.textContent = _('已复制');
				window.setTimeout(function() {
					copyButton.textContent = originalLabel;
				}, 1500);
			}).catch(function() {
				copyButton.textContent = _('复制失败');
				window.setTimeout(function() {
					copyButton.textContent = originalLabel;
				}, 1500);
			});
		}
	}, [ _('复制日志') ]);
	var cancelButton = E('button', {
		'type': 'button',
		'class': 'btn cbi-button-negative',
		'style': cancellable ? '' : 'display:none',
		'click': function() {
			if (cancelButton.disabled)
				return;
			cancelButton.disabled = true;
			statusLine.textContent = _('正在中止任务…');
			callTaskCancel().then(function(result) {
				statusLine.textContent = result && result.message ? result.message : _('任务已中止。');
				resultOutput.textContent = JSON.stringify(result, null, 2);
			}).catch(function(err) {
				cancelButton.disabled = false;
				statusLine.textContent = formatText(_('中止任务失败：%s'), err.message || String(err));
			});
		}
	}, [ _('中止任务') ]);
	var closeButton = E('button', {
		'type': 'button',
		'class': 'btn',
		'click': function() {
			ui.hideModal();
			if (closeButton.getAttribute('data-reload') === 'true')
				window.location.reload();
		}
	}, [ _('关闭') ]);

	ui.showModal(title, [
		statusLine,
		logOutput,
		resultOutput,
		E('div', { 'class': 'right' }, [ copyButton, cancelButton, closeButton ])
	]);

	return {
		logOutput: logOutput,
		statusLine: statusLine,
		resultOutput: resultOutput,
		copyButton: copyButton,
		cancelButton: cancelButton,
		closeButton: closeButton
	};
}

function taskLabel(task) {
	switch (task && task.task) {
	case 'runtime_restart':
		return _('重启');
	case 'runtime_start_takeover':
		return _('启动并接管');
	case 'bootstrap_core':
		return _('安装 / 更新核心');
	case 'component_update':
		return _('组件更新');
	case 'luci_update':
		return _('检查 LuCI 更新');
	case 'subscription_set':
		return _('订阅设置');
	case 'bootstrap_default':
		return _('初始化');
	default:
		return _('任务');
	}
}

function taskIdentity(task) {
	return [
		task && task.task || 'task',
		task && task.started_at || 0,
		task && task.completed_at || 0,
		task && task.exit_code !== undefined ? task.exit_code : ''
	].join(':');
}

function markTaskSeen(task) {
	try {
		window.localStorage.setItem('localclash-seen-task', taskIdentity(task));
	}
	catch (e) {}
}

function trackTask(title, startPromise, options) {
	options = options || {};
	var startedAt = options.startedAt ? options.startedAt * 1000 : Date.now();
	var modal = showTaskModal(title, options.cancellable !== false, options);
	var taskId = options.task && options.task.task_id;
	var logs;

	function showProgress() {
		var elapsed = Math.max(0, Math.round((Date.now() - startedAt) / 1000));
		modal.statusLine.textContent = options.resume ? formatText(_('正在恢复任务进度，已等待 %s 秒。'), elapsed) : formatText(_('任务执行中，已等待 %s 秒。'), elapsed);
	}

	function showLogError(err) {
		modal.statusLine.textContent = transientTaskRpcError(err)
			? _('暂时无法连接路由器或会话已过期；请等待连接恢复，或重新登录查看后台任务。')
			: formatText(_('无法读取任务输出：%s'), err.message || String(err));
	}

	function waitForTaskCompletion() {
		return callTaskStatus().then(function(task) {
			if (taskId && (!task || task.task_id !== taskId))
				throw new Error(_('任务记录已变化，请查看最近任务结果并核对运行时状态。'));
			if (task && task.cancellable === false)
				modal.cancelButton.style.display = 'none';
			if (task && task.done) {
				markTaskSeen(task);
				return task.result || task;
			}
			if (task && task.running === false && task.result) {
				markTaskSeen(task);
				return task.result;
			}

			return delay(1000).then(waitForTaskCompletion);
		}).catch(function(err) {
			if (!transientTaskRpcError(err))
				throw err;

			modal.statusLine.textContent = _('暂时无法连接路由器或会话已过期；请等待连接恢复，或重新登录查看后台任务。');
			return delay(2000).then(waitForTaskCompletion);
		});
	}

	return Promise.resolve(startPromise).then(function(result) {
		if (result && result.task_id)
			taskId = result.task_id;
		if (result && result.cancellable === false)
			modal.cancelButton.style.display = 'none';
		logs = taskLogs.monitor(modal.logOutput, showProgress, showLogError);
		if (result && (result.started || result.running)) {
			logs.start();
			return waitForTaskCompletion();
		}
		return result;
	}).then(function(finalResult) {
		var finalLogs = logs.finish();
		if (finalResult && finalResult.ok === false)
			modal.statusLine.textContent = formatText(_('任务失败：%s'), finalResult.message || finalResult.code || _('未知错误'));
		else {
			var warnings = finalResult && Array.isArray(finalResult.warnings) ? finalResult.warnings : [];
			modal.statusLine.textContent = warnings.length ? formatText(_('任务完成，但有警告：%s'), warnings.join('；')) : _('任务完成。');
			modal.closeButton.setAttribute('data-reload', 'true');
		}
		if (options.task)
			markTaskSeen(options.task);
		modal.cancelButton.disabled = true;
		modal.resultOutput.textContent = JSON.stringify(finalResult, null, 2);
		return finalLogs;
	}).catch(function(err) {
		var finalLogs = logs && logs.finish();
		if (!logs)
			modal.logOutput.textContent = _('任务未启动。');

		modal.statusLine.textContent = formatText(_('任务失败：%s'), err.message || String(err));
		modal.resultOutput.textContent = JSON.stringify({ ok: false, message: err.message || String(err) }, null, 2);
		modal.cancelButton.disabled = true;
		return finalLogs;
	});
}

var taskResumeChecked = false;

function resumeTaskIfNeeded() {
	if (taskResumeChecked)
		return Promise.resolve();
	taskResumeChecked = true;

	return callTaskStatus().then(function(task) {
		if (!task || !task.task || task.task === 'pool_capability' || task.task === 'one_click_update')
			return null;
		if (task.running === true)
			return trackTask(taskLabel(task), Promise.resolve({ started: true }), {
				resume: true,
				task: task,
				startedAt: task.started_at || 0,
				cancellable: task.cancellable !== false
			});
		return null;
	}).catch(function() {
		return null;
	});
}

function liveTaskButton(label, handler, extraClass, options) {
	return E('button', {
		'type': 'button',
		'class': 'btn cbi-button localclash-button ' + (extraClass || ''),
		'click': function(ev) {
			ev.preventDefault();
			var button = ev.currentTarget;

			if (button.disabled)
				return null;

			button.disabled = true;
			button.setAttribute('aria-busy', 'true');
			button.classList.add('localclash-busy');
			button.textContent = _('查看任务输出…');

			return trackTask(label, Promise.resolve().then(handler), options).finally(function() {
				button.disabled = false;
				button.removeAttribute('aria-busy');
				button.classList.remove('localclash-busy');
				button.textContent = label;
			});
		}
	}, [ label ]);
}

function recentTaskButton() {
	return liveTaskButton(_('查看最近任务'), function() {
		return callTaskStatus().then(function(task) {
			if (!task || !task.task)
				return { ok: false, message: _('暂无任务记录。') };
			return task.done ? task.result : task;
		});
	}, null, { cancellable: false });
}

function commandButton(label, handler, extraClass, options) {
	return E('button', {
		'type': 'button',
		'class': 'btn cbi-button localclash-button ' + (extraClass || ''),
		'click': function(ev) {
			ev.preventDefault();
			var button = ev.currentTarget;
			var startedAt = Date.now();
			var modal;
			var progressDelay;
			var progressTimer;
			if (button.disabled)
				return null;
			function openProgressModal() {
				modal = showTaskModal(label, false, options);
				modal.logOutput.textContent = _('命令已发送，正在等待路由器返回结果…');
				progressTimer = window.setInterval(function() {
					var elapsed = Math.max(0, Math.round((Date.now() - startedAt) / 1000));
					modal.statusLine.textContent = formatText(_('命令执行中，已等待 %s 秒。'), elapsed);
				}, 1000);
			}

			function finishProgress(result) {
				if (!modal) {
					showResult(label, result, options);
					return;
				}

				window.clearInterval(progressTimer);
				if (result && result.ok === false)
					modal.statusLine.textContent = formatText(_('命令失败：%s'), result.message || result.code || _('未知错误'));
				else {
					modal.statusLine.textContent = _('命令完成。');
					modal.closeButton.setAttribute('data-reload', 'true');
				}
				modal.resultOutput.textContent = JSON.stringify(result, null, 2);
				if (result && result.ok === true && !(options && options.keepOpen))
					window.setTimeout(function() {
						ui.hideModal();
						window.location.reload();
					}, 900);
			}

			button.disabled = true;
			button.setAttribute('aria-busy', 'true');
			button.classList.add('localclash-busy');
			button.textContent = _('执行中…');
			progressDelay = window.setTimeout(openProgressModal, 800);

			return Promise.resolve().then(handler).then(function(result) {
				window.clearTimeout(progressDelay);
				finishProgress(result);
			}).catch(function(err) {
				window.clearTimeout(progressDelay);
				if (!modal) {
					showError(err);
					return;
				}
				window.clearInterval(progressTimer);
				modal.statusLine.textContent = formatText(_('命令失败：%s'), err.message || String(err));
				modal.resultOutput.textContent = JSON.stringify({ ok: false, message: err.message || String(err) }, null, 2);
			}).finally(function() {
				button.disabled = options && typeof options.enabledWhen === 'function' ? !options.enabledWhen() : false;
				button.removeAttribute('aria-busy');
				button.classList.remove('localclash-busy');
				button.textContent = label;
			});
		}
	}, [ label ]);
}

function workspaceResetControls() {
	var button;
	var checkbox = E('input', {
		'type': 'checkbox',
		'id': 'localclash-workspace-reset-confirmed',
		'name': 'localclash-workspace-reset-confirmed',
		'change': function(ev) {
			button.disabled = ev.currentTarget.checked !== true;
		}
	});
	button = commandButton(_('完整重置 localClash'), callReset, 'localclash-danger', {
		enabledWhen: function() { return checkbox.checked === true; }
	});
	button.disabled = true;

	return E('div', {}, [
		E('p', { 'class': 'localclash-muted' }, [
			_('完整重置会删除 localClash 工作目录，包括运行状态、订阅、配置、生成文件和已下载资源。此操作无法撤销。')
		]),
		E('label', { 'class': 'localclash-reset-confirmation', 'for': 'localclash-workspace-reset-confirmed' }, [
			checkbox,
			E('span', {}, [ _('我已了解以上内容，并确认执行完整重置。') ])
		]),
		actionRow([ button ])
	]);
}

function dashboardLink(extraClass) {
	return E('a', {
		'class': 'btn cbi-button localclash-button ' + (extraClass || ''),
		'href': dashboardURL,
		'target': '_blank',
		'rel': 'noopener noreferrer',
		'role': 'button'
	}, [ _('打开 Dashboard') ]);
}

function actionRow(buttons) {
	return E('div', { 'class': 'localclash-actions' }, buttons);
}

function bootRestoreSummary(bootRestore) {
	if (bootRestore && bootRestore.enabled === true)
		return _('已启用');
	if (bootRestore && bootRestore.legacy_marker_present === true)
		return _('未启用（检测到旧接管标记，已不会自动沿用）');
	return _('未启用');
}

function rewardPolicyControls() {
	var saving = false;
	var generation = 0;
	var status = E('p', { 'class': 'localclash-muted', 'role': 'status' }, [ _('正在读取 Smart 加分设置…') ]);
	var checkbox = E('input', {
		'type': 'checkbox', 'id': 'localclash-smart-reward-policy', 'disabled': true,
		'change': function() {
			var requested = checkbox.checked;
			generation++;
			saving = true;
			checkbox.disabled = true;
			status.textContent = _('正在保存…');
			callRewardPolicySet(requested).then(function(result) {
				if (!result || !result.ok || !result.policy || result.policy.configured !== requested)
					throw new Error(result && result.message || _('保存设置失败。'));
				show(result);
			}).catch(function(err) { return load(err.message); }).finally(function() { saving = false; });
		}
	});
	function show(result) {
		if (!result || !result.ok || !result.policy || typeof result.policy.configured !== 'boolean')
			throw new Error(result && result.message || _('无法读取 Smart 加分设置。'));
		var p = result.policy;
		var saved = p.configured ? _('已设为开启。') : _('已设为关闭。');
		checkbox.checked = p.configured;
		checkbox.disabled = false;
		if (p.runtime === 'unsupported')
			status.textContent = saved + _('当前控制器未提供所需的外部权重快照能力，尚未确认生效。');
		else if (p.runtime === 'controller_error')
			status.textContent = saved + _('快照读取或发布失败，当前生效状态未知。');
		else if (p.applied == null)
			status.textContent = saved + _('控制器不可用，LocalClash 将在采集恢复后按设置发布快照。');
		else if (p.applied !== p.configured)
			status.textContent = saved + (p.configured ? _('当前尚未启用，等待 LocalClash 发布 apply 快照。') : _('当前仍为启用，等待 LocalClash 发布 observe 快照。'));
		else if (!p.applied)
			status.textContent = _('已关闭外部加分和轮试，继续采集带宽。');
		else
			status.textContent = p.snapshot_revision ? _('已开启外部加分和轮试，快照版本 %s。').format(p.snapshot_revision) : _('已设为开启，等待首份 apply 快照。');
	}
	function load(message) {
		var current = generation;
		return callRewardPolicyGet().then(function(result) {
			if (current !== generation) return;
			show(result);
			if (message) status.textContent = message + ' ' + status.textContent;
		}).catch(function(err) {
			if (current !== generation) return;
			checkbox.disabled = true;
			status.textContent = (message ? message + ' ' : '') + err.message;
		});
	}
	load();
	poll.add(function() { if (!saving) return load(); });
	return E('div', {}, [
		E('label', { 'for': 'localclash-smart-reward-policy' }, [ checkbox, ' ', _('使用外部带宽权重选择新连接的出口') ]),
		status
	]);
}

function logStorageControls() {
	var status = E('p', { 'class': 'localclash-muted', 'role': 'status' }, [ _('正在读取日志保存设置…') ]);
	var help = E('p', { 'class': 'localclash-muted' });
	var busy = false;
	var checkbox = E('input', { 'type': 'checkbox', 'id': 'localclash-developer-raw', 'disabled': true,
		'change': function(ev) { refresh(ev.currentTarget.checked); }
	});
	function show(s) {
		checkbox.indeterminate = !!s.developer_policy_unavailable;
		checkbox.checked = s.developer_raw;
		if (s.scoring_storage !== 'memory') {
			help.textContent = _('当前核心使用旧版日志存储策略，切换前请确认评分数据容量。');
			status.textContent = _('当前核心未提供实时采集状态。');
			return;
		}
		help.textContent = _('默认关闭。Smart 评分使用内存中的必要数据。开启后额外保存完整调试日志和诊断数据，总容量上限 15 GiB。关闭后停止新增，已有数据将在保留期内自动清理。');
		var states = { warming: _('等待样本'), healthy: _('正常'), degraded: _('异常'), disabled: _('已停用'), unavailable: _('采集器未连接') };
		var items = [ _('Smart 评分') + ' ' + (states[s.scoring_state] || _('未知')) ];
		if (s.scoring_state !== 'unavailable') {
			items.push(s.developer_effective ? _('开发者日志已开启') : _('开发者日志已关闭'));
			if (!s.developer_policy_unavailable && s.developer_effective !== s.developer_raw) items.push(_('设置尚未生效'));
			items.push(_('开发者数据') + ' ' + (s.developer_used_bytes / 1073741824).toFixed(2) + ' / 15 GiB');
			items.push(_('评分内存') + ' ' + (s.scoring_memory_bytes / 1048576).toFixed(1) + ' MiB');
			if (s.last_successful_publish) items.push(_('上次发布') + ' ' + new Date(s.last_successful_publish).toLocaleString());
			if (s.incomplete_batches) items.push(_('不完整批次') + ' ' + s.incomplete_batches);
			if (s.scoring_gaps) items.push(_('评分数据缺口') + ' ' + s.scoring_gaps);
			if (s.developer_dropped_records) items.push(_('丢弃的开发者记录') + ' ' + s.developer_dropped_records);
			if (s.developer_error) items.push(_('开发者数据存储异常'));
		}
		if (s.developer_policy_unavailable) items.push(_('无法读取开发者日志设置'));
		status.textContent = items.join(' · ');
	}
	function refresh(requested) {
		if (busy) return;
		busy = true;
		var saving = typeof requested === 'boolean';
		if (saving) { checkbox.disabled = true; status.textContent = _('正在保存…'); }
		return (saving ? callLogStorageSet(requested) : callLogStorageGet()).then(function(result) {
			var s = result && result.storage;
			if (!s || result.ok !== true || typeof s.developer_raw !== 'boolean' || (saving && s.developer_raw !== requested))
				throw new Error(result && result.message || _('日志设置读回失败。'));
			show(s);
			checkbox.disabled = !!s.developer_policy_unavailable;
		}).catch(function(err) {
			checkbox.disabled = true;
			status.textContent = err.message;
		}).finally(function() { busy = false; });
	}
	refresh();
	poll.add(function() { return refresh(); }, 5);
	return E('div', {}, [
		E('label', { 'for': 'localclash-developer-raw' }, [ checkbox, ' ', _('开发者模式：保留完整原始日志') ]),
		help, status
	]);
}

function bootRestoreControls() {
	return E('div', {}, [
		E('p', { 'class': 'localclash-muted' }, [
				_('启用后，路由器重启时会自动启动 localClash runtime 并恢复网络接管。关闭时，重启不会恢复接管；同次开机内的 WAN 接口事件会尝试修复接管，单独的 firewall reload 仍可能需要手动重新应用。')
		]),
		actionRow([
			commandButton(_('开机自动恢复'), callBootRestoreEnable, 'cbi-button-apply'),
			commandButton(_('关闭开机自动恢复'), callBootRestoreDisable, 'cbi-button-reset')
		])
	]);
}

return view.extend({
	load: function() {
		return dashboardAccess.loadURL(window.location).catch(function() { return null; });
	},

	render: function(url) {
		dashboardURL = url;
		window.setTimeout(function() {
			refreshStatus();
			resumeTaskIfNeeded();
		}, 0);

		return E('div', { 'class': 'cbi-map localclash-view localclash-advanced' }, [
			localclashStyle.stylesheet(),
			E('h2', {}, [ _('进阶') ]),
			E('div', { 'class': 'cbi-map-descr' }, [ _('查看完整状态，管理核心、运行时与网络接管。') ]),
			section(_('状态'), E('div', { 'id': 'localclash-advanced-status-body' }, [
				advancedStatusLoadingTable()
			])),
			section(_('初始化'), E('div', {}, [
				E('p', {}, [ _('从 GitHub 发布清单安装或更新 localClash 核心和基础文件，然后确保 MCP 服务脚本存在。') ]),
				actionRow([
					liveTaskButton(_('安装 / 更新核心'), callBootstrapCoreAsync, 'cbi-button-action'),
					commandButton(_('确保 MCP 服务'), callServiceEnsure),
					commandButton(_('查看日志'), taskLogs.read, null, { keepOpen: true })
				])
			])),
			section(_('MCP 服务'), actionRow([
				commandButton(_('启动 MCP 服务'), callServiceStart, 'cbi-button-apply'),
				commandButton(_('停止 MCP 服务'), callServiceStop, 'cbi-button-reset')
			])),
			section(_('运行时'), actionRow((dashboardURL ? [ dashboardLink('cbi-button-action') ] : []).concat([
				commandButton(_('启动'), callRuntimeStart, 'cbi-button-apply'),
				liveTaskButton(_('启动并接管'), callRuntimeStartTakeover, 'cbi-button-apply'),
				liveTaskButton(_('重启'), callRuntimeRestart, null, { cancellable: false }),
				recentTaskButton(),
				commandButton(_('停止'), callRuntimeStop, 'cbi-button-reset')
			]))),
			section(_('高级组件维护'), actionRow([
				liveTaskButton(_('更新 localClash'), function() { return callComponentUpdateAsync('localclash'); }),
				liveTaskButton(_('更新 Mihomo'), function() { return callComponentUpdateAsync('mihomo'); }),
				liveTaskButton(_('更新 Dashboard'), function() { return callComponentUpdateAsync('dashboard'); }),
					liveTaskButton(_('检查 LuCI 更新'), callLuciUpdate, 'cbi-button-action')
			])),
			section(_('Smart 选路'), rewardPolicyControls()),
				section(_('日志与诊断'), E('div', {}, [ logDownload.controls(), logStorageControls() ])),
			section(_('网络接管'), actionRow([
				commandButton(_('应用接管'), callTakeoverApply, 'cbi-button-apply'),
				commandButton(_('停止接管'), callTakeoverStop, 'cbi-button-reset'),
				commandButton(_('查看接管日志'), callTakeoverLogs, null, { keepOpen: true, copyResult: true, privacyConfirm: true })
			])),
			section(_('开机自动恢复'), bootRestoreControls()),
			section(_('维护'), workspaceResetControls())
		]);
	}
});
