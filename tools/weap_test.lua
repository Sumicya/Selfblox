-- SPDX-License-Identifier: GPL-3.0-or-later
-- 飞机页「武器」段自测: 把 selfblox.lua 的武器段抠出来, 放进一个假游戏里跑 (不碰 Roblox, 不发包, 不读文件)。
-- 跑法 (仓库根目录): python3 tools/run_weap_test.py [--luau /path/to/luau]
--   runner 把下面那行占位符 (两个 @ 夹着 WEAP 的注释) 换成 selfblox.lua 的武器段 (do -- ═══ 武 … 到 end -- ═══ 武 完),
--   并先核对它在文件里的位置: 上一个页是 plane、下一个页是 grab、飞机段里有 weapStatus 的前向声明。
--   直接 luau tools/weap_test.lua 会在占位符检查那里退出。
-- 假游戏:
--   · 一架自己的飞机 (PlaneBuilderPlane) + 武器部件 (Missile / Gun / Bomb / FlareDispenser / Part_pylon), 一个 PlayerGui 里的飞行界面
--   · ReplicatedStorage.PlaneNet.{Design, Weapons, Rearm} + PlaneBuilder 里的武器模块 (Missiles / Gunnery / Bombs / Weapons, 另有不相干的 WingBuilder)
--   · GC: 自己的活设计表、别人的设计表、冻结的同款设计表、孤儿 radial 表、几张武器状态表、一张武器配置表、噪声表
--     (另有一张型号不在名单里的炸弹表 = 只能靠表自己的 kind 认; 一张火箭巢表 = 只报不钉)
--     (真机上 getgc(false) 那份里没有表, 所以假 getgc 也一样: 表只在 true 那份里)
--   · 自己的 Design JSON 走一遍真编码 / 解码 (段里靠 JSON 认自己的设计表), 别人广播回来的那份带 lostMask
--   · 名字调用钩子: 假 Remote 的 FireServer / InvokeServer 都过一遍段里登记的 handler, 再落到假实现上

-- ───────── selfblox.lua 里的原样小工具 (fmt / nn / hint) ─────────
local function myTypeof(v)
	local t = type(v)
	if t == "table" and v.ClassName ~= nil then return "Instance" end
	return t
end
local function nn(v) return tonumber(v) or 0 end
local function hint(name, list) name = name:lower(); for _, h in ipairs(list) do if name:find(h, 1, true) then return h end end; return nil end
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
local function signal()
	local s = { h = {} }
	function s:Connect(fn) self.h[#self.h + 1] = fn; return { Connected = true, Disconnect = function() end } end
	function s:Fire(...) for _, fn in ipairs(self.h) do fn(...) end end
	return s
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
	local W = { t = 100, conns = 0, uiLog = {}, decompiles = {}, ups = setmetatable({}, { __mode = "k" }), mods = {}, loaded = {}, rearmResult = true, jsonBad = o.jsonBad == true }
	local handler
	local function newInst(cls, name, parent)
		local x = { ClassName = cls, Name = name, Parent = nil, _kids = {}, _attrs = {}, Transparency = 0, CanCollide = true, Anchored = false, calls = {} }
		function x:IsA(c)
			if c == self.ClassName then return true end
			if c == "LuaSourceContainer" and self.ClassName == "ModuleScript" then return true end
			if c == "BasePart" and self.ClassName == "Part" then return true end
			if c == "ValueBase" and self.ClassName == "IntValue" then return true end
			return false
		end
		function x:GetFullName()
			local parts, p = { self.Name }, self.Parent
			while p do table.insert(parts, 1, p.Name); p = p.Parent end
			return table.concat(parts, ".")
		end
		function x:FindFirstChild(n, recursive)
			for _, c in ipairs(self._kids) do
				if c.Name == n then return c end
				if recursive then
					local r = c:FindFirstChild(n, true)
					if r then return r end
				end
			end
			return nil
		end
		function x:GetChildren() local t = {}; for i, c in ipairs(self._kids) do t[i] = c end; return t end
		function x:GetDescendants()
			local t = {}
			local function walk(p) for _, c in ipairs(p._kids) do t[#t + 1] = c; walk(c) end end
			walk(self)
			return t
		end
		function x:GetAttributes() return self._attrs end
		function x:AddChild(c) c.Parent = self; self._kids[#self._kids + 1] = c; return c end
		if cls == "RemoteEvent" then
			x.OnClientEvent = signal()
			function x:FireServer(...) return W.nc(self, "FireServer", ...) end
		elseif cls == "RemoteFunction" then
			function x:InvokeServer(...) return W.nc(self, "InvokeServer", ...) end
		end
		if parent then parent:AddChild(x) end
		return x
	end
	function W.nc(self, m, ...) -- 名字调用: 先过段里登记的 handler (返回值非 nil 才顶替), 再落到假实现
		if handler and handler.methods[m] then
			local r = table.pack(handler.fn(self, m, ...))
			if r.n > 0 and r[1] ~= nil then return table.unpack(r, 1, r.n) end
		end
		local a = table.pack(...)
		self.calls[#self.calls + 1] = a
		if m == "InvokeServer" then return W.rearmResult end
	end
	W.newInst = newInst
	W.RS = newInst("ReplicatedStorage", "ReplicatedStorage", nil)
	W.workspace = newInst("Folder", "Workspace", nil)
	W.planeNet = newInst("Folder", "PlaneNet", nil)
	W.designRem = newInst("RemoteEvent", "Design", W.planeNet)
	W.weaponsRem = newInst("RemoteEvent", "Weapons", W.planeNet)
	W.rearmRem = newInst("RemoteFunction", "Rearm", W.planeNet)
	if not o.noPlaneNet then W.RS:AddChild(W.planeNet) end
	W.otherRem = newInst("RemoteEvent", "Design", W.RS) -- 不在 PlaneNet 下的同名 Remote: 不该理
	W.pb = newInst("Folder", "PlaneBuilder", W.RS)
	W.modMissiles = newInst("ModuleScript", "Missiles", W.pb)
	W.modGunnery = newInst("ModuleScript", "Gunnery", W.pb)
	W.modBombs = newInst("ModuleScript", "Bombs", W.pb)
	W.modWeapons = newInst("ModuleScript", "Weapons", W.pb)
	newInst("ModuleScript", "WingBuilder", W.pb) -- 不在武器模块名单里
	-- 飞机 + 武器部件
	W.plane = newInst("Model", "PlaneBuilderPlane", W.workspace)
	W.plane._attrs.uid = 1
	W.partMissile = newInst("Part", "Missile", W.plane)
	W.partMissile._attrs.uid = 50
	newInst("Part", "Missile", W.plane)
	W.partGun = newInst("Part", "Gun", W.plane)
	W.partGun._attrs.uid = 2
	local ammoVal = newInst("IntValue", "Ammo", W.partGun)
	ammoVal.Value = 120
	W.partBomb = newInst("Part", "Bomb", W.plane)
	W.partFlare = newInst("Part", "FlareDispenser", W.plane)
	W.pylonPart = newInst("Part", "Part_pylon", W.plane)
	W.partRocket = newInst("Part", "RocketPod", W.plane)
	newInst("Part", "Fuselage", W.plane)
	-- 界面
	W.pg = newInst("ScreenGui", "PlaneFlightHud", nil)
	local hud = newInst("Frame", "Hud", W.pg)
	local strike = newInst("TextLabel", "Strike", hud)
	strike.Text, strike.Visible = "Strike", true
	local holds = newInst("TextLabel", "Holds", hud)
	holds.Text, holds.Visible = "HOLD", true
	local fuel = newInst("TextLabel", "Fuel", hud)
	fuel.Text, fuel.Visible = "50%", true
	local other = newInst("Frame", "Other", W.pg)
	local thing = newInst("TextLabel", "Thing", other)
	thing.Text, thing.Visible = "x", true
	local hidden = newInst("TextLabel", "Lock", hud)
	hidden.Text, hidden.Visible = "LOCK", false
	W.me = { UserId = 572179737, Name = "Ghost" }
	function W.me:FindFirstChildOfClass(cls) if cls == "PlayerGui" then return W.pg end; return nil end
	function W.me:GetAttribute(n) if n == "FlightParts" then return "engine:merlin1d,radial:gun:mg151,radial:missile:aim9b,radial:bomb:an_m64" end; return nil end
	-- 设计表
	W.json = enc(DESIGN)
	local lost = deepcopy(DESIGN)
	lost.radials[1].lostMask = 3
	W.jsonLost = enc(lost)
	W.jsonOther = enc(OTHER)
	W.design = dec(W.json)
	W.other = dec(W.jsonOther)
	W.frozen = deepfreeze(dec(W.jsonLost))
	W.orphan = deepcopy(W.design.radials[1])
	W.orphan.lostMask = 3
	-- 武器状态表 / 配置表 / 噪声
	W.misState = { radial = W.design.radials[1], remaining = 2 }
	W.gunState = { gun = W.partGun, ammo = 200, heat = 0, max = 250 }
	W.bombState = { bomb = W.partBomb, charges = 4 }
	W.flareState = { dispenser = W.partFlare, charges = 12 }
	W.cfg = { m61 = { ammo = 1200, heat = 0.5 }, aim9x = { speed = 900 } }
	W.kindState = { kind = "bomb", size = "qqq_unknown", pylon = W.pylonPart, charges = 2 } -- 型号不在名单里, 引用的部件 (挂架) 也定不了哪一路: 只能靠 kind 认
	W.rocketState = { kind = "rocketpod", pod = W.partRocket, charges = 5 } -- 火箭巢: 只报不钉
	W.noise1, W.noise2 = { a = 1, b = { c = 2 } }, { count = 3, left = 1 }
	-- 武器模块: Missiles.fire 的 upvalue 里藏着导弹余量
	W.modState = { radial = W.design.radials[1], stock = 3 }
	local modState = W.modState
	local function fire() return modState end
	W.ups[fire] = { { "modState", modState } }
	W.mods[W.modMissiles] = { fire = fire, cfg = { aim9x = { speed = 900 } } }
	W.mods[W.modGunnery] = { shoot = function() end }
	W.mods[W.modBombs] = { drop = function() end }
	W.mods[W.modWeapons] = { kinds = { "m61", "aim9x" } }
	W.loaded = { W.modMissiles, W.modGunnery, W.modBombs }
	W.loadedSet = { [W.modMissiles] = true, [W.modGunnery] = true, [W.modBombs] = true }
	W.tables = { W.design, W.other, W.frozen, W.orphan, W.misState, W.gunState, W.bombState, W.flareState, W.cfg, W.kindState, W.rocketState, W.noise1, W.noise2 }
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
	W.debug = {
		getupvalue = function(f, i)
			local u = W.ups[f]
			if not u or not u[i] then return nil end
			return u[i][1], u[i][2]
		end,
		getinfo = function() return { short_src = "[mock]", linedefined = 1 } end,
	}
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
	"local F, S, W, feature, ownTbl, ncAdd, ncDel, toast, fmt, nn, on, hint, say, clock, weapStatus = P.F, P.S, P.W, P.feature, P.ownTbl, P.ncAdd, P.ncDel, P.toast, P.fmt, P.nn, P.on, P.hint, P.say, P.clock, nil",
	"local me, workspace, RS, Http, warn, os, getgc, typeof, require, task = P.me, P.workspace, P.RS, P.Http, P.warn, P.os, P.getgc, P.typeof, P.require, P.task",
	"local decompile, getscriptbytecode, getloadedmodules, hookfunction, debug = P.decompile, P.getscriptbytecode, P.getloadedmodules, P.hookfunction, P.debug",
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
	local decompile, getloadedmodules -- 执行器没有 decompile / getloadedmodules 的场合
	if not (o and o.decompile == false) then
		decompile = function(m)
			W.decompiles[m] = (W.decompiles[m] or 0) + 1
			return "-- " .. m.Name .. "\nreturn {}\n"
		end
	end
	if not (o and o.noLoaded) then getloadedmodules = function() return W.loaded end end
	feature({ kind = "page", id = "plane", tab = "机" }) -- 真文件里武器段在飞机页最后: 这里先把飞机页开好
	local st = loadstring(WRAP)()({
		F = F, S = S, W = WUI, feature = feature,
		ownTbl = setmetatable({}, { __mode = "k" }),
		ncAdd = function(_, methods, fn)
			if o and o.hookOK == false then return false end
			W.setHandler({ methods = methods, fn = fn })
			return true
		end,
		ncDel = function() W.setHandler(nil) end,
		toast = function(s) toasts[#toasts + 1] = s end,
		fmt = fmt, nn = nn,
		on = function(sig, fn) W.conns += 1; return sig:Connect(fn) end,
		hint = hint,
		say = function(k, s) if WUI[k] then WUI[k].Text = s end end,
		clock = function() return "12:00:00" end,
		me = W.me, workspace = W.workspace, RS = W.RS,
		Http = {
			JSONDecode = function(_, s) if W.jsonBad then error("bad json") end; return dec(s) end,
			JSONEncode = function(_, v) return enc(v) end,
		},
		warn = function(s) warns[#warns + 1] = s end,
		os = { clock = function() return W.t end },
		getgc = (o and o.noGetgc) and nil or W.getgc,
		typeof = myTypeof,
		require = function(m) -- 真机: require 一个没加载过的模块会真的执行它 (可能建东西 / 接事件), 所以段里只 require 已加载的
			if not W.loadedSet[m] then error("这个模块没加载过") end
			return W.mods[m]
		end,
		task = { spawn = function(fn) fn() end },
		decompile = decompile, getscriptbytecode = nil, getloadedmodules = getloadedmodules,
		hookfunction = nil,
		debug = W.debug,
	})
	local C = { W = W, F = F, S = S, FEATS = FEATS, toasts = toasts, warns = warns, weapStatus = st }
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
	function C.tick(dt)
		dt = dt or 1 / 60
		for _, e in ipairs(FEATS) do if e.kind == "tick" and e.tick then e.tick(dt) end end
		W.t += dt
	end
	function C.run(n, dt) for _ = 1, n do C.tick(dt) end end
	function C.fire(rem, ...) return W.nc(rem, "FireServer", ...) end
	function C.event(rem, ...) rem.OnClientEvent:Fire(...) end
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
	local allOnPlane = true
	for _, e in ipairs(C.FEATS) do
		if e.kind == "page" then if e.id ~= "plane" then allOnPlane = false end elseif e._page ~= "plane" then allOnPlane = false end
	end
	check("A1 不单独开页: 全部控件落在飞机页 (plane) 上", allOnPlane and C.feat("weap_title", "text") ~= nil)
	check("A2 四个开关默认关, 自动探针默认开", F.wmissile == false and F.wammo == false and F.wbomb == false and F.wall == false and F.wprobe == true)
	check("A3 dump weap/wparts/wprobe + tick + 文字行", C.feat("weap", "dump") ~= nil and C.feat("wparts", "dump") ~= nil and C.feat("wprobe", "dump") ~= nil and C.feat(nil, "tick") ~= nil and C.feat("weap_status", "text") ~= nil)
	check("A7 飞机页状态行: 没开开关时什么都不加", type(C.weapStatus) == "function" and C.weapStatus() == "")
	check("A4 四个开关都不存盘", C.feat("wmissile").save == nil and C.feat("wammo").save == nil and C.feat("wbomb").save == nil and C.feat("wall").save == nil)
	check("A5 启动就装上钩子和 Design / Weapons 两个事件", W.getHandler() ~= nil and #W.designRem.OnClientEvent.h == 1 and #W.weaponsRem.OnClientEvent.h == 1)
	C.run(5)
	check("A6 没开开关: 不扫描不探针", C.has("weap", "扫描0 探针0") and W.getHandler() ~= nil and C.weapStatus() == "")
	C.setToggle("wmissile", true)
	C.run(3)
	check("A8 开了开关: 飞机页状态行追加 武器: 导弹=true … 扫描1", C.weapStatus():find("武器: 导弹=true 子弹=false 炸弹=false 设计=未认", 1, true) ~= nil, C.weapStatus())
end

print("── B 认自己的设计表 / 清 lostMask")
do
	local C = newCase()
	local W, F = C.W, C.F
	check("B1 还没发过 Design: 设计=未认", C.has("weap", "设计=未认"))
	C.setToggle("wmissile", true)
	C.run(3)
	check("B2 开开关后扫一遍: 2 张设计表都不是自家", C.has("weap", "GC 设计表 2 张 (不是自家 2 / 自家 0)"), table.concat(C.lines("weap"), " | "))
	C.fire(W.designRem, W.json, { hostile = false, mode = "chill" }, nil)
	check("B3 发过 Design: 设计=已认", C.has("weap", "设计=已认"))
	C.run(160) -- dirty 之后要等 2.5 秒才重扫
	check("B4 重扫: 认出自己的 1 张, 别人 1 张; 像自家武器 radial 的表 5 张 (设计里 4 + 孤儿 1)", C.has("weap", "GC 设计表 2 张 (不是自家 1 / 自家 1); 自家 radial 表 5 张"), table.concat(C.lines("weap"), " | "))
	W.design.radials[1].lostMask = 3
	W.design.radials[3].lostMask = 3
	W.design.radials[4].lostMask = 1
	W.design.radials[5].lostMask = 3
	W.design.radials[6].lostMask = 3
	W.other.radials[1].lostMask = 3
	C.tick()
	check("B5 导弹 lostMask 清掉", W.design.radials[1].lostMask == nil)
	check("B6 只开导弹: 吊舱 / 炸弹 / 干扰弹 / 减速板 / 别人的都不动", W.design.radials[3].lostMask == 3 and W.design.radials[4].lostMask == 1 and W.design.radials[5].lostMask == 3 and W.design.radials[6].lostMask == 3 and W.other.radials[1].lostMask == 3)
	check("B7 同一枚导弹的孤儿表 (服务器那份) 也清", W.orphan.lostMask == nil)
	check("B8 冻结的同款设计表不碰", W.frozen.radials[1].lostMask == 3)
	W.design.radials[2].lostMask = 1
	C.setToggle("wammo", true)
	C.tick()
	check("B9 开子弹: 机炮 + 吊舱清掉, 炸弹不动", W.design.radials[2].lostMask == nil and W.design.radials[3].lostMask == nil and W.design.radials[4].lostMask == 1)
	C.setToggle("wbomb", true)
	C.tick()
	check("B10 开炸弹: 炸弹清掉", W.design.radials[4].lostMask == nil)
	W.design.fuselage.sections[2].missiles = 0
	W.design.fuselage.sections[2].lostMask = 3
	C.tick()
	check("B11 机身段里的导弹: missiles 拉回 2, lostMask 清掉", W.design.fuselage.sections[2].missiles == 2 and W.design.fuselage.sections[2].lostMask == nil)
	check("B12 没有 warn", #C.warns == 0, table.concat(C.warns, " | "))
	check("B13 开关来回翻: 钩子和事件只装一次", #W.designRem.OnClientEvent.h == 1 and #W.weaponsRem.OnClientEvent.h == 1 and W.conns == 2, W.conns)
	-- 活表被游戏换了一张
	local old = W.design
	W.design = dec(W.json)
	W.tables[1] = W.design
	C.run(600) -- 8 秒一次的重扫
	old.radials[1].lostMask = 3
	old.fuselage.sections[2].missiles = 0 -- 旧表已经不在 GC 里了 (假 GC 只列 W.tables 往下够得着的)
	W.design.radials[1].lostMask = 3
	W.design.fuselage.sections[2].missiles = 0
	C.tick()
	check("B14 活表换了一张: 新表清掉并拉回 2; 旧表里还够得着的 radial 副本照样清, 够不着的旧段不再碰",
		W.design.radials[1].lostMask == nil and W.design.fuselage.sections[2].missiles == 2 and old.radials[1].lostMask == nil and old.fuselage.sections[2].missiles == 0)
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
	local quiet = 0
	for _, e in ipairs(C.W.uiLog) do if e.key == "wall" and e.quiet == true then quiet += 1 end end
	check("C5 总开关的按钮是安静模式跟着翻的", quiet == 2, quiet)
end

print("── D 探针 / 钉弹药数")
do
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(3) -- 第一次 tick 就跑一遍只走自家和模块的探针
	check("D1 自动探针只走自家和模块 (没反编译)", W.decompiles[W.modMissiles] == nil and C.has("wprobe", "(只走自家和模块)"))
	W.modState.stock = 0
	C.tick()
	check("D2 模块 upvalue 里的导弹余量拉回 3", W.modState.stock == 3)
	W.gunState.ammo = 5
	W.misState.remaining = 0
	C.tick()
	check("D3 只走自家和模块时, GC 里别处的状态表还碰不到", W.gunState.ammo == 5 and W.misState.remaining == 0)
	W.misState.remaining = 2 -- 全量探针第一次见到它时是 2 (目标 = 见过的最大值; 第一次见就已经是 0 就拉不回来)
	C.btn("全量探针")
	check("D4 全量探针: toast + 每个模块反编译一次", C.lastToast():find("探针 #2", 1, true) ~= nil and W.decompiles[W.modMissiles] == 1 and W.decompiles[W.modGunnery] == 1 and W.decompiles[W.modWeapons] == 1 and W.decompiles[W.modBombs] == 1)
	C.btn("全量探针")
	check("D5 再点一次: 不重复反编译", W.decompiles[W.modMissiles] == 1 and W.decompiles[W.modGunnery] == 1)
	check("D6 全 GC 摘要 + 命中明细", C.has("wprobe", "(全 GC)") and C.has("wprobe", "[数:ammo,数:heat] ×1") and C.has("wprobe", "引用自家radial"))
	check("D7 部件清单 / 界面读数进 wparts", C.has("wparts", "自机武器部件 7 个") and C.has("wparts", "Missile×2") and C.has("wparts", 'PlaneFlightHud.Hud.Strike = "Strike"') and C.has("wparts", "值:Ammo=120") and C.has("wparts", "属:uid=50") and not C.has("wparts", "Hud.Lock"))
	check("D8 没加载的模块只报未加载, 不 require", C.has("wprobe", "未加载") and not C.has("wprobe", "require 报错"))
	check("D25 探针头一段带玩家属性 FlightParts", C.has("wprobe", '玩家属性 FlightParts="engine:merlin1d,radial:gun:mg151,radial:missile:aim9b,radial:bomb:an_m64"'))
	C.setToggle("wammo", true)
	C.setToggle("wbomb", true)
	W.misState.remaining = 0
	W.gunState.ammo = 5
	W.gunState.heat = 0.9
	W.bombState.charges = 0
	W.flareState.charges = 5
	W.cfg.m61.ammo = 7
	C.tick()
	check("D9 导弹余量拉回 2", W.misState.remaining == 2)
	check("D10 机炮余弹拉回 250 (表里有 max=250), 热量压回 0", W.gunState.ammo == 250 and W.gunState.heat == 0)
	check("D11 炸弹数拉回 4", W.bombState.charges == 4)
	check("D12 干扰弹计数 / 武器配置表不碰", W.flareState.charges == 5 and W.cfg.m61.ammo == 7)
	W.kindState.charges = 0
	W.rocketState.charges = 0
	C.tick()
	check("D23 型号不在名单里: 靠表自己的 kind=bomb 认, 炸弹数拉回 2", W.kindState.charges == 2)
	check("D24 火箭巢 (kind=rocketpod) 只报不钉", W.rocketState.charges == 0 and C.has("wprobe", "kind=rocketpod"))
	C.setToggle("wbomb", false)
	W.bombState.charges = 0
	C.tick()
	check("D17 只开导弹 + 子弹: 炸弹数不动", W.bombState.charges == 0)
	C.setToggle("wall", false)
	W.gunState.ammo = 5
	W.misState.remaining = 0
	C.tick()
	check("D18 全关: 什么都不写", W.gunState.ammo == 5 and W.misState.remaining == 0)
	C.setToggle("wall", true)
	W.misState.remaining = nil
	C.tick()
	check("D19 计数字段没了: 钉子自己撤掉, 不报错", W.misState.remaining == nil and #C.warns == 0)
	W.misState.remaining = 1 -- 撤掉之后这个键换了别的意思, 不该再被拉回 2
	C.tick()
	check("D20 撤掉的钉子不再写", W.misState.remaining == 1)
end
do
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wall", true)
	C.run(3)
	W.gunState.heat = 0.5
	W.bombState.charges = 1
	C.btn("全量探针") -- 这两张表第一次被看见
	W.gunState.heat = 0.9
	W.bombState.charges = 0
	C.tick()
	check("D21 第一次见到的值就是目标 (热量 0.5 / 炸弹 1)", W.gunState.heat == 0.5 and W.bombState.charges == 1)
	W.gunState.heat = 0.1
	W.bombState.charges = 4
	C.btn("全量探针") -- 目标跟着见过的最小 / 最大值走
	W.gunState.heat = 0.9
	W.bombState.charges = 0
	C.tick()
	check("D22 目标跟着见过的最小 / 最大值走 (热量 0.1 / 炸弹 4)", W.gunState.heat == 0.1 and W.bombState.charges == 4)
end

print("── E 收发记录")
do
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.fire(W.weaponsRem, "launch", 1, 100, 200, 300, "aim9x", "u50:1")
	check("E1 自己发的 Weapons 记进日志", C.has("weap", "发 Weapons:FireServer") and C.has("weap", '"aim9x"'))
	C.event(W.weaponsRem, "launch", 512664614, 1, 1, 2, 3, "aim9x", "u3:1")
	C.event(W.weaponsRem, "trigger", W.me.UserId, false, nil, nil)
	check("E2 收到的按事件名计数; 带自己 id 的记下来", C.has("weap", "launch×1 trigger×1") and C.has("weap", "收 Weapons") and C.has("weap", "样本 launch#1"))
	C.event(W.designRem, W.me.UserId, "Ghost", W.jsonLost, nil, nil)
	check("E3 服务器广播带自己 id 的 Design: lostMask 记下来", C.has("weap", "missile raiju uid=50 lostMask=3") and C.has("weap", "Design: " .. #W.jsonLost .. " 字节"))
	C.event(W.designRem, 999, "Other", W.jsonOther, nil, nil)
	check("E4 别人的广播不顶掉自己的", C.has("weap", "Design: " .. #W.jsonLost .. " 字节"))
	local n = #C.lines("weap")
	C.fire(W.otherRem, W.json, nil, nil)
	C.fire(W.RS, "x", 1)
	check("E5 不在 PlaneNet 下的同名 Remote / 别的 Remote 不理", #C.lines("weap") == n and not C.has("weap", "Other"))
	for _ = 1, 3 do C.fire(W.weaponsRem, "trigger", false) end
	check("E6 连着一样的只累加次数", C.has("weap", "(连续第 3 次)"))
end

print("── F 手动按钮")
do
	local C = newCase()
	local W = C.W
	C.btn("试补弹")
	check("F1 试补弹: Rearm:InvokeServer() 不带参数调一次", #W.rearmRem.calls == 1 and W.rearmRem.calls[1].n == 0)
	check("F2 试补弹 toast", C.lastToast():find("试补弹", 1, true) ~= nil and C.has("weap", "试补弹 Rearm:InvokeServer()"))
	local b0 = C.btn("重发设计")
	check("F3 还没抓到自己发的 Design: 不发, 只提示", #W.designRem.calls == 0 and b0.Text == "重发设计" and C.lastToast():find("起飞", 1, true) ~= nil)
	C.fire(W.designRem, W.jsonLost, { mode = "chill" }, nil)
	local n1 = #W.designRem.calls
	local b = C.btn("重发设计")
	check("F4 第一次只是上膛", #W.designRem.calls == n1 and b.Text == "再点一次确认")
	local b2 = C.btn("重发设计")
	local sent = W.designRem.calls[n1 + 1]
	check("F5 4 秒内第二次: 发出清掉 lostMask 的设计, 后面两个参数照抄", #W.designRem.calls == n1 + 1 and sent ~= nil and sent[1]:sub(1, 1) == "{" and sent[1]:find("lostMask", 1, true) == nil and sent[1]:find("raiju", 1, true) ~= nil and type(sent[2]) == "table" and sent[2].mode == "chill" and sent.n == 3 and b2.Text == "重发设计")
	C.run(300) -- 5 秒
	C.btn("重发设计")
	check("F6 过 4 秒又要重新确认", #W.designRem.calls == n1 + 1)
end

print("── G 健壮性")
do
	local C = newCase({ hookOK = false })
	C.setToggle("wmissile", true)
	check("G1 没有 hookmetamethod: 开关弹回关 + toast", C.F.wmissile == false and C.lastToast():find("hookmetamethod", 1, true) ~= nil)
	C.setToggle("wall", true)
	check("G2 总开关同样弹回, 三个都不开", C.F.wall == false and C.F.wammo == false and C.F.wbomb == false)
end
do
	local C = newCase({ noPlaneNet = true })
	local W = C.W
	check("G3 PlaneNet 还没复制过来: 不报错, 事件没接", #W.designRem.OnClientEvent.h == 0 and #C.warns == 0)
	W.RS:AddChild(W.planeNet)
	C.setToggle("wmissile", true)
	C.run(200)
	check("G4 之后复制过来了: 自己接上, 各接一次", #W.designRem.OnClientEvent.h == 1 and #W.weaponsRem.OnClientEvent.h == 1)
end
do
	local C = newCase({ noGetgc = true })
	C.setToggle("wmissile", true)
	C.run(5)
	check("G5 没有 getgc: 扫描不炸", C.has("weap", "表0 钉0") and #C.warns == 0)
end
do
	local C = newCase({ jsonBad = true })
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(5)
	check("G6 Design JSON 解不开: 不炸, 设计=未认", C.has("weap", "设计=未认") and #C.warns == 0)
end
do
	local C = newCase({ decompile = false, noLoaded = true })
	check("G7 探针没跑过: wprobe / wparts 是空的", #C.lines("wprobe") == 0 and #C.lines("wparts") == 0)
	C.setToggle("wmissile", true)
	C.run(3)
	C.btn("全量探针")
	check("G8 没有 decompile / getloadedmodules: 探针照跑, 报出来", C.has("wprobe", "decompile=false getscriptbytecode=false getloadedmodules=false") and C.has("wprobe", "看不到源码") and C.has("wprobe", "未加载") and #C.warns == 0)
end
do
	local C = newCase()
	C.fire(C.W.designRem, C.W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(60)
	C.event(C.W.designRem, C.W.me.UserId, "Ghost", C.W.json, nil, nil) -- 服务器广播了自己的设计 → 该重扫
	C.run(60)
	check("G9 2.5 秒内不重复扫描", C.has("weap", "扫描1"), table.concat(C.lines("weap"), " | "))
	C.run(120)
	check("G10 之后重新扫描", C.has("weap", "扫描2"))
	C.event(C.W.weaponsRem, "rearmed", 1456475034, true) -- 别人补弹
	C.run(160)
	check("G14 别人补弹 (rearmed 带别人 id): 不重扫", C.has("weap", "扫描2"), table.concat(C.lines("weap"), " | "))
	C.event(C.W.weaponsRem, "trigger", C.W.me.UserId, true, nil, nil) -- 自己开火 (服务器广播带自己 id)
	C.run(160)
	check("G16 自己开火 (trigger 带自己 id): 不重扫 (开火时每 2.5 秒扫一遍 GC 太卡)", C.has("weap", "扫描2"), table.concat(C.lines("weap"), " | "))
	C.event(C.W.weaponsRem, "rearmed", C.W.me.UserId, true) -- 自己补弹
	C.run(60)
	check("G15 自己补弹 (rearmed 带自己 id): 重扫 + 记一行", C.has("weap", "扫描3") and C.has("weap", "收 Weapons"), table.concat(C.lines("weap"), " | "))
end
do
	local C = newCase()
	local W = C.W
	W.design.fuselage.sections[2].missiles = 0 -- 还没扫到就已经打空了
	W.design.radials[1].lostMask = 3
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(160)
	check("G11 第一次扫到时已经打空: 机身段 missiles 靠起飞时那份拉回 2", W.design.fuselage.sections[2].missiles == 2 and W.design.radials[1].lostMask == nil)
end
do
	local C = newCase()
	C.setToggle("wprobe", false)
	C.setToggle("wmissile", true)
	C.run(5)
	check("G12 自动探针关: 不跑探针", C.has("weap", "探针0") and #C.lines("wprobe") == 0)
	local e = C.feat("weap_status", "text")
	e.off()
	check("G13 卸载: 撤掉名字调用钩子", C.W.getHandler() == nil and e.init ~= nil)
end

print(`weap self-test: {NOK} ok, {NFAIL} FAIL`)
print(NFAIL == 0 and "WEAP_OK" or "WEAP_FAIL")
