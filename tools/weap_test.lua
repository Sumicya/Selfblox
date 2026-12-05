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
--     task.delay 不立刻跑, 排进队列, 到点 (假时钟 W.t) 之后的下一次 C.tick / C.flush 才跑 (真机上也是开火之后 0.4 秒才拍第二张, 120 秒后快照过期)
--     诊断分帧: 开关只登记; 下一帧调一次 getgc; 指纹每帧最多 256 张 (slowClock = 慢机器, 按 5 毫秒收工); 两次 getgc 至少隔 2 秒
--   · 自动补弹: 开关开着 + 游戏存档 (CargoRemote:InvokeServer("flight","save",{state={airborne=…}})) 没说在地面 → 每 3 秒调一次 PlaneNet.Rearm (诊断开着时不调)
--   · getgc 抽风: newCase{ gcEmpty = { 2, 3, 4 } } 让第 2 / 3 / 4 次调用返回空表 (真机 134 第二次诊断就是这样); gcSet = 给回来的是集合不是数组; weird = 带布尔键 / 表键的表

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
	local W = { t = 100, uiLog = {}, rearmResult = true, jsonBad = o.jsonBad == true, pending = {}, gcCalls = 0, slowN = 0, me = { Name = "Aixsca" } }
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
			if W.part then W.part.attrs.Ammo = 1 end -- 部件属性也跟着变
		end
		if m == "InvokeServer" then return W.rearmResult end
	end
	W.RS = newInst(W, "Folder", "ReplicatedStorage")
	W.planeNet = newInst(W, "Folder", "PlaneNet")
	W.designRem = newInst(W, "RemoteEvent", "Design", W.planeNet)
	W.rearmRem = newInst(W, "RemoteFunction", "Rearm", W.planeNet)
	W.weapRem = newInst(W, "RemoteEvent", "Weapons", W.planeNet)
	W.cargoRem = newInst(W, "RemoteFunction", "CargoRemote", W.RS) -- 游戏存飞行存档用 (带 airborne)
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
	if o.attrs then -- 飞机部件属性 (弹药也可能挂在部件上): 诊断要比「开火前后属性变了哪几条」
		W.part = { ClassName = "Part", Name = "Wing", attrs = { Ammo = 2 }, GetAttributes = function(self) return self.attrs end, GetFullName = function(self) return "Plane.Wing" end }
		W.model = { ClassName = "Model", Name = "Plane", GetDescendants = function(self) return { W.part } end }
		W.planes = { { mine = true, model = W.model } }
	end
	if o.big then for i = 1, o.big do W.tables[#W.tables + 1] = { n = i, s = "x" .. i } end end -- 一大堆跟武器无关的表: 指纹要分帧算
	if o.huge then -- 大表套大表 (真机上卡死的主因): 2000 条 + 里面再套 3 层每层 200 条
		local big, cur = { ammo = 1 }, nil
		for i = 1, 2000 do big[i] = i end
		cur = big
		for _ = 1, 3 do
			local sub = {}
			for i = 1, 200 do sub[i] = i end
			cur.sub = sub
			cur = sub
		end
		W.tables[#W.tables + 1] = big
		local wide = { [1] = { ammo = 1 } } -- 一张 4000 条的宽表 (武器字样藏在第 1 条的子表里): 走满 3000 条就收工
		for i = 2, 4000 do wide[i] = i end
		W.tables[#W.tables + 1] = wide
	end
	if o.weird then -- 布尔键 / 表键: 指纹不能因为拼不出键名就整张失败; tostring 会抛错的键: 指纹失败要计数并记下原因
		W.tables[#W.tables + 1] = { [true] = 1, [W.me] = 2, ammo = 3 }
		W.tables[#W.tables + 1] = { [setmetatable({}, { __tostring = function() error("boom") end })] = 1 }
	end
	function W.getgc(inc)
		W.gcCalls += 1
		if o.gcThrowsAt and table.find(o.gcThrowsAt, W.gcCalls) then error("getgc 炸了") end
		if o.gcEmpty and table.find(o.gcEmpty, W.gcCalls) then return {} end -- 真机 134: 第二次诊断 getgc 返回 0 张表
		if not inc then return { 1, "x", true, W.t } end -- 真机: getgc(false) 里一张表都没有
		local t, seen = {}, {} -- 真机: 每张表都是独立的 GC 对象, 嵌套的表也在 getgc 里
		local function add(x)
			if type(x) ~= "table" or seen[x] then return end
			seen[x] = true
			t[#t + 1] = x
			for _, y in pairs(x) do add(y) end
		end
		for _, x in ipairs(W.tables) do add(x) end
		if not o.gcSet then return t end
		local st = {} -- 有的执行器给回来的是集合不是数组
		for _, x in ipairs(t) do st[x] = true end
		return st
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
	"local F, S, W, feature, ownTbl, ncAdd, ncDel, toast, fmt, say, weapStatus, planes, logFns = P.F, P.S, P.W, P.feature, P.ownTbl, P.ncAdd, P.ncDel, P.toast, P.fmt, P.say, nil, P.planes, P.logFns",
	"local RS, Http, warn, os, getgc, task, typeof = P.RS, P.Http, P.warn, P.os, P.getgc, P.task, P.typeof",
	WEAP,
	"return weapStatus",
	"end",
}, "\n")

local function newCase(o)
	local W = newWorld(o)
	local F, S, WUI, FEATS, toasts, warns = {}, {}, {}, {}, {}, {}
	local silencing = false
	local logFns = {} -- 志页那两个录制控件 (探针 / 武器诊断) 要调的函数: 武器段装好往里放
	local curPage
	local function feature(e)
		local k = e.kind or "toggle"
		if k == "page" then curPage = e.id end
		e._page = e.page or curPage -- 真注册表: 页后面的控件都算这一页的 (显式写了 page 的算那一页)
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
	if o and o.noGetgc then getgc = nil elseif o and o.gcThrows then getgc = function() W.gcCalls += 1; error("getgc 炸了") end end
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
		planes = W.planes or {},
		logFns = logFns,
		typeof = myTypeof, -- 假 Instance (带 ClassName 的表) 要让段里认成 Instance
		Http = { JSONDecode = function(_, s) if W.jsonBad then error("bad json") end; return dec(s) end },
		warn = function(s) warns[#warns + 1] = s end,
		os = { clock = function() if o and o.slowClock then W.slowN += 1; return W.t + W.slowN * 0.0004 end; return W.t end }, -- slowClock: 每读一次表过去 0.4 毫秒 (慢机器: 诊断要按时间收工)
		getgc = getgc,
		task = { spawn = function(fn) fn() end, delay = function(d, fn) W.pending[#W.pending + 1] = { at = W.t + d, fn = fn } end },
	})
	-- 「探针」和「武器诊断」是录制件: 真脚本里这两个控件注册在志页 (log 块), 武器段里没有; 按同一份函数补注册, 用例照旧点得到
	feature({ kind = "btn", label = "探针", page = "log", fn = function() logFns.probe() end })
	feature({ key = "wdiag", label = "武器诊断 (开一炮, 看差在哪)", page = "log", set = function(v) return logFns.setWdiag(v) end })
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
	function C.flush() -- 排队中的 task.delay 到点了 (按假时钟 W.t)
		local q, keep = W.pending, {}
		W.pending = {}
		for _, p in ipairs(q) do
			if p.at <= W.t then p.fn() else keep[#keep + 1] = p end
		end
		for _, p in ipairs(keep) do W.pending[#W.pending + 1] = p end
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
	local allOnPlane, nBtn, nLog = true, 0, 0
	for _, e in ipairs(C.FEATS) do
		if e.kind == "page" then if e.id ~= "plane" then allOnPlane = false end
		elseif e._page == "log" then nLog += 1
		elseif e._page ~= "plane" then allOnPlane = false end
		if e.kind == "btn" and e._page == "plane" then nBtn += 1 end
	end
	check("A1 不单独开页: 武器段的控件都落在飞机页 (plane) 上, 搬走的两个 (探针 / 武器诊断) 在志页 (log)", allOnPlane and nLog == 2 and C.feat("weap_title", "text") ~= nil, nLog)
	check("A2 四个开关默认关", F.wmissile == false and F.wammo == false and F.wbomb == false and F.wall == false)
	check("A3 dump weap + tick + 文字行 + 补弹按钮 (探针 搬去志页)", C.feat("weap", "dump") ~= nil and C.feat(nil, "tick") ~= nil and C.feat("weap_status", "text") ~= nil and nBtn == 1, nBtn)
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

do -- getgc 给回来的不是数组 (集合形状) 时, 认表 / 探针 / 诊断照样能用
	local C = newCase({ gcSet = true })
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(160)
	check("B15 getgc 给集合形状: 照样认出自己的活设计表", C.has("weap", "表1 写0 扫1"), table.concat(C.lines("weap"), " | "))
	W.design.radials[1].lostMask = 3
	C.tick()
	check("B16 集合形状: lostMask 照样清掉", W.design.radials[1].lostMask == nil)
	C.btn("探针")
	check("B17 集合形状: 探针照样出数", C.has("weap", "探针 ammo=200 heat=0"), table.concat(C.lines("weap"), " | "):sub(1, 300))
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

print("── R 自动补弹 (开关开着 + 游戏存档没说在地面 → 每 3 秒调一次游戏自己的 Rearm)")
do
	local C = newCase()
	local W = C.W
	C.setToggle("wbomb", true)
	C.run(30) -- 0.5 秒
	check("R1 开关刚开 (还没见过存档): 立刻调一次, 不带参数", #W.rearmRem.calls == 1 and W.rearmRem.calls[1].n == 0 and C.has("weap", "补1"), #W.rearmRem.calls)
	C.run(150) -- 再 2.5 秒
	check("R2 3 秒内不重复调", #W.rearmRem.calls == 1, #W.rearmRem.calls)
	C.run(60) -- 满 3 秒
	check("R3 满 3 秒: 再调一次", #W.rearmRem.calls == 2 and C.has("weap", "补2"), #W.rearmRem.calls)
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = false } }) -- 游戏存档: 在地面
	C.run(600)
	check("R4 游戏说在地面 (airborne=false): 不调", #W.rearmRem.calls == 2, #W.rearmRem.calls)
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = true } }) -- 起飞
	C.run(30)
	check("R5 游戏说在天上: 又调", #W.rearmRem.calls == 3 and C.has("weap", "补3"), #W.rearmRem.calls)
	W.cargoRem:InvokeServer("flight", "clear") -- 这一趟结束: 存档清掉
	C.run(600)
	check("R6 存档清掉 (不知道在不在天上): 照调, 10 秒 3 次", #W.rearmRem.calls == 6, #W.rearmRem.calls)
	check("R7 自动补弹也走钩子: 探针输出记一行, dump 头带上次返回", C.has("weap", "Rearm 调用: InvokeServer 0 个参数") and C.has("weap", "自动补弹上次返回=true"), table.concat(C.lines("weap"), " | "):sub(1, 400))
	C.setToggle("wbomb", false)
	C.run(600)
	check("R8 开关全关: 不再调", #W.rearmRem.calls == 6, #W.rearmRem.calls)
	check("R9 没有 warn", #C.warns == 0, table.concat(C.warns, " | "))
end
do
	local C = newCase({ noPlaneNet = true })
	C.setToggle("wammo", true)
	C.run(300)
	check("R10 PlaneNet 不在: 不炸, 补0", C.has("weap", "补0") and #C.warns == 0, table.concat(C.warns, " | "))
end
do
	local C = newCase()
	C.setToggle("wdiag", true)
	C.setToggle("wammo", true)
	C.run(600)
	check("R11 诊断开着: 不自动补弹 (A / B 之间不混进补弹)", #C.W.rearmRem.calls == 0 and C.F.wdiag == true, #C.W.rearmRem.calls)
end
do
	local C = newCase()
	local W = C.W
	C.setToggle("wammo", true)
	C.run(60 * 200 * 3 + 600) -- 200 来次自动补弹 (600 秒多一点: 浮点累加会让某几次晚一帧)
	local n = 0
	for _, l in ipairs(C.lines("weap")) do if tostring(l):find("Rearm 调用", 1, true) then n += 1 end end
	check("R12 自动补弹 200 来次: 探针输出只记头 3 条 + 每 40 条一条 (8 条), 不刷屏", #W.rearmRem.calls >= 200 and #W.rearmRem.calls <= 205 and n == 8 and C.has("weap", "补" .. #W.rearmRem.calls), #W.rearmRem.calls .. " 次 / " .. n .. " 条")
end
do
	local C = newCase()
	C.W.cargoRem:InvokeServer("flight", "save", { state = { airborne = false } })
	C.setToggle("wall", true)
	C.run(300)
	check("R13 总开关也一样: 地面不补", #C.W.rearmRem.calls == 0 and C.has("weap", "补0"), table.concat(C.lines("weap"), " | "))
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

print("── H 武器诊断 (分帧扫描: 开一炮前后差在哪)")
local function hasA(C) return C.has("weap", "诊断 A: GC 表") end
local function hasB(C) return C.has("weap", "诊断 B") end
local function all(C) return table.concat(C.lines("weap"), " | ") end
local function runUntil(C, fn, maxN) -- 一帧一帧走到 fn() 为真; 跑满 maxN 帧还没成 = -1
	for i = 1, maxN or 1200 do
		C.tick()
		if fn() then return i end
	end
	return -1
end
local function shotA(C) -- 开诊断 → 走到快照 A 拍好; 返回用了几帧
	C.setToggle("wdiag", true)
	return runUntil(C, function() return hasA(C) end)
end
local function shotB(C, ...) -- 开一炮 → 走到报告出来; 返回用了几帧
	C.fire(C.W.weapRem, ...)
	return runUntil(C, function() return C.F.wdiag == false end)
end

do
	local C = newCase()
	local W, F = C.W, C.F
	C.fire(W.designRem, W.json, nil, nil) -- 起飞: 认下自己的设计 (挂点号 4:1 才会算武器字样)
	check("H1 诊断默认关", F.wdiag == false)
	C.setToggle("wdiag", true)
	check("H2 开诊断: 只登记 (这一下不调 getgc, 开关不卡), toast 说开始扫描", F.wdiag == true and W.gcCalls == 0 and C.lastToast():find("开始扫描", 1, true) ~= nil and C.has("weap", "诊断A 等 getgc"), C.lastToast() .. " | gc " .. W.gcCalls)
	C.tick()
	local tA = W.t
	check("H2b 下一帧才调一次 getgc, 然后分帧算指纹", W.gcCalls == 1 and not hasA(C) and C.has("weap", "诊断A "), all(C):sub(1, 200))
	local nA = runUntil(C, function() return hasA(C) end)
	check("H2c 扫完: 快照 A 拍好, toast 报张数 (getgc 只调 1 次)", nA > 0 and W.gcCalls == 1 and C.lastToast():find("拍到", 1, true) ~= nil, C.lastToast())
	check("H3 还没开火: 先列带武器字样的表 (短的在前)", C.has("weap", "  热 ") and C.has("weap", "bomb=2"), all(C):sub(1, 300))
	local gc0 = W.gcCalls
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	check("H4 开火那一刻不拍第二张 (0.4 秒后), 也不调 getgc", not hasB(C) and W.gcCalls == gc0 and F.wdiag == true)
	C.run(20) -- 0.33 秒
	check("H4b 0.4 秒内不开始拍第二张", W.gcCalls == gc0 and C.has("weap", "诊断: 等开炮"), all(C):sub(1, 200))
	while W.t - tA < 1.9 do C.tick() end
	check("H4c 两次 getgc 至少隔 2 秒: 1.9 秒时还没调第二次", W.gcCalls == gc0 and F.wdiag == true, W.gcCalls)
	while W.t - tA < 2.1 do C.tick() end
	check("H4d 过了 2 秒: 调第二次 getgc", W.gcCalls == gc0 + 1, W.gcCalls)
	local nB = runUntil(C, function() return F.wdiag == false end)
	check("H5 第二张拍完 + 比完: 开关自己灭, toast 报变了几张", nB > 0 and F.wdiag == false and C.lastToast():find("开火 bomb 前后变了", 1, true) ~= nil, C.lastToast())
	check("H5b 第二张也只调了 1 次 getgc (全程 2 次)", W.gcCalls == gc0 + 1, W.gcCalls)
	check("H6 弹药数 / 挂点 / 热量 / 设计表 lostMask 都列出来", C.has("weap", "bomb: 2 → 1") and C.has("weap", "4:1: ∅ → true") and C.has("weap", "heat: 0 → 0.7") and C.has("weap", "radials.4.lostMask: ∅ → 1"), all(C):sub(1, 700))
	check("H7 跟武器无关的小数不列; 键没了要列", not C.has("weap", "speed: 100.5 → 101.5") and C.has("weap", "a: 1 → ∅"))
	check("H8 开火没有顶替调用, 没有 warn", #W.weapRem.calls == 1 and #C.warns == 0, table.concat(C.warns, " | "))
	local before = all(C)
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1") -- 诊断关着: 再开一炮不拍
	C.run(60)
	check("H9 诊断关着: 再开火什么都不做", all(C) == before and F.wdiag == false and W.gcCalls == gc0 + 1)
	C.setToggle("wdiag", true)
	local n2 = runUntil(C, function() return W.gcCalls >= gc0 + 2 and hasA(C) end) -- 上一份报告还留在探针输出里, 所以等 getgc 再调一次
	check("H10a 重开诊断: 又拍了一张 A", n2 > 0 and W.gcCalls == gc0 + 2 and F.wdiag == true, `帧 {n2} gc {W.gcCalls}`)
	C.setToggle("wdiag", false)
	local gc1, snap = W.gcCalls, all(C)
	C.fire(W.weapRem, "bomb", 1)
	C.run(200)
	check("H10 手动关掉: 快照丢掉, 之后开火不拍 (探针输出一个字不变, 不再调 getgc)", F.wdiag == false and all(C) == snap and W.gcCalls == gc1 and not tostring(C.lines("weap")[1]):find("诊断", 1, true), `开关 {tostring(F.wdiag)} gc {W.gcCalls}/{gc1} 头行 {tostring(C.lines("weap")[1])}`)
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	C.fire(C.W.weapRem, "flares", 1) -- 干扰弹不算开火
	C.run(90)
	check("H11 干扰弹 / 命中回报不算开火", not hasB(C) and C.F.wdiag == true)
	C.fire(C.W.weapRem, "blast", 1) -- 炸弹炸了之后的回报, 不是开火
	C.run(90)
	check("H12 爆炸回报也不算开火", not hasB(C) and C.F.wdiag == true)
	local n = shotB(C, "launch", 1) -- 真机上还没见过导弹用哪个词: 没见过的首参一律当开火
	check("H13 没见过的首参也当开火 (免得导弹的动词猜错)", n > 0 and C.has("weap", "诊断 B: 开火 launch"))
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	C.W.t += 121 -- 假时钟直接拨 2 分钟
	C.tick() -- task.delay(120) 到点
	check("H14 2 分钟没开火: 快照丢掉, 开关弹回关", C.F.wdiag == false and C.lastToast():find("2 分钟没开火", 1, true) ~= nil, C.lastToast())
	C.fire(C.W.weapRem, "bomb", 1)
	C.run(120)
	check("H15 快照丢了之后开火: 不拍", not hasB(C) and C.F.wdiag == false)
end
do
	local C = newCase({ noGetgc = true })
	C.setToggle("wdiag", true)
	check("H16 没有 getgc: 开关弹回关 + toast", C.F.wdiag == false and C.lastToast():find("getgc", 1, true) ~= nil and #C.warns == 0, C.lastToast())
end
do
	local C = newCase({ gcThrows = true })
	C.setToggle("wdiag", true)
	check("H17a 开诊断不炸: getgc 留到下一帧", C.F.wdiag == true and #C.warns == 0 and C.W.gcCalls == 0, C.lastToast())
	C.tick()
	check("H17 getgc 抛错: 开关弹回关, 有 warn, 不炸", C.F.wdiag == false and C.lastToast():find("getgc", 1, true) ~= nil and #C.warns == 1, C.lastToast() .. " | " .. table.concat(C.warns, " | "))
	C.run(400)
	check("H17b 之后不再重试", C.F.wdiag == false and C.W.gcCalls == 1, C.W.gcCalls)
end
do
	local C = newCase()
	C.W.rearmRem:InvokeServer("slot", 12, true) -- 游戏自己调了一次补弹 (带参数)
	check("H18 游戏自己调 Rearm: 参数记进探针输出", C.has("weap", 'Rearm 调用: InvokeServer 3 个参数 "slot" 12'), all(C))
	C.btn("补弹")
	check("H19 补弹按钮: 也记一行 (0 个参数)", C.has("weap", "Rearm 调用: InvokeServer 0 个参数"))
end

do
	local C = newCase({ gcEmpty = { 1, 3 } }) -- getgc(true) 两次都给空表, getgc(false) 本来就没表
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.tick()
	local t0 = C.W.t
	check("H20 getgc 给空表: 开关留着, 2 秒后再试 (换参数)", C.F.wdiag == true and C.W.gcCalls == 1 and not hasA(C))
	while C.W.t - t0 < 1.9 do C.tick() end
	check("H21 2 秒内不重试", C.F.wdiag == true and C.W.gcCalls == 1, C.W.gcCalls)
	local n = runUntil(C, function() return C.F.wdiag == false end, 600)
	check("H22 连着 4 次空表: 放弃, 开关弹回关, 有 warn", n > 0 and C.F.wdiag == false and C.W.gcCalls == 4 and #C.warns == 1 and C.lastToast():find("4 次给空表", 1, true) ~= nil, C.lastToast() .. " | " .. table.concat(C.warns, " | "))
	C.run(400)
	check("H22b 放弃之后不再调 getgc", C.W.gcCalls == 4, C.W.gcCalls)
end
do
	local C = newCase({ gcEmpty = { 2, 4 } }) -- A 拍到; B 那几次 getgc(true) 给空表 (getgc(false) 本来就没表)
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	check("H25a A 拍好 (getgc 1 次)", C.W.gcCalls == 1, C.W.gcCalls)
	C.fire(C.W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	local n = runUntil(C, function() return C.lastToast():find("第二张没拍到", 1, true) ~= nil end, 900)
	check("H25 第二张 4 次都没拍到: 不出报告, 开关留着, 2 秒后重拍 A", n > 0 and C.F.wdiag == true and not hasB(C) and C.has("weap", "第二张没拍到") and C.W.gcCalls == 5, C.lastToast() .. " | gc " .. C.W.gcCalls)
	local m = runUntil(C, function() return hasA(C) end, 900)
	check("H26 重拍之后: 快照 A 又拍好", m > 0 and C.F.wdiag == true and C.W.gcCalls == 6, C.lastToast() .. " | gc " .. C.W.gcCalls)
	local k = shotB(C, "rockets", 1)
	check("H27 下一炮: 正常出报告", k > 0 and C.F.wdiag == false and C.has("weap", "诊断 B: 开火 rockets"), C.lastToast())
end
do
	local C = newCase({ weird = true, gcSet = true })
	shotA(C)
	check("H28 getgc 给集合形状 / 表里有布尔键和表键: 都拍得到, 原始条数记进探针输出", C.F.wdiag == true and C.has("weap", "getgc 给 ") and C.has("weap", "ammo=3"), all(C):sub(1, 500))
	check("H29 tostring 会抛错的键: 那张表指纹失败, 失败数 + 原因记进探针输出", C.has("weap", "指纹失败 1 个: ") and C.has("weap", "boom"), all(C):sub(1, 300))
end
do
	local C = newCase({ gcEmpty = { 1 }, gcThrowsAt = { 2 } }) -- 第一次空, 2 秒后那次抛错
	C.setToggle("wdiag", true)
	C.tick()
	local n = runUntil(C, function() return C.F.wdiag == false end, 600)
	check("H30 重试时 getgc 抛错: 开关弹回关, 有 warn, 不再重试", n > 0 and C.F.wdiag == false and #C.warns == 1 and C.W.gcCalls == 2 and C.lastToast():find("getgc 不可用", 1, true) ~= nil, C.lastToast() .. " | " .. table.concat(C.warns, " | "))
	C.run(400)
	check("H30b 之后不再调 getgc", C.W.gcCalls == 2, C.W.gcCalls)
end

do
	local C = newCase({ big = 700 })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.tick() -- 这一帧只调 getgc
	local seen = {}
	local n = runUntil(C, function() seen[#seen + 1] = tostring(C.lines("weap")[1]); return hasA(C) end, 60)
	check("H31 表多 (800 来张): 指纹分帧算, 每帧最多 256 张, 状态行能看到进度", n == 4 and seen[1]:find("诊断A 257/", 1, true) ~= nil and seen[2]:find("诊断A 513/", 1, true) ~= nil and C.W.gcCalls == 1, "帧 " .. n .. " | " .. tostring(seen[1]))
	local a, b = all(C):match("诊断 A: GC 表 (%d+) 张 %(getgc 给 (%d+) 个")
	check("H31b 拍到的张数 = getgc 给的表数 (一张没漏)", a ~= nil and a == b, tostring(a) .. " / " .. tostring(b))
end
do
	local C = newCase({ big = 700, slowClock = true }) -- 慢机器: 每次读表 0.4 毫秒
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.tick() -- getgc
	local seen = {}
	local n = runUntil(C, function() seen[#seen + 1] = tostring(C.lines("weap")[1]); return hasA(C) end, 60)
	check("H32 慢机器: 每帧不到 5 毫秒就收工 (这一帧只扫了 208 张, 不是 256)", n == 4 and seen[1]:find("诊断A 209/", 1, true) ~= nil and C.W.gcCalls == 1, "帧 " .. n .. " | " .. tostring(seen[1]))
end
do
	local C = newCase({ big = 700 })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.tick() -- getgc
	C.tick() -- 扫了 256 张, 还没完
	C.fire(C.W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	check("H33 A 还在扫的时候开火: 这一炮不算, toast 提醒", C.lastToast():find("还在扫描", 1, true) ~= nil and C.W.gcCalls == 1, C.lastToast())
	local n = runUntil(C, function() return hasA(C) end, 60)
	C.run(180) -- 3 秒: 不会有第二张
	check("H33b 扫完之后不会补拍第二张 (那一炮已经不算了)", n > 0 and C.F.wdiag == true and not hasB(C) and C.W.gcCalls == 1 and C.has("weap", "诊断: 等开炮"), all(C):sub(1, 200))
	local k = shotB(C, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	check("H33c 扫完再开一炮: 正常出报告", k > 0 and C.F.wdiag == false and C.has("weap", "诊断 B: 开火 bomb"), C.lastToast())
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	C.fire(C.W.weapRem, "bomb", 1) -- 0.4 秒后要拍第二张
	C.setToggle("wdiag", false)
	C.setToggle("wdiag", true)
	local n = runUntil(C, function() return hasA(C) end, 300)
	C.run(120)
	check("H34 排队的「0.4 秒后拍第二张」遇到开关重开: 作废, 不拍", n > 0 and C.F.wdiag == true and not hasB(C) and C.W.gcCalls == 2 and C.has("weap", "诊断: 等开炮"), all(C):sub(1, 200))
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	C.fire(C.W.weapRem, "bomb", 1) -- 0.4 秒后要拍第二张
	C.setToggle("wdiag", false)
	C.setToggle("wdiag", true)
	local late = C.W.pending[#C.W.pending] -- 刚排进去的那条「0.4 秒后拍第二张」
	late.at += 5 -- 假时钟不动, 只把这一条往后推 5 秒: 游戏卡了 5 秒才轮到它 (这时重开的 A 已经拍完, 光靠「A 还在扫」拦不住)
	local function queued() for _, p in ipairs(C.W.pending) do if p == late then return true end end return false end
	local n = runUntil(C, function() return C.has("weap", "诊断: 等开炮") end, 400) -- 重开的 A 拍完了 (dump 是「此刻」的状态: 扫完才回到等开炮)
	C.run(480) -- 8 秒: 迟到的排队调用到了; 没作废的话第二张也该拍完了
	check("H34b 排队的「0.4 秒后拍第二张」迟到了 (游戏卡 5 秒) 又赶上开关重开: 照样作废, 不拍", n > 0 and not queued() and C.F.wdiag == true and not hasB(C) and C.W.gcCalls == 2 and C.has("weap", "诊断: 等开炮"), "帧 " .. n .. " | " .. all(C):sub(1, 200))
end
do
	local C = newCase({ big = 700 })
	C.setToggle("wdiag", true)
	C.tick() -- getgc
	C.tick() -- 扫了 256 张
	C.setToggle("wdiag", false)
	local gc1 = C.W.gcCalls
	C.run(300)
	check("H35 扫到一半手动关掉: 立刻停, 不再调 getgc, 也不再扫", C.F.wdiag == false and C.W.gcCalls == gc1 and not hasA(C) and not tostring(C.lines("weap")[1]):find("诊断", 1, true), all(C):sub(1, 200))
end
do
	local C = newCase({ attrs = true })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	shotA(C)
	check("H37a A 拍好: 飞机属性也拍了一张 (1 条)", C.has("weap", "飞机属性 1 条"), all(C):sub(1, 200))
	shotB(C, "bomb", 1, "mk84", 0, 0, 0, "4:1")
	check("H37 开火前后飞机属性变了: 2 → 1 列出来", C.has("weap", "属性 Plane.Wing.Ammo: 2 → 1") and C.has("weap", "飞机属性变了 1 条"), all(C):sub(1, 600))
end
do
	local C = newCase({ huge = true })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wdiag", true)
	C.tick()
	local n = runUntil(C, function() return hasA(C) end, 60)
	check("H36 大表套大表: 一张表最多走 3000 条 (子表 80 条), 指纹只记条数 + 校验和, 几帧就扫完", n > 0 and n <= 3 and C.has("weap", "热 #2082:") and C.has("weap", "热 #3000:") and #C.warns == 0, "帧 " .. n .. " | " .. all(C):sub(1, 700))
end

print(`weap self-test: {NOK} ok, {NFAIL} FAIL`)
print(NFAIL == 0 and "WEAP_OK" or "WEAP_FAIL")
