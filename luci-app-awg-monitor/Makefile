include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-awg-monitor
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=CC-BY-NC-SA-4.0
PKG_MAINTAINER:=Max

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-awg-monitor
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI interface for awg-monitor smart routing
  URL:=https://github.com/manpush/smart_route
  DEPENDS:=+luci-base +awg-monitor
  PKGARCH:=all
endef

define Package/luci-app-awg-monitor/description
  Web UI for the awg-monitor smart routing daemon. Provides a status panel
  (VPN state + set counters), live view/edit of the nft sets, per-client
  fixed-route policy table, full UCI configuration, and action buttons.
endef

define Build/Compile
endef

define Package/luci-app-awg-monitor/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/awg-monitor.js \
		$(1)/www/luci-static/resources/view/awg-monitor.js
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-awg-monitor.json \
		$(1)/usr/share/luci/menu.d/luci-app-awg-monitor.json
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-awg-monitor.json \
		$(1)/usr/share/rpcd/acl.d/luci-app-awg-monitor.json
endef

define Package/luci-app-awg-monitor/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
exit 0
endef

$(eval $(call BuildPackage,luci-app-awg-monitor))
