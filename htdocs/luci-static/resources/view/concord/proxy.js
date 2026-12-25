'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
		var m, s, o;

		m = new form.Map('concord', _('透明代理设置'),
			_('支持 TUN (Concord 原生 auto-redirect + OpenWrt fw4 适配) 与 TProxy (独立 nftables 表) 双模式，不破坏系统原生 firewall4 配置。'));

		s = m.section(form.NamedSection, 'proxy', 'proxy', _('转发模式'));
		s.addremove = false;

		o = s.option(form.Flag, 'transparent_proxy', _('启用透明代理'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.ListValue, 'proxy_mode', _('透明代理模式'));
		o.value('tun', _('TUN 模式 (auto-redirect + fw4 推荐)'));
		o.value('tproxy', _('TProxy 模式 (nftables 独立表)'));
		o.default = 'tun';
		o.depends('transparent_proxy', '1');
		o.description = _('TUN 模式由 Concord 内核直接管理 nftables auto-redirect 与 OpenWrt fw4 放行；TProxy 模式由插件维护独立 inet concord_tproxy 表（需 kmod-nft-tproxy）。');

		o = s.option(form.ListValue, 'tcp_transparent_proxy_mode', _('TProxy 模式下的 TCP 转发方式'));
		o.value('redirect', _('Redirect (NAT 重定向，性能与兼容性最佳)'));
		o.value('tproxy', _('TProxy (全透明代理)'));
		o.default = 'redirect';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.ListValue, 'udp_transparent_proxy_mode', _('TProxy 模式下的 UDP 转发方式'));
		o.value('tproxy', _('TProxy (代理 UDP 流量)'));
		o.value('off', _('不代理 UDP'));
		o.default = 'tproxy';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Flag, 'ipv4_proxy', _('代理 IPv4 流量'));
		o.default = '1';
		o.depends('transparent_proxy', '1');

		o = s.option(form.Flag, 'ipv6_proxy', _('代理 IPv6 流量'));
		o.default = '1';
		o.depends('transparent_proxy', '1');

		o = s.option(form.Flag, 'lan_proxy', _('代理局域网设备 (LAN)'));
		o.default = '1';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Flag, 'router_proxy', _('代理路由器本机流量'));
		o.default = '1';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Flag, 'bypass_china_mainland_ip', _('nftables 层绕过中国大陆 IP (极速国内直连)'));
		o.default = '0';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });
		o.description = _('开启后将 /etc/concord/china_ip4.txt 加载进 nftables 集合，配合 DNS fake-ip-filter 中的 geosite:cn 使用，国内流量直接走内核转发，大幅降低单臂旁路由 CPU 软中断。');

		// DNS takeover
		s = m.section(form.NamedSection, 'proxy', 'proxy', _('DNS 接管策略'));
		s.addremove = false;

		o = s.option(form.ListValue, 'dns_hijack_mode', _('53 端口 DNS 劫持'));
		o.value('auto', _('自动劫持局域网 53 端口到目标 DNS 端口 (推荐)'));
		o.value('off', _('关闭 53 端口劫持'));
		o.default = 'auto';
		o.depends('transparent_proxy', '1');

		o = s.option(form.Value, 'dns_hijack_port', _('DNS 劫持目标端口'));
		o.datatype = 'port';
		o.placeholder = _('留空默认转发到 Concord DNS (1053)；若配合 AdGuardHome(:53) 去广告请填 53');
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', dns_hijack_mode: 'auto' });

		o = s.option(form.Flag, 'dnsmasq_takeover', _('自动配置 dnsmasq 转发到 Concord DNS'));
		o.default = '0';
		o.description = _('开启后将自动把 dnsmasq 上游指向 Concord DNS 监听端口并关闭重绑定保护，停止 Concord 时自动还原。如局域网设备已直接走 53 劫持可保持关闭。');

		// Access control (TProxy)
		s = m.section(form.NamedSection, 'proxy', 'proxy', _('局域网访问控制 (TProxy 模式)'));
		s.addremove = false;

		o = s.option(form.ListValue, 'access_control_mode', _('访问控制模式'));
		o.value('all', _('代理全部局域网设备'));
		o.value('allow', _('仅代理白名单中的设备'));
		o.value('block', _('绕过黑名单中的设备'));
		o.default = 'all';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.DynamicList, 'acl_ip4', _('IPv4 地址 / 网段列表'));
		o.datatype = 'cidr4';
		o.placeholder = '192.168.1.100';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'allow' });
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'block' });

		o = s.option(form.DynamicList, 'acl_ip6', _('IPv6 地址 / 网段列表'));
		o.datatype = 'cidr6';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'allow' });
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'block' });

		o = s.option(form.DynamicList, 'acl_mac', _('MAC 地址列表'));
		o.datatype = 'macaddr';
		o.placeholder = 'AA:BB:CC:DD:EE:FF';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'allow' });
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy', access_control_mode: 'block' });

		// Advanced routing marks & ports
		s = m.section(form.NamedSection, 'proxy', 'proxy', _('高级防火墙参数'));
		s.addremove = false;

		o = s.option(form.Value, 'proxy_tcp_dport', _('代理 TCP 目标端口范围'));
		o.default = '0-65535';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Value, 'proxy_udp_dport', _('代理 UDP 目标端口范围'));
		o.default = '0-65535';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Value, 'routing_mark', _('出站防环路标记 (routing-mark)'));
		o.default = '0x0162';
		o.description = _('Concord 自身出站流量携带的 fwmark，用于 nftables 跳过防环路。');

		o = s.option(form.Value, 'tproxy_fwmark', _('TProxy 策略路由标记 (fwmark)'));
		o.default = '0x0163';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		o = s.option(form.Value, 'tproxy_table', _('TProxy 策略路由表编号'));
		o.datatype = 'uinteger';
		o.default = '162';
		o.depends({ transparent_proxy: '1', proxy_mode: 'tproxy' });

		return m.render();
	}
});
