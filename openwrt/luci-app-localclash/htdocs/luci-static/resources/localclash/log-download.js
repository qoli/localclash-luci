'use strict';
'require baseclass';
'require rpc';

var callExportInfo = rpc.declare({
	object: 'localclash',
	method: 'logs_export_info',
	nobatch: true,
	reject: true,
	expect: { '': {} }
});

return baseclass.extend({
	controls: function() {
		var status = E('p', { 'class': 'localclash-muted', 'role': 'status' });
		var button = E('button', {
			type: 'button', 'class': 'btn cbi-button localclash-button',
			click: function(ev) {
				ev.preventDefault();
				if (button.disabled)
					return null;
				button.disabled = true;
				status.textContent = _('正在准备日志下载…');
				return callExportInfo().then(function(info) {
					if (!info || info.ok !== true || info.max_window_seconds !== 43200 ||
						!/^localclash-logs-[0-9TZ]+\.zip$/.test(info.filename || ''))
						throw new Error(info && info.message || _('未取得有效的日志下载信息。'));
					// Let the browser stream the attachment to its download manager.
					// ZIP bytes never pass through ubus JSON or an in-memory Blob.
					var form = E('form', {
						method: 'post', action: L.env.cgi_base + '/cgi-exec',
						style: 'display:none'
					}, [
						E('input', { type: 'hidden', name: 'sessionid', value: L.env.sessionid }),
						E('input', { type: 'hidden', name: 'command', value: '/usr/libexec/localclash/log-download' }),
						E('input', { type: 'hidden', name: 'filename', value: info.filename }),
						E('input', { type: 'hidden', name: 'mimetype', value: 'application/zip' })
					]);
					document.body.appendChild(form);
					try { form.submit(); }
					finally { document.body.removeChild(form); }
					status.textContent = _('已请求下载 ZIP，进度请查看浏览器下载列表。下载后可直接发送给维护者。');
				}).catch(function(err) {
					status.textContent = _('下载准备失败：') + (err.message || String(err));
				}).finally(function() { button.disabled = false; });
			}
		}, [ _('下载最近 12 小时日志（ZIP）') ]);
		return E('div', {}, [
			E('p', { 'class': 'localclash-muted' }, [ _('下载最近 12 小时内仍留存的日志，以及当前 DNS、运行时和网络接管诊断。实际时间范围和缺失原因会写入 ZIP；不会开启开发者模式或改变日志保存设置。可直接将 ZIP 发给维护者，无需建立 GitHub Issue。') ]),
			button,
			status
		]);
	}
});
