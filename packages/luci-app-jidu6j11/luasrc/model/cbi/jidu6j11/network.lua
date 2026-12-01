-- SPDX-License-Identifier: GPL-2.0-only
-- zram swap and firewall flow offloading.

local sys = require "luci.sys"

local m, s, o

m = Map("jidu6j11", translate("JIDU6J11 Tweaks: Network"),
	translate("zram swap and firewall flow offloading."))

m.apply_on_parse = true
m.on_after_commit = function()
	sys.call("/etc/init.d/jidu6j11 reload >/dev/null 2>&1")
end

s = m:section(NamedSection, "zram", "zram", translate("zram swap"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "size_percent", translate("Size (% of RAM)"))
o.default = "50"
o.datatype = "range(1,200)"

o = s:option(Value, "size_mb", translate("Size (MiB, overrides percent if > 0)"))
o.default = "0"
o.datatype = "uinteger"

o = s:option(ListValue, "compressor", translate("Compressor"))
o:value("lz4",   translate("lz4 (fastest, lowest CPU)"))
o:value("lz4hc", translate("lz4hc (balanced)"))
o:value("zstd",  translate("zstd (best ratio, highest CPU)"))
o.default = "lz4"

s = m:section(NamedSection, "flow", "flow", translate("Flow offloading"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(Flag, "offload", translate("Software flow offloading"))
o.default = "1"
o.description = translate("Bypasses the normal packet path for established flows. " ..
	"Turn this off if you enable SQM, because SQM needs to see every packet.")

o = s:option(Flag, "offload_hw", translate("Hardware flow offloading"))
o.default = "0"
o.description = translate("Requires NSS firmware, which this image does not ship yet.")

return m