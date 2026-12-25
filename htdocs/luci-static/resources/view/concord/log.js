'use strict';
'require view';
'require poll';
'require ui';
'require tools.concord as concord';

return view.extend({
	render: function() {
		var currentTab = 'service';
		var autoRefresh = true;

		var tabBar = E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px;' });
		var toolBar = E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:10px;' });
		var contentArea = E('div', {});

		var tabs = [
			{ id: 'service', label: _('服务运行日志') },
			{ id: 'syslog', label: _('内核系统日志 (logread)') },
			{ id: 'update', label: _('下载与更新日志') },
			{ id: 'nftables', label: _('nftables 防火墙规则') },
			{ id: 'final_cfg', label: _('最终运行配置') },
			{ id: 'env', label: _('环境体检报告') }
		];

		var tabButtons = {};

		function preBox(text) {
			return E('pre', {
				style: 'min-height:380px;max-height:620px;overflow:auto;background:#111418;color:#e6edf3;padding:14px;border-radius:8px;font-size:12px;line-height:1.5;white-space:pre-wrap;word-break:break-all;margin:0;'
			}, text || _('(暂无内容)'));
		}

		function updateTabStyles() {
			tabs.forEach(function(t) {
				var btn = tabButtons[t.id];
				if (!btn) return;
				btn.className = (t.id === currentTab) ? 'btn cbi-button-action' : 'btn cbi-button-neutral';
			});
		}

		function loadCurrentTab() {
			if (currentTab === 'service' || currentTab === 'syslog' || currentTab === 'update') {
				return concord.readLog(currentTab, 300).then(function(res) {
					var box = preBox((res && res.content) || _('(暂无日志)'));
					contentArea.innerHTML = '';
					contentArea.appendChild(box);
					box.scrollTop = box.scrollHeight;
				});
			}

			if (currentTab === 'nftables') {
				return concord.readNftables().then(function(res) {
					contentArea.innerHTML = '';
					contentArea.appendChild(preBox((res && res.content) || _('(未检测到 Concord nftables 规则)')));
				});
			}

			if (currentTab === 'final_cfg') {
				return concord.readFinalConfig().then(function(res) {
					contentArea.innerHTML = '';
					if (res && res.ok) {
						contentArea.appendChild(E('div', { style: 'font-size:12px;opacity:0.75;margin-bottom:6px;' }, _('文件路径: %s').format(res.path)));
						contentArea.appendChild(preBox(res.content));
					} else {
						contentArea.appendChild(preBox((res && res.error) || _('暂无运行配置')));
					}
				});
			}

			if (currentTab === 'env') {
				return concord.checkEnv().then(function(res) {
					var rows = (res && res.items || []).map(function(it) {
						return E('tr', { class: 'tr' }, [
							E('td', { class: 'td', style: 'font-weight:600;white-space:nowrap;' }, it.name),
							E('td', { class: 'td', style: 'white-space:nowrap;' }, concord.badge(it.ok, _('通过'), _('需注意'))),
							E('td', { class: 'td', style: 'word-break:break-all;' }, it.detail)
						]);
					});
					contentArea.innerHTML = '';
					contentArea.appendChild(E('table', { class: 'table' }, [
						E('tr', { class: 'tr table-titles' }, [
							E('th', { class: 'th' }, _('检查项')),
							E('th', { class: 'th' }, _('状态')),
							E('th', { class: 'th' }, _('详情'))
						])
					].concat(rows)));
				});
			}
		}

		tabs.forEach(function(t) {
			var btn = E('button', {
				class: 'btn cbi-button-neutral',
				click: function() {
					currentTab = t.id;
					updateTabStyles();
					loadCurrentTab();
				}
			}, t.label);
			tabButtons[t.id] = btn;
			tabBar.appendChild(btn);
		});

		var autoCheck = E('input', {
			type: 'checkbox',
			checked: 'checked',
			style: 'margin-right:6px;',
			change: function(ev) {
				autoRefresh = !!ev.target.checked;
			}
		});

		toolBar.appendChild(E('button', {
			class: 'btn cbi-button-neutral',
			click: loadCurrentTab
		}, _('立即刷新')));

		toolBar.appendChild(E('button', {
			class: 'btn cbi-button-negative',
			click: function() {
				if (currentTab !== 'service' && currentTab !== 'update') {
					ui.addNotification(null, E('p', _('当前标签页不支持清空操作')), 'info');
					return;
				}
				concord.clearLog(currentTab).then(function() {
					ui.addNotification(null, E('p', _('日志已清空')), 'info');
					loadCurrentTab();
				});
			}
		}, _('清空当前日志')));

		toolBar.appendChild(E('label', { style: 'margin-left:8px;display:inline-flex;align-items:center;cursor:pointer;' }, [
			autoCheck,
			_('自动刷新日志 (每 3 秒)')
		]));

		updateTabStyles();
		loadCurrentTab();

		poll.add(function() {
			if (!autoRefresh) return;
			if (currentTab === 'service' || currentTab === 'syslog' || currentTab === 'update') {
				return loadCurrentTab();
			}
		}, 3);

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('日志与系统诊断')),
			E('div', { class: 'cbi-map-descr' }, _('查看 Concord 实时运行日志、nftables 透明代理规则、合并后的最终运行配置以及系统环境体检报告。')),
			E('div', { class: 'cbi-section', style: 'padding:14px;' }, [
				tabBar,
				toolBar,
				contentArea
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
