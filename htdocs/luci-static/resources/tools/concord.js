'use strict';
'require baseclass';
'require rpc';
'require ui';

var callStatus = rpc.declare({
	object: 'luci.concord',
	method: 'status',
	expect: {}
});

var callServiceAction = rpc.declare({
	object: 'luci.concord',
	method: 'service_action',
	params: [ 'action' ],
	expect: {}
});

var callListProfiles = rpc.declare({
	object: 'luci.concord',
	method: 'list_profiles',
	expect: { profiles: [] }
});

var callReadProfile = rpc.declare({
	object: 'luci.concord',
	method: 'read_profile',
	params: [ 'name' ],
	expect: {}
});

var callWriteProfile = rpc.declare({
	object: 'luci.concord',
	method: 'write_profile',
	params: [ 'name', 'content' ],
	expect: {}
});

var callDeleteProfile = rpc.declare({
	object: 'luci.concord',
	method: 'delete_profile',
	params: [ 'name' ],
	expect: {}
});

var callValidateProfile = rpc.declare({
	object: 'luci.concord',
	method: 'validate_profile',
	params: [ 'name' ],
	expect: {}
});

var callUpdateSubscription = rpc.declare({
	object: 'luci.concord',
	method: 'update_subscription',
	params: [ 'section' ],
	expect: {}
});

var callCheckUpdate = rpc.declare({
	object: 'luci.concord',
	method: 'check_update',
	expect: {}
});

var callUpdateCore = rpc.declare({
	object: 'luci.concord',
	method: 'update_core',
	expect: {}
});

var callUpdateUI = rpc.declare({
	object: 'luci.concord',
	method: 'update_ui',
	params: [ 'repo' ],
	expect: {}
});

var callReadLog = rpc.declare({
	object: 'luci.concord',
	method: 'read_log',
	params: [ 'kind', 'lines' ],
	expect: {}
});

var callClearLog = rpc.declare({
	object: 'luci.concord',
	method: 'clear_log',
	params: [ 'kind' ],
	expect: {}
});

var callCheckEnv = rpc.declare({
	object: 'luci.concord',
	method: 'check_env',
	expect: { items: [] }
});

var callReadFinalConfig = rpc.declare({
	object: 'luci.concord',
	method: 'read_final_config',
	expect: {}
});

var callReadNftables = rpc.declare({
	object: 'luci.concord',
	method: 'read_nftables',
	expect: {}
});

return baseclass.extend({
	status: callStatus,
	serviceAction: callServiceAction,
	listProfiles: callListProfiles,
	readProfile: callReadProfile,
	writeProfile: callWriteProfile,
	deleteProfile: callDeleteProfile,
	validateProfile: callValidateProfile,
	updateSubscription: callUpdateSubscription,
	checkUpdate: callCheckUpdate,
	updateCore: callUpdateCore,
	updateUI: callUpdateUI,
	readLog: callReadLog,
	clearLog: callClearLog,
	checkEnv: callCheckEnv,
	readFinalConfig: callReadFinalConfig,
	readNftables: callReadNftables,

	formatBytesKB: function(kb) {
		if (!kb || kb <= 0) return '-';
		if (kb < 1024) return kb + ' KiB';
		return (kb / 1024).toFixed(1) + ' MiB';
	},

	formatFileSize: function(bytes) {
		if (bytes == null) return '-';
		if (bytes < 1024) return bytes + ' B';
		if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KiB';
		return (bytes / 1024 / 1024).toFixed(2) + ' MiB';
	},

	formatDuration: function(sec) {
		if (!sec || sec <= 0) return '-';
		var d = Math.floor(sec / 86400);
		var h = Math.floor((sec % 86400) / 3600);
		var m = Math.floor((sec % 3600) / 60);
		var s = sec % 60;
		var parts = [];
		if (d > 0) parts.push(d + '天');
		if (h > 0 || d > 0) parts.push(h + '时');
		if (m > 0 || h > 0 || d > 0) parts.push(m + '分');
		parts.push(s + '秒');
		return parts.join(' ');
	},

	badge: function(ok, textOk, textFail) {
		var bg = ok ? '#2e7d32' : '#c62828';
		return E('span', {
			style: 'display:inline-block;padding:2px 10px;border-radius:12px;color:#fff;font-size:12px;font-weight:600;background:' + bg + ';'
		}, ok ? textOk : textFail);
	},

	buildDashboardUrl: function(st) {
		var host = window.location.hostname || '127.0.0.1';
		var port = st.api_port || 9090;
		var secret = st.api_secret || '';
		var base = 'http://' + host + ':' + port + '/ui/';
		if (secret) {
			return base + '#/setup?http=true&hostname=' + encodeURIComponent(host) +
				'&port=' + encodeURIComponent(port) +
				'&secret=' + encodeURIComponent(secret);
		}
		return base;
	},

	showTaskLogModal: function(title, onComplete) {
		var pre = E('pre', {
			style: 'max-height:360px;overflow:auto;background:#111;color:#e0e0e0;padding:12px;border-radius:6px;font-size:12px;line-height:1.5;white-space:pre-wrap;word-break:break-all;'
		}, '正在启动后台任务...');
		var statusEl = E('div', { style: 'margin-bottom:8px;font-weight:600;' }, '任务执行中，请稍候...');
		var timer = null;

		function pollLog() {
			callReadLog('update', 200).then(function(res) {
				if (res && res.content != null) {
					pre.textContent = res.content || '等待输出...';
					pre.scrollTop = pre.scrollHeight;
				}
				if (res && res.running) {
					timer = window.setTimeout(pollLog, 1200);
				} else {
					statusEl.textContent = '任务已结束';
					if (typeof onComplete === 'function') onComplete();
				}
			}).catch(function() {
				timer = window.setTimeout(pollLog, 2000);
			});
		}

		ui.showModal(title, [
			statusEl,
			pre,
			E('div', { class: 'right', style: 'margin-top:12px;' }, [
				E('button', {
					class: 'btn cbi-button-neutral',
					click: function() {
						if (timer) window.clearTimeout(timer);
						ui.hideModal();
					}
				}, _('关闭'))
			])
		]);

		timer = window.setTimeout(pollLog, 600);
	}
});
