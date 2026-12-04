-- SPDX-License-Identifier: GPL-3.0-or-later
-- 飞机页「武器」段自测: 把 selfblox.lua 的武器段抠出来, 放进一个假游戏里跑 (不碰 Roblox, 不发包, 不读文件)。
-- 跑法 (仓库根目录): python3 tools/run_weap_test.py [--luau /path/to/luau]
--   runner 把下面那行占位符 (两个 @ 夹着 WEAP 的注释) 换成 selfblox.lua 里 local function installWeapons() 的函数体
--   (local function 那一行的下一行 → end -- ═══ 武 完 那一行的上一行), 并先核对它在文件里的位置:
--   上一个页是 plane、下一个页是 grab、飞机段里有 weapStatus 的前向声明、end 后面跟着 installWeapons()。
--   直接 luau tools/weap_test.lua 会在占位符检查那里退出。
-- 假游戏:
--   · ReplicatedStorage.PlaneNet.{Design, Rearm} (Design 是 RemoteEvent, Rearm 是 RemoteFunction)
--   · 自己的 Design JSON 走一遍真编码 / 解码 (段里靠 JSON 认自己的设计表)
--   · GC: 自己的活设计表、别人的设计表、三张只差一个字段的同款表、冻结的同款设计表、几张带弹药键的表、噪声表; 表只在 getgc(true) 那份里 (真机上 false 那份一张表都没有)
--   · 名字调用钩子: 假 Remote 的 FireServer / InvokeServer 都过一遍段里登记的 handler (返回值非 nil 才顶替), 再落到假实现上
--   · 武器诊断: PlaneNet.Weapons (开火会让几张表跟着变: 弹药数 / 挂点表 / 机炮热量 / 设计表 lostMask, 外加一张只变小数、跟武器无关的表);
--     task.delay 不立刻跑, 排进队列, 下一次 C.tick / C.flush 才跑 (真机上也是开火之后 0.4 秒才拍第二张)

-- ───────── selfblox.lua 里的原样小工具 (fmt) ─────────
local function myTypeof(v)
	local t = type(v)
	if t == "table" and v.ClassName ~= nil then return "Instance" end
	return t
end
local function fmt(v, depth, lim)
	local t = typeof(v)
	if t == "Instance" then return v:GetFullName()
	elseif t == "string" then return '"' .. v:sub(1, lim or 120) .. '"'
	elseif t == "table" then
		if (depth or 0) >= 3 then return "{…}" end
		local o, maxK = {}, if (lim or 120) > 120 then 32 else 16
		for k, x in next, v do o[#o + 1] = `{tostring(k)}={fmt(x, (depth or 0) + 1, lim)}`; if #o >= maxK then break end end
		return "{" .. table.concat(o, ",") .. "}"
	end
	return tostring(v)
end

-- ───────── 极简 JSON (够这段用: 对象 / 数组 / 字符串 / 数字 / 布尔 / null) ─────────
local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function enc(v)
	local t = type(v)
	if t == "number" then return tostring(v)
	elseif t == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return ESC[c] or string.format("\\u%04x", c:byte()) end) .. '"'
	elseif t == "boolean" then return tostring(v)
	elseif t == "nil" then return "null"
	elseif t == "table" then
		local n = #v
		local isArr = n > 0
		for k in pairs(v) do
			if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then isArr = false; break end
		end
		local parts = {}
		if isArr then
			for i = 1, n do parts[i] = enc(v[i]) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		for k, x in pairs(v) do parts[#parts + 1] = enc(tostring(k)) .. ":" .. enc(x) end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	error("enc: 不支持的类型 " .. t)
end
local function dec(s)
	local i = 1
	local function ws() while i <= #s and s:sub(i, i):match("%s") do i += 1 end end
	local function str()
		i += 1
		local o = {}
		while true do
			local c = s:sub(i, i)
			if c == "" then error("json: 字符串没收尾") end
			i += 1
			if c == '"' then break end
			if c == "\\" then
				local e = s:sub(i, i)
				i += 1
				if e == "n" then o[#o + 1] = "\n" elseif e == "t" then o[#o + 1] = "\t" elseif e == "r" then o[#o + 1] = "\r"
				elseif e == "u" then i += 4; o[#o + 1] = "?"
				else o[#o + 1] = e end
			else
				o[#o + 1] = c
			end
		end
		return table.concat(o)
	end
	local function val()
		ws()
		local c = s:sub(i, i)
		if c == "{" then
			i += 1
			local o = {}
			ws()
			if s:sub(i, i) == "}" then i += 1; return o end
			while true do
				ws()
				local k = str()
				ws()
				i += 1 -- 冒号
				o[k] = val()
				ws()
				local d = s:sub(i, i)
				i += 1
				if d == "}" then break end
				if d ~= "," then error("json: 期望 , 或 } 于 " .. i) end
			end
			return o
		elseif c == "[" then
			i += 1
			local o = {}
			ws()
			if s:sub(i, i) == "]" then i += 1; return o end
			while true do
				o[#o + 1] = val()
				ws()
				local d = s:sub(i, i)
				i += 1
				if d == "]" then break end
				if d ~= "," then error("json: 期望 , 或 ] 于 " .. i) end
			end
			return o
		elseif c == '"' then return str()
		elseif s:sub(i, i + 3) == "true" then i += 4; return true
		elseif s:sub(i, i + 4) == "false" then i += 5; return false
		elseif s:sub(i, i + 3) == "null" then i += 4; return nil
		else
			local m = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
			if not m or #m == 0 then error("json: 认不出的值于 " .. i) end
			i += #m
			return tonumber(m)
		end
	end
	return val()
end
local function deepfreeze(v) -- 真机上的只读表: table.freeze 只冻一层, 嵌套的表要自己再冻
	if type(v) ~= "table" then return v end
	for _, x in pairs(v) do deepfreeze(x) end
	return table.freeze(v)
end
local function deepcopy(v)
	if type(v) ~= "table" then return v end
	local o = {}
	for k, x in pairs(v) do o[k] = deepcopy(x) end
	return o
end

-- ───────── 假游戏 ─────────
local function newInst(W, cls, name, parent)
	local x = { ClassName = cls, Name = name, Parent = nil, _kids = {}, calls = {} }
	function x:FindFirstChild(n)
		for _, c in ipairs(self._kids) do if c.Name == n then return c end end
		return nil
	end
	function x:AddChild(c) c.Parent = self; self._kids[#self._kids + 1] = c; return c end
	if cls == "RemoteEvent" then
		function x:FireServer(...) return W.nc(self, "FireServer", ...) end
	elseif cls == "RemoteFunction" then
		function x:InvokeServer(...) return W.nc(self, "InvokeServer", ...) end
	end
	if parent then parent:AddChild(x) end
	return x
end

local DESIGN = {
	tailArea = 5.879, finArea = 3.33, payload = 160, payloadPosition = 0.17,
	parts = { tailplane = false, wing = true, fuselage = true, fin = false },
	radials = {
		{ kind = "missile", size = "raiju", uid = 50, on = "wing", wing = 2, symmetry = 2, station = 0.72, angle = 0, chord = 0.25, top = true },
		{ kind = "gun", size = "m61", uid = 2, on = "fuselage", symmetry = 1, station = 0.1989, angle = 0, chord = 0.5 },
		{ kind = "gunpod", size = "gpu5", uid = 20, on = "wing", wing = 1, symmetry = 2, station = 0.39, chord = 0.75 },
		{ kind = "bomb", size = "mk84", uid = 30, on = "wing", wing = 1, symmetry = 2, station = 0.5, chord = 0.75 },
		{ kind = "flares", size = "dispenser", flareKind = "large", host = 2, on = "fuselage", symmetry = 2, station = 0.6 },
		{ kind = "airbrake", size = "medium", uid = 9, on = "wing", wing = 1, symmetry = 2, station = 0.39 },
		{ kind = "rocketpod", size = "lau68", uid = 40, on = "wing", wing = 1, symmetry = 2, station = 0.6, chord = 0.5 },
	},
	fuselage = { squareness = 2, length = 16.885, sections = {
		{ kind = "nose", size = "1.25", length = 4.3, fuel = "liquid", cargo = 0, fill = 1 },
		{ kind = "adapter", size = "1.25", length = 4, fuel = "liquid", cargo = 0, doors = "bottom", missile = "aim9l", missiles = 2, uid = 2, fill = 0.4 },
	} },
	wings = { { wing = { tipTwist = 1, sweep = 48 }, mounts = {} } },
}
local OTHER = {
	tailArea = 3.4875, payload = 0,
	radials = { { kind = "missile", size = "aim9x", uid = 7, on = "wing", wing = 1, symmetry = 2, station = 0.4, angle = 0 } },
	fuselage = { sections = { { kind = "nose", size = "1.25", length = 4, fuel = "liquid", cargo = 0, fill = 1 } } },
}

local function newWorld(o)
	o = o or {}
	local W = { t = 100, uiLog = {}, rearmResult = true, jsonBad = o.jsonBad == true, pending = {} }
	local handler
	function W.nc(self, m, ...) -- 名字调用: 先过段里登记的 handler (返回值非 nil 才顶替), 再落到假实现
		if handler and handler.methods[m] then
			local r = table.pack(handler.fn(self, m, ...))
			if r.n > 0 and r[1] ~= nil then return table.unpack(r, 1, r.n) end
		end
		local a = table.pack(...)
		self.calls[#self.calls + 1] = a
		if self.Name == "Weapons" and a[1] == "bomb" then -- 开一炮: 游戏自己的状态跟着变 (诊断要认的就是这些)
			W.stores.bomb = 1 -- 整数
			W.mounts["4:1"] = true -- 新增的键
			W.gunState.heat = 0.7 -- 带武器字样的表里的小数
			W.design.radials[4].lostMask = 1 -- 设计表上多出来的 lostMask
			W.phys.speed = 101.5 -- 跟武器无关的小数: 不该列
			W.noise1.a = nil -- 跟武器无关、键没了: 该列
		end
		if m == "InvokeServer" then return W.rearmResult end
	end
	W.RS = newInst(W, "Folder", "ReplicatedStorage")
	W.planeNet = newInst(W, "Folder", "PlaneNet")
	W.designRem = newInst(W, "RemoteEvent", "Design", W.planeNet)
	W.rearmRem = newInst(W, "RemoteFunction", "Rearm", W.planeNet)
	W.weapRem = newInst(W, "RemoteEvent", "Weapons", W.planeNet)
	if not o.noPlaneNet then W.RS:AddChild(W.planeNet) end
	-- 设计表: 自己发出去的 JSON / 活设计表 / 别人的 / 冻结的同款 (带 lostMask)
	W.json = enc(DESIGN)
	local lost = deepcopy(DESIGN)
	lost.radials[1].lostMask = 3
	W.jsonLost = enc(lost)
	W.jsonOther = enc(OTHER)
	W.design = dec(W.json)
	W.other = dec(W.jsonOther)
	-- 挂点个数一样、只差一个字段的三张 (别人同款挂载 / 换了个型号 / 换了个种类): 都不该认成自己的
	W.twinUid, W.twinSize, W.twinKind = deepcopy(W.design), deepcopy(W.design), deepcopy(W.design)
	for _, r in ipairs(W.twinUid.radials) do if r.uid then r.uid += 1000 end end
	W.twinSize.radials[1].size = "aim9x"
	W.twinKind.radials[1].kind = "bomb"
	W.frozen = deepfreeze(dec(W.jsonLost))
	-- 带弹药键的表 / 噪声
	W.gunState = { ammo = 200, heat = 0, max = 250 }
	W.cfg = { m61 = { ammo = 1200, heat = 0.5 }, aim9x = { speed = 900 } }
	W.misState = { remaining = 2 }
	W.noise1, W.noise2 = { a = 1, b = { c = 2 } }, { count = 3, left = 1, ammo = "满" } -- ammo 不是数字: 探针不该报
	W.stores, W.mounts, W.phys = { bomb = 2, missile = 2, gun = 1200 }, {}, { speed = 100.5 } -- 弹药表 / 挂点表 / 只管速度的表
	W.tables = { W.design, W.other, W.twinUid, W.twinSize, W.twinKind, W.frozen, W.gunState, W.cfg, W.misState, W.noise1, W.noise2, W.stores, W.mounts, W.phys }
	if o.many then for i = 1, 60 do W.tables[#W.tables + 1] = { ammo = i } end end
	function W.getgc(inc)
		if not inc then return { 1, "x", true, W.t } end -- 真机: getgc(false) 里一张表都没有
		local t, seen = {}, {} -- 真机: 每张表都是独立的 GC 对象, 嵌套的表也在 getgc 里
		local function add(x)
			if type(x) ~= "table" or seen[x] then return end
			seen[x] = true
			t[#t + 1] = x
			for _, y in pairs(x) do add(y) end
		end
		for _, x in ipairs(W.tables) do add(x) end
		return t
	end
	W.setHandler = function(h) handler = h end
	W.getHandler = function() return handler end
	return W
end

-- ───────── 把「武」段装进一个函数 (每个用例一份新的局部状态) ─────────
local WEAP = [==[
--@@WEAP@@
]==]
if not WEAP:find("local SUB", 1, true) then
	error("这个文件要经 tools/run_weap_test.py 合并后再跑 (缺「武」段)")
end
local WRAP = table.concat({
	"return function(P)",
	"local F, S, W, feature, ownTbl, ncAdd, ncDel, toast, fmt, say, weapStatus = P.F, P.S, P.W, P.feature, P.ownTbl, P.ncAdd, P.ncDel, P.toast, P.fmt, P.say, nil",
	"local RS, Http, warn, os, getgc, task = P.RS, P.Http, P.warn, P.os, P.getgc, P.task",
	WEAP,
	"return weapStatus",
	"end",
}, "\n")

local function newCase(o)
	local W = newWorld(o)
	local F, S, WUI, FEATS, toasts, warns = {}, {}, {}, {}, {}, {}
	local silencing = false
	local curPage
	local function feature(e)
		local k = e.kind or "toggle"
		if k == "page" then curPage = e.id end
		e._page = curPage -- 真注册表: 页后面的控件都算这一页的
		if k == "toggle" then
			F[e.key] = e.def == true
			WUI[e.key] = function(v, quiet) -- 用例自己翻开关时不算 (那是用例在模拟按钮), 只记段里主动调的
				if not silencing then W.uiLog[#W.uiLog + 1] = { key = e.key, v = v, quiet = quiet } end
			end
		elseif k == "num" then S[e.key] = e.def
		elseif k == "text" then WUI[e.key] = { Text = e.label }
		end
		FEATS[#FEATS + 1] = e
		if e.init then e.init() end -- 真注册表建完控件后调一次
	end
	feature({ kind = "page", id = "plane", tab = "机" }) -- 真文件里武器段在飞机页最后: 这里先把飞机页开好
	local getgc = W.getgc
	if o and o.noGetgc then getgc = nil elseif o and o.gcThrows then getgc = function() error("getgc 炸了") end end
	local st = loadstring(WRAP)()({ -- 先调一次拿到那个函数, 再把假环境喂进去
		F = F, S = S, W = WUI, feature = feature,
		ownTbl = setmetatable({}, { __mode = "k" }),
		ncAdd = function(_, methods, fn)
			if o and o.hookOK == false then return false end
			W.setHandler({ methods = methods, fn = fn })
			return true
		end,
		ncDel = function() W.setHandler(nil) end,
		toast = function(s) toasts[#toasts + 1] = s end,
		fmt = fmt,
		say = function(k, s) if WUI[k] then WUI[k].Text = s end end,
		RS = W.RS,
		Http = { JSONDecode = function(_, s) if W.jsonBad then error("bad json") end; return dec(s) end },
		warn = function(s) warns[#warns + 1] = s end,
		os = { clock = function() return W.t end },
		getgc = getgc,
		task = { spawn = function(fn) fn() end, delay = function(_, fn) W.pending[#W.pending + 1] = fn end },
	})
	local C = { W = W, F = F, S = S, WUI = WUI, FEATS = FEATS, toasts = toasts, warns = warns, weapStatus = st }
	function C.feat(key, kind)
		for _, e in ipairs(FEATS) do
			if (e.key == key or (e.kind == "page" and e.id == key)) and (kind == nil or (e.kind or "toggle") == kind) then return e end
		end
		return nil
	end
	function C.setToggle(key, v) -- 跟真注册表的 toggle 回调一个样: set 返回 false 就弹回关
		local e = C.feat(key, "toggle")
		if not e then error("没有开关 " .. key) end
		F[key] = v
		silencing = true
		if WUI[key] then WUI[key](v, true) end
		silencing = false
		if e.set and e.set(v) == false then
			F[key] = false
			silencing = true
			if WUI[key] then WUI[key](false, true) end
			silencing = false
		end
	end
	function C.btn(label)
		for _, e in ipairs(FEATS) do
			if e.kind == "btn" and e.label == label then
				local b = { Text = e.label }
				e.fn(b)
				return b
			end
		end
		error("没有按钮 " .. label)
	end
	function C.flush() -- 排队中的 task.delay 到点了
		local q = W.pending
		W.pending = {}
		for _, f in ipairs(q) do f() end
	end
	function C.tick(dt)
		dt = dt or 1 / 60
		if #W.pending > 0 then C.flush() end
		for _, e in ipairs(FEATS) do if e.kind == "tick" and e.tick then e.tick(dt) end end
		W.t += dt
	end
	function C.run(n, dt) for _ = 1, n do C.tick(dt) end end
	function C.fire(rem, ...) return W.nc(rem, "FireServer", ...) end
	function C.lines(key)
		local e = C.feat(key, "dump")
		if not e then error("没有 dump " .. key) end
		return e.dump(true)
	end
	function C.has(key, pat)
		for _, l in ipairs(C.lines(key)) do if tostring(l):find(pat, 1, true) then return true end end
		return false
	end
	function C.lastToast() return toasts[#toasts] or "" end
	return C
end

-- ───────── 用例 ─────────
local NOK, NFAIL = 0, 0
local function check(name, ok, detail)
	if ok then NOK += 1; print("  ok   " .. name)
	else NFAIL += 1; print("  FAIL " .. name .. (detail ~= nil and ("  → " .. tostring(detail)) or "")) end
end

print("── A 注册 / 启动")
do
	local C = newCase()
	local W, F = C.W, C.F
	local allOnPlane, nBtn = true, 0
	for _, e in ipairs(C.FEATS) do
		if e.kind == "page" then if e.id ~= "plane" then allOnPlane = false end elseif e._page ~= "plane" then allOnPlane = false end
		if e.kind == "btn" then nBtn += 1 end
	end
	check("A1 不单独开页: 全部控件落在飞机页 (plane) 上", allOnPlane and C.feat("weap_title", "text") ~= nil)
	check("A2 四个开关默认关", F.wmissile == false and F.wammo == false and F.wbomb == false and F.wall == false)
	check("A3 dump weap + tick + 文字行 + 两个按钮 (补弹 / 探针)", C.feat("weap", "dump") ~= nil and C.feat(nil, "tick") ~= nil and C.feat("weap_status", "text") ~= nil and nBtn == 2, nBtn)
	check("A4 四个开关都不存盘", C.feat("wmissile").save == nil and C.feat("wammo").save == nil and C.feat("wbomb").save == nil and C.feat("wall").save == nil)
	check("A5 启动就装上名字调用钩子 (init)", W.getHandler() ~= nil)
	C.run(5)
	check("A6 没开开关: 不扫描, 飞机页状态行什么都不加", C.has("weap", "扫0") and C.weapStatus() == "" and #C.warns == 0, table.concat(C.lines("weap"), " | "))
	C.setToggle("wmissile", true)
	C.run(60)
	check("A7 开了开关: 扫一遍, 飞机页状态行追加 武器: 导弹=true …", C.weapStatus():find("武器: 导弹=true 子弹=false 炸弹=false 设计=未认(起飞一次)", 1, true) ~= nil and C.has("weap", "扫1"), C.weapStatus())
	check("A8 状态文字行每半秒刷新", C.WUI.weap_status.Text:find("表0 写0 扫1", 1, true) ~= nil, C.WUI.weap_status.Text)
end

print("── B 认自己的设计表 / 清 lostMask")
do
	local C = newCase()
	local W = C.W
	check("B1 还没发过 Design: 设计=未认", C.has("weap", "设计=未认"))
	C.setToggle("wmissile", true)
	C.run(3)
	check("B2 开开关后扫一遍: 没认到表", C.has("weap", "表0 写0 扫1"), table.concat(C.lines("weap"), " | "))
	C.fire(W.designRem, W.json, { hostile = false, mode = "chill" }, nil)
	check("B3 发过 Design: 设计=已认 (钩子没顶替这次调用)", C.has("weap", "设计=已认") and #W.designRem.calls == 1)
	C.run(160) -- dirty 之后要等 2.5 秒才重扫
	check("B4 重扫: 只认出自己的活设计表 (别人的 / 只差一个字段的同款 / 冻结的都不认)", C.has("weap", "表1 写0 扫2"), table.concat(C.lines("weap"), " | "))
	W.design.radials[1].lostMask = 3
	W.design.radials[3].lostMask = 3
	W.design.radials[4].lostMask = 1
	W.design.radials[5].lostMask = 3
	W.design.radials[6].lostMask = 3
	W.other.radials[1].lostMask = 3
	W.twinUid.radials[1].lostMask = 3
	W.twinSize.radials[1].lostMask = 3
	W.twinKind.radials[1].lostMask = 3
	C.tick()
	check("B5 导弹 lostMask 清掉", W.design.radials[1].lostMask == nil)
	check("B6 只开导弹: 吊舱 / 炸弹 / 干扰弹 / 减速板 / 别人的都不动", W.design.radials[3].lostMask == 3 and W.design.radials[4].lostMask == 1 and W.design.radials[5].lostMask == 3 and W.design.radials[6].lostMask == 3 and W.other.radials[1].lostMask == 3)
	check("B7 冻结的同款 / 三张只差一个字段的同款都不碰", W.frozen.radials[1].lostMask == 3 and W.twinUid.radials[1].lostMask == 3 and W.twinSize.radials[1].lostMask == 3 and W.twinKind.radials[1].lostMask == 3)
	W.design.fuselage.sections[2].missiles = 0
	W.design.fuselage.sections[2].lostMask = 3
	C.tick()
	check("B7 机身段里的导弹 (只开导弹): missiles 拉回 2, lostMask 清掉", W.design.fuselage.sections[2].missiles == 2 and W.design.fuselage.sections[2].lostMask == nil)
	C.setToggle("wmissile", false)
	W.design.fuselage.sections[2].missiles = 0
	W.design.fuselage.sections[2].lostMask = 3
	C.tick()
	check("B8 导弹关掉: 机身段不再碰", W.design.fuselage.sections[2].missiles == 0 and W.design.fuselage.sections[2].lostMask == 3)
	C.setToggle("wmissile", true)
	W.design.radials[2].lostMask = 1
	C.setToggle("wammo", true)
	C.tick()
	check("B9 开子弹: 机炮 + 吊舱清掉, 炸弹不动", W.design.radials[2].lostMask == nil and W.design.radials[3].lostMask == nil and W.design.radials[4].lostMask == 1)
	C.setToggle("wbomb", true)
	C.tick()
	check("B10 开炸弹: 炸弹清掉", W.design.radials[4].lostMask == nil)
	check("B11 没有 warn", #C.warns == 0, table.concat(C.warns, " | "))
	local old = W.design -- 活表被游戏换了一张
	W.design = dec(W.json)
	W.tables[1] = W.design
	C.run(600) -- 8 秒一次的重扫
	old.radials[1].lostMask = 3
	W.design.radials[1].lostMask = 3
	C.tick()
	check("B12 活表换了一张: 新表清掉, 旧表不再碰", W.design.radials[1].lostMask == nil and old.radials[1].lostMask == 3)
end

do -- 火箭巢 (真机上 133 那架飞机挂的是 lau68, 当时没归任何开关)
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(160)
	W.design.radials[7].lostMask = 3 -- 第 7 个挂点: 火箭巢 lau68 (真机上 133 那架飞机挂的就是它, 当时没归任何开关)
	C.tick()
	check("B13 火箭巢只开导弹: 不动", W.design.radials[7].lostMask == 3)
	C.setToggle("wammo", true)
	C.tick()
	check("B14 火箭巢归子弹: 开子弹就清掉", W.design.radials[7].lostMask == nil)
end

print("── C 总开关")
do
	local C = newCase()
	local F = C.F
	C.setToggle("wall", true)
	check("C1 总开关开: 三个都开", F.wmissile == true and F.wammo == true and F.wbomb == true)
	C.setToggle("wall", false)
	check("C2 总开关关: 三个都关", F.wmissile == false and F.wammo == false and F.wbomb == false)
	C.setToggle("wmissile", true)
	C.setToggle("wammo", true)
	C.setToggle("wbomb", true)
	check("C3 三个都开: 总开关自己亮", F.wall == true)
	C.setToggle("wammo", false)
	check("C4 关掉一个: 总开关自己灭", F.wall == false and F.wmissile == true and F.wbomb == true)
	local nWall, nQuiet = 0, 0
	for _, e in ipairs(C.W.uiLog) do if e.key == "wall" then nWall += 1; if e.quiet then nQuiet += 1 end end end
	check("C5 总开关的按钮只在段里以安静模式跟着翻 (不重入)", nWall == 6 and nQuiet == 6, nWall .. "/" .. nQuiet)
end

print("── D 探针")
do
	local C = newCase()
	check("D1 没点过探针: dump 里没有探针行", not C.has("weap", "探针 "))
	C.btn("探针")
	check("D2 探针: 把带数字弹药键的表各打一行 (非数字的不报)", C.has("weap", "探针 missiles=2") and C.has("weap", "探针 ammo=200 heat=0") and C.has("weap", "探针 ammo=1200 heat=0.5") and not C.has("weap", "ammo=满"), table.concat(C.lines("weap"), " | "))
	check("D3 toast 报行数 (4 张设计表的机身段各 1 + 机炮表 + 配置表)", C.lastToast():find("探针 6 行", 1, true) ~= nil, C.lastToast())
	check("D4 探针不改任何表", C.W.gunState.ammo == 200 and C.W.misState.remaining == 2)
end
do
	local C = newCase({ many = true })
	C.btn("探针")
	local n = 0
	for _, l in ipairs(C.lines("weap")) do if tostring(l):find("探针 ", 1, true) then n += 1 end end
	check("D5 最多 40 行", n == 40, n)
end
do
	local C = newCase({ noGetgc = true })
	C.btn("探针")
	check("D6 没有 getgc: 报出来, 不炸", C.has("weap", "探针 getgc 不可用") and #C.warns == 0)
end

print("── E 补弹按钮")
do
	local C = newCase()
	C.btn("补弹")
	check("E1 补弹: Rearm:InvokeServer() 不带参数调一次", #C.W.rearmRem.calls == 1 and C.W.rearmRem.calls[1].n == 0)
	check("E2 补弹 toast", C.lastToast():find("补弹 →", 1, true) ~= nil, C.lastToast())
end
do
	local C = newCase({ noPlaneNet = true })
	C.btn("补弹")
	check("E3 PlaneNet 还没复制过来: 只提示, 不炸", #C.W.rearmRem.calls == 0 and C.lastToast() == "没有 PlaneNet.Rearm" and #C.warns == 0)
end

print("── F 健壮性")
do
	local C = newCase({ hookOK = false })
	C.setToggle("wmissile", true)
	check("F1 没有 hookmetamethod: 开关弹回关 + toast", C.F.wmissile == false and C.lastToast():find("hookmetamethod", 1, true) ~= nil)
	C.setToggle("wall", true)
	check("F2 总开关同样弹回, 三个都不开", C.F.wall == false and C.F.wammo == false and C.F.wbomb == false)
end
do
	local C = newCase({ noGetgc = true })
	C.setToggle("wmissile", true)
	C.run(5)
	check("F3 没有 getgc: 扫描不炸", C.has("weap", "表0 写0 扫1") and #C.warns == 0)
end
do
	local C = newCase({ jsonBad = true })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(5)
	check("F4 Design JSON 解不开: 不炸, 设计=未认", C.has("weap", "设计=未认") and #C.warns == 0)
end
do
	local C = newCase({ gcThrows = true })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(5)
	check("F5 getgc 抛错: 不炸, 表清空", #C.warns == 0 and C.has("weap", "表0 写0 扫1"), table.concat(C.warns, " | "))
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(60)
	C.fire(C.W.designRem, C.W.json, nil, nil) -- 又发了一次 Design → dirty
	C.run(60)
	check("F6 2.5 秒内不重复扫描", C.has("weap", "扫1"), table.concat(C.lines("weap"), " | "))
	C.run(120)
	check("F7 dirty 之后重新扫描", C.has("weap", "扫2"))
	C.run(600)
	check("F8 之后每 8 秒一遍", C.has("weap", "扫3"))
	C.setToggle("wmissile", false)
	check("F9 全关但扫过: 飞机页状态行照样报", C.weapStatus():find("武器: 导弹=false 子弹=false 炸弹=false", 1, true) ~= nil and C.weapStatus():find("扫3", 1, true) ~= nil, C.weapStatus())
	local e = C.feat("weap_status", "text")
	e.off()
	check("F10 卸载: 撤掉名字调用钩子", C.W.getHandler() == nil and e.init ~= nil)
end

print("── G 认设计表的边界")
do
	local C = newCase()
	C.fire(C.W.designRem, '{"a":1}', nil, nil) -- 不是设计表的 JSON
	check("G1 Design JSON 里没有 radials: 不认成自己的设计", C.has("weap", "设计=未认"))
	C.fire(C.W.designRem, C.W.json, nil, nil)
	check("G2 之后真发了 Design: 认上", C.has("weap", "设计=已认"))
end

print("── H 武器诊断 (开一炮前后差在哪)")
do
	local C = newCase()
	local W, F = C.W, C.F
	C.fire(W.designRem, W.json, nil, nil) -- 起飞: 认下自己的设计 (挂点号 4:1 才会算武器字样)
	check("H1 诊断默认关", F.wdiag == false)
	C.setToggle("wdiag", true)
	check("H2 开诊断: 快照 A 拍好, toast 报张数", F.wdiag == true and C.lastToast():find("拍了", 1, true) ~= nil and C.has("weap", "诊断 A: GC 表"), C.lastToast())
	check("H3 还没开火: 先列带武器字样的表 (短的在前)", C.has("weap", "  热 ") and C.has("weap", "bomb=2"), table.concat(C.lines("weap"), " | "):sub(1, 300))
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	check("H4 开火那一刻不拍第二张 (0.4 秒后)", not C.has("weap", "诊断 B"))
	C.tick()
	check("H5 第二张拍完: 开关自己灭, toast 报变了几张", F.wdiag == false and C.lastToast():find("开火 bomb 前后变了", 1, true) ~= nil, C.lastToast())
	check("H6 弹药数 / 挂点 / 热量 / 设计表 lostMask 都列出来", C.has("weap", "bomb: 2 → 1") and C.has("weap", "4:1: ∅ → true") and C.has("weap", "heat: 0 → 0.7") and C.has("weap", "radials.4.lostMask: ∅ → 1"), table.concat(C.lines("weap"), " | "):sub(1, 700))
	check("H7 跟武器无关的小数不列; 键没了要列", not C.has("weap", "speed: 100.5 → 101.5") and C.has("weap", "a: 1 → ∅"))
	check("H8 开火没有顶替调用, 没有 warn", #W.weapRem.calls == 1 and #C.warns == 0, table.concat(C.warns, " | "))
	local before = table.concat(C.lines("weap"), " | ")
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1") -- 诊断关着: 再开一炮不拍
	C.tick()
	check("H9 诊断关着: 再开火什么都不做", table.concat(C.lines("weap"), " | ") == before and F.wdiag == false)
	C.setToggle("wdiag", true)
	C.setToggle("wdiag", false)
	check("H10 手动关掉: 快照丢掉", F.wdiag == false)
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.fire(C.W.weapRem, "flares", 1) -- 干扰弹不算开火
	C.tick()
	check("H11 干扰弹 / 命中回报不算开火", not C.has("weap", "诊断 B"))
	C.fire(C.W.weapRem, "blast", 1) -- 炸弹炸了之后的回报, 不是开火
	C.tick()
	check("H12 爆炸回报也不算开火", not C.has("weap", "诊断 B"))
	C.fire(C.W.weapRem, "launch", 1) -- 真机上还没见过导弹用哪个词: 没见过的首参一律当开火
	C.tick()
	check("H13 没见过的首参也当开火 (免得导弹的动词猜错)", C.has("weap", "诊断 B: 开火 launch"))
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.W.t += 121 -- 假时钟直接拨 2 分钟
	C.flush()
	check("H14 2 分钟没开火: 快照丢掉, 开关弹回关", C.F.wdiag == false and C.lastToast():find("2 分钟没开火", 1, true) ~= nil, C.lastToast())
	C.fire(C.W.weapRem, "bomb", 1)
	C.flush()
	check("H15 快照丢了之后开火: 不拍", not C.has("weap", "诊断 B"))
end
do
	local C = newCase({ noGetgc = true })
	C.setToggle("wdiag", true)
	check("H16 没有 getgc: 开关弹回关 + toast", C.F.wdiag == false and C.lastToast():find("getgc", 1, true) ~= nil and #C.warns == 0, C.lastToast())
end
do
	local C = newCase({ gcThrows = true })
	C.setToggle("wdiag", true)
	check("H17 getgc 抛错: 开关弹回关, 不炸", C.F.wdiag == false and C.lastToast():find("getgc", 1, true) ~= nil and #C.warns == 0, C.lastToast() .. " | " .. table.concat(C.warns, " | "))
end
do
	local C = newCase()
	C.W.rearmRem:InvokeServer("slot", 12, true) -- 游戏自己调了一次补弹 (带参数)
	check("H18 游戏自己调 Rearm: 参数记进探针输出", C.has("weap", 'Rearm 调用: InvokeServer 3 个参数 "slot" 12'), table.concat(C.lines("weap"), " | "))
	C.btn("补弹")
	check("H19 补弹按钮: 也记一行 (0 个参数)", C.has("weap", "Rearm 调用: InvokeServer 0 个参数"))
end

print(`weap self-test: {NOK} ok, {NFAIL} FAIL`)
print(NFAIL == 0 and "WEAP_OK" or "WEAP_FAIL")
