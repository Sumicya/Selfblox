-- SPDX-License-Identifier: GPL-3.0-or-later
-- 「志」页自测: 把 selfblox.lua 的「志」段抠出来, 放进一个假环境里跑 (不碰 Roblox, 不读写真文件)。
-- 跑法 (仓库根目录): python3 tools/run_log_test.py [--luau /path/to/luau]
--   runner 把下面那行占位符 (两个 @ 夹着 LOG 的注释) 换成 selfblox.lua 的「志」段 (do -- ═══ 志 … 到它自己的 end), 再用 luau 跑合并出来的临时文件。
--   直接 luau tools/log_test.lua 会在占位符检查那里退出。
-- 查什么: ① 录制相关的控件 (原来散在 机 / 枪 页的那 9 个) 都注册在志页, 而且都真的接到了各自的函数上 (145 起报告按钮只剩「写报告」一个);
--   ② 录制 / 录明细 / 25MB切片 / 间隔 / 上限 这几行没被搬坏: 跑两轮 logTick, 看写进假文件的内容和状态行。
-- 假环境: feature() 只把清单行收下来; logFns 是别的段挂上来的函数 (重扫 / 发侦听 / 收侦听 / 清空记录 / 武器诊断 / 探针), 这里用记调用的桩代替;
--   文件系统是内存里的一张表; pageInfos / dumpKeys / DUMP 给固定内容。
local LOG = [==[
--@@LOG@@
]==]
if not LOG:find('feature{ kind = "page", id = "log"', 1, true) then
	error("这个文件要经 tools/run_log_test.py 合并后再跑 (缺「志」段)")
end

local NAMES = { "feature", "logFns", "ncDel", "dumpNow", "nn", "S", "F", "say", "LOGFILE", "PREVLOG", "VERSION", "clock", "os", "Http",
	"saved", "pageInfos", "dumpKeys", "DUMP", "isfile", "readfile", "appendfile", "writefile", "game", "me", "ownGui", "ROOT" }
local WRAP = "return function(E)\nlocal " .. table.concat(NAMES, ", ") .. " = "
for i, n in ipairs(NAMES) do WRAP ..= (i > 1 and ", " or "") .. "E." .. n end
WRAP ..= "\n" .. LOG .. "\nend"

local calls, FEATS, said = {}, {}, {}
local function note(...) calls[#calls + 1] = table.concat({ ... }, "|") end
local function take() local c = table.concat(calls, ";"); calls = {}; return c end
local logFns = {
	scan = function() note("scan") end,
	setSpy = function(v) note("setSpy", tostring(v)); return v ~= "bad" end,
	setWatch = function(v) note("setWatch", tostring(v)) end,
	clear = function() note("clear") end,
	probe = function() note("probe") end,
	setWdiag = function(v) note("setWdiag", tostring(v)); return v ~= "bad" end,
}
-- 151 抓参数: 假设计表 (跟真机 Design JSON 同形, 改后可置 nil 测「还没抓到」)
local design = {
	wings = {
		{ wing = { rootChord = 4.95, taper = 0.4, sweep = -25 }, controls = { { kind = "aileron", travel = 20 } } },
		{ wing = { rootChord = 3.162 }, controls = {} },
	},
	tail = { finSize = 0.045, finSweep = 32 },
	radials = { { kind = "gun", size = "mg151" } },
	payloadPosition = 0.38894612934496603,
}
logFns.ownDesign = function() return design end
local files = {} -- 假文件系统: 路径 → 内容
-- 149 抓界面的假界面树: PlayerGui > 建造界面 > 零件面板 > (标题/值/隐着的锥形/自家不抓), 外加一个按钮
local function gnode(cls, name, text, vis)
	local g = { ClassName = cls, Name = name, Text = text or "", Visible = vis ~= false,
		AbsolutePosition = { X = 0, Y = 0 }, AbsoluteSize = { X = 100, Y = 20 }, CanvasPosition = { X = 0, Y = 0 }, _kids = {} }
	function g:GetChildren() return self._kids end
	function g:IsA(k)
		if k == "GuiObject" then return self.ClassName ~= "ScreenGui" and self.ClassName ~= "PlayerGui" end
		return self.ClassName == k
	end
	return g
end
local pgGone = false
local pg = gnode("PlayerGui", "PlayerGui")
local screen, panel = gnode("ScreenGui", "建造界面"), gnode("Frame", "零件面板")
local t1, t2, t3 = gnode("TextLabel", "标题", "根和弦"), gnode("TextBox", "值", "4.95 m"), gnode("TextLabel", "锥形", "40%", false)
local own = gnode("TextLabel", "自家", "别抓我")
local btn1 = gnode("TextButton", "镜像", "开启")
panel._kids = { t1, t2, t3, own }; screen._kids = { panel }; pg._kids = { screen, btn1 }
local S = { logint = 0.05, logmax = 0 }
local F = { rec = true, logdetail = false, logslice = true }
loadstring(WRAP)()({
	feature = function(e)
		local k = e.kind or "toggle"
		if k == "toggle" then e._v = e.def == true end
		FEATS[#FEATS + 1] = e
	end,
	logFns = logFns,
	ncDel = function(id) note("ncDel", id) end,
	dumpNow = function() note("dumpNow") end,
	nn = tonumber,
	S = S, F = F,
	say = function(k, s) said[k] = s; note("say", k) end,
	LOGFILE = "Selfblox_log.txt", PREVLOG = "Selfblox_log_prev.txt", VERSION = "26.12.5.2.139",
	clock = function(h) return h and "12:00:00" or "12:00" end,
	os = { date = function() return "2026-12-05 " end, clock = function() return 0 end },
	Http = { JSONEncode = function(_, t) return '{"rec":' .. tostring(t.rec) .. '}' end },
	saved = { rec = true },
	pageInfos = function() return { "moc 速度=false", "plane 飞机=1" } end,
	dumpKeys = function() return { "plane" } end,
	DUMP = { plane = function() return { "飞机=1", "钉 1" }, "sig1" end },
	isfile = function(p) return files[p] ~= nil end,
	readfile = function(p) return files[p] or "" end,
	appendfile = function(p, s) files[p] = (files[p] or "") .. s end,
	writefile = function(p, s) files[p] = s end,
	game = { GetService = function(_, n) if n == "CoreGui" then return nil end end },
	me = { FindFirstChildOfClass = function(_, cls) if cls == "PlayerGui" and not pgGone then return pg end end },
	ownGui = function(g) return g.Name == "自家" end,
	ROOT = nil,
})

local NOK, NFAIL = 0, 0
local function check(name, ok, detail)
	if ok then NOK += 1; print("  ok   " .. name)
	else NFAIL += 1; print("  FAIL " .. name .. (detail ~= nil and ("  → " .. tostring(detail)) or "")) end
end
local function feat(label, key)
	for _, e in ipairs(FEATS) do
		if (key and e.key == key) or (label and e.label == label) then return e end
	end
end
local function has(s, sub) return s:find(sub, 1, true) ~= nil end

print("── A 清单: 录制相关的控件都在志页")
do
	local pg
	for _, e in ipairs(FEATS) do if e.kind == "page" then pg = e end end
	check("A1 页行: id=log tab=志", pg ~= nil and pg.id == "log" and pg.tab == "志", pg and pg.id)
	check("A2 控件个数: 页行 + 原有 7 个 (状态行 / 写报告 / 间隔 / 上限 / 录制 / 录明细 / 25MB切片) + 抓界面 (149) + 抓参数 (151) + 2 个分节标题 + 搬来的 9 个 = 21", #FEATS == 21, #FEATS)
	local moved = { "重扫", "发侦听", "收侦听", "全录", "抓GC表", "自动 5s", "清空记录", "武器诊断 (开一炮, 看差在哪)", "探针" }
	local miss = {}
	for _, l in ipairs(moved) do if not feat(l) then miss[#miss + 1] = l end end
	check("A3 搬来的 9 个控件都在志页的清单里", #miss == 0, table.concat(miss, ","))
	check("A4 两个分节标题", feat(nil, "log_plane_title") ~= nil and feat(nil, "log_probe_title") ~= nil)
	check("A5 状态行 / 写报告 / 间隔 / 上限 还在", feat(nil, "log_status") ~= nil and feat("写报告") ~= nil and feat("间隔s") ~= nil and feat("上限KB(0自动)") ~= nil)
	check("A6 报告按钮只剩 1 个: 「诊断打包」「探针报告」都不在 (145)", feat("诊断打包 (快照→剪贴板)") == nil and feat("探针报告") == nil)
	check("A7 抓界面 在清单里 (149)", feat("抓界面") ~= nil)
	check("A8 抓参数 在清单里 (151)", feat("抓参数") ~= nil)
end

print("── B 接线: 每个控件都调到了它该调的函数")
do
	take()
	feat("重扫").fn(); check("B1 重扫 → scan", take() == "scan")
	feat("写报告").fn(); check("B2 写报告 → 只调 dumpNow (146: 飞机那段出报告时自己会扫, 按钮不再先扫一遍)", take() == "dumpNow")
	feat("清空记录").fn(); check("B3 清空记录 → clear", take() == "clear")
	feat("探针").fn(); check("B4 探针 → probe", take() == "probe")
	take()
	local dumpBtns = {}
	for _, e in ipairs(FEATS) do
		if e.kind == "btn" then e.fn(); if take():find("dumpNow", 1, true) then dumpBtns[#dumpBtns + 1] = e.label end end
	end
	check("B5 全页只有「写报告」一个按钮会出报告 (145: 「诊断打包」「探针报告」删掉)", #dumpBtns == 1 and dumpBtns[1] == "写报告", table.concat(dumpBtns, ","))
	local spy = feat("发侦听")
	check("B6 发侦听: 默认开, 存盘键 pspy", spy.def == true and spy.save == "pspy")
	check("B7 发侦听: set(true) 调 setSpy, 返回值传出去", spy.set(true) == true and take() == "setSpy|true")
	check("B8 发侦听: set 返回 false 时原样传出去 (注册表据此弹回关)", spy.set("bad") == false and take() == "setSpy|bad")
	spy.off(); check("B9 发侦听: off → ncDel(plane)", take() == "ncDel|plane")
	local watch = feat("收侦听")
	check("B10 收侦听: 默认开, 存盘键 pwatch", watch.def == true and watch.save == "pwatch")
	watch.set(true); watch.off(); check("B11 收侦听: set / off 都走 setWatch", take() == "setWatch|true;setWatch|false")
	local pall = feat("全录")
	check("B12 全录: 默认开, 存盘键 pall", pall.def == true and pall.save == "pall")
	pall.set(true); check("B13 全录: set → scan", take() == "scan")
	local pgc = feat("抓GC表")
	check("B14 抓GC表: 默认开, 存盘键 pgc, 没有 set / off", pgc.def == true and pgc.save == "pgc" and pgc.set == nil and pgc.off == nil)
	local auto = feat("自动 5s")
	check("B15 自动 5s: every = 5, 不存盘", auto.every == 5 and auto.save == nil)
	auto.loop(); check("B16 自动 5s: loop → scan", take() == "scan")
	local wd = feat("武器诊断 (开一炮, 看差在哪)")
	check("B17 武器诊断: 整行 (w=1), set 走 setWdiag 并传返回值", wd.w == 1 and wd.set(true) == true and wd.set("bad") == false and take() == "setWdiag|true;setWdiag|bad")
	take()
	local gu = feat("抓界面")
	gu.fn()
	local gtxt = files["Selfblox_log.txt"] or ""
	check("B18 抓界面: 整棵树连文字写进日志 (隐的标 v, 自家的不抓, 每个物件一行带树形缩进)", has(gtxt, "── 界面全抓") and has(gtxt, '"根和弦"') and has(gtxt, '"4.95 m"') and has(gtxt, ' v "40%"') and has(gtxt, '"开启"') and has(gtxt, "  Frame 零件面板") and not has(gtxt, "别抓我"), gtxt:sub(-300))
	check("B19 抓界面: 状态行报物件数 (树里 6 个, 自家 1 个不数), 按一下只说这一句", has(said.log_status or "", "抓界面: 6 个物件") and take() == "say|log_status", said.log_status)
	pgGone = true
	gu.fn()
	check("B20 没有 PlayerGui: 抓界面不炸, 状态行写原因", has(said.log_status or "", "抓界面失败") and has(said.log_status or "", "PlayerGui"), said.log_status)
	pgGone = false
	take()
	local gp = feat("抓参数")
	gp.fn()
	local ptxt = files["Selfblox_log.txt"] or ""
	check("B21 抓参数: 设计表梳成名 = 值写进日志 (路径带下标, 数字 4 位有效, 空表留 {} 行)", has(ptxt, "── 页面参数") and has(ptxt, "wings[1].wing.rootChord = 4.95") and has(ptxt, "wings[1].wing.sweep = -25") and has(ptxt, "wings[1].controls[1].kind = aileron") and has(ptxt, "wings[2].controls = {}") and has(ptxt, "tail.finSweep = 32") and has(ptxt, "radials[1].size = mg151") and has(ptxt, "payloadPosition = 0.3889"), ptxt:sub(-260))
	check("B22 抓参数: 状态行报行数, 按一下只说这一句", has(said.log_status or "", "抓参数: ") and take() == "say|log_status", said.log_status)
	check("B23 抓参数: 末尾附原始 JSON, 参数永不漏", has(ptxt, "原始 JSON") and has(ptxt, '{"rec":'), ptxt:sub(-120))
	local beforeFail = #ptxt
	design = nil
	gp.fn()
	check("B24 还没抓到设计: 不炸, 状态行教怎么办, 日志里也留痕", has(said.log_status or "", "还没抓到设计") and has(said.log_status or "", "滑条") and #files["Selfblox_log.txt"] > beforeFail and has(files["Selfblox_log.txt"], "没抓到设计"), said.log_status)
	-- 153 自动抓参数: 游戏每发一份设计自动记参数 + 跟上次的差 (不用按按钮)
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -25 }, controls = { { kind = "flap", travel = 0, flapTravel = 60 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	local atxt = files["Selfblox_log.txt"] or ""
	check("B25 自动抓参数: 首发写「页面参数(自动)·首次」+ 全量 name = 值 (空表留行)", has(atxt, "页面参数(自动)") and has(atxt, "首次") and has(atxt, "wings[1].wing.rootChord = 6") and has(atxt, "tail.finSweep = 32") and has(atxt, "radials = {}"), atxt:sub(-200))
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -20 }, controls = { { kind = "flap", travel = 0, flapTravel = 30 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -20 }, controls = { { kind = "flap", travel = 0, flapTravel = 30 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	local atxt2 = files["Selfblox_log.txt"] or ""
	check("B26 自动抓参数: 改了报「跟上次比改 N 处」逐行 old → new; 重发一模一样只留一行", has(atxt2, "跟上次比改 2 处") and has(atxt2, "wings[1].wing.sweep: -25 → -20") and has(atxt2, "wings[1].controls[1].flapTravel: 60 → 30") and has(atxt2, "跟上次一样"), atxt2:sub(-300))
	design = { wings = { { wing = { rootChord = 4.95 } } } }
end

print("── C 录制: 开关原样, logTick 照常写盘")
do
	local rec, ld, ls = feat("录制"), feat("录明细"), feat("25MB切片")
	check("C1 录制: 存盘键 rec, every = max(0.2, 间隔)", rec.save == "rec" and rec.every() == 0.2, rec.every())
	S.logint = 7; check("C2 录制: 间隔 7 秒时 every = 7", rec.every() == 7)
	check("C3 录明细 / 25MB切片: 存盘键, 25MB切片默认开且整行", ld.save == "logdetail" and ls.save == "logslice" and ls.def == true and ls.w == 1)
	take()
	rec.loop()
	local txt = files["Selfblox_log.txt"] or ""
	check("C4 第一轮: 写进日志文件 (启动头 + 轮次 + 配置 + 各页状态)", has(txt, "---- Selfblox 26.12.5.2.139 2026-12-05 12:00:00 ----") and has(txt, "[12:00:00] #0") and has(txt, '配置 {"rec":true}') and has(txt, "moc 速度=false") and has(txt, "plane 飞机=1"), txt:sub(1, 200))
	check("C5 第一轮: 状态行 #1 · 明细关", has(said.log_status or "", "#1 · ") and has(said.log_status or "", "简略"), said.log_status)
	check("C6 录明细关着: dump 不进日志", not has(txt, "-- plane dump"))
	F.logdetail = true
	ld.set(true)
	rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C7 录明细开: 第二轮把 plane dump 记进去", has(txt, "[12:00:00] #1") and has(txt, "-- plane dump") and has(txt, "  飞机=1") and has(txt, "  钉 1"), txt:sub(-200))
	check("C8 第二轮: 状态行 #2 · 明细", has(said.log_status or "", "#2 · ") and has(said.log_status or "", "明细"), said.log_status)
	take()
	rec.onerr("炸了")
	check("C9 录制出错: onerr 把原因写进状态行", has(said.log_status or "", "记录出错") and has(said.log_status or "", "炸了") and take() == "say|log_status", said.log_status)
end

print(string.format("log self-test: %d ok, %d FAIL", NOK, NFAIL))
if NFAIL == 0 then print("LOG_OK") end
