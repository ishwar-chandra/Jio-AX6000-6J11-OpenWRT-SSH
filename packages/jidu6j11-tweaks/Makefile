include $(TOPDIR)/rules.mk

PKG_NAME:=jidu6j11-tweaks
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=Jio AX6000 JIDU6J11 project

include $(INCLUDE_DIR)/package.mk

define Package/jidu6j11-tweaks
	SECTION:=utils
	CATEGORY:=Utilities
	TITLE:=Configurable defaults and tuning for the Jio AX6000 (JIDU6J11)
	URL:=https://github.com/ishwar-chandra/Jio-AX6000-6J11-OpenWRT-SSH
	DEPENDS:=+zram-swap
endef

define Package/jidu6j11-tweaks/description
 Every tunable for the JIDU6J11 lives in /etc/config/jidu6j11, shipped in
 /rom so a factory reset restores the defaults and a settings-keeping
 sysupgrade preserves the user's values. Nothing is hard-coded: the init
 script reads UCI, a generated sysctl fragment is rewritten on every boot,
 and any option left unset inherits from the active profile and then from
 the 'default' profile.

 The optional cpufreq package (shipped by the JIDU6J11 downstream build) is
 used for profile storage when present; it is not a hard dependency.
endef

define Package/jidu6j11-tweaks/conffiles
/etc/config/jidu6j11
endef

define Build/Compile
endef

define Package/jidu6j11-tweaks/install
	$(CP) ./files/* $(1)/
endef

$(eval $(call BuildPackage,jidu6j11-tweaks))