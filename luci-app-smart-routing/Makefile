include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-smart-routing
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=CC-BY-NC-SA-4.0
PKG_MAINTAINER:=Max

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-smart-routing
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI interface for smart-routing resilient routing
  URL:=https://github.com/manpush/smart_route
  DEPENDS:=+luci-base +smart-routing
  PKGARCH:=all
endef

define Package/luci-app-smart-routing/description
  Web UI for the smart-routing resilient routing daemon. Provides a status
  panel (backup link state + set counters), full UCI configuration for the
  reactive layer / domain list / storage, and action buttons (refresh list,
  reset sets, restart daemon).
endef

define Build/Compile
endef

define Package/luci-app-smart-routing/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/smart-routing.js \
		$(1)/www/luci-static/resources/view/smart-routing.js
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-smart-routing.json \
		$(1)/usr/share/luci/menu.d/luci-app-smart-routing.json
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-smart-routing.json \
		$(1)/usr/share/rpcd/acl.d/luci-app-smart-routing.json
endef

define Package/luci-app-smart-routing/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
exit 0
endef

$(eval $(call BuildPackage,luci-app-smart-routing))
