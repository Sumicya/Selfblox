-- SPDX-License-Identifier: GPL-3.0-or-later
-- 飞机页「武器」段自测: 把 selfblox.lua 的武器段抠出来, 放进一个假游戏里跑 (不碰 Roblox, 不发包, 不读文件)。
-- 跑法 (仓库根目录): python3 tools/run_weap_test.py [--luau /path/to/luau]
--   runner 把下面那行占位符 (两个 @ 夹着 WEAP 的注释) 换成 src/features/plane_weapons.luau 里 installPlaneWeapons 的主体
--   (「武段主体」标记的下一行 → return weapStatus 那一行的上一行), 并先核对结构: plane.luau 有 weapStatus 前向声明
--   并用显式上下文调用 installPlaneWeapons, manifest 中 plane_weapons.luau 排在 plane.luau 之前。
--   直接 luau tools/weap_test.lua 会在占位符检查那里退出。
-- 假游戏:
--   · ReplicatedStorage.PlaneNet.{Design, Rearm} (Design 是 RemoteEvent, Rearm 是 RemoteFunction)
--   · 自己的 Design JSON 走一遍真编码 / 解码 (段里靠 JSON 认自己的设计表)
--   · GC: 自己的活设计表、别人的设计表、三张只差一个字段的同款表、冻结的同款设计表、几张带弹药键的表、噪声表; 表只在 getgc(true) 那份里 (真机上 false 那份一张表都没有)
--   · 名字调用钩子: 假 Remote 的 FireServer / InvokeServer 都过一遍段里登记的 handler (返回值非 nil 才顶替), 再落到假实现上
--   · 武器诊断: PlaneNet.Weapons (开火会让几张表跟着变: 弹药数 / 挂点表 / 机炮热量 / 设计表 lostMask, 外加一张只变小数、跟武器无关的表);
--     task.delay 不立刻跑, 排进队列, 到点 (假时钟 W.t) 之后的下一次 C.tick / C.flush 才跑 (真机上也是开火之后 0.4 秒才拍第二张, 120 秒后快照过期)
--     诊断分帧: 开关只登记; 下一帧调一次 getgc; 指纹每帧最多 256 张 (slowClock = 慢机器, 按 5 毫秒收工); 两次 getgc 至少隔 2 秒
--   · 自动补弹 (147 / 148): 弹药掉了 2 秒没回来先重放游戏自己的 rearmed 处理, 没反应才问服务器 PlaneNet.Rearm:InvokeServer() 0 个参数, 5 秒一次;
--     问满 6 次 / 连着 3 次没给补 (报错 / 不是表 / ok=false / wanted=0) 就停, 关掉再开开关才重试; 游戏存档 (CargoRemote "flight" save/clear) 说在空中 (airborne=true)
--     就不问 (148 翻过来: 在天 25 次全拒; 147 之前是「游戏说在地面才不问」), 落地 / 没存档照问; 诊断开着时不调
--   · getgc 抽风: newCase{ gcEmpty = { 2, 3, 4 } } 让第 2 / 3 / 4 次调用返回空表 (真机 134 第二次诊断就是这样); gcSet = 给回来的是集合不是数组; weird = 带布尔键 / 表键的表
--   · 140: 界面上的武器项 PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count (W.items / W.refreshHud / W.setCount); 假游戏开一炮 W.shoot(动词, 几发) 先减自己的弹药表 W.live 再发包再刷界面;
--     开火函数的上值 W.fireUp (noUp = 上值里摸不到弹药表); 游戏的 "rearmed" 处理函数 W.onRearmed + getconnections (noRearm = 重放没反应, noConn = 没有 getconnections, noDebug = 没有 debug.info);
--     noUp / noRearm / noConn / noDebug 都是「真机上这条路可能走不通」的情形: 走不通时不能炸, 要退到下一条路 (重放 → 服务器的 PlaneNet.Rearm)
--   · 142: 游戏自己的弹药表 W.shMissile / W.shGun / W.shBomb (left/most、stack; 141 真机 selfblox_dump-4 里武器诊断 B 拍到的三张) + 冷却条 W.shTimer + 别人的 W.shOther; 假游戏开一炮 W.shootShape(动词, 几发);
--     自动补弹退避 (147): 服务器连着 3 次没给补 (返回 nil / wanted=0) → 停, 不再改成 60 秒一次慢慢问
--   · 148: getconnections 不行就按常量表找 Weapons 的处理函数重放 —— newCase{ byConst = true } 给 W.getconstants + W.fnConsts[函数] = 常量表 (同时认识 rearmed 和开火动词的才调, 只认识 rearmed 的是 decoy);
--     名字是自己挂的武器 (20MM↔mg151 等别名)、又比目标少的形状候选不用等 0.4 秒开火窗口, 30 秒内直接补钉拉回 (行里 (补))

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
		{ kind = "adapter", size = "1.25", length = 4, fuel = "liquid", cargo = 0, doors = "bottom", missile = "aim9l", missiles = 2, bomb = "an_m64", bombs = 19, uid = 2, fill = 0.4 },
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
	-- ── 142: 游戏自己的弹药表 (141 真机 selfblox_dump-4 里武器诊断 B 拍到的三张: 开火之后才出现, 不在开火函数的上值里) ──
	W.shMissile = { left = 2, most = 2, name = "AIM-9B", next = true }
	W.shGun = { firing = false, most = 2000, name = "20MM", left = 2000 }
	W.shBomb = { bay = 3, level = 1, position = 1, shown = true, kind = "an_m64", stack = 5, slot = 4 }
	W.shTimer = { left = 600, most = 600, name = "RELOAD" } -- 冷却条: 开炮那一刻掉 1, 之后每帧自己掉 1 (不是弹药, 不该一直钉着)
	W.shOther = { left = 4, most = 4, name = "AIM-120" } -- 别人飞机的: 我们开炮它不动
	W.shNoise = { left = 0.5, most = 1, name = "x" } -- 小数: 不算
	W.shEmpty = { left = 0, most = 0, name = "EMPTY" } -- most = 0: 不算
	for _, t in ipairs({ W.shMissile, W.shGun, W.shBomb, W.shTimer, W.shOther, W.shNoise, W.shEmpty }) do W.tables[#W.tables + 1] = t end
	if o.many then for i = 1, 60 do W.tables[#W.tables + 1] = { ammo = i } end end
	if o.dup then for _ = 1, 5 do W.tables[#W.tables + 1] = { rounds = 940 } end end -- 145 真机: 26 张表都是 rounds=940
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
		if o.byConst then for f in pairs(W.fnConsts) do t[#t + 1] = f end end -- 148: 常量表扫描要认得函数 (真机 getgc 里函数、表都有)
		if not o.gcSet then return t end
		local st = {} -- 有的执行器给回来的是集合不是数组
		for _, x in ipairs(t) do st[x] = true end
		return st
	end
	W.setHandler = function(h) handler = h end
	W.getHandler = function() return handler end
	-- ── 140: 界面上的武器项 / 开火函数的上值 / 游戏的 "rearmed" 处理函数 ──
	W.live = { bomb = 2, missile = 2, rockets = 14, salvo = 5 } -- 游戏自己的弹药表 (挂在开火函数的上值里); salvo: 名字说不上来, 每次开炮也掉 1, 不该认
	W.liveMount = { [1] = { count = 2 }, [2] = { count = 2 } } -- 挂点表: 每个挂点自己一份
	W.clockish = { leftover = 100, frame = 100, countdown = 50 } -- 自己会变的整数: 不该被当成弹药数 (leftover 名字说不上来, 靠「没开火却变了」筛掉)
	W.fireFn = function() end -- 假游戏里「调 FireServer 的那个函数」: 段里顺着调用栈找到的就是它
	W.fireUp = o.noUp and {} or { { "stores", W.live }, { "mounts", W.liveMount }, { "misc", W.clockish }, { "shots", 0 } } -- 最后一个: 上值里的数字
	W.me = { Name = "Aixsca", UserId = 12345, FindFirstChildOfClass = function(_, cls) if cls == "PlayerGui" then return W.gui end end }
	W.items = {}
	for _, it in ipairs({ { key = "bomb:mk84", n = 2 }, { key = "missile:raiju", n = 2 }, { key = "rockets:lau68", n = 14 } }) do
			local item = { key = it.key, handlers = {} }
			item.count = { ClassName = "TextLabel", Name = "Count", Text = tostring(it.n), IsA = function(self, cls) return self.ClassName == cls end, GetPropertyChangedSignal = function() return { Connect = function(_, fn) item.handlers[#item.handlers + 1] = fn; return { Connected = true } end } end }
			item.frame = { ClassName = "Frame", Name = "Item_" .. it.key, FindFirstChild = function(_, nm) if nm == "Count" then return item.count end end }
			W.items[#W.items + 1] = item
	end
	W.hud = { ClassName = "TextLabel", Name = "Weapons", Parent = { Name = "PlaneFlightHud" }, Text = "RAIJU 2  MK84 2  LAU68 14", IsA = function(self, cls) return self.ClassName == cls end } -- 143: 141 真机 dump-4 里整个界面只有这一行写着弹药数
	W.gui = { GetDescendants = function()
			local out = {}
			for _, item in ipairs(W.items) do out[#out + 1] = item.frame; out[#out + 1] = item.count end
			out[#out + 1] = W.hud
			return out
	end }
	function W.setCount(item, v) -- 游戏改界面上的数字: 标签一改, 挂着的信号就响
			item.count.Text = tostring(v)
			for _, h in ipairs(item.handlers) do h() end
	end
	function W.refreshHud() -- 游戏按自己的弹药表刷一遍界面
			for _, item in ipairs(W.items) do W.setCount(item, W.live[item.key:match("^([^:]+)")]) end
			W.hud.Text = `RAIJU {W.live.missile}  MK84 {W.live.bomb}  LAU68 {W.live.rockets}` -- 143: 文字行跟着变
	end
	function W.shoot(verb, cnt) -- 假游戏开一炮: 先把弹药数减掉, 再发包, 最后刷界面 (真机顺序)
			cnt = cnt or 1
			local st = W.live
			if verb == "launch" then st.missile -= cnt; W.liveMount[1].count -= 1
			elseif verb == "bomb" then st.bomb -= cnt; W.liveMount[2].count -= 1
			elseif verb == "rockets" then st.rockets -= cnt end
			st.salvo -= 1
			if W.fireUp[4] then W.fireUp[4][2] += 1 end
			W.nc(W.weapRem, "FireServer", verb, 1, 0, 0, 0)
			W.refreshHud()
	end
	function W.shootShape(verb, n) -- 142: 假游戏开一炮: 游戏自己的弹药表 (left / stack) 跟着掉, 再发包 (这些表不在开火函数的上值里, 140 那套摸不到)
		n = n or 1
		if verb == "launch" then W.shMissile.left -= n
		elseif verb == "bomb" then W.shBomb.stack -= n
		else W.shGun.left -= n; W.shGun.firing = true end -- trigger / burst
		W.nc(W.weapRem, "FireServer", verb, 1, 0, 0, 0)
	end
	function W.idle() -- 没开火, 游戏自己走了一帧: 有的整数自己会变
		W.clockish.leftover -= 1
		W.clockish.frame += 1
		W.clockish.countdown -= 3
		W.shTimer.left -= 1 -- 142: 冷却条每帧自己掉 1
	end
	W.weapRem.OnClientEvent = { name = "OnClientEvent" }
	W.full = { bomb = 2, missile = 2, rockets = 14 } -- 满弹数 (rearmed 处理把弹药拉回这里; 个别用例改它)
	W.onRearmed = o.noRearm and function() end or function(verb, id, ok) -- 游戏自己的 "rearmed" 处理函数: 把自己的弹药拉满
			if verb == "rearmed" and id == W.me.UserId and ok then
					W.live.bomb, W.live.missile, W.live.rockets = W.full.bomb, W.full.missile, W.full.rockets
					W.refreshHud()
			end
	end
	if o.noConn then W.getconnections = nil else -- (o.noConn and nil or f 永远给 f: 得写成 if / else)
		W.getconnections = function()
			return { { Function = W.onRearmed }, { Function = function() error("这个处理函数一被重放就炸") end } }
		end
	end
	W.fnConsts = {} -- 148: 函数 → 常量表 (byConst: getconnections 走不通时, 重放靠常量表找 Weapons 的处理函数)
	W.getconstants = o.byConst and function(f) return W.fnConsts[f] end or nil
	if o.byConst then W.fnConsts[W.onRearmed] = { "rearmed", "launch", "burst", "trigger" } end
	if o.noDebug then W.debug = nil else
		W.debug = {
			info = function(lvl, what) -- 1 = 段里自己的函数; 2 = 假游戏里调 FireServer 的那个函数; 再往下没了
				if lvl == 1 then return what == "s" and "selfblox" or nil end
				if lvl == 2 then return what == "f" and W.fireFn or "game" end
				return nil
			end,
			getupvalue = function(_, i) local u = W.fireUp[i]; if not u then return nil end return u[1], u[2] end,
			setupvalue = function(_, i, v) local u = W.fireUp[i]; if not u then return nil end u[2] = v; return u[1] end,
		}
	end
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
	"local RS, Http, warn, os, getgc, task, typeof, clock = P.RS, P.Http, P.warn, P.os, P.getgc, P.task, P.typeof, P.clock",
	"local delay = task.delay -- 段里用 P.delay; 假环境只给了 task, 这里补上 (开火后的延迟补钉/拍快照要用)",
	"local me, debug, getconnections, getconstants, on = P.me, P.debug, P.getconnections, P.getconstants, P.on",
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
	local conns = {} -- 167: 假 on: 武器往来挂的 OnClientEvent 处理函数都收在这里 (用例手动推一条)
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
		on = function(sig, fn) conns[#conns + 1] = fn; return { Disconnect = function() end } end, -- 167: 假信号
		typeof = myTypeof, -- 假 Instance (带 ClassName 的表) 要让段里认成 Instance
		Http = { JSONDecode = function(_, s) if W.jsonBad then error("bad json") end; return dec(s) end },
		warn = function(s) warns[#warns + 1] = s end,
		os = { clock = function() if o and o.slowClock then W.slowN += 1; return W.t + W.slowN * 0.0004 end; return W.t end }, -- slowClock: 每读一次表过去 0.4 毫秒 (慢机器: 诊断要按时间收工)
		clock = function(sec) return string.format(sec and "%02d:%02d:%02d" or "%02d:%02d", math.floor(W.t / 3600) % 24, math.floor(W.t / 60) % 60, math.floor(W.t) % 60) end, -- 主块的 clock(真): 按假时钟报时刻 (147: 钩子记录带末次时刻)
		getgc = getgc,
		me = W.me,
		debug = W.debug,
		getconnections = W.getconnections,
		getconstants = W.getconstants,
		task = { spawn = function(fn) fn() end, delay = function(d, fn) W.pending[#W.pending + 1] = { at = W.t + d, fn = fn } end },
	})
	-- 「探针」和「武器诊断」是录制件: 真脚本里这两个控件注册在志页 (log 块), 武器段里没有; 按同一份函数补注册, 用例照旧点得到
	feature({ key = "wdiag", label = "武器诊断 (开一炮, 看差在哪)", page = "log", set = function(v) return logFns.setWdiag(v) end })
	local C = { W = W, F = F, S = S, WUI = WUI, FEATS = FEATS, toasts = toasts, warns = warns, weapStatus = st, conns = conns }
	-- 167: 假装服务器通过 PlaneNet.Weapons 推来一条 (rearmed / 开火广播…)
	function C.push(...) for _, f in ipairs(conns) do f(...) end end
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
		return e.dump(false) -- 内容断言走「写报告」全量; 自动日志分支只留汇总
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
	check("A1 不单独开页: 武器段的控件都落在飞机页 (plane) 上, 仅武器诊断在志页", allOnPlane and nLog == 1 and C.feat("weap_title", "text") == nil, nLog)
	check("A2 四个开关默认关", F.wmissile == false and F.wammo == false and F.wbomb == false and F.wall == false)
	check("A3 dump weap + tick + 文字行 + 一个补弹按钮 (144: 「重放补弹」并掉了; 探针 搬去志页)", C.feat("weap", "dump") ~= nil and C.feat(nil, "tick") ~= nil and C.feat("weap_status", "text") ~= nil and nBtn == 1, nBtn)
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
	check("B17 已移除手动探针入口", C.feat("探针") == nil)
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
do -- 149: 无限武器「开火即钉」+ 飞机不损坏时拦下自己发出去的坠落上报
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true); C.setToggle("wammo", true); C.setToggle("wbomb", true)
	C.run(60)
	W.shootShape("launch")
	C.tick()
	check("X1 开火即钉: 有上限的导弹表一掉就拉回 (形钉1)", W.shMissile.left == 2 and C.has("weap", "形钉1"), W.shMissile.left .. " | " .. table.concat(C.lines("weap"), " "):sub(1, 220))
	W.shootShape("launch"); C.tick()
	check("X2 连打仍然满", W.shMissile.left == 2, W.shMissile.left)
	C.F.pguard = true
	local before = #W.weapRem.calls
	local r = C.fire(W.weapRem, "downed", "crash")
	check("X3 飞机不损坏: 拦下自己的 downed (返回值非 nil = 顶替了原调用)", r ~= nil and #W.weapRem.calls == before, tostring(r) .. " / " .. #W.weapRem.calls)
	C.F.pguard = false
	C.fire(W.weapRem, "downed", "crash")
	check("X4 关掉不损坏: downed 照常放行", #W.weapRem.calls == before + 1, #W.weapRem.calls)
end


print("── E 补弹按钮 (146: 只剩这一个, 按一下只问一次服务器; 重放只在自动补弹里)")
do -- 每次实际开火都独立记录本地时刻, 连续相同动词不合并
	local C = newCase()
	local W = C.W
	C.fire(W.weapRem, "bomb", 1)
	W.t += 1
	C.fire(W.weapRem, "bomb", 1)
	check("E0 开火记录保留每次使用时刻: 两次相同炸弹发射分别记时", C.has("weap", "武器使用时刻: 累计 2 次") and C.has("weap", "开火 00:01:40 bomb") and C.has("weap", "开火 00:01:41 bomb"), table.concat(C.lines("weap"), " | "):sub(1, 500))
	local e = C.feat("weap", "dump")
	local logTxt = table.concat(e.dump(true), "\n")
	local repTxt = table.concat(C.lines("weap"), "\n")
	check("E0b 自动日志不重复逐条开火/往来, 写报告仍有", logTxt:find("开火#", 1, true) == nil and logTxt:find("见事件流", 1, true) ~= nil and repTxt:find("开火#", 1, true) ~= nil, logTxt:sub(1, 160))
end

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
do -- 146: 按钮只问服务器一次, 不再顺手重放一遍 (同一个补弹跑两遍)
	local C = newCase()
	local W = C.W
	W.live.bomb = 0; W.refreshHud()
	C.btn("补弹")
	check("E4 按一下: 只问服务器一次, 游戏自己的 rearmed 处理没被重放 (炸弹还是 0)", W.live.bomb == 0 and #W.rearmRem.calls == 1, `炸弹 {W.live.bomb} 服务器调用 {#W.rearmRem.calls}`)
	C.run(60)
	check("E5 没有重放的 toast, 状态行也没有 重放", C.lastToast():find("重放", 1, true) == nil and not C.has("weap", "重放"), C.lastToast() .. " | " .. table.concat(C.lines("weap"), " | "):sub(1, 200))
end
do -- 144: 没有 getconnections: 重放不了, 照样问服务器
	local C = newCase({ noConn = true })
	C.btn("补弹")
	check("E7 没有 getconnections: 不炸, 不提示「重放不了」, 照旧问服务器", #C.W.rearmRem.calls == 1 and #C.warns == 0 and C.lastToast():find("补弹 →", 1, true) ~= nil, C.lastToast())
end
do -- 144: 连按几下调不出「重放没反应, 不再重放」
	local C = newCase({ noUp = true })
	local W = C.W
	for _ = 1, 4 do C.btn("补弹"); C.run(60) end -- 弹药本来就是满的: 4 下都「数字没变」
	check("E8 连按 4 下都没变化: 自动那条路没被关掉 (状态行没有 重放)", not C.has("weap", "重放"), table.concat(C.lines("weap"), " | "):sub(1, 300))
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 4)
	check("E9 之后自动重放照样生效 (重放1✓), 炸弹回满", W.live.bomb == 2 and C.has("weap", "重放1✓"), table.concat(C.lines("weap"), " | "):sub(1, 400))
end
do -- 144: 手动按的不数进「服务器没给补」; 147: 自动补弹只在弹药掉了之后问, 服务器连着 3 次没给补就停
	local C = newCase({ noUp = true, noConn = true })
	local W = C.W
	for _ = 1, 4 do C.btn("补弹"); C.run(30) end -- 服务器 4 次都只回 true (不是表)
	local manual = #W.rearmRem.calls
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 12)
	check("E10 手动按过 4 次之后: 自动补弹只在弹药掉了之后问 (12 秒里问 2 次, 5 秒一次)", manual == 4 and #W.rearmRem.calls - manual == 2, `手动 {manual} 自动 {#W.rearmRem.calls - manual}`)
	C.run(60 * 10)
	check("E11 服务器连着 3 次没给补: 不再问, 状态行 补7×", #W.rearmRem.calls == 7 and C.has("weap", "补7×") and C.lastToast():find("3 次都没给补", 1, true) ~= nil, #W.rearmRem.calls .. " | " .. C.lastToast())
end

print("── R 自动补弹 (147: 弹药不掉就不问服务器; 掉了先重放游戏自己的处理, 重放没反应才问, 5 秒一次; 问满 6 次 / 服务器连着 3 次没给补就停; 148: 游戏说在空中就别问, 落地 / 没存档才问)")
do
	local C = newCase({ noRearm = true }) -- 重放没反应 → 轮到服务器
	local W = C.W
	W.rearmResult = { ok = true, wanted = 2 } -- 服务器给补
	C.setToggle("wbomb", true)
	C.run(60 * 150) -- 2 分半: 什么都不掉
	check("R1 开关开着、弹药没掉: 一次都不问服务器 (145 真机这 2 分半问了 19 次, 每次都是 {ok=false})", #W.rearmRem.calls == 0 and C.has("weap", "补0"), #W.rearmRem.calls)
	W.live.bomb = 0; W.refreshHud() -- 弹药掉了
	C.run(60 * 3)
	check("R2 弹药掉了: 先重放游戏自己的处理, 裁决出来之前不问服务器", #W.rearmRem.calls == 0 and C.has("weap", "重放1"), #W.rearmRem.calls .. " | " .. table.concat(C.lines("weap"), " | "):sub(1, 200))
	C.run(60 * 2)
	check("R3 重放没反应 (0.6 秒后才知道, 再隔 1 秒) → 问服务器 1 次", #W.rearmRem.calls == 1 and C.has("weap", "补1") and C.lastToast():find("重放补弹没反应", 1, true) ~= nil, #W.rearmRem.calls .. " | " .. C.lastToast())
	C.run(60 * 3)
	check("R4 5 秒内不重复问", #W.rearmRem.calls == 1, #W.rearmRem.calls)
	C.run(60 * 2)
	check("R5 满 5 秒: 再问一次", #W.rearmRem.calls == 2 and C.has("weap", "补2"), #W.rearmRem.calls)
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = false } }) -- 游戏存档: 在地面
	C.run(600)
	check("R6 游戏说在地面 (airborne=false): 照问 (148 翻过来: 25 次全 {ok=false} 的是在天上的; 地面给补)", #W.rearmRem.calls == 4 and C.has("weap", "补4"), #W.rearmRem.calls)
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = true } }) -- 起飞
	C.run(60 * 10)
	check("R7 游戏说在天上: 一次都不问 (148: 在天 25 次全拒, 白烧 3 次额度还锁死), 状态行 跳(空)", #W.rearmRem.calls == 4 and C.has("weap", "跳(空)"), #W.rearmRem.calls .. " | " .. table.concat(C.lines("weap"), " | "):sub(1, 200))
	W.cargoRem:InvokeServer("flight", "clear") -- 这一趟结束: 存档清掉
	C.run(60 * 4)
	check("R8 存档清掉 (不知道在不在天上): 照问", #W.rearmRem.calls == 5 and C.has("weap", "补5"), #W.rearmRem.calls)
	local k, one = 0, nil
	for _, l in ipairs(C.lines("weap")) do if tostring(l):find("钩子 ", 1, true) then k += 1; one = tostring(l) end end
	check("R9 钩子记录: 每种调用只一行, 带累计次数和末次时刻 (147: 原来每次一行「(第 N 次)」, 每轮 dump 都原样再打一遍); dump 头带上次返回", k == 1 and one:find("Rearm 调用: InvokeServer 0 个参数 nil nil ×5 (累计, 末次 ", 1, true) ~= nil and C.has("weap", "自动补弹上次返回={ok=true,wanted=2}"), k .. " 条 | " .. tostring(one))
	C.setToggle("wbomb", false)
	C.run(600)
	check("R10 开关全关: 不再问", #W.rearmRem.calls == 5, #W.rearmRem.calls)
	check("R11 没有 warn", #C.warns == 0, table.concat(C.warns, " | "))
end
do
	local C = newCase({ noPlaneNet = true })
	C.setToggle("wammo", true)
	C.run(300)
	check("R12 PlaneNet 不在: 不炸, 补0", C.has("weap", "补0") and #C.warns == 0, table.concat(C.lines("weap"), " | "):sub(1, 300))
end
do
	local C = newCase({ noRearm = true })
	local W = C.W
	C.setToggle("wdiag", true)
	C.setToggle("wammo", true)
	C.run(60)
	W.live.rockets = 0; W.refreshHud()
	C.run(600)
	check("R13 诊断开着: 不自动补弹 (A / B 之间不混进补弹)", #C.W.rearmRem.calls == 0 and C.F.wdiag == true, #C.W.rearmRem.calls)
end
do -- 147: 服务器说给补了, 界面数字却一直没回来 → 问满 6 次就停
	local C = newCase({ noRearm = true })
	local W = C.W
	W.rearmResult = { ok = true, wanted = 2 }
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 60)
	local k, one = 0, nil
	for _, l in ipairs(C.lines("weap")) do if tostring(l):find("钩子 ", 1, true) then k += 1; one = tostring(l) end end
	check("R14 弹药掉了没回来: 5 秒一次问满 6 次就停; 钩子记录只有一行 ×6", #W.rearmRem.calls == 6 and C.has("weap", "补6×") and k == 1 and one:find("×6 (累计, 末次 ", 1, true) ~= nil and C.lastToast():find("6 次还没回来", 1, true) ~= nil, #W.rearmRem.calls .. " 次 / " .. k .. " 条 / " .. tostring(one))
	C.run(60 * 120)
	check("R15 停了之后 2 分钟都不再问", #W.rearmRem.calls == 6, #W.rearmRem.calls)
end
do -- 147: 145 真机: 连着 22 次都是 {ok=false} → 连着 3 次没给补就停, 开关动一下才重试
	local C = newCase({ noRearm = true })
	local W = C.W
	W.rearmResult = { ok = false }
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 20)
	check("R16 服务器连着 3 次 {ok=false}: 不再问 (原来每 5 秒问一次问个没完)", #W.rearmRem.calls == 3 and C.has("weap", "补3×") and C.lastToast():find("3 次都没给补", 1, true) ~= nil, #W.rearmRem.calls .. " | " .. C.lastToast())
	C.run(60 * 120)
	check("R17 停了之后 2 分钟都不再问", #W.rearmRem.calls == 3, #W.rearmRem.calls)
	C.setToggle("wbomb", false); C.setToggle("wbomb", true)
	C.run(60 * 20)
	check("R18 关掉再开开关: 重新允许问 (又问 3 次, 服务器还是不给就再停)", #W.rearmRem.calls == 6 and C.has("weap", "补6×"), #W.rearmRem.calls)
end
do
	local C = newCase({ noRearm = true })
	local W = C.W
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = false } })
	C.setToggle("wall", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(300)
	check("R19 总开关也一样: 地面照问 (148 翻过来: 在天不问), 弹药掉了才问", #W.rearmRem.calls == 1 and C.has("weap", "补1"), table.concat(C.lines("weap"), " | "):sub(1, 300))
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
-- 167: 武器往来 (全录) 是常开的记录器: 开火就会多一行, 诊断开关的用例只看诊断那些行
local function probe(C)
	local kept = {}
	for _, l in ipairs(C.lines("weap")) do
		if not tostring(l):find("往来", 1, true) and not tostring(l):find("开火即补", 1, true) then kept[#kept + 1] = l end
	end
	return table.concat(kept, " | ")
end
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
	check("H6 弹药数 / 挂点 / 热量 / 设计表 lostMask 都列出来", C.has("weap", "bomb: 2 → 1") and C.has("weap", "4:1: ∅ → true") and C.has("weap", "heat: 0 → 0.7") and C.has("weap", "radials.4.lostMask: ∅ → 1"), all(C))
	check("H7 跟武器无关的小数不列; 键没了要列", not C.has("weap", "speed: 100.5 → 101.5") and C.has("weap", "a: 1 → ∅"))
	check("H8 开火没有顶替调用, 没有 warn", #W.weapRem.calls == 1 and #C.warns == 0, table.concat(C.warns, " | "))
	local before = probe(C)
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1") -- 诊断关着: 再开一炮不拍
	C.run(60)
	check("H9 诊断关着: 再开火什么都不做 (武器往来照记, 那是全录的事)", probe(C) == before and F.wdiag == false and W.gcCalls == gc0 + 1, all(C):sub(1, 400))
	C.setToggle("wdiag", true)
	local n2 = runUntil(C, function() return W.gcCalls >= gc0 + 2 and hasA(C) end) -- 上一份报告还留在探针输出里, 所以等 getgc 再调一次
	check("H10a 重开诊断: 又拍了一张 A", n2 > 0 and W.gcCalls == gc0 + 2 and F.wdiag == true, `帧 {n2} gc {W.gcCalls}`)
	C.setToggle("wdiag", false)
	local gc1, snap = W.gcCalls, probe(C)
	C.fire(W.weapRem, "bomb", 1)
	C.run(200)
	check("H10 手动关掉: 快照丢掉, 之后开火不拍 (探针输出一个字不变, 不再调 getgc)", F.wdiag == false and probe(C) == snap and W.gcCalls == gc1 and not tostring(C.lines("weap")[1]):find("诊断", 1, true), `开关 {tostring(F.wdiag)} gc {W.gcCalls}/{gc1} 头行 {tostring(C.lines("weap")[1])}`)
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

print("── L 140: 开火那一刻顺着调用栈找弹药计数 / 界面当裁判 / 重放游戏的补弹处理")
local function settle(C) -- 开完一炮: 走 1 秒多 (中间游戏自己变几个数), 让每半秒的对账跑两遍
			C.run(70)
			C.W.idle()
			C.run(40)
end
do
			local C = newCase()
			local W = C.W
			C.fire(W.designRem, W.json, nil, nil) -- 起飞: 认下自己的设计 (武器名 mk84 / raiju / lau68 才会算「像弹药数」)
			C.setToggle("wbomb", true)
			C.run(60)
			check("L1 界面上的弹药数读得到 (PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count)", C.has("weap", "界面 bomb:mk84=2 missile:raiju=2 rockets:lau68=14"), all(C):sub(1, 300))
			W.shoot("bomb") -- 第 1 炮: 2 → 1; 第一次见这些整数, 只建档
			settle(C)
			check("L2 第 1 炮: 只建档, 还没认准 (数字停在 1)", W.live.bomb == 1 and not C.has("weap", "钉[") and C.has("weap", "开火"), all(C):sub(1, 500))
			W.shoot("bomb") -- 第 2 炮: 1 → 0; 名字像弹药数 (bomb), 掉一次就认; 界面当参照: 最大值按界面见过的 2 算
			C.tick()
			check("L3 第 2 炮: 认准, 每帧拉回 2 (界面见过的最大数)", W.live.bomb == 2 and C.has("weap", "钉[") and C.has("weap", "wbomb 栈2^stores.bomb"), all(C):sub(1, 600))
			check("L4 挂点表里自己那份也认准 (count)", W.liveMount[2].count == 2 and C.has("weap", "wbomb 栈2^mounts.#2.count"), W.liveMount[2].count)
			W.shoot("bomb")
			C.tick()
			check("L5 之后再开炮: 打完还是满的", W.live.bomb == 2 and W.liveMount[2].count == 2, W.live.bomb .. " / " .. W.liveMount[2].count)
			W.refreshHud() -- 游戏按自己的表刷界面
			check("L6 界面数字回到 2", W.items[1].count.Text == "2", W.items[1].count.Text)
			check("L7 名字说不上来的 (salvo) / 自己会变的 (leftover) / 名字像别的东西的 (frame, countdown) 都不认", not C.has("weap", "salvo") and not C.has("weap", "leftover") and not C.has("weap", "countdown") and not C.has("weap", "frame") and not C.has("weap", "shots"), all(C):sub(1, 600))
			C.setToggle("wbomb", false)
			W.shoot("bomb") -- 2 → 1
			C.tick()
			check("L8 开关关掉: 不再拉回", W.live.bomb == 1, W.live.bomb)
			check("L9 没有 warn", #C.warns == 0, table.concat(C.warns, " | "))
end
do
			local C = newCase()
			local W = C.W
			C.fire(W.designRem, W.json, nil, nil)
			C.setToggle("wmissile", true)
			C.run(60)
			W.shoot("launch"); settle(C)
			W.shoot("launch"); C.tick()
			check("L10 导弹: 第 2 发认准, 拉回 2; 只开导弹时炸弹 / 火箭不动", W.live.missile == 2 and W.live.bomb == 2 and W.live.rockets == 14, `导弹 {W.live.missile} 炸弹 {W.live.bomb} 火箭 {W.live.rockets}`)
			C.setToggle("wammo", true)
			W.shoot("rockets", 2); settle(C) -- 14 → 12
			W.shoot("rockets", 2); C.tick() -- 12 → 10: 名字像弹药数 (rockets), 一次掉 2 发也认; 最大值按界面 14
			check("L11 火箭: 一次打 2 发也认得, 拉回 14", W.live.rockets == 14 and C.has("weap", "wammo 栈2^stores.rockets"), W.live.rockets)
end
do -- 开火函数的上值里摸不到弹药表 → 界面数字掉了 2 秒没回来 → 重放游戏自己的 "rearmed" 处理
			local C = newCase({ noUp = true })
			local W = C.W
			C.setToggle("wbomb", true)
			C.run(60)
			W.live.bomb = 0; W.refreshHud() -- 弹药掉到 0, 界面跟着变
			C.run(60 * 4)
			check("L12 重放游戏的 rearmed 处理 (me.UserId, true): 弹药回满, 状态行报 重放1✓", W.live.bomb == 2 and C.has("weap", "重放1✓") and C.lastToast():find("重放游戏的补弹处理生效", 1, true) ~= nil, all(C):sub(1, 400))
			check("L13 重放生效: 一次都没问过服务器 (147: 弹药不掉就不问)", #W.rearmRem.calls == 0, #W.rearmRem.calls)
			C.run(60 * 12)
			check("L14 没有 warn (有一个处理函数一被重放就炸, 已经被 pcall 吃掉)", #C.warns == 0, table.concat(C.warns, " | "))
end
do -- 147: 重放没反应: 试 1 次就停, 改问服务器; 服务器连着 3 次没给补也停
			local C = newCase({ noUp = true, noRearm = true })
			local W = C.W
			C.setToggle("wbomb", true)
			C.run(60)
			W.live.bomb = 0; W.refreshHud()
			C.run(60 * 24)
			local sawReplayToast = false
			for _, t in ipairs(C.toasts) do if tostring(t):find("重放补弹没反应", 1, true) then sawReplayToast = true end end
			check("L15 重放 1 次没反应: 不再重放 (重放1×), 改问服务器 3 次没给补也停 (补3×)", C.has("weap", "重放1×") and sawReplayToast and C.lastToast():find("3 次都没给补", 1, true) ~= nil and W.live.bomb == 0 and #W.rearmRem.calls == 3 and C.has("weap", "补3×"), all(C):sub(1, 400))
end
do -- 没有 getconnections: 不重放, 退到服务器的 Rearm
			local C = newCase({ noUp = true, noConn = true })
			local W = C.W
			C.setToggle("wbomb", true)
			C.run(60)
			W.live.bomb = 0; W.refreshHud()
			C.run(60 * 12)
			check("L16 没有 getconnections / getconstants: 不炸, 不重放, 状态行写明原因, 照旧调服务器的 Rearm", #C.warns == 0 and not C.has("weap", "重放1") and C.has("weap", "重放×(") and #W.rearmRem.calls >= 2, ("#W.rearmRem.calls " .. #W.rearmRem.calls .. " | ") .. table.concat(C.warns, " | ") .. " | " .. all(C):sub(1, 300))
end
do -- 146: 重放和问服务器不同时走 (原来同一下里两个都跑: 重放一遍, 服务器再广播一遍)
			local C = newCase({ noUp = true, noRearm = true })
			local W = C.W
			C.setToggle("wbomb", true)
			C.run(174) -- 2.9 秒: 弹药没掉, 一次都没问过服务器
			local base = #W.rearmRem.calls
			W.live.bomb = 0; W.refreshHud()
			C.run(150) -- 到 5.4 秒: 掉够 2 秒 → 重放; 这时服务器的 5 秒也到了
			check("L17 该重放的那一下只重放: 重放后 1 秒内不问服务器", base == 0 and C.has("weap", "重放1") and #W.rearmRem.calls == 0, `之前 {base} 现在 {#W.rearmRem.calls} | ` .. all(C):sub(1, 300))
			C.run(90) -- 到 6.9 秒: 重放没反应 (noRearm), 裁决出来之后才轮到服务器
			check("L18 重放没反应: 隔了 1 秒 (不是同一下) 才问服务器", #W.rearmRem.calls == base + 1, #W.rearmRem.calls - base)
end
do -- 没有 debug.info: 学不了, 也不炸
			local C = newCase({ noDebug = true })
			local W = C.W
			C.setToggle("wbomb", true)
			C.run(60)
			W.shoot("bomb"); settle(C)
			W.shoot("bomb"); C.tick()
			check("L17 没有 debug.info: 不学, 不炸, 数字照掉", W.live.bomb == 0 and C.has("weap", "开火0") and #C.warns == 0, ("炸弹 " .. W.live.bomb .. " | ") .. table.concat(C.warns, " | "))
end
do -- 表多: 第二张只查便宜指纹变了 / 新出现 / 指纹说不清又带武器字样的表
			local C = newCase({ big = 700 })
			C.fire(C.W.designRem, C.W.json, nil, nil)
			shotA(C)
			C.fire(C.W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1")
			local n = runUntil(C, function() return C.W.gcCalls >= 2 end, 400) -- 0.4 秒后登记, 再等够 2 秒才调 getgc
			local m = runUntil(C, function() return C.F.wdiag == false end, 400)
			local k = tonumber(all(C):match("指纹说不清又带武器字样的 (%d+) 张"))
			check("L18 表多 (800 来张): 第二张只查十几张, 几帧就出报告 (139 真机扫到 60945/150000 没扫完)", n > 0 and m > 0 and m <= 12 and k ~= nil and k < 40 and C.has("weap", "诊断 B: 开火 bomb"), `等 getgc ${n} 帧, 扫+比 ${m} 帧, 查了 ${tostring(k)} 张`)
end

print("── M 142: 按形状找弹药表 (left/most、stack) —— 141 真机 dump-4 里 B 拍到的三张, 都不在开火函数的上值里")
do
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil) -- 起飞: 认下自己的设计
	C.setToggle("wmissile", true)
	C.setToggle("wammo", true)
	C.setToggle("wbomb", true)
	C.run(60)
	check("M1 扫完: 三张弹药表 + 冷却条 + 别人的一张都收成候选 (小数 / most=0 的不算), 一个都还没钉", C.has("weap", "形5 形钉0") and C.has("weap", "形状[1] 20MM left=2000 most=2000 (目标 2000, 掉过 0 次)") and C.has("weap", "形状[2] AIM-120 left=4 most=4") and C.has("weap", "形状[3] AIM-9B left=2 most=2") and C.has("weap", "形状[4] RELOAD left=600 most=600") and C.has("weap", "形状[5] an_m64 stack=5 (目标 5, 掉过 0 次)") and not C.has("weap", "形状[6]") and not C.has("weap", "EMPTY"), all(C):sub(1, 900))
	W.shootShape("launch") -- 导弹 2 → 1
	C.tick()
	check("M2 导弹: 掉在刚开过炮的窗口里 → 钉住, 当帧拉回 2 (148: 形钉{现在钉着}/{累计钉过})", W.shMissile.left == 2 and C.has("weap", "形钉1/1 形拉1") and C.has("weap", "AIM-9B left=2 most=2 (目标 2, 掉过 1 次 最近 -1 @launch 钉 wmissile)"), W.shMissile.left .. " | " .. all(C):sub(1, 700))
	W.shootShape("launch") -- 再打一发: 2 → 1 → 拉回
	C.tick()
	check("M3 再打一发: 打完还是满的", W.shMissile.left == 2 and C.has("weap", "掉过 2 次"), W.shMissile.left)
	W.shootShape("burst", 172) -- 机炮 2000 → 1828
	C.tick()
	check("M4 机炮: 一次掉 172 发也认, 拉回 2000", W.shGun.left == 2000 and C.has("weap", "20MM left=2000 most=2000 (目标 2000, 掉过 1 次 最近 -172 @burst 钉 wammo)"), W.shGun.left)
	W.shootShape("bomb", 1) -- 炸弹 stack 5 → 4: 没有 most, 第 1 次只记
	C.tick()
	check("M5 炸弹 (没有 most): 第 1 次只记, 不钉", W.shBomb.stack == 4 and C.has("weap", "形钉2") and C.has("weap", "an_m64 stack=4 (目标 5, 掉过 1 次 最近 -1 @bomb)"), W.shBomb.stack)
	W.shootShape("bomb", 1) -- 4 → 3: 第 2 次掉在窗口里 → 钉, 拉回见过的最大 5
	C.tick()
	check("M6 炸弹: 第 2 次掉在窗口里 → 钉住, 拉回见过的最大 5", W.shBomb.stack == 5 and C.has("weap", "an_m64 stack=5 (目标 5, 掉过 2 次 最近 -1 @bomb 钉 wbomb)"), W.shBomb.stack)
	W.shTimer.left -= 1 -- 冷却条: 开炮那一刻也掉 1 → 先被当成弹药钉住
	C.tick()
	check("M7 冷却条: 开炮那一刻跟着掉 → 先被当成弹药钉住 (拉回 600)", W.shTimer.left == 600 and C.has("weap", "RELOAD left=600 most=600 (目标 600, 掉过 1 次 最近 -1 @bomb 钉 wbomb)"), W.shTimer.left)
	C.run(30) -- 0.5 秒: 窗口过去
	W.idle(); C.tick() -- 冷却条自己又掉 1 (窗口外)
	check("M8 冷却条: 窗口外自己往下掉 → 记一次过, 摘掉 (不再拉回)", W.shTimer.left == 599 and C.has("weap", "RELOAD left=599 most=600 (目标 600, 掉过 1 次 最近 -1 @bomb)"), W.shTimer.left)
	W.shootShape("bomb", 1); W.shTimer.left -= 1; C.tick() -- 第 2 炮: 又钉 (炸弹也拉回 5)
	check("M9 第 2 炮: 冷却条又被钉住 (才记了 1 次过)", W.shTimer.left == 600 and W.shBomb.stack == 5 and C.has("weap", "RELOAD left=600 most=600 (目标 600, 掉过 2 次 最近 -1 @bomb 钉 wbomb)"), W.shTimer.left)
	C.run(30); W.idle(); C.tick()
	check("M10 冷却条: 两次都这样 → 永不录用", W.shTimer.left == 599 and C.has("weap", "RELOAD left=599 most=600 (目标 600, 掉过 2 次 最近 -1 @bomb 永不录用)"), W.shTimer.left)
	W.shootShape("bomb", 1); W.shTimer.left -= 1; C.tick()
	check("M11 永不录用之后: 再开炮也不钉 (599 → 598 留着); 别人的那张一直没动", W.shTimer.left == 598 and W.shBomb.stack == 5 and W.shOther.left == 4, W.shTimer.left)
	C.setToggle("wmissile", false)
	W.shMissile.left = 0
	C.tick()
	check("M12 导弹开关关掉: 不再拉回", W.shMissile.left == 0, W.shMissile.left)
	W.shGun.left = nil -- 游戏把表换掉了 / 字段没了
	C.tick()
	check("M13 弹药表被游戏换掉 (left 没了): 候选摘掉, 不炸", C.has("weap", "形4") and not C.has("weap", "20MM") and #C.warns == 0, all(C):sub(1, 700))
end
do
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(60)
	W.shootShape("launch"); C.tick()
	C.run(60 * 12)
	check("M14 形状那边钉住了: 一次都没问过服务器的 Rearm (147: 弹药没掉就不问)", #W.rearmRem.calls == 0 and C.has("weap", "形钉1") and C.has("weap", "补0"), #W.rearmRem.calls .. " | " .. all(C):sub(1, 300))
end
do -- 141 真机: Rearm:InvokeServer() 返回 { ok = true, wanted = 0, stock = 26900, … } —— 服务器没给补
	local C = newCase({ noRearm = true })
	local W = C.W
	W.rearmResult = { ok = true, wanted = 0, stock = 26900, bombs = true, forward = false, outpost = false }
	C.setToggle("wammo", true)
	C.run(60)
	W.live.rockets = 0; W.refreshHud() -- 弹药掉了
	C.run(60 * 20)
	check("M15 服务器连着 3 次 wanted=0: 不再问 (147: 原来改成 60 秒一次, 还是问个没完), dump 头里返回原样带着", #W.rearmRem.calls == 3 and C.lastToast():find("3 次都没给补", 1, true) ~= nil and C.has("weap", "自动补弹上次返回={") and C.has("weap", "wanted=0") and C.has("weap", "补3×"), #W.rearmRem.calls .. " | " .. C.lastToast())
	W.rearmResult = { ok = true, wanted = 2 }
	C.run(60 * 60)
	check("M16 服务器后来给补了: 停着的还是不动 (开关动一下才重新问)", #W.rearmRem.calls == 3, #W.rearmRem.calls)
	C.setToggle("wammo", false); C.setToggle("wammo", true)
	C.run(60 * 40)
	check("M17 开关动一下: 重新问 (这次服务器给补, 界面数字却没回来 → 问满 6 次停)", #W.rearmRem.calls == 9 and C.has("weap", "补9×"), #W.rearmRem.calls)
end

print("── N 143: 自己武器名的表掉一次就钉 / 开火后补拍 GC 名单 / PlaneFlightHud 文字行当第二个裁判")
do -- 名字是自己挂的武器 (设计表里的 size / kind): 掉一次就钉, 不用等第二次
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wammo", true)
	C.setToggle("wbomb", true)
	C.setToggle("wmissile", true)
	C.run(60)
	local mine = { left = 14, most = 14, name = "LAU-68" } -- 自己挂的火箭巢 (设计表里 size = lau68)
	local mineBomb = { kind = "mk84", stack = 4, slot = 2 } -- 自己挂的炸弹 (没有 most)
	W.tables[#W.tables + 1] = mine
	W.tables[#W.tables + 1] = mineBomb
	C.fire(W.designRem, W.json, nil, nil) -- 催一次重扫
	C.run(60 * 3)
	check("N1 名字是自己挂的武器: 候选里记下 (掉过 0 次)", C.has("weap", "LAU-68 left=14 most=14") and C.has("weap", "mk84 stack=4"), all(C):sub(1, 900))
	mine.left -= 2 -- 14 → 12: 第一次掉就钉
	C.fire(W.weapRem, "rockets", 1, 0, 0, 0)
	C.tick()
	check("N2 掉一次就钉住, 当帧拉回 14", mine.left == 14 and C.has("weap", "LAU-68 left=14 most=14 (目标 14, 掉过 1 次 最近 -2 @rockets 钉 wammo)"), tostring(mine.left) .. " | " .. all(C):sub(1, 900))
	mineBomb.stack -= 1 -- 4 → 3: 没有 most, 自己的名字 → 掉一次也钉
	C.fire(W.weapRem, "bomb", 1, 0, 0, 0)
	C.tick()
	check("N3 没有 most 的炸弹表: 自己的名字掉一次也钉 (拉回见过的最大 4)", mineBomb.stack == 4 and C.has("weap", "mk84 stack=4 (目标 4, 掉过 1 次 最近 -1 @bomb 钉 wbomb)"), tostring(mineBomb.stack) .. " | " .. all(C):sub(1, 900))
	local sectionMissile = { left = 2, most = 2, name = "AIM-9L" }
	local sectionBomb = { kind = "an_m64", stack = 19, slot = 3 }
	W.tables[#W.tables + 1], W.tables[#W.tables + 1] = sectionMissile, sectionBomb
	C.fire(W.designRem, W.json, nil, nil); C.run(60 * 3)
	check("N3b 机身舱段设计里的 AIM-9L / an_m64 也进入本机武器名映射", C.has("weap", "AIM-9L left=2 most=2") and C.has("weap", "an_m64 stack=19"), all(C):sub(1, 1000))
	sectionMissile.left -= 1; sectionBomb.stack -= 1
	C.fire(W.weapRem, "launch", 1, 0, 0, 0); C.tick()
	C.fire(W.weapRem, "bomb", 1, 0, 0, 0); C.tick()
	check("N3c 舱段挂载的导弹与炸弹掉数后分别按无限导弹/无限炸弹拉回", sectionMissile.left == 2 and sectionBomb.stack == 19 and C.has("weap", "AIM-9L left=2 most=2") and C.has("weap", "an_m64 stack=19"), tostring(sectionMissile.left) .. "/" .. tostring(sectionBomb.stack))
	local sectionCopy = deepcopy(W.design)
	W.tables[#W.tables + 1] = sectionCopy
	C.fire(W.designRem, W.json, nil, nil); C.run(60 * 3)
	sectionCopy.fuselage.sections[2].missiles = 0
	sectionCopy.fuselage.sections[2].bombs = 0
	C.tick()
	check("N3d 机身舱段设计副本: missiles 与 bombs 实际计数扣减后均回拉到本机装载数", sectionCopy.fuselage.sections[2].missiles == 2 and sectionCopy.fuselage.sections[2].bombs == 19, tostring(sectionCopy.fuselage.sections[2].missiles) .. "/" .. tostring(sectionCopy.fuselage.sections[2].bombs))
end
do -- 开火那一刻才建的弹药表: 补拍一份新名单赶在窗口里扫到
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(150) -- 2.5 秒: 0.02 秒时扫过一遍, 离上次扫描 2 秒 (整遍重扫要 2.5 秒, 这次轮不到它)
	local gc0 = W.gcCalls
	local fresh = { left = 1, most = 2, name = "AIM-9B", next = true } -- 开火那一刻游戏才建出来的表
	W.tables[#W.tables + 1] = fresh
	C.fire(W.weapRem, "launch", 1, 0, 0, 0) -- 开火: 窗口打开
	C.run(20) -- 0.33 秒: 还在窗口里
	check("N4 开火后补拍了一份新名单 (getgc 多调 1 次, 扫2)", W.gcCalls == gc0 + 1 and C.has("weap", "扫2"), "getgc " .. (W.gcCalls - gc0) .. " | " .. all(C):sub(1, 300))
	check("N5 新名单里的新表: 建出来就比 most 少 → 算掉了一次, 钉住拉回 2", fresh.left == 2 and C.has("weap", "AIM-9B left=2 most=2 (目标 2, 掉过 1 次 最近 -1 @launch 钉 wmissile)"), tostring(fresh.left) .. " | " .. all(C):sub(1, 700))
	C.run(60 * 5)
	check("N6 没再开炮: 5 秒里没有再拍", W.gcCalls == gc0 + 1, tostring(W.gcCalls - gc0))
end
do -- PlaneFlightHud/Weapons 那一行文字当第二个裁判 (真机 dump-4: 没有 PlaneFlightFan / Item_*.Count)
	local C = newCase({ noUp = true })
	local W = C.W
	W.items = {} -- 没有 Item_*; 上值里也摸不到弹药表
	W.full.bomb = 5
	W.live.bomb = 5; W.refreshHud()
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 3; W.refreshHud() -- 炸弹 5 → 3: 那一行跟着变
	C.run(60 * 4)
	check("N7 文字行里的数字掉了 2 秒没回来 → 重放游戏的 rearmed 处理, 那一行回来", W.live.bomb == 5 and C.has("weap", "重放1✓") and C.has("weap", "MK84#1=5/5(wbomb)") and C.has("weap", "界面行: RAIJU 2  MK84 5  LAU68 14"), all(C):sub(1, 800))
	local C2 = newCase({ noUp = true })
	local W2 = C2.W
	W2.items = {}
	W2.full.bomb = 5
	W2.live.bomb = 5; W2.refreshHud()
	C2.fire(W2.designRem, W2.json, nil, nil)
	C2.setToggle("wmissile", true) -- 只开导弹
	C2.run(60)
	W2.live.bomb = 3; W2.refreshHud()
	C2.run(60 * 4)
	check("N8 只开导弹: 炸弹那一行的数字掉了不管 (不重放)", W2.live.bomb == 3 and not C2.has("weap", "重放") and #C2.warns == 0, tostring(W2.live.bomb) .. " | " .. all(C2):sub(1, 300))
end

print("── V 148: 真机 dump-6 / log-11 对症 —— 常量表找处理函数重放 / 窗口外的补钉 / 在空中不问服务器")
do -- 148: getconnections 走不通: 按常量表找 Weapons 的处理函数重放 (只认识 rearmed 的别的函数不乱调)
	local C = newCase({ noUp = true, noConn = true, byConst = true })
	local W = C.W
	local decoyCalled = false
	W.fnConsts[function() decoyCalled = true end] = { "rearmed" } -- 只认识 rearmed: 不是 OnClientEvent 的处理函数
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 4)
	check("V1 常量表找到处理函数: 重放生效 (重放1✓), 弹药回满, 不问服务器", W.live.bomb == 2 and C.has("weap", "重放1✓") and #W.rearmRem.calls == 0, tostring(W.live.bomb) .. " | " .. all(C):sub(1, 400))
	check("V2 只认识 rearmed 的函数不被乱调", not decoyCalled, tostring(decoyCalled))
end
do -- 148: 常量表也没有: 状态行写明原因, 退到服务器
	local C = newCase({ noUp = true, noConn = true, byConst = true })
	local W = C.W
	W.fnConsts[W.onRearmed] = nil
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 12)
	check("V3 两条路都走不通: 状态行写明原因 (重放×(没找到…)), 退到服务器的 Rearm", C.has("weap", "重放×(") and C.has("weap", "没找到") and #W.rearmRem.calls >= 2, all(C):sub(1, 400))
end
do -- 148: 窗口外掉的 / 开出来就亏空的也补钉 (dump-6: 20MM 40 张里 2/3「掉过 0 次」, 导弹 1/2、火箭 6/14 没拉满)
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wammo", true)
	C.run(60)
	C.fire(W.weapRem, "rockets", 1, 0, 0, 0) -- 开一炮: 30 秒补钉窗口打开 (补拍快扫跟着跑完)
	C.run(40) -- 0.66 秒后: 0.4 秒窗口已经关了
	local stray = { left = 1512, most = 2000, name = "20MM" } -- 这时候才登场: 掉在窗口外的漏钉 (真机: 跟钉住的 2000/2000 同一种表)
	W.tables[#W.tables + 1] = stray
	C.fire(W.designRem, W.json, nil, nil) -- 催一次重扫 (dirty 重扫带 2.5 秒节流: 一口气跑够 3.3 秒它才发生)
	C.run(60 * 20)
	check("V4 名字是自己挂的武器 + 比目标少 → 不等窗口, 补钉拉回 2000 (行里带 (补))", stray.left == 2000 and C.has("weap", "20MM left=2000 most=2000 (目标 2000, 掉过 0 次 钉 wammo(补))"), tostring(stray.left) .. " | " .. all(C):sub(1, 800))
end
do -- 148: 游戏说在空中: 不问服务器 (145 真机 22 次 + dump-6 那趟 3 次, 25 次全拒)
	local C = newCase({ noUp = true, noRearm = true })
	local W = C.W
	W.cargoRem:InvokeServer("flight", "save", { state = { airborne = true } })
	C.setToggle("wbomb", true)
	C.run(60)
	W.live.bomb = 0; W.refreshHud()
	C.run(60 * 40)
	check("V5 在空中: 一次都不问服务器, 状态行 跳(空)", #W.rearmRem.calls == 0 and C.has("weap", "跳(空)"), tostring(#W.rearmRem.calls) .. " | " .. all(C):sub(1, 300))
end

do -- 167: 武器进全录 —— 开关一个没开, 开火 / 服务器推送也要记进 weap dump (和日志)
	local C = newCase()
	local W = C.W
	C.run(10)
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1") -- 开关全关着
	C.tick()
	check("W1 开关关着开火也记: dump 里有「往来 发 bomb 1 mk84 …」", C.has("weap", "往来 发 bomb 1 mk84") and C.has("weap", "往来1发0收"), all(C):sub(1, 400))
	C.push("rearmed", 42, true) -- 服务器推一条
	C.tick()
	check("W2 服务器推送也记: dump 里有「往来 收 rearmed 42 true」", C.has("weap", "往来 收 rearmed 42 true") and C.has("weap", "往来1发1收") and #C.conns > 0, all(C):sub(1, 400))
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1") -- 同一条再来一次: 合并成 ×2, 不再占一行
	C.tick()
	check("W3 一样的行合并 ×N", C.has("weap", "往来 发 bomb 1 mk84 0 0 0 ×2"), all(C):sub(1, 500))
	C.F.rec = true -- 录制开: 逐次开火时间戳必须进日志, 不能只在 dump 内存里
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1"); C.tick()
	C.fire(W.weapRem, "bomb", 1, "mk84", 0, 0, 0, "4:1"); C.tick()
	C.run(40)
	local shotLog = table.concat(C.logs, "\\n")
	local shotLines = 0
	for _ in shotLog:gmatch("开火#%d+ %d%d:%d%d:%d%d") do shotLines += 1 end
	check("W3b 连续两发逐条写日志: 各自带时间戳, 不被往来聚合吞掉", shotLines >= 2 and shotLog:find("bomb 1 mk84", 1, true) ~= nil, shotLog:sub(-500))
	C.setToggle("wbomb", true)
	W.live.bomb = 0
	C.tick()
	check("W4 开火即补 (有钉住的表才有得拉): 开关开着不炸, 往来照记", #C.warns == 0 and C.has("weap", "往来2发"), all(C):sub(1, 300))
end

do -- 候选表上限: 扫描过程中即时计数, 不允许一轮 GC 扫描突破 4000 张
	local C = newCase()
	local W = C.W
	C.fire(W.designRem, W.json, nil, nil)
	C.setToggle("wmissile", true)
	C.run(60)
	for i = 1, 4100 do W.tables[#W.tables + 1] = { left = 2, most = 2, name = "AIM-9B" } end
	C.fire(W.designRem, W.json, nil, nil) -- 触发重扫; 原有候选也计入上限
	C.run(60 * 5)
	local n = tonumber(all(C):match("形(%d+) 形钉"))
	check("候选表严格限制 4000 张, 达上限仍继续完成扫描", n == 4000, "候选数 " .. tostring(n) .. " | " .. all(C):sub(1, 500))
end

print(`weap self-test: {NOK} ok, {NFAIL} FAIL`)
print(NFAIL == 0 and "WEAP_OK" or "WEAP_FAIL")
