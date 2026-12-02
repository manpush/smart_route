include $(TOPDIR)/rules.mk

PKG_NAME:=awg-monitor
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=CC-BY-NC-SA-4.0
# TODO: uncomment and set once the repository is published
# PKG_MAINTAINER:=Max <you@example.com>
# PKG_SOURCE_URL:=https://github.com/<you>/openwrt-awg-monitor

include $(INCLUDE_DIR)/package.mk

define Package/awg-monitor
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Smart routing with reactive VPN failover and antizapret list
  URL:=https://github.com/manpush/smart_route
  DEPENDS:=+curl +conntrack +nftables
  PKGARCH:=all
endef

define Package/awg-monitor/description
  Smart routing daemon for OpenWrt. Detects destinations that stop answering
  over the primary WAN (DPI blocks, packet loss), verifies them through a
  VPN tunnel (AmneziaWG), and pins only the confirmed ones to the tunnel.
  Three-level store: suspect4 (candidate) -> blocked4 (tunnel) or dead4
  (unreachable on both). Includes a proactive antizapret domain list whose
  resolved addresses prefer the tunnel via dnsmasq nftset, and per-client
  fixed-route policies (always tunnel / always direct).
endef

define Build/Compile
endef

define Package/awg-monitor/conffiles
/etc/config/awg-monitor
endef

define Package/awg-monitor/install
	$(INSTALL_DIR) $(1)/etc/init.d $(1)/etc/config $(1)/etc/awg-monitor
	$(INSTALL_DIR) $(1)/usr/bin $(1)/usr/libexec
	$(INSTALL_BIN) ./files/etc/init.d/awg-policy $(1)/etc/init.d/awg-policy
	$(INSTALL_BIN) ./files/etc/init.d/awg-monitor $(1)/etc/init.d/awg-monitor
	$(INSTALL_BIN) ./files/usr/bin/awg-detect.sh $(1)/usr/bin/awg-detect.sh
	$(INSTALL_BIN) ./files/usr/bin/awg-probe.sh $(1)/usr/bin/awg-probe.sh
	$(INSTALL_BIN) ./files/usr/bin/update-antizapret.sh $(1)/usr/bin/update-antizapret.sh
	$(INSTALL_BIN) ./files/usr/bin/awg-monitor-sync-cron.sh $(1)/usr/bin/awg-monitor-sync-cron.sh
	$(INSTALL_BIN) ./files/usr/bin/awg-client-sync.sh $(1)/usr/bin/awg-client-sync.sh
	$(INSTALL_BIN) ./files/usr/bin/awg-resolve-ptr.sh $(1)/usr/bin/awg-resolve-ptr.sh
	$(INSTALL_BIN) ./files/usr/libexec/awg-monitor-status $(1)/usr/libexec/awg-monitor-status
	$(INSTALL_BIN) ./files/usr/libexec/awg-monitor-action $(1)/usr/libexec/awg-monitor-action
	$(INSTALL_DATA) ./files/etc/config/awg-monitor $(1)/etc/config/awg-monitor
endef

define Package/awg-monitor/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/awg-policy enable
	/etc/init.d/awg-policy start
	/etc/init.d/awg-monitor enable
	/etc/init.d/awg-monitor start
fi
exit 0
endef

define Package/awg-monitor/prerm
#!/bin/sh
/etc/init.d/awg-monitor stop 2>/dev/null
/etc/init.d/awg-policy stop 2>/dev/null
exit 0
endef

$(eval $(call BuildPackage,awg-monitor))
