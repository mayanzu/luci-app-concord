'use strict';
'require view';
'require poll';
'require ui';
'require tools.concord as concord';

return view.extend({
	load: function() {
		return concord.status();
	},

	render: function(initialStatus) {
		var self = this;
		var state = initialStatus || {};
		var embedOpen = false;

		var conflictBox = E('div', { style: 'display:none;margin-bottom:14px;padding:12px 14px;border-radius:6px;background:#fff3cd;border:1px solid #ffeeba;color:#856404;' });
		var cardsGrid = E('div', {
			style: 'display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:12px;margin-bottom:16px;'
		});
		var dashSection = E('div', { class: 'cbi-section', style: 'padding:14px;' });
		var updateInfoEl = E('span', { style: 'margin-left:10px;font-size:13px;color:#666;' }, '');
		var embedContainer = E('div', { style: 'display:none;margin-top:14px;' });

		function makeCard(label, valueNode, subText) {
			return E('div', {
				style: 'padding:14px 16px;border-radius:8px;border:1px solid rgba(128,128,128,0.22);background:rgba(128,128,128,0.04);'
			}, [
				E('div', { style: 'font-size:12px;opacity:0.72;margin-bottom:6px;' }, label),
				E('div', { style: 'font-size:16px;font-weight:600;' }, valueNode),
				subText ? E('div', { style: 'font-size:12px;opacity:0.65;margin-top:4px;' }, subText) : ''
			]);
		}

		function doAction(act, label) {
			ui.showModal(_('执行操作'), [
				E('p', { class: 'spinning' }, _('正在%s Concord 服务...').format(label))
			]);
			concord.serviceAction(act).then(function(res) {
				ui.hideModal();
				if (res && res.ok) {
					ui.addNotification(null, E('p', _('操作成功: %s').format(label)), 'info');
				} else {
					ui.addNotification(null, E('p', _('操作失败: %s').format((res && (res.output || res.error)) || '请查看日志')), 'danger');
				}
				return refresh();
			}).catch(function(err) {
				ui.hideModal();
				ui.addNotification(null, E('p', _('调用失败: %s').format(err.message || err)), 'danger');
			});
		}

		function renderStatus(st) {
			state = st || {};

			// Conflicts alert
			if (st.conflicts && st.conflicts.length > 0) {
				conflictBox.style.display = 'block';
				conflictBox.innerHTML = '';
				conflictBox.appendChild(E('strong', {}, _('检测到冲突代理内核正在运行: ')));
				conflictBox.appendChild(E('span', {}, st.conflicts.join(', ') + ' — ' + _('开启 Concord 透明代理前建议先停止它们，以免 nftables/DNS 规则冲突。')));
			} else {
				conflictBox.style.display = 'none';
			}

			// Cards
			var modeText = !st.transparent_proxy ? _('仅代理端口') :
				(st.proxy_mode === 'tproxy' ? _('TProxy (nftables)') : _('TUN (auto-redirect + fw4)'));
			var fwOk = !st.transparent_proxy || (st.proxy_mode === 'tproxy' ? st.nft_tproxy_active : (st.tun_up || st.nft_tun_active));
			var fwSub = !st.transparent_proxy ? _('未启用透明劫持') :
				(st.proxy_mode === 'tproxy'
					? (st.nft_tproxy_active ? _('nftables TProxy 表生效中') : _('nftables TProxy 未加载'))
					: ((st.tun_up ? _('网卡 %s 已就绪').format(st.tun_device) : _('TUN 网卡未启动')) + ' / ' + (st.nft_tun_active ? _('auto-redirect 生效') : _('auto-redirect 未加载'))));

			cardsGrid.innerHTML = '';
			cardsGrid.appendChild(makeCard(
				_('服务运行状态'),
				concord.badge(st.running, _('运行中'), _('已停止')),
				st.running ? _('PID: %d · 线程: %d').format(st.pid, st.threads || 0) : (st.enabled ? _('已启用（等待启动）') : _('未启用'))
			));
			cardsGrid.appendChild(makeCard(
				_('Concord 内核'),
				st.bin_exists ? (st.core_version || _('已安装')) : concord.badge(false, '', _('未安装')),
				st.arch + ' · Linux ' + (st.kernel || '-')
			));
			cardsGrid.appendChild(makeCard(
				_('内存占用 (RSS) / 运行时长'),
				st.running ? concord.formatBytesKB(st.rss_kb) : '-',
				st.running ? _('已运行: %s').format(concord.formatDuration(st.uptime_sec)) : _('当前配置: %s').format(st.profile || '-')
			));
			cardsGrid.appendChild(makeCard(
				_('透明代理状态'),
				E('span', {}, [ modeText, ' ', st.running ? concord.badge(fwOk, _('正常'), _('未生效')) : '' ]),
				fwSub
			));

			// Dashboard bar
			var dashUrl = concord.buildDashboardUrl(st);
			dashSection.innerHTML = '';
			dashSection.appendChild(E('h3', { style: 'margin-top:0;' }, _('Web 控制面板 & 内核管理')));

			var uiSelect = E('select', { class: 'cbi-input-select', style: 'width:auto;min-width:130px;margin-right:8px;' }, [
				E('option', { value: 'zashboard', selected: st.ui_name === 'zashboard' ? 'selected' : null }, 'zashboard (推荐)'),
				E('option', { value: 'metacubexd', selected: st.ui_name === 'metacubexd' ? 'selected' : null }, 'metacubexd'),
				E('option', { value: 'yacd', selected: st.ui_name === 'yacd' ? 'selected' : null }, 'yacd-meta')
			]);

			dashSection.appendChild(E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:12px;' }, [
				E('a', {
					class: 'btn cbi-button-action',
					href: dashUrl,
					target: '_blank',
					rel: 'noopener noreferrer',
					style: (!st.running || !st.ui_installed) ? 'opacity:0.65;' : ''
				}, _('打开外部控制面板 (%s)').format(st.ui_name || 'ui')),
				E('button', {
					class: 'btn cbi-button-neutral',
					click: function() {
						embedOpen = !embedOpen;
						if (embedOpen) {
							embedContainer.style.display = 'block';
							embedContainer.innerHTML = '';
							embedContainer.appendChild(E('iframe', {
								src: dashUrl,
								style: 'width:100%;height:680px;border:1px solid rgba(128,128,128,0.28);border-radius:8px;background:#fff;'
							}));
						} else {
							embedContainer.style.display = 'none';
							embedContainer.innerHTML = '';
						}
					}
				}, embedOpen ? _('收起内嵌面板') : _('内嵌预览面板')),
				E('span', { style: 'font-size:12px;opacity:0.75;' },
					st.ui_installed
						? _('接口: :%d · 状态: 面板已安装').format(st.api_port || 9090)
						: _('面板尚未安装，请点击下方一键下载'))
			]));

			dashSection.appendChild(E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding-top:10px;border-top:1px dashed rgba(128,128,128,0.25);' }, [
				E('button', {
					class: 'btn cbi-button-neutral',
					click: function() {
						updateInfoEl.textContent = _('正在检查 GitHub 最新版本...');
						concord.checkUpdate().then(function(res) {
							if (res && res.ok) {
								updateInfoEl.textContent = _('当前: %s | 最新: %s (%s)').format(res.current, res.latest, res.target);
							} else {
								updateInfoEl.textContent = (res && res.error) || _('检查失败');
							}
						});
					}
				}, _('检查内核更新')),
				E('button', {
					class: 'btn cbi-button-positive',
					click: function() {
						concord.updateCore().then(function(res) {
							if (res && res.ok) {
								concord.showTaskLogModal(_('下载 / 更新 Concord 内核'), refresh);
							} else {
								ui.addNotification(null, E('p', (res && res.error) || _('启动更新失败')), 'danger');
							}
						});
					}
				}, st.bin_exists ? _('一键更新 Concord 内核') : _('一键下载 Concord 内核')),
				uiSelect,
				E('button', {
					class: 'btn cbi-button-apply',
					click: function() {
						var repo = uiSelect.value || 'zashboard';
						concord.updateUI(repo).then(function(res) {
							if (res && res.ok) {
								concord.showTaskLogModal(_('下载 / 更新 Web 面板 (%s)').format(repo), refresh);
							} else {
								ui.addNotification(null, E('p', (res && res.error) || _('启动下载失败')), 'danger');
							}
						});
					}
				}, _('一键下载 / 切换面板')),
				updateInfoEl
			]));

			dashSection.appendChild(embedContainer);
		}

		function refresh() {
			return concord.status().then(renderStatus);
		}

		var actionBar = E('div', {
			class: 'cbi-section',
			style: 'padding:14px;display:flex;flex-wrap:wrap;gap:10px;align-items:center;'
		}, [
			E('button', { class: 'btn cbi-button-positive', click: function() { doAction('start', _('启动')); } }, _('启动服务')),
			E('button', { class: 'btn cbi-button-negative', click: function() { doAction('stop', _('停止')); } }, _('停止服务')),
			E('button', { class: 'btn cbi-button-action', click: function() { doAction('restart', _('重启')); } }, _('重启服务')),
			E('button', { class: 'btn cbi-button-neutral', click: function() { doAction('reload', _('热重载 (SIGHUP)')); } }, _('热重载配置 (SIGHUP)')),
			E('button', {
				class: 'btn cbi-button-neutral',
				click: function() {
					ui.showModal(_('环境一键体检'), [ E('p', { class: 'spinning' }, _('正在检测系统依赖、内核模块与动态库...')) ]);
					concord.checkEnv().then(function(res) {
						var rows = (res && res.items || []).map(function(it) {
							return E('tr', { class: 'tr' }, [
								E('td', { class: 'td', style: 'font-weight:600;white-space:nowrap;' }, it.name),
								E('td', { class: 'td', style: 'white-space:nowrap;' }, concord.badge(it.ok, _('通过'), _('需注意'))),
								E('td', { class: 'td', style: 'word-break:break-all;' }, it.detail)
							]);
						});
						ui.showModal(_('环境一键体检报告'), [
							E('table', { class: 'table' }, [
								E('tr', { class: 'tr table-titles' }, [
									E('th', { class: 'th' }, _('检查项')),
									E('th', { class: 'th' }, _('状态')),
									E('th', { class: 'th' }, _('详情'))
								])
							].concat(rows)),
							E('div', { class: 'right', style: 'margin-top:12px;' }, [
								E('button', { class: 'btn cbi-button-neutral', click: ui.hideModal }, _('关闭'))
							])
						]);
					});
				}
			}, _('环境一键体检'))
		]);

		renderStatus(state);
		poll.add(refresh, 3);

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('Concord 代理内核')),
			E('div', { class: 'cbi-map-descr' }, _('基于 Rust 编写的高性能 Clash 兼容代理内核，原生支持 OpenWrt 24.10 fw4/nftables 透明代理与低内存运行。')),
			conflictBox,
			cardsGrid,
			actionBar,
			dashSection
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
