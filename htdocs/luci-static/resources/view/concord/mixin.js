'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
		var m, s, o;

		m = new form.Map('concord', _('配置覆写 (Mixin)'),
			_('在启动 Concord 前，自动将以下设置覆写到所选订阅/配置文件中，同时完整保留原配置里的节点、代理组、规则与 MITM 模块。'));

		// 1. General & Ports
		s = m.section(form.NamedSection, 'mixin', 'mixin', _('基础与端口覆写'));
		s.addremove = false;

		o = s.option(form.Flag, 'enable_mixin', _('启用配置覆写'));
		o.default = '1';
		o.rmempty = false;
		o.description = _('关闭后将仅覆写透明代理必须的端口/TUN 及内存看门狗设置，其余全部沿用原 YAML。');

		o = s.option(form.ListValue, 'mode', _('代理模式 (mode)'));
		o.value('rule', _('rule (规则分流)'));
		o.value('global', _('global (全局代理)'));
		o.value('direct', _('direct (全局直连)'));
		o.default = 'rule';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'allow_lan', _('允许局域网连接 (allow-lan)'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'ipv6', _('启用 IPv6'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'unified_delay', _('统一延迟测试 (unified-delay)'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'tcp_concurrent', _('TCP 并发拨号 (tcp-concurrent)'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'store_selected', _('记住手选节点 (profile.store-selected)'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'store_fake_ip', _('持久化 Fake-IP 缓存 (profile.store-fake-ip)'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Flag, 'sniffer_enable', _('启用域名嗅探 (sniffer HTTP/TLS/QUIC)'));
		o.default = '1';
		o.depends('enable_mixin', '1');
		o.description = _('对纯 IP 或内置 DoH 的 App 识别真实域名，防止分流漏判。');

		o = s.option(form.Value, 'mixed_port', _('混合代理端口 (mixed-port)'));
		o.datatype = 'port';
		o.default = '7890';
		o.depends('enable_mixin', '1');

		o = s.option(form.Value, 'redir_port', _('TCP 重定向端口 (redir-port)'));
		o.datatype = 'port';
		o.default = '7891';

		o = s.option(form.Value, 'tproxy_port', _('TProxy 监听端口 (tproxy-port)'));
		o.datatype = 'port';
		o.default = '7892';

		// 2. External controller
		s = m.section(form.NamedSection, 'mixin', 'mixin', _('外部控制面板 API'));
		s.addremove = false;

		o = s.option(form.Value, 'api_listen', _('控制面板监听地址'));
		o.default = '0.0.0.0';
		o.depends('enable_mixin', '1');

		o = s.option(form.Value, 'api_port', _('控制面板端口'));
		o.datatype = 'port';
		o.default = '9090';
		o.depends('enable_mixin', '1');

		o = s.option(form.Value, 'api_secret', _('控制面板访问密钥 (secret)'));
		o.password = true;
		o.default = 'concord-router';
		o.depends('enable_mixin', '1');

		// 3. DNS override
		s = m.section(form.NamedSection, 'mixin', 'mixin', _('DNS 覆写'));
		s.addremove = false;

		o = s.option(form.Flag, 'dns_enable', _('覆写 DNS 配置段'));
		o.default = '1';
		o.depends('enable_mixin', '1');

		o = s.option(form.Value, 'dns_listen', _('DNS 监听地址 (dns.listen)'));
		o.default = '0.0.0.0:1053';
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.ListValue, 'dns_enhanced_mode', _('DNS 增强模式'));
		o.value('fake-ip', 'fake-ip (推荐)');
		o.value('redir-host', 'redir-host');
		o.default = 'fake-ip';
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.Value, 'dns_fake_ip_range', _('Fake-IP 网段'));
		o.default = '198.18.0.1/16';
		o.depends({ enable_mixin: '1', dns_enable: '1', dns_enhanced_mode: 'fake-ip' });

		o = s.option(form.Flag, 'dns_ipv6', _('DNS 返回 IPv6 (AAAA) 记录'));
		o.default = '1';
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.Flag, 'dns_respect_rules', _('DNS 遵循分流规则 (respect-rules)'));
		o.default = '0';
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.TextValue, 'dns_default_nameserver', _('默认解析服务器 (default-nameserver)'));
		o.rows = 2;
		o.default = '223.5.5.5,119.29.29.29';
		o.description = _('逗号或换行分隔，用于解析 DoH/DoT 域名，需为纯 IP。');
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.TextValue, 'dns_nameserver', _('主 DNS 服务器 (nameserver)'));
		o.rows = 3;
		o.default = 'https://dns.alidns.com/dns-query,https://doh.pub/dns-query';
		o.description = _('逗号或换行分隔。');
		o.depends({ enable_mixin: '1', dns_enable: '1' });

		o = s.option(form.TextValue, 'dns_fake_ip_filter', _('Fake-IP 过滤列表 (fake-ip-filter)'));
		o.rows = 3;
		o.description = _('逗号或换行分隔，命中的域名将返回真实 IP。');
		o.depends({ enable_mixin: '1', dns_enable: '1', dns_enhanced_mode: 'fake-ip' });

		// 4. TUN override
		s = m.section(form.NamedSection, 'mixin', 'mixin', _('TUN 参数覆写 (TUN 模式生效)'));
		s.addremove = false;

		o = s.option(form.Value, 'tun_device', _('TUN 网卡名称'));
		o.default = 'concord0';

		o = s.option(form.Value, 'tun_mtu', _('TUN MTU'));
		o.datatype = 'uinteger';
		o.default = '9000';

		o = s.option(form.Flag, 'tun_auto_route', _('自动配置路由 (auto-route)'));
		o.default = '1';

		o = s.option(form.Flag, 'tun_auto_redirect', _('启用 nftables 自动重定向 (auto-redirect)'));
		o.default = '1';
		o.description = _('强烈推荐开启：TCP 流量通过 nftables 直达本地监听器，绕过 TUN 用户态协议栈并自动写入 OpenWrt fw4 放行规则。');

		o = s.option(form.Flag, 'tun_auto_detect_interface', _('自动探测出口网卡 (auto-detect-interface)'));
		o.default = '1';

		o = s.option(form.Flag, 'tun_strict_route', _('严格路由 (strict-route)'));
		o.default = '1';

		o = s.option(form.TextValue, 'tun_dns_hijack', _('DNS 劫持规则 (dns-hijack)'));
		o.rows = 2;
		o.default = 'any:53,tcp://any:53';
		o.description = _('逗号或换行分隔。');

		o = s.option(form.TextValue, 'tun_route_exclude_address', _('路由排除网段 (route-exclude-address)'));
		o.rows = 3;
		o.default = '192.168.0.0/16,10.0.0.0/8,172.16.0.0/12,fc00::/7';
		o.description = _('排除局域网和私有网段，防止旁路由/主路由内网互访环路。');

		return m.render();
	}
});
