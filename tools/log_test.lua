-- SPDX-License-Identifier: GPL-3.0-or-later
-- 「志」页自测: 把 src/features/recorder.luau 的 installRecorder(C) 加载到假环境, 放进一个假环境里跑 (不碰 Roblox, 不读写真文件)。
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

local WRAP = "return function(E)\nlocal C = E\nC.runtimeHooks = { pageInfos = E.pageInfos, dumpNow = E.dumpNow }\nlocal os, game, isfile, readfile, appendfile, writefile, listfiles, delfile = E.os, E.game, E.isfile, E.readfile, E.appendfile, E.writefile, E.listfiles, E.delfile\n" .. LOG .. "\nend"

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
	newSession = function() note("newSession") end,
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
local files = { ["Selfblox_log.txt"] = "OLD_MAIN", ["Selfblox_log_001.txt"] = "OLD_SLICE_1", ["Selfblox_log_002.txt"] = "OLD_SLICE_2", ["Selfblox_log_prev.txt"] = "OLD_PREV", ["Selfblox_log(1).txt"] = "OLD_DUP_MAIN", ["Selfblox_log_001(1).txt"] = "OLD_DUP_SLICE", ["Selfblox_log_001.bak"] = "KEEP_BACKUP" } -- 假文件系统: 路径 → 内容
local failDelete = {}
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
local dumpSig = "sig1"
local planeBody = { "飞机=1", "钉 1" }
local simClock = 0
local F = { rec = true, logdetail = false, logslice = true, logwrite = "overwrite" }
loadstring(WRAP)()({
	feature = function(definition)
		local e = {}; for k, v in pairs(definition) do e[k] = v end
		local k = e.kind or "toggle"
		if k == "toggle" then e._v = e.def == true end
		local n = e.num; e.num = nil
		FEATS[#FEATS + 1] = e
		if n then local companion = { kind = "num", key = n[1], def = n[2], label = n.label, group = e.group, w = e.w, bare = true }; FEATS[#FEATS + 1] = companion end
	end,
	logFns = logFns,
	ncDel = function(id) note("ncDel", id) end,
	dumpNow = function() note("dumpNow") end,
	nn = tonumber,
	S = S, F = F,
	say = function(k, s) said[k] = s; note("say", k) end,
	LOGFILE = "Selfblox_log.txt", PREVLOG = "Selfblox_log_prev.txt", VERSION = "26.12.16.1.168",
	clock = function(h) return h and "12:00:00" or "12:00" end,
	os = { date = function() return "2026-12-05 " end, clock = function() return simClock end },
	Http = { JSONEncode = function(_, t) return '{"rec":' .. tostring(t.rec) .. '}' end },
	saved = { rec = true },
	pageInfos = function() return { "moc 速度=false", "plane 飞机=1" } end,
	dumpKeys = function() return { "plane" } end,
	DUMP = { plane = function() return planeBody, dumpSig end },
	isfile = function(p) return files[p] ~= nil end,
	readfile = function(p) return files[p] or "" end,
	appendfile = function(p, s) files[p] = (files[p] or "") .. s end,
	writefile = function(p, s) files[p] = s end,
	listfiles = function() local out = {}; for p in pairs(files) do out[#out + 1] = p end; return out end,
	delfile = function(p) if failDelete[p] then error("拒绝删除 " .. p) end; if files[p] == nil then error("文件不存在 " .. p) end; files[p] = nil end,
	game = { GetService = function(_, n) if n == "CoreGui" then return nil end end },
	save = function() end, flat = function(v) return v end, text = function() end, btn = function() end, num = function() end, pos = {},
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
local function countOf(s, sub)
	local n, at = 0, 1
	while true do
		local a, b = s:find(sub, at, true)
		if not a then return n end
		n += 1; at = b + 1
	end
end

print("── A 清单: 录制相关的控件都在志页")
do
	local pg
	for _, e in ipairs(FEATS) do if e.kind == "page" then pg = e end end
	check("A1 页行: id=log tab=志", pg ~= nil and pg.id == "log" and pg.tab == "志", pg and pg.id)
	check("写报告已删(无按钮)", feat("写报告") == nil)
	local lw = feat("日志写入")
	check("A2 日志写入: 标准循环钮 覆盖/追加, 默认覆盖, 存盘键 logwrite", lw ~= nil and lw.kind == "cycle" and lw.save == "logwrite" and lw.def == "overwrite" and lw.cycle[1] == "overwrite" and lw.cycle[2] == "append" and lw.text.overwrite == "写入 覆盖" and lw.text.append == "写入 追加", lw and table.concat(lw.cycle, "/"))
	for _,name in ipairs({"重扫","探针","全录","抓界面","发侦听","收侦听","抓GC表","清空记录","自动 5s","上限KB(0自动)"}) do check("无旧控件 "..name,feat(name)==nil) end
	local wd=feat("武器探针"); check("诊断回调",wd.set(true)==true and wd.set("bad")==false)
	take()
	-- 153 自动抓参数: 游戏每发一份设计自动记参数 + 跟上次的差 (不用按按钮)
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -25 }, controls = { { kind = "flap", travel = 0, flapTravel = 60 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	local atxt = files["Selfblox_log.txt"] or ""
	check("B24 新会话: 先重置主日志, 再清旧切片/失败备份, 相似文件名保留", not has(atxt, "OLD_MAIN") and files["Selfblox_log_001.txt"] == nil and files["Selfblox_log_002.txt"] == nil and files["Selfblox_log_prev.txt"] == nil and files["Selfblox_log(1).txt"] == nil and files["Selfblox_log_001(1).txt"] == nil and files["Selfblox_log_001.bak"] == "KEEP_BACKUP", atxt:sub(1, 120))
	check("B25 自动抓参数: 首发写「页面参数(自动)·首次」+ 全量 name = 值 (路径带下标/数字 4 位有效/空表留 {} 行) + 末尾附原始 JSON (参数永不漏)", has(atxt, "页面参数(自动)") and has(atxt, "首次") and has(atxt, "wings[1].wing.rootChord = 6") and has(atxt, "tail.finSweep = 32") and has(atxt, "radials = {}") and has(atxt, "原始 JSON") and has(atxt, '{"rec":'), atxt:sub(-200))
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -20 }, controls = { { kind = "flap", travel = 0, flapTravel = 30 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	logFns.autoParams({ wings = { { wing = { rootChord = 6, sweep = -20 }, controls = { { kind = "flap", travel = 0, flapTravel = 30 } } } }, tail = { finSweep = 32 }, radials = {}, payloadPosition = 0.3889 })
	local atxt2 = files["Selfblox_log.txt"] or ""
	check("B26 自动抓参数: 改了报「跟上次比改 N 处」逐行 old → new; 重发一模一样只留一行", has(atxt2, "跟上次比改 2 处") and has(atxt2, "wings[1].wing.sweep: -25 → -20") and has(atxt2, "wings[1].controls[1].flapTravel: 60 → 30") and has(atxt2, "跟上次一样"), atxt2:sub(-300))
	local cyclic = { name = "cyclic-design" }; cyclic.self = cyclic
	logFns.autoParams(cyclic)
	local atxt3 = files["Selfblox_log.txt"] or ""
	check("B27 循环引用设计表: 有界终止并记录循环标记", has(atxt3, "self = <循环引用>"), atxt3:sub(-160))
	design = { wings = { { wing = { rootChord = 4.95 } } } }
end

print("── C 录制: 开关原样, logTick 照常写盘")
do
	local rec, ld, ls = feat("录制"), feat("录明细"), feat("25MB切片")
	check("C1 录制: 志页只留 KB 行和这个按钮, 默认就开着, every = max(0.2, 间隔)", rec.hidden == nil and rec.save == "rec" and rec.def == true and rec.every() == 0.2, rec.every())
	S.logint = 7; check("C2 录制: 间隔 7 秒时 every = 7", rec.every() == 7)
	check("C3 录明细 / 25MB切片: 存盘键还在, 但志页不再露控件 (hidden), 25MB切片默认开", ld.save == "logdetail" and ls.save == "logslice" and ls.def == true and ld.hidden == true and ls.hidden == true)
	local lw = feat("日志写入")
	check("C3b 写入 覆盖/追加: 志页露着 (藏了就没法追加)", lw ~= nil and lw.hidden == nil and lw.save == "logwrite" and lw.kind == "cycle")
	take()
	rec.loop()
	local txt = files["Selfblox_log.txt"] or ""
	check("C4 第一轮: 写进日志文件 (启动头 + 轮次 + 配置 + 各页状态)", has(txt, "---- Selfblox 26.12.16.1.168 2026-12-05 12:00:00 ----") and has(txt, "[12:00:00] #0") and has(txt, '配置 {"rec":true}') and has(txt, "moc 速度=false") and has(txt, "plane 飞机=1"), txt:sub(1, 200))
	check("C5 第一轮: 状态行只报大小 (KB)", (said.log_status or ""):match("^%d+KB$") ~= nil, said.log_status)
	check("C6 录明细关着: dump 不进日志", not has(txt, "-- plane dump"))
	F.logdetail = true
	ld.set(true)
	rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C7 录明细开: 第二轮把 plane dump 记进去", has(txt, "[12:00:00] #1") and has(txt, "-- plane dump") and has(txt, "  飞机=1") and has(txt, "  钉 1"), txt:sub(-200))
	check("C8 第二轮: 状态行还是只报大小 (KB)", (said.log_status or ""):match("^%d+KB$") ~= nil, said.log_status)
	check("C9 页面状态不变: 第二轮不重复写页面快照", countOf(txt, "moc 速度=false") == 1 and countOf(txt, "plane 飞机=1") == 1)
	take()
	rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C10 飞机 dump 不变: 不重复写同一签名", countOf(txt, "-- plane dump") == 1)
	dumpSig = "sig2"
	rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C11 飞机 dump 签名变化: 写入新快照", countOf(txt, "-- plane dump") == 2)
	take()
	rec.onerr("炸了")
	check("C12 录制出错: onerr 把原因写进状态行", has(said.log_status or "", "记录出错") and has(said.log_status or "", "炸了") and take() == "say|log_status", said.log_status)
	files["Selfblox_log_001.txt"] = "OLD_NEXT_SESSION"
	F.rec = false; rec.set(false)
	F.rec = true; rec.set(true); rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C13 再次开启录制: 重新建立会话并清掉上次切片", has(txt, "---- Selfblox") and not has(txt, "OLD_NEXT_SESSION") and files["Selfblox_log_001.txt"] == nil and has(txt, "旧日志"), said.log_status)
	files["Selfblox_log_002.txt"] = "KEEP_ON_DELETE_FAILURE"
	failDelete["Selfblox_log_002.txt"] = true
	F.rec = false; rec.set(false)
	F.rec = true; rec.set(true); rec.loop()
	check("C14 删除失败: 旧文件保留, 失败原因写进日志文件 (状态行只报 KB)", files["Selfblox_log_002.txt"] == "KEEP_ON_DELETE_FAILURE" and has(files["Selfblox_log.txt"] or "", "失败 1"), said.log_status)
	F.logdetail = false; S.logint = 0.05 -- C2 把间隔改成 7 秒, 这里恢复成 0.05 才能验证 1 秒下限
	local base = countOf(txt, "-- plane 探针")
	F.pfuel = true; simClock = 1.1; dumpSig = "sig3"; planeBody = { "飞机=1", "钉 1", "油箱钉 1" }; rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C15 只开无限油: 不开录明细也自动记录油箱钉子状态", countOf(txt, "-- plane 探针") == base + 1 and has(txt, "油箱钉 1"), txt:sub(-240))
	F.pfuel = false; F.pmaneuver = true; simClock = 2.2; dumpSig = "sig4"; planeBody = { "飞机=1", "钉 1", "活动方向标志候选 (1)" }; rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C16 只开高机动: 自动记录活动方向标志候选", countOf(txt, "-- plane 探针") == base + 2 and has(txt, "活动方向标志候选 (1)"), txt:sub(-240))
	F.pmaneuver = false; F.pguard = true; simClock = 3.3; dumpSig = "sig5"; planeBody = { "飞机=1", "钉 1", "飞机不损坏: true 钩子 1 拦 2 放 3" }; rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C17 只开飞机不损坏: 自动记录 Damage 钩子状态", countOf(txt, "-- plane 探针") == base + 3 and has(txt, "飞机不损坏: true 钩子 1 拦 2 放 3"), txt:sub(-240))
	local planeSamples = countOf(txt, "-- plane 探针")
	simClock = 3.6; dumpSig = "sig6"; rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C18 plane 诊断至少间隔 1 秒, 避免每个日志 tick 重扫 UI", countOf(txt, "-- plane 探针") == planeSamples, tostring(countOf(txt, "-- plane 探针")))
	simClock = 4.4; rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("C19 节流窗口到期后采集恢复", countOf(txt, "-- plane 探针") == planeSamples + 1 and has(txt, "飞机不损坏: true 钩子 1 拦 2 放 3"), tostring(countOf(txt, "-- plane 探针")))
end

print("── D 写入模式: 追加保留旧文件, 覆盖仍重置并清理")
do
	local rec, lw = feat("录制"), feat("日志写入")
	files["Selfblox_log.txt"] = "OLD_MAIN_APPEND"
	files["Selfblox_log_001.txt"] = "OLD_SLICE_APPEND"
	files["Selfblox_log_prev.txt"] = "OLD_PREV_APPEND"
	F.logwrite = "append"; F.rec = false; rec.set(false); F.rec = true; rec.set(true); rec.loop()
	local txt = files["Selfblox_log.txt"] or ""
	check("D1 追加: 新会话头接在旧主日志后面, 不清旧切片/备份", has(txt, "OLD_MAIN_APPEND") and has(txt, "---- Selfblox 26.12.16.1.168") and files["Selfblox_log_001.txt"] == "OLD_SLICE_APPEND" and files["Selfblox_log_prev.txt"] == "OLD_PREV_APPEND" and has(txt, "追加模式"), (said.log_status or "") .. " | " .. txt:sub(1, 120))
	F.logwrite = "overwrite"; lw.set("overwrite"); rec.loop()
	txt = files["Selfblox_log.txt"] or ""
	check("D2 覆盖: 旧主日志消失, 旧切片/备份按现有清理规则删除", not has(txt, "OLD_MAIN_APPEND") and files["Selfblox_log_001.txt"] == nil and files["Selfblox_log_prev.txt"] == nil and has(txt, "---- Selfblox 26.12.16.1.168"), txt:sub(1, 120))
end

print(string.format("log self-test: %d ok, %d FAIL", NOK, NFAIL))
if NFAIL == 0 then print("LOG_OK") end
