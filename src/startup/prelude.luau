local function installPrelude(C)
	local opt, F = C.opt, C.F
local only = opt("only", nil) -- _G.SB.only = {"moc","sibs"} 只装一部分
local function wanted(id) return type(only) ~= "table" or table.find(only, id) ~= nil end
-- 显示叠层独立于页签；保留旧配置及 only 中的 hud 模块名。
F.stats, F.arrow, F.esp = opt("stats", true), opt("arrow", true), opt("esp", true)
	C.wanted = wanted
end
installPrelude(C)
