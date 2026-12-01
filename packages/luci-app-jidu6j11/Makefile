include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-jidu6j11
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=Jio AX6000 JIDU6J11 project

LUCI_TITLE:=LuCI page for JIDU6J11 tuning
LUCI_DESCRIPTION:=Edit every JIDU6J11 tunable (profiles, CPU, zram, flow offload, logging, crash capture).
LUCI_DEPENDS:=+luci-base +luci-compat +jidu6j11-tweaks

# If your LuCI tree no longer ships the Lua CBI runtime (fully ucode LuCI),
# add +luci-compat to LUCI_DEPENDS above.

# Works both in feeds/luci/applications/ and in package/.
LUCI_MK := $(firstword $(wildcard $(TOPDIR)/feeds/luci/luci.mk $(TOPDIR)/luci.mk ../../luci.mk))
include $(LUCI_MK)

# call BuildPackage - OpenWrt buildroot signature