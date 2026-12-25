'use strict';
'require view';
'require form';
'require uci';
'require ui';
'require tools.concord as concord';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('concord'),
			concord.listProfiles()
		]);
	},

	render: function(data) {
		var profileData = data[1] || { profiles: [], active: '' };
		var m, s, o;

		m = new form.Map('concord', _('配置与订阅管理'),
			_('管理远程 Clash/Concord 订阅（支持自动校验与定时更新）及本地 YAML 配置文件。'));

		// Subscriptions section
		s = m.section(form.GridSection, 'subscription', _('远程订阅管理'));
		s.addremove = true;
		s.anonymous = true;
		s.sortable = true;
		s.addbtntitle = _('添加订阅');

		o = s.option(form.Flag, 'enabled', _('启用'));
		o.default = '1';
		o.editable = true;

		o = s.option(form.Value, 'name', _('订阅名称'));
		o.rmempty = false;
		o.placeholder = '例如 Airport-A';

		o = s.option(form.Value, 'url', _('订阅地址 (URL)'));
		o.rmempty = false;
		o.modalonly = true;
		o.placeholder = 'https://example.com/subscribe?...';

		o = s.option(form.Value, 'user_agent', _('User-Agent'));
		o.default = 'FlClash/0.9.7 clash-verge mihomo';
		o.modalonly = true;

		o = s.option(form.Value, 'filename', _('保存文件名'));
		o.placeholder = '留空自动生成 sub_<名称>.yaml';

		o = s.option(form.DummyValue, 'last_updated', _('上次更新'));
		o.modalonly = false;
		o.cfgvalue = function(section_id) {
			return uci.get('concord', section_id, 'last_updated') || _('从未更新');
		};

		o = s.option(form.Button, '_update_one', _('操作'));
		o.inputtitle = _('立即更新');
		o.inputstyle = 'action';
		o.modalonly = false;
		o.onclick = function(ev, section_id) {
			ui.showModal(_('更新订阅'), [ E('p', { class: 'spinning' }, _('正在拉取并校验订阅，请稍候...')) ]);
			return concord.updateSubscription(section_id).then(function(res) {
				ui.hideModal();
				if (res && res.ok) {
					ui.addNotification(null, E('p', _('订阅更新成功！')), 'info');
					window.location.reload();
				} else {
					ui.addNotification(null, E('p', _('订阅更新失败: %s').format((res && res.output) || '请查看日志')), 'danger');
				}
			});
		};

		// Local profiles manager UI
		var profilesTableBody = E('tbody', {});

		function openValidateModal(name) {
			ui.showModal(_('校验配置: %s').format(name), [
				E('p', { class: 'spinning' }, _('正在使用 concord -t 校验配置与覆写结果...'))
			]);
			concord.validateProfile(name).then(function(res) {
				var nodes = [];
				if (res && res.ok) {
					nodes.push(E('div', { style: 'margin-bottom:10px;color:#2e7d32;font-weight:600;' }, _('校验通过！配置可正常被 Concord 加载。')));
				} else {
					nodes.push(E('div', { style: 'margin-bottom:10px;color:#c62828;font-weight:600;' }, _('校验失败！请根据以下错误修正配置：')));
				}

				if (res && res.report && Array.isArray(res.report.warnings) && res.report.warnings.length > 0) {
					var rows = res.report.warnings.map(function(w) {
						return E('tr', { class: 'tr' }, [
							E('td', { class: 'td' }, concord.badge(w.level !== 'warning', 'info', 'warning')),
							E('td', { class: 'td', style: 'font-family:monospace;' }, w.code || '-'),
							E('td', { class: 'td', style: 'word-break:break-all;' }, w.message || '-')
						]);
					});
					nodes.push(E('p', {}, _('Concord 报告了 %d 条提示/警告：').format(res.report.warnings.length)));
					nodes.push(E('div', { style: 'max-height:320px;overflow:auto;' }, [
						E('table', { class: 'table' }, [
							E('tr', { class: 'tr table-titles' }, [
								E('th', { class: 'th' }, _('级别')),
								E('th', { class: 'th' }, _('代码')),
								E('th', { class: 'th' }, _('说明'))
							])
						].concat(rows))
					]));
				} else if (res && (res.error || res.raw)) {
					nodes.push(E('pre', {
						style: 'max-height:320px;overflow:auto;background:#111;color:#eee;padding:10px;border-radius:6px;white-space:pre-wrap;word-break:break-all;'
					}, res.error || res.raw));
				}

				nodes.push(E('div', { class: 'right', style: 'margin-top:12px;' }, [
					E('button', { class: 'btn cbi-button-neutral', click: ui.hideModal }, _('关闭'))
				]));
				ui.showModal(_('校验结果: %s').format(name), nodes);
			});
		}

		function openEditorModal(name, isNew) {
			var nameInput = E('input', {
				type: 'text',
				class: 'cbi-input-text',
				value: name || 'custom.yaml',
				disabled: !isNew ? 'disabled' : null,
				style: 'width:260px;margin-bottom:10px;'
			});
			var textarea = E('textarea', {
				style: 'width:100%;height:420px;font-family:monospace;font-size:12px;line-height:1.45;padding:10px;box-sizing:border-box;',
				spellcheck: 'false'
			}, isNew ? 'mixed-port: 7890\nmode: rule\nproxies: []\nproxy-groups:\n  - name: PROXY\n    type: select\n    proxies:\n      - DIRECT\nrules:\n  - MATCH,PROXY\n' : _('加载中...'));

			function showIt() {
				ui.showModal(isNew ? _('新建配置文件') : _('编辑配置: %s').format(name), [
					E('div', { style: 'margin-bottom:6px;' }, [
						E('label', { style: 'margin-right:8px;font-weight:600;' }, _('文件名:')),
						nameInput
					]),
					textarea,
					E('div', { class: 'right', style: 'margin-top:12px;display:flex;justify-content:flex-end;gap:8px;' }, [
						E('button', {
							class: 'btn cbi-button-positive',
							click: function() {
								var targetName = (nameInput.value || '').trim();
								if (!targetName) {
									ui.addNotification(null, E('p', _('请输入文件名')), 'warning');
									return;
								}
								concord.writeProfile(targetName, textarea.value).then(function(res) {
									if (res && res.ok) {
										ui.hideModal();
										ui.addNotification(null, E('p', _('已保存: %s').format(res.name)), 'info');
										refreshProfiles();
									} else {
										ui.addNotification(null, E('p', (res && res.error) || _('保存失败')), 'danger');
									}
								});
							}
						}, _('保存')),
						E('button', { class: 'btn cbi-button-neutral', click: ui.hideModal }, _('取消'))
					])
				]);
			}

			showIt();
			if (!isNew) {
				concord.readProfile(name).then(function(res) {
					if (res && res.ok) {
						textarea.value = res.content || '';
					} else {
						textarea.value = '# 读取失败: ' + ((res && res.error) || '');
					}
				});
			}
		}

		function renderProfiles(listRes) {
			var list = (listRes && listRes.profiles) || [];
			profilesTableBody.innerHTML = '';

			if (list.length === 0) {
				profilesTableBody.appendChild(E('tr', { class: 'tr' }, [
					E('td', { class: 'td', colspan: '5', style: 'text-align:center;opacity:0.7;' }, _('暂无本地配置文件，请添加订阅或新建/上传 YAML 文件。'))
				]));
				return;
			}

			list.forEach(function(p) {
				var mtimeStr = p.mtime ? new Date(p.mtime * 1000).toLocaleString() : '-';
				profilesTableBody.appendChild(E('tr', { class: 'tr' }, [
					E('td', { class: 'td', style: 'font-weight:600;' }, p.name),
					E('td', { class: 'td' }, p.active ? concord.badge(true, _('当前使用'), '') : E('span', { style: 'opacity:0.55;' }, _('未选中'))),
					E('td', { class: 'td' }, concord.formatFileSize(p.size)),
					E('td', { class: 'td' }, mtimeStr),
					E('td', { class: 'td', style: 'white-space:nowrap;' }, [
						!p.active ? E('button', {
							class: 'btn cbi-button-positive',
							style: 'margin-right:6px;',
							click: function() {
								uci.set('concord', 'config', 'profile', p.name);
								uci.save().then(function() {
									return uci.apply();
								}).then(function() {
									return concord.serviceAction('reload');
								}).then(function() {
									ui.addNotification(null, E('p', _('已切换配置为 %s 并重载服务').format(p.name)), 'info');
									refreshProfiles();
								});
							}
						}, _('设为当前')) : '',
						E('button', {
							class: 'btn cbi-button-action',
							style: 'margin-right:6px;',
							click: function() { openValidateModal(p.name); }
						}, _('校验')),
						E('button', {
							class: 'btn cbi-button-neutral',
							style: 'margin-right:6px;',
							click: function() { openEditorModal(p.name, false); }
						}, _('编辑')),
						!p.active ? E('button', {
							class: 'btn cbi-button-negative',
							click: function() {
								if (!window.confirm(_('确定要删除配置文件 %s 吗？').format(p.name))) return;
								concord.deleteProfile(p.name).then(function(res) {
									if (res && res.ok) {
										ui.addNotification(null, E('p', _('已删除 %s').format(p.name)), 'info');
										refreshProfiles();
									} else {
										ui.addNotification(null, E('p', (res && res.error) || _('删除失败')), 'danger');
									}
								});
							}
						}, _('删除')) : ''
					])
				]));
			});
		}

		function refreshProfiles() {
			return concord.listProfiles().then(renderProfiles);
		}

		var fileInput = E('input', {
			type: 'file',
			accept: '.yaml,.yml',
			style: 'display:none;',
			change: function(ev) {
				var file = ev.target.files && ev.target.files[0];
				if (!file) return;
				var reader = new FileReader();
				reader.onload = function() {
					var safeName = file.name.replace(/[^A-Za-z0-9._-]/g, '_');
					concord.writeProfile(safeName, reader.result || '').then(function(res) {
						if (res && res.ok) {
							ui.addNotification(null, E('p', _('已上传配置: %s').format(res.name)), 'info');
							refreshProfiles();
						} else {
							ui.addNotification(null, E('p', (res && res.error) || _('上传失败')), 'danger');
						}
					});
				};
				reader.readAsText(file);
				ev.target.value = '';
			}
		});

		renderProfiles(profileData);

		var localProfilesSection = E('div', { class: 'cbi-section', style: 'margin-top:20px;' }, [
			E('h3', {}, _('本地配置文件 (/etc/concord/profiles)')),
			E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px;' }, [
				E('button', {
					class: 'btn cbi-button-action',
					click: function() {
						ui.showModal(_('更新全部订阅'), [ E('p', { class: 'spinning' }, _('正在更新全部已启用的订阅...')) ]);
						concord.updateSubscription('all').then(function(res) {
							ui.hideModal();
							if (res && res.ok) {
								ui.addNotification(null, E('p', _('全部订阅更新完成！')), 'info');
								window.location.reload();
							} else {
								ui.addNotification(null, E('p', _('部分或全部订阅更新失败，请查看日志')), 'warning');
								refreshProfiles();
							}
						});
					}
				}, _('立即更新全部订阅')),
				E('button', {
					class: 'btn cbi-button-positive',
					click: function() { openEditorModal('', true); }
				}, _('新建配置')),
				E('button', {
					class: 'btn cbi-button-neutral',
					click: function() { fileInput.click(); }
				}, _('上传本地 YAML')),
				E('button', {
					class: 'btn cbi-button-neutral',
					click: refreshProfiles
				}, _('刷新列表')),
				fileInput
			]),
			E('table', { class: 'table' }, [
				E('thead', {}, [
					E('tr', { class: 'tr table-titles' }, [
						E('th', { class: 'th' }, _('文件名')),
						E('th', { class: 'th' }, _('状态')),
						E('th', { class: 'th' }, _('大小')),
						E('th', { class: 'th' }, _('修改时间')),
						E('th', { class: 'th' }, _('操作'))
					])
				]),
				profilesTableBody
			])
		]);

		return m.render().then(function(mapEl) {
			mapEl.appendChild(localProfilesSection);
			return mapEl;
		});
	}
});
