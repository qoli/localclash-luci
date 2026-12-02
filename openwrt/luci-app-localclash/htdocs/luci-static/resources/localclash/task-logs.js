'use strict';
'require baseclass';
'require rpc';

var callBootstrapLogs = rpc.declare({
	object: 'localclash',
	method: 'bootstrap_logs',
	nobatch: true,
	reject: true,
	expect: { '': {} }
});

return baseclass.extend({
	read: callBootstrapLogs,

	monitor: function(output, onProgress, onError, isVisible) {
		var timer;
		var pending;
		var finalRead;
		var generation = 0;

		function updateLogs(requestGeneration) {
			return callBootstrapLogs().then(function(result) {
				if (requestGeneration !== generation)
					return;
				var lines = result.logs || [];
				var text = lines.length ? lines.join('\n') : _('等待任务输出…');
				if (output.textContent !== text) {
					output.textContent = text;
					output.scrollTop = output.scrollHeight;
				}
				if (!finalRead)
					onProgress();
			}).catch(function(err) {
				if (requestGeneration === generation && !finalRead && onError)
					onError(err);
			});
		}

		function poll() {
			if (pending || finalRead)
				return;
			window.clearTimeout(timer);
			var requestGeneration = generation;
			pending = (isVisible && !isVisible() ? Promise.resolve() : updateLogs(requestGeneration)).finally(function() {
				pending = null;
				if (finalRead)
					return;
				if (requestGeneration !== generation)
					poll();
				else
					timer = window.setTimeout(poll, 1000);
			});
		}

		return {
			start: poll,
			refresh: function() {
				generation++;
				poll();
			},
			finish: function() {
				if (!finalRead) {
					window.clearTimeout(timer);
					finalRead = Promise.resolve(pending).then(function() { return updateLogs(generation); });
				}
				return finalRead;
			}
		};
	}
});
