include $(TOPDIR)/rules.mk

PKG_NAME:=smart-routing
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=CC-BY-NC-SA-4.0
# TODO: uncomment and set once the repository is published
# PKG_MAINTAINER:=Max <you@example.com>
# PKG_SOURCE_URL:=https://github.com/<you>/openwrt-smart-routing

include $(INCLUDE_DIR)/package.mk

define Package/smart-routing
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Resilient multi-path routing with path health monitoring
  URL:=https://github.com/manpush/smart_route
  DEPENDS:=+curl +conntrack +nftables
  PKGARCH:=all
endef

define Package/smart-routing/description
  Resilient routing daemon for OpenWrt. Monitors the primary WAN path and
  detects destinations that stop answering (packet loss, upstream outages,
  unstable routes). It verifies those destinations over a backup link and
  pins only the confirmed ones to that backup link. Three-level store:
  probe4 (candidate) -> backup4 (backup link) or dead4 (unreachable on both
  links). Includes a proactive domain list whose resolved addresses prefer
  the backup link via dnsmasq nftset.
endef

define Build/Compile
endef

define Package/smart-routing/conffiles
/etc/config/smart-routing
endef

define Package/smart-routing/install
	$(INSTALL_DIR) $(1)/etc/init.d $(1)/etc/config $(1)/etc/smart-routing
	$(INSTALL_DIR) $(1)/usr/bin $(1)/usr/libexec
	$(INSTALL_BIN) ./files/etc/init.d/sr-policy $(1)/etc/init.d/sr-policy
	$(INSTALL_BIN) ./files/etc/init.d/sr-monitor $(1)/etc/init.d/sr-monitor
	$(INSTALL_BIN) ./files/usr/bin/sr-detect.sh $(1)/usr/bin/sr-detect.sh
	$(INSTALL_BIN) ./files/usr/bin/sr-probe.sh $(1)/usr/bin/sr-probe.sh
	$(INSTALL_BIN) ./files/usr/bin/update-domains.sh $(1)/usr/bin/update-domains.sh
	$(INSTALL_BIN) ./files/usr/bin/sr-sync-cron.sh $(1)/usr/bin/sr-sync-cron.sh
	$(INSTALL_BIN) ./files/usr/libexec/sr-status $(1)/usr/libexec/sr-status
	$(INSTALL_BIN) ./files/usr/libexec/sr-action $(1)/usr/libexec/sr-action
	$(INSTALL_DATA) ./files/etc/config/smart-routing $(1)/etc/config/smart-routing
endef

define Package/smart-routing/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/sr-policy enable
	/etc/init.d/sr-policy start
	/etc/init.d/sr-monitor enable
	/etc/init.d/sr-monitor start
fi
exit 0
endef

define Package/smart-routing/prerm
#!/bin/sh
/etc/init.d/sr-monitor stop 2>/dev/null
/etc/init.d/sr-policy stop 2>/dev/null
exit 0
endef

$(eval $(call BuildPackage,smart-routing))
