'use strict';
'require view';
'require form';
'require tools.concord as concord';

return view.extend({
	load: function() {
		return concord.listProfiles();
	},

	render: function(profileData) {
		var profiles = (profileData && profileData.profiles) || [];
		var m, s, o;

		m = new form.Map('concord', _('Concord 基础设置'),
			_('配置 Concord 服务的启动参数、内存看门狗、定时任务以及内核更新加速设置。保存并应用后会自动重载服务。'));

		// 1. General config section
		s = m.section(form.NamedSection, 'config', 'config', _('常规设置'));
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', _('启用 Concord'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'profile', _('当前使用的配置文件'));
		if (profiles.length === 0) {
			o.value('default.yaml', 'default.yaml');
		} else {
			profiles.forEach(function(p) {
				o.value(p.name, p.name + ' (' + concord.formatFileSize(p.size) + ')');
			});
		}
		o.rmempty = false;

		o = s.option(form.Flag, 'test_profile', _('启动前校验配置 (concord -t)'));
		o.description = _('强烈建议开启：防止错误配置导致服务反复崩溃或断网。');
		o.default = '1';

		o = s.option(form.ListValue, 'log_level', _('内核日志级别'));
		o.value('silent', 'silent (静默)');
		o.value('error', 'error');
		o.value('warning', 'warning');
		o.value('info', 'info (推荐)');
		o.value('debug', 'debug (排障)');
		o.default = 'info';

		o = s.option(form.Value, 'start_delay', _('开机延迟启动（秒）'));
		o.datatype = 'uinteger';
		o.default = '0';
		o.description = _('旁路由或拨号较慢的环境可设为 5~15 秒，等待网络就绪后再启动。');

		// 2. Memory watchdog
		s = m.section(form.NamedSection, 'config', 'config', _('内存看门狗 (Concord 专属保护)'));
		s.addremove = false;

		o = s.option(form.Flag, 'memory_watchdog', _('启用内存看门狗 (--memory-watchdog)'));
		o.description = _('系统可用内存紧张时自动释放缓存池/降级 MITM，避免软路由发生 OOM。');
		o.default = '1';

		o = s.option(form.Value, 'memory_limit', _('内存上限 (MiB)'));
		o.datatype = 'uinteger';
		o.default = '0';
		o.description = _('0 表示按系统可用内存自动判断（Available 模式）；若填写正整数（如 512）则按 MiB 严格限制进程内存。');

		o = s.option(form.Value, 'memory_safety_margin', _('安全余量 (MiB)'));
		o.datatype = 'uinteger';
		o.default = '0';
		o.description = _('0 使用内核默认值。');

		// 3. Schedules
		s = m.section(form.NamedSection, 'config', 'config', _('定时任务'));
		s.addremove = false;

		o = s.option(form.Flag, 'auto_update_subs', _('定时更新全部订阅'));
		o.default = '0';

		o = s.option(form.Value, 'auto_update_subs_cron', _('订阅更新 Cron 表达式'));
		o.default = '0 3 * * *';
		o.depends('auto_update_subs', '1');
		o.description = _('例如 "0 3 * * *" 表示每天凌晨 3:00 自动更新订阅。');

		o = s.option(form.Flag, 'scheduled_restart', _('定时重启服务'));
		o.default = '0';

		o = s.option(form.Value, 'scheduled_restart_cron', _('定时重启 Cron 表达式'));
		o.default = '0 4 * * *';
		o.depends('scheduled_restart', '1');

		// 4. Core paths & updater
		s = m.section(form.NamedSection, 'core', 'core', _('内核路径与下载加速'));
		s.addremove = false;

		o = s.option(form.Value, 'binary_path', _('Concord 二进制路径'));
		o.default = '/usr/local/bin/concord';
		o.rmempty = false;

		o = s.option(form.Value, 'home_dir', _('运行工作目录 (-d)'));
		o.default = '/etc/concord/run';
		o.rmempty = false;
		o.description = _('存放运行副本、Geo 数据库、Provider 缓存与 Web 面板。请勿使用软链接路径。');

		o = s.option(form.Value, 'github_proxy', _('GitHub 下载加速前缀'));
		o.placeholder = '例如 https://gh-proxy.com';
		o.description = _('留空时若 Concord 正在运行将自动优先通过本机混合代理端口下载；若未启动代理或直连 GitHub 较慢，可填入镜像前缀用于下载内核与面板。');

		o = s.option(form.Flag, 'include_tsnet', _('更新内核时包含 Tailscale 库 (libconcord_tsnet.so)'));
		o.default = '0';
		o.description = _('仅在使用 mesh.tailscale 功能时需要开启；关闭可仅下载单文件内核。');

		return m.render();
	}
});
