-- SPDX-License-Identifier: GPL-2.0-only
-- LuCI menu/ACL entry for the JIDU6J11 tuning page.

module("luci.controller.jidu6j11", package.seeall)

local fs = require "nixio.fs"

function index()
	if not fs.access("/etc/config/jidu6j11") then
		return
	end

	local page = entry({"admin", "system", "jidu6j11"}, firstchild(), _("JIDU6J11 Tweaks"), 60)
	page.dependent = false
	page.acl_depends = { "luci-app-jidu6j11" }

	entry({"admin", "system", "jidu6j11", "general"}, cbi("jidu6j11/general"), _("General"), 10).leaf = true
	entry({"admin", "system", "jidu6j11", "cpu"},     cbi("jidu6j11/cpu"),     _("CPU"),     20).leaf = true
	entry({"admin", "system", "jidu6j11", "network"}, cbi("jidu6j11/network"), _("Network"), 30).leaf = true
	entry({"admin", "system", "jidu6j11", "system"},  cbi("jidu6j11/system"),  _("System"),  40).leaf = true
end