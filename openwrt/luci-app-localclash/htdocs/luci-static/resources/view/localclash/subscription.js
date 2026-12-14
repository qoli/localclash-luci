'use strict';
'require view';
'require rpc';
'require ui';
'require localclash.style as localclashStyle';
'require localclash.task-logs as taskLogs';

var callSubscriptionGet = rpc.declare({
	object: 'localclash',
	method: 'subscription_get',
	expect: { '': {} }
});

var callSubscriptionSetupAsync = rpc.declare({
	object: 'localclash',
	method: 'subscription_setup_async',
	params: [ 'uris' ],
	expect: { '': {} }
});

var callSubscriptionScheduleGet = rpc.declare({
	object: 'localclash',
	method: 'subscription_schedule_get',
	expect: { '': {} }
});

var callSubscriptionScheduleSet = rpc.declare({
	object: 'localclash',
	method: 'subscription_schedule_set',
	params: [ 'enabled', 'update_hour' ],
	expect: { '': {} }
});

var callSubscriptionScheduleRunNow = rpc.declare({
	object: 'localclash',
	method: 'subscription_schedule_run_now',
	expect: { '': {} }
});

var callPoolCapabilityGet = rpc.declare({
	object: 'localclash',
	method: 'pool_capability_get',
	expect: { '': {} }
});

var callPoolCapabilitySetAsync = rpc.declare({
	object: 'localclash',
	method: 'pool_capability_set_async',
	params: [ 'enabled' ],
	nobatch: true,
	expect: { '': {} }
});

var callPoolScheduleGet = rpc.declare({
	object: 'localclash',
	method: 'pool_schedule_get',
	expect: { '': {} }
});

var callPoolScheduleSet = rpc.declare({
	object: 'localclash',
	method: 'pool_schedule_set_async',
	nobatch: true,
	params: [ 'period', 'enhanced_filter' ],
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

function showTaskModal(title, cancellable) {
	var logOutput = E('pre', { 'class': 'localclash-task-log' }, [ _('等待任务输出…') ]);
	var statusLine = E('p', { 'class': 'localclash-task-status' }, [ _('正在启动任务…') ]);
	var resultOutput = E('pre', { 'class': 'localclash-result localclash-task-result' }, []);
	var copyButton = E('button', {
		'type': 'button',
		'class': 'btn cbi-button',
		'click': function() {
			var originalLabel = _('复制日志');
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

function liveTaskButton(label, handler, extraClass) {
	return E('button', {
		'type': 'button',
		'class': 'btn cbi-button localclash-button ' + (extraClass || ''),
		'click': function(ev) {
			ev.preventDefault();
			var button = ev.currentTarget;
			var startedAt = Date.now();
			var modal;
			var logs;

			if (button.disabled)
				return null;

			button.disabled = true;
			button.setAttribute('aria-busy', 'true');
			button.classList.add('localclash-busy');
			button.textContent = _('查看任务输出…');
			modal = showTaskModal(label, true);

			function showProgress() {
				var elapsed = Math.max(0, Math.round((Date.now() - startedAt) / 1000));
				modal.statusLine.textContent = formatText(_('任务执行中，已等待 %s 秒。'), elapsed);
			}

			function showLogError(err) {
				modal.statusLine.textContent = formatText(_('无法读取任务输出：%s'), err.message || String(err));
			}

			function waitForTaskCompletion() {
				return callTaskStatus().then(function(task) {
					if (task && task.cancellable === false) {
						modal.cancelButton.disabled = true;
						modal.cancelButton.style.display = 'none';
					}
					if (task && task.done)
						return task.result || task;
					if (task && task.running === false && task.result)
						return task.result;

					return new Promise(function(resolve) {
						window.setTimeout(resolve, 1000);
					}).then(waitForTaskCompletion);
				});
			}

			return Promise.resolve().then(handler).then(function(result) {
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
					modal.statusLine.textContent = warnings.length ?
						formatText(_('任务完成，收到警告。%s'), warnings.join(' · ')) : _('任务完成。');
					modal.closeButton.setAttribute('data-reload', 'true');
				}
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
			}).finally(function() {
				button.disabled = false;
				button.removeAttribute('aria-busy');
				button.classList.remove('localclash-busy');
				button.textContent = label;
			});
		}
	}, [ label ]);
}

function actionRow(buttons) {
	return E('div', { 'class': 'localclash-actions' }, buttons);
}

function subscriptionUris() {
	var textarea = document.getElementById('localclash-subscription-urls');
	var value = textarea ? textarea.value : '';

	return value.split(/\r?\n/)
		.map(function(line) { return line.trim(); })
		.filter(function(line) { return line.length > 0; });
}

function requireSubscriptionUrls() {
	var uris = subscriptionUris();

	if (!uris.length)
		throw new Error(_('请至少输入一个订阅 URI。'));

	return uris;
}

function setSubscriptionLoadStatus(text, isError) {
	var status = document.getElementById('localclash-subscription-load-status');

	if (!status)
		return;

	status.textContent = text || '';
	status.classList.toggle('localclash-error', !!isError);
}

function refreshSubscriptionInput() {
	return callSubscriptionGet().then(function(subscription) {
		var textarea = document.getElementById('localclash-subscription-urls');
		var savedUris = subscription && Array.isArray(subscription.uris) ? subscription.uris.join('\n') : '';

		if (textarea && textarea.getAttribute('data-dirty') !== 'true')
			textarea.value = savedUris;
		setSubscriptionLoadStatus(savedUris ? _('订阅内容已加载。') : _('尚未保存订阅。'));
	}).catch(function(err) {
		setSubscriptionLoadStatus(formatText(_('订阅读取失败：%s'), err.message || String(err)), true);
	});
}

function formatEpoch(value) {
	var number = Number(value);
	if (!Number.isFinite(number) || number <= 0)
		return _('未记录');
	return new Date(number * 1000).toLocaleString();
}

function scheduleStatusText(result) {
	var schedule = result && result.schedule;
	var lastRun = result && result.last_run;
	var runtime = result && result.runtime;
	var lines = [];

	if (lastRun) {
		lines.push(formatText(_('上次结果：%s'), lastRun.message || lastRun.outcome || _('未知')));
		lines.push(formatText(_('上次完成：%s'), formatEpoch(lastRun.completed_at)));
	}
	else
		lines.push(_('尚未执行订阅定时更新。'));

	if (schedule && schedule.enabled) {
		if (runtime && runtime.running && runtime.update_hour === schedule.update_hour)
			lines.push(formatText(_('下次执行：%s'), formatEpoch(runtime.next_run_at)));
		else
			lines.push(_('暂未读取到下次执行时间。'));
	}
	return lines.join('\n');
}

function readPoolCapability() {
	return callPoolCapabilityGet().catch(function(err) { return { ok: false, message: err.message }; });
}

function readPoolSchedule() {
	return callPoolScheduleGet().catch(function(err) { return { ok: false, message: err.message }; });
}

function readPoolTask() {
	return callTaskStatus().catch(function() { return null; });
}

function poolTaskIsRunning(task) {
	return task && task.ok === true && task.task === 'pool_capability' && task.running === true && task.task_id;
}

async function startPoolCapabilityTask(enabled) {
	var result, requestError;
	try {
		result = await callPoolCapabilitySetAsync(enabled);
	} catch (err) {
		requestError = err;
	}
	if (result && result.ok === true && result.task_id)
		return result;
	if (requestError || (result && result.code === 'task_locked')) {
		var task = await readPoolTask();
		if (poolTaskIsRunning(task))
			return task;
	}
	throw requestError || new Error(result && (result.message || result.code) || _('无法提交线路池设置。'));
}

function poolCapabilityAvailable(capability) {
	return capability && capability.ok === true && capability.status && capability.status.supported !== false && typeof capability.status.enabled === 'boolean';
}

function poolTaskInProgressText(enabled) {
	if (enabled === true)
		return _('正在后台进行首次线路池筛选，完成后自动应用。可以离开本页。');
	if (enabled === false)
		return _('正在后台关闭线路池。可以离开本页。');
	return _('正在后台应用线路池设置。可以离开本页。');
}

function poolCapabilityStatusText(capability, result, error) {
	var state = poolCapabilityAvailable(capability) ?
		(capability.status.enabled ? _('线路池已启用。') : _('线路池已关闭。')) :
		(capability && capability.message || _('暂时无法读取线路池状态。'));
	if (error || (result && result.ok === false))
		return formatText(_('切换线路池失败：%s'), error || result.message || result.code || _('未知错误')) + ' ' + state;
	if (result && result.schedule_applied === false)
		return state + ' ' + _('定时更新服务未能同步。');
	return state;
}

async function waitForPoolTask(taskId, showProgress, taskName) {
	showProgress(true);
	while (true) {
		var task = await readPoolTask();
		var readable = task && task.ok === true;
		if (readable) {
			if (task.task !== (taskName || 'pool_capability') || task.task_id !== taskId)
				return null;
			if (task.done === true)
				return task.result;
		}
		showProgress(readable);
		await new Promise(function(resolve) { window.setTimeout(resolve, 1000); });
	}
}

function renderPoolCapability(capability, task, refreshSchedule, scheduleInfo) {
	if (capability && capability.status && capability.status.supported === false)
		return E('div', { 'class': 'cbi-section localclash-section' }, [
			E('h3', {}, [ _('线路池') ]),
			E('p', { 'id': 'localclash-pool-capability-help' }, [ _('Meta 使用 URL Test，不运行线路池和更新排程。切换到 Smart 后可使用线路池。') ])
		]);
	var available = poolCapabilityAvailable(capability);
	var confirmedEnabled = !!available && capability.status.enabled;
	var toggle = E('input', {
		'id': 'localclash-pool-capability-enabled',
		'type': 'checkbox',
		'role': 'switch',
		'aria-describedby': 'localclash-pool-capability-help',
		'checked': confirmedEnabled ? '' : null,
		'disabled': available ? null : '',
		'change': function() {
			if (!toggle.disabled)
				return applySetting(toggle.checked);
		}
	});
	var poolTask = task && task.task === 'pool_capability' ? task : null;
	var status = E('p', {
		'id': 'localclash-pool-capability-status',
		'class': 'localclash-schedule-status',
		'role': 'status'
	}, [ poolCapabilityStatusText(capability, poolTask && poolTask.result) ]);

	async function applySetting(requested, existingTask) {
		toggle.disabled = true;
		toggle.setAttribute('aria-busy', 'true');
		if (typeof requested === 'boolean')
			toggle.checked = requested;

		var result, error;
		try {
			if (!existingTask) {
				status.textContent = _('正在提交线路池设置…');
				existingTask = await startPoolCapabilityTask(requested);
			}
			if (typeof existingTask.requested_enabled === 'boolean') {
				requested = existingTask.requested_enabled;
				toggle.checked = requested;
			}
			var runningText = poolTaskInProgressText(requested);
			result = await waitForPoolTask(existingTask.task_id, function(connected) {
				var text = connected ? runningText : _('暂时无法读取线路池任务进度。可以离开本页，稍后回来查看。');
				if (status.textContent !== text)
					status.textContent = text;
			});
		} catch (err) {
			error = err.message || String(err);
		}

		var updated = await readPoolCapability();
		var readable = poolCapabilityAvailable(updated);
		if (readable)
			confirmedEnabled = updated.status.enabled;
		if (!error && readable && typeof requested === 'boolean' && confirmedEnabled !== requested && (!result || result.ok === true))
			error = _('路由器尚未确认本次切换。');
		toggle.checked = confirmedEnabled;
		toggle.disabled = !readable;
		toggle.removeAttribute('aria-busy');
		status.textContent = poolCapabilityStatusText(updated, result, error);
		return refreshSchedule(updated);
	}

	if (poolTaskIsRunning(poolTask))
		applySetting(poolTask.requested_enabled, poolTask);

	return E('div', { 'class': 'cbi-section localclash-section' }, [
		E('h3', {}, [ _('线路池') ]),
		E('p', { 'id': 'localclash-pool-capability-help' }, [ _('启用后，路由器会在后台进行首次线路筛选并启动更新排程。筛选完成后自动应用，可以离开本页。关闭线路池会同时停止定时更新。') ]),
		scheduleInfo && scheduleInfo.smart_auto_pool ? E('p', {}, [ _('使用支持分组回退的 Smart 核心时，localClash 每分钟根据健康检查结果筛选最多 200 条线路，供「⚡ 自动选择」选路。没有可用候选或拨号失败时，Smart 会从全量组重新选路。') ]) : null,
		E('label', { 'class': 'localclash-pool-switch', 'for': toggle.id }, [
			toggle,
			E('span', { 'class': 'localclash-pool-switch-track', 'aria-hidden': 'true' }),
			E('span', {}, [ _('启用线路池') ])
		]),
		status
	].filter(Boolean));
}

function poolScheduleStatusText(result, capability) {
	if (!result || result.ok !== true)
		return result && result.message || _('暂时无法读取线路池定时更新设置。');

	var lines = [];
	if (!result.available)
		lines.push(_('更新 localClash 核心和基础资产后即可启用。'));
	var paused = poolCapabilityAvailable(capability) && !capability.status.enabled;
	if (paused)
		lines.push(_('定时更新已暂停，重新启用线路池后恢复。'));
	if (!paused && result.automatic) {
		if (result.automatic.state === 'ready')
			lines.push(formatText(_('全量组可用 %s 条，自动选择已载入 %s 条。'), result.automatic.eligible, result.automatic.selected));
		else if (result.automatic.state === 'waiting')
			lines.push(_('自动选择正在等待新的健康检查结果。'));
		else if (result.automatic.state === 'error')
			lines.push(_('自动选择更新失败，请查看路由器系统日志。'));
	}
	if (!paused && result.schedule.enabled && result.schedule_running === false)
		lines.push(_('线路池更新服务未运行，请重新保存定时设置。'));
	if (result.last_run_at) {
		lines.push(formatText(_('上次执行于 %s'), result.last_run_at));
		lines.push(result.outcome === 'error' ? _('上次更新未全部完成，请查看路由器系统日志。') : _('上次更新成功。'));
	}
	if (!paused && result.schedule.enabled && result.schedule.enhanced_filter &&
		typeof result.bulk_measured === 'number' && typeof result.bulk_reserves === 'number')
		lines.push(formatText(_('大流量优选上次筛选：实测达标 %s 个，候补出口 %s 个。'), result.bulk_measured, result.bulk_reserves));
	if (result.next_run_at)
		lines.push(formatText(_('预计下次于 %s 执行'), result.next_run_at));
	else if (result.schedule.enabled && result.available && !paused)
		lines.push(_('当前未读取到下次执行时间。'));
	return lines.join('\n');
}

function renderPoolSchedule(result, capability, task) {
	var schedule = result && result.schedule || {};
	if (capability && capability.status && capability.status.supported === false)
		return { section: null, refresh: function() {} };
	var enhancedFilter = E('input', {
		'id': 'localclash-pool-enhanced-filter',
		'type': 'checkbox',
		'checked': schedule.enhanced_filter === true ? '' : null,
		'disabled': result && (result.enhanced_filter_available || schedule.enhanced_filter) ? null : ''
	});
	var options = [
		[ '5m', _('5 分钟') ],
		[ '15m', _('15 分钟') ],
		[ '30m', _('30 分钟') ],
		[ '1h', _('1 小时') ],
		[ 'daily-08', _('每天 08:00') ]
	];
	var period = E('select', { 'id': 'localclash-pool-schedule-period', 'class': 'cbi-input-select' },
		options.map(function(option) {
			return E('option', {
				'value': option[0],
				'selected': (schedule.period || '15m') === option[0] ? '' : null
			}, [ option[1] ]);
		}));
	var status = E('pre', { 'id': 'localclash-pool-schedule-status', 'class': 'localclash-schedule-status', 'aria-live': 'polite' }, [ poolScheduleStatusText(result, capability) ]);
	var statusRevision = 0;

	var save = E('button', {
		'type': 'button',
		'class': 'btn cbi-button cbi-button-save localclash-button',
		'click': function() { return applySchedule(); }
	}, [ _('保存线路池定时设置') ]);

	async function applySchedule(existingTask) {
		if (save.disabled)
			return;
		save.disabled = true;
		statusRevision++;
		try {
			var started = existingTask || await callPoolScheduleSet(period.value, enhancedFilter.checked);
			if (!started || !started.ok || !started.task_id)
				throw new Error(started && started.message || _('无法保存线路池定时更新设置。'));
			var updated = await waitForPoolTask(started.task_id, function(connected) {
				status.textContent = connected ? _('正在后台应用线路池定时设置，可以离开本页。') : _('正在重新连接路由器。');
			}, 'pool_schedule');
			if (!updated || !updated.ok)
				throw new Error(updated && updated.message || _('无法确认线路池定时设置已应用。'));
			period.value = updated.schedule.period;
			enhancedFilter.checked = updated.schedule.enhanced_filter === true;
			enhancedFilter.disabled = !updated.enhanced_filter_available && !enhancedFilter.checked;
			status.textContent = [ _('线路池定时设置已保存。'), poolScheduleStatusText(updated, capability) ].join('\n');
		} catch (err) {
			status.textContent = formatText(_('保存线路池定时设置失败（%s）'), err.message || String(err));
		} finally {
			save.disabled = false;
		}
	}

	if (task && task.task === 'pool_schedule' && task.running && task.task_id)
		applySchedule(task);

	var section = E('div', { 'class': 'cbi-section localclash-section' }, [
		E('h3', {}, [ _('线路池定时更新') ]),
		E('p', {}, [ _('线路池启用后默认每 15 分钟复检一次。「每天 08:00」按路由器本地时间执行。') ]),
		E('div', { 'class': 'localclash-schedule-grid' }, [
			E('label', { 'class': 'localclash-schedule-hour', 'for': period.id }, [
				E('span', {}, [ _('更新周期') ]), period
			])
		]),
		E('label', { 'class': 'localclash-schedule-enabled', 'for': enhancedFilter.id }, [
			enhancedFilter, E('span', {}, [ _('增强筛选') ])
		]),
		result && result.default_test_seconds === 600 ? E('p', { 'id': 'localclash-pool-budget' }, [ _('每项通信测试默认最多用时 10 分钟。测试时间额度与更新周期分开计算。') ]) : null,
		E('p', { 'id': 'localclash-pool-enhanced-help' }, [ result && result.communication_test_protocol >= 1 ? _('增强筛选要求 ChatGPT 支持地区及完整的 SSE、WebSocket 通信。每轮先重新测试历史合格出口，再补充其他候选；交付的每条线路都须本轮通过测试。') : result && result.smtp_pool ? _('增强筛选会检查 Ubuntu 更新与安全更新索引、TMDB 封面和 Microsoft 连通性。') : _('保存订阅时使用基础筛选。启用后，自动池定时重筛会追加 SMTP STARTTLS、Ubuntu 更新与安全更新索引、TMDB 封面和 Microsoft 连通性检查。') ]),
		result && result.smtp_pool ? E('p', {}, [ _('默认模板中的「📧 SMTP」用于 smtp.gmail.com 的 TCP 587 连接。启用线路池后可选择「📮 SMTP 支持出口」，优先使用通过 STARTTLS 检查的线路。') ]) : null,
		result && result.youtube_bulk === true ? E('p', {}, [ _('启用增强筛选后，YouTube 可选择「📦 大流量优选」。优先使用连续下载稳定的节点，合格数量不足时保留候补出口。具体保底策略由已安装的 Core 版本决定。每个完整测试下载 6 MiB 视频。') ]) : null,
		result && result.enhanced_chatgpt_streaming === true ? E('p', {}, [ _('「ChatGPT 美國優先」与「ChatGPT 台灣優先」分别使用各自的地区优先策略。定时重筛也会通过公开测试服务检查 SSE 和 WebSocket。每次重筛最多检测三轮，至少两轮的两项检查都完成后入池。') ]) : null,
		result && !result.enhanced_filter_available ? E('p', {}, [ _('更新 localClash 基础资产后可启用增强筛选。') ]) : null,
		status,
		actionRow([ save ])
	].filter(Boolean));
	return {
		section: section,
		refresh: function(updatedCapability) {
			capability = updatedCapability;
			var revision = ++statusRevision;
			return readPoolSchedule().then(function(updated) {
				if (revision === statusRevision)
					status.textContent = poolScheduleStatusText(updated, capability);
			});
		}
	};
}

return view.extend({
	load: function() {
		return Promise.all([
			callSubscriptionScheduleGet(),
			readPoolSchedule(),
			readPoolCapability(),
			readPoolTask()
		]);
	},

	render: function(data) {
		var scheduleResult = data[0];
		var poolSchedule = renderPoolSchedule(data[1], data[2], data[3]);
		var schedule = scheduleResult && scheduleResult.schedule || {};
		var selectedHour = Number(schedule.update_hour);
		var hourOptions = [];
		for (var hour = 0; hour < 24; hour++) {
			hourOptions.push(E('option', {
				'value': String(hour),
				'selected': selectedHour === hour ? '' : null
			}, [ (hour < 10 ? '0' : '') + String(hour) + ':00' ]));
		}
		var scheduleEnabled = E('input', {
			'id': 'localclash-subscription-schedule-enabled',
			'type': 'checkbox',
			'checked': schedule.enabled === true ? '' : null
		});
		var scheduleHour = E('select', {
			'id': 'localclash-subscription-schedule-hour',
			'class': 'cbi-input-select'
		}, hourOptions);
		var scheduleStatus = E('pre', {
			'id': 'localclash-subscription-schedule-status',
			'class': 'localclash-schedule-status'
		}, [ scheduleStatusText(scheduleResult) ]);
		window.setTimeout(refreshSubscriptionInput, 0);

		return E('div', { 'class': 'cbi-map localclash-view localclash-subscription' }, [
			localclashStyle.stylesheet(),
			E('h2', {}, [ _('订阅') ]),
			E('div', { 'class': 'cbi-map-descr' }, [ _('管理订阅来源、订阅自动更新与线路池定时更新。') ]),
			E('div', { 'class': 'cbi-section localclash-section' }, [
				E('h3', {}, [ _('订阅来源') ]),
					E('textarea', {
						'id': 'localclash-subscription-urls',
						'class': 'cbi-input-textarea localclash-textarea',
						'rows': 5,
						'aria-label': _('订阅来源'),
						'placeholder': _('每行一条订阅 URI 或节点 URI'),
						'input': function(ev) {
							ev.currentTarget.setAttribute('data-dirty', 'true');
							setSubscriptionLoadStatus(_('正在编辑，已暂停覆盖订阅内容。'));
						}
					}, []),
				E('p', {
					'id': 'localclash-subscription-load-status',
					'class': 'localclash-subscription-status'
				}, [ _('正在加载订阅内容…') ]),
				actionRow([
					liveTaskButton(_('保存并应用订阅'), function() {
						return callSubscriptionSetupAsync(requireSubscriptionUrls());
					}, 'cbi-button-apply')
				])
				]),
				E('div', { 'class': 'cbi-section localclash-section' }, [
					E('h3', {}, [ _('自动更新') ]),
					E('p', {}, [ _('每天在所选时间通过本机 MCP 刷新订阅、验证候选配置，并在 Mihomo 正在运行时执行热加载。') ]),
					E('div', { 'class': 'localclash-schedule-grid' }, [
						E('label', { 'class': 'localclash-schedule-enabled', 'for': 'localclash-subscription-schedule-enabled' }, [
							scheduleEnabled,
							E('span', {}, [ _('启用定时更新') ])
						]),
						E('label', { 'class': 'localclash-schedule-hour', 'for': 'localclash-subscription-schedule-hour' }, [
							E('span', {}, [ _('每天更新时间（路由器本地时间）') ]),
							scheduleHour
						])
					]),
					scheduleStatus,
					actionRow([
						E('button', {
							'type': 'button',
							'class': 'btn cbi-button cbi-button-save localclash-button',
							'click': function(ev) {
								var button = ev.currentTarget;
								var updateHour = Number(scheduleHour.value);
								if (!Number.isInteger(updateHour) || updateHour < 0 || updateHour > 23) {
									scheduleStatus.textContent = _('每天更新时间必须是 00:00 到 23:00 的整点。');
									return;
								}
								button.disabled = true;
								return callSubscriptionScheduleSet(scheduleEnabled.checked, updateHour).then(function(updated) {
									if (!updated || updated.ok !== true)
										throw new Error(updated && (updated.message || updated.code) || _('未知错误'));
									scheduleStatus.textContent = [
										updated.summary || _('订阅定时更新配置已保存。'),
										scheduleStatusText(updated)
									].join('\n');
								}).catch(function(err) {
									scheduleStatus.textContent = formatText(_('保存定时更新设置失败：%s'), err.message || String(err));
								}).finally(function() {
									button.disabled = false;
								});
							}
						}, [ _('保存定时设置') ]),
						liveTaskButton(_('立即更新并热加载'), function() {
							return callSubscriptionScheduleRunNow();
						})
					])
				]),
				renderPoolCapability(data[2], data[3], poolSchedule.refresh, data[1]),
				poolSchedule.section
			].filter(Boolean));
	}
});
