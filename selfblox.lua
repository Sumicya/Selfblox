-- Selfblox · 单文件 · 一次 loadstring · 一个面板 · 六页清单
--
-- Copyright (C) 2026 Sumicya
-- SPDX-License-Identifier: GPL-3.0-or-later
-- 本程序是自由软件: 你可以按自由软件基金会发布的 GNU 通用公共许可证第 3 版(或你选择的更高版本)重新分发和/或修改它。
-- 本程序的发布是希望它有用, 但不含任何担保; 甚至不含对适销性或特定用途适用性的默示担保。详见 GNU 通用公共许可证。
-- 你应当随本程序收到一份 GNU 通用公共许可证副本(仓库里的 LICENSE); 如果没有, 见 <https://www.gnu.org/licenses/>。
-- 单文件被单独转走时, 这几行是唯一还跟着走的声明, 别删。
--
-- 用法:  loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/main/selfblox.lua"))()
-- 覆盖:  执行前 _G.SB = { spd = 60, flyspd = 80, only = {"moc", "sibs"} }; 优先级 _G.SB > Selfblox.json > 默认值
-- 卸载:  _G.SB_UNLOAD() (重跑会自动先卸载); 版本: 下面的 VERSION 是唯一来源, 面板标题 / 诊断快照 / 启动打印都读它
-- 核对:  用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务都拿官方 API dump 对过一遍 (tools/apiscan.py)。取不存在的属性本身就会抛错 —— 131 / 132 就是加载期取了 UserInputService.KeyboardInputBegan, 整份脚本没加载。

-- 约定:  一个功能 = 一个顶层函数 + 清单里一行 feature{}; 原生属性优先; 语法基线是 Luau (字符串插值 / 复合赋值 / if 表达式), Lua 5.4 解析不了。
-- 结构:  六页各自包在 (function() ... end)(); 里。Luau 一个函数里同时在作用域内的局部变量最多 200 个, 超了整份脚本编译失败、loadstring 返回 nil (140 就是这么没菜单的);
--        飞机诊断探针已抽成独立安装器; 新增 plane 逻辑优先抽成局部 helper/独立职责, 不要继续堆顶层 local; 提交前跑 tools/compilecheck.py (-O0/-O1/-O2 三档都要编得过)。

local VERSION = "26.12.20.3.179" -- 单一版本来源; tools/run_*_test.py 会核对这里和 VERSION 文件一致

if rawget(_G, "SB_UNLOAD") then _G.SB_UNLOAD() end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local RS = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local me = Players.LocalPlayer
local rootOk, rootValue = false, nil
if type(gethui) == "function" then rootOk, rootValue = pcall(gethui) end
local ROOT = (rootOk and typeof(rootValue) == "Instance" and rootValue) or game:GetService("CoreGui") -- gethui 失败/返回无效值时退回 CoreGui

-- ───────── 配置: _G.SB 覆盖 > JSON > 默认 ─────────
local O = type(rawget(_G, "SB")) == "table" and _G.SB or {}
local FILE, saved = "Selfblox.json", {}
local function readConfig(path)
	if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
	local okExists, exists = pcall(isfile, path)
	if not okExists or not exists then return nil end
	local okRead, raw = pcall(readfile, path)
	if not okRead or type(raw) ~= "string" then return nil end
	local okDecode, decoded = pcall(Http.JSONDecode, Http, raw)
	if not okDecode or type(decoded) ~= "table" then return nil end
	local schema = rawget(decoded, "_selfblox_schema")
	if schema ~= nil then
		if type(schema) ~= "number" then return nil end
		if schema > 1 then return nil, nil, false, true end -- 新版本配置不被旧脚本覆盖
		if schema ~= 1 then return nil end
		local revision = rawget(decoded, "_selfblox_revision")
		if type(revision) ~= "number" or revision < 0 or revision % 1 ~= 0 or revision == math.huge then return nil end
		local data = {}
		for key, value in pairs(decoded) do
			if key ~= "_selfblox_schema" and key ~= "_selfblox_revision" then data[key] = value end
		end
		return data, revision, false
	end
	return decoded, 0, true -- 旧版直接保存配置对象
end
local mainData, mainRevision, mainLegacy, mainFuture = readConfig(FILE)
local configRevision, needsConfigMigration = 0, false
local configReadOnly = mainFuture == true -- 来自更新 schema 的配置不被旧脚本覆盖
if mainData and not mainLegacy then
	saved, configRevision = mainData, mainRevision
elseif mainData then
	saved, configRevision, needsConfigMigration = mainData, mainRevision, true
end
local function cloneConfig(data)
	local copy = {}
	for k, v in pairs(data) do copy[k] = v end
	return copy
end
local CONFIG_SCHEMA = {
	clock = { kind = "enum", values = { "12", "24" } },
	pos = { kind = "pair" },
	steerpos = { kind = "pair", optional = true },
	only = { kind = "string_list", optional = true, max = 16 },
	tab = { kind = "string", max = 32 },
	turncap = { kind = "number", min = 0.2, max = 2.5 },
	carmaxstuds = { kind = "number", min = 1, max = 10000 },
	hornkey = { kind = "keycode" },
	ackey = { kind = "keycode" },
	deckey = { kind = "keycode" },
}
local CONFIG_WARNED, KNOWN = {}, {}
local function registerConfig(k, default)
	if CONFIG_SCHEMA[k] or default == nil then return end
	local kind = type(default)
	if kind == "boolean" or kind == "number" or kind == "string" or kind == "table" then
		CONFIG_SCHEMA[k] = { kind = kind, max = 128 }
	end
end
local function validConfig(k, value)
	if value == nil then return true, nil end
	local schema = CONFIG_SCHEMA[k]
	if not schema then return false end
	local kind = schema.kind
	if kind == "boolean" then return type(value) == "boolean", value end
	if kind == "number" then
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
		if schema.min then value = math.max(schema.min, value) end
		if schema.max then value = math.min(schema.max, value) end
		return true, value
	end
	if kind == "string" then
		return type(value) == "string" and #value <= (schema.max or 128), value
	end
	if kind == "enum" then
		return table.find(schema.values, value) ~= nil, value
	end
	if kind == "keycode" then
		if type(value) ~= "string" or #value > 32 then return false end
		local ok, key = pcall(function() return Enum.KeyCode[value] end)
		return ok and key ~= nil, value
	end
	if kind == "pair" then
		if type(value) ~= "table" then return false end
		local x, y = rawget(value, 1), rawget(value, 2)
		if type(x) ~= "number" or type(y) ~= "number" then return false end
		if x ~= x or y ~= y or x == math.huge or x == -math.huge or y == math.huge or y == -math.huge then return false end
		for key in pairs(value) do if key ~= 1 and key ~= 2 then return false end end
		return true, { x, y }
	end
	if kind == "string_list" then
		if type(value) ~= "table" then return false end
		local out, n = {}, 0
		for key, item in pairs(value) do
			if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > (schema.max or 16) then return false end
			if type(item) ~= "string" or #item > 32 then return false end
			n += 1
			out[key] = item
		end
		if n ~= #value then return false end
		for i = 1, n do if rawget(value, i) == nil then return false end end
		return true, out
	end
	if kind == "table" then return type(value) == "table", value end
	return false
end
local function configWarning(k)
	if not CONFIG_WARNED[k] then
		CONFIG_WARNED[k] = true
		warn(`[Selfblox] 配置 {k} 类型或取值无效，已回退`)
	end
end
local function opt(k, default)
	KNOWN[k] = true
	registerConfig(k, default)
	local override = rawget(O, k)
	if override ~= nil then
		local ok, value = validConfig(k, override)
		if ok then return value end
		configWarning(k)
	end
	local stored = rawget(saved, k)
	if stored ~= nil then
		local ok, value = validConfig(k, stored)
		if ok then return value end
		configWarning(k)
	end
	local ok, value = validConfig(k, default)
	return if ok then value else default
end
local function encodeConfig(data, revision)
	local payload = cloneConfig(data)
	payload._selfblox_schema, payload._selfblox_revision = 1, revision
	return Http:JSONEncode(payload)
end
local function persistConfig()
	if configReadOnly then warn("[Selfblox] 配置来自更新版本，只读运行，不覆盖配置文件"); return false end
	if type(writefile) ~= "function" then return false end
	local nextRevision = configRevision + 1
	local okMainEncode, mainText = pcall(encodeConfig, saved, nextRevision)
	if not okMainEncode then
		warn("[Selfblox] 配置编码失败，保留上次有效文件")
		return false
	end
	local okMain, mainError = pcall(writefile, FILE, mainText)
	if not okMain then warn(`[Selfblox] 配置保存失败: {tostring(mainError)}`); return false end
	configRevision, needsConfigMigration = nextRevision, false
	return true
end
local function save(k, value)
	KNOWN[k] = true
	registerConfig(k, value)
	local ok, normalized = validConfig(k, value)
	if not ok then configWarning(k); return false end
	saved[k] = normalized
	persistConfig()
	return true
end
local CLOCK12 = opt("clock", "12") ~= "24" -- 12 小时制默认; _G.SB = { clock = "24" } 切 24
local function clock(sec) return os.date(((if CLOCK12 then "%I" else "%H")) .. ((if sec then ":%M:%S" else ":%M"))) end

-- ───────── 公共 ─────────
local LOGFILE, PREVLOG, DUMPFILE = "Selfblox_log.txt", "Selfblox_log.prev.txt", "selfblox_dump.txt"
local alive, DUMP = { value = true }, {}
-- 所有可释放资源统一归属作用域；清理逆序执行、幂等，单项失败不阻断后续。
local function newScope(parent)
	local scope = { closed = false, cleanups = {} }
	function scope:defer(fn)
		if self.closed then pcall(fn); return end
		self.cleanups[#self.cleanups + 1] = fn
	end
	function scope:child() return newScope(self) end
	function scope:close()
		if self.closed then return end
		self.closed = true
		for i = #self.cleanups, 1, -1 do pcall(self.cleanups[i]) end
		table.clear(self.cleanups)
	end
	if parent then parent:defer(function() scope:close() end) end
	return scope
end
local rootScope = newScope()
-- 作用域按 coroutine 绑定，回调/任务即使 yield 也不会污染其他线程的资源归属。
local activeScopes = setmetatable({}, { __mode = "k" })
local MAIN_THREAD = {}
local function currentScope()
	return activeScopes[coroutine.running() or MAIN_THREAD] or rootScope
end
local function withinScope(scope, fn, ...)
	local thread = coroutine.running() or MAIN_THREAD
	local previous = activeScopes[thread]
	activeScopes[thread] = scope
	local result = table.pack(pcall(fn, ...))
	activeScopes[thread] = previous
	if not result[1] then error(result[2], 0) end
	return table.unpack(result, 2, result.n)
end
local function withScope(scope, fn, ...)
	local result = table.pack(pcall(withinScope, scope, fn, ...))
	if not result[1] then scope:close(); error(result[2], 0) end
	return table.unpack(result, 2, result.n)
end
local function spawn(fn, ...)
	local owner = currentScope()
	local thread = task.spawn(function(...) if not owner.closed then return withinScope(owner, fn, ...) end end, ...)
	if thread and task.cancel then owner:defer(function() pcall(task.cancel, thread) end) end
	return thread
end
local function delay(seconds, fn, ...)
	local owner = currentScope()
	local thread = task.delay(seconds, function(...) if not owner.closed then return withinScope(owner, fn, ...) end end, ...)
	if thread and task.cancel then owner:defer(function() pcall(task.cancel, thread) end) end
	return thread
end
local function trackInstance(instance)
	currentScope():defer(function() pcall(function() instance:Destroy() end) end)
	return instance
end
local ownTbl = setmetatable({ [O] = true, [saved] = true, [DUMP] = true, [KNOWN] = true, [CONFIG_SCHEMA] = true, [CONFIG_WARNED] = true, [rootScope] = true, [activeScopes] = true, [MAIN_THREAD] = true }, { __mode = "k" }) -- 自家表登记: 避免 GC 扫到 Selfblox 自己的状态表
local function dumpKeys() local ks = {}; for k in pairs(DUMP) do ks[#ks + 1] = k end; table.sort(ks); return ks end
local function on(sig, fn)
	local owner = currentScope()
	local connection = sig:Connect(function(...)
		if not owner.closed then return withinScope(owner, fn, ...) end
	end)
	owner:defer(function() pcall(function() connection:Disconnect() end) end)
	return connection
end
local function mk(cls, props, parent)
	local instance = trackInstance(Instance.new(cls))
	for k, v in pairs(props) do instance[k] = v end
	instance.Parent = parent
	return instance
end
local function tap(i) return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 end
local function newFoldGesture(onTap, threshold) -- 位移阈值优先于 DragStart, 避免事件时序导致拖动被算作点击
	local active, kind, origin, dragged = nil, nil, nil, false
	threshold = threshold or 10
	return {
		begin = function(input)
			if active == nil and tap(input) then
				active, kind, origin, dragged = input, input.UserInputType, input.Position, false
			end
		end,
		move = function(input)
			if active == nil or dragged then return end
			local movement = input.UserInputType == Enum.UserInputType.MouseMovement
				or (kind == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch and input == active)
			if movement and origin then
				local delta = input.Position - origin
				if delta.Magnitude >= threshold then dragged = true end
			end
		end,
		drag = function()
			if active ~= nil then dragged = true end
		end,
		finish = function(input)
			if active == nil or (input ~= active and not (kind == Enum.UserInputType.MouseButton1 and input.UserInputType == kind)) then return false end
			local clicked = not dragged
			active, kind, origin, dragged = nil, nil, nil, false
			if clicked then onTap() end
			return clicked
		end,
		cancel = function() active, kind, origin, dragged = nil, nil, nil, false end,
	}
end
local function hum() local c = me.Character; return c and c:FindFirstChildOfClass("Humanoid") end
local function mine(d) local c = me.Character; return c ~= nil and (d == c or d:IsDescendantOf(c)) end -- 零件是不是我人物的: 重生那几秒 Character 是 nil, IsDescendantOf(nil) 在真引擎里会抛错
local function isChar(p) local m = p and p:FindFirstAncestorOfClass("Model"); return m ~= nil and m:FindFirstChildOfClass("Humanoid") ~= nil end
local function root() local c = me.Character; return c and (c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Root")) end
local function flat(v) v = Vector3.new(v.X, 0, v.Z); if v.Magnitude > 1e-3 then return v.Unit end; return nil end
-- 临时属性补丁: 仅在属性仍等于本脚本最后写入值时还原, 不覆盖游戏/其他脚本后续写入。
local function patchValue(store, object, property, value)
	if object == nil then return false end
	local fields = store[object]
	if not fields then fields = {}; store[object] = fields end
	local state = fields[property]
	local okRead, current = pcall(function() return object[property] end)
	if not okRead then return false end
	if not state then
		state = { original = current, last = nil, written = false }
		fields[property] = state
	elseif state.written and current ~= state.last then
		state.original = current -- 游戏在两次补丁之间改值: 将最新外部值作为恢复基线
	end
	local ok, err = pcall(function() object[property] = value end)
	if not ok then return false, err end
	local okRead, actual = pcall(function() return object[property] end)
	state.last, state.written = if okRead then actual else value, true
	return true
end
local function restorePatches(store)
	for object, fields in pairs(store) do
		local attached = true
		if typeof(object) == "Instance" then
			local okParent, parent = pcall(function() return object.Parent end)
			attached = okParent and parent ~= nil
		end
		if attached then
			for property, state in pairs(fields) do
				if state.written then
					pcall(function()
						if object[property] == state.last then object[property] = state.original end
					end)
				end
			end
		end
	end
	table.clear(store)
end
local function reclipAll(col) restorePatches(col) end -- 角色与载具共用同一套条件恢复
local function nn(v) return tonumber(v) or 0 end -- 诊断/日志里的引擎数字: 拿不到就 0, 不能因为一个属性缺失把整份 dump 弄炸
local function hint(name, list) name = name:lower(); for _, h in ipairs(list) do if name:find(h, 1, true) then return h end end; return nil end
local function idx(t, k) return t[k] end
local function fmt(v, depth, lim)
	local t = typeof(v)
	if t == "Instance" then return v:GetFullName()
	elseif t == "Vector3" then return string.format("(%.1f,%.1f,%.1f)", v.X, v.Y, v.Z)
	elseif t == "Vector2" then return string.format("(%.1f,%.1f)", v.X, v.Y)
	elseif t == "CFrame" then return fmt(v.Position)
	elseif t == "buffer" and buffer and buffer.len then
		local n = buffer.len(v)
		local b = {}
		for i = 0, math.min(n, 48) - 1 do b[i + 1] = string.format("%02x", buffer.readu8(v, i)) end
		return `buf[{n}]:{table.concat(b)}{(if n > 48 then "…" else "")}`
	elseif t == "string" then return '"' .. v:sub(1, lim or 120) .. '"'
	elseif t == "table" then
		if (depth or 0) >= 3 then return "{…}" end
		local o, maxK = {}, if (lim or 120) > 120 then 32 else 16
		for k, x in next, v do o[#o + 1] = `{tostring(k)}={fmt(x, (depth or 0) + 1, lim)}`; if #o >= maxK then break end end
		return "{" .. table.concat(o, ",") .. "}"
	end
	return tostring(v)
end

-- ───────── 共享 __namecall 钩子: 各模块登记 handler, 最后一个撤掉时才还原, 避免多模块互相覆盖 ─────────
local ncHandlers, ncOrder, ncRaw = {}, {}, nil
local hookCleanupRegistered = false
local function ncDispatch(self, method, ...)
	for _, id in ipairs(ncOrder) do
		local handler = ncHandlers[id]
		if handler and handler.methods[method] then
			local ok, packed = pcall(handler.fn, self, method, ...)
			if ok and packed ~= nil then return table.unpack(packed, 1, packed.n) end
			if not ok and not handler.warned then
				handler.warned = true
				warn(`[Selfblox] namecall handler {id}: {tostring(packed)}`)
			end
		end
	end
	if type(ncRaw) == "function" then return ncRaw(self, ...) end -- 保留安装本 hook 前的完整 namecall 链
	local ok, methodFn = pcall(idx, self, method)
	if ok and type(methodFn) == "function" then return methodFn(self, ...) end
	return nil
end
local function ncRemoveOrder(id)
	for i = #ncOrder, 1, -1 do
		if ncOrder[i] == id then table.remove(ncOrder, i) end
	end
end
local function ncDel(id)
	ncHandlers[id] = nil
	ncRemoveOrder(id)
	if ncRaw and next(ncHandlers) == nil then
		local ok, err = pcall(hookmetamethod, game, "__namecall", ncRaw)
		if ok then ncRaw = nil else warn(`[Selfblox] namecall hook restore: {tostring(err)}`) end
	end
end
local function ncAdd(id, methods, fn)
	if not ncHandlers[id] then ncOrder[#ncOrder + 1] = id end
	ncHandlers[id] = { methods = methods, fn = fn }
	if not ncRaw then
		if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
			ncHandlers[id] = nil; ncRemoveOrder(id); return false
		end
		local callback = function(self, ...)
			local ok, method = pcall(getnamecallmethod)
			if not ok then
				if type(ncRaw) == "function" then return ncRaw(self, ...) end
				return nil
			end
			return ncDispatch(self, method, ...)
		end
		local wrapped = callback
		if type(newcclosure) == "function" then
			local ok, closure = pcall(newcclosure, callback)
			if ok and type(closure) == "function" then wrapped = closure end
		end
		local ok, original = pcall(hookmetamethod, game, "__namecall", wrapped)
		if not ok or type(original) ~= "function" then
			ncHandlers[id] = nil; ncRemoveOrder(id)
			warn(`[Selfblox] namecall hook install failed: {tostring(original)}`)
			return false
		end
		ncRaw = original
		if not hookCleanupRegistered then
			hookCleanupRegistered = true
			rootScope:defer(function()
				table.clear(ncHandlers)
				table.clear(ncOrder)
				if ncRaw then
					local restored = pcall(hookmetamethod, game, "__namecall", ncRaw)
					if restored then ncRaw = nil end
				end
			end)
		end
	end
	return true
end

-- ───────── UI: 一个 ScreenGui, 标题条(原生 UIDragDetector 拖) + 页签 + 每模块一页 ─────────
local FONT, WHITE = Enum.Font.GothamBold, Color3.new(1, 1, 1)
local BG, ON, OFF = Color3.fromRGB(20, 22, 28), Color3.fromRGB(38, 125, 85), Color3.fromRGB(48, 50, 60)
local LIT, CLEAR = Color3.fromRGB(150, 235, 170), 0.9 -- CLEAR = 面板底色透明度
local function lit(b, on) b.BackgroundColor3 = on and ON or OFF; b.TextColor3 = on and LIT or WHITE end -- 开着/按着/当前页: 底色只剩 10%, 看不出颜色, 状态靠字色
local PW, ROW = 184, 26 -- 面板宽 200 → 184, 半行按钮 100 → 92; 名字避开下面的控件表 W
local BODY_MAX_H = 420 -- 菜单固定视口高度, 超出内容通过上下滚动查看
local gui = mk("ScreenGui", { Name = "Selfblox", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 99999 }, ROOT)
local runtimeHooks = { pageInfos = nil, dumpNow = nil, FX = nil } -- finalize/HUD 填充的晚绑定运行时引用
local function ownGui(g) local p = g; while p do if p == gui or p == runtimeHooks.FX then return true end; p = p.Parent end; return false end -- 自家界面物件: moc 的界面探针和 grab 的按钮清单共用

-- 167: 字号统一小: 控件 10 / 小字 9 / 组头 10 / 标题 11 (原来 11/12/13/14/16 混着, 挤进 1/3 格的反而更小)
local TS, TS_TIP, TS_HEAD, TS_TITLE = 10, 9, 10, 11
local BASE = { BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = TS, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center }
local ORD = 0
local function ord() ORD = ORD + 1; return ORD end -- UIListLayout 按创建顺序排
local function ui(cls, parent, w, props) -- w=nil 整行, w=0.5 半行
	local i = trackInstance(Instance.new(cls))
	for k, v in pairs(BASE) do i[k] = v end
	i.Size, i.LayoutOrder = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), ord()
	for k, v in pairs(props or {}) do i[k] = v end
	i.Parent = parent
	return i
end
local function row(parent, h)
	local f = mk("Frame", { Size = UDim2.new(1, 0, 0, h or ROW), BackgroundTransparency = 1, LayoutOrder = ord() }, parent)
	mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 0) }, f)
	return f
end
-- 帮助行要能自己长高: 184px 宽里放不下的会换行, 而 ui() 给的是固定 26px 高, 第二行等于写了看不见。
local function text(parent, s, w) return ui("TextLabel", parent, w, { Text = s, BackgroundTransparency = 1, TextSize = TS_TIP, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd }) end -- 158: 说明压一行小字, 放不下末尾省略 (主人选「压成一行小字」)
local function btn(parent, s, fn, w)
	local b = ui("TextButton", parent, w, { Text = s })
	on(b.Activated, function() fn(b) end)
	return b
end
local function toggle(parent, s, init, fn, w) -- 返回 set(v): 代码里也能翻状态 (第二个返回值是按钮本身, 排版用)
	local b, st = ui("TextButton", parent, w), nil
	local function set(v, quiet) st = v; b.Text = s .. ((if v then " 开" else " 关")); lit(b, v); if not quiet then fn(v) end end
	set(init, true)
	on(b.Activated, function() set(not st) end)
	return set, b
end
local heldReleases = {} -- 还按着的按住钮; 卸载时逐个松开
local function hold(parent, s, fn, w) -- 按住 fn(true) 松开 fn(false)
	-- 按钮自己的 InputEnded 只在指针还在按钮上时才来: 滑出去松手 / 按住途中卸载, fn(false) 永远不会到 = 功能卡在"按着"
	local b, held, input = ui("TextButton", parent, w, { Text = s, AutoButtonColor = false }), false, nil
	local function release(i)
		if held and (i == nil or i == input) then -- 只释放按下它的那根手指, 多指触屏不互相串
			held, input = false, nil
			if b.Parent then lit(b, false) end
			pcall(fn, false)
		end
	end
	local releaseOnClose = function() release(nil) end
	heldReleases[#heldReleases + 1] = releaseOnClose
	currentScope():defer(releaseOnClose)
	on(b.InputBegan, function(i)
		if tap(i) and not held then
			held, input = true, i
			lit(b, true)
			local ok, applied = pcall(fn, true)
			if not ok or applied == false then release(nil) end
		end
	end)
	on(b.InputEnded, release)
	on(UIS.InputEnded, release) -- 全局兜底: 指针在哪儿松手都算
	on(UIS.WindowFocusReleased, function() release(nil) end)
	return b
end
local function num(parent, s, S, k, w, savek) -- 直接绑 S[k], 改完自动存盘; savek 缺省 = k
	local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, parent) -- 整行分两格: 左 0.6 标签, 右 0.4 输入框 (157: 标签槽 0.5→0.6, 4+ 汉字不再切)
	if s then ui("TextLabel", f, nil, { Text = s, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) }) end -- 158: 对称 0.5/0.5 (157 的 0.6/0.4 把居中搞歪了, 主人「居中给你改成东倒西歪」)
	local tb = mk("TextBox", { Size = UDim2.fromScale((if s then 0.5 else 1), 1), Position = UDim2.fromScale((if s then 0.5 else 0), 0), BackgroundTransparency = 1, Font = FONT, TextSize = TS, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[k]), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
	on(tb.FocusLost, function() local v = tonumber(tb.Text); if v and v == v and v ~= math.huge and v ~= -math.huge then S[k] = v; save(savek or k, v) end; tb.Text = tostring(S[k]) end) -- nan/inf 存进配置会让 JSONEncode 抛错, 之后每次改设置都失败
	return f
end

local cam0 = workspace.CurrentCamera
local vp = (cam0 and cam0.ViewportSize) or Vector2.new(800, 600) -- 相机还没就绪时读 ViewportSize 直接抛错, 面板一个都建不出来
local pos = opt("pos", { vp.X / 2 - PW / 2, vp.Y * 0.3 })
local title = mk("TextButton", { Name = "SB_Title", Size = UDim2.fromOffset(PW, ROW), Position = UDim2.fromOffset(math.clamp(pos[1], 0, math.max(vp.X - PW, 0)), math.clamp(pos[2], 0, math.max(vp.Y - ROW, 0))), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = TS_TITLE, TextColor3 = WHITE, Text = VERSION, TextXAlignment = Enum.TextXAlignment.Center, AutoButtonColor = false }, gui)
mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, title)
local bodyH = math.max(ROW * 2, math.min(BODY_MAX_H, vp.Y - ROW * 2 - 12))
local folded = opt("fold", false)
local body = mk("Frame", { Name = "SB_Body", Size = UDim2.fromOffset(PW, bodyH), Position = title.Position + UDim2.fromOffset(0, ROW), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Visible = not folded }, gui)
local gesture = newFoldGesture(function() folded = not folded; body.Visible = not folded; save("fold", folded) end)
on(title.InputBegan, gesture.begin)
on(UIS.InputChanged, gesture.move) -- 触屏/鼠标移动达到阈值立即取消点击
on(UIS.InputEnded, gesture.finish) -- 全局松开兜底
on(UIS.WindowFocusReleased, gesture.cancel)
on(title:GetPropertyChangedSignal("Position"), function() body.Position = title.Position + UDim2.fromOffset(0, ROW) end)
local tabs = row(body)
tabs.Size = UDim2.new(1, 0, 0, ROW)
local scroll = mk("ScrollingFrame", { Name = "SB_MenuScroll", Position = UDim2.fromOffset(0, ROW), Size = UDim2.new(1, 0, 1, -ROW), Active = true, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageTransparency = 0.25, VerticalScrollBarInset = Enum.ScrollBarInset.None, ScrollingDirection = Enum.ScrollingDirection.Y, CanvasSize = UDim2.new(0, 0, 0, 0), ElasticBehavior = Enum.ElasticBehavior.WhenScrollable }, body)
local fitActivePage -- 视口变化时夹住标题栏; 短页收掉多余高度, 长页仍由菜单滚动
fitActivePage = function()
	local v = cam0 and cam0.ViewportSize or vp
	if v.X <= 0 or v.Y <= 0 then return end
	local contentH = scroll.CanvasSize.Y.Offset
	local h = math.max(ROW * 2, math.min(BODY_MAX_H, v.Y - ROW * 2 - 12, ROW + contentH))
	body.Size = UDim2.fromOffset(PW, h)
	local p = title.Position
	local y = math.clamp(p.Y.Offset, 0, math.max(v.Y - ROW - h - 8, 0))
	local x = math.clamp(p.X.Offset, 0, math.max(v.X - PW, 0))
	if x ~= p.X.Offset or y ~= p.Y.Offset then title.Position = UDim2.fromOffset(x, y); save("pos", { x, y }) end
end
local drag = mk("UIDragDetector", { BoundingUI = gui }, title)
on(drag.DragStart, gesture.drag) -- 只有实际进入拖动状态才取消本次点击
on(drag.DragEnd, function() save("pos", { title.Position.X.Offset, title.Position.Y.Offset }) end)
if cam0 then on(cam0:GetPropertyChangedSignal("ViewportSize"), fitActivePage) end

local toastL = mk("TextLabel", { Name = "SB_Toast", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = BG, BackgroundTransparency = 0.2, BorderSizePixel = 0, Font = FONT, TextSize = TS_TITLE, TextColor3 = WHITE, Visible = false }, gui)
mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, toastL)
local toastN = 0
local function toast(s) -- 卸载后 / 面板已销毁: 直接丢弃, 不往死标签上写字
	if not alive.value or not toastL.Parent then return end
	toastN = toastN + 1; local n = toastN
	local inset = GuiService:GetGuiInset()
	toastL.Position = UDim2.new(0.5, 0, 0, inset.Y + 8) -- ScreenGui 忽略安全区, 提示手动避开 Roblox 顶栏
	toastL.Text, toastL.Visible = s, true
	delay(2, function() if alive.value and toastN == n and toastL.Parent then toastL.Visible = false end end)
end

-- ═════════ 注册表 (表驱动): 一个功能 = 一个顶层函数 + 这里追加一行 feature{...} ═════════
-- 建页 / 存盘 / 每帧连接 / 卸载 / 诊断全从这张表生成. 清单顺序 = 页内控件顺序.
-- 行字段: id 页名 · kind 控件种类 (缺省 toggle) · key 状态键 · label 文字 · w 宽 (缺省半行, text 整行) · h 行高 · save 存盘键 · def 默认值 · num={键, 默认} 紧跟的数字框 · set(v) 变了调 (返回 false = 弹回关) · tick(dt) 开着每帧调 (sig="render" 走 PreRender) · off() 关掉/卸载调 · init(page) 建好后调一次 · fn 按钮回调 · dump 诊断提供者 · info() 页状态追加
local F, S, W, FEATURES, ACTIVE = {}, {}, {}, {}, {} -- F 开关 / S 数值 / W 控件 (开关存 set 句柄, 文字行存 TextLabel) / 清单 / 装上的页
local FEATURE_RUNTIME = setmetatable({}, { __mode = "k" }) -- 描述保持不可变; 页/作用域等运行态单独存放
ownTbl[F], ownTbl[S], ownTbl[W], ownTbl[FEATURES], ownTbl[ACTIVE], ownTbl[ncHandlers], ownTbl[ncOrder] = true, true, true, true, true, true, true
ownTbl[FEATURE_RUNTIME] = true
ownTbl[alive], ownTbl[runtimeHooks] = true, true

local logFns = {} -- 志页日志写入、参数变化与武器诊断
local function say(key, s) local w = W[key]; if w then w.Text = s end end
local function feature(definition)
	local e = {}
	for k, v in pairs(definition) do e[k] = v end -- 调用方描述不被注册器改写
	-- 明确布局语义: triple=功能/数值/模式, pair=功能/功能, important=重要功能独占一行。
	local layoutWidth = { triple = 1/3, pair = 1/2, important = 1 }
	if e.layout and layoutWidth[e.layout] then e.w = layoutWidth[e.layout] end
	FEATURE_RUNTIME[e] = {}
	local k = e.kind or "toggle"
	if k == "hold" and e.key then F[e.key] = false end
	if k == "cycle" and e.save then CONFIG_SCHEMA[e.save] = { kind = "enum", values = e.cycle } end
	if k == "toggle" or k == "cycle" then
		local v = e.def
		if e.save then v = opt(e.save, e.def) end
		if v == nil then if k == "toggle" then v = false else v = e.cycle[1] end end
		F[e.key] = v
	elseif k == "num" or k == "str" then S[e.key] = opt(e.key, e.def) end
	local n = e.num
	e.num = nil
	if n and e.kind ~= "num" and e.kind ~= "str" then e.unitW = math.min(1, (e.w or 1/3) * 2) end
	FEATURES[#FEATURES + 1] = e
	if n then feature({ kind = "num", key = n[1], def = n[2], label = n.label, group = e.group, w = e.w, bare = true }) end
end
local function featureFailed(e)
	local state = FEATURE_RUNTIME[e]
	return state ~= nil and state.failed == true
end
local function cleanupFeature(e)
	if not e.off then return end
	local state = FEATURE_RUNTIME[e]
	pcall(withinScope, state and state.scope or rootScope, e.off)
end
local function inFeatureScope(e, fn, ...)
	local state = FEATURE_RUNTIME[e]
	if state and state.failed then return false, true end
	local scope = state and state.scope or rootScope
	local result = table.pack(pcall(withinScope, scope, fn, ...))
	if not result[1] then
		if state then state.failed = true end
		cleanupFeature(e)
		-- 不 close 作用域: 控件(trackInstance)挂在它下面, 回调出错就 close 会把按钮 Destroy -> 一点就「没按钮了」; 已 F=false 停用, 作用域随 rootScope 卸载再清
		if e.key then
			if e.kind == "cycle" then
				F[e.key] = e.cycle[1]
				if type(W[e.key]) == "function" then pcall(W[e.key], e.cycle[1], true) end
			else
				F[e.key] = false
				if type(W[e.key]) == "function" then pcall(W[e.key], false, true) end
			end
		end
		warn(`[Selfblox] {(e.label or e.key or e.kind or "feature")} callback: {tostring(result[2])}`)
		return false, true
	end
	return table.unpack(result, 2, result.n)
end
local KIND = {
	toggle = function(e, p, w)
		local set, inst = toggle(p, e.label, F[e.key], function(v)
			if featureFailed(e) then if W[e.key] then W[e.key](false, true) end; return end
			F[e.key] = v
			if e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then
					if not failed then cleanupFeature(e) end
					F[e.key] = false
					if W[e.key] then W[e.key](false, true) end
					return
				end
			end
			if e.save then save(e.save, v) end
			if not v and e.off then inFeatureScope(e, e.off) end
		end, w)
		W[e.key] = set
		return inst
	end,
	hold = function(e, p, w)
		return hold(p, e.label, function(v)
			if featureFailed(e) then return false end
			if e.key then F[e.key] = v end
			if e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then if not failed then cleanupFeature(e) end; return false end
				return applied
			end
			return true
		end, w)
	end,
	btn = function(e, p, w)
		return btn(p, e.label, function() if not featureFailed(e) then return inFeatureScope(e, e.fn) end end, w)
	end,
	cycle = function(e, p, w) -- 循环值先应用副作用, 成功后再提交状态与配置
		local list = e.cycle
		local function txt(v) if type(e.text) == "function" then return e.text(v) end; return e.text[v] end
		local inst
		local function apply(v, quiet)
			if not quiet and featureFailed(e) then
				local fallback = list[1]
				F[e.key] = fallback
				if inst then inst.Text = txt(fallback); if e.lit then lit(inst, false) end end
				return false
			end
			local previous = F[e.key]
			F[e.key] = v
			if not quiet and e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then
					if not failed then cleanupFeature(e) end
					local rollback = if failed then list[1] else previous
					F[e.key] = rollback
					if inst then inst.Text = txt(rollback); if e.lit then lit(inst, rollback ~= list[1]) end end
					return false
				end
			end
			if not quiet and e.save then save(e.save, v) end
			if inst then inst.Text = txt(v); if e.lit then lit(inst, v ~= list[1]) end end
			return true
		end
		inst = btn(p, txt(F[e.key]), function()
			local v = list[(table.find(list, F[e.key]) or 0) % #list + 1]
			apply(v, false)
		end, w)
		if e.lit then lit(inst, F[e.key] ~= list[1]) end -- 初建就按当前值点亮(补满/不扣应为绿色), 否则要等点一下才亮
		W[e.key] = apply
		return inst
	end,
	num = function(e, p, w) return num(p, (if e.bare then nil else e.label), S, e.key, w, e.key) end,
	str = function(e, p, w) -- 文本输入框 (num 只收数字): 存进 S[k], 空串就是没填
		local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, p)
		ui("TextLabel", f, nil, { Text = e.label, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) })
		local tb = mk("TextBox", { Size = UDim2.fromScale(0.5, 1), Position = UDim2.fromScale(0.5, 0), BackgroundTransparency = 1, Font = FONT, TextSize = TS, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[e.key] or ""), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
		on(tb.FocusLost, function()
			local value = tb.Text
			if save(e.key, value) then S[e.key] = value else tb.Text = tostring(S[e.key] or "") end
		end) -- 文本键仍允许空串，但拒绝超长/错误类型输入
		W[e.key] = tb
		return f
	end,
	text = function(e, p, w) local t = text(p, e.label, w); W[e.key] = t; return t end,
	tick = function() end, dump = function() end, -- 没有控件的行: 只挂每帧 / 诊断
}
local NOUI = { tick = true, dump = true }
-- 显式运行上下文: 功能模块只从 C 取得共享依赖, 不再依赖 core 的词法闭包。
local C = {
	ACTIVE = ACTIVE,
	BG = BG,
	DUMP = DUMP,
	DUMPFILE = DUMPFILE,
	F = F,
	FEATURES = FEATURES,
	FEATURE_RUNTIME = FEATURE_RUNTIME,
	FONT = FONT,
	Http = Http,
	KIND = KIND,
	KNOWN = KNOWN,
	LOGFILE = LOGFILE,
	Lighting = Lighting,
	NOUI = NOUI,
	OFF = OFF,
	PREVLOG = PREVLOG,
	Players = Players,
	ROOT = ROOT,
	ROW = ROW,
	RS = RS,
	RunService = RunService,
	S = S,
	TS_HEAD = TS_HEAD,
	TS_TITLE = TS_TITLE,
	UIS = UIS,
	VERSION = VERSION,
	VIM = VIM,
	W = W,
	WHITE = WHITE,
	alive = alive,
	body = body,
	btn = btn,
	cam0 = cam0,
	clock = clock,
	delay = delay,
	drag = drag,
	dumpKeys = dumpKeys,
	feature = feature,
	fitActivePage = fitActivePage,
	flat = flat,
	fmt = fmt,
	scroll = scroll,
	gui = gui,
	heldReleases = heldReleases,
	hint = hint,
	hold = hold,
	hum = hum,
	idx = idx,
	isChar = isChar,
	lit = lit,
	logFns = logFns,
	me = me,
	mine = mine,
	mk = mk,
	ncAdd = ncAdd,
	ncDel = ncDel,
	needsConfigMigration = needsConfigMigration,
	nn = nn,
	num = num,
	on = on,
	opt = opt,
	ord = ord,
	ownGui = ownGui,
	ownTbl = ownTbl,
	patchValue = patchValue,
	persistConfig = persistConfig,
	pos = pos,
	reclipAll = reclipAll,
	restorePatches = restorePatches,
	root = root,
	rootScope = rootScope,
	row = row,
	runtimeHooks = runtimeHooks,
	save = save,
	saved = saved,
	say = say,
	spawn = spawn,
	tabs = tabs,
	tap = tap,
	text = text,
	title = title,
	toast = toast,
	toggle = toggle,
	ui = ui,
	vp = vp,
	wanted = nil,
	withScope = withScope,
	withinScope = withinScope,
}
ownTbl[C] = true


local function installMovement(C) -- ═════════ 动: 角色 (速度 / 飞行 / 高跳 / 旋转 / 无限跳 / 穿墙 / 夜视 / 秒互动) ═════════
	local F, Lighting, ROOT, RunService, S, UIS, W, body, clock, down, feature, flat, hold, hum, lit, me, mk, num, on, ownGui, patchValue, reclipAll, restorePatches, root, save, text, ui, vp = C.F, C.Lighting, C.ROOT, C.RunService, C.S, C.UIS, C.W, C.body, C.clock, C.down, C.feature, C.flat, C.hold, C.hum, C.lit, C.me, C.mk, C.num, C.on, C.ownGui, C.patchValue, C.reclipAll, C.restorePatches, C.root, C.save, C.text, C.ui, C.vp
	local STICK_DEAD = 0.05 -- 摇杆死区: 滤掉触屏松手尾抖, 又保住轻推灵敏度
	local moving, nvT, stopT, lastMd = false, 0, 0, Vector3.zero
	local pushN, tickN = 0, 0 -- 诊断: cframe 真推了几帧 / doSpeed 跑了几帧
	local lastPos, gateOpen, gateSpd, netSpd = nil, false, 0, 0 -- cframe 门: 上一帧推完位置 / 门开没开 / 游戏自己这一步 / 加完的净速度
	local touches, lastTouchT, lastKeyT, relT, pinNow, pinMd = {}, 0, 0, 0, false, 0 -- 屏幕上的手指: InputObject → 位置 / 最近一次触摸 / 最近一次键鼠或手柄输入 / 离开摇杆区的时刻 / 在不在钉住 / 钉住时游戏还想走多快
	local PIN_MAX = 1.5 -- 手指离开后最多钉住这么久: 游戏输入卡死时不能把人一直冻住
	local ctrlAlive, mdLive, lastHum = false, false, nil -- 确认输入源是否会归零, 用来判能否直接信摇杆
	local att, flyLV, flyAO, spinAV, cc
	local nvPatches = setmetatable({}, { __mode = "k" })
	local speedPatches, jumpPatches, flyPatches = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	local col = setmetatable({}, { __mode = "k" }) -- 穿墙前 CanCollide=true 的部件
	local prompts = setmetatable({}, { __mode = "k" }) -- prompt -> 原始属性
	local function charBody() -- 角色在场才干活: 返回 character, humanoid, root (避开外层 UI frame `body` 同名遮蔽)
		local c, h, r = me.Character, hum(), root()
		if c and h and r and r:IsDescendantOf(workspace) then return c, h, r end
		return nil, nil, nil
	end

	local function restoreSpeed() restorePatches(speedPatches) end
	local function restoreJump() restorePatches(jumpPatches) end
	local function attach(r) -- 飞行/旋转的约束都挂在这一个 Attachment 下, 删它就全删
		if not att or att.Parent ~= r then if att then att:Destroy() end; att = mk("Attachment", { Name = "SB_MOC" }, r); flyLV, flyAO, spinAV = nil, nil, nil end
		return att
	end
	local function stopFly() if flyLV then flyLV:Destroy(); flyAO:Destroy(); flyLV, flyAO = nil, nil end; restorePatches(flyPatches) end
	local function doFly(r, h)
		local a = attach(r)
		if not flyLV then
			flyLV = mk("LinearVelocity", { Attachment0 = a, MaxForce = math.huge, VectorVelocity = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World }, a)
			flyAO = mk("AlignOrientation", { Attachment0 = a, Mode = Enum.OrientationAlignmentMode.OneAttachment, MaxTorque = math.huge, Responsiveness = 200 }, a)
			patchValue(flyPatches, h, "PlatformStand", true)
		end
		local cam, md = workspace.CurrentCamera.CFrame, h.MoveDirection
		local look = flat(cam.LookVector) or Vector3.zAxis
		-- 水平跟摇杆, 前后分量带上相机俯仰, 上升/下降按钮叠加
		flyLV.VectorVelocity = md * S.flyspd + Vector3.yAxis * (S.flyspd * (cam.LookVector.Y * md:Dot(look) + ((if F.up then 1 else 0)) - ((if F.down then 1 else 0))))
		flyAO.CFrame = CFrame.lookAt(Vector3.zero, look)
	end
	local ctrl, ctrlT, stickFrom, stickRaw = nil, -1e9, false, Vector3.zero
	local ctrlWhy = "还没探过" -- 探不到控制模块时记下「为什么」打进日志; 只报「模块=无」等于没报
	local ctrlPath = "" -- 认出来的是哪一路 (GetControls 直调 / GetModule 再一层), 打进日志
	-- 摇杆方向: 两个官方源都不能判松手 (真机 26.10.15.5.63: Humanoid.MoveDirection 模长全是 1.00 永不归零; 26.10.15.6.89: ControlModule:GetMoveVector() 恒为 0), 所以这里只管方向; 判「松手」靠屏幕上的手指 (stickHeld) 或游戏自己的位移门 (doSpeed 里的 d)。
	local function stick()
		if not ctrl and os.clock() - ctrlT > 1 then -- 控制模块可能还没起来, 每秒重试; require 不能每帧调
			ctrlT = os.clock()
			local ps = me:FindFirstChildOfClass("PlayerScripts")
			local pm = ps and ps:FindFirstChild("PlayerModule")
			-- 真机两份日志 (26.10.14.5.58 的 367 条 + 26.10.15.3.61 的 140 条) 全是「模块=无」: 分不清是 PlayerScripts 不在还是换了名字, 所以把底下实际有什么打出来让下一份日志自己答。
			if not ps then
				ctrlWhy = "角色下没有 PlayerScripts"
			elseif not pm then
				local names = {}
				for _, c in ipairs(ps:GetChildren()) do names[#names + 1] = `{c.Name}:{c.ClassName}` end
				table.sort(names)
				local shown = {}
				for i = 1, math.min(#names, 8) do shown[#shown + 1] = names[i] end
				ctrlWhy = `PlayerScripts 在, 但没有 PlayerModule; 底下 {#names} 个: {(#shown > 0 and table.concat(shown, " ") or "(空)")}{(#names > 8 and " …" or "")}`
			elseif not ctrl then
				-- 26.10.15.5.63 真机日志: "…:278: attempt to call missing method 'GetModule' of tab" —— require 成功但表上没有 GetModule (官方 PlayerModule 只公开 GetCameras / GetControls / GetClickToMoveController), 这一步永远失败。
				local okR, errR = pcall(function()
					local t = require(pm)
					local c = t and t.GetControls and t:GetControls() -- 官方就这一层, 不需要 GetModule
					local how = "GetControls"
					if not (c and c.GetMoveVector) then -- roblox-ts 生成的那套才多一层 GetModule, 留作第二路
						local m = t and t.GetModule and t:GetModule()
						c = m and m.GetControls and m:GetControls()
						how = "GetModule"
					end
					if c and c.GetMoveVector then ctrl, ctrlPath = c, how end
				end)
				if not ctrl then
					if okR then
						ctrlWhy = "PlayerModule 在, 但两条路都没给出 GetMoveVector"
					else
						local e = tostring(errR)
						local nl = e:find("\n", 1, true) -- 错误串常跟一长串 traceback, 只留第一行
						ctrlWhy = `PlayerModule 在, 但抛错: {(nl and e:sub(1, nl - 1) or e):sub(1, 80)}`
					end
				end
			end
		end
		local h = hum()
		if h ~= lastHum then lastHum, mdLive, stopT, lastMd, lastPos, relT, pinNow = h, false, 0, Vector3.zero, nil, 0, false end
		if ctrl then
			local okM, mv = pcall(function() return ctrl:GetMoveVector() end)
			if not okM then
				ctrl, ctrlT, ctrlAlive = nil, os.clock(), false
				stickFrom, ctrlPath = false, ""
				local es = tostring(mv)
				local nl2 = es:find("\n", 1, true)
				ctrlWhy = `GetMoveVector 抛错, 一秒后重探: {(nl2 and es:sub(1, nl2 - 1) or es):sub(1, 80)}`
			else
				stickFrom, stickRaw = true, mv or Vector3.zero
				if stickRaw.Magnitude > STICK_DEAD then
					ctrlAlive = true
					local cf = workspace.CurrentCamera.CFrame -- 仅取水平相机轴: 俯视角不再把速度分进 Y 轴
					local fwd = flat(cf.LookVector) or -Vector3.zAxis
					local right = flat(cf.RightVector) or Vector3.xAxis
					local w = right * stickRaw.X - fwd * stickRaw.Z
					if w.Magnitude > 1e-4 then return w.Unit end
				elseif ctrlAlive then
					return Vector3.zero -- 已确认 GetMoveVector 在本游戏有效时, 归零即松手, 不回退吃 MoveDirection 的拖尾
				end
			end
		end
		if not ctrl then stickFrom, stickRaw = false, Vector3.zero end
		local md = h and h.MoveDirection
		if not md or md.Magnitude <= STICK_DEAD then
			if h then mdLive = true end -- 确认 MoveDirection 会回零 (非冻死在 1.00 的游戏)
			return Vector3.zero
		end
		return flat(md) or Vector3.zero
	end

	-- ── 游戏自己的输入物件探针 ─────────────────────────────────────────────
	-- 这游戏有自己的跳跃/趴下滑竿, 控制不走 Roblox 那套, 两个官方源又都排除了, 所以要认游戏自己的控件: 每秒认「Position 变过」的子物件当滑块 (26.10.15.6.89 实测没认出: 右半屏 6 个 ImageIcon 只有坐标能分, 是横排图标)。
	local uiFound, uiSeen, uiInvN, uiSig, uiDone, uiT = {}, {}, 0, "", false, -1e9
	local uiFull = {} -- 全量清单只留给「写报告」: 自动日志不内嵌, 避免把状态行拆成多行
	local UI_DIFF_MAX = 120 -- 自动日志每轮最多列这么多条结构变化; 全量清单走「写报告」
	local uiCounts, uiLoggedSig, uiLoggedCounts = {}, nil, nil
	local function escName(s) return (tostring(s):gsub("%c", function(c) return string.format("\\x%02x", c:byte()) end)) end -- 游戏物件名可能含换行/控制字节
	local function halfW() return ((vp and vp.X) or 800) / 2 end
	-- 滑块相对底座几何中心的偏移, 归一到 -1..1。不认「静止位置」: 那得等松手才知道, 而松手正是分不清的时候
	local function knobVal(base, knob)
		local bs, bp, ks, kp = base.AbsoluteSize, base.AbsolutePosition, knob.AbsoluteSize, knob.AbsolutePosition
		if not bs or not bp or not ks or not kp or bs.X < 1 or bs.Y < 1 then return end
		return ((kp.X + ks.X / 2) - (bp.X + bs.X / 2)) / (bs.X / 2), ((kp.Y + ks.Y / 2) - (bp.Y + bs.Y / 2)) / (bs.Y / 2), bp.X + bs.X / 2
	end
	local function px(v) return v and tostring(math.floor(v)) or "?" end -- 真机上位置尺寸是小数, 取整; 读不到就打 ?
	local function uiProbe()
		if os.clock() - uiT < 1 then return end -- 跟控制模块探针同一节流: 扫全树不便宜, 一秒一次够看
		uiT = os.clock()
		local nFound = 0
		-- 先清掉已经不存在的: 游戏切场景/换 UI 会销毁重建控件, 死物件留着不光报假数据。
		for c, b in pairs(uiFound) do if not c.Parent or not b.Parent then uiFound[c] = nil end end
		for _ in pairs(uiFound) do nFound += 1 end
		-- 全清单: 一个筛选条件都不留 (以前按尺寸 / 屏幕区 / Active 层层筛, 三份真机日志报出来的全是顶部菜单条): 树里每个不是自家的 GuiObject 都列。
		local inv, trees = {}, {}
		local pg = me:FindFirstChildOfClass("PlayerGui")
		if pg then trees[#trees + 1] = pg end
		if ROOT and ROOT ~= pg then trees[#trees + 1] = ROOT end
		for _, tree in ipairs(trees) do
			local okD, list = pcall(function() return tree:GetDescendants() end)
			if okD and type(list) == "table" then
				for _, g in ipairs(list) do
					-- 逐个包 pcall: 有些物件读 Active/Visible 本身就会抛(不是 GuiObject 却混在树里), 不能因为一个坏物件丢掉整棵树
					pcall(function()
						if not g:IsA("GuiObject") or ownGui(g) then return end
						local sz, ap, par, nc = g.AbsoluteSize, g.AbsolutePosition, g.Parent, 0
						for _, c in ipairs(g:GetChildren()) do if c:IsA("GuiObject") then nc += 1 end end
						-- 标志两位: 可见 V/v, Active A/-。隐的和 Active=false 的一起列 —— 触屏控件常常
						-- 是 Active=false 靠 InputBegan 自己收事件, 只收 Active 的会把真控件整个漏掉。
						inv[#inv + 1] = string.format("%s/%s:%s@%s,%s %sx%s %s%s 子%d", escName((par and par.Name) or "?"), escName(g.Name), g.ClassName,
							px(ap and ap.X), px(ap and ap.Y), px(sz and sz.X), px(sz and sz.Y),
							g.Visible ~= false and "V" or "v", g.Active == true and "A" or "-", nc)
						-- 认滑块仍然要求底座是方的: knobVal 拿底座尺寸当分母, 尺寸不对会算出鬼值。
						if g.Active ~= true or not sz or sz.X < 24 or sz.X > 320 or sz.Y < 24 or sz.Y > 480 then return end
						for _, c in ipairs(g:GetChildren()) do
							if c:IsA("GuiObject") then
								local p0, p1 = uiSeen[c], c.Position
								uiSeen[c] = p1
								-- 认出来的滑块永久记住, 不只比相邻两秒: 松手时它不动, 只比相邻就永远认不出来
								if p0 and nFound < 8 and (p0.X.Scale ~= p1.X.Scale or p0.X.Offset ~= p1.X.Offset
									or p0.Y.Scale ~= p1.Y.Scale or p0.Y.Offset ~= p1.Y.Offset) then uiFound[c] = g; nFound += 1 end
							end
						end
					end)
				end
			end
		end
		table.sort(inv) -- pairs/GetDescendants 的顺序不保证, 排一下日志才可复现
		-- 结构签名只算「父/名:类」和重复次数: 旧实现每秒拼一份约 0.4MB 的整清单字符串, 而且
		-- 签名跟着全清单走, 击杀条/浮动字一变就把 1.7 万行全量重写。两个 31 位多项式哈希并成 62 位。
		local counts = {}
		local h1, h2 = 5381, 52711
		for _, s in ipairs(inv) do
			local k = s:match("^[^@]+") or s
			counts[k] = (counts[k] or 0) + 1
			for j = 1, #k do
				local b = string.byte(k, j)
				h1 = (h1 * 131 + b) % 2147483647
				h2 = (h2 * 65599 + b) % 2147483647
			end
			h1 = (h1 * 131 + 10) % 2147483647
			h2 = (h2 * 65599 + 10) % 2147483647
		end
		h1 = (h1 * 131 + nFound) % 2147483647
		h2 = (h2 * 65599 + nFound) % 2147483647
		uiCounts = counts
		uiSig = string.format("%08x%08x", h1, h2)
		uiInvN = #inv
		uiFull = inv
		uiDone = true
	end
	local function uiTxt()
		local o = {}
		for knob, base in pairs(uiFound) do
			local nx, ny, bcx = knobVal(base, knob)
			if nx then o[#o + 1] = string.format("%s/%s@%s=(%.2f,%.2f)", base.Name, knob.Name, bcx >= halfW() and "右" or "左", nx, ny) end
		end
		if #o > 0 then table.sort(o); return table.concat(o, " ") end
		if not uiDone then return "还没探过" end
		-- 状态行只放摘要: 16KB 清单会拆行且与「写报告」/ui dump 重复, 全量按需取。
		return `没认出滑块 (视口 {vp.X}x{vp.Y}; 物件 {uiInvN} 个; 结构 {uiSig}; 全量清单用「写报告」)`
	end

	local function viewSize()
		local ok, v = pcall(function() return workspace.CurrentCamera.ViewportSize end)
		if ok and v and v.X > 0 and v.Y > 0 then return v end
		return vp
	end
	-- 松手即停: 摇杆方向来自游戏, 什么时候归零由游戏说了算 (回中有动画、输入卡一帧, 脚本就多推一段), 所以另开一路直接数屏幕上的手指: 摇杆那半边没有手指 = 松手; 只在「最近一次输入是触摸」时启用, 「松手即停」关掉时也不拦。
	local function stickHeld()
		if F.joyside == "off" or lastTouchT <= lastKeyT then return true end
		local v, wantLeft = viewSize(), F.joyside ~= "right"
		for _, p in pairs(touches) do
			if (p.X < v.X * 0.5) == wantLeft and p.Y > v.Y * 0.3 then return true end
		end
		return false
	end
	-- 加载期接的事件: 取不存在的属性本身就会抛错 (131 / 132 就是死在 UserInputService.KeyboardInputBegan 上: pcall 包住 on 没用, 取值发生在 pcall 之前), 所以连取值一起 pcall
	local function sig(name, fn)
		local ok, s = pcall(function() return UIS[name] end)
		if ok and s then pcall(on, s, fn) end
	end
	sig("TouchStarted", function(i) lastTouchT = os.clock(); touches[i] = i.Position end)
	sig("TouchMoved", function(i) lastTouchT = os.clock(); if not touches[i] then touches[i] = i.Position end end)
	sig("TouchEnded", function(i) lastTouchT = os.clock(); touches[i] = nil end)
	sig("InputBegan", function(i) if i.UserInputType ~= Enum.UserInputType.Touch then lastKeyT = os.clock() end end) -- 键鼠 / 手柄: 最近一次输入不是触摸就不拦
	local function doSpeed(r, h, dt)
		local md = stick()
		local held = stickHeld()
		local stale = md.Magnitude > 0 and not held -- 手指已经离开, 游戏还以为在走
		if stale then
			if relT == 0 then relT = os.clock() end
		else relT = 0 end
		local pin = stale and os.clock() - relT < PIN_MAX -- 钉住: 不推, 还要掐掉游戏自己想走的那一步
		pinNow, pinMd = pin, (stale and md.Magnitude or 0) -- 信息行要能看到「游戏还以为在走」: 钉住之后 MoveDirection 已被清零, 现读只能读到 0
		if pin then pcall(h.Move, h, Vector3.zero) end -- 物理步之前把 Humanoid 的走路输入清零 (游戏下一帧会再写回来, 每帧都清)
		lastMd = md
		tickN += 1
		gateOpen, gateSpd, netSpd = false, 0, 0
		if F.spdmode == "walk" then patchValue(speedPatches, h, "WalkSpeed", S.spd)
		elseif F.spdmode == "cframe" then
			local v = r.AssemblyLinearVelocity
			r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
			local p = r.CFrame.Position
			local d = lastPos and Vector3.new(p.X - lastPos.X, 0, p.Z - lastPos.Z) or nil
			if d then gateSpd = d.Magnitude / math.max(dt, 1e-6) end
			if ctrlAlive or mdLive then -- 输入源确认会回零: 推即走、转即跟、松即停, 不等物理加速
				gateOpen = md.Magnitude > 0 and held
				if gateOpen then
					moving, stopT = true, 0
					local step = md * (S.spd * dt)
					r.CFrame = r.CFrame + (if d and d.Magnitude < 60 * dt then step - d else step)
					pushN += 1; netSpd = S.spd
				elseif moving then moving = false; stopT = os.clock() + 0.25 end
			elseif d then -- 极少数输入源恒死/恒 1 的游戏回退按实移门判
				gateOpen = held and d.Magnitude > dt and d.Magnitude < 60 * dt
				if gateOpen then r.CFrame = r.CFrame + d.Unit * (S.spd * dt) - d; pushN += 1; netSpd = S.spd end
			end
			lastPos = r.CFrame.Position
		else -- root: 物理前后双写水平速度, 松手后连续清零 0.25s 掐死 Humanoid 滑行惯性
			local v = r.AssemblyLinearVelocity
			if md.Magnitude > 0 and held then
				moving, stopT = true, 0
				r.AssemblyLinearVelocity = Vector3.new(md.X * S.spd, v.Y, md.Z * S.spd)
				netSpd = S.spd
			else
				if moving then moving = false; stopT = os.clock() + 0.25 end
				if pin or os.clock() < stopT then r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0) end
			end
		end
	end
	local function noclip(c) for _, p in ipairs(c:GetDescendants()) do if p:IsA("BasePart") and p.CanCollide then patchValue(col, p, "CanCollide", false) end end end
	local function doSpin(r)
		local a = attach(r)
		if not spinAV then spinAV = mk("AngularVelocity", { Attachment0 = a, MaxTorque = math.huge, RelativeTo = Enum.ActuatorRelativeTo.World }, a) end
		spinAV.AngularVelocity = Vector3.yAxis * S.spin
	end
	local function stopSpin() if spinAV then spinAV:Destroy(); spinAV = nil end end
	local function nvOn()
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		patchValue(nvPatches, Lighting, "Ambient", Color3.fromRGB(160, 160, 160))
		patchValue(nvPatches, Lighting, "OutdoorAmbient", Color3.fromRGB(160, 160, 160))
		patchValue(nvPatches, Lighting, "Brightness", math.max(Lighting.Brightness, 2))
		patchValue(nvPatches, Lighting, "FogEnd", 1e6)
		patchValue(nvPatches, Lighting, "GlobalShadows", false)
		if atm then patchValue(nvPatches, atm, "Density", 0) end
		if not cc or not cc.Parent then cc = mk("ColorCorrectionEffect", { Name = "SB_NV", Brightness = 0.1, Contrast = 0.16, Saturation = 0.15 }, Lighting) end
	end
	local function nvOff()
		if cc then cc:Destroy(); cc = nil end
		restorePatches(nvPatches)
	end
	local function patch(p) -- 秒互动: 0 长按 / 超远距离 / 不要视线; 强制模式连 Enabled=false 的也打开
		if not p:IsA("ProximityPrompt") or prompts[p] or (F.nocd == "normal" and not p.Enabled) then return end
		patchValue(prompts, p, "HoldDuration", 0)
		patchValue(prompts, p, "MaxActivationDistance", math.max(p.MaxActivationDistance, S.promptdist))
		patchValue(prompts, p, "RequiresLineOfSight", false)
		patchValue(prompts, p, "Enabled", true)
	end
	local function setNocd(m)
		F.nocd = m
		restorePatches(prompts)
		if m ~= "off" then for _, p in ipairs(workspace:GetDescendants()) do patch(p) end end
	end

	local function stopMove() -- 关速度 / 切模式时收尾: 清残余速度、停滑窗口与 cframe 基准
		local _, _, r = charBody(); if r then local v = r.AssemblyLinearVelocity; r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0) end
		moving, stopT, lastMd, lastPos, relT, pinNow = false, 0, Vector3.zero, nil, 0, false
	end
	local function speedTick(dt)
		local _, h, r = charBody()
		if h and not h.SeatPart and h.Health > 0 then doSpeed(r, h, dt) else lastPos = nil end
	end
	local function speedPost() -- 物理步结束后补钉速度: 消掉 Humanoid 的加减速阻力与松手惯性
		if not F.speed then return end
		local _, h, r = charBody()
		if not h or h.SeatPart or h.Health <= 0 then return end
		local v = r.AssemblyLinearVelocity
		if F.spdmode == "root" then
			if lastMd.Magnitude > 0 and stickHeld() then r.AssemblyLinearVelocity = Vector3.new(lastMd.X * S.spd, v.Y, lastMd.Z * S.spd)
			elseif pinNow or os.clock() < stopT then r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0) end
		elseif F.spdmode == "cframe" and (pinNow or lastMd.Magnitude > 0 or os.clock() < stopT) then
			r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
		end
	end
	local function flyTick() local _, h, r = charBody(); if h then if h.SeatPart then W.fly(false) else doFly(r, h) end end end
	local function jumpTick() local _, h = charBody(); if h then if h.UseJumpPower then patchValue(jumpPatches, h, "JumpPower", S.jump) else patchValue(jumpPatches, h, "JumpHeight", S.jump) end end end
	local function spinTick() local _, h, r = charBody(); if h then if h.SeatPart then if spinAV then stopSpin() end else doSpin(r) end end end
	local function clipTick() local c = charBody(); if c then noclip(c) end end
	local function nvTick() if charBody() and os.clock() - nvT > 0.5 then nvT = os.clock(); nvOn() end end -- 游戏会重置光照, 半秒补一次
	feature{ kind = "page", id = "moc", tab = "动", info = function() -- 摇杆在这里现读, 不在 doSpeed 里缓存: 速度关着也要能看出摇杆回没回中
		-- stick() 必须在这儿也调一次: info 不能只读 doSpeed 留下的缓存 (速度关着时 doSpeed 不跑, 缓存是空的)。
		stick(); uiProbe()
		local held, nT = stickHeld(), 0 -- 指=摇杆那半边有没有手指 (括号里是屏幕上的手指总数), 拦=这一帧在不在钉住
		for _ in pairs(touches) do nT += 1 end
		local h, r = hum(), root()
		local md = (h and h.MoveDirection) or Vector3.zero
		local okS, st = pcall(function() return h and h:GetState() end)
		local q = r and r.Position or Vector3.zero
		-- 三个数并排打: 摇杆=Humanoid.MoveDirection(会冻) / 模块=ControlModule:GetMoveVector(这游戏恒为 0) / 门=cframe 推不推的唯一依据; 游=游戏自身速度, 净=换成 spd 之后该有的速度。
		local modTxt = stickFrom and string.format("(%.2f,%.2f,%.2f)|%.2f 路=%s", stickRaw.X, stickRaw.Y, stickRaw.Z, stickRaw.Magnitude, ctrlPath) or `无({ctrlWhy})`
		local gateTxt = (F.spdmode == "cframe") and (gateOpen and "开" or "关") or "—"
		-- 游=游戏自己这一步, 净=换成 spd 之后实际该有的速度。两个并排打, 真机上一眼看得出换没换成。
		return string.format("摇杆=(%.2f,%.2f,%.2f)|%.2f 指=%s(%d) 拦=%d(%.2f) 模块=%s 门=%s 游=%.1f 净=%.1f格/秒 推=%d/跑=%d 态=%s 位=(%.0f,%.0f,%.0f) 游戏=%s", md.X, md.Y, md.Z, md.Magnitude, held and "有" or "无", nT, pinNow and 1 or 0, pinMd, modTxt, gateTxt, gateSpd, netSpd, pushN, tickN, (okS and st and tostring(st.Name)) or "?", q.X, q.Y, q.Z, uiTxt())
	end }
	feature{ layout = "triple", w = 1/3, key = "speed", label = "速度", num = { "spd", 16 }, init = function() on(RunService.PostSimulation, speedPost) end, tick = speedTick, set = function(v) if v then moving, stopT, lastMd, lastPos, relT, pinNow = false, 0, Vector3.zero, nil, 0, false end end, off = function() stopMove(); restoreSpeed() end }
	feature{ layout = "triple", w = 1/3, kind = "cycle", key = "spdmode", save = "spdmode", def = "root", cycle = { "root", "walk", "cframe" }, text = function(v) return v end, set = function() stopMove(); restoreSpeed() end }
	feature{ layout = "triple", w = 1/3, key = "fly", label = "飞行", num = { "flyspd", 50 }, tick = flyTick, off = stopFly }
	feature{ layout = "triple", w = 1/3, kind = "cycle", key = "joyside", save = "joyside", def = "left", cycle = { "left", "right", "off" }, text = function(v) return ({ left = "左摇杆", right = "右摇杆", off = "摇杆关" })[v] end }
	feature{ layout = "triple", w = 1/3, key = "jump", label = "高跳", num = { "jump", 50 }, tick = jumpTick, off = restoreJump }
	feature{ layout = "triple", w = 1/3, key = "infjump", label = "无限跳", init = function() on(UIS.JumpRequest, function() local h = hum(); if F.infjump and h then h:ChangeState(Enum.HumanoidStateType.Jumping) end end) end }
	feature{ layout = "triple", w = 1/3, key = "spin", label = "旋转", num = { "spin", 50 }, tick = spinTick, off = stopSpin }
	feature{ layout = "triple", w = 1/3, key = "nv", label = "夜视", tick = nvTick, set = function(v) if v then nvOn() end end, off = nvOff }
	feature{ layout = "triple", w = 1/3, key = "clip", label = "穿墙", tick = clipTick, off = function() reclipAll(col) end }
	feature{ layout = "triple", w = 1/3, kind = "num", key = "promptdist", def = 1000, label = "距离" }
	feature{ layout = "triple", w = 1/3, kind = "cycle", key = "nocd", def = "off", cycle = { "off", "normal", "force" }, text = { off = "互动关", normal = "秒互动", force = "强制互动" }, lit = true, set = setNocd, off = function() setNocd("off") end,
		init = function() on(workspace.DescendantAdded, function(p) if F.nocd ~= "off" then patch(p) end end) end }
	feature{ kind = "hold", layout = "pair", w = 0.5, key = "up", label = "▲ 上升", h = 36 }
	feature{ kind = "hold", layout = "pair", w = 0.5, key = "down", label = "▼ 下降", h = 36 }
	feature{ kind = "tick", off = function() if att then att:Destroy(); att = nil end end } -- 只在卸载时: 飞行 / 旋转共用的 Attachment
	feature{ kind = "dump", key = "ui", dump = function(forLog)
		-- 日志行 16KB 护栏砍掉的那部分在这里补全: 3699 个物件砍掉 3381 个, 等于没列。
		if #uiFull == 0 then return { "还没扫过界面 (先让「动」页跑一轮再点写报告)" }, (if forLog then "empty" else nil) end
		if forLog then -- 自动录制只记结构增删: 全量 1.7 万行留给「写报告」, 否则每轮 0.8MB
			local sig = `{game.PlaceId}:{uiSig}`
			if uiLoggedSig == sig then return {}, sig end
			local L = { `-- 界面物件全清单 {uiInvN} 个 (结构签名 {uiSig}; 自动录制只列结构变化, 全量清单用「写报告」)` }
			if uiLoggedCounts == nil then
				L[#L + 1] = "  (首次记录, 之后只记增删; 全量清单用「写报告」)"
			else
				local add, rem = {}, {}
				for k, n in pairs(uiCounts) do
					local d = n - (uiLoggedCounts[k] or 0)
					if d > 0 then add[#add + 1] = { k, d } end
				end
				for k, n in pairs(uiLoggedCounts) do
					local d = n - (uiCounts[k] or 0)
					if d > 0 then rem[#rem + 1] = { k, d } end
				end
				table.sort(add, function(a, b) return a[1] < b[1] end)
				table.sort(rem, function(a, b) return a[1] < b[1] end)
				local shown, hidden = 0, 0
				local function emit(mark, list)
					for _, it in ipairs(list) do
						if shown >= UI_DIFF_MAX then hidden += 1
						else shown += 1; L[#L + 1] = `  {mark} {it[1]} ×{it[2]}` end
					end
				end
				emit("+", add)
				emit("-", rem)
				if hidden > 0 then L[#L + 1] = `  …还有 {hidden} 项变化未列 (上限 {UI_DIFF_MAX} 行, 全量用「写报告」)` end
				if #add + #rem == 0 then L[#L + 1] = "  (物件数量未变, 仅重复行顺序变化)" end
			end
			uiLoggedSig, uiLoggedCounts = sig, uiCounts
			return L, sig
		end
		local L = { `-- 界面物件全清单 {#uiFull} 个 (一个不筛、一个不砍, 按字符串排; 147: 一模一样的合并成一行 ×N)` }
		local i = 1
		while i <= #uiFull do
			local x, j = uiFull[i], i + 1
			while j <= #uiFull and uiFull[j] == x do j += 1 end
			L[#L + 1] = "  " .. x .. (j - i > 1 and ` ×{j - i}` or "")
			i = j
		end
		return L
	end }
end
installMovement(C)

local function installGun(C) -- ═════════ 枪: 无限子弹 / 子弹穿墙 / 重扫字段 ═════════
	local F, S, btn, feature, fmt, hint, isChar, me, ncAdd, ncDel, nn, num, ownTbl, say, text, toast = C.F, C.S, C.btn, C.feature, C.fmt, C.hint, C.isChar, C.me, C.ncAdd, C.ncDel, C.nn, C.num, C.ownTbl, C.say, C.text, C.toast
	local AK = { "ammo", "clip", "magazine", "cartridge" } -- 弹药字段名 hint (不匹配伤害/射速等调参字段)
	local AK_BAD = { "noammo", "no_ammo", "needammo", "ammocost", "ammoprice", "ammosound", "ammoicon", "ammotext", "ammolabel", "ammotype", "ammomodel", "ammogui", "ammoui" } -- 排除非弹药数量字段 (实测 26.11.21 扫到过 NoAmmo=80)
	local vals, valLast = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }) -- ValueBase -> 原值 / 最后写入值
	local attrs, attrLast = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }) -- Instance -> { key = 原值/最后写入值 }
	local tbls, tblLast = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }) -- 配置表 -> { key = 原值/最后写入值 }
	local stat = { refills = 0, fields = 0, rays = 0, pierced = 0, wallHits = 0, misses = 0, inc = 0 }
	ownTbl[vals], ownTbl[valLast], ownTbl[attrs], ownTbl[attrLast], ownTbl[tbls], ownTbl[tblLast], ownTbl[stat], ownTbl[AK], ownTbl[AK_BAD] = true, true, true, true, true, true, true, true, true
	local hooked, gunAcc = false, 0

	local function isAmmoName(n)
		if hint(n, AK_BAD) then return false end
		return hint(n, AK) ~= nil
	end
	local function countFields()
		local n = 0
		for v in pairs(vals) do if v.Parent then n += 1 end end
		for i, t in pairs(attrs) do if i.Parent then for _ in pairs(t) do n += 1 end end end
		for _, t in pairs(tbls) do for _ in pairs(t) do n += 1 end end
		return n
	end
	local function containers() -- 只扫武器相关容器: 手持/背包 Tool + leaderstats; 弹药 GUI 按需再加
		local out, seen = {}, {}
		local function add(i) if i and not seen[i] then seen[i] = true; out[#out + 1] = i end end
		local c = me.Character
		if c then for _, d in ipairs(c:GetChildren()) do if d:IsA("Tool") then add(d) end end end
		local bp = me:FindFirstChildOfClass("Backpack")
		if bp then for _, d in ipairs(bp:GetChildren()) do if d:IsA("Tool") then add(d) end end end
		add(me:FindFirstChild("leaderstats"))
		return out
	end
	local function trackVal(v)
		if vals[v] == nil and (v:IsA("IntValue") or v:IsA("NumberValue")) and isAmmoName(v.Name) then vals[v] = v.Value end
	end
	local function trackAttrs(i)
		if not (i:IsA("Tool") or i:IsA("Model") or i:IsA("Folder") or i:IsA("Configuration")) then return end
		for k, x in pairs(i:GetAttributes()) do
			if type(x) == "number" and isAmmoName(k) then
				local t = attrs[i]; if not t then t = {}; attrs[i] = t end
				if t[k] == nil then t[k] = x end
			end
		end
	end
	local function scan(deep)
		for _, c in ipairs(containers()) do
			trackAttrs(c)
			for _, d in ipairs(c:GetDescendants()) do trackVal(d); trackAttrs(d) end
		end
		if deep and getgc then -- 深改只在开关/重扫时跑: getgc 全量遍历太贵, 不进每帧循环
			local ok, gc = pcall(getgc, true)
			if ok and type(gc) == "table" then
				for _, o in ipairs(gc) do
					if type(o) == "table" and o ~= _G and o ~= shared and not ownTbl[o] and tbls[o] == nil and not (table.isfrozen and table.isfrozen(o)) then
						local keys, hitK, bad = 0, false, false
						for k, x in next, o do
							keys += 1
							if keys > 128 then bad = true; break end
							if type(k) == "string" and type(x) == "number" and isAmmoName(k) then hitK = true end
						end
						if hitK and not bad then
							local t = {}
							for k, x in next, o do if type(k) == "string" and type(x) == "number" and isAmmoName(k) then t[k] = x end end
							tbls[o] = t
						end
					end
				end
			end
		end
		stat.fields = countFields()
	end
	local function refill()
		local amt = math.max(1, nn(S.ammo))
		local pruned = false
		for v in pairs(vals) do
			if v.Parent then
				local current, last = v.Value, valLast[v]
				if last ~= nil and current ~= last then vals[v] = current end
				if current < amt and pcall(function() v.Value = amt; valLast[v] = v.Value end) then stat.refills += 1 end
			else vals[v], valLast[v] = nil, nil; pruned = true end
		end
		for i, t in pairs(attrs) do
			if i.Parent then
				for k in pairs(t) do
					local current = i:GetAttribute(k)
					local last = attrLast[i]
					if last and current ~= last[k] then t[k] = current end
					if type(current) == "number" and current < amt and pcall(function()
						i:SetAttribute(k, amt)
						local nextLast = attrLast[i]; if not nextLast then nextLast = {}; attrLast[i] = nextLast end; nextLast[k] = i:GetAttribute(k)
					end) then stat.refills += 1 end
				end
			else attrs[i], attrLast[i] = nil, nil; pruned = true end
		end
		for o, t in pairs(tbls) do
			for k in pairs(t) do
				local current = o[k]
				local last = tblLast[o]
				if last and current ~= last[k] then t[k] = current end
				if type(current) == "number" and current < amt and pcall(function() o[k] = amt; local nextLast = tblLast[o]; if not nextLast then nextLast = {}; tblLast[o] = nextLast end; nextLast[k] = o[k] end) then stat.refills += 1 end
			end
		end
		if pruned then stat.fields = countFields() end
	end
	local function restore()
		for v, orig in pairs(vals) do
			local last = valLast[v]
			if last ~= nil then pcall(function() if v.Value == last then v.Value = orig end end) end
		end
		for i, t in pairs(attrs) do
			local last = attrLast[i]
			if last then for k, orig in pairs(t) do pcall(function() if i:GetAttribute(k) == last[k] then i:SetAttribute(k, orig) end end) end end
		end
		for o, t in pairs(tbls) do
			local last = tblLast[o]
			if last then for k, orig in pairs(t) do pcall(function() if o[k] == last[k] then o[k] = orig end end) end end
		end
		table.clear(vals); table.clear(valLast); table.clear(attrs); table.clear(attrLast); table.clear(tbls); table.clear(tblLast)
		stat.fields = 0
	end

	-- 穿墙: 只拦游戏脚本发起的 workspace.Raycast (checkcaller 滤掉执行器脚本); 内部用点调用绕过 __namecall, 天然无递归
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local function pierceCast(origin, dir, params)
		local res = workspace.Raycast(workspace, origin, dir, params) -- 点调用不走 __namecall
		stat.rays += 1
		if not res or isChar(res.Instance) then return res end
		local exclude, left = {}, 16
		rp.IgnoreWater, rp.CollisionGroup = true, "Default"
		if params then
			if params.FilterType == Enum.RaycastFilterType.Include then stat.inc += 1; return res end -- 白名单射线语义不能改
			rp.IgnoreWater, rp.CollisionGroup = params.IgnoreWater, params.CollisionGroup
			for _, i in ipairs(params.FilterDescendantsInstances) do exclude[#exclude + 1] = i end
		end
		while res and left > 0 and not isChar(res.Instance) do
			exclude[#exclude + 1] = res.Instance
			rp.FilterDescendantsInstances = exclude
			res = workspace.Raycast(workspace, origin, dir, rp)
			left -= 1
			stat.pierced += 1
		end
		if res and isChar(res.Instance) then stat.wallHits += 1; return res end
		if res then stat.misses += 1; return nil end -- 穿完仍没打到人: 按未命中处理
		stat.misses += 1
		return nil
	end
	local function setWall(v)
		if v then
			if not hooked then
				if not ncAdd("gun", { Raycast = true }, function(self, _, origin, dir, params)
					if self ~= workspace or not F.gwall then return nil end
					if checkcaller and checkcaller() then return nil end
					if typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then return nil end
					local ok, res = pcall(pierceCast, origin, dir, params)
					if ok then return table.pack(res) end
					warn(`[Selfblox] gun raycast: {tostring(res)}`)
					return nil
				end) then
					toast("执行器没有 hookmetamethod")
					return false
				end
				hooked = true
			end
		elseif hooked then
			ncDel("gun"); hooked = false
		end
		return true
	end
	local function gunTick(dt)
		gunAcc += dt
		if gunAcc < 0.25 then return end
		gunAcc = 0
		if F.ginf then scan(); refill() end
		say("gun_status", string.format("字段 %d · 回填 %d · 射线 %d(穿%d/墙中%d)", stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits))
	end
	local function gunLines()
		local L = {
			string.format("inf=%s wall=%s amount=%d pierce=%d fields=%d refills=%d rays=%d pierced=%d wallHits=%d misses=%d inc=%d",
				tostring(F.ginf), tostring(F.gwall), math.max(1, nn(S.ammo)), 16, stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits, stat.misses, stat.inc),
			`-- 执行器: hookmetamethod={tostring(hookmetamethod ~= nil)} getgc={tostring(getgc ~= nil)} hookfunction={tostring(hookfunction ~= nil)}`,
			"-- 当前跟踪字段",
		}
		for v, orig in pairs(vals) do if v.Parent then L[#L + 1] = `  {v:GetFullName()} = {tostring(v.Value)} (原 {tostring(orig)})` end end
		for i, t in pairs(attrs) do if i.Parent then for k, x in pairs(t) do L[#L + 1] = `  attr {i:GetFullName()}.{k} = {tostring(i:GetAttribute(k))} (原 {tostring(x)})` end end end
		for o, t in pairs(tbls) do for k, x in pairs(t) do L[#L + 1] = `  tbl {k} = {tostring(o[k])} (原 {tostring(x)})` end end
		L[#L + 1] = "-- 手持工具"
		local c = me.Character
		if c then for _, d in ipairs(c:GetChildren()) do if d:IsA("Tool") then
			L[#L + 1] = `  {d:GetFullName()}`
			for k, x in pairs(d:GetAttributes()) do L[#L + 1] = `    attr {k}={fmt(x)}` end
			for _, v in ipairs(d:GetDescendants()) do if v:IsA("ValueBase") then L[#L + 1] = `    {v.ClassName} {v.Name}={fmt(v.Value)}` end end
		end end end
		return L
	end

	feature{ kind = "page", id = "gun", tab = "武", info = function()
		return string.format("无限=%s 穿墙=%s 字段=%d 回填=%d 射线=%d/%d/墙中%d", tostring(F.ginf), tostring(F.gwall), stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits)
	end }
	feature{ group = "子弹",  key = "ginf", label = "无限子弹", num = { "ammo", 999 }, set = function(v) if v then scan(true); refill() end end, off = restore }
	feature{ group = "子弹",  key = "gwall", label = "子弹穿墙", set = setWall, off = function() setWall(false) end }
	feature{ group = "子弹",  kind = "btn", label = "重扫字段", fn = function()
		if not F.ginf then toast("先开 无限子弹"); return end
		local ok, err = pcall(function() scan(true); refill() end)
		toast(if ok then `字段 {stat.fields}` else `扫描失败: {tostring(err)}`)
	end }
	feature{ group = "子弹",  kind = "text", key = "gun_status", label = "拿上武器开无限子弹; 没效果去志页写报告" }
	feature{ kind = "dump", key = "gun", dump = gunLines }
	feature{ kind = "tick", tick = gunTick }
end
installGun(C)

local function installWeaponStatus(C) -- 武页：只读当前装备，未标记的工具不猜作投掷物。
	local feature, me, say, text = C.feature, C.me, C.say, C.text
	local function update()
		local c = me.Character
		local tool = c and c:FindFirstChildOfClass("Tool")
		local yes = tool and (tool:GetAttribute("Throwable") == true or tool:HasTag("Throwable"))
		say("throw_status", if yes then "投掷：" .. tool.Name else "未识别投掷工具")
	end
	feature{ group = "投掷", kind = "text", key = "throw_status", label = "未识别投掷工具", init = update }
	feature{ kind = "tick", loop = update, every = 0.5 }
end
installWeaponStatus(C)

local function installVehicles(C) -- ═════════ 车: 载具 (坐着 = 控制座位所在装配体; 没坐 = 准星"换车"锁定 / 自动绑最近的空座位) ═════════
	local BG, F, S, UIS, VIM, W, alive, btn, clock, feature, flat, gui, hold, hum, isChar, lit, me, mine, mk, nn, num, on, opt, patchValue, reclipAll, restorePatches, root, save, say, spawn, tap, text, toast, vp = C.BG, C.F, C.S, C.UIS, C.VIM, C.W, C.alive, C.btn, C.clock, C.feature, C.flat, C.gui, C.hold, C.hum, C.isChar, C.lit, C.me, C.mine, C.mk, C.nn, C.num, C.on, C.opt, C.patchValue, C.reclipAll, C.restorePatches, C.root, C.save, C.say, C.spawn, C.tap, C.text, C.toast, C.vp
	S.turncap, S.hornkey, S.carmaxstuds, S.carswap = opt("turncap", 1), opt("hornkey", "H"), opt("carmaxstuds", 150), opt("carswap", true) -- 只读配置 (没有面板控件): maxstuds = 装配体外径超过这个数就不当成车
	local picked, pickSeat, pickPath, autoPick, curSeat, att, vf, lv, clipCar, lastCar, lastAnch
	local target, statT, autoT, swapT, brakeArmed = 0, 0, 0, 0, false
	local lamps, lampSaved = {}, setmetatable({}, { __mode = "k" })
	local lampPatches, seatPatches, col = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	local lampGen = 0 -- 闪灯按住循环的代号: 松手/卸载时让旧循环当场作废
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local track, knob, dragX -- 方向盘控件 (init 里建)
	local TRACK_W, TRACK_H, KNOB_R = 200, 36, 18 -- 轨道宽/高、圆点直径: 圆心行程 = TRACK_W/2 - KNOB_R = ±82, 建控件和算转向共用
	local CENTER = UDim2.new(0.5, 0, 0.5, 0) -- 圆点的家: 正中
	local function seat() local h = hum(); return h and h.SeatPart end
	local function seatIn(m) return m:FindFirstChildWhichIsA("VehicleSeat", true) or m:FindFirstChildWhichIsA("Seat", true) end -- 官方继承链: VehicleSeat 和 Seat 互不相干, 只查 "Seat" 会把带 VehicleSeat 的车当成没座位
	local function findByPath(path) -- 锁的那件被游戏换掉后按路径捞回来 (只在 workspace 底下找)
		local node = workspace
		for seg in tostring(path):gmatch("[^.]+") do
			node = (seg == "Workspace") and workspace or (node and node:FindFirstChild(seg))
			if not node then return nil end
		end
		return node
	end
	local swapParams = OverlapParams.new()
	swapParams.FilterType = Enum.RaycastFilterType.Exclude
	local filterChar -- 过滤表只在换人时重设, 不每次查询都新建一个 table
	local function setFilter() if filterChar ~= me.Character then filterChar = me.Character; swapParams.FilterDescendantsInstances = { filterChar } end end
	local function asmDims(r) -- 装配体的粗略外径(格) + 质量: 判「这是车还是地图」量装配体, 不量 Model 容器
		local span, rp = 0, r.Position -- r.Position 是属性读, 原来内层每件都读一次
		for _, d in ipairs(r:GetConnectedParts(true)) do
			local m = (d.Position - rp).Magnitude + 0.5 * d.Size.Magnitude -- 加半件尺寸: 单件的装配体(一整块路面)也能算出来
			if m > span then span = m end
		end
		return span * 2, nn(r.AssemblyMass)
	end
	local function heavyNear(p) -- 附近最重的"没锚定"零件: 锁到装饰件时, 真身往往是它
		setFilter()
		local best, bm, dims = nil, nil, {}
		local pp = p.Position
		for _, d in ipairs(workspace:GetPartBoundsInRadius(pp, 30, swapParams)) do
			if d:IsA("BasePart") and not d.Anchored then
				local r = d.AssemblyRootPart
				local mass = (if r then nn(d.AssemblyMass) else 0) -- 原来同一件要读两遍 AssemblyMass
				if r and mass > (bm or 0) then
					local span = dims[r]
					if span == nil then span = asmDims(r); dims[r] = span end -- 一个装配体的几十个零件只量一次外径, 不逐件重算
					if span <= S.carmaxstuds then best, bm = r, mass end -- 就近改绑也不能改绑到整条街: 30 格里最重的那件往往就是地图
				end
			end
		end
		return best
	end
	local function part() -- 控制部件, 座位
		local s = seat()
		if s then return s.AssemblyRootPart, s end
		if picked and not picked.Parent and pickPath then -- 车被换掉了: 按路径找回
			local node = findByPath(pickPath)
			if node and node:IsA("BasePart") then picked = node; toast(`车被换掉, 自动更到 {node.Name}`) end
		end
		if picked and picked:IsDescendantOf(workspace) then return picked, pickSeat end
		return nil, nil
	end
	local function scopeOf(p) -- 载具范围: 往上第一个「带座位」的 Model; 没有就取最近一个「尺寸像载具」的
		if not p then return nil end
		local best, node = nil, p:FindFirstAncestorOfClass("Model")
		while node do
			if seatIn(node) then return node end
			if not best then
				local sz = node:GetExtentsSize()
				if math.max(sz.X, sz.Y, sz.Z) <= S.carmaxstuds then best = node end
			end
			node = node:FindFirstAncestorOfClass("Model")
		end
		return best
	end
	local cacheP, cacheM
	local function model() -- 缓存: 只有换部件时才重算, 不然每帧扫祖先太贵
		local p = part()
		if p ~= cacheP then cacheP, cacheM = p, scopeOf(p) end
		return cacheM
	end
	local function facing() local p, s = part(); return p and (flat((s or p).CFrame.LookVector) or Vector3.zAxis) end
	local function attach(p)
		if att and att.Parent == p then return end
		if att then att:Destroy() end
		att = mk("Attachment", { Name = "SB_SIBS" }, p)
		vf = mk("VectorForce", { Attachment0 = att, Force = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World, ApplyAtCenterOfMass = true }, att)
		lv = nil
	end
	local function detach() if att then att:Destroy(); att, vf, lv = nil, nil, nil end end
	local clipList, clipSeen, clipKeep, clipBottom, clipLow, clipT, clipWheels, clipFull = {}, {}, {}, {}, nil, -1, false, false
	local function wheelish(d) local nm = d.Name:lower(); return (nm:find("wheel") or nm:find("tire") or nm:find("tyre") or nm:find("轮")) ~= nil end
	local function reclip() reclipAll(col); clipCar, clipList, clipSeen, clipKeep, clipBottom, clipLow, clipT, clipWheels, clipFull = nil, {}, {}, {}, {}, nil, -1, false, false end
	local function bottomY(d) -- 零件在世界坐标里的最低点 (按旋转后的包围盒算)
		local c, z = d.CFrame, d.Size
		return d.Position.Y - 0.5 * (math.abs(c.RightVector.Y) * z.X + math.abs(c.UpVector.Y) * z.Y + math.abs(c.LookVector.Y) * z.Z)
	end
	local function keepRule(d) -- 只留轮胎碰撞; 一个轮子名都认不到时才退回「整车最低 0.5 格内」兜底
		if clipWheels then return wheelish(d) end
		return (clipBottom[d] or math.huge) <= (clipLow or math.huge) + 0.5
	end
	local function rejudge() for _, d in ipairs(clipList) do clipKeep[d] = keepRule(d) or nil end end -- 高度用第一次看到时的值: 悬挂压缩 / 车翻身都不改判
	local function noclip(p, full) -- 只改本车装配体里的非锚定件, 不碰地面/别的车/人物; 切换时先还原再重判
		if p ~= clipCar or full ~= clipFull then reclip(); clipCar, clipFull = p, full end
		if os.clock() - clipT > 0.5 then -- 半秒补一批新零件
			clipT = os.clock()
			local fresh = {}
			for _, d in ipairs(p:GetConnectedParts(true)) do
				if d:IsA("BasePart") and not clipSeen[d] and not d.Anchored and not mine(d) then
					clipSeen[d] = true; clipList[#clipList + 1] = d; fresh[#fresh + 1] = d
					if not full then
						clipBottom[d] = bottomY(d)
						if d.CanCollide then clipLow = math.min(clipLow or math.huge, clipBottom[d]) end -- 本来就不碰撞的(影子/玻璃)不参与"最低"
						if wheelish(d) then clipWheels = true end -- 轮子可能晚一批才出现: 认到就整车重判一次
					end
				end
			end
			if not full and #fresh > 0 then rejudge() end
		end
		for _, d in ipairs(clipList) do if d.Parent and d.CanCollide and (full or not clipKeep[d]) then patchValue(col, d, "CanCollide", false) end end
	end
	local function dropLamps()
		restorePatches(lampPatches)
		for _, l in ipairs(lamps) do if lampSaved[l] == nil then l:Destroy() end end
		table.clear(lamps); table.clear(lampSaved)
	end
	local function asm(p) return p:GetConnectedParts(true) end -- 本车装配体的所有部件 (不是整个 Model 容器, 免得动到别人的车)
	local function setLamps(v)
		local p = part()
		if not p then return end
		local fwd = facing()
		if v and #lamps == 0 then
			for _, d in ipairs(asm(p)) do -- 先接车自己带的灯 (SpotLight/PointLight/SurfaceLight)
				if not mine(d) then
					for _, c in ipairs(d:GetChildren()) do if c:IsA("Light") then lampSaved[c] = true; lamps[#lamps + 1] = c end end
				end
			end
			if #lamps == 0 then -- 车上本来没灯: 装到车头/车尾部件上, 不装座位; 车头朝向和车相反就照背面
				local head, tail, big, vol = nil, nil, nil, 0
				for _, d in ipairs(asm(p)) do
					if not mine(d) then
						local n = d.Name:lower()
						if not head and (n:find("head") or n:find("front") or n:find("lamp")) then head = d
						elseif not tail and (n:find("tail") or n:find("rear") or n:find("brake") or n:find("back")) then tail = d end
						local dvol = d.Size.X * d.Size.Y * d.Size.Z
						if dvol > vol then big, vol = d, dvol end
					end
				end
				head, tail = head or big, tail or big
				local hf = Enum.NormalId.Front
				if head and flat(head.CFrame.LookVector) and flat(head.CFrame.LookVector):Dot(fwd) < 0 then hf = Enum.NormalId.Back end
				lamps[1] = mk("SpotLight", { Name = "SB_Head", Brightness = 14, Range = 160, Angle = 85, Face = hf }, head)
				lamps[2] = mk("SpotLight", { Name = "SB_Tail", Brightness = 8, Range = 80, Angle = 75, Face = hf == Enum.NormalId.Front and Enum.NormalId.Back or Enum.NormalId.Front, Color = Color3.fromRGB(255, 40, 40) }, tail)
			end
		end
		for _, l in ipairs(lamps) do if lampSaved[l] then patchValue(lampPatches, l, "Enabled", v) else l.Enabled = v end end
	end
	local okHorn, HORN = pcall(function() return Enum.KeyCode[S.hornkey] end) -- 存档里 hornkey 大小写写错时 Enum 索引直接抛错; horn 在卸载路径上, 不能让它炸
	if not okHorn or not HORN then HORN = Enum.KeyCode.H end
	local function horn(v) VIM:SendKeyEvent(v, HORN, false, game) end
	local function aimRay()
		local cam = workspace.CurrentCamera
		if not cam then return nil, false end
		rp.FilterDescendantsInstances = { me.Character }
		return workspace.Raycast(workspace, cam.CFrame.Position, cam.CFrame.LookVector * 5000, rp), true -- 点调用: 不被 gun 穿墙钩子改写
	end
	local function pick()
		local hit, hasCam = aimRay()
		if not hasCam then toast("相机尚未就绪"); return end
		if not hit then toast("准星前面没东西"); return end
		local inst = hit.Instance
		if inst:FindFirstAncestorOfClass("Model") == nil and not inst:IsA("BasePart") then toast("打中的不是部件"); return end
		local node, seatM, s = inst:FindFirstAncestorOfClass("Model"), nil, nil
		while node do -- 往上找最近一个「里面真的有座位」的 Model: 绑的是座位所在装配体的根
			s = seatIn(node)
			if s then seatM = node; break end
			node = node:FindFirstAncestorOfClass("Model")
		end
		local r = (s or inst).AssemblyRootPart
		if isChar(inst) then toast("打中的是人, 不是车"); return end
		if not s then -- 没座位才要判「是不是地图」: 量要绑的那个装配体, 不量祖先 Model
			local span, mass = asmDims(r)
			if span > S.carmaxstuds then toast(string.format("打中的是地图/大容器, 不是车 (装配体外径 %.0f 格 > 上限 %d, 质量 %.0f)", span, S.carmaxstuds, mass)); return end -- 数字打进提示: 下次误拒/漏拒, 报告自己就能说明为什么
		end
		if r.Anchored then toast("这个还锁着(锚定), 等游戏解锁"); return end
		picked, pickSeat, pickPath, autoPick = r, s, r:GetFullName(), false
		dropLamps()
		if s then toast(`锁定 {seatM.Name} · 座位 {s.Name}`)
		else toast(`锁定 {inst.Name} · 没座位(只能推/飞/翻转, 没油门)`) end
	end
	local function autoBind() -- 没坐没锁: 找最近的空座位绑上. shortcut: 每秒一次 150 格球查询, 极稠密地图改成 DescendantAdded 注册表
		local r = root()
		if not r then return end
		setFilter()
		local best, bd, bv
		local rp = r.Position
		for _, d in ipairs(workspace:GetPartBoundsInRadius(rp, 150, swapParams)) do
			local isV = d:IsA("VehicleSeat")
			if (isV or d:IsA("Seat")) and not d.Occupant then
				local ar = d.AssemblyRootPart -- 原来同一件要读两遍 AssemblyRootPart
				if ar and (isV or not ar.Anchored) then -- 锚定的普通 Seat 是长椅/椅子, 不是车
					local dist = (d.Position - rp).Magnitude
					if not best or (isV and not bv) or (isV == bv and dist < bd) then best, bd, bv = d, dist, isV end -- VehicleSeat 优先, 同类取最近
				end
			end
		end
		if not best then return end
		picked, pickSeat, pickPath, autoPick = best.AssemblyRootPart, best, best.AssemblyRootPart:GetFullName(), true
		dropLamps()
		toast(`自动绑定 {(best:FindFirstAncestorOfClass("Model") or best).Name} · 座位 {best.Name}`)
	end
	local function flipCar()
		local p, m = part(), model()
		if not p then toast("没有载具"); return end
		local cf = CFrame.new(p.Position + Vector3.yAxis * 2) * CFrame.fromAxisAngle(p.CFrame.LookVector, math.pi)
		if m then m:PivotTo(cf * m:GetPivot().Rotation) else p.CFrame = cf * p.CFrame.Rotation end -- 没有 Model 也能翻
		p.AssemblyAngularVelocity = Vector3.zero
	end
	local function brakeNow(p, v) p.AssemblyLinearVelocity = Vector3.yAxis * v.Y end -- 急刹: 水平速度直接归零, 比推力快且不吃质量

	local REACH = TRACK_W / 2 - KNOB_R -- 圆心能走的单侧行程 (82)
	local function steer()
		local cx = track.AbsolutePosition.X + TRACK_W / 2
		local s = math.clamp((dragX or cx) - cx, -REACH, REACH)
		knob.Position = UDim2.new(0.5, s, 0.5, 0) -- 圆点是纯显示, 只跟手指
		return s / REACH
	end
	local function moveVec() -- 摇杆原始输入 (前推 Z=-1, 右推 X=1): 官方 UserInputService 没有 GetMoveVector, 用 MoveDirection 换回相机坐标
		local h, md = hum(), nil
		md = h and h.MoveDirection
		if not md or md.Magnitude < 1e-3 then return Vector3.zero end
		local r = flat(workspace.CurrentCamera.CFrame.RightVector) or Vector3.xAxis
		return Vector3.new(md:Dot(r), 0, -md:Dot(Vector3.yAxis:Cross(r)))
	end
	local function wheelInit() -- 建好页之后: 钉在屏幕底部的方向盘 (有副作用, 不能放块级)
		local sp = opt("steerpos", nil) -- 上次搬到的位置: 跟面板位置同一套, 存绝对像素、读回来夹回屏幕内
		local homeX, homeY = 0.25 * vp.X - TRACK_W / 2, vp.Y - 10 - TRACK_H -- 默认: 左下正中(左半幅的水平中点), 离底边 10px
		local sx = (if type(sp) == "table" and sp[1] then math.clamp(sp[1], 0, math.max(vp.X - TRACK_W, 0)) else homeX)
		local sy = (if type(sp) == "table" and sp[2] then math.clamp(sp[2], 0, math.max(vp.Y - TRACK_H, 0)) else homeY)
		track = mk("Frame", { Name = "SB_Steer", AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromOffset(sx, sy), Size = UDim2.fromOffset(TRACK_W, TRACK_H), BackgroundColor3 = BG, BackgroundTransparency = 0.4, BorderSizePixel = 0, Visible = false, ZIndex = 10 }, gui)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
		knob = mk("Frame", { Name = "SB_Knob", AnchorPoint = Vector2.new(0.5, 0.5), Position = CENTER, Size = UDim2.fromOffset(KNOB_R * 2, KNOB_R * 2), BackgroundColor3 = Color3.fromRGB(95, 65, 135), BorderSizePixel = 0, Active = true, ZIndex = 11 }, track) -- 圆点任何时候都能拖(转向)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
		local finger, moving, offset
		local function release()
			if moving then save("steerpos", { track.Position.X.Offset, track.Position.Y.Offset }) end
			finger, moving, dragX = nil, false, nil
			knob.Position = CENTER
		end
		local function move(p)
			if moving then
				local camera = workspace.CurrentCamera
				local view = if camera then camera.ViewportSize else vp
				track.Position = UDim2.fromOffset(math.clamp(p.X-offset.X, 0, math.max(0,view.X-TRACK_W)), math.clamp(p.Y-offset.Y, 0, math.max(0,view.Y-TRACK_H)))
			else dragX = p.X; steer() end
		end
		local function begin(i, reposition)
			if finger or not tap(i) then return end
			finger, moving = i, reposition == true -- 方向盘主体负责转向; 独立拖动柄负责移动控件位置
			offset = Vector2.new(i.Position.X, i.Position.Y) - track.AbsolutePosition
			move(i.Position)
		end
		track.Active = true
		on(track.InputBegan, function(i) begin(i, false) end)
		on(knob.InputBegan, function(i) begin(i, false) end)
		local moveHandle = mk("TextButton", { Name = "SB_SteerMove", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(22, 28), BackgroundColor3 = BG, BackgroundTransparency = 0.15, BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Color3.new(1, 1, 1), Text = "↕", AutoButtonColor = false, Active = true, ZIndex = 12 }, track)
		on(moveHandle.InputBegan, function(i) begin(i, true) end)
		on(UIS.InputChanged, function(i)
			if finger and (i == finger or (finger.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement)) then move(i.Position) end
		end)
		on(UIS.InputEnded, function(i) if i == finger then release() end end)
		on(UIS.WindowFocusReleased, release)
	end

	local function syncVehicle() -- 座位限速接管、自动绑车、锚定件改绑、状态提示与诊断快照缓存
		local s = seat()
		if s ~= curSeat then -- 换座: 还原旧座限速, 新座解限速, 灯重挂
			restorePatches(seatPatches)
			curSeat = s
			if s and s:IsA("VehicleSeat") then patchValue(seatPatches, s, "MaxSpeed", math.huge) end
			dropLamps()
			if F.lamp then setLamps(true) end
		end
		if s and autoPick then picked, pickSeat, pickPath, autoPick = nil, nil, nil, false end -- 坐下了: 座位优先, 自动绑的作废; 下车后再找最近的
		local p, sp = part()
		if not p and not s and F.carauto and os.clock() - autoT > 1 then autoT = os.clock(); autoBind(); p, sp = part() end -- 一进游戏就绑: 没坐没锁时每秒找一次
		if p and not sp and p.Anchored and S.carswap and os.clock() - swapT > 1 then
			swapT = os.clock() -- 改绑跟 autoBind 一样每秒一次, 避免每帧做球查询
			local cand = heavyNear(p)
			if cand and cand ~= p then
				picked, pickSeat, pickPath = cand, nil, cand:GetFullName()
				toast(`锚定件改用 {(cand.Name)}`)
				p, sp = cand, nil
			end
		end
		track.Visible = p ~= nil
		if not p then detach(); if clipCar then reclip() end; return nil, nil, nil, nil, false end
		attach(p) -- 锚定的车照样绑, 等游戏解锁后推力直接生效
		local anch = p.Anchored
		if anch ~= lastAnch then
			if lastAnch and not anch then toast("车解锁了, 推力生效") end
			lastAnch = anch
		end
		local m = model()
		if lastCar then lastCar.p, lastCar.s, lastCar.m, lastCar.path = p, s, m, p:GetFullName() else lastCar = { p = p, s = s, m = m, path = p:GetFullName() } end
		return p, sp, s, m, anch
	end
	local function flyStep(p, fwd, anch, acc, dec) -- 飞车: 摇杆(前后左右) + 面板按钮都吃; 松手悬停
		if not lv then lv = mk("LinearVelocity", { Attachment0 = att, MaxForce = math.huge, VectorVelocity = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World }, att) end
		local mv = moveVec()
		local dir = fwd * math.clamp(-mv.Z + ((if acc then 1 else 0)) - ((if dec then 1 else 0)), -1, 1) + (flat(p.CFrame.RightVector) or Vector3.xAxis) * math.clamp(mv.X, -1, 1)
		if dir.Magnitude > 1 then dir = dir.Unit end
		lv.VectorVelocity = anch and Vector3.zero or (dir * S.carfly + Vector3.yAxis * (S.carfly * (((if F.cup then 1 else 0)) - ((if F.cdown then 1 else 0)))))
		vf.Force = Vector3.zero
	end
	local function steerStep(p, v, hv, fwd, spd, gst, st, dt) -- 转向: 游戏自带 Steer 让它自己转, 只叠加滑条多出来的部分
		local extra = st - gst
		if math.abs(extra) <= 0.02 then return end
		p.CFrame = CFrame.fromAxisAngle(Vector3.yAxis, -extra * S.turn * math.clamp(spd / 25, 0.2, S.turncap) * dt) * p.CFrame.Rotation + p.Position
		if spd > 1 then
			local dir = hv:Dot(fwd) < 0 and -fwd or fwd
			p.AssemblyLinearVelocity = hv.Unit:Lerp(dir, math.min(dt * S.grip, 1)).Unit * spd + Vector3.yAxis * v.Y
		end
	end
	local function driveStep(p, v, hv, fwd, mass, anch, acc, dec) -- 油门/倒车/定速驱动
		local f, push = mass * S.acc, Vector3.zero
		if acc and dec then brakeNow(p, v)
		elseif acc then push = fwd * f
		elseif dec then push = -fwd * (f * ((if hv:Dot(fwd) > 3 then 2 else 1))) -- 前进中双倍刹, 停稳或倒车态直接给倒车推力
		elseif F.cruise then push = fwd * math.clamp((target - hv:Dot(fwd)) * mass * 2, -f, f) end
		if not F.cruise then target = hv:Dot(fwd) end
		vf.Force = if anch then Vector3.zero else push
	end
	local function carTick(dt)
		local p, sp, s, m, anch = syncVehicle()
		if not p then return end
		local v = p.AssemblyLinearVelocity
		local hv = Vector3.new(v.X, 0, v.Z)
		local spd, mass, fwd = hv.Magnitude, p.AssemblyMass, facing()
		local gst, thr, st = 0, 0, steer()
		if sp and sp:IsA("VehicleSeat") then gst, thr, st = sp.Steer, sp.Throttle, math.clamp(st + sp.Steer, -1, 1) end
		local acc, dec = F.accel or thr > 0, F.decel or thr < 0
		if os.clock() - statT > 0.2 then
			statT = os.clock()
			say("car_status", `{(m and m.Name or p.Name)} · {(math.floor(spd + 0.5))}{((if s then "" else " · 准星锁定"))}{((if anch then " · 锚定(等游戏解锁)" else ""))}{(F.carclip and not (F.carclip and F.clipmode == "all") and #clipList > 0 and not clipWheels and " · 穿墙没认到轮子(按最低块兜底)" or "")}`)
		end
		if F.carclip then noclip(p, F.clipmode == "all") elseif clipCar then reclip() end
		if F.brake then -- 急刹: 前进和倒车都可解除已就绪的急刹; 按住踏板期间点急刹先驻车
			if not acc and not dec then brakeArmed = true
			elseif brakeArmed then W.brake(false); brakeArmed = false end
		else brakeArmed = false end
		if F.cfly then flyStep(p, fwd, anch, acc, dec); return
		elseif lv then lv:Destroy(); lv = nil end
		if F.brake then brakeNow(p, v); target = 0; vf.Force = Vector3.zero; return end
		steerStep(p, v, hv, fwd, spd, gst, st, dt)
		driveStep(p, v, hv, fwd, mass, anch, acc, dec)
	end

	local function carLines()
		local p, s, cached = part()
		if not p and lastCar then p, s, cached = lastCar.p, lastCar.s, true end -- 打包时没车也能带出最近一辆的结构
		if not p then return { "没有载具 (先用 换车 锁定或坐上去, 再点写报告)" } end
		if cached and not (p:IsDescendantOf(workspace)) then
			return { `最近一辆: {tostring(lastCar.path)}`, "  已经不在 workspace 里了(被游戏销毁/回收) → 结构拿不到, 只能在车还在的时候点写报告" }
		end
		local m = cached and lastCar.m or model()
		local L = {
			`座位: {(s and s:GetFullName() or "-")}   根部件: {p:GetFullName()}   Model: {(m and m:GetFullName() or "-")}{(if cached then " (缓存的最近一辆)" else "")}`,
			string.format("根部件 质量=%.0f 锚定=%s 速度=%.1f 尺寸=(%.0f,%.0f,%.0f)", p.AssemblyMass, tostring(p.Anchored), p.AssemblyLinearVelocity.Magnitude, p.Size.X, p.Size.Y, p.Size.Z) }
		if s and s:IsA("VehicleSeat") then
			L[#L + 1] = string.format("座位: MaxSpeed=%s Torque=%.0f Throttle=%.2f Steer=%.2f 乘员=%s", tostring(s.MaxSpeed), nn(s.Torque), nn(s.Throttle), nn(s.Steer), s.Occupant and (s.Occupant.Parent and s.Occupant.Parent.Name or "?") or "无")
		end
		if clipCar then
			local kept, off = 0, 0
			for _, d in ipairs(clipList) do if clipKeep[d] then kept = kept + 1 elseif d.Parent and not d.CanCollide then off = off + 1 end end
			L[#L + 1] = string.format("穿墙: 认到轮子=%s 保留碰撞=%d 块 已穿=%d 块 (范围=本车装配体, 不是整个 Model 容器)", tostring(clipWheels), kept, off)
		end
		L[#L + 1] = "-- 装配体部件 (含游戏自己的约束/灯/脚本钩子)"
		for _, d in ipairs(p:GetConnectedParts(true)) do
			if not mine(d) then
				L[#L + 1] = string.format("  %-26s %-14s 锚=%-5s 质量=%.0f 尺寸=(%.0f,%.0f,%.0f)", d.Name, d.ClassName, tostring(d.Anchored), d.AssemblyMass, d.Size.X, d.Size.Y, d.Size.Z)
				for _, c in ipairs(d:GetChildren()) do
					if c:IsA("Light") then L[#L + 1] = `        灯 {c.ClassName} {c.Name} Enabled={tostring(c.Enabled)}`
					elseif c:IsA("Constraint") or c:IsA("BodyMover") or c:IsA("Attachment") then L[#L + 1] = `        {c.ClassName} {c.Name}`end
				end
			end
		end
		-- 准星现在打到什么: 车不听话时这一条最有用
		local hit = aimRay()
		L[#L + 1] = `-- 准星射线: {(hit and (hit.Instance.ClassName .. " " .. hit.Instance:GetFullName()) or "没打到东西")}`
		if hit then
			local chain, x = {}, hit.Instance
			while x and x ~= workspace do chain[#chain + 1] = `{x.Name}({x.ClassName})`; x = x.Parent end
			L[#L + 1] = `    祖先: {table.concat(chain, " ← ")}`
		end
		L[#L + 1] = "-- 周围的座位 (以车为圆心 150 格内, 半径扫描, 不看场景多大)"
		setFilter()
		local center = p.Position
		local found = {}
		for _, d in ipairs(workspace:GetPartBoundsInRadius(center, 150, swapParams)) do if d:IsA("Seat") or d:IsA("VehicleSeat") then found[#found + 1] = d end end
		if #found == 0 then L[#L + 1] = "    车周围 150 格没有 Seat/VehicleSeat → 这辆车没有座位"
		else
			for _, d in ipairs(found) do
				L[#L + 1] = string.format("    %-34s %-12s 距离=%.0f 乘员=%s", d:GetFullName(), d.ClassName, (d.Position - center).Magnitude, d.Occupant and (d.Occupant.Parent and d.Occupant.Parent.Name or "?") or "空")
			end
		end
		L[#L + 1] = "-- 车周围 25 格里的部件 (车的真身, 不依赖 Model 层级)"
		local near = 0
		for _, d in ipairs(workspace:GetPartBoundsInRadius(center, 25, swapParams)) do
			if d:IsA("BasePart") and near < 24 then
				near += 1
				L[#L + 1] = string.format("    %-30s %-14s 距离=%.0f 质量=%.0f 尺寸=(%.0f,%.0f,%.0f)", d.Name, d.ClassName, (d.Position - center).Magnitude, nn(d.AssemblyMass), d.Size.X, d.Size.Y, d.Size.Z)
			end
		end
		return L
	end
	feature{ kind = "page", id = "sibs", tab = "车" }
	feature{ group = "驾驶",  kind = "num", layout = "pair", w = 0.5, key = "acc", def = 500, label = "加速" }
	feature{ group = "驾驶",  kind = "num", layout = "pair", w = 0.5, key = "carfly", def = 60, label = "飞速" }
	feature{ group = "驾驶",  kind = "num", layout = "pair", w = 0.5, key = "grip", def = 5, label = "抓地" }
	feature{ group = "驾驶",  kind = "num", layout = "pair", w = 0.5, key = "turn", def = 2.2, label = "转向" }
	feature{ group = "驾驶",  kind = "btn", label = "换车(准星)", fn = pick }
	-- 167 去重: 「穿墙」+「穿墙模式」原来两个控件说同一件事 → 一个三档钮 (关 / 车身 / 全穿)。
	-- 内部还是老样子读 F.carclip (布尔) 和 F.clipmode (body/all), 换档时一起改, 别的代码不用动。
	local function setCarMode(v)
		F.carclip, F.clipmode = v ~= "off", (if v == "all" then "all" else "body")
		return true
	end
	feature{ group = "驾驶",  kind = "cycle", key = "carmode", save = "carmode", def = (if opt("carclipall", false) then "all" else "off"),
		cycle = { "off", "body", "all" }, text = { off = "穿墙 关", body = "穿墙 车身", all = "穿墙 全穿" }, lit = true,
		set = setCarMode, init = function() setCarMode(F.carmode or "off") end }
	feature{ group = "驾驶",  key = "cruise", label = "定速" }
	feature{ group = "驾驶",  key = "cfly", label = "飞车" }
	feature{ group = "控制",  kind = "btn", label = "翻转 180°", fn = flipCar }
	feature{ group = "控制",  key = "lamp", label = "常亮", set = function(v) if v then setLamps(true) else dropLamps() end end, off = dropLamps }
	local function flash(v) -- 按住就持续闪, 松手还原常亮开关之前的灯状态
		lampGen += 1; local gen = lampGen
		if not v then if F.lamp then setLamps(true) else dropLamps() end; return end
		spawn(function()
			while alive.value and gen == lampGen and F.flash do
				if not alive.value or gen ~= lampGen then return end
				setLamps(true); task.wait(0.12)
				if not alive.value or gen ~= lampGen then return end
				setLamps(false); task.wait(0.12)
			end
			if alive.value and gen == lampGen then if F.lamp then setLamps(true) else dropLamps() end end
		end)
	end
	feature{ group = "控制",  kind = "hold", key = "flash", label = "闪", set = flash }
	feature{ group = "控制",  key = "carauto", save = "carauto", def = true, label = "自动绑车" }
	feature{ group = "控制",  key = "hornon", label = `常声({S.hornkey})`, set = horn, off = function() horn(false) end }
	feature{ group = "控制",  kind = "hold", label = "声", set = horn }
	feature{ group = "控制",  key = "brake", label = "急刹", w = 1, h = 36, set = function(v) if not v then brakeArmed = false end end } -- 单占一行, 加高方便触屏急停
	feature{ group = "控制",  kind = "hold", layout = "pair", w = 0.5, key = "accel", label = "▲ 加速", h = 36 }
	feature{ group = "控制",  kind = "hold", layout = "pair", w = 0.5, key = "decel", label = "▼ 减速", h = 36 }
	feature{ group = "控制",  kind = "hold", layout = "pair", w = 0.5, key = "cup", label = "飞 ↑", h = 36 }
	feature{ group = "控制",  kind = "hold", layout = "pair", w = 0.5, key = "cdown", label = "飞 ↓", h = 36 }
	feature{ group = "控制",  kind = "text", key = "car_status", label = "上车即控; 没车对准按换车" }
	feature{ kind = "dump", key = "car", dump = carLines }
	feature{ kind = "tick", tick = carTick, init = wheelInit, off = carStop }
end
installVehicles(C)

local function installDrift(C) -- ═════════ 漂: 人物推进 (开着就一直沿车头方向推, 不需要油门/刹车) ═════════
	local F, S, UIS, feature, flat, hum, me, mk, nn, num, on, save, tap = C.F, C.S, C.UIS, C.feature, C.flat, C.hum, C.me, C.mk, C.nn, C.num, C.on, C.save, C.tap
	local att, vf
	local pedals = {}
	local pedalNames = { gas=1, throttle=1, accelerate=1, accelerator=1, brake=-1, decelerate=-1, ["油门"]=1, ["刹车"]=-1 }
	local function nativePedals()
		on(UIS.InputBegan, function(i)
			if not F.drift or not tap(i) then return end
			local pg = me:FindFirstChildOfClass("PlayerGui")
			if not pg then return end
			for _, hit in ipairs(pg:GetGuiObjectsAtPosition(i.Position.X, i.Position.Y)) do
				local b = if hit:IsA("GuiButton") then hit else hit:FindFirstAncestorWhichIsA("GuiButton")
				if b then
					pedals[i] = pedalNames[b.Name:lower()] or (b:IsA("TextButton") and pedalNames[b.Text:lower()]) or nil
					return
				end
			end
		end)
		on(UIS.InputEnded, function(i) pedals[i] = nil end)
		on(UIS.WindowFocusReleased, function() table.clear(pedals) end)
	end
	local function driftRoot(c)
		local h = c and c:FindFirstChildOfClass("Humanoid")
		local seat = h and h.SeatPart
		return (seat and seat.AssemblyRootPart) or (c and c:FindFirstChild("Root")), h, seat
	end
	local function driftTick(dt)
		local c = me.Character
		local r, hum, seat = driftRoot(c)
		if not (r and r:IsDescendantOf(workspace)) or r.Anchored then if att then att:Destroy(); att = nil end; return end
		-- 157 自查 (真机日志「推进=true 质量=inf」): 这钮在飞机里一直在给整架飞机加幽灵推力 (5×质量, 越飞越快, 转弯率随速度掉),
		--   质量=inf 时力=inf 还会弄坏物理。两道闸: 人形角色身上不推 (漂移游戏的车体是另一个叫 Root 的零件); 质量非有限不推
		if hum and r == hum.RootPart then if att then att:Destroy(); att = nil end; return end
		local m = r.AssemblyMass
		if not (type(m) == "number" and m == m and m > 0 and m < 1e6) then if att then att:Destroy(); att = nil end; return end
		if not att or att.Parent ~= r then
			if att then att:Destroy() end
			att = mk("Attachment", { Name = "SB_DRIFT" }, r)
			vf = mk("VectorForce", { Attachment0 = att, Force = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World, ApplyAtCenterOfMass = true }, att)
		end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		local axis = if seat and seat:IsA("VehicleSeat") then seat.ThrottleFloat else 0
		for _, pedal in pairs(pedals) do if pedal < 0 then axis = -1; break elseif axis >= 0 then axis = 1 end end
		if axis < 0 then
			local v = r.AssemblyLinearVelocity
			local planar = Vector3.new(v.X, 0, v.Z)
			local speed = planar.Magnitude
			vf.Force = if speed > 0 and dt > 0 then -planar.Unit * (m * math.min(math.max(0, S.ddec), speed / dt)) else Vector3.zero
		else
			vf.Force = look * (math.max(0,S.dacc) * axis * m)
		end
	end
	local function driftOff() if att then att:Destroy(); att = nil end end
	feature{ kind = "page", id = "drift", tab = "漂", info = function()
		local c = me.Character
		local r = driftRoot(c)
		if not (r and r:IsDescendantOf(workspace)) then return "加速=" .. tostring(S.dacc) .. " 无车体" end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		return string.format("加速=%s 前向速度=%.1f 质量=%.0f 锚=%s", tostring(S.dacc), r.AssemblyLinearVelocity:Dot(look), nn(r.AssemblyMass), tostring(r.Anchored))
	end }
	feature{ key = "drift", save = "drift", def = false, label = "推进", init = nativePedals, tick = driftTick, off = function() table.clear(pedals); driftOff() end }
	feature{ kind = "num", key = "dacc", def = 5, label = "加速" }
	feature{ kind = "num", key = "ddec", def = 5, label = "减速" }
end
installDrift(C)

local function installRecorder(C) -- ═════════ 志: 统一长时录制 / 25MB 自动切片 / 写报告 / 各页的录制控件 ═════════
	local DUMP, F, Http, LOGFILE, PREVLOG, S, VERSION, btn, clock, dumpKeys, feature, flat, logFns, nn, num, pos, save, saved, say, text, runtimeHooks = C.DUMP, C.F, C.Http, C.LOGFILE, C.PREVLOG, C.S, C.VERSION, C.btn, C.clock, C.dumpKeys, C.feature, C.flat, C.logFns, C.nn, C.num, C.pos, C.save, C.saved, C.say, C.text, C.runtimeHooks
	local pageInfos = function(...) local fn = runtimeHooks.pageInfos; if fn then return fn(...) end; return {} end
	local SLICE_KB = 24000 -- 24000 KiB = 24,576,000 B, 严格低于 25MB 上传上限
	local count, written, sliceIdx, inited, lastCfg, lastPage, lastDump = 0, 0, 0, false, nil, nil, {}
	local cleanupStatus, autoPrev = "旧日志尚未清理", nil
	local lastPlaneDumpAt = -1e9 -- 飞行功能诊断采样节流
	local function readLog()
		if not (isfile and readfile) then return "" end
		local okr, cur = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or "" end)
		return okr and type(cur) == "string" and cur or ""
	end
	local function sliceCap()
		return if F.logslice then SLICE_KB * 1024 else 0
	end
	local function appendMode()
		return F.logwrite == "append"
	end
	local function nextSliceName()
		local n = sliceIdx + 1
		if isfile then while n < 10000 and isfile(string.format("Selfblox_log_%03d.txt", n)) do n += 1 end end
		sliceIdx = n
		return string.format("Selfblox_log_%03d.txt", n)
	end
	local function writeLog(txt, reset)
		if not reset and appendfile then
			local okAppend, result = pcall(appendfile, LOGFILE, txt)
			if okAppend and result ~= false then written += #txt; return true end
		end
		if not writefile then return false end
		local bodyTxt = reset and txt or (readLog() .. txt)
		local okWrite, result = pcall(writefile, LOGFILE, bodyTxt)
		if not okWrite or result == false then return false end
		if reset and isfile and readfile then
			local okRead, savedText = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or nil end)
			if not okRead or savedText ~= bodyTxt then return false end
		end
		written = #bodyTxt
		return true
	end
	local function cleanupOldLogs() -- 仅清理本模块命名空间中的旧日志副本/切片/失败备份, 保留当前主日志
		if type(listfiles) ~= "function" or type(delfile) ~= "function" or type(isfile) ~= "function" then
			return "旧日志未清理(缺 listfiles/delfile/isfile, 无法枚举并复核)"
		end
		local paths, seenPath = {}, {}
		for _, directory in ipairs({ "", "." }) do
			local ok, found = pcall(listfiles, directory)
			if ok and type(found) == "table" then
				for _, path in ipairs(found) do
					if type(path) == "string" and not seenPath[path] then
						seenPath[path] = true
						paths[#paths + 1] = path
					end
				end
			end
		end
		if #paths == 0 then return "旧日志清理未确认(目录枚举为空或失败)" end
		local baseName = tostring(LOGFILE):gsub("\\\\", "/"):match("([^/]+)$") or tostring(LOGFILE)
		local prevName = tostring(PREVLOG):gsub("\\\\", "/"):match("([^/]+)$") or tostring(PREVLOG)
		local candidates, removed, failed, remaining = 0, 0, 0, 0
		for _, path in ipairs(paths) do
			local normalized = path:gsub("\\\\", "/")
			local name = normalized:match("([^/]+)$") or normalized
			local oldSession = name == prevName
				or name:match("^Selfblox_log_%d+%.txt$") ~= nil
				or name:match("^Selfblox_log_%d+%(%d+%)%.txt$") ~= nil
				or name:match("^Selfblox_log%(%d+%)%.txt$") ~= nil
			if oldSession and name ~= baseName then
				candidates += 1
				local existsBeforeOk, existsBefore = pcall(isfile, path)
				if existsBeforeOk and existsBefore then
					local okDelete, result = pcall(delfile, path)
					local okCheck, existsAfter = pcall(isfile, path)
					if okDelete and result ~= false and okCheck and not existsAfter then
						removed += 1
					else
						failed += 1
						if not okCheck or existsAfter then remaining += 1 end
					end
				elseif not existsBeforeOk then
					failed += 1
					remaining += 1
				end
			end
		end
		return "旧日志清理: 候选 " .. candidates .. " / 删除确认 " .. removed .. " / 失败 " .. failed .. " / 残留 " .. remaining
	end
	local function archiveOversized(cur, cap) -- 把当前会话日志按行切片, 每片 <= cap
		if not writefile then return false end
		local pos, len, made = 1, #cur, false
		while pos <= len do
			local stop = math.min(pos + cap - 1, len)
			if stop < len then
				local revNL = cur:sub(pos, stop):match("^.*()\n")
				if revNL and revNL > 1 then stop = pos + revNL - 1 end
			end
			if not pcall(writefile, nextSliceName(), cur:sub(pos, stop)) then return false end
			made = true; pos = stop + 1
		end
		return made
	end
	local function archiveLog(cur, cap, note)
		if writefile and type(cur) == "string" and #cur > 0 then
			local ok = if cap > 0 and #cur > cap then archiveOversized(cur, cap) else pcall(writefile, nextSliceName(), cur)
			if not ok then pcall(writefile, PREVLOG, cur) end
		end
		lastCfg, lastPage = nil, nil; table.clear(lastDump)
		writeLog(`---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ({note}) ----\n`, true)
	end
	local function initLog()
		if inited then return end
		inited = true
		count, written, sliceIdx = 0, 0, 0
		lastCfg, lastPage = nil, nil; table.clear(lastDump); autoPrev = nil
		lastPlaneDumpAt = -1e9
		local header = `---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ----\n`
		if appendMode() then
			written = #readLog() -- 追加模式的实际文件大小, 切片和状态行都按总大小算
			if writeLog(header, false) then
				cleanupStatus = "追加模式: 保留旧日志"
				writeLog(cleanupStatus .. "\n", false)
				if logFns.newSession then pcall(logFns.newSession) end
			else
				cleanupStatus = "追加失败(缺 appendfile/writefile)"
			end
		elseif writeLog(header, true) then
			cleanupStatus = cleanupOldLogs()
			writeLog(cleanupStatus .. "\n", false) -- 清理结果进入新会话主日志, 可离线复核
			if logFns.newSession then pcall(logFns.newSession) end
		else
			cleanupStatus = "旧日志未清理(新主日志重置失败)"
			writeLog(header, false) -- 保留原有降级录制能力, 但明确提示未清理
		end
	end
	local function logTick() -- 每 S.logint 秒一轮 (loop 每轮 pcall: 某页的状态函数抛错, 记录也不会永久停)
		initLog()
		local L = { `[{clock(true)}] #{count}` }
		local cfg = Http:JSONEncode(saved)
		if cfg ~= lastCfg then L[#L + 1] = `配置 {cfg}`; lastCfg = cfg end -- 配置不变不重复刷进长时日志
		local pageLines = pageInfos()
		local pageKey = table.concat(pageLines, "\n")
		if pageKey ~= lastPage then
			for _, line in ipairs(pageLines) do L[#L + 1] = line end
			lastPage = pageKey
		end
		if F.logdetail then
			for _, k in ipairs(dumpKeys()) do
				local ok, lines, sig = pcall(DUMP[k], true)
				if not ok then
					L[#L + 1] = `-- {k} dump 报错: {tostring(lines)}`
				elseif #lines > 0 then
					local key = sig or table.concat(lines, "\n")
					if key ~= lastDump[k] then
						lastDump[k] = key
						L[#L + 1] = `-- {k} dump`
						for _, x in ipairs(lines) do L[#L + 1] = "  " .. tostring(x) end
					end
				end
			end
		end
		local autoKeys = { "probe", "weap", "crash", "mods", "fuelp" }
		local now = os.clock()
		if not F.logdetail and (F.pfuel or F.pmaneuver or F.pguard) and now - lastPlaneDumpAt >= math.max(1, nn(S.logint)) then
			autoKeys[#autoKeys + 1] = "plane" -- 油箱钉子 / 活动方向标志 / Damage 状态共用飞机诊断
			lastPlaneDumpAt = now
		end
		for _, pk in ipairs(autoKeys) do -- 录制默认收集探针; 活动飞机功能时额外采集 plane dump
			local pfn = DUMP[pk]
			if pfn then
				local pok, plines, psig = pcall(pfn, true)
				if not pok then L[#L + 1] = `-- {pk} 探针报错: {tostring(plines)}`
				elseif type(plines) == "table" and #plines > 0 then
					local pkey = psig or table.concat(plines, "\n")
					if pkey ~= lastDump[pk] then
						lastDump[pk] = pkey
						L[#L + 1] = `-- {pk} 探针`
						for _, x in ipairs(plines) do L[#L + 1] = "  " .. tostring(x) end
					end
				end
			end
		end
		local txt = `{table.concat(L, "\n")}\n`
		local cap = sliceCap()
		if cap > 0 and written > 0 and written + #txt > cap then -- 满片前先归档为 Selfblox_log_001.txt... 再续写新卷
			local cur = ""
			if isfile and readfile then
				local okr, s = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or "" end)
				if okr and type(s) == "string" then cur = s end
			end
			archiveLog(cur, cap, `第 {sliceIdx + 1} 片续卷`)
		end
		if not writeLog(txt, false) then say("log_status", "写盘失败 (缺 writefile/appendfile)"); return end
		count += 1
		say("log_status", `{math.floor(written / 1024)}KB`)
	end
	feature{ kind = "page", id = "log", tab = "志" }
	feature{ group = "录制",  kind = "text", key = "log_status", label = "日志" }
	-- 145: 报告只留这一个按钮 (原来三个按钮都调同一个 dumpNow: 写 selfblox_dump.txt + 复制剪贴板)
	-- 146: 不再先 logFns.scan(): 飞机那段出报告时自己会扫一遍 (planeLines), 原来按一下扫两遍
	-- 151 抓参数: 把最新 Design JSON(游戏真正发给服务器的页面参数)梳成名 = 值写进日志 —— 截图读数不可信, 以后都以这份为准
	local function fmtVal(v)
		if type(v) == "number" then
			if v == math.floor(v) and math.abs(v) < 2 ^ 31 then return tostring(math.floor(v)) end
			return (string.format("%.4g", v))
		elseif type(v) == "string" then
			return (v:gsub("[\r\n]+", "⏎"):sub(1, 120))
		end
		return tostring(v)
	end
	local function fmtDesign(d)
		local out, n = {}, 0
		local active, visited = {}, {}
		local function walk(t, path, depth)
			if n >= 4000 then return end
			if active[t] then n += 1; out[#out + 1] = path .. " = <循环引用>"; return end
			if visited[t] then n += 1; out[#out + 1] = path .. " = <重复引用>"; return end
			if depth >= 32 then n += 1; out[#out + 1] = path .. " = <深度上限>"; return end
			active[t], visited[t] = true, true
			local keys = {}
			for k in next, t do keys[#keys + 1] = k end
			table.sort(keys, function(a, b)
				local ta, tb = type(a), type(b)
				if ta ~= tb then return ta < tb end
				if ta == "number" then return a < b end
				return tostring(a) < tostring(b)
			end)
			for _, k in ipairs(keys) do
				if n >= 4000 then break end
				local v = rawget(t, k)
				local p = if type(k) == "number" then `{path}[{k}]` elseif path == "" then tostring(k) else `{path}.{k}`
				if type(v) == "table" then
					if next(v) ~= nil then walk(v, p, depth + 1) else n += 1; out[#out + 1] = p .. " = {}" end -- 空表也留一行, 免得像"没这个参数"
				else
					n += 1
					out[#out + 1] = `{p} = {fmtVal(v)}`
				end
			end
			active[t] = nil
		end
		walk(d, "", 0)
		if n >= 4000 then out[#out + 1] = "…还有没列的 (行数上限 4000)" end
		return out
	end
	logFns.writeLog, logFns.initLog = writeLog, initLog -- 154: 飞测结果要写进日志
	logFns.autoParams = function(d) -- 153 自动抓参数: 游戏每发一份设计 (动一下滑条) 自动记「改了哪几处」+ 全量 name = 值, 不用按按钮
		if type(d) ~= "table" then return end
		initLog()
		local lines = fmtDesign(d)
		local flat = {}
		for _, l in ipairs(lines) do
			local k, v = l:match("^(.-) = (.*)$")
			if k then flat[k] = v end
		end
		local first, diff = autoPrev == nil, {}
		for k, v in pairs(flat) do
			local o = autoPrev and autoPrev[k]
			if not first and o ~= v then diff[#diff + 1] = `  {k}: {o or "(新)"} → {v}` end
		end
		if not first then
			for k, v in pairs(autoPrev) do
				if flat[k] == nil then diff[#diff + 1] = `  {k}: {v} → (删)` end
			end
			table.sort(diff)
		end
		autoPrev = flat
		if not first and #diff == 0 then
			writeLog(`页面参数(自动) {clock(true)}: 跟上次一样 (又发了一遍)\n`, false)
			return
		end
		local what = if first then "首次" else `跟上次比改 {#diff} 处`
		local js = ""
		if first then -- 157: 抓参数按钮去掉后, 原始 JSON 改在首发时自动附一次 (参数永不漏)
			local okj, j = pcall(Http.JSONEncode, Http, d)
			js = "\n原始 JSON (全量, 防漏, 首发一次): " .. (if okj then j else "(JSONEncode 报错)") .. "\n"
		end
		writeLog(`\n── 页面参数(自动) {os.date("%Y-%m-%d ")}{clock(true)} {what} ──\n` .. (#diff > 0 and (table.concat(diff, "\n") .. "\n") or "") .. table.concat(lines, "\n") .. "\n" .. js, false)
	end
	-- 157: 「抓参数」按钮去掉了 (153 起自动抓, 主人原话「不用按按钮」); 要全量+原始 JSON 就翻日志里的「页面参数(自动)」段
	feature{ group = "录制", hidden = true, kind = "num", key = "logint", def = 2, label = "间隔s" }
	feature{ group = "录制", key = "rec", save = "rec", def = true, label = "录制", set = function(v) if v then inited = false; count, written, sliceIdx = 0, 0, 0; cleanupStatus = "新会话待启动" end end, loop = logTick, every = function() return math.max(0.2, nn(S.logint)) end,
		onerr = function(err) say("log_status", `记录出错 (下一轮再试): {tostring(err)}`) end }
	feature{ group = "录制", hidden = true, key = "logdetail", save = "logdetail", label = "录明细", set = function(v) if v then table.clear(lastDump) end end }
	feature{ group = "录制", hidden = true, key = "logslice", save = "logslice", def = true, label = "25MB切片" }
	feature{ group = "录制", kind = "cycle", key = "logwrite", save = "logwrite", def = "overwrite", label = "日志写入",
		cycle = { "overwrite", "append" }, text = { overwrite = "写入 覆盖", append = "写入 追加" },
		set = function(v) inited = false; count, written, sliceIdx = 0, 0, 0; if v == "append" then cleanupStatus = "追加模式待启动" else cleanupStatus = "覆盖模式待启动" end end }
	-- 录制相关的控件全在这一页: 下面这些原来在 机 / 枪 页, 函数还在各自的块里, 通过 logFns 调
	feature{ group = "录制", hidden = true, key = "wdiag", label = "武器探针", set = function(v) if not logFns.setWdiag then return false end; return logFns.setWdiag(v) end }
end
installRecorder(C)

local function installPlaneWeapons(P) -- ═════════ 武: 无限导弹 / 无限子弹 / 无限炸弹 / 无限武器 ═════════
	local F, Http, RS, W, clock, delay, feature, fmt, logFns, me, ncAdd, ncDel, on, ownTbl, planes, say, spawn, toast = P.F, P.Http, P.RS, P.W, P.clock, P.delay, P.feature, P.fmt, P.logFns, P.me, P.ncAdd, P.ncDel, P.on, P.ownTbl, P.planes, P.say, P.spawn, P.toast
	local weapStatus
	-- ── 武段主体 ──
		-- 真机日志 (Selfblox_log-6, 26.12.4.3.130): 自己发出去的 Design JSON 里 radials[] 带 kind / size / uid / symmetry, 不带 lostMask; 别人的飞机同名字段带 lostMask (已经打掉的挂点 / 舵面位掩码, 不是弹药数); 机身段 fuselage.sections[] 里还能带 {"missile":"aim9l","missiles":2}; 补弹接口 PlaneNet.Rearm (0 个参数)。
		-- 133 / 134 真机: 三个开关全开, 丢了 2 颗炸弹 14 发火箭, 界面上的弹药数 2→1 / 14→4, 写 0 —— 钉住的那张设计表上根本没出现 lostMask。所以 135 起不猜字段名, 加了一条不靠表的: 开关开着 + 游戏存档没说在地面 → 调游戏自己的 PlaneNet.Rearm。
		-- 139 真机 (Selfblox_log-9): 三个开关都没开, 只开了武器诊断 —— A 拍到 149958 张表 (带武器字样 3791 张), B 扫到 60945/150000 没扫完, 所以日志里没有「变了哪些表」。
		--    这份日志倒是把方向弄清楚了: (1) "rearmed", <UserId>, true 是服务器广播「谁补弹了」(收, 不是发); 自己开火发的是 "trigger" / "launch" / "burst", 不带 id。
		--    (2) 界面上的弹药数在 PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count (炸弹 4→3, 火箭 14→12→10, 开一炮就变)。 (3) 自己的 Design JSON 里只有挂点, 没有弹药数。
		-- 140 起: 开火那一刻顺着调用栈翻游戏函数的上值找弹药计数 (见下面「140」那段); 界面数字当裁判 + 重放游戏自己的 "rearmed" 处理函数; B 快照只查便宜指纹变了 / 新出现 / 键多又带武器字样的表, 几秒出结果。
		-- 142 起: 再加一条「按形状找」—— 141 真机 (selfblox_dump-4) 开了 2 发导弹 + 2 次机炮, 上面这套没认出弹药计数 (钉 0); 武器诊断 B 拍到了游戏自己的弹药表:
		--    导弹 { left, most, name, next }、机炮 { firing, most, name, left }、炸弹 { bay, level, position, shown, kind, stack, slot }, 都是开火之后才出现的表, 不在开火函数的上值里。
		-- 148 真机 (selfblox_dump-6 / Selfblox_log-11, 26.12.10.4.147, 09:36–09:40): 四个开关全开打了 20 炮 (rockets ×14 / launch ×2 / burst ×2 / bomb ×2, 另有 trigger ×22)。
		--    三层里只有形钉在干活 (形钉867 形拉839 —— 弱键记录被回收时计数漏减, 867 是虚的): 炸弹 2/2 拉回来了; 但导弹 1/2、火箭 6/14 没拉满,
		--    40 张 20MM 表里 2/3 是「掉过 0 次」的漏钉 (掉在 0.4 秒窗口外 / 表开出来就在亏空上), 形状行只按名字列 40 张, 火箭 / 导弹的表全藏在「另 174 张」里看不见。
		--    重放 0 次 (getconnections 缺失或取不到连接, 一声不吭把自己关了, 日志里连原因都没留); 服务器补弹 09:38:51→09:39:02 共 3 次全 {ok=false} 后锁死
		--    (145 真机在天 22 次 + 这次 3 次, 25 次全拒)。148 因此: ① 名字对得上自己挂的武器、又比目标少的候选直接补钉 (20MM↔mg151 / HYDRA↔lau68 别名
		--    + 界面武器项的 size), 不再只认 0.4 秒窗口里掉过的; ② 重放走不了要把原因写进状态行 (重放×(原因)), getconnections 不行就按常量表找
		--    Weapons 的处理函数 (同时认识 rearmed 和开火动词的) 重放; ③ 游戏说在空中就不再问服务器 (25 次全拒, 白烧 3 次额度还锁死), 落地 / 没存档才问;
		--    ④ 形钉计数改成「现在钉着 / 累计钉过」, 形状行低于目标的排前面 + 按名汇总, 漏钉的不再被按名字排序埋掉。
		local KIND_SW = { missile = "wmissile", missiles = "wmissile", gun = "wammo", guns = "wammo", gunpod = "wammo", rocketpod = "wammo", rockets = "wammo", rocket = "wammo", bomb = "wbomb", bombs = "wbomb" } -- 设计表里的 kind → 哪个开关管它 (火箭巢算子弹; 复数形式真机没见过, 备着)。148 重构: 不叫 KIND —— 外面同名的 KIND 是控件分发表 (toggle/hold/btn/…), 同名遮蔽过
		local SUB = { "wmissile", "wammo", "wbomb" } -- 三个分开关; 总开关 wall = 三个都开 (167: 总开关不再占控件, 只当内部状态)
		local DOWN_VERBS = { downed = true, crashed = true, destroyed = true, wreck = true } -- 自己发出去的「已坠毁/已摧毁」上报: 开着飞机不损坏时拦下, 撞地不再被服务器认毁
		-- ── 167 武器全录: 「全录」原来只记 Remote 清单 / 设计参数 / 界面读数, 武器收发一条都没进日志 ——
		--    主人问「为什么武器不在全录里面录」, 答案就是这个。现在不管开关开没开, 只要录制 (或录明细) 开着,
		--    PlaneNet 的武器往来 (自己发出去的开火 / 补弹, 服务器推回来的广播) 就逐条写进日志, 也进 weap dump。
		local wTrail, wTrailOf, wCount, wSent, wGot, wPend = {}, {}, 0, 0, 0, {}
		local wShots, wShotTotal = {}, 0 -- 每次实际发出的开火事件独立记时; 不做同类合并
		ownTbl[wShots] = true
		local wConn, wLastFlush, wDropped = nil, -1e9, 0
		local function wArg(v)
			local t = type(v)
			if t == "string" then return (v:gsub("[%c]", " "):sub(1, 48))
			elseif t == "number" or t == "boolean" then return tostring(v)
			elseif t == "table" then
				local o, n = {}, 0
				for k, x in next, v do
					if n >= 6 then o[#o + 1] = "…"; break end
					n += 1
					o[#o + 1] = `{tostring(k)}={if type(x) == "string" then x:sub(1, 20) else tostring(x)}`
				end
				return "{" .. table.concat(o, " ") .. "}"
			end
			return typeof(v)
		end
		local function wLine(dir, verb, body) return `{dir} {tostring(verb)} {body}` end
		local function verbInfo(v) -- Remote 首参可能是字符串或带 __tostring 的枚举值; 以显示名末段归一化, 原始显示名仍保留在日志
			local raw = tostring(v)
			local key = (raw:match("([%w_]+)$") or raw):lower()
			return raw, key
		end
		local function wShot(verb, body) -- 每次开火独立留时间戳, 同一武器连续发射也不合并
			local stamp = clock(true)
			wShotTotal += 1
			wShots[#wShots + 1] = { at = stamp, verb = tostring(verb), body = body }
			if #wShots > 256 then table.remove(wShots, 1) end
		end
		local function wRec(dir, verb, body)
			if dir == "发" then wSent += 1 else wGot += 1 end
			local key = wLine(dir, verb, body)
			local stamp = clock(true)
			-- 逐条事件写入队列, 即使内容完全相同也保留时刻与顺序; 仅 dump 摘要做计数合并。
			if #wPend < 512 then wPend[#wPend + 1] = `{stamp} {key}` else wDropped += 1 end
			local e = wTrailOf[key]
			if e then e.n += 1; e.t = os.clock(); e.at = stamp; return end
			wCount += 1
			local r = { t = os.clock(), at = stamp, dir = dir, verb = tostring(verb), body = body, n = 1 }
			wTrailOf[key] = r
			wTrail[#wTrail + 1] = r
			if #wTrail > 160 then local old = table.remove(wTrail, 1); wTrailOf[wLine(old.dir, old.verb, old.body)] = nil end
		end
		local function wFlush() -- 日志写入节流: 0.5 秒一批, 录制 / 录明细都没开就只留在内存 (dump 里还看得到)
			if #wPend == 0 then return end
			if not (F.rec or F.logdetail) or not logFns.writeLog then table.clear(wPend); return end
			local now = os.clock()
			if now - wLastFlush < 0.5 then return end
			wLastFlush = now
			local txt = table.concat(wPend, "\n") .. (wDropped > 0 and (`\n  （另有 {wDropped} 条事件因队列上限未写）`) or "")
			table.clear(wPend)
			wDropped = 0
			pcall(function() logFns.initLog(); logFns.writeLog("\n── 武器往来 ──\n" .. txt .. "\n", false) end)
		end
		logFns.newSession = function() -- 新日志会话从零计武器事件; 不把上一会话尚未刷盘的队列混进新文件
			table.clear(wTrail); table.clear(wTrailOf); table.clear(wPend); table.clear(wShots)
			wCount, wSent, wGot, wShotTotal, wDropped, wLastFlush = 0, 0, 0, 0, 0, -1e9
		end
		local wNoOn = false
		local function wWire() -- 服务器 → 客户端: 挂上 Weapons 的 OnClientEvent, 收到什么记什么
			if wConn or wNoOn then return end
			if type(on) ~= "function" then wNoOn = true; return end
			local pn = RS:FindFirstChild("PlaneNet")
			local w = pn and pn:FindFirstChild("Weapons")
			if not w then return end
			wConn = on(w.OnClientEvent, function(...)
				local a = table.pack(...)
				local parts = {}
				for i = 2, math.min(a.n, 6) do parts[#parts + 1] = wArg(a[i]) end
				wRec("收", a[1], table.concat(parts, " "))
			end)
		end
		local own, pinned, notes, noteN = nil, {}, {}, {} -- 自己发出去的 Design 解码结果 / GC 里认成同一份的表 / 探针 + 诊断输出 (每种一行; noteN[行] = 探针数到几张表都是这个样)
		local side, sideN, sideT = {}, {}, {} -- 钩子顺手记的: 每种调用一行; sideN[文本] = 累计几次; sideT[文本] = 末次时刻 (147: 原来每次一行「(第 N 次)」, 每轮 dump 都原样再打一遍, 看着像每轮又调了三遍)
		local uiItems, uiMax, uiAt, uiWatched = {}, {}, -1e9, setmetatable({}, { __mode = "k" }) -- 界面上的武器项 "kind:size" → Count 标签 / 见过的最大数 / 上次扫界面 / 已经挂了信号的标签
		local uiGen = 0 -- 界面武器项重建过几代 (148: 名字对照表要跟着重建)
		local uiLine, lineMax, lineMap = nil, {}, {} -- 143: PlaneFlightHud/Weapons 那一行文字 / 行里每个数字见过的最大值 / 数字前面的词 → 哪个开关管它
		local learn = setmetatable({}, { __mode = "k" }) -- 表 / 函数 → { [键] = 记录 { o, k, up, last, max, seen, hits, need, sw, path, t, noisy, pinned, dead, fails } }; 弱键: 游戏把表换掉 / 回收了, 记录自己就没了
		local pinSet = setmetatable({}, { __mode = "k" }) -- 认准的弹药计数: 表 / 函数 → { [键] = 记录 }
		local pins = {} -- 认准的弹药计数 (最多 64 个), pinStores 每帧拉回最大值
		local fireN, learnN, pinN, pinFail = 0, 0, 0, 0 -- 学过几次开火 / 手上的记录数 / 拉回过几次 / 写不进去的次数
		local lastFireAt, shortSince = -1e9, nil -- 上次开火 (学了一次) 的时刻 / 界面数字从哪一刻起一直低于见过的最大值
		local replayAt, replayN, replayOK, replayOff, replayWhy = -1e9, 0, nil, false, nil -- 重放游戏自己的 "rearmed" 处理: 上次时刻 / 次数 / 有没有生效 / 试了几次没反应就停 / 走不了的原因 (148: 状态行要写明, 不能一声不吭关掉)
		ownTbl[side], ownTbl[sideN], ownTbl[sideT], ownTbl[pins] = true, true, true, true
		local dirty, lastScan, scanN, wr, acc, hooked = true, -1e9, 0, 0, 0, false
		local rearmAt, rearmN, rearmRes = -1e9, 0, "" -- 自动补弹: 上次调的时刻 / 调了几次 / 上次返回
		local diagTry = -1e9 -- 上次开始拍 A 的时刻 (空表 / 第二张没拍到时隔 2 秒重拍)
		local beginA, beginB, stepDiag -- 登记拍第一张 / 拍第二张 / 诊断状态机每帧走一步 (下面才赋值; 钩子 / tick / 开关里先引用)
		local learnWalk, pinStores, replayRearm, hudWatch, learnSweep -- 开火那一刻学一次 / 每帧拉回 / 重放游戏的补弹处理 / 给界面数字挂信号 / 每半秒把记录过一遍 (下面才赋值; 钩子 / tick / 开关里先引用)
		local shapeStep -- 142: 每帧: 分帧扫 GC 找形状对的弹药表 → 平时记着值 → 我们刚开过炮的窗口里掉下来的钉住 → 拉回 (下面才赋值)
		local cand, shapeJob, shotWin, shotAt = setmetatable({}, { __mode = "k" }), nil, nil, -1e9 -- 142: 形状候选 (表 → 记录, 弱键: 游戏把表换掉记录自己就没了) / 正在分帧过的 GC 名单 / 刚开过一炮的窗口 { till, sw, verb } / 上次开火时刻
		local postAt = -1e9 -- 143: 上次「开火后补拍一份 GC 名单」的时刻
		local shapeN, shapePin, shapePinEver, shapePull, shapeFail = 0, 0, 0, 0, 0 -- 142: 候选表数 / 现在钉着的 (148: 每帧重数, 弱键记录被回收不再漏减) / 累计钉过 / 拉回过几次 / 写不进去的次数
		local rearmDead, rearmOff, rearmTries, rearmSkip = 0, false, 0, false -- 自动补弹连着几次没给补 (报错 / 不是表 / ok=false / wanted=0): 连着 3 次就停 (rearmOff); rearmTries: 这一回弹药掉了问了几次, 问满 6 次还没回来也停; 开关动一下才清零; rearmSkip (148): 游戏说在空中, 不问
		ownTbl[cand] = true
		local air -- 游戏存飞行存档时带的 airborne (CargoRemote:InvokeServer("flight","save",…)); nil = 还没见过存档 / 已清。真机 dump 里飞机的座位没有乘员, 所以不拿座位判断在不在飞机上
		ownTbl[pinned], ownTbl[notes], ownTbl[noteN] = true, true, true
		local FIRE = { bomb = true, rockets = true, rocket = true, launch = true, missile = true, trigger = true, gun = true, guns = true, torpedo = true, rail = true } -- 自己发出的明确开火动词; 未知事件仍记录但不计为发射
		local function shotInfo(v) -- 仅明确动词计入开火; 先统一处理字符串/枚举显示名
			local raw, key = verbInfo(v)
			return raw, key, FIRE[key] == true
		end
		local snapA, attrA, shotVerb, snapAt, armExpiry = nil, nil, nil, 0, nil -- 诊断快照 A / 飞机属性快照 / 已经开的那一炮 / 快照时刻 / 2 分钟过期 (下面才赋值; 钩子里先引用, 所以先声明)
		local job = nil -- 正在拍的快照: kind "A"/"B", ph "collect"/"scan"/"diff", list 表名单, i / j 游标, v 指纹, n / hot / fail / err / raw / tries / got / bad / why, t0, wd / mine, verb, rows / quiet / newN / goneN / ex
		local diagGen = 0 -- 每次开关诊断 +1: 排队的「0.4 秒后拍第二张」过期就作废
		local function note(s) if #notes < 320 then notes[#notes + 1] = s end end
		local function sideNote(s) -- 147: 同一种调用只记一行, 次数和末次时刻另算
			if not sideN[s] then if #side >= 20 then return end; side[#side + 1] = s end
			sideN[s] = (sideN[s] or 0) + 1
			sideT[s] = clock(true)
		end
		-- 界面上的弹药数: PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count (139 真机: 炸弹 4→3、火箭 14→12→10, 开一炮界面就跟着变)
		local function uiScan() -- 在 PlayerGui 里找这些武器项 (整个界面扫一遍, 只在没找到 / 隔了一阵子时做)
				local pg = me and me:FindFirstChildOfClass("PlayerGui")
				if not pg then return end
				uiAt = os.clock()
				local ok, ds = pcall(pg.GetDescendants, pg)
				if not ok or type(ds) ~= "table" then return end
				local found = {}
				for _, d in ipairs(ds) do
						local ok1, nm = pcall(function() return d.Name end)
						if ok1 and type(nm) == "string" and nm:sub(1, 5) == "Item_" then
								local ok2, c = pcall(d.FindFirstChild, d, "Count")
								if ok2 and c then
										local ok3, isL = pcall(c.IsA, c, "TextLabel")
										if ok3 and isL then found[nm:sub(6)] = c end
								end
						end
				end
				table.clear(uiItems) -- 界面重开 / 换飞机时标签会换一批: 整个重建, 旧的作废
				for k, c in pairs(found) do uiItems[k] = c end
				uiGen += 1
				uiLine = nil
				for _, d in ipairs(ds) do -- 143: 141 真机 dump 里整个界面只有 PlaneFlightHud/Weapons 这一行写着弹药数
					local ok1, nm = pcall(function() return d.Name end)
					if ok1 and nm == "Weapons" then
						local ok2, isL = pcall(d.IsA, d, "TextLabel")
						local ok3, par = false, nil -- (不能写成 ok2 and isL and pcall(...): and 表达式只出一个值, par 会是 nil)
						if ok2 and isL then ok3, par = pcall(function() return d.Parent end) end
						if ok3 and par and par.Name == "PlaneFlightHud" then uiLine = d; table.clear(lineMax); break end
					end
				end
		end
		local function uiCounts(scan) -- 读界面上的弹药数: { "bomb:an_m64" = 3, … }; 顺便记下见过的最大数。scan: 读不到 / 隔了一分钟就重扫一遍界面
				local function read()
						local out = {}
						for k, c in pairs(uiItems) do
								local ok, s = pcall(function() return c.Text end)
								local v = ok and tonumber(s) or nil
							if v then out[k] = v; if not uiMax[k] or v > uiMax[k] then uiMax[k] = v end end
						end
						return out
				end
				local out = read()
				if scan then
						local now = os.clock()
						if (next(out) == nil and now - uiAt > (next(uiItems) == nil and 20 or 5)) or now - uiAt > 60 then
								uiScan()
								out = read()
						end
				end
				return out
		end
		local function uiText() -- 状态行 / dump 用: "bomb:an_m64=3 missile:aim9b=4"
			local c, ks, p = uiCounts(false), {}, {}
			for k in pairs(c) do ks[#ks + 1] = k end
			table.sort(ks)
			for _, k in ipairs(ks) do p[#p + 1] = `{k}={c[k]}` end
			return table.concat(p, " ")
		end
		local function norm(s) return (s:lower():gsub("[^%w]", "")) end
		local function lineCounts() -- 143: 那一行文字里的数字: { "AIM-9B#1" = 2, … }。名字里的数字 (MG151 / AIM-9B / AN-M64) 是一个词, 不算
			local out = {}
			local ok, s = false, nil -- (同上: uiLine and pcall(...) 只出一个值)
			if uiLine then ok, s = pcall(function() return uiLine.Text end) end
			if not ok or type(s) ~= "string" then return out end
			local i, n, word, ord = 1, #s, "?", {}
			while i <= n do
				local a = s:find("[%a%d]", i)
				if not a then break end
				local e
				if s:sub(a, a):match("%a") then -- 字母开头的词 (可带数字 / - / _)
					e = s:find("[^%w%-_]", a) or (n + 1)
					word = s:sub(a, e - 1)
				else -- 单独的数字
					e = s:find("[^%d]", a) or (n + 1)
					local num = tonumber(s:sub(a, e - 1))
					ord[word] = (ord[word] or 0) + 1
					local key = word .. "#" .. ord[word]
					if num then
						out[key] = num
						if not lineMax[key] or num > lineMax[key] then lineMax[key] = num end
					end
				end
				i = e
			end
			return out
		end
		local function lineSwitch(word) -- 这一行的词是哪种武器: 按自己设计表里的挂点 (kind / size) 对; 对不上再按字面
			local nw = norm(word)
			if lineMap[nw] ~= nil then return lineMap[nw] or nil end
			local sw
			for _, r in ipairs(rawget(own or {}, "radials") or {}) do
				local sz, kd = type(r) == "table" and rawget(r, "size"), type(r) == "table" and rawget(r, "kind")
				if type(sz) == "string" and kd and KIND_SW[kd] then
					local ns = norm(sz)
					if ns ~= "" and (nw == ns or nw:find(ns, 1, true)) then sw = KIND_SW[kd]; break end
				end
			end
			if not sw then
				if nw:find("bomb", 1, true) then sw = "wbomb"
				elseif nw:find("missile", 1, true) then sw = "wmissile"
				elseif nw:find("gun", 1, true) or nw:find("rocket", 1, true) or nw:find("ammo", 1, true) or nw:find("cannon", 1, true) then sw = "wammo" end
			end
			lineMap[nw] = sw or false
			return sw
		end

		-- ── 140: 弹药数在哪张表里, 不再猜字段名。139 真机日志: 自己发出去的 Design JSON 里只有挂点 (kind / size / uid / symmetry), 没有弹药数;
		--    服务器广播的 "rearmed", <UserId>, true 是「谁补弹了」(收, 不是发); 自己开火发出去的是 "trigger" / "launch" / "burst" (不带 id)。
		--    所以: 开火那一刻顺着调用栈找到游戏自己的函数, 翻它的上值 (表、函数的上值, 最多 4 层), 记下每个非负整数; 两次开火之间「掉下来」的整数
		--    就是弹药计数 —— 名字像 count / ammo / left… 的掉一次就认, 其余的要掉两次 (还得跟界面上同类武器见过的最大数对得上);
		--    平时自己会变的 (计时器 / 帧数 / 油量) 每半秒对一遍, 「没开火却变了」就永不录用。认准的每帧拉回见过的最大值。
		--    界面上的弹药数 (PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count) 还当裁判: 数字掉了 2 秒还没回来, 就把游戏自己的 "rearmed"
		--    处理函数按 (me.UserId, true) 重放一遍 (getconnections); 两条路都不通, 才每 5 秒调一次服务器的 PlaneNet.Rearm。
		local LEARN_SW = { launch = "wmissile", missile = "wmissile", bomb = "wbomb", torpedo = "wbomb", rockets = "wammo", rocket = "wammo", burst = "wammo", gun = "wammo", guns = "wammo", rail = "wammo" } -- 开火动词 → 哪个开关管它
		local AMMO_NAMES = { count = true, counts = true, ammo = true, left = true, remaining = true, rounds = true, shots = true, missiles = true, bombs = true, rockets = true, stores = true, charges = true, magazine = true, clip = true, stock = true, qty = true, quantity = true, num = true, loaded = true, capacity = true, avail = true, available = true } -- 名字像弹药数的: 掉一次就认
		local NOT_AMMO = { heat = true, temperature = true, temp = true, clock = true, time = true, tick = true, fuel = true, hp = true, health = true, damage = true, speed = true, velocity = true, vel = true, pos = true, position = true, x = true, y = true, z = true, vx = true, vy = true, vz = true, wx = true, wy = true, wz = true, throttle = true, altitude = true, height = true, mass = true, alpha = true, beta = true, mach = true, gload = true, frame = true, frames = true, seed = true, id = true, uid = true, index = true, idx = true, slot = true, group = true, stage = true, phase = true, age = true, delay = true, cooldown = true, countdown = true, wait = true, timer = true, next = true, last = true, since = true, ["until"] = true, at = true, t = true, dt = true, r = true, g = true, level = true, rank = true, money = true, cash = true, price = true, cost = true, score = true, xp = true, kills = true, deaths = true, ping = true, fps = true, shotsfired = true, fired = true, spent = true, used = true } -- 名字像别的东西的: 不记
		local ownWords, ownWordsFor = {}, nil -- 自己这架飞机的武器名 (aim9b / an_m64 / lau68 / mg151 …) 和挂点种类: 路径里带它的也算「像弹药数」
		local function nameKind(p) -- 叶子自己的名字 (路径最后一段): true = 像弹药数 (掉一次就认) / false = 像别的东西 (不记) / nil = 说不上来 (掉两次、且最大值跟界面上同类武器对得上才认)
				-- 上值表的名字 (stores / mounts / misc…) 不算: 同一张表里跟着掉一次的别的计数 (salvo、冷却…) 会混进来
				if ownWordsFor ~= own then
						table.clear(ownWords)
						for _, r in ipairs(rawget(own or {}, "radials") or {}) do
								if type(r) == "table" then
										for _, k in ipairs({ "kind", "size" }) do local x = rawget(r, k); if type(x) == "string" then ownWords[x:lower()] = true end end
								end
						end
						ownWordsFor = own
				end
				local leaf = p:match("([^%.]+)$") or p
				if leaf:sub(1, 1) == "#" then return nil end -- 数组下标: 说不上来
				local l = leaf:lower()
				if NOT_AMMO[l] then return false end
				if AMMO_NAMES[l] or ownWords[l] then return true end
				local s = leaf:gsub("(%l)(%u)", "%1_%2"):gsub("(%u)(%u%l)", "%1_%2") -- bombCount / ammo_left / missilesLeft… 拆成词再认一遍
				local good
				for w in s:gmatch("%a+") do
						w = w:lower()
						if NOT_AMMO[w] then return false end
						if AMMO_NAMES[w] or ownWords[w] then good = true end
				end
				return good
		end
		local function upGet() return (debug and debug.getupvalue) or getupvalue end
		local function upSet() return (debug and debug.setupvalue) or setupvalue end
		local function hudOK(r) -- 名字说不上来的叶子: 最大值得跟界面上某个同类武器见过的最大数一样才录用 (界面上没有武器项时没得比, 照样录用)
				if next(uiItems) == nil then return true end
				for key, mx in pairs(uiMax) do
						if KIND_SW[key:match("^([^:]+)") or ""] == r.sw and mx == r.max then return true end
				end
				return false
		end
		local function pin(r) -- 认准了: 进名单 (最多 64 个)
				if r.pinned or r.dead or #pins >= 64 then return end
				r.pinned = true
				local m = pinSet[r.o]
				if not m then m = {}; pinSet[r.o] = m end
				m[r.k] = r
				pins[#pins + 1] = r
		end
		local function unpin(r) -- 不认了: 摘掉 (记录留着, learnSweep 顺手清)
				if not r.pinned then return end
				r.pinned, r.dead = false, true
				local m = pinSet[r.o]
				if m then m[r.k] = nil end
		end
		local function slot(o, k, v, p, up, sw, touched, fresh) -- 记一个整数叶子: 第一次见只建档, 之后跟上次比
				local m = learn[o]
				if not m then m = {}; learn[o] = m end
				local r = m[k]
				if not r then
						if learnN >= 4000 or fresh[1] >= 800 or v ~= math.floor(v) or v < 0 or v > 1e6 or nameKind(p) == false then return end -- 只记非负整数; 名字像别的东西的不记
						learnN += 1; fresh[1] += 1
						m[k] = { o = o, k = k, up = up, last = v, max = v, seen = v, hits = 0, need = nameKind(p) and 1 or 2, sw = nil, path = p, t = os.clock(), noisy = false, pinned = false, dead = false, fails = 0 }
						return
				end
				if r.dead then return end
				local last = r.last
				r.last, r.seen = v, v
				if v == last then return end
				touched[#touched + 1] = { r = r, prev = last }
				if r.noisy then return end
				if v > last then -- 往上涨: 不是弹药计数 (或者是刚补满): 重新学
						if v > r.max then r.max = v end
						r.hits = 0; unpin(r)
						return
				end
				if last - v > 64 or r.max - v > 64 or v < 0 then -- 掉太多: 不像弹药数
						r.hits = 0; unpin(r)
						return
				end
				r.hits += 1
				if sw then r.sw = sw end
				if r.hits >= r.need and r.sw and F[r.sw] and (r.need == 1 or hudOK(r)) then pin(r) end
		end
		learnWalk = function(sw) -- 开火 / 界面数字变了的那一刻: 顺着调用栈翻游戏函数的上值, 把整数叶子过一遍
				local getup, info = upGet(), debug and debug.info
				if not (getup and info) then return end
				fireN += 1
				lastFireAt = os.clock()
				local okS, mySrc = pcall(info, 1, "s")
				if not okS then mySrc = nil end
				local seenT, seenF, touched, fresh, nodes, fnN = {}, {}, {}, { 0 }, 0, 0
				local walkT, walkF
				walkT = function(tb, path, d)
						if seenT[tb] or nodes >= 500 then return end
						seenT[tb] = true; nodes += 1
						local n, k = 0, nil
						while n < 64 do
								local ok, nk, v = pcall(next, tb, k)
								if not ok or nk == nil then break end
								k = nk; n += 1
								local tk, tv = type(k), type(v)
								local p = path .. "." .. (tk == "string" and k or (tk == "number" and "#" .. k or "?"))
								if tv == "number" then slot(tb, k, v, p, false, sw, touched, fresh)
								elseif tv == "table" and d < 4 then walkT(v, p, d + 1)
								elseif tv == "function" and d < 2 then walkF(v, p, d + 1) end
						end
				end
				walkF = function(f, path, d)
						if seenF[f] or fnN >= 40 then return end
						seenF[f] = true; fnN += 1
						local i = 1
						while true do
								local ok, name, v = pcall(getup, f, i)
								if not ok or name == nil then break end
								local p = path .. "^" .. (type(name) == "string" and name or "?")
								local tv = type(v)
								if tv == "number" then slot(f, i, v, p, true, sw, touched, fresh)
								elseif tv == "table" then walkT(v, p, d + 1)
								elseif tv == "function" and d < 2 then walkF(v, p, d + 1) end
								i += 1
						end
				end
				for lvl = 2, 14 do
						local ok1, f = pcall(info, lvl, "f")
						local ok2, src = pcall(info, lvl, "s")
						if not ok1 or not ok2 then break end
						if type(f) ~= "function" then
								if src == nil then break end -- 栈到底了
						elseif mySrc == nil or src ~= mySrc then walkF(f, "栈" .. lvl, 0) end
				end
				if #touched == 0 then return end
				-- 界面当参照: 这一下之前界面上的数字 (还没刷新) 就是「满」的数: 叶子掉之前的值跟它对得上, 最大值就按界面上见过的最大数算
				local c = uiCounts(false)
				for _, e in ipairs(touched) do
						local r = e.r
						if r.sw and not r.noisy and not r.dead then
								for key, v in pairs(c) do
										if KIND_SW[key:match("^([^:]+)") or ""] == r.sw and v == e.prev and uiMax[key] and uiMax[key] > r.max then r.max = uiMax[key] end
								end
						end
				end
		end
		pinStores = function() -- 每帧: 认准的弹药计数拉回见过的最大值 (只管开关开着的)
				local getup, setup = upGet(), upSet()
				if not getup then return end
				for i = #pins, 1, -1 do
						local r = pins[i]
						if r.dead then table.remove(pins, i) else
								if F[r.sw] and (not r.up or setup) then
										local ok, nm, cur
										if r.up then ok, nm, cur = pcall(getup, r.o, r.k) else ok, cur = pcall(rawget, r.o, r.k) end
										if not ok or type(cur) ~= "number" then r.dead = true; unpin(r)
										elseif cur < r.max and cur >= 0 and r.max - cur <= 64 then
												local ok2
												if r.up then ok2 = pcall(setup, r.o, r.k, r.max) else ok2 = pcall(rawset, r.o, r.k, r.max) end
											if ok2 then pinN += 1; r.last, r.seen, r.fails = r.max, r.max, 0
												else pinFail += 1; r.fails += 1; if r.fails > 30 then r.dead = true; unpin(r) end end
										end
								end
						end
				end
		end
		learnSweep = function(now) -- 每半秒把记录过一遍: 没开火却自己变了的 (计时器 / 帧数 / 油量) 永不录用; 够格又没钉的钉上; 记录太多就清掉没用的
				local getup = upGet()
				if not getup then return end
				local quiet, n = now - lastFireAt > 0.6, 0
				for o, m in pairs(learn) do
						for k, r in pairs(m) do
								if r.dead then m[k] = nil else
										n += 1
										local ok, nm, cur
											if r.up then ok, nm, cur = pcall(getup, o, k) else ok, cur = pcall(rawget, o, k) end
										if not ok or type(cur) ~= "number" then r.dead = true; unpin(r)
										else
											if cur ~= r.seen then
												if quiet then r.noisy = true; r.hits = 0; unpin(r) end
											r.seen = cur
										end
										if not r.noisy and not r.pinned and r.sw and F[r.sw] and r.hits >= r.need and (r.need == 1 or hudOK(r)) then pin(r) end
										end
								end
						end
				end
				learnN = n -- 弱键表里的记录会被回收悄悄带走: 每次对账重新数一遍
				if n > 1500 then -- 记录太多: 没钉、没掉过、10 秒没动过的清掉, 给新表腾地方
						for o, m in pairs(learn) do
								for k, r in pairs(m) do
										if not r.pinned and r.hits == 0 and now - r.t > 10 then m[k] = nil end
								end
						end
				end
		end
		-- ── 142: 按形状找弹药表。141 真机 (selfblox_dump-4): 上面那套「顺着调用栈翻上值」没认出弹药计数 (2 发导弹 + 2 次机炮, 钉 0);
		--    武器诊断 B 拍到了游戏自己的弹药表 —— 导弹 { left = 2, most = 2, name = "AIM-9B", next = true }、机炮 { firing = false, most = 2000, name = "20MM", left = 1656 }、
		--    炸弹 { bay = 3, level = 1, position = …, shown = …, kind = "an_m64", stack = 5, slot = 4 } —— 都是开火之后才出现的表, 不在开火函数的上值里, 上面那套摸不到。
		--    做法: 跟着设计表那次 getgc (8 秒一遍) 把 GC 名单分帧过一遍 (一帧几千张), 形状对的表收成候选、平时记着值;
		--    只有「我们自己刚开了一炮的 0.4 秒里掉下来」的候选才钉 (别人的飞机 / 自己会变的表不会正好在这个窗口里跟着掉); 钉住的每帧拉回 most (没有 most 的拉回见过的最大值);
		--    钉住之后还在窗口外自己往下掉的 (冷却条 / 计时器) 记一次过, 两次就永不录用。
		local SHAPE_WIN, SHAPE_STEP, SHAPE_BUDGET, SHAPE_MAX, SHAPE_DROP = 0.4, 6000, 0.004, 4000, 4096 -- 开炮后多久之内掉下来才算数 (秒) / 一帧最多过这么多张表 / 这么多秒 / 候选最多这么多张 / 一次最多掉多少还算弹药
		local SHAPE_SW = { trigger = "wammo" } -- trigger (按住 / 松开机炮) 也算开了一炮, 按机炮算
		-- 148: 游戏弹药表上的名字跟挂点 size 对不上 —— 机炮弹药叫 20MM (挂点是 mg151 / m61), 火箭叫 HYDRA (挂点是 lau68), 只认 size 就全漏。
		local GAME_SW = { mg151 = "wammo", ["20mm"] = "wammo", m61 = "wammo", vulcan = "wammo", lau68 = "wammo", hydra = "wammo", hydra70 = "wammo", ffar = "wammo", ["25mm"] = "wammo", ["30mm"] = "wammo", ["23mm"] = "wammo", ["37mm"] = "wammo", ["57mm"] = "wammo", ["127mm"] = "wammo" } -- 游戏弹药表名字 → 开关 (名字本身就说清了武器种类, 不用等开火窗口)
		local nameSwFor, nameSwMap, nameGen = nil, {}, -1 -- 名字对照表 / 建表时的界面世代: 换飞机 / 界面重建了就再建一遍
		local function nameSw(nm) -- 148: 表上的名字 → 哪个开关管它 (nil = 不是自己挂的武器); 规整后对不上再按包含关系 (aim9b2 含 aim9b 算一个)
			if type(nm) ~= "string" then return nil end
			if nameSwFor ~= own or nameGen ~= uiGen then
				nameSwFor, nameGen = own, uiGen
				table.clear(nameSwMap)
				for k, sw in pairs(GAME_SW) do nameSwMap[k] = sw end
				for _, r in ipairs(rawget(own or {}, "radials") or {}) do
					if type(r) == "table" then
						local sw = KIND_SW[rawget(r, "kind")]
						if sw then
							for _, k in ipairs({ "kind", "size" }) do
								local x = rawget(r, k)
								if type(x) == "string" then nameSwMap[norm(x)] = sw end
							end
						end
					end
				end
				-- 真实设计日志: 炸弹/导弹也可装在 fuselage.sections, 不一定出现在 radials.
				local fuselage = rawget(own or {}, "fuselage")
				for _, section in ipairs(type(fuselage) == "table" and rawget(fuselage, "sections") or {}) do
					if type(section) == "table" then
						for field, sw in pairs({ bomb = "wbomb", missile = "wmissile", rocket = "wammo", torpedo = "wbomb" }) do
							local model, count = rawget(section, field), rawget(section, field .. "s")
							if type(model) == "string" and model ~= "" and (type(count) ~= "number" or count > 0) then nameSwMap[norm(model)] = sw end
						end
					end
				end
			end
			local n = norm(nm)
			local sw = nameSwMap[n]
			if sw then return sw end
			for key, s in pairs(nameSwMap) do
				if #key >= 4 and #n >= 4 and (n:find(key, 1, true) or key:find(n, 1, true)) then return s end
			end
			return nil
		end
		local function ownHit(nm) -- 143: 表上的名字是不是自己挂的武器 (AIM-9B / an_m64 …): 是的话掉一次就钉, 不用等第二次 (148: 别名也算)
			return nameSw(nm) ~= nil
		end
		local function shapeCheck(o) -- 这张表是不是弹药表: 是 → (计数字段, 容量字段或 nil, 名字); 不是 → nil
			if ownTbl[o] or (table.isfrozen and table.isfrozen(o)) then return end
			local l, m = rawget(o, "left"), rawget(o, "most")
			if type(l) == "number" and type(m) == "number" and l >= 0 and m >= l and m >= 1 and m <= 1e7 and l == math.floor(l) and m == math.floor(m) then
				local nm = rawget(o, "name")
				if type(nm) == "string" and #nm > 0 and #nm <= 40 then return "left", "most", nm end
			end
			local s = rawget(o, "stack")
			if type(s) == "number" and s >= 0 and s <= 1e7 and s == math.floor(s) then
				local kd = rawget(o, "kind")
				if type(kd) == "string" and #kd > 0 and #kd <= 40 and (rawget(o, "slot") ~= nil or rawget(o, "bay") ~= nil or rawget(o, "level") ~= nil) then return "stack", nil, kd end
			end
		end
		local function shapeRows() -- 形状候选现在长什么样 (dump / 诊断报告里带上: 开火前后对一下)
			local list, n, groups = {}, 0, {}
			for o, r in pairs(cand) do
				n += 1
				list[n] = { k = r.name .. " " .. r.key, o = o, r = r }
				local g = groups[r.name]
				if not g then g = { n = 0, pin = 0, short = 0, full = 0 }; groups[r.name] = g end
				g.n += 1
				local v = rawget(o, r.key)
				if r.pinned then g.pin += 1 end
				if type(v) == "number" and v < r.target then g.short += 1 else g.full += 1 end
			end
			-- 148: 低于目标又没钉住的排前面 (dump-6: 漏钉的全被按名字排序埋在「另 174 张」里), 其余按名字
			table.sort(list, function(x, y)
				local xs = not x.r.pinned and (rawget(x.o, x.r.key) or 0) < x.r.target
				local ys = not y.r.pinned and (rawget(y.o, y.r.key) or 0) < y.r.target
				if xs ~= ys then return xs end
				return x.k < y.k
			end)
			local out = { `形状表 {n} 张` }
			local names = {}
			for k in pairs(groups) do names[#names + 1] = k end
			table.sort(names)
			local seg = {}
			for _, k in ipairs(names) do
				local g = groups[k]
				seg[#seg + 1] = `{k}×{g.n}(钉{g.pin} 缺{g.short} 满{g.full})`
			end
			out[#out + 1] = "  按名 " .. table.concat(seg, " ")
			for i = 1, math.min(n, 40) do
				local x = list[i]
				local r = x.r
				out[#out + 1] = `  形状[{i}] {x.k}={tostring(rawget(x.o, r.key))}{r.cap and (" " .. r.cap .. "=" .. tostring(rawget(x.o, r.cap))) or ""} (目标 {tostring(r.target)}, 掉过 {r.hits} 次{r.drop and (" 最近 -" .. r.drop .. " @" .. tostring(r.verb)) or ""}{r.pinned and (" 钉 " .. r.sw .. (r.late and "(补)" or "")) or ""}{r.bad and " 永不录用" or ""})`
			end
			if n > 40 then out[#out + 1] = `  …另 {n - 40} 张` end
			return out
		end
		local function same(a, b) -- 两张设计表是不是同一架飞机: 挂点个数一样, 每个挂点的 kind / size / uid 都对得上 (143: shapeStep 也调它, 得放在它前面)
			if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b or #a == 0 then return false end
			for i = 1, #a do
				local x, y = a[i], b[i]
				if type(x) ~= "table" or type(y) ~= "table" or rawget(x, "kind") ~= rawget(y, "kind") or rawget(x, "size") ~= rawget(y, "size") or rawget(x, "uid") ~= rawget(y, "uid") then return false end
			end
			return true
		end
		shapeStep = function(now) -- 每帧: 分帧扫 → 比对 → 拉回
			local win = shotWin
			if win and now > win.till then shotWin, win = nil, nil end
			local j = shapeJob
			if j then -- 143: 分帧过 GC 名单: 设计表 (跟自己的同一份) 和形状候选一起收; 走完才换上新认的设计表
				local t0, c = os.clock(), 0
				local step = j.fast and 60000 or (win and 24000 or SHAPE_STEP) -- 补拍的名单 / 刚开过炮: 走快一点 (开火那一刻才建的表要赶在窗口里扫到)
				local gc, done = j.gc, false
				local w = win or j.win -- 名单是开火后补拍的: 扫到的时候窗口可能已经关了, 按补拍那一刻的窗口算
				while true do
					local ok, k, v = pcall(next, gc, j.k)
					if not ok or k == nil then done = true; break end -- 走完了 (或这份名单出了错)
					j.k = k
					c += 1
					local o = type(v) == "table" and v or (type(k) == "table" and k or nil)
					if o and not ownTbl[o] then
						local frz = table.isfrozen and table.isfrozen(o)
						if not frz then
							if j.own and same(rawget(o, "radials"), j.own) then j.pin[#j.pin + 1] = o end
							if (F.wmissile or F.wammo or F.wbomb) and not cand[o] and shapeN < SHAPE_MAX then
								local key, cap, name = shapeCheck(o)
								if key then
									local x = rawget(o, key)
									local ow = ownHit(name)
									local r = { key = key, cap = cap, name = name, own = ow, last = x, max = x, target = cap and rawget(o, cap) or x, sw = nil, pinned = false, hits = 0, fails = 0, strikes = 0, bad = false, drop = nil, verb = nil }
									cand[o] = r
									shapeN += 1 -- 扫描过程中同步计数, 让 SHAPE_MAX 真正限制本轮新增候选
									if w and ((cap and x < r.target and r.target - x <= SHAPE_DROP) or (ow and not cap)) then -- 开火那一刻才建的表: 建出来就比 most 少 (自己的武器名、没有 most 的也认) → 算掉了一次
										r.hits, r.drop, r.verb = 1, cap and (r.target - x) or nil, w.verb
										local psw = nameSw(name) or w.sw -- 148: 钉在名字认出来的开关上
										if psw and F[psw] then r.pinned, r.sw = true, psw; shapePinEver += 1 end
									end
								end
							end
						end
					end
					if c >= step or (c % 64 == 0 and os.clock() - t0 > SHAPE_BUDGET) then break end
				end
				if done then
					table.clear(pinned)
					for _, o in ipairs(j.pin) do pinned[#pinned + 1] = o end
					shapeJob = nil
				end
			end
			local n, cur = 0, 0
			for o, r in pairs(cand) do
				local v = rawget(o, r.key)
				if type(v) ~= "number" or v < 0 or v ~= math.floor(v) then -- 游戏把表换掉了 / 字段没了: 摘掉 (148: 形钉数每帧重数, 这里不用减)
					cand[o] = nil
				else
					n += 1
					if r.cap then local m = rawget(o, r.cap); if type(m) == "number" and m >= v and m <= 1e7 then r.target = m end end
					if v > r.max then r.max = v; if not r.cap then r.target = v end end
					if v ~= r.last then
						if v < r.last and win and r.last - v <= SHAPE_DROP then -- 掉在刚开过炮的窗口里: 认成我们的弹药
							r.hits += 1; r.drop, r.verb = r.last - v, win.verb
							local psw = nameSw(r.name) or win.sw -- 148: 钉在名字认出来的开关上 (20MM 钉 wammo), 窗口只是「确实掉过」的证据
							if not r.pinned and not r.bad and psw and F[psw] and r.hits >= ((r.cap or r.own) and 1 or 2) then r.pinned, r.sw = true, psw; shapePinEver += 1 end
							if r.pinned and not r.cap then r.target = r.max end
						elseif v < r.last and r.pinned then -- 钉住了还在窗口外往下掉: 自己挂的武器=弹药掉得晚(服务器回包晚于 0.4s 窗口), 不能当冷却条; 无名/别人的才当冷却条
							if r.own then
								r.drop, r.verb = r.last - v, "掉(own)" -- 保持钉住, 循环末尾拉回目标
							else
								r.strikes += 1
								if r.strikes >= 2 then r.bad = true end
								r.pinned = false
							end
						end
						r.last = v
					end
					if not r.pinned and not r.bad and (win or now - shotAt <= 30) then -- 148: 没在窗口里掉过的也补钉: 名字是自己挂的武器、又比目标少 (dump-6: 20MM 40 张里 2/3「掉过 0 次」, 导弹 1/2、火箭 6/14 没拉满)
						local psw = nameSw(r.name)
						if psw and F[psw] and v < r.target and r.target - v <= SHAPE_DROP then
							r.pinned, r.sw, r.late = true, psw, true
							if not r.cap then r.target = r.max end
							shapePinEver += 1
						end
					end
					if r.pinned and F[r.sw] and v < r.target then
						if pcall(rawset, o, r.key, r.target) then shapePull += 1; r.last, r.fails = r.target, 0
						else shapeFail += 1; r.fails += 1; if r.fails > 30 then r.pinned = false; r.bad = true end end
					end
					if r.pinned then cur += 1 end -- 这一轮处理完才数 (当帧钉住的也算)
				end
			end
			shapeN, shapePin = n, cur -- 148: 形钉 = 现在钉着几张 (弱键记录被回收不漏减), 累计钉过看 shapePinEver
		end
		hudWatch = function() -- 给界面上的 Count 标签挂「数字变了」的信号: 游戏改数字那一下也有调用栈, 顺着它再学一遍 (开火函数里摸不到弹药表时靠它)
				for key, c in pairs(uiItems) do
						if not uiWatched[c] then
								local ok, sig = pcall(c.GetPropertyChangedSignal, c, "Text")
								if ok and sig then
										local ok2 = pcall(sig.Connect, sig, function()
											if not (F.wmissile or F.wammo or F.wbomb) then return end
											local sw = KIND_SW[key:match("^([^:]+)") or ""]
											if sw and F[sw] then pcall(learnWalk, sw) end
										end)
										if ok2 then uiWatched[c] = true end
						end
					end
				end
		end
		local function scanRearmed() -- 148: getconnections 走不通时的第二条路: 按常量表找 Weapons 的 OnClientEvent 处理函数 (同时认识 rearmed 和开火动词的就是它; 只认识 rearmed 的别的函数不乱调)
			local getcon = getconstants or (debug and debug.getconstants)
			if not getcon then return nil, "没 getconnections / getconstants" end
			if not getgc then return nil, "没 getgc" end
			local ok, gc = pcall(getgc, true)
			if not ok or type(gc) ~= "table" then return nil, "getgc 不可用" end
			local hits, onlyR, rSample = {}, {}, nil -- onlyR: 只认 rearmed 的函数 (兜底); rSample: 它们认的别的常量样本
			local t0, n = os.clock(), 0
			for k, v in pairs(gc) do
				local f = type(v) == "function" and v or (type(k) == "function" and k or nil)
				if f then
					n += 1
					local ok2, cs = pcall(getcon, f)
					if ok2 and type(cs) == "table" then
						local hasR, hasW = false, false
						for _, c in pairs(cs) do
							if c == "rearmed" then hasR = true
							elseif c == "launch" or c == "burst" or c == "trigger" or c == "downed" then hasW = true end
						end
						if hasR and hasW then
							hits[#hits + 1] = f
							if #hits >= 3 then break end
						elseif hasR then
							onlyR[#onlyR + 1] = f -- 只认 rearmed、不认开火动词: 兜底用, 并记下它认的别的常量
							if #onlyR >= 3 and not rSample then
								local o = {}
								for _, c in pairs(cs) do if type(c) == "string" and #o < 6 then o[#o + 1] = c end end
								rSample = table.concat(o, "/")
							end
						end
					end
				end
				if n % 256 == 0 and os.clock() - t0 > 0.12 then break end -- 手机上别卡死: 最多扫 0.12 秒
			end
			if #hits == 0 then
				if #onlyR > 0 then return onlyR, nil, `兜底: 只认 rearmed 的 {#onlyR} 个 (别的常量 {tostring(rSample)})` end -- 判据放宽到「认 rearmed」: 先能用, 原因写进日志
				return nil, `没找到 rearmed 处理 (扫 {n} 个函数, 认得 rearmed 的 {#onlyR} 个)`
			end
			return hits
		end
		replayRearm = function() -- 把游戏自己的 "rearmed" 处理函数按 (me.UserId, true) 重放一遍: 服务器广播「谁补弹了」时, 客户端跑的就是它
			local pn = RS:FindFirstChild("PlaneNet")
			local w = pn and pn:FindFirstChild("Weapons")
			local uid = me and me.UserId
			if not (w and uid) then replayOff = true; replayWhy = "没有 PlaneNet.Weapons"; return false end
			local fns = {}
			if getconnections then
				local ok, cs = pcall(getconnections, w.OnClientEvent)
				if ok and type(cs) == "table" then
					for _, c in ipairs(cs) do
						local f = type(c) == "function" and c or (type(c) == "table" and (rawget(c, "Function") or rawget(c, "fn") or rawget(c, "func")) or nil)
						if type(f) == "function" then fns[#fns + 1] = f end
					end
				end
			end
			if #fns == 0 then -- 148: 没连接 / 连接里没函数: 按常量表找处理函数; 两条路都走不通就把原因写下来, 不能一声不吭关掉
				local found, why = scanRearmed()
				if not found then replayOff = true; replayWhy = why or "走不了"; return false end
				fns = found
			end
			local before = uiCounts(false)
			local lbefore = lineCounts()
			local sbefore = {}
			for o, r in pairs(cand) do if not r.pinned then sbefore[o] = rawget(o, r.key) end end
			local called = 0
			for _, f in ipairs(fns) do
				if pcall(f, "rearmed", uid, true) then called += 1 end
			end
			if called == 0 then replayOff = true; replayWhy = "处理函数全报错"; return false end
			replayN += 1
			delay(0.6, function()
				local rose = false
				for k, v in pairs(uiCounts(false)) do if (before[k] or 0) < v then rose = true end end
				for k, v in pairs(lineCounts()) do if (lbefore[k] or 0) < v then rose = true end end
				for o, v in pairs(sbefore) do
					local r = cand[o]
					if r and not r.pinned and (rawget(o, r.key) or 0) > v then rose = true end
				end
				if rose then
					if replayOK ~= true then toast("无限武器: 重放游戏的补弹处理生效了") end
					replayOK = true
				else
					replayOK = false
					if not replayOff then replayOff = true; toast("无限武器: 重放补弹没反应, 改问服务器 (看 weap 明细)") end -- 147: 试一次没反应就不再试 (原来试 4 次)
				end
			end)
			return true
		end
		-- 167 开火即补: 原来只在「界面数字掉下去 2 秒」之后才重放 / 问服务器, 开着机炮时根本追不上。
		--   现在开火当刻先自己把钉住的表拉回满; 一张表都还没认出来, 就立刻重放一次游戏自己的补弹处理 (1 秒最多一次)。
		local fireFixN = 0
		local function fireFix(sw)
			if not (sw and F[sw]) then return end
			local n = 0
			for i = 1, #pins do
				local r = pins[i]
				if r.sw == sw and not r.dead and not r.up then
					local cur = rawget(r.o, r.k)
					if type(cur) == "number" and cur < r.max and pcall(rawset, r.o, r.k, r.max) then n += 1 end
				end
			end
			if n > 0 then fireFixN += n end
		end
		local function pinShapeFor(sw) -- 开火那一刻先把这一类武器「有容量上限」的弹药表钉住 (哪怕现在还是满的): 之后一掉就拉回, 不依赖恰好抓到窗口里的减量
			if not (sw and F[sw]) then return end
			for o, r in pairs(cand) do
				if r.cap and not r.bad and not r.pinned and nameSw(r.name) == sw then r.pinned, r.sw = true, sw; shapePinEver += 1 end
			end
		end
		local function onCall(self, m, ...)
			if F.pguard and m == "FireServer" and (self.Name == "Crashed" or self.Name == "Crash") then return table.pack(true) end -- 撞地认毁: 拦下客户端上报的坠毁事件, 本地残骸/动画仍由游戏自己演
			if self.Name == "Design" then
				local ok, d = pcall(Http.JSONDecode, Http, (...))
				if ok and type(d) == "table" then
					local f = logFns.autoParams; if f then pcall(f, d) end -- 153: 每份设计发出去都自动记参数 + 跟上次的差
					if type(rawget(d, "radials")) == "table" then own = d; ownTbl[d] = true; dirty = true; table.clear(lineMap) end
				end
			elseif self.Name == "Weapons" and m == "FireServer" then
				local a = table.pack(...)
				local v = a[1]
				local verbText, verbKey, isShot = shotInfo(v)
				if F.pguard and DOWN_VERBS[verbKey] then return table.pack(true) end -- 撞地认毁: 自己的 downed/destroyed 不上报服务器
				local parts = {}
				for i = 2, math.min(a.n, 12) do parts[#parts + 1] = wArg(a[i]) end
				if a.n > 12 then parts[#parts + 1] = `…另有 {a.n - 12} 个参数` end
				if type(v) ~= "string" then parts[#parts + 1] = `verbType={type(v)}/{typeof(v)}` end
				wRec("发", verbText, table.concat(parts, " "))
				local sw = LEARN_SW[verbKey]
				if isShot then wShot(verbText, table.concat(parts, " ")) end -- 每次开火独立计时, 不受参数类型影响
				if sw and F[sw] then pcall(learnWalk, sw) end
				local ssw = sw or SHAPE_SW[verbKey]
				if isShot and ssw then pcall(pinShapeFor, ssw) end
				if isShot and ((ssw and F[ssw]) or F.wdiag) then shotWin = { till = os.clock() + SHAPE_WIN, sw = ssw, verb = verbKey }; shotAt = os.clock() end
				if ssw and F[ssw] then
					delay(0.03, function() pcall(fireFix, ssw) end)
					delay(0.35, function() pcall(fireFix, ssw) end)
				end
				if isShot and not shotVerb then -- 诊断开着: 这一炮之后再拍一张
					if snapA and not job then
						shotVerb = verbKey
						local g = diagGen
						delay(0.4, function()
							if g ~= diagGen then return end
							local ok, err = pcall(beginB, verbKey)
							if not ok then warn(`[Selfblox] 武器诊断: {tostring(err)}`) end
						end)
					elseif job and job.kind == "A" and not job.warned then
						job.warned = true
						toast("武器诊断: 还在扫描, 扫完再开一炮")
					end
				end
			elseif self.Name == "Rearm" then -- 游戏自己或补弹按钮调用: 参数记下来
				local a = table.pack(...)
				sideNote(`Rearm 调用: {m} {a.n} 个参数 {fmt(a[1], 0, 60)} {fmt(a[2], 0, 60)}`)
			elseif self.Name == "CargoRemote" then -- 游戏存飞行存档: 顺手记下 airborne
				local a, b, c = ...
				if a == "flight" then
					if b == "save" and type(c) == "table" and type(rawget(c, "state")) == "table" then air = rawget(rawget(c, "state"), "airborne")
					elseif b == "clear" or b == "resume" then air = nil end
				end
			end
		end
		local function hook() -- 记下自己发出去的 Design (起飞那一刻): 之后靠它认 GC 里同一份的表
				if hooked then return true end
				hooked = ncAdd("weap", { FireServer = true, InvokeServer = true }, onCall)
				return hooked
		end
		local function scan(fast) -- GC 里找跟自己同一份的设计表 (游戏真正在读的那张) + 把名单交给形状扫描分帧过 (142)。143: 只调一次 getgc, 设计表也放到分帧里认 (不再整遍同步遍历)
			if not (own and getgc) then return end
			local ok, gc = pcall(getgc, true)
			if not ok or type(gc) ~= "table" then return end
			shapeJob = { gc = gc, k = nil, own = rawget(own, "radials"), pin = {}, win = shotWin, fast = fast == true }
		end
		local function clearDamageMask(list)
			if type(list) ~= "table" then return end
			for _, part in pairs(list) do
				if type(part) == "table" and rawget(part, "lostMask") ~= nil and pcall(rawset, part, "lostMask", nil) then
					wr += 1
				end
			end
		end
		local WING_CUT_FIELDS = { "cutLeft", "cutRight" }
		local function restoreWingDamage(design)
			if type(design) ~= "table" then return end
			-- 自机设计里的挂载武器、机身舱段也有 lostMask; 不依赖无限武器开关。
			clearDamageMask(rawget(design, "radials"))
			local fuselage = rawget(design, "fuselage")
			clearDamageMask(type(fuselage) == "table" and rawget(fuselage, "sections") or nil)
			local wings = rawget(design, "wings")
			if type(wings) ~= "table" then return end
			for _, wing in pairs(wings) do
				if type(wing) == "table" then
					if rawget(wing, "lostMask") ~= nil and pcall(rawset, wing, "lostMask", nil) then wr += 1 end
					clearDamageMask(rawget(wing, "controls"))
					clearDamageMask(rawget(wing, "mounts"))
					for _, field in ipairs(WING_CUT_FIELDS) do
						if rawget(wing, field) ~= nil and rawget(wing, field) ~= 0 and pcall(rawset, wing, field, 0) then
							wr += 1
						end
					end
				end
			end
		end
		local function apply() -- 结构损伤只恢复本机发出的 own; pinned 只供武器候选识别, 绝不用于机体恢复
			-- own 来自本机 CargoRemote/PlaneNet 发出的 Design。pinned 的 radials 匹配只是挂载指纹,
			-- 敌机可以使用完全相同的 kind/size/uid; 因此禁止从 pinned 恢复 radials / fuselage / wings。
			if F.pguard and type(own) == "table" then restoreWingDamage(own) end
		end
		local function status()
				local d = not F.wdiag and "" or job and ` 诊断{job.kind} {job.ph == "collect" and "等 getgc" or job.i .. "/" .. (job.ph == "cheap" and (job.rawList and #job.rawList or 0) or job.ph == "scan" and #job.list or #job.list + #snapA.list)}` or snapA and " 诊断: 等开炮" or " 诊断: 等重拍"
				local u = next(uiItems) and ` 界面 {uiText()}` or ""
				local rp = replayN > 0 and ` 重放{replayN}{replayOK and "✓" or (replayOff and "×" or "?")}` or (replayOff and ` 重放×({replayWhy or "走不了"})` or "")
				return `设计={own and "已认" or "未认(起飞一次)"} 表{#pinned} 写{wr} 扫{scanN} 补{rearmN}{rearmOff and "×" or ""}{air == true and " 跳(空)" or ""} 学表{fireN} 事件开火{wShotTotal} 钉{#pins} 拉回{pinN}{pinFail > 0 and (" 写不进" .. pinFail) or ""}` .. ` 形{shapeN} 形钉{shapePin}/{shapePinEver} 形拉{shapePull}{shapeFail > 0 and (" 形写不进" .. shapeFail) or ""}` .. rp .. d .. u .. ` 往来{wSent}发{wGot}收`
		end
		local function rearmNow(manual) -- 144: 「补弹」这一步只有这一份: 调游戏自己的 PlaneNet.Rearm (0 个参数)。手动按钮和自动补弹共用 (原来是 autoRearm / rearm 两份一模一样的)
			local pn = RS:FindFirstChild("PlaneNet")
			local r = pn and pn:FindFirstChild("Rearm")
			if not r then if manual then toast("没有 PlaneNet.Rearm") end return false end
			rearmN += 1
			wRec("发", "Rearm", if manual then "手动" else "自动")
			spawn(function()
				local ok, res = pcall(function() return r:InvokeServer() end)
				rearmRes = ok and fmt(res, 0, 80) or tostring(res)
				wRec("收", "Rearm 返回", rearmRes)
				if manual then -- 手动按的: 报结果、催一次重扫; 不数进「服务器没给补」
					toast(`补弹 → {ok and fmt(res, 0, 200) or tostring(res)}`)
					dirty = true
					return
				end
				-- 147: {ok=false} 也是「没给补」(145 真机连着 22 次都是它; 原来只认 wanted=0, 于是每 5 秒问一次问个没完)。连着 3 次没给补就停, 不再重试
				if not ok or type(res) ~= "table" or res.ok == false or res.wanted == 0 then
					rearmDead += 1
					if rearmDead >= 3 then rearmOff = true; toast("无限武器: 服务器补弹 3 次都没给补, 不再问服务器 (关掉再开开关才重试)") end
				else
					rearmDead = 0
				end
			end)
			return true
		end
		local function tick(dt)
				local now = os.clock()
				pcall(wWire) -- 167: 武器往来 (服务器推送) —— 开关没开也要挂, 全录才收得到
				pcall(wFlush) -- 攒的往来行写进日志 (0.5 秒一批)
				if F.wdiag then stepDiag(now); pcall(shapeStep, now) end -- 诊断分帧跑: 每帧只扫几毫秒, 不卡游戏 (135 真机一开诊断就卡死); 形状扫描顺手一起走 (142)
				local want = F.wmissile or F.wammo or F.wbomb
				if not want then
						if F.pguard then -- 飞机不损坏独立维护自机设计表, 不依赖无限武器开关
							if (dirty or now - lastScan > 8) and now - lastScan > 2.5 then
								dirty, lastScan = false, now; scanN += 1
								local ok, err = pcall(scan)
								if not ok then warn(`[Selfblox] 飞机损坏恢复扫描: {tostring(err)}`) end
							end
							if not F.wdiag then pcall(shapeStep, now) end -- 诊断分支在本 tick 开头已经推进过一次
							apply()
						end
						if F.wdiag then acc += dt; if acc >= 0.5 then acc = 0; say("weap_status", status()) end end
						return
				end
				if (dirty or now - lastScan > 8) and now - lastScan > 2.5 then
						dirty, lastScan = false, now; scanN += 1
						local ok, err = pcall(scan)
						if not ok then warn(`[Selfblox] 武器扫描: {tostring(err)}`) end
				end
				if shotWin and not F.wdiag and now - postAt > 4 and now - lastScan > 1 then -- 143: 刚开过炮: 弹药表可能是开火那一刻才建的 (141 真机 dump-4: 三张都在开火之后才出现在 GC 里), 补拍一份新名单赶在窗口里扫 (4 秒最多一次)
					postAt, lastScan = now, now; scanN += 1
					local ok, err = pcall(scan, true)
					if not ok then warn(`[Selfblox] 武器扫描: {tostring(err)}`) end
				end
				pcall(shapeStep, now) -- 142: 形状候选: 分帧扫 / 比对 / 拉回 (143: 设计表也在这步认, 所以排在 apply 前面)
				apply()
				pcall(pinStores)
				if shapeN == 0 and now - shotAt > 1 and now - shotAt < 3 then dirty = true end -- 142: 开了炮手上还没有形状候选: 弹药表多半是开火那一刻才建的, 催一次重扫
				acc += dt
				if acc >= 0.5 then
						acc = 0
						pcall(learnSweep, now)
						pcall(hudWatch)
						-- 界面当裁判: 开关开着的武器, 界面数字低于见过的最大值、连着 2 秒没回来 → 重放游戏自己的 "rearmed" 处理 (6 秒一次)
						local short = false
						for k, v in pairs(uiCounts(true)) do
								local sw = KIND_SW[k:match("^([^:]+)") or ""]
								if sw and F[sw] and uiMax[k] and v < uiMax[k] then short = true end
						end
						for k, v in pairs(lineCounts()) do -- 143: PlaneFlightHud/Weapons 那一行里的数字
								local sw = lineSwitch(k:match("^(.-)#") or "")
								if sw and F[sw] and v < lineMax[k] then short = true end
						end
						for o, r in pairs(cand) do -- 143: 形状候选里掉过、现在还低于见过的最大值、又没钉住的 (148: 判成冷却条 / 计时器的不算)
								local sw = r.sw or (r.verb and (LEARN_SW[r.verb] or SHAPE_SW[r.verb]))
								if sw and F[sw] and not r.pinned and not r.bad then
									local v = rawget(o, r.key)
									if type(v) == "number" and r.max and v < r.max then short = true; break end
								end
						end
						shortSince = short and (shortSince or now) or nil
						local replayDue = shortSince and now - shortSince > 2 and now - replayAt > 6 and not replayOff
						if replayDue then replayAt = now; pcall(replayRearm) end
						-- 147: 一次只走一条路, 都有上限 —— 数字掉了 2 秒没回来: 先重放一次游戏自己的 "rearmed" 处理; 重放走不了 / 没反应 (0.6 秒后才知道) 才问服务器, 5 秒一次, 连着 3 次没给补就停。什么都不掉就不问 (145 真机: 开关开着什么也没打, 2 分半里问了 22 次, 每次都是 {ok=false})
						if not short then rearmTries = 0 end -- 数字回来了: 下一回掉了重新数
						local replaySettled = (replayOff or replayOK == false) and now - replayAt > 1
						-- 148: 游戏说在空中就别问 (145 真机在天 22 次 + dump-6 那趟 3 次, 25 次全 {ok=false}, 白烧 3 次额度还锁死); 落地 / 没存档才问
						if not replayDue and replaySettled and not F.wdiag and short and not rearmOff and rearmTries < 6 and now - rearmAt >= 5 then
							if air == true then rearmSkip = true
							else rearmAt = now; rearmTries += 1; if rearmTries >= 6 then rearmOff = true; toast("无限武器: 弹药掉了问服务器 6 次还没回来, 不再问 (关掉再开开关才重试)") end; rearmNow(false) end
						end
						say("weap_status", status())
				end
		end
		-- ── 武器诊断: 弹药数存在哪张表里, 日志答不了。133 真机: 三个开关全开, 丢了 2 颗炸弹 14 发火箭, 写 0, 钉住的设计表上没出现 lostMask。
		--    做法: 开「武器诊断」拍一张快照 A, 自己开一炮 0.4 秒后拍 B, 把变了的表 (新增 / 消失 / 布尔 / 字符串 / 整数; 带武器字样的表连小数也列) 写进探针输出。
		--    135 真机: 一开诊断就卡死 —— 开关里一口气 getgc 再把 GC 里每张表都算一遍指纹。136 起分帧: 开关只登记, getgc 放到下一帧; 指纹每帧最多 256 张 / 5 毫秒;
		--    两次 getgc 至少隔 2 秒 (空表就 true / false 轮着再试, 连着 4 次空表就放弃); 一张表最多走 3000 条, 子表最多 80 条; 扫完之前开火不算数。
		local WORDS = { lostMask = true, radials = true, ammo = true, rounds = true, magazine = true, clip = true, shots = true, heat = true, overheat = true, missiles = true, bombs = true, rockets = true, guns = true, bomb = true, missile = true, gun = true, rocket = true, spent = true, used = true, charges = true, stores = true, armament = true, weapons = true, mounts = true, pods = true, flares = true, chaff = true, trigger = true, count = true, left = true, remaining = true } -- 带这些字样的表算「像武器状态」
		local LIM = 120 -- 一张表最多摊开这么多条; 超过只记条数和校验和
		local STEP, SUBMAX = 3000, 80 -- 一张表最多走这么多条 (子表也算) / 子表最多走这么多条: 135 真机一开诊断就卡死, 多半是大表套大表走了几百万条
		local SNAP_MAX = 150000 -- 一次最多收这么多张表 (GC 再大也不把内存吃光)
		local PER_TICK, BUDGET = 256, 0.005 -- 每帧最多扫这么多张表 / 这么多秒, 到点下一帧接着扫
		local function words() -- 通用武器字样 + 这架飞机的武器名 + 挂点号 ("3:1" = 第 3 个径向的第 1 个挂点); 返回 (精确字样表, 自己的武器名列表)
			local w, mine, rs = {}, {}, rawget(own or {}, "radials")
			for k in pairs(WORDS) do w[k] = true end
			if type(rs) == "table" then
				for i, r in ipairs(rs) do
					if type(r) == "table" then
						for _, k in ipairs({ "kind", "size" }) do local x = rawget(r, k); if type(x) == "string" then w[x] = true; if not table.find(mine, x) then mine[#mine + 1] = x end end end
						local uid = tonumber(rawget(r, "uid"))
						for j = 1, tonumber(rawget(r, "symmetry")) or 1 do w[`{i}:{j}`] = true; if uid then w[`{uid}:{j}`] = true end end
					end
				end
			end
			return w, mine
		end
		local function sig(t, wd, mine) -- 一张表的指纹: "路径\2值" 用 \1 连起来 (层与层之间 \3); 带武器字样前面加 !; 超过 LIM 条只记 "#条数:校验和"
			local parts, n, h, hot, left = {}, 0, 0, false, STEP
			local function walk(x, pre, d, cap)
				for k, v in next, x do
					n += 1
					left -= 1
					cap -= 1
					local ks = type(k) == "string"
					if ks and not hot then -- 键名带武器字样 (ammo=200 这种全数字的表也认)
						if wd[k] then hot = true else for _, w in ipairs(mine) do if k:find(w, 1, true) then hot = true; break end end end
					end
					local tv = type(v)
					if n <= LIM then -- 前 LIM 条: 路径和值都拼出来
						local p = pre .. (ks and k or tostring(k)) -- 布尔 / 表 / userdata 键都拼得起来 (拼不了这张表的指纹就整个失败)
						if tv == "number" or tv == "boolean" then
							local s = tostring(v)
							h = (h * 31 + #s + s:byte(1) + s:byte(math.ceil(#s / 2)) + s:byte(-1)) % 1000003
							parts[#parts + 1] = p .. "\2" .. s
						elseif tv == "string" then
							if wd[v] then hot = true end
							h = (h * 31 + #v) % 1000003
							parts[#parts + 1] = p .. "\2" .. v:gsub("%c", "?")
						elseif tv == "table" then
							if d > 0 and left > 0 and cap > 0 then walk(v, p .. "\3", d - 1, SUBMAX) end
						else
							h = (h * 31 + 7) % 1000003
							parts[#parts + 1] = p .. "\2" .. typeof(v) .. ":" .. tostring(v):sub(1, 24)
						end
					else -- 后面的只喂校验和, 不拼字符串 (大表拼字符串会把手机拖死)
						if tv == "number" then
							local q = v % 1000003
							if q ~= q then q = 0 end -- nan / inf
							h = (h * 31 + q) % 1000003
						elseif tv == "boolean" then h = (h * 31 + (v and 3 or 1)) % 1000003
						elseif tv == "string" then h = (h * 31 + #v) % 1000003
						elseif tv == "table" then
							h = (h * 31 + 5) % 1000003
							if d > 0 and left > 0 and cap > 0 then walk(v, pre, d - 1, SUBMAX) end
						else h = (h * 31 + 7) % 1000003 end
					end
					if left <= 0 or cap <= 0 then break end
				end
			end
			walk(t, "", 3, STEP)
			return (hot and "!" or "") .. (n > LIM and "#" .. n .. ":" .. math.floor(h) or table.concat(parts, "\1"))
		end
		local gcAt = -1e9 -- 上一次调 getgc 的时刻: 任意两次至少隔 2 秒 (135 真机每 2 秒连调 3 次, 游戏一直卡)
		local function newJob(kind, verb) -- 一张快照分三步: collect (调一次 getgc, 收下表名单) → scan (分帧算指纹) → diff (只有 B: 分帧跟 A 比)
			local wd, mine = words()
			local j = { kind = kind, ph = "collect", verb = verb, list = nil, i = 1, j = 1, v = {}, n = 0, hot = 0, fail = 0, err = nil, raw = 0, tries = 0, got = false, bad = false, why = nil, t0 = gcAt, wd = wd, mine = mine, rows = {}, quiet = 0, newN = 0, goneN = 0, ex = {}, fp = {}, rawList = nil, all = kind == "B" and {} or nil }
			ownTbl[j], ownTbl[j.v], ownTbl[j.rows], ownTbl[j.ex], ownTbl[j.fp], ownTbl[wd], ownTbl[mine] = true, true, true, true, true, true -- 自己家的表: 不进快照, 也不出现在差里
			if j.all then ownTbl[j.all] = true end
			return j
		end
		local function hotIn(A, o) local s = rawget(A.v, o); return s ~= nil and s:sub(1, 1) == "!" end -- A 快照里这张表带武器字样
		local function cheap(o, d, st) -- 便宜指纹: 最多走 256 条、3 层, 键名 / 值搅成一个数 (不拼字符串, 跟遍历顺序无关); 走不完返回 nil (键多的表遍历顺序一变就说不清)
				d = d or 0 -- 顶层是 nil: 拿 nil 跟 3 比会炸
				st = st or { n = 0, h = 0 }
				for k, v in pairs(o) do
						st.n += 1
						if st.n > 256 then return nil end
						local tk, tv = type(k), type(v)
						local a = tk == "number" and k or (tk == "string" and (#k * 131 + (k:byte(1) or 0) + (k:byte(-1) or 0) * 7) or 0)
						local b = 0
						if tv == "number" then b = v
						elseif tv == "string" then b = #v * 131 + (v:byte(1) or 0) + (v:byte(-1) or 0) * 7
						elseif tv == "boolean" then b = v and 1 or 2
						elseif tv == "table" and d < 3 then
								if cheap(v, d + 1, st) == nil then return nil end -- 子表的条目直接搅进同一个累加器
						end
						st.h = (st.h + (a % 1000003) * 1000003 + (b % 1000003)) % 2147483647
				end
				return st.h
		end
		local function collect(j) -- 调一次 getgc, 把表名单收进数组 (数组 / 带洞 / 集合三种形状都收); 空表 = false
				-- A: 全收, 指纹阶段顺手记下每张表的便宜指纹。B (139 真机扫到 60945/150000 没扫完): 先全收, 再分帧过一遍便宜指纹, 只留下「便宜指纹跟 A 不一样 / A 之后新出现 /
				-- 指纹说不清又带武器字样」的表, 几十张就扫完。
				gcAt = os.clock()
				local ok, g = pcall(getgc, j.tries % 2 == 0) -- true / false 轮着试: 执行器对参数约定不统一
				j.tries += 1
				if not ok or type(g) ~= "table" then
						if not ok then j.bad = true end
						j.why = j.why or tostring(g)
						return false
				end
				j.got = true
				local list, n, A = {}, 0, j.kind == "B" and snapA or nil
				for k, v in pairs(g) do
						local o = type(v) == "table" and v or (type(k) == "table" and k or nil)
						if o then
								n += 1
								if #list < SNAP_MAX then list[#list + 1] = o end
								if A then j.all[o] = true end -- 这次 getgc 里出现过的表 (B 只查一部分, 「消失」要靠它)
						end
				end
				j.raw = n
				if n == 0 then return false end
				if A then j.rawList, j.list = list, {} else j.list = list end
				ownTbl[list] = true
				if not shapeJob then shapeJob = { gc = list, k = nil, own = own and rawget(own, "radials") or nil, pin = {}, win = nil, fast = false } end -- 142: 顺手让形状扫描也过一遍这份名单
				if A then ownTbl[j.list] = true end
				return true
		end
		local function attrSnap() -- 自己飞机每个部件的属性 (弹药也可能挂在部件上); 返回 (路径.属性 = 值, 条数)
			local m, n = {}, 0
			ownTbl[m] = true
			for _, p in ipairs(planes or {}) do
				if p.mine and typeof(p.model) == "Instance" then
					for _, d in ipairs(p.model:GetDescendants()) do
						local ok, at = pcall(d.GetAttributes, d)
						if ok and next(at) ~= nil then
							local path = d:GetFullName()
							for k, v in pairs(at) do m[path .. "." .. k] = tostring(v); n += 1 end
						end
					end
				end
			end
			return m, n
		end
		local function unsig(s) -- 指纹 → { 路径 = 值 }; 大表返回 nil
			if s:sub(1, 1) == "#" or s:sub(2, 2) == "#" then return nil end -- 大表: "#条数:校验和" (前面可能还有一个 !)
			local m = {}
			for e in s:gmatch("[^\1]+") do
				local p, v = e:match("^(.-)\2(.*)$")
				if p then m[p:sub(1, 1) == "!" and p:sub(2) or p] = v end -- 最前面那个 ! 是「带武器字样」标记, 粘在第一条路径上, 去掉
			end
			return m
		end
		local function show(v) return v == nil and "∅" or (#v > 48 and v:sub(1, 48) .. "…" or v) end
		local function rowOf(A, B, t, rows) -- 一张变了的表 → 记一行; 返回 true = 只是不带武器字样的小数 / 遍历顺序变了, 不列
			local a, s = A.v[t], B.v[t]
			local da, db = unsig(a), unsig(s)
			local hot = s:sub(1, 1) == "!"
			local sc, det = hot and 50 or 0, {}
			if da and db then
				local diff = false
				for p, x in pairs(da) do if db[p] ~= x then diff = true end end
				for p in pairs(db) do if da[p] == nil then diff = true end end
				if not diff then return true end -- 只是遍历顺序变了 (加键会触发重排), 内容没变
				for p, x in pairs(da) do
					local y = db[p]
					if y == nil then sc += 10; det[#det + 1] = `{(p:gsub("\3", "."))}: {show(x)} → ∅`
					elseif y ~= x then
						local both = tonumber(x) and tonumber(y)
						local k = both and ((x:match("^-?%d+$") and y:match("^-?%d+$")) and "整数" or "小数") or "改"
						if k ~= "小数" or hot then
							sc += k == "整数" and 3 or 10
							det[#det + 1] = `{(p:gsub("\3", "."))}: {show(x)} → {show(y)}`
						end
					end
				end
				for p, y in pairs(db) do if da[p] == nil then sc += 10; det[#det + 1] = `{(p:gsub("\3", "."))}: ∅ → {show(y)}` end end
			else
				sc += 1; det[1] = `大表 {show(a)} → {show(s)}`
			end
			if sc == 0 then return true end
			rows[#rows + 1] = { sc = sc, hot = hot, det = det }
			return false
		end
		local hotA = {}; ownTbl[hotA] = true -- A 快照里带武器字样的表 (短的在前, 最多 25 条)
		local function hotLine(s) return "  热 " .. s:sub(2, 280):gsub("[\1\3]", " "):gsub("\2", "=") end
		armExpiry = function() -- 2 分钟没开火: 快照丢掉, 开关弹回关
			delay(120, function()
				if snapA and not job and os.clock() - snapAt > 119 then
					snapA, attrA, shotVerb = nil, nil, nil
					F.wdiag = false
					if W.wdiag then W.wdiag(false, true) end
					toast("武器诊断: 2 分钟没开火, 快照已丢")
				end
			end)
		end
		local function finishA(j) -- A 扫完: 存下快照, 先列带武器字样的表, 等开火
			job = nil
			snapA, shotVerb, snapAt = j, nil, os.clock()
			local nAttr
			attrA, nAttr = attrSnap()
			table.clear(hotA)
			for _, s in pairs(j.v) do if s:sub(1, 1) == "!" then hotA[#hotA + 1] = s end end
			table.sort(hotA, function(x, y) return #x < #y end)
			table.clear(notes)
			note(`诊断 A: GC 表 {j.n} 张 (getgc 给 {j.raw} 个, 试 {j.tries} 次; 指纹失败 {j.fail} 个{j.err and (": " .. j.err) or ""}), 带武器字样 {#hotA} 张; 飞机属性 {nAttr} 条。还没开火: 先列带武器字样的表 (短的在前, 前 25 张)`)
			for i = 1, math.min(#hotA, 25) do note(hotLine(hotA[i])) end
			for _, x in ipairs(shapeRows()) do note(x) end -- 142: 形状表开火前长什么样
			toast(`武器诊断: 拍到 {j.n} 张表 — 开一炮 (炸弹 / 火箭 / 导弹 / 机炮), 再点 写报告`)
			armExpiry()
		end
		local function finishB(j) -- B 扫完 + 比完: 出报告, 开关弹回关
			local A, aA = snapA, attrA or {}
			job, snapA, attrA, shotVerb = nil, nil, nil, nil
			local rows = j.rows
			table.sort(rows, function(x, y) return x.sc > y.sc end)
			local out = {}
			out[1] = `诊断 A: GC 表 {A.n} 张 (getgc 给 {A.raw} 个; 指纹失败 {A.fail} 个), 带武器字样 {A.hot} 张`
				out[2] = `诊断 B: 开火 {j.verb} 后变了 {#rows + j.quiet} 张表 (只查了便宜指纹变了 / 新出现 / 指纹说不清又带武器字样的 {j.n} 张; 按可疑程度列前 30; 另有 {j.quiet} 张只是不带武器字样的小数在变, 没列); 新增 {j.newN} 张, 消失 {j.goneN} 张`
			for i = 1, math.min(#rows, 30) do
				local r = rows[i]
				out[#out + 1] = ` 变[{i}] {r.hot and "带武器字样 " or ""}分{r.sc}`
				for k = 1, math.min(#r.det, 6) do out[#out + 1] = "    " .. r.det[k] end
				if #r.det > 6 then out[#out + 1] = `    …另 {#r.det - 6} 条` end
			end
			for _, x in ipairs(j.ex) do out[#out + 1] = x end
			local AB, na = attrSnap(), 0
			for k, v in pairs(AB) do if aA[k] ~= v then na += 1; if na <= 12 then out[#out + 1] = ` 属性 {k}: {show(aA[k])} → {show(v)}` end end end
			for k, v in pairs(aA) do if AB[k] == nil then na += 1; if na <= 12 then out[#out + 1] = ` 属性 {k}: {show(v)} → ∅` end end end
			out[#out + 1] = `飞机属性变了 {na} 条`
			out[#out + 1] = `── A 快照里带武器字样的表 ({#hotA} 张, 短的在前, 前 25 张) ──`
			for i = 1, math.min(#hotA, 25) do out[#out + 1] = hotLine(hotA[i]) end
			for _, x in ipairs(shapeRows()) do out[#out + 1] = x end -- 142: 形状表开火后长什么样 (跟 A 那份对一下)
			table.clear(notes)
			for i = 1, math.min(#out, 320) do note(out[i]) end
			F.wdiag = false
			if W.wdiag then W.wdiag(false, true) end
			toast(`武器诊断: 开火 {j.verb} 前后变了 {#rows + j.quiet} 张表 → 点 写报告 看 weap`)
		end
		beginA = function() job = newJob("A"); diagTry = os.clock() end -- 只登记: getgc 放到下一帧的 tick 里调, 不卡开关
		beginB = function(verb) if snapA and not job then job = newJob("B", verb) end end
		stepDiag = function(now) -- 诊断状态机: 每帧走一步
			local j = job
			if j and j.kind == "B" and not snapA then job = nil; return end -- 快照 A 没了 (开关重开 / 过期): 这一张不算
			if not j then
				if not snapA and now - diagTry > 2 then beginA() end -- 开着但没拍到 (空表 / 第二张没拍到): 隔 2 秒重拍 A
				return
			end
			if j.ph == "collect" then
				if now - j.t0 < 2 then return end -- getgc 很贵: 两次至少隔 2 秒 (135 真机: 每 2 秒连调 3 次, 游戏一直卡)
				if collect(j) then
					j.ph, j.t0, j.i = j.kind == "B" and "cheap" or "scan", os.clock(), 1
				elseif j.bad or j.tries >= 4 then
					job = nil
					if j.kind == "A" then -- getgc 不可用 / 连着 4 次空表: 别重试了, 开关弹回关
						warn(`[Selfblox] 武器诊断: {j.bad and (j.why or "getgc 不可用") or "getgc 连续 4 次给空表"}`)
						F.wdiag = false
						if W.wdiag then W.wdiag(false, true) end
						toast(j.bad and "武器诊断: getgc 不可用 (看日志)" or "武器诊断: getgc 连着 4 次给空表, 放弃")
					else -- 第二张没拍到: 这次不算, 2 秒后重拍 A, 开关留着
						table.clear(notes)
						note(`诊断: 开火 {j.verb} 后第二张没拍到 (getgc 试 {j.tries} 次{j.why and (", " .. j.why) or ""}); 这次不算, 2 秒后重拍, 再开一炮`)
						toast("武器诊断: 第二张没拍到, 2 秒后重拍, 再开一炮")
						snapA, attrA, shotVerb = nil, nil, nil
						diagTry = now
					end
				else
					j.t0 = now -- 空表: 2 秒后换个参数再试
				end
				return
			end
			local t0, c = os.clock(), 0
			local function spent() c += 1; return c >= PER_TICK or (c % 16 == 0 and os.clock() - t0 > BUDGET) end
				if j.ph == "cheap" then -- B: 分帧过一遍便宜指纹 (一帧最多 4000 张 / 8 毫秒), 只留下可能变了的表
						local raw, A, i, c2 = j.rawList or j.list or {}, snapA, j.i, 0
						while i <= #raw do
								local o = raw[i]
								i += 1
								if not ownTbl[o] then
										local ok, c = pcall(cheap, o)
										if not ok then c = nil end
										local a = A and A.fp[o]
										if (c ~= nil and a ~= nil and c ~= a) or (a == nil and c ~= nil) or (c == nil and A and hotIn(A, o)) then j.list[#j.list + 1] = o end
								end
									c2 += 1
									if c2 >= 4000 or (c2 % 64 == 0 and os.clock() - t0 > 0.008) then break end
						end
						j.i = i
						if i > #raw then j.ph, j.i = "scan", 1 end
						return
				end
				if j.ph == "scan" then -- 分帧算指纹
				local list, v, wd, mine, i = j.list, j.v, j.wd, j.mine, j.i
				while i <= #list do
					local o = list[i]
					i += 1
					if not ownTbl[o] and not v[o] then
						local ok, s = pcall(sig, o, wd, mine)
						if ok then
							v[o] = s
							j.n += 1
							if s:sub(1, 1) == "!" then j.hot += 1 end
						else
							j.fail += 1
							if not j.err then j.err = tostring(s) end
						end
						if j.kind == "A" then -- 便宜指纹顺手记下 (B 靠它挑表)
							local ok2, c = pcall(cheap, o)
							if ok2 then j.fp[o] = c end
						end
					end
					if spent() then break end
				end
				j.i = i
				if i > #list then
					if j.kind == "A" then finishA(j) else j.ph, j.i = "diff", 1 end -- 比对从头走 (游标 i 扫完已经在末尾了)
				end
				return
			end
			-- diff: B 跟 A 逐张比 (先 B 的名单, 再 A 里消失的表)
			local A, i = snapA, j.i
			while i <= #j.list do
				local o = j.list[i]
				i += 1
				local s = j.v[o]
				if A.v[o] then
					if s and A.v[o] ~= s and rowOf(A, j, o, j.rows) then j.quiet += 1 end
				elseif s then
					j.newN += 1 -- 新出现的表: 太多, 只记数; 带武器字样的留几条样本
					if s:sub(1, 1) == "!" and #j.ex < 8 then j.ex[#j.ex + 1] = `新增 {hotLine(s)}` end
				end
				if spent() then break end
			end
			j.i = i
			if i > #j.list then
				local al, k, k2 = A.list, j.j, 0
				while k <= #al do
					local o = al[k]
					k += 1
								if A.v[o] and not j.all[o] then
										j.goneN += 1 -- A 里有、这次 getgc 里没了的表
						if A.v[o]:sub(1, 1) == "!" and #j.ex < 16 then j.ex[#j.ex + 1] = `消失 {hotLine(A.v[o])}` end
					end
									k2 += 1
									if k2 >= 20000 then break end
				end
				j.j = k
				if k > #al then finishB(j) end
			end
		end

		local function sync() -- 三个都开 = 总开关亮
			local all = F.wmissile and F.wammo and F.wbomb
			if F.wall ~= all then F.wall = all; if W.wall then W.wall(all, true) end end
		end
		local function onSub(v) -- 分开关: 钩子装上 (记自己发出去的 Design), 再让总开关跟着亮/灭
			if v and not hook() then toast("执行器没有 hookmetamethod"); return false end
				if v then pcall(hudWatch) end -- 界面上的弹药数字: 挂上信号, 数字变了也学一次
			rearmDead, rearmOff, rearmTries, rearmSkip = 0, false, 0, false -- 147: 开关动一下: 重新允许问服务器
			dirty = true
			sync()
			return true
		end
		local function onAll(v) -- 总开关: 三个一起翻
			if not onSub(v) then return false end
			for _, k in ipairs(SUB) do F[k] = v; if W[k] then W[k](v, true) end end
			sync()
			return true
		end
		-- 167: 三个分开关摆出来 (一行三格), 总开关不再占控件 —— 原来只有一个「无限武器」, 想单开一种都没有入口
		feature{ group = "武器", layout = "triple", key = "wmissile", label = "导弹", set = onSub }
		feature{ group = "武器", layout = "triple", key = "wammo", label = "机炮", set = onSub }
		feature{ group = "武器", layout = "triple", key = "wbomb", label = "炸弹", set = onSub }
		feature{ group = "武器",  hidden = true, key = "wall", label = "无限武器", set = onAll }
		-- 「武器诊断」和「探针」是录制件: 控件在志页, 函数留在这里
		logFns.setWdiag = function(v)
			diagGen += 1
			if not v then snapA, attrA, shotVerb, job = nil, nil, nil, nil; return true end
			if not getgc then toast("执行器没有 getgc"); return false end
			beginA() -- 只登记: getgc 放到下一帧的 tick 里调, 不卡开关
			toast("武器诊断: 开始扫描 GC (分帧扫, 不卡)…")
			return true
		end
		feature{ group = "武器",  kind = "btn", w = 0.5, label = "补弹", fn = function() rearmNow(true) end } -- 146: 按一下只问一次服务器 (144 并进来的「先重放再问服务器」是同一个补弹跑两遍)
		feature{ group = "武器",  kind = "text", key = "weap_status", label = "开关开着才补; 武器事件随普通录制写入", init = function() hook(); pcall(wWire); pcall(wFlush) end, off = function() ncDel("weap") end } -- 157 查实: 这行是活状态 (武器诊断每半秒刷), 不能删
		feature{ kind = "dump", key = "weap", dump = function(forLog)
			local L = { `-- 武器: 导弹={tostring(F.wmissile)} 机炮={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} {status()} 自动补弹上次返回={rearmRes}` }
				L[#L + 1] = `-- 武器往来: 记到 {wCount} 种 (发 {wSent} / 收 {wGot}), 服务器推送连接={wConn and "已挂" or "没挂 (PlaneNet.Weapons 还没出现)"}, 日志={if (F.rec or F.logdetail) then "开" else "关 (只留在这里)"}, 开火即补={fireFixN} 次`
				L[#L + 1] = `-- 武器使用时刻: 累计 {wShotTotal} 次, 保留最近 {#wShots} 次`
				if forLog then -- 逐条开火/往来已由 wFlush 写入「武器往来」事件流, 自动日志不重复; 写报告仍给全量
					if #wShots > 0 or #wTrail > 0 then L[#L + 1] = `  (自动日志不重复列逐条开火/往来: 见事件流; 全量用「写报告」)` end
				else
					for i = math.max(1, #wShots - 39), #wShots do local r = wShots[i]; L[#L + 1] = `  开火#{i + wShotTotal - #wShots} {r.at} {r.verb} {r.body}` end
				end
				for _, x in ipairs(notes) do L[#L + 1] = "  探针 " .. x .. ((noteN[x] or 1) > 1 and ` ×{noteN[x]}` or "") end -- 147: 探针数到几张一样的表就 ×N
				for _, x in ipairs(side) do L[#L + 1] = `  钩子 {x} ×{sideN[x]} (累计, 末次 {sideT[x]})` end -- 147: 累计几次 + 末次时刻, 不再每行一条「(第 N 次)」
				if not forLog then for i = math.max(1, #wTrail - 30), #wTrail do local r = wTrail[i]; L[#L + 1] = `  往来 {r.at} {r.dir} {r.verb} {r.body}{(r.n > 1 and " ×" .. r.n or "")}` end end
				for i, r in ipairs(pins) do
						if not r.dead then L[#L + 1] = `  钉[{#pins - i + 1}] {r.sw} {r.path} = {tostring(r.last)} (最大 {r.max}, 掉过 {r.hits} 次{r.up and ", 上值" or ""}{r.noisy and ", 自己会变" or ""})` end
				end
				for _, x in ipairs(shapeRows()) do L[#L + 1] = "  " .. x end
				if uiLine then -- 143: 界面上那一行弹药数 + 每个数字归哪个开关
					local ok, s = pcall(function() return uiLine.Text end)
					local lc, ks, p = lineCounts(), {}, {}
					for k in pairs(lc) do ks[#ks + 1] = k end
					table.sort(ks)
					for _, k in ipairs(ks) do p[#p + 1] = `{k}={lc[k]}/{lineMax[k]}({tostring(lineSwitch(k:match("^(.-)#") or ""))})` end
					L[#L + 1] = `  界面行: {tostring(ok and s or "?")}`
					L[#L + 1] = `  界面行数字: {table.concat(p, " ")}`
				end
				if learnN > 0 and #pins == 0 then L[#L + 1] = `  学: 手上有 {learnN} 个整数记录, 还没有认准的弹药计数 (开一炮看看)` end
				return L
		end }
		feature{ kind = "tick", tick = tick }
		weapStatus = function() -- 飞机页状态行追加: 开关都没开也没扫过就什么都不加
			if not (F.wmissile or F.wammo or F.wbomb or scanN > 0) then return "" end
			return ` 武器: 导弹={tostring(F.wmissile)} 子弹={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} {status()}`
		end
	return weapStatus
end -- ═════════ 武 完 ═════════
local function installPlaneProbes(P) -- 飞机诊断探针：显式依赖；Fuel/crash 探针按原实现透明记录并放行
	local RS, ncAdd, feature, planes, liveT, get3 = P.RS, P.ncAdd, P.feature, P.planes, P.liveT, P.get3
	feature{ kind = "dump", key = "fuelp", dump = (function()
		local state = { installed = false, calls = {}, error = nil }
		local names = { "capacity", "contents", "holds", "litres", "mixtureOf", "mixtureText", "systems", "usable" }
		local function brief(v, depth)
			local tv = type(v)
			depth = depth or 0
			if tv == "table" then
				local out, n = {}, 0
				for k, x in next, v do
					n += 1
					if n > 8 then out[#out + 1] = "…"; break end
					local item, xt = tostring(k) .. ":" .. typeof(x), type(x)
					if xt == "number" then item ..= "=" .. string.format("%.4g", x)
					elseif xt == "string" then item ..= "=\"" .. x:gsub("[%c]", " "):sub(1, 48) .. "\""
					elseif xt == "boolean" then item ..= "=" .. tostring(x)
					elseif xt == "table" and depth < 1 then item ..= "=" .. brief(x, depth + 1)
					end
					out[#out + 1] = item
				end
				table.sort(out)
				return "table{" .. table.concat(out, ",") .. "}"
			elseif tv == "string" then return "string(" .. v:gsub("[%c]", " "):sub(1, 64) .. ")"
			elseif typeof(v) == "Instance" then
				local ok, path = pcall(function() return v:GetFullName() end)
				return "Instance(" .. (ok and path or "?") .. ")"
			end
			local ok, value = pcall(tostring, v)
			local shown = ok and value or "?"
			return typeof(v) .. ":" .. shown:sub(1, 64)
		end
		local function summary(...)
			local out, n = {}, math.min(select("#", ...), 4)
			for i = 1, n do out[i] = brief(select(i, ...)) end
			return table.concat(out, " | ")
		end
		local function install()
			if state.installed then return end
			state.installed = true
			local pb = RS:FindFirstChild("PlaneBuilder")
			local fm = pb and pb:FindFirstChild("Fuel")
			if not fm then state.error = "没找到 ReplicatedStorage.PlaneBuilder.Fuel"; return end
			local ok, module = pcall(require, fm)
			if not ok or type(module) ~= "table" then state.error = "Fuel require 失败: " .. tostring(module); return end
			for _, name in ipairs(names) do
				local fn = rawget(module, name)
				if type(fn) == "function" then
					local rec = { calls = 0, args = "-", result = "-", status = "hookfunction 不可用" }
					state.calls[name] = rec
					if type(hookfunction) == "function" then
						local original = fn
						local wrapper = function(...)
							rec.calls += 1
							if rec.calls <= 4 then pcall(function(...) rec.args = summary(...) end, ...) end
							local result = table.pack(original(...))
							if rec.calls <= 4 then pcall(function() rec.result = summary(table.unpack(result, 1, result.n)) end) end
							return table.unpack(result, 1, result.n)
						end
						local okHook, old = pcall(hookfunction, fn, wrapper)
						if okHook and type(old) == "function" then original, rec.status = old, "已挂钩" else rec.status = "未挂钩: " .. tostring(old) end
					end
				end
			end
		end
		return function(forLog)
			install()
			local L = { "-- Fuel 模块函数探针: hookfunction 透明包装, 只记录参数/返回的标量值与一层嵌套结构, 不改返回值" }
			if state.error then L[#L + 1] = "  " .. state.error; return L end
			local count = 0
			for _, name in ipairs(names) do
				local rec = state.calls[name]
				if rec then
					count += 1
					if not forLog or rec.calls > 0 then
						L[#L + 1] = "  " .. name .. ": " .. rec.status .. (rec.calls > 0 and (" args=[" .. rec.args .. "] returns=[" .. rec.result .. "]") or " (尚无调用)") .. (not forLog and (" 调用=" .. rec.calls) or "")
					end
				end
			end
			if count == 0 then L[#L + 1] = "  Fuel 模块未导出已知函数" end
			return L
		end
	end)() }
	feature{ kind = "dump", key = "mods", dump = (function() local cache; return function() if cache then return cache end -- 模块接口探针(require 只跑一次并缓存, 防卡)
		local L = { "-- 模块接口探针: PlaneBuilder 关键模块的函数名(只读)" }
		local okrs, RS = pcall(function() return game:GetService("ReplicatedStorage") end)
		local pb = okrs and RS and RS:FindFirstChild("PlaneBuilder")
		if not pb then L[#L + 1] = "  没找到 ReplicatedStorage.PlaneBuilder"; return L end
		for _, name in ipairs({ "Fuel", "Weapons", "Armament", "Bombs", "Missiles", "Gunnery", "Damage", "Wreck", "FlightTouch", "Manoeuvre", "FlightTurns", "FlightControl", "RcsPlume" }) do
			local mod = pb:FindFirstChild(name)
			if mod then
				local ok, tbl = pcall(require, mod)
				if ok and type(tbl) == "table" then
					local ks = {}
					for k, v in pairs(tbl) do if type(v) == "function" then ks[#ks + 1] = k end end
					table.sort(ks)
					L[#L + 1] = "  " .. name .. " (" .. #ks .. "): " .. table.concat(ks, ",")
				else
					L[#L + 1] = "  " .. name .. ": require 失败 " .. tostring(tbl)
				end
			end
		end
		cache = L
		return L
	end end)() }
	do -- 触地/坠毁探针: 记录 crash/downed/destroy 类调用(只记录+放行, 不改行为), 并入自动录制
		local pcnt, pord = {}, {}
		if ncAdd then
			pcall(ncAdd, "crashprobe", { Crashed = true, Crash = true, downed = true, Down = true, BreakJoints = true, Explode = true, Explosion = true, BreakJoint = true }, function(self, method, ...)
				local r = pcnt[method]
				if not r then
					local a, n = {}, math.min(select("#", ...), 4)
					for i = 1, n do a[i] = typeof((select(i, ...))) end
					r = { 0, table.concat(a, ","), 0 }; pcnt[method] = r; pord[#pord + 1] = method
				end
				r[1] += 1
				if method == "Destroy" and typeof(self) == "Instance" then
					local okm, mine = pcall(function() local pf = workspace and workspace:FindFirstChild("PlaneBuilderPlane"); return pf and self:IsDescendantOf(pf) end)
					if okm and mine then r[3] += 1 end
				end
				return nil
			end)
		end
		feature{ kind = "dump", key = "crash", dump = function()
			local L = { "-- 触地/坠毁探针: crash/downed/destroy 类调用(仅记录, 放行); 哪个出现、首参类型" }
			if #pord == 0 then L[#L + 1] = "  (还没见到同类调用)" end
			for _, m in ipairs(pord) do L[#L + 1] = "  " .. m .. " ×" .. pcnt[m][1] .. (pcnt[m][3] > 0 and (" (自机×" .. pcnt[m][3] .. ")") or "") .. " 首参(" .. pcnt[m][2] .. ")" end
			return L
		end }
	end
	feature{ kind = "dump", key = "probe", dump = function() -- 飞行探针: 真零件 vs 状态表, 判断"写表"有没有落到飞机物理上
		local L = { "-- 飞行探针: 真零件 vs 状态表" }
		local part
		for _, pl in ipairs(planes) do
			if pl.mine and typeof(pl.model) == "Instance" then
				local m = pl.model
				part = m:FindFirstChildWhichIsA("BasePart", true)
				if not (part and part:IsA("BasePart")) then
					part = nil
					for _, d in ipairs(m:GetDescendants()) do if d:IsA("BasePart") then part = d; break end end
				end
				if part then break end
			end
		end
		if not part then L[#L + 1] = `  没找到自己的飞机零件 (planes {#planes} 张, mine 未确认)`; return L end
		local lv, av = part.AssemblyLinearVelocity, part.AssemblyAngularVelocity
		L[#L + 1] = string.format("  真零件 %s 位置=(%.1f,%.1f,%.1f) 线速|%.2f 角速|%.2f (%.2f,%.2f,%.2f)", part:GetFullName(), part.Position.X, part.Position.Y, part.Position.Z, lv.Magnitude, av.Magnitude, av.X, av.Y, av.Z)
		local shown = 0
		for _, e in ipairs(liveT) do
			if not e.b.cam and (e.b.vel or e.b.ang) and shown < 4 then
				local b, s = e.b, e.t
				local ptxt, vtxt, atxt = "-", "-", "-"
				if b.pos then local ok, x, y, z = pcall(get3, s, b.pos); if ok and type(x) == "number" then ptxt = string.format("(%.1f,%.1f,%.1f)", x, y, z) end end
				if b.vel then local ok, x, y, z = pcall(get3, s, b.vel); if ok and type(x) == "number" then vtxt = string.format("|%.2f", math.sqrt(x * x + y * y + z * z)) end end
				if b.ang then local ok, x, y, z = pcall(get3, s, b.ang); if ok and type(x) == "number" then atxt = string.format("|%.2f", math.sqrt(x * x + y * y + z * z)) end end
				L[#L + 1] = string.format("  状态表[%s] 位置=%s 线速%s 角速%s", tostring(e.src), ptxt, vtxt, atxt)
				shown += 1
			end
		end
		if shown == 0 then L[#L + 1] = "  状态表镜像: 暂无 (还没认到活表)" end
		L[#L + 1] = "  对照: 相近=表是镜像(写表会被覆盖); 差很多=表不是这架飞机, 必须换引擎原生"
		return L
	end }
end
local function installPlane(C) -- ═════════ 机: Wing It 全录 (全量 Remote 收发 / 机体结构 / UI 实时读数 / GC 气动表; 录制控件在志页) ═════════
	local F, Http, Players, RS, S, VIM, W, clock, delay, feature, fmt, hint, logFns, me, ncAdd, ncDel, nn, on, opt, ownTbl, save, saved, patchValue, restorePatches, say, spawn, toast = C.F, C.Http, C.Players, C.RS, C.S, C.VIM, C.W, C.clock, C.delay, C.feature, C.fmt, C.hint, C.logFns, C.me, C.ncAdd, C.ncDel, C.nn, C.on, C.opt, C.ownTbl, C.save, C.saved, C.patchValue, C.restorePatches, C.say, C.spawn, C.toast
	local WING_REMOTES = { "planenet", "plane", "blueprint", "cargo", "runner", "weapon", "raid", "war", "boss", "crash", "rearm", "qops", "admin", "playerstats" }
	local WING_PARTS = { "wing", "tailplane", "fin", "canard", "cockpit", "fuselage", "intake", "engine", "fuel", "pylon", "cone", "coupler", "aileron", "rudder", "elevator", "flap", "propeller", "rotor", "stabilizer" }
	local GC_KEYS = { "thrust", "stall", "lift", "drag", "canard", "airspeed", "aoa", "gforce", "wing", "flap", "aileron", "elevator", "rudder", "fuel", "planenet", "blueprint", "rearm", "climb", "mach", "ryanj", "mass", "centre", "center", "tailarea", "tiptwist", "sweep", "span", "taper", "flaptravel", "incidence", "tailplane", "airbrake", "altitude", "tanks", "controls", "wings", "chord", "dihedral", "engine", "throttle", "balance", "maxthrust", "isp", "bypass", "afterburner", "drythrust", "wetthrust", "fuelburn", "airdensity", "cd0", "clmax", "stallangle", "wingarea", "aspectratio", "loadfactor", "maxg", "maxspeed", "gimbal", "vector" }
	local planes, remotes, gcSeen = {}, {}, {}
	ownTbl[WING_PARTS], ownTbl[GC_KEYS], ownTbl[planes], ownTbl[remotes], ownTbl[gcSeen] = true,true,true,true,true
	local scanVer, logScan, scanAt, lastRescanAt, lastRemN, lastEnv, lastEnvS, lastPS, lastUI, wsN, hadLoading = 0,-1,nil,0,-1,{},"","",{},-1,false
	local function isRemote(d) return d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") end
	local function wantRemote(d) return hint(d:GetFullName(), WING_REMOTES) ~= nil end
	local function inspectPlane(m, tag)
		local p = { model = m, path = m:GetFullName(), tag = tag, parts = 0, mass = 0, wings = 0, seat = false, occ = nil, mine = false, counts = {}, attrs = {}, vals = {}, remotes = {}, ref = nil }
		for k, v in pairs(m:GetAttributes()) do
			p.attrs[#p.attrs + 1] = `{k}={fmt(v)}`
			if (k:lower():find("owner", 1, true) or k:lower():find("pilot", 1, true)) and (v == me or v == me.Name or v == me.UserId) then p.mine = true end
		end
		table.sort(p.attrs)
		local seenAsm = {} -- 同一装配体每个零件的 AssemblyMass 都=整条装配体质量, 逐个加会按零件数翻倍; 按根件去重, 锚定/非有限单独计数
		for _, d in ipairs(m:GetDescendants()) do
			if d:IsA("Seat") or d:IsA("VehicleSeat") then
				p.seat = true
				local o = d.Occupant
				local pl = o and Players:GetPlayerFromCharacter(o.Parent)
				if pl then p.occ = p.occ or pl; if pl == me then p.mine = true end end
			elseif isRemote(d) then
				p.remotes[#p.remotes + 1] = d
			elseif d:IsA("BasePart") then
				p.parts += 1
				local root = d.AssemblyRootPart or d
				if not seenAsm[root] then
					seenAsm[root] = true
					local am = root.AssemblyMass
					if root.Anchored then p.anchAsm = (p.anchAsm or 0) + 1 -- 锚定装配体: 转动惯量=inf, 拖/转无效
					elseif type(am) == "number" and am == am and am ~= math.huge and am ~= -math.huge then p.mass += am
					else p.infAsm = (p.infAsm or 0) + 1 end
				end
				if hint(d.Name, WING_PARTS) then p.wings += 1 end
				p.counts[d.Name] = (p.counts[d.Name] or 0) + 1
				local moving = not d.Anchored and d.Position.Magnitude > 1
				local refMoving = p.ref and (not p.ref.Anchored and p.ref.Position.Magnitude > 1)
				if not p.ref or (moving and not refMoving) or (moving == refMoving and d.Size.Magnitude > p.ref.Size.Magnitude) then p.ref = d end
			elseif d:IsA("ValueBase") then
				p.vals[#p.vals + 1] = `{d.Name}={fmt(d.Value)}`
			end
		end
		if m.Name:find(me.Name, 1, true) then p.mine = true end
		table.sort(p.vals)
		return p
	end
	local function scan()
		table.clear(planes)
		table.clear(remotes)
		local seenP, seenR = {}, {}
		local function addRemote(d) if isRemote(d) and not seenR[d] and wantRemote(d) then seenR[d] = true; remotes[#remotes + 1] = d end end
		local pbp = workspace:FindFirstChild("PlaneBuilderPlane")
		if pbp and not seenP[pbp] then
			seenP[pbp] = true
			local pp = inspectPlane(pbp, "机库自机")
			pp.mine = true
			planes[#planes + 1] = pp
		end
		local rp = workspace:FindFirstChild("RemotePlanes")
		if rp then
			for _, c in ipairs(rp:GetChildren()) do
				if not seenP[c] then seenP[c] = true; planes[#planes + 1] = inspectPlane(c, "RemotePlanes") end
			end
		end
		for _, d in ipairs(workspace:GetDescendants()) do
			addRemote(d)
			if d:IsA("Model") and not seenP[d] and d ~= rp and d ~= pbp and (not rp or not d:IsDescendantOf(rp)) and (not pbp or not d:IsDescendantOf(pbp)) and not d:FindFirstChildOfClass("Humanoid") then
				local parentModel = d.Parent and d.Parent:FindFirstAncestorOfClass("Model")
				if not parentModel then
					local hasSeat, wc, bc = false, 0, 0
					for _, x in ipairs(d:GetDescendants()) do
						if x:IsA("Seat") or x:IsA("VehicleSeat") then hasSeat = true
						elseif x:IsA("BasePart") then bc += 1; if hint(x.Name, WING_PARTS) then wc += 1 end end
					end
					if hasSeat or wc >= 3 or (hint(d.Name, { "plane", "aircraft", "hangar", "jet" }) and bc >= 4) then
						seenP[d] = true
						planes[#planes + 1] = inspectPlane(d, if hasSeat then "座" else "翼")
					end
				end
			end
		end
		for _, d in ipairs(RS:GetDescendants()) do addRemote(d) end
		table.sort(remotes, function(a, b) return a:GetFullName() < b:GetFullName() end)
		table.sort(planes, function(a, b)
			if a.mine ~= b.mine then return a.mine end
			if a.parts ~= b.parts then return a.parts > b.parts end
			return a.path < b.path
		end)
		scanAt = clock(true)
		scanVer += 1
		lastRescanAt = os.clock()
		wsN = #workspace:GetChildren()
		local pg = me:FindFirstChildOfClass("PlayerGui")
		hadLoading = (pg and pg:FindFirstChild("LoadingScreen") ~= nil) or false
		say("plane_status", `Wing It · 机 {#planes}`)
	end
	local function envSummary()
		local L = {}
		local ws, rs, ps = {}, {}, {}
		for _, c in ipairs(workspace:GetChildren()) do
			if not c:IsA("Terrain") and not c:IsA("Camera") then ws[#ws + 1] = `{c.Name}:{c.ClassName}({#c:GetChildren()})` end
		end
		table.sort(ws)
		L[#L + 1] = `  Workspace({#ws}): {table.concat(ws, ", ")}`
		for _, c in ipairs(RS:GetChildren()) do rs[#rs + 1] = `{c.Name}:{c.ClassName}({#c:GetChildren()})` end
		table.sort(rs)
		L[#L + 1] = `  ReplicatedStorage({#rs}): {table.concat(rs, ", ")}`
		for _, fn in ipairs({ "FlowSim", "WingBuilder" }) do
			local f = RS:FindFirstChild(fn)
			if f then
				local kids = {}
				for _, c in ipairs(f:GetChildren()) do kids[#kids + 1] = `{c.Name}:{c.ClassName}` end
				table.sort(kids)
				if #kids > 0 then L[#L + 1] = `  RS.{fn}({#kids}): {table.concat(kids, ", ")}` end
			end
		end
		local pb = RS:FindFirstChild("PlaneBuilder")
		if pb then
			local scripts = {}
			for _, d in ipairs(pb:GetDescendants()) do
				if d:IsA("LuaSourceContainer") then scripts[#scripts + 1] = `{d.Name}:{d.ClassName}` end
			end
			table.sort(scripts)
			if #scripts > 0 then L[#L + 1] = `  RS.PlaneBuilder脚本({#scripts}): {table.concat(scripts, ", ")}` end
		end
		if type(getloadedmodules) == "function" then
			local okm, mods = pcall(getloadedmodules)
			if okm and type(mods) == "table" then
				local wm = {}
				for _, m in ipairs(mods) do
					if typeof(m) == "Instance" then
						local fn = m:GetFullName()
						if fn:find("FlowSim", 1, true) or fn:find("WingBuilder", 1, true) or fn:find("PlaneBuilder", 1, true) then
							wm[#wm + 1] = fn:gsub("^ReplicatedStorage%.", "")
						end
					end
				end
				table.sort(wm)
				if #wm > 0 then L[#L + 1] = `  已加载模块({#wm}): {table.concat(wm, ", ")}` end
			end
		end
		local psc = me:FindFirstChildOfClass("PlayerScripts")
		if psc then
			for _, c in ipairs(psc:GetChildren()) do ps[#ps + 1] = `{c.Name}:{c.ClassName}` end
			table.sort(ps)
			L[#L + 1] = `  PlayerScripts({#ps}): {table.concat(ps, ", ")}`
		end
		local ma = {}
		for k, v in pairs(me:GetAttributes()) do ma[#ma + 1] = `{k}={fmt(v)}` end
		local ls = me:FindFirstChild("leaderstats")
		if ls then for _, v in ipairs(ls:GetChildren()) do if v:IsA("ValueBase") then ma[#ma + 1] = `stat.{v.Name}={fmt(v.Value)}` end end end
		if #ma > 0 then table.sort(ma); L[#L + 1] = `  玩家属性: {table.concat(ma, ", ")}` end
		return L
	end
	local logFmt = {} -- 自动日志差分: 首次全量, 之后只列新增/变化/删除; 写报告仍走全量
	logFmt.esc = function(s) return (tostring(s):gsub("%c", function(c) return string.format("\\x%02x", c:byte()) end)) end -- 游戏物件名可能含换行/控制字节
	logFmt.key = function(line) return line:match("^(.-) @%-?%d") or line end -- 路径:类; 位置/文字/图片变化算同一条
	logFmt.diff = function(prev, lines, cap)
		local cur, add, gone = {}, {}, {}
		for _, raw in ipairs(lines) do
			local line = (raw:gsub("^%s+", ""))
			local key = logFmt.key(line)
			cur[key] = line
			local was = prev[key]
			if was == nil then add[#add + 1] = "+ " .. line
			elseif was ~= line then add[#add + 1] = "~ " .. line end
		end
		for key in pairs(prev) do if cur[key] == nil then gone[#gone + 1] = key end end
		table.sort(gone)
		local diff, hidden = {}, 0
		for _, line in ipairs(add) do
			if #diff < cap then diff[#diff + 1] = line else hidden += 1 end
		end
		for _, key in ipairs(gone) do
			if #diff < cap then diff[#diff + 1] = "- " .. key else hidden += 1 end
		end
		if hidden > 0 then diff[#diff + 1] = `  …还有 {hidden} 项变化未列 (上限 {cap} 行, 全量用「写报告」)` end
		return diff, cur
	end
	local function envKey(s) return s:match("^%s*([^(:]+)") end -- 行首标签: Workspace / RS.PlaneBuilder脚本 / 玩家属性 …
	local function uiSummary()
		local pg = me:FindFirstChildOfClass("PlayerGui")
		if not pg then return {} end
		local out = {}
		for _, rootGui in ipairs(pg:GetChildren()) do
			local own = rootGui.Name == "Selfblox"
			if rootGui.Name ~= "KeyStore" and rootGui.Name ~= "PhoneGame" and rootGui.Name ~= "LoadingScreen" and (not rootGui:IsA("ScreenGui") or rootGui.Enabled) then
				for _, d in ipairs(rootGui:GetDescendants()) do
					if (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) and d.Visible then
						local tx = d.Text
						if type(tx) == "string" and #tx > 0 and #tx <= 120 then
							local full = d:GetFullName()
							if not full:find("Tiles.", 1, true) and not full:find("EngineCatalogue", 1, true) then
								local p, z, tb = d.AbsolutePosition, d.AbsoluteSize, d.TextBounds
								local tag = own and "SB" or "GAME"
								out[#out + 1] = "  [" .. tag .. "] " .. logFmt.esc(full:gsub("^.*PlayerGui%.", "")) .. " @" .. math.floor(p.X) .. "," .. math.floor(p.Y) .. " " .. math.floor(z.X) .. "x" .. math.floor(z.Y) .. " text=" .. math.floor(tb.X) .. "x" .. math.floor(tb.Y) .. " = \"" .. logFmt.esc((tx:gsub("[\r\n]+", " "))) .. "\""
							end
						end
					end
				end
			end
		end
		table.sort(out)
		if #out > 150 then
			-- 167: 武器相关的读数 (弹药数 / 挂点 / Picker.Item_*) 不能因为按字母排到后面就被截掉 ——
			-- 全录里最需要看的就是这几行, 先保它们, 剩下的按顺序补到 150。
			local n, keep, rest = #out, {}, {}
			local HOT = { "[sb]", "weapon", "picker", "item_", "missile", "bomb", "rocket", "ammo", "gun", "rearm", "fan.", "hud.weapons", "loadout", "armament" }
			for _, l in ipairs(out) do
				local low = l:lower()
				local hot = false
				for _, w in ipairs(HOT) do if low:find(w, 1, true) then hot = true; break end end
				if hot and #keep < 90 then keep[#keep + 1] = l else rest[#rest + 1] = l end
			end
			local merged = keep
			for _, l in ipairs(rest) do
				if #merged >= 150 then break end
				merged[#merged + 1] = l
			end
			table.sort(merged)
			merged[#merged + 1] = `  …UI 读数共 {n} 条(截留 150, 自家控件与武器相关优先 {#keep} 条)`
			return merged
		end
		return out
	end
	local function uiAimSummary() -- 活动方向标志探针: 高机动或武器诊断时采样可见小型非文本 GuiObject, 不把相机中心当目标
		if not (F.pmaneuver or F.wdiag) then return {} end
		local pg = me:FindFirstChildOfClass("PlayerGui")
		if not pg then return { "  [AIM] PlayerGui 不可用" } end
		local out, count = {}, 0
		local camera = workspace and workspace.CurrentCamera
		local viewport = camera and camera.ViewportSize
		if camera and viewport then
			local cf = camera.CFrame
			local l, r, u = cf.LookVector, cf.RightVector, cf.UpVector
			out[#out + 1] = string.format("  [AIM-CAM] viewport=%.0fx%.0f fov=%.2f look=(%.3f,%.3f,%.3f) right=(%.3f,%.3f,%.3f) up=(%.3f,%.3f,%.3f)",
				viewport.X, viewport.Y, camera.FieldOfView, l.X, l.Y, l.Z, r.X, r.Y, r.Z, u.X, u.Y, u.Z)
		else
			out[#out + 1] = "  [AIM-CAM] CurrentCamera 不可用"
		end
		for _, rootGui in ipairs(pg:GetChildren()) do
			local own = rootGui.Name == "Selfblox"
			if not own and rootGui.Name ~= "KeyStore" and rootGui.Name ~= "PhoneGame" and rootGui.Name ~= "LoadingScreen"
				and (not rootGui:IsA("ScreenGui") or rootGui.Enabled) then
				local inset = rootGui:IsA("ScreenGui") and tostring(rootGui.IgnoreGuiInset) or "n/a"
				for _, d in ipairs(rootGui:GetDescendants()) do
					if count >= 80 then break end
					if d:IsA("GuiObject") and d.Visible and not d:IsA("TextLabel") and not d:IsA("TextButton") and not d:IsA("TextBox") then
						local pos, size = d.AbsolutePosition, d.AbsoluteSize
						local ratio = size.X / math.max(size.Y, 1)
						local image = d:IsA("ImageLabel") or d:IsA("ImageButton")
						local stroke = d:FindFirstChildOfClass("UIStroke")
						local corner = d:FindFirstChildOfClass("UICorner")
						local shape = image or (d:IsA("Frame") and (stroke or corner or d.BackgroundTransparency < 1))
						local cx, cy = pos.X + size.X * 0.5, pos.Y + size.Y * 0.5
						local onscreen = not viewport or (cx >= -80 and cy >= -80 and cx <= viewport.X + 80 and cy <= viewport.Y + 80)
						if shape and size.X >= 4 and size.Y >= 4 and size.X <= 220 and size.Y <= 220 and ratio >= 0.5 and ratio <= 2 and onscreen then
							local bg = d.BackgroundColor3
							local bgHex = string.format("%02X%02X%02X", math.floor(bg.R * 255 + 0.5), math.floor(bg.G * 255 + 0.5), math.floor(bg.B * 255 + 0.5))
							local imageInfo = image and (" image=" .. tostring(d.Image) .. " it=" .. string.format("%.2f", d.ImageTransparency)) or ""
							local strokeInfo = stroke and string.format(" stroke=%.1f/%.2f", stroke.Thickness, stroke.Transparency) or ""
							local cornerInfo = corner and string.format(" corner=%.2f/%.1f", corner.CornerRadius.Scale, corner.CornerRadius.Offset) or ""
							local anchor = d.AnchorPoint
							local path = logFmt.esc(d:GetFullName():gsub("^.*PlayerGui%.", ""))
							out[#out + 1] = string.format("  [AIM] %s:%s @%.0f,%.0f %.0fx%.0f center=%.1f,%.1f anchor=%.2f,%.2f rot=%.1f z=%d inset=%s bg=%s/%.2f%s%s%s",
								path, d.ClassName, pos.X, pos.Y, size.X, size.Y, cx, cy, anchor.X, anchor.Y, d.Rotation, d.ZIndex, inset, bgHex, d.BackgroundTransparency, imageInfo, strokeInfo, cornerInfo)
							count += 1
						end
					end
				end
			end
		end
		if count == 0 then out[#out + 1] = "  [AIM] 没有匹配到可见的小型 GuiObject" end
		if count >= 80 then out[#out + 1] = "  [AIM] 候选达到 80 条上限, 本次已截断" end
		table.sort(out)
		return out
	end

	local function gcProbe(skipSeen)
		if type(getgc) ~= "function" then return { "  getgc 不可用" } end
		local ok, gc = pcall(getgc, false)
		if not ok or type(gc) ~= "table" then return {} end
		local function scanTbl(t)
			local hits, cnt, fields, seenK = 0, 0, {}, {}
			for k, v in next, t do
				cnt += 1
				if cnt > 512 then break end
				if type(k) == "string" then
					local kl = k:lower()
					if hint(kl, GC_KEYS) and not seenK[kl] then seenK[kl] = true; hits += 1 end
					if #fields < 16 then local okf, fs = pcall(fmt, v, 0, 240); fields[#fields + 1] = `{k}={okf and fs or tostring(v)}` end
				end
			end
			return hits, cnt, fields
		end
		local out = {}
		for _, o in ipairs(gc) do
			if type(o) == "table" and not ownTbl[o] and not (table.isfrozen and table.isfrozen(o)) then
				local hits, cnt, fields = scanTbl(o)
				local tag = ""
				if hits < 2 and type(o[1]) == "table" and not ownTbl[o[1]] then
					hits, cnt, fields = scanTbl(o[1])
					tag = `arr#{#o} `
				end
				if hits >= 2 and #fields > 0 then
					table.sort(fields)
					local line = `  [{tag}hits={hits}/keys={cnt}] \{{table.concat(fields, ", ")}\}`
					if not skipSeen or not skipSeen[line] then
						if skipSeen then skipSeen[line] = true end
						out[#out + 1] = line
						if #out >= 40 then break end
					end
				end
			end
		end
		return out
	end
	-- ── 飞行增强 + 无限油: 改模拟器正在用的状态表和油箱表, 不发包 ─────────────────
	-- 真机日志 (Selfblox_log-2 … -5, 逐条见 CHANGELOG): 位置/速度/姿态对得上存档的表是模拟器的输出 (镜像), 往里写会被每帧覆盖; 输入是「气动表」(alpha beta p q r bank … speed time)。
	--   油量在各油箱表里 (liquid / liquidCapacity / oxidiser / oxidiserCapacity); 存档里 tanks.<名> = {余量, 氧化剂}, 容量只在表里, 余量舍到两位小数 (按值对号要 ±0.005)。
	--   所以: 加速/减速写速度向量和气动表.speed, 并且直接挪位置 —— 135 真机主人反馈「加减速没效果」: 速度是模拟器每帧算出来的, 写进去就被盖掉, 位置才是飞机真在的地方; 左右移沿右翼方向挪位置; 翻滚写姿态和气动表.bank (坡度按实测校准); 响应放大 omega 和 p q r 的帧间增量; 油箱按结构认 (同时有 liquid 和 liquidCapacity), 各自钉到自己的容量。
	local snap, liveT, cands, liveOf, candsAt = nil, {}, nil, {}, 0 -- 存档带出去的表 / 验过「值自己会动」的活表 / 还没验的候选 / 活表去重 / 候选找到的时刻
	local guardWake -- 不损坏: 飞行存档到达时让保护 tick 立即跑一次 (下面 installGuard 里赋值)
	local guardStat = { b = 0, p = 0, s = "关" } -- 不损坏的实时计数, 面板那一行每秒刷一次 (玩的时候看日志不方便)
	local statAt = 0
	local fuel = {} -- 钉住的油箱余量: { t 表, k 键, n 名字, g 目标, tank 存档里的油箱名, kind liquid/oxidiser/g/k }
	local notes = {} -- 认领结果: 下一次 dump 打出来就清
	local scanN, lastFind, fails, wrV, wrS, wrR, wrB, wrA, wrP, wrF = 0, -1e9, 0, 0, 0, 0, 0, 0, 0, 0 -- 写计数: 速 / 气 / 姿 / 坡 / 角 / 移(位置) / 油
	local vNow = 0 -- 实速: 位置表两帧之间实际挪了多远 (位移有没有真生效看它)
	local armed = false -- 刚按过飞行按钮 (哪怕已松开): 下一次存档顺手把活表找好
	local THRUST_MAX = 3000 -- 力度上限: 3000 格/秒 再大飞机就飞出地图了
	local PMAN_BOOST = 1.6 -- 高机动: 把游戏原生角速度的帧间增量放大 1.6 倍 (即总角速度 2.6×), 不用设数值
	local STATE_NUM = { "x", "y", "z", "vx", "vy", "vz", "wx", "wy", "wz", "clock" }
	local DKEYS = { "tanks", "airborne", "flapStage", "gearDown", "twister", "afloat", "throttle", "levels", "airbrakes", "clock" } -- 存档 state 的门面键: 活表键名不同也能靠它认出来
	local FMKEYS = { p = true, q = true, r = true, alpha = true, beta = true, bank = true, heading = true, speed = true } -- 气动表的数字键: 八个里至少五个才当它是飞行模型
	local sumNote -- 最近一次扫描的结论行 (dump 先打它, 细节在 notes 里)
	local lastScan = -1e9 -- 两次全量扫描至少隔 2 秒: 反复开关会把 lastFind 清零, 不能让它们连着扫
	local resetWhy = "首扫" -- 下一次扫描的触发原因 (首扫 / 开关 / clear / resume / 换表), 扫完清掉
	local tankC, tankR = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }) -- 143: 油箱表 / 登记项候选: 分帧过 GC 收下来的 (弱键: 游戏把表换掉就自己没了)
	local tankPrev = setmetatable({}, { __mode = "k" }) -- 各油箱表上一轮的 liquid: 区分「活表(会烧/会变)」和「模板/目录(不动)」的同名副本
	local tankJob, tankAt, tankStale, tankWalks, tankHits, tankN = nil, -1e9, true, 0, 0, 0 -- 143: 正在分帧过的 GC 名单 / 上次走完的时刻 / 该重走了 / 走了几遍 / 存档认领累计几处 / 手上几张油箱表
	local lastRej, lastRel = { n = -1, at = -1e9 }, { n = -1, at = -1e9 } -- 上次写「拒绝 N 个候选」/「释放 N 个旧钉子」的数值与时刻
	local tankRetryAt, tankNoNew = -1e9, 0 -- 下次允许重扫的时刻; 连续没有新增候选的次数
	local held = setmetatable({}, { __mode = "k" }) -- 143: 真·不扣油接管中的表 → { [键] = 值 }
	local heldMeta = setmetatable({}, { __mode = "k" }) -- 只撤销仍由本模块持有的元表, 不覆盖游戏后续安装的元表
	local holdDenied = 0 -- 不扣: 游戏往小里写被挡下的次数 (真机日志里 >0 才证明接管真的在拦)
	local TANK_STEP, TANK_BUDGET, TANK_EVERY, TANK_RETRY, TANK_RETRY_MAX = 4096, 0.001, 180, 15, 120 -- GC 候选扫描每帧最多约 1ms; 常规重扫 180 秒, 无新候选时按 15→30→60→120 秒退避
	local tankSave = { max = {}, hold = {}, cap = {}, capOx = {}, orig = {}, see = {}, seeOx = {}, mis = {}, n = 0, ex = nil } -- 存档表直接加油: 容量(钉上时记)/本次见过最大值/开启那刻的油量
	local tankMissing, tankAll = 0, 0 -- 存档里几个油箱没认出来 / 一共几个
	local tankDiag = "" -- 上次打印过的油箱明细, 变了才再写
local function tankPinN() -- 钉住的油箱名字有几个 (liquid/oxidiser 同名只算一个)
	local seen, n = {}, 0
	for _, e in ipairs(fuel) do if e.tank and not seen[e.tank] then seen[e.tank] = true; n += 1 end end
	return n
end
local function tankMisN() local n = 0; for _ in pairs(tankSave.mis) do n += 1 end; return n end -- 钉错表(活表读数与存档差 10 倍以上)的油箱数: 这些不写
	local FUEL_BAND_RATIO, FUEL_BAND_MIN = 0.005, 0.05 -- 不扣油回填死区: 最多低于容量 0.5% + 0.05, 避免每帧写回同一滴油
	local function tankBand(cap) return math.min(cap * 0.5, math.max(FUEL_BAND_MIN, cap * FUEL_BAND_RATIO)) end
	local function fullEps(cap) return math.max(0.02, cap * 0.0002) end -- 补满模式只容 0.02%; 低于它时游戏 HUD 不再算满/绿色
	ownTbl[tankC], ownTbl[tankR], ownTbl[held] = true, true, true
	ownTbl[FMKEYS], ownTbl[liveT], ownTbl[liveOf] = true, true, true
	local function near(a, b) return math.abs(a - b) <= 1e-6 * (1 + math.abs(b)) end -- 活表里的数可能是 float32 来的, 不能只认全等
	local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end -- 油箱/目标不允许 NaN/inf: 写进物理表会把质量或姿态带坏
	local function vecPos(v, s) -- Vector3 / CFrame 的位置是不是存档那个位置: 是 1, 不是 0
		local t = typeof(v)
		if (t == "Vector3" or t == "CFrame") and near(v.X, s.x) and near(v.Y, s.y) and near(v.Z, s.z) then return 1 end
		return 0
	end
	local function geoAtt(r, px, py, pz) -- 存档姿态 (三列: 右/上/后) + 位置 → 坡度 (右翼高为正), 俯仰; 星球在原点, 铅垂线 = 位置方向
		local pl = math.sqrt(px * px + py * py + pz * pz)
		if pl < 1 then return 0, 0 end
		return math.atan2((r[1] * px + r[4] * py + r[7] * pz) / pl, (r[2] * px + r[5] * py + r[8] * pz) / pl), math.asin(math.clamp((-r[3] * px - r[6] * py - r[9] * pz) / pl, -1, 1))
	end
	local function rotSig(t, b) -- 姿态的一个签名值: 变了就是转过了
		if b.vk then local v = t[b.vk]; return v.RightVector.X + v.UpVector.Y * 3 + v.LookVector.Z * 7 end
		local r = t[b.rk]; return r[1] + r[5] * 3 + r[9] * 7
	end
	local function rotNear(t, b, s) -- 活表姿态是不是存档这一刻的姿态
		if b.vk then local v = t[b.vk]; return near(v.RightVector.X, s.r[1]) and near(v.UpVector.Y, s.r[5]) and near(v.LookVector.Z, -s.r[9]) end
		local r = t[b.rk]; return near(r[1], s.r[1]) and near(r[5], s.r[5]) and near(r[9], s.r[9])
	end
	local function calib(b, t, gb, gp, why) -- bank 按实测坡度校准: bank = bankK × 坡度 (右翼高为正), 反号或差 1.5 倍才改
		if not b.bank or not gb or math.abs(gb) < 0.05 or math.abs(gb) > 2 or (gp and math.abs(gp) > 1) then return end -- 坡度太小测不准; 机头快竖起来时欧拉角没定义; 接近倒飞时 bank 可能回绕
		local v = rawget(t, b.bank)
		if type(v) ~= "number" or v == 0 then return end
		local k = v / gb
		if k ~= k or math.abs(k) < 0.005 or math.abs(k) > 200 then return end
		local far = b.bankK * k < 0 or math.abs(k / b.bankK) > 1.5 or math.abs(k / b.bankK) < 0.67
		if far or (math.abs(gb) > 0.3 and math.abs(gp or 0) < 0.7) then
			notes[#notes + 1] = `{why}: bank/坡度 从 {string.format("%.3f", b.bankK)} 改成 {string.format("%.3f", k)}`
			b.bankK = k
		end
	end
	local function bindAero(o, s, ck) -- 气动表: speed / bank / p q r 是数字键; 速度单位按存档速度定, 坡度按存档姿态定
		local b = { ck = ck }
		local sp, bk = rawget(o, "speed"), rawget(o, "bank")
		local sv = math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
		if type(sp) == "number" then
			local k = sv > 5 and sp / sv or 1
			if k > 0.05 and k < 20 then b.spd, b.spdK = "speed", k end -- 单位跟存档速度差太多就不写它
		end
		if type(bk) == "number" then b.bank, b.bankK = "bank", -1 end -- 没校准过就先按航空惯例: bank 正 = 右翼低
		if type(rawget(o, "p")) == "number" and type(rawget(o, "q")) == "number" and type(rawget(o, "r")) == "number" then b.pqr = { "p", "q", "r" } end
		local gb, gp = geoAtt(s.r, s.x, s.y, s.z)
		calib(b, o, gb, gp, `认领#{scanN} 气动表`)
		return b
	end
	local function flightOn() return F.paccel or F.pdecel or F.pshiftL or F.pshiftR or F.presp or F.prollL or F.prollR or F.pmaneuver or F.pfuel end
	local function needLive() return F.paccel or F.pdecel or F.pshiftL or F.pshiftR or F.presp or F.prollL or F.prollR or F.pmaneuver end -- 高机动也要活表 (放大原生角速度), 不能漏
	local function isState(o) -- 存档里那张表的形状: 油量/油箱/姿态是表, 位置/线速度/角速度/时钟是数字
		if type(o) ~= "table" or type(rawget(o, "levels")) ~= "table" or type(rawget(o, "tanks")) ~= "table" or type(rawget(o, "r")) ~= "table" then return false end
		for _, k in ipairs(STATE_NUM) do if type(rawget(o, k)) ~= "number" then return false end end
		return true
	end
	local function shape(o) -- 键名:类型, 排序后拼一行 (最多 40 个键)
		local out = {}
		for k, v in next, o do
			out[#out + 1] = `{tostring(k)}:{typeof(v)}`
			if #out >= 40 then out[#out + 1] = "…"; break end
		end
		table.sort(out)
		return table.concat(out, " ")
	end
	local function get3(s, b) -- 按绑定读三个分量
		if b.vk then local v = s[b.vk]; return v.X, v.Y, v.Z end
		return s[b[1]], s[b[2]], s[b[3]]
	end
	local function set3(s, b, x, y, z)
		if b.cf then s[b.vk] = s[b.vk] + Vector3.new(x, y, z) -- 位置只存在 CFrame 里: 平移, 换成 Vector3 会把姿态弄丢
		elseif b.vk then s[b.vk] = Vector3.new(x, y, z)
		else s[b[1]], s[b[2]], s[b[3]] = x, y, z end
	end
	local function tri(o, n1, n2, n3, x, y, z, cfOk) -- 三个数字键 (值全等), 或唯一一个分量对得上的 Vector3 键 (位置也接受 CFrame), 再不行找三个只出现一次的值对得上的数字键; 有歧义就不绑
		if rawget(o, n1) == x and rawget(o, n2) == y and rawget(o, n3) == z then return { n1, n2, n3 } end
		local vk, vn, ck, cn = nil, 0, nil, 0
		for k, v in next, o do
			local t = typeof(v)
			if t == "Vector3" then
				if near(v.X, x) and near(v.Y, y) and near(v.Z, z) then vk, vn = k, vn + 1 end
			elseif cfOk and t == "CFrame" then
				if near(v.X, x) and near(v.Y, y) and near(v.Z, z) then ck, cn = k, cn + 1 end
			end
		end
		if vn == 1 then return { vk = vk } end -- 有 Vector3 就先认它: CFrame 的位置常常也是飞机位置, 两个都算会「有歧义」绑不上
		if vn == 0 and cn == 1 then return { vk = ck, cf = true } end -- 位置绑在 CFrame 上
		if vn == 0 and cn == 0 and x ~= 0 and y ~= 0 and z ~= 0 then
			local kx, ky, kz, nx, ny, nz
			for k, v in next, o do
				if type(v) == "number" then
					if near(v, x) then kx, nx = k, (nx or 0) + 1 elseif near(v, y) then ky, ny = k, (ny or 0) + 1 elseif near(v, z) then kz, nz = k, (nz or 0) + 1 end
				end
			end
			if nx == 1 and ny == 1 and nz == 1 then return { kx, ky, kz } end
		end
		return nil
	end
	local function bindRot(o, sr) -- 姿态: 九个数字的表 (列: 右/上/后), 或 CFrame (右 = X, 上 = Y, 后 = -Z); 只能有一个对得上
		if type(sr) ~= "table" then return nil end
		for i = 1, 9 do if type(sr[i]) ~= "number" then return nil end end
		local r1, r4, r5, r7, r9 = sr[1], sr[4], sr[5], sr[7], sr[9]
		local rk, rkT, rn = nil, nil, 0
		for k, v in next, o do
			if typeof(v) == "CFrame" then
				if near(v.RightVector.X, r1) and near(v.UpVector.Y, r5) and near(v.LookVector.Z, -r9) then rk, rkT, rn = k, "vk", rn + 1 end
			elseif type(v) == "table" and type(v[1]) == "number" and type(v[4]) == "number" and type(v[5]) == "number" and type(v[7]) == "number" and type(v[9]) == "number" and near(v[1], r1) and near(v[4], r4) and near(v[5], r5) and near(v[7], r7) and near(v[9], r9) then
				rk, rkT, rn = k, "rk", rn + 1
			end
		end
		if rn == 1 then return { [rkT] = rk } end
		return nil
	end
	local function bind(o, s) -- 存档那一刻, 活表里 位置/线速度/角速度/姿态/油门 各是怎么存的
		local b = {}
		b.pos, b.vel, b.ang, b.rot = tri(o, "x", "y", "z", s.x, s.y, s.z, true), tri(o, "vx", "vy", "vz", s.vx, s.vy, s.vz), tri(o, "wx", "wy", "wz", s.wx, s.wy, s.wz), bindRot(o, s.r)
		if type(s.throttle) == "number" then
			if rawget(o, "throttle") == s.throttle then b.thr = "throttle"
			else
				local tk, tn
				for k, v in next, o do if v == s.throttle and type(k) == "string" then tk, tn = k, (tn or 0) + 1 end end
				if tn == 1 then b.thr = tk end
			end
		end
		if not b.ang then -- 角速度只给「响应」用: 存档的 w 是世界系取反, 名字对不上就找分量都等于 -w 的 Vector3 键
			if typeof(rawget(o, "omega")) == "Vector3" then b.ang = { vk = "omega" }
			elseif s.wx ~= 0 or s.wy ~= 0 or s.wz ~= 0 then
				local ak, an
				for k, v in next, o do
					if typeof(v) == "Vector3" and near(v.X, -s.wx) and near(v.Y, -s.wy) and near(v.Z, -s.wz) then ak, an = k, (an or 0) + 1 end
				end
				if an == 1 then b.ang = { vk = ak } end
			end
		end
		if rawget(o, "aim") ~= nil or rawget(o, "eye") ~= nil or rawget(o, "targets") ~= nil then b.cam = true end -- 相机/世界表: 写它的姿态会把视角带歪, 不碰
		return b
	end
	local function holdOn(t, k) -- 143 真·不扣油: 把 t[k] 的读写接管过来 —— 往小里写就丢掉 (只碰没有元表的普通表; 同一张表的第二个键接着管)
		local h = held[t]
		if h and h[k] ~= nil then return true end
		local v = rawget(t, k)
		if type(v) ~= "number" or (table.isfrozen and table.isfrozen(t)) then return false end
		if h then local ok = pcall(rawset, t, k, nil); if not ok then return false end; h[k] = v; return true end
		if getmetatable(t) ~= nil then return false end -- 表自己带元表 (类 / 只读保护): 不碰
		h = { [k] = v }
		local mt = {
			__index = function(_, key) return h[key] end,
			__newindex = function(tt, key, val)
				local cur = h[key]
				if cur ~= nil then
					if type(val) == "number" then
						if val > cur then h[key] = val
						elseif val < cur then holdDenied += 1 end
					else -- 非数字写入/删除意味着游戏已换字段: 放弃接管并保留外部写入
						h[key] = nil
						rawset(tt, key, val)
						if next(h) == nil then
							local currentMeta = heldMeta[tt]
						held[tt], heldMeta[tt] = nil, nil
							if currentMeta and getmetatable(tt) == currentMeta then pcall(setmetatable, tt, nil) end
						end
					end
					return
				end
				rawset(tt, key, val)
			end,
		}
		local ok = pcall(setmetatable, t, mt)
		if not ok then return false end
		local okClear = pcall(rawset, t, k, nil)
		if not okClear then pcall(setmetatable, t, nil); return false end
		held[t], heldMeta[t] = h, mt
		return true
	end
	local function holdOff(t) -- 还原字段; 仅在元表仍归本模块所有时摘除它
		local h = held[t]
		if not h then return end
		local mt = heldMeta[t]
		held[t], heldMeta[t] = nil, nil
		if mt and getmetatable(t) == mt then pcall(setmetatable, t, nil) end
		for k, v in pairs(h) do pcall(rawset, t, k, v) end
	end
	local function holdKeyOff(t, k) -- 只放掉一个键 (表上别的键还接管着)
		local h = held[t]
		if not h or h[k] == nil then return end
		-- 调用方发现游戏已把字段换成非数字; 保留这次外部写入, 只停止接管该键
		h[k] = nil
		if next(h) == nil then
			local mt = heldMeta[t]
			held[t], heldMeta[t] = nil, nil
			if mt and getmetatable(t) == mt then pcall(setmetatable, t, nil) end
		end
	end
	local function pin(t, k, n, g, tank, kind, score)
		if not finite(g) or g <= 0 or (table.isfrozen and table.isfrozen(t)) then return end
		for i = #fuel, 1, -1 do
			local e = fuel[i]
			if e.tank == tank and e.kind == kind then
				if e.t == t and e.k == k then
					if score ~= nil and (e.score == nil or score < e.score) then e.score = score end
					return
				end
				-- 同一油箱可能有多张登记表: 只保留 g 最贴近当前 liquid 的那张, 不再依赖 pairs() 的随机顺序。
				if score == nil or (e.score ~= nil and score >= e.score) then return end
				if held[e.t] and held[e.t][e.k] ~= nil then holdKeyOff(e.t, e.k) end
				table.remove(fuel, i)
			end
		end
		fuel[#fuel + 1] = { t = t, k = k, n = n, g = g, tank = tank, kind = kind, score = score }
		if F.pfuelHold then holdOn(t, k) end
	end
		local function tget(o, k) -- 读字段: 真·不扣油接管中的表, 原始字段已经挪到 held 里了, rawget 读不到
		local v = rawget(o, k)
		if v ~= nil then return v end
		local h = held[o]
		return h and h[k] or nil
	end
	local function claimTanks(s) -- 名称/登记关系只做辅助; 存档数值必须先匹配, 防止 GC 中其他飞机同名油箱串线
		local hits, choices, owners, regNames, regLinked, rejected, softHits, keyHits = 0, {}, {}, {}, {}, 0, 0, 0
		local rejEx -- 拒绝样本: 第一条的名称 + 活值/容量 vs 存档值, 用来判断是「自己补满的漂移」还是「认错了箱」
		local prev = {}
		for _, e in ipairs(fuel) do
			if e.kind == "liquid" and type(e.tank) == "string" and prev[e.tank] == nil then prev[e.tank] = e end
		end
		local function valueMatches(value, savedValue)
			if not finite(value) or not finite(savedValue) then return false end
			-- 存档液量按两位小数序列化; 只容许舍入误差, 不用容量百分比放宽身份匹配。
			return math.abs(value - savedValue) <= 0.0051
		end
		-- 一次遍历登记项建立索引; 避免每个油箱候选重复扫描 tankR (O(油箱×登记项)).
		for r in pairs(tankR) do
			local name, t = rawget(r, "n"), rawget(r, "t")
			if type(name) == "string" and type(t) == "table" and tankC[t] then
				local set = regNames[name]
				if not set then set = {}; regNames[name] = set end
				set[t], regLinked[t] = true, true
			end
		end
		local function keyClaim(name, savedValue, savedOx) -- 非满/空油箱: 只按 key/登记关系，且必须唯一
			local found, best, bestN, bestMoved = nil, 4, 0, false
			for o in pairs(tankC) do
				if not (table.isfrozen and table.isfrozen(o)) then
					local keyHit, regHit = rawget(o, "key") == name, regNames[name] and regNames[name][o]
					local lc, lq = tget(o, "liquidCapacity"), tget(o, "liquid")
					if (keyHit or regHit) and finite(lc) and lc > 0 and finite(lq) then
						local slack = math.max(0.05, lc * 0.02)
						local amountOk = finite(savedValue) and savedValue >= 0
						local capOk = amountOk and savedValue <= lc + 1e-6 * (1 + lc)
						local nowOk = amountOk and lq <= savedValue + slack
						local oxOk = true
						if type(savedOx) == "number" and savedOx > 0 then
							local oc, oq = tget(o, "oxidiserCapacity"), tget(o, "oxidiser")
							oxOk = type(oc) == "number" and oc > 0 and type(oq) == "number" and savedOx <= oc + 1e-6 * (1 + oc) and oq <= savedOx + math.max(0.05, oc * 0.02)
						end
						if capOk and nowOk and oxOk then
							local score = (keyHit and 1 or 0) + (regHit and 2 or 0) -- 登记优先, key 兜底
							local pv = tankPrev[o]
							local moved = type(pv) == "number" and math.abs(lq - pv) > math.max(1e-4, lc * 0.002) -- 变过=活油箱, 模板不动
							if score < best then found, best, bestN, bestMoved = o, score, 1, moved
							elseif score == best then
								if moved and not bestMoved then found, bestMoved, bestN = o, true, 1
								elseif moved == bestMoved then bestN += 1 end
							end
						end
					end
				end
			end
			return found and bestN == 1 and found or nil
		end
		local regHits = 0
		local function regClaim(name) -- 登记项直接指向我飞机的这张油箱: 名字对上了就不按存档油量否决 (存档可能停在自己补满之前); 只认登记关系, 不认裸 key, 且必须唯一
			local found, n = nil, 0
			for o in pairs(tankC) do
				if regNames[name] and regNames[name][o] and not (table.isfrozen and table.isfrozen(o)) then
					local lc, lq = tget(o, "liquidCapacity"), tget(o, "liquid")
					if finite(lc) and lc > 0 and finite(lq) then n += 1; found = o end
				end
			end
			if n == 1 then regHits += 1; return found end
			return nil
		end
		local function softFull(name, savedValue, savedOx)
			local pe = prev[name]
			if not pe or not finite(savedValue) then return nil end
			local found
			for o in pairs(tankC) do
				if not (table.isfrozen and table.isfrozen(o)) then
					local keyHit, regHit = rawget(o, "key") == name, regNames[name] and regNames[name][o]
					if keyHit or regHit then
						local lc, lq = tget(o, "liquidCapacity"), tget(o, "liquid")
						if finite(lc) and lc > 0 and finite(lq) and finite(pe.g) and math.abs(lc - pe.g) <= 1e-6 * (1 + math.abs(pe.g)) then
							local band = tankBand(lc)
							local fullLiquid = lq >= lc - band and savedValue >= lc - band
							local fullOx = true
							if type(savedOx) == "number" and savedOx > 0 then
								local oc, oq = tget(o, "oxidiserCapacity"), tget(o, "oxidiser")
								local ob = type(oc) == "number" and oc > 0 and tankBand(oc) or nil
								fullOx = type(ob) == "number" and type(oq) == "number" and oq >= oc - ob and savedOx >= oc - ob
							end
							if fullLiquid and fullOx then
								if found then return nil end -- 多个同名/同容量候选: 不猜
								found = o
							end
						end
					end
				end
			end
			return found
		end
		local diag = {} -- 每个存档油箱一行: 名字=存档液体/氧化剂 名字候选几个 值符几个 选中没 -- 认不出来时靠这行定位, 不用再猜
		for name, saved in pairs(s.tanks) do
			local og = tankSave.orig[name] -- 游戏给的原始油量 (我们改表之前), 认领只按它匹配
			local sv1, sv2 = og and og[1] or saved[1], og and og[2] or saved[2]
			if type(saved) == "table" and finite(saved[1]) then
				local exact, exactLinked, exactReg, fallback = {}, {}, {}, {}
local nKey, nVal, exVal, candList = 0, 0, nil, {}
				for o in pairs(tankC) do
					if not (table.isfrozen and table.isfrozen(o)) then
						local lq, lc = tget(o, "liquid"), tget(o, "liquidCapacity")
						local oq, oc = tget(o, "oxidiser"), tget(o, "oxidiserCapacity")
						local valueHit = valueMatches(lq, sv1) and (type(sv2) ~= "number" or sv2 <= 0 or valueMatches(oq, sv2))
						if (#candList < 3) and (keyHit or regHit) and finite(lq) then candList[#candList + 1] = `{string.format("%.4g", lq)}/{finite(lc) and string.format("%.4g", lc) or "-"}@{tostring(rawget(o, "key"))}` end
						local keyHit = rawget(o, "key") == name
						local regHit = regNames[name] and regNames[name][o]
						if (keyHit or regHit) and not valueHit then
							rejected += 1
							if not rejEx then rejEx = `{tostring(name)} 活 {string.format("%.4g", lq or -1)}/{string.format("%.4g", lc or -1)} 存档 {string.format("%.4g", sv1)}` end
						end
						-- 名称/登记关系不能越过存档数值; 先验量, 再用名字消歧。
						nKey += (keyHit or regHit) and 1 or 0; nVal += 1; if not exVal then exVal = string.format("%.4g", lq or -1) end
						if valueHit then
							if finite(lc) and lc > 0 then fallback[#fallback + 1] = o end
							if regHit then exactReg[#exactReg + 1] = o end
							if keyHit then
								exact[#exact + 1] = o
								if regLinked[o] then exactLinked[#exactLinked + 1] = o end
							end
						end
					end
				end
				local matches = fallback
				if #exactLinked > 0 then matches = exactLinked
				elseif #exactReg > 0 then matches = exactReg
				elseif #exact > 0 then matches = exact end
				if #matches == 0 then
					local soft = softFull(name, sv1, sv2)
					if soft then matches = { soft }; softHits += 1
					else
						local key = keyClaim(name, sv1, sv2)
						if not key and #fuel == 0 then -- 只在「一颗钉都没有」时按登记认领: 不会顶掉已经认好的钉子
							local rg = regClaim(name)
							if rg then matches = { rg } end
						end
						if key then matches = { key }; keyHits += 1 end
					end
				end
				if #matches == 1 then choices[name] = matches[1]; owners[matches[1]] = (owners[matches[1]] or 0) + 1 end
				if #diag < 10 then diag[#diag + 1] = `{tostring(name)}={string.format("%.4g", sv1)}/{type(sv2) == "number" and string.format("%.4g", sv2) or "-"} 名候{nKey} 值符{nVal}{exVal and ("(活" .. exVal .. ")") or ""}{#candList > 0 and (" 候选[" .. table.concat(candList, " ") .. "]") or ""} {#matches == 1 and "选中" or (#matches == 0 and "没" or "多个")}` end
			end
		end
		-- 每张存档对应的油箱只能保留当前唯一匹配的对象。飞机换代或油箱表重建时,
		-- 先解除旧对象的所有字段钉子; 否则同名的新对象会被 pin() 的去重逻辑挡掉,
		-- 旧对象还会继续被补满, 造成「开关开着但当前飞机不补油」。
		local stalePins, keepPins = 0, 0
		for i = #fuel, 1, -1 do
			local e = fuel[i]
			local selected = choices[e.tank]
			-- 本轮没认出来 (存档数值对不上), 但这张表还在候选里、名字也没变: 留着。
			-- 不这样的话自己补满造成的漂移会让钉子每十几秒被拆一次, 无限油等于一直关着。
			local keep = selected == nil and tankC[e.t] == true and not (table.isfrozen and table.isfrozen(e.t))
				and (rawget(e.t, "key") == e.tank or (regNames[e.tank] and regNames[e.tank][e.t])
					or (finite(e.g) and math.abs((tget(e.t, "liquidCapacity") or -1) - e.g) <= 1e-6 * (1 + math.abs(e.g))))
			if keep then keepPins += 1 end
			if not keep and (not selected or owners[selected] ~= 1 or e.t ~= selected) then
				if held[e.t] and held[e.t][e.k] ~= nil then
					holdKeyOff(e.t, e.k)
				end
				table.remove(fuel, i)
				stalePins += 1
			end
		end
		local linkT = {}
		for name, o in pairs(choices) do
			if owners[o] == 1 then
				local lq, lc, oq = tget(o, "liquid"), tget(o, "liquidCapacity"), tget(o, "oxidiser")
				local sv1 = tankSave.orig[name] and tankSave.orig[name][1] or nil
				-- 活表读数跟存档差 10 倍以上 = 钉错表了 (真机 wing:1 活表 150 / 存档 49804): 这种钉不许写, 写进去就是把质量放大几百倍, 飞机倒
				if sv1 and sv1 > 0 and (lq > sv1 * 10 or lq * 10 < sv1) then
					if not tankSave.mis[name] then tankSave.mis[name] = true end
				end
				if finite(lq) and finite(lc) and lc > 0 then
					linkT[o] = name
					pin(o, "liquid", `油箱.{name}.liquid`, lc, name, "liquid")
					tankSave.cap[name] = lc
					hits += 1
					local oc = tget(o, "oxidiserCapacity")
					-- 氧化剂 (RCS/火箭推进剂) 灌满到容量(与首版一致): RCS 才是无限; 若灌满引起抬头/失速, 用「不扣」模式(保持在开启那刻油量)即不会掉也不改质量.
					if finite(oq) and finite(oc) and oc > 0 then pin(o, "oxidiser", `油箱.{name}.oxidiser`, oc, name, "oxidiser"); hits += 1 end
					tankSave.capOx[name] = oc
				end
			end
		end
		for o in pairs(tankR) do
			local t = rawget(o, "t")
			local nm = t and linkT[t]
			if nm and rawget(o, "n") == nm and not (table.isfrozen and table.isfrozen(o)) then
				local lc, lq, g, k = tget(t, "liquidCapacity"), tget(t, "liquid"), rawget(o, "g"), rawget(o, "k")
				local score = type(g) == "number" and type(lq) == "number" and math.abs(g - lq) or math.huge
				if finite(lc) and lc > 0 and finite(lq) and finite(g) and score <= 0.01 + 1e-3 * lc then
					pin(o, "g", `油箱.{nm}.g`, lc, nm, "g", score)
					hits += 1
					if type(k) == "number" and k >= 0 and k <= 1 and math.abs(k - lq / lc) <= 1e-3 then pin(o, "k", `油箱.{nm}.k`, 1, nm, "k", score); hits += 1 end
				end
			end
		end
		if stalePins > 0 and #notes < 20 and (stalePins ~= lastRel.n or os.clock() - lastRel.at > 10) then
			lastRel.n, lastRel.at = stalePins, os.clock()
			notes[#notes + 1] = `存档认领: 释放 {stalePins} 个不属于当前存档油箱的旧钉子`
			if keepPins > 0 and #notes < 20 then notes[#notes + 1] = `存档认领: 保留 {keepPins} 个钉子 (本轮没认出, 表还在)` end
		end
		local missing, missingNames = 0, {}
		for name, saved in pairs(s.tanks) do
			if type(saved) == "table" and type(saved[1]) == "number" then
				local selected = choices[name]
				if not selected or owners[selected] ~= 1 then
					missing += 1
					if #missingNames < 6 then
						local liquid = string.format("%.4g", saved[1])
						local oxidiser = type(saved[2]) == "number" and string.format("%.4g", saved[2]) or tostring(saved[2])
						missingNames[#missingNames + 1] = `{tostring(name)}={liquid}/{oxidiser}`
					end
				end
			end
		end
		table.sort(missingNames)
		tankMissing = missing
		tankAll = 0
		for _, saved in pairs(s.tanks) do if type(saved) == "table" and type(saved[1]) == "number" then tankAll += 1 end end
		local dline = #diag > 0 and table.concat(diag, " | ") or ""
		if dline ~= tankDiag then -- 每个存档油箱: 存档值 / 名字对上的候选 / 选中没; 变了才写一行, 日志不被刷
			tankDiag = dline
			if dline ~= "" and #notes < 20 then notes[#notes + 1] = "  油箱明细: " .. dline end
		end
		if missing == 0 then
			tankRetryAt, tankStale, tankNoNew = -1e9, false, 0
		else
			tankStale = true -- 首轮/分帧扫描仍有漏认: 保留待重扫状态, 不因扫描完成而静默等 180 秒
			local now = os.clock()
			if now >= tankRetryAt then
				local wait = TANK_RETRY
				if tankNoNew >= 2 then wait = math.min(TANK_RETRY * 2 ^ (tankNoNew - 1), TANK_RETRY_MAX) end
				if #fuel == 0 and hits == 0 then wait = 0.25 end -- 一颗钉都没钉上 = 补油等于关着: 别退避几十秒, 每 2 秒重试
				tankRetryAt = now + wait
				local detail = #missingNames > 0 and (" (" .. table.concat(missingNames, ", ") .. (missing > #missingNames and ` …另有 {missing - #missingNames} 个` or "") .. ")") or ""
				if #notes < 20 then
					notes[#notes + 1] = `存档认领: {missing} 个油箱未匹配{detail}, {wait}s 后重扫 GC`
					if F.pfuel and #fuel > 0 then notes[#notes + 1] = `注意: 补满只钉上 {#fuel} 颗钉, {missing} 个油箱没认出来 -- 重量堆在已钉的油箱上, 重心会偏` end
				end
			end
		end
		if rejected > 0 and #notes < 20 and (rejected ~= lastRej.n or os.clock() - lastRej.at > 10) then -- 每秒重复的同一条只写一次, 日志别被它刷爆
			lastRej.n, lastRej.at = rejected, os.clock()
			notes[#notes + 1] = `存档认领: 拒绝 {rejected} 个名称/登记相符但油量不符的候选{rejEx and (" (例 " .. rejEx .. ")") or ""}`
		end
		if softHits > 0 and #notes < 20 then notes[#notes + 1] = `存档认领: 接受 {softHits} 个满油漂移的旧油箱` end
		if keyHits > 0 and #notes < 20 then notes[#notes + 1] = `存档认领: 按 key 认领 {keyHits} 个非满油箱` end
		if regHits > 0 and #notes < 20 then notes[#notes + 1] = `存档认领: 按登记认领 {regHits} 个油量与存档不符的油箱 (登记项指向自机)` end
		for o in pairs(tankC) do local ok, v = pcall(tget, o, "liquid"); if ok and type(v) == "number" then tankPrev[o] = v end end
		tankHits += hits
		return hits
	end
	local function tankWalk() -- 143: 取一份 GC 名单, 交给 tankStep 分帧过 (不再一口气翻完)
		if tankJob or not getgc then return end
		local ok, gc = pcall(getgc, true)
		local more = true -- true 这份里一张油箱表都没有, 才去看 false 那份 (真机上 false 那份 70 万个对象里一张表都没有)
		if not ok or type(gc) ~= "table" then
			ok, gc = pcall(getgc, false)
			more = false
		end
		if not ok or type(gc) ~= "table" then return end
		local job = { lists = { gc }, li = 1, k = nil, more = more }
		ownTbl[job] = true
		tankJob = job
		tankWalks += 1
	end
	local function tankStep(now) -- 143: 每帧过一小段: 收下「油箱表」和「登记项」
		local retryDue = now >= tankRetryAt
		if F.pfuel and snap and not tankJob and ((tankStale and (tankAt < 0 or retryDue)) or now - tankAt > TANK_EVERY) then tankWalk() end
		local j = tankJob
		if not j then return end
		local t0, c = os.clock(), 0
		local step, budget = TANK_STEP, TANK_BUDGET
		if #fuel == 0 then step, budget = TANK_STEP * 8, TANK_BUDGET * 8 end -- 一颗钉都没有: 宁可卡一帧也要先把油箱扫出来
		while j.li <= #j.lists do
			local ok, k, v = pcall(next, j.lists[j.li], j.k)
			if not ok or k == nil then j.li, j.k = j.li + 1, nil -- 这份走完了 / 出了错: 下一份
			else
				j.k = k
				c += 1
				local o = type(v) == "table" and v or (type(k) == "table" and k or nil)
				if o then
					local lq, lc = rawget(o, "liquid"), rawget(o, "liquidCapacity")
					if type(lq) == "number" and type(lc) == "number" then tankC[o] = true
					elseif type(rawget(o, "g")) == "number" and type(rawget(o, "n")) == "string" and type(rawget(o, "t")) == "table" then
						tankR[o] = true
						local tank = rawget(o, "t") -- 登记项指向的油箱表也收进来: 有些飞机的油箱只从登记项可达
						if type(rawget(tank, "liquid")) == "number" and type(rawget(tank, "liquidCapacity")) == "number" then tankC[tank] = true end
					end
				end
				if c >= step or (c % 512 == 0 and os.clock() - t0 > budget) then break end
			end
		end
		if j.li > #j.lists then
			local n = 0
			for _ in pairs(tankC) do n += 1 end
			if n > tankN then tankNoNew = 0 else tankNoNew += 1 end
			tankN = n
			if n == 0 and j.more then
				local ok, gc = pcall(getgc, false)
				if ok and type(gc) == "table" then j.lists, j.li, j.k, j.more = { gc }, 1, nil, false; return end
			end
			tankJob, tankAt, tankStale = nil, now, false
			if snap and F.pfuel then claimTanks(snap) end -- 走完就认: 不用等下一次存档
			if #notes < 20 then notes[#notes + 1] = `油箱候选: 第 {tankWalks} 遍走完, 油箱表 {n} 张` end
		end
	end
	local function bstr(b) -- 绑定 → 短字 (备注用; 给界面看的 bname 在后面)
		if not b then return "-" end
		if b.cf then return `C:{tostring(b.vk)}` end
		if b.vk then return `V:{tostring(b.vk)}` end
		if b.rk then return `表9:{tostring(b.rk)}` end
		return table.concat(b, "/")
	end
	local function gcFind(s, outer, why) -- 存档那一刻在 GC 里找: 状态表 (位置或时钟对得上存档, 速度/姿态再逐项对) 和油箱表 (按 liquid / liquidCapacity 认)
		scanN += 1
		lastFind, lastScan = os.clock(), os.clock()
		if #notes > 24 then table.clear(notes) end
		local lists, nFalse, nTrue = {}, 0, 0
		for i = 1, 2 do -- 执行器对 getgc 的参数约定不统一 (log-3 只扫 false 时一张表都没有), 两份都扫, 按身份去重
			local ok, gc = pcall(getgc, i == 2)
			if ok and type(gc) == "table" then
				lists[#lists + 1] = gc
				if i == 1 then nFalse = #gc else nTrue = #gc end
			end
		end
		if #lists == 0 then sumNote = `认领#{scanN}: getgc 不可用`; return end
		local tk, skip, tankName = {}, { [s] = true }, {}
		if outer then skip[outer] = true end
		skip[rawget(s, "tanks")], skip[rawget(s, "r")], skip[rawget(s, "levels")] = true, true, true
		for k, t in pairs(s.tanks) do
			skip[t] = true
			if type(k) == "string" and type(t) == "table" and type(t[1]) == "number" then tankName[k] = t[1] end
			if type(t) == "table" and type(t[1]) == "number" then tk[#tk + 1] = { k = k, amt = t[1] } end -- 存档的油箱 = {liquid, 氧化剂}: 容量在油箱表自己的 liquidCapacity
		end
		cands = {}
		local hits, seen = 0, {}
		local nT, nF, nU, nH, nB, nZ, nDup, nFrz, nSkip, nSt, nTk, nFace, nPos, nMot, nAer, nTkT, nLink, nReg = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		local linked, tankL, reg, unl = {}, {}, {}, {} -- 认领到的油箱表 → 存档里的油箱名 / 它们的列表 / 登记项 {g, k, n, t} / 没认上的油箱表

		local sv = math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
		local mvOn = sv > 1 -- 速度不是 0 才按「速度 + 姿态」找表 (0 到处都是, 认谁都不对)
		local r1, r5, r9 = s.r[1], s.r[5], s.r[9] -- 姿态只比 RightVector.X / UpVector.Y / LookVector.Z 三个分量
		local ex, ey, ez, ec = 1e-6 * (1 + math.abs(s.x)), 1e-6 * (1 + math.abs(s.y)), 1e-6 * (1 + math.abs(s.z)), 1e-6 * (1 + math.abs(s.clock))
		local bufLen = {}
		skip[tk], skip[skip], skip[seen], skip[notes], skip[lists], skip[bufLen], skip[cands], skip[fuel], skip[FMKEYS], skip[liveT], skip[liveOf], skip[linked], skip[tankL], skip[reg], skip[unl] = true, true, true, true, true, true, true, true, true, true, true, true, true, true, true
		local tFalse, tTrue = 0, 0 -- 两份列表各自的表数 (下面的 nT 是去重后的合计)
		for li, gc in ipairs(lists) do
			for _, o in next, gc do -- 不用 ipairs: 执行器给的列表中间可能有洞
				local to = type(o)
				if to == "table" then
					if li == 1 then tFalse += 1 else tTrue += 1 end
					if seen[o] then nDup += 1
					else
						seen[o] = true
						nT += 1
						if skip[o] or ownTbl[o] then nSkip += 1
						else
							local frz = not not (table.isfrozen and table.isfrozen(o))
							if frz then nFrz += 1 end
							local ck, cn, ck1, ckN = nil, 0, nil, nil
							if rawget(o, "clock") == s.clock then ck = "clock" end -- 时钟键优先; 别的键名只在时钟不是 0 且按值找; 多个键都等于时钟时只认 clock / time
							local kx, ky, kz, pv, tn, cnt, fm, mv, mr = nil, nil, nil, 0, nil, 0, 0, nil, nil
							for k, v in next, o do
								cnt += 1
								local tv = type(v)
								if tv == "number" then
									if FMKEYS[k] then fm += 1 end
									if not kx and math.abs(v - s.x) <= ex then kx = k elseif not ky and math.abs(v - s.y) <= ey then ky = k elseif not kz and math.abs(v - s.z) <= ez then kz = k end
									if not ck and s.clock ~= 0 and math.abs(v - s.clock) <= ec then
										cn += 1
										ck1 = ck1 or k
										if k == "clock" or k == "time" then ckN = k end
									end
								elseif tv == "table" then
									if tankName[k] then tn = v end
									if pv == 0 and getmetatable(v) then pv = vecPos(v, s) end
								elseif tv ~= "string" and tv ~= "boolean" then
									local ty = typeof(v)
									if ty == "Vector3" then
										if pv == 0 then pv = vecPos(v, s) end
										if mvOn and not mv and near(v.X, s.vx) and near(v.Y, s.vy) and near(v.Z, s.vz) then mv = k end
									elseif ty == "CFrame" then
										if pv == 0 then pv = vecPos(v, s) end
										if mvOn and not mr and near(v.RightVector.X, r1) and near(v.UpVector.Y, r5) and near(v.LookVector.Z, -r9) then mr = k end
									end
								end
							end
							if not ck then ck = cn == 1 and ck1 or ckN end
							local g1 = not frz and (ck or pv == 1 or (kx and ky and kz and kx ~= ky and ky ~= kz and kx ~= kz)) -- 位置或时钟对得上存档
							local g2 = not frz and not g1 and mvOn and mv and mr -- 位置对不上 (换了坐标系) 但速度 + 姿态对得上
							local aero = fm >= 5 and ck -- 气动表: 八个气动键至少五个, 时钟对得上存档
							if aero then
								local al, sp, ax, az = rawget(o, "altitude"), rawget(o, "speed"), rawget(o, "x"), rawget(o, "z")
								local mine = (type(al) == "number" and type(s.altitude) == "number" and math.abs(al - s.altitude) <= 0.05 + 1e-4 * math.abs(s.altitude)) -- 存档的高度可能舍过
									or (type(sp) == "number" and sv > 5 and math.abs(sp / sv - 1) < 0.02)
									or (type(ax) == "number" and type(az) == "number" and near(ax, s.x) and near(az, s.z))
								if mine and not frz then
									cands[#cands + 1] = { t = o, b = bindAero(o, s, ck), src = "气动", clock = o[ck], sp = sp, bk = rawget(o, "bank") }
									nAer += 1
									if nAer <= 3 then notes[#notes + 1] = `认领#{scanN}: 气动候选: {shape(o)}` end
								elseif nAer <= 3 then
									nAer += 1
									notes[#notes + 1] = `认领#{scanN}: 气动表(不是本机? 高度/速度/xz 对不上{(frz and " 冻结" or "")}): {shape(o)}`
								end
							elseif g1 or g2 then
								local b = bind(o, s)
								local src = (g1 and b.pos and (b.vel or b.ang or b.rot) and "位置") or (g2 and b.vel and b.rot and "运动")
								if src then
									b.ck = ck
									local c = { t = o, b = b, src = src, clock = ck and o[ck] or nil }
									if b.pos then c.px, c.py, c.pz = get3(o, b.pos) end
									if b.vel then c.vx, c.vy, c.vz = get3(o, b.vel) end
									if b.rot then c.rs = rotSig(o, b.rot) end
									cands[#cands + 1] = c
									if src == "位置" then nPos += 1 else nMot += 1 end
									if nPos + nMot <= 8 then notes[#notes + 1] = `认领#{scanN}: {src}候选: {shape(o)}` end
								elseif nSt < 6 then
									nSt += 1
									notes[#notes + 1] = `认领#{scanN}: 状态表(对不上 位置={bstr(b.pos)} 速度={bstr(b.vel)} 角速={bstr(b.ang)} 姿态={bstr(b.rot)}): {shape(o)}`
								end
							end
							local lq, lc = rawget(o, "liquid"), rawget(o, "liquidCapacity")
							if type(lq) == "number" and type(lc) == "number" then -- 油箱表: 自己的 liquid / liquidCapacity 就是油量和容量
								nTkT += 1
								local hit, matchN, d = nil, 0, 1
								for i = 1, #tk do
									if tk[i].amt > 0 then
										local dd = math.abs(lq - tk[i].amt)
										if dd <= 0.0051 then hit, matchN = tk[i], matchN + 1 -- 存档液量按两位小数序列化
										elseif dd / tk[i].amt < d then d = dd / tk[i].amt end
									end
								end
								if matchN ~= 1 then hit = nil end -- 多个存档油箱数值相同: 不凭 pairs 顺序猜归属
								local tkey = rawget(o, "key")
								local savedAmount = type(tkey) == "string" and tankName[tkey] or nil
								if not hit and type(savedAmount) == "number" and savedAmount <= 0 and math.abs(lq) <= 0.0051 then hit = { k = tkey, amt = 0 } -- 仅真正空油箱可用名称回退
								end
								if hit and not frz then
									if not linked[o] then linked[o] = hit.k; tankL[#tankL + 1] = o; nLink += 1 end
								elseif #unl < 60 then
									unl[#unl + 1] = { o = o, d = d, frz = frz } -- 没认上的: 离存档里的数最近的排前面, 扫描完再打进备注
								end
							end
							local rg, rk, rt = rawget(o, "g"), rawget(o, "k"), rawget(o, "t")
							if type(rg) == "number" and type(rt) == "table" and type(rawget(o, "n")) == "string" then -- 登记项: {g 余量, k 比例, n 名字, t 油箱表}
								nReg += 1
								reg[#reg + 1] = { o = o, g = rg, k = rk, t = rt, frz = frz }
								if not frz and not linked[rt] and type(rawget(rt, "liquid")) == "number" and type(rawget(rt, "liquidCapacity")) == "number" then
									for i = 1, #tk do if tk[i].amt > 0 and math.abs(rg - tk[i].amt) <= 0.0051 then linked[rt] = tk[i].k; tankL[#tankL + 1] = rt; nLink += 1; break end end
								end
							end
							if tn and nTk < 3 then nTk += 1; notes[#notes + 1] = `认领#{scanN}: 油箱名键 → {shape(tn)}` end
							if not g1 and not g2 and not aero and nFace < 3 and cnt >= 6 then -- 键名跟存档不一样、值也对不上的活表: 靠门面键把它揪出来
								local d = 0
								for i = 1, #DKEYS do if rawget(o, DKEYS[i]) ~= nil then d += 1 end end
								if d >= 3 then
									nFace += 1
									notes[#notes + 1] = `认领#{scanN}: 门面键 {d}/10: {shape(o)}`
									local tv = rawget(o, "tanks")
									if type(tv) == "table" and nTk < 5 then
										local m = 0
										for k2, v2 in next, tv do
											m += 1
											if m > 2 then break end
											nTk += 1
											notes[#notes + 1] = `认领#{scanN}:   tanks.{tostring(k2)}: {type(v2) == "table" and shape(v2) or typeof(v2)}`
										end
									end
								end
							end
						end
					end
				elseif to == "function" then nF += 1
				elseif to == "userdata" then nU += 1
				elseif to == "thread" then nH += 1
				elseif to == "buffer" then
					nB += 1
					if buffer and buffer.len then local l = buffer.len(o); bufLen[l] = (bufLen[l] or 0) + 1 end
				else nZ += 1 end
			end
		end
		local tnote = {} -- 油箱的备注排在最前面: 状态候选的备注多, dump 只打前 18 条
		if #unl > 0 then
			table.sort(unl, function(a, b)
				if a.d ~= b.d then return a.d < b.d end
				local ka, kb = tostring(rawget(a.o, "key")), tostring(rawget(b.o, "key"))
				if ka ~= kb then return ka < kb end
				return rawget(a.o, "liquid") < rawget(b.o, "liquid")
			end)
			for i = 1, math.min(#unl, 8) do
				local o, u = unl[i].o, unl[i]
				tnote[#tnote + 1] = `认领#{scanN}: 油箱表(没认{(u.frz and " 冻结" or "")}) key={tostring(rawget(o, "key"))} liquid={rawget(o, "liquid")}/{rawget(o, "liquidCapacity")} oxidiser={tostring(rawget(o, "oxidiser"))}/{tostring(rawget(o, "oxidiserCapacity"))} mixture={tostring(rawget(o, "mixture"))} system={tostring(rawget(o, "system"))}{(u.d < 1 and string.format(" 差 %.1f%%", u.d * 100) or "")}`
			end
			if #unl > 8 then tnote[#tnote + 1] = `认领#{scanN}: 油箱表(没认) …另有 {#unl - 8} 张` end
		end
		for i = 1, #tankL do -- 认领到的油箱表: 各自钉到自己的容量
			local o = tankL[i]
			local lc, oq, oc = rawget(o, "liquidCapacity"), rawget(o, "oxidiser"), rawget(o, "oxidiserCapacity")
			if type(lc) == "number" and lc > 0 then
				pin(o, "liquid", `油箱.{linked[o]}.liquid`, lc, linked[o], "liquid")
				if type(oq) == "number" and type(oc) == "number" and oc > 0 then pin(o, "oxidiser", `油箱.{linked[o]}.oxidiser`, oc, linked[o], "oxidiser") end
				hits += 1
				if #tnote < 16 then tnote[#tnote + 1] = `认领#{scanN}: 油箱 {linked[o]} liquid={rawget(o, "liquid")} → {lc}; oxidiser={tostring(oq)}/{tostring(oc)}` end
			end
		end
		for i = 1, #reg do -- 登记项指向已认领的油箱表: g 钉到容量, k 是比例 (0~1) 就钉到 1
			local e = reg[i]
			local nm = linked[e.t]
			if nm and e.n == nm and not e.frz then
				local lc, lq = rawget(e.t, "liquidCapacity"), rawget(e.t, "liquid")
				local score = type(e.g) == "number" and type(lq) == "number" and math.abs(e.g - lq) or math.huge
				if type(lc) == "number" and lc > 0 and type(lq) == "number" and score <= 0.01 + 1e-3 * lc then
					pin(e.o, "g", `油箱.{nm}.g`, lc, nm, "g", score)
					if type(e.k) == "number" and e.k >= 0 and e.k <= 1 and math.abs(e.k - lq / lc) <= 1e-3 then pin(e.o, "k", `油箱.{nm}.k`, 1, nm, "k", score) end
					hits += 1
				elseif #tnote < 20 then
					tnote[#tnote + 1] = `认领#{scanN}: 登记项(没钉) n={e.n} g={e.g} k={tostring(e.k)} 表 liquid={tostring(rawget(e.t, "liquid"))}/{tostring(rawget(e.t, "liquidCapacity"))}`
				end
			end
		end
		for i = #tnote, 1, -1 do table.insert(notes, 1, tnote[i]) end
		local bl = {}
		for l, n in pairs(bufLen) do bl[#bl + 1] = { l = l, n = n } end
		table.sort(bl, function(a, b) return a.n > b.n end)
		local bs = {}
		for i = 1, math.min(#bl, 4) do bs[#bs + 1] = `{bl[i].l}字节×{bl[i].n}` end
		sumNote = `认领#{scanN} [{tostring(why)}]: GC false={nFalse}(表 {tFalse}) true={nTrue}(表 {tTrue}) (表 {nT} / 函数 {nF} / userdata {nU} / 线程 {nH} / buffer {nB} [{table.concat(bs, " ")}] / 其他 {nZ}; 冻结表 {nFrz} / 重复 {nDup} / 自家或存档 {nSkip}), 状态候选 {#cands} (位置 {nPos} / 运动 {nMot} / 气动 {nAer}), 油箱表 {nTkT} 张 (认领 {nLink} / 没认 {#unl} / 登记 {nReg}), 油箱命中 {hits} 处, 钉 {#fuel} 个`
		resetWhy = nil
		candsAt = os.clock()
	end
	local function ours(e, s) -- 存档这一刻这张活表还是不是本机的: 时钟 / 位置 / 速度+姿态 有一项对得上就算
		local b, t = e.b, e.t
		local slack = 0.5 + 0.1 * math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
		if b.ck then local v = rawget(t, b.ck); return type(v) == "number" and math.abs(v - s.clock) <= 0.25 end
		if b.pos then local x, y, z = get3(t, b.pos); return math.abs(x - s.x) <= slack and math.abs(y - s.y) <= slack and math.abs(z - s.z) <= slack end
		if b.vel and b.rot then local x, y, z = get3(t, b.vel); return math.abs(x - s.vx) <= slack and math.abs(y - s.vy) <= slack and math.abs(z - s.vz) <= slack and rotNear(t, b.rot, s) end
		return true
	end
	local function onInvoke(self, _, a, b, c) -- CargoRemote:InvokeServer("flight", "save"|"clear"|"resume", …)
		if self.Name ~= "CargoRemote" or a ~= "flight" then return end
		if b == "save" then
			local s = c and c.state
			if not isState(s) then return end
			tankSave.orig = {} -- 本份存档里游戏给的原始油量 (我们改之前的), 认领只按它匹配, 免得拿自己写进去的数去对
			snap = s
			-- 存档表就是客户端发给服务端的那张表 (钩子先跑, 改完再放行), 所以直接把它抬上去: 不依赖 GC 里认没认出活油箱
			if (F.pfuel or F.pfuelHold) and type(s.tanks) == "table" then
				local did = 0
				for name, t in pairs(s.tanks) do
					if type(t) == "table" and type(t[1]) == "number" then
						local mis = tankSave.mis[name]
						local see = tankSave.see[name]
						if not see or t[1] > see then see = t[1]; tankSave.see[name] = see end -- 这份存档里见过的最高液位: 补满只补到它, 不补到表上的容量
						local mx = tankSave.max[name]
						if t[1] > 0 and (not mx or t[1] > mx) then mx = t[1]; tankSave.max[name] = mx end -- 空箱子第一次见到时别把 0 当容量, 否则这只永远补不上、又跟对面配不平
						if not tankSave.hold[name] then tankSave.hold[name] = t[1] end
						tankSave.orig[name] = { t[1], t[2] }
						local capT = tankSave.cap[name] or ((mx and mx > 0) and mx or nil)
						-- 表容量只在跟存档见过的最高液位同一量级时才采用: 真机 wing:1 表容量 49804, 存档液位一直在 499 上下, 按容量补 = 油量翻 100 倍, 质量一边倒, 飞机直接倒. 容量是猜的, 见过的是事实.
						if capT and see and see > 0 and capT > see * 1.02 then -- 补满只补到「这份存档里见过的最高液位」: 表容量(49804)比见过的(499.5)大 100 倍, 按容量补 = 油量翻 100 倍, 质量一边倒, 飞机直接倒
							if not tankSave.capWarn then tankSave.capWarn = true; notes[#notes + 1] = `补满: {tostring(name)} 表容量 {string.format("%.4g", capT)} 与存档液位 {string.format("%.4g", see)} 差太多, 不采用 (按见过的最高液位补)` end
							capT = see
						end
						local target = F.pfuelHold and tankSave.hold[name] or capT
						if not mis and target and t[1] < target - 0.05 then
							if not tankSave.ex then tankSave.ex = `{tostring(name)} {string.format("%.4g", t[1])}→{string.format("%.4g", target)}` end
							t[1] = target
							did += 1
						end
						local oc = tankSave.capOx[name]
						local osee = tankSave.seeOx[name] -- 氧化剂自己见过的最高值, 只做诊断: 氧化剂按它自己的容量补满, 不拿液位当上限 (以前借液位的 see, 781.3 的氧化剂被压到 297.06, 混合比只剩一半 = 用户说的「补一半」)
						if type(t[2]) == "number" and (not osee or t[2] > osee) then osee = t[2]; tankSave.seeOx[name] = osee end
						if oc and type(t[2]) == "number" and t[2] < oc - 0.05 then t[2] = oc; did += 1 end
					end
				end
				if did > 0 then tankSave.n += did end
			end
			if F.pguard and s.airborne and guardWake then pcall(guardWake) end
			if #liveT > 0 then -- 存档这一刻跟存档对不上的活表: 换飞机 / 重生过了, 丢掉, 下次存档重找
				local n, sv = 0, math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
				for i = #liveT, 1, -1 do
					local e = liveT[i]
					if ours(e, s) then
						if e.b.spd and sv > 5 then -- 气动表: 速度单位按存档再对一次
							local v = rawget(e.t, e.b.spd)
							if type(v) == "number" and v / sv > 0.05 and v / sv < 20 then e.b.spdK = v / sv end
						end
						if e.b.bank then local gb, gp = geoAtt(s.r, s.x, s.y, s.z); calib(e.b, e.t, gb, gp, `认领#{scanN} 气动表`) end
					else
						liveOf[e.t] = nil
						table.remove(liveT, i)
						n += 1
					end
				end
				if n > 0 then notes[#notes + 1] = `认领#{scanN}: 丢掉 {n} 张跟存档对不上的活表`; fails, lastFind, resetWhy = 0, -1e9, "换表" end
			end
			if F.pfuel then -- 143: 每次存档都认一遍 (钉子对得上时走快速通道, 不扫候选)
				local hits = claimTanks(s)
				if hits > 0 and tankHits == hits and #notes < 20 then notes[#notes + 1] = `存档认领: 油箱 {hits} 处 (候选 {tankN} 张 / 走了 {tankWalks} 遍 / 钉 {#fuel})` end
			end
			local want = needLive() or armed or (F.pbind and snap and snap.airborne == true) -- 后台秒绑: 开了就在天上自动找活表 (整遍 GC 扫描会掉帧, 默认关)
			if not want or #liveT > 0 then fails = 0 end
			if os.clock() - lastFind > 5 + math.min(fails, 6) * 30 and os.clock() - lastScan > 2 and want and #liveT == 0 then -- 活表 (加速 / 减速 / 横移 / 翻滚要用的镜像表) 还得整遍扫 GC: 只在按了飞行按钮、还没认到时才扫
				fails += 1
				armed = false
				local ok, err = pcall(gcFind, s, c, resetWhy or "到点")
				if not ok then sumNote = `认领#{scanN}: 出错 {tostring(err)}` end
			end
		elseif b == "clear" or b == "resume" then -- 这一趟飞行结束或要换新表: 旧表和钉住的油量一起作废
			snap, cands, fails, lastFind, resetWhy = nil, nil, 0, -1e9, b
			table.clear(liveT); table.clear(liveOf)
			for i = #fuel, 1, -1 do holdOff(fuel[i].t) end
			table.clear(fuel)
			tankRetryAt, tankNoNew = -1e9, 0
			tankStale = true -- 143: 新飞机可能换一批油箱表: 下一步重走一遍候选 (分帧, 不卡)
		end
	end
	-- 155 加/减速 = 打真实输入。弃用写速度 (135 真机: 模拟器每帧算出来, 写进去就被盖) 和挪位置
	--   (155 真机原话「挪位置也没用啊只在摄像机里变」) —— 那都是输出, 不是输入。
	--   主: VIM 按住游戏里的油门键 (键名可改: Selfblox.json 里写字符串键 ackey / deckey, 默认 W / S);
	--   辅: 活表油门字段拉满/归零 (量程 0..1, 存档样张), 按住钉住、松开回到按之前的值。
	S.ackey, S.deckey = opt("ackey", "W"), opt("deckey", "S") -- 155: 键名走存档 (不认识的键名下面 pcall 兜底回 W/S)
	local thrK = { down = nil, at = 0, pre = nil }
	local function thrIn(sgn)
		local now = os.clock()
		if not thrK.A then
			local okA, a = pcall(function() return Enum.KeyCode[S.ackey or "W"] end)
			local okD, d = pcall(function() return Enum.KeyCode[S.deckey or "S"] end)
			thrK.A, thrK.D = (okA and a) or Enum.KeyCode.W, (okD and d) or Enum.KeyCode.S
		end
		local want = if sgn > 0 then thrK.A elseif sgn < 0 then thrK.D else nil
		local function thrPin(v) -- 活表油门字段: 只认键名就叫 throttle 的 (值对上的别的键不碰, 免得错绑)
			for i = 1, #liveT do
				local e = liveT[i]
				if e.b.thr == "throttle" and not e.b.cam then pcall(rawset, e.t, "throttle", v) end
			end
		end
		if want ~= thrK.down then
			if thrK.down then
				pcall(function() VIM:SendKeyEvent(false, thrK.down, false, game) end) -- 抬键 (不抬就卡键)
				if thrK.pre ~= nil then thrPin(thrK.pre) end -- 油门回到按之前: 按住 = 瞬时, 松开 = 复原
			else
				thrK.pre = snap and snap.throttle or nil
				if want then thrPin(if sgn > 0 then 1 else 0) end
			end
			thrK.down, thrK.at = want, now
			if want then pcall(function() VIM:SendKeyEvent(true, want, false, game) end) end
		elseif want then
			if now - thrK.at > 0.25 then
				thrK.at = now
				pcall(function() VIM:SendKeyEvent(true, want, true, game) end) -- 补按 (isRepeated): 只吃按键事件的游戏也吃得着
			end
			thrPin(if sgn > 0 then 1 else 0) -- 按着期间钉住油门字段 (模拟器可能改回去)
		end
	end
	local function syncHook() -- 存档钩子: 飞行开关任意开着, 或「记录飞行存档」开着, 就挂着
		if flightOn() or F.pwatch then return ncAdd("pflight", { InvokeServer = true, FireServer = true }, onInvoke) ~= false end
		if not armed then ncDel("pflight") end
		return true
	end
	local function setFlight(v) -- 开关和按住按钮共用: 第一个按下时挂上存档钩子, 最后一个松开时撤掉
		if not v then pcall(thrIn, 0) end -- 155: 任一按住钮松开就把油门键抬起 + 油门复原 (不卡键)
		if v then
			-- 154 真机 log-5: 游戏的 flight save 走 FireServer (武器段的同款钩子两种都挂, 看得到 airborne=true;
			-- 这里原来只挂 InvokeServer → 一张存档都收不着 → gcFind 从没跑过 → 活表 0 → 加减速/翻滚/响应全瞎)。两种都挂
			if not syncHook() then toast("执行器没有 hookmetamethod"); return false end
			fails, lastFind, resetWhy = 0, -1e9, "开关" -- 下一次存档立刻找一次
			tankStale = true -- 143: 油箱候选重走一遍
			if needLive() then -- 活表只在存档那一刻按值找得到: 没认领时按住没反应, 得让主人知道要等
				if #liveT == 0 and not cands then toast("活表还没认领: 下一次存档 (最多 5 秒) 时扫描, 按住别松") end -- 候选还在等「值自己动起来」的不算
				armed = true
			end
		else
			syncHook() -- 最后一个飞行钮松开: 没有「记录飞行存档」就摘钩
		end
		return true
	end
	local fuelWriteFail = 0 -- 单个油箱字段不可写/写后未生效: 记数并隔离, 不能让整轮飞行增强中断
	local fuelNear = 0 -- 在死区内、没有写回的帧数 (状态行用来说明省了多少写)
	local function fuelGet(t, k) return t[k] end -- 共享读写壳: 原来每颗钉每帧现建一个闭包再 pcall, 15 钉 × 60 帧 = 900 次闭包分配/秒
	local function fuelSet(t, k, v) t[k] = v end
	local function fuelWrite(e, target)
		local ok = pcall(fuelSet, e.t, e.k, target)
		if not ok then fuelWriteFail += 1; return false end
		local okAfter, after = pcall(fuelGet, e.t, e.k)
		if not okAfter or type(after) ~= "number" or after < target - 1e-6 * (1 + math.abs(target)) then fuelWriteFail += 1; return false end
		wrF += 1
		return true
	end
	local function fuelTick()
		if #fuel == 0 then return end
		local hold = F.pfuelHold
		for i = #fuel, 1, -1 do
			local e = fuel[i]
			if e.tank and tankSave.mis[e.tank] and not (hold and held[e.t]) then fuelNear += 1; continue end -- 钉错表(活表读数与存档差10倍以上): 不写不接管, 写进去就是把质量放大几百倍
			local h = hold and held[e.t] or nil
			if h and heldMeta[e.t] ~= getmetatable(e.t) then -- 游戏换了元表: 先保留 rawset 的新值, 再撤销旧接管, 不覆盖外部元表
				for k in pairs(h) do local rv = rawget(e.t, k); if rv ~= nil then h[k] = rv end end
				holdOff(e.t)
				h = nil
			end
			if h and h[e.k] ~= nil then -- 真·不扣油接管中: 游戏绕过元表直接写了 (rawset) 就挪回接管的值里
				local rv = rawget(e.t, e.k)
				if rv ~= nil then
					if type(rv) == "number" then
						if rv > h[e.k] then h[e.k] = rv end
						local okClear = pcall(rawset, e.t, e.k, nil)
						if not okClear then fuelWriteFail += 1; holdOff(e.t); h = nil end
					else
						holdKeyOff(e.t, e.k) -- 游戏把这个字段删了 / 换成了别的: 这个键不接管了
					end
				end
			end
			local okRead, v = pcall(fuelGet, e.t, e.k)
			if e.tank and e.kind ~= "oxidiser" and not (hold and held[e.t]) then local s = tankSave.see[e.tank]; if s and s > 0 and e.g > s * 10 then e.g = s end end -- 活表目标也按「存档见过的最高液位」封顶: 真机表容量 30476 vs 存档 287, 按容量写 = 油量翻 106 倍, 飞机倒
			if not okRead or not finite(v) or not finite(e.g) then
				table.remove(fuel, i)
				tankStale, tankRetryAt, tankNoNew = true, -1e9, 0 -- 字段被换掉/暂时不可读: 触发分帧重扫, 不把丢失油箱静默留到 180 秒后
			else
				if hold and type(e.hold) ~= "number" then e.hold = v end -- 不扣目标=不扣那一刻的油量(首次回填抓), 不是容量
				local band = hold and tankBand(e.hold or e.g) or fullEps(e.g)
				if hold then
					local current = held[e.t]
					if not (current and current[e.k] ~= nil) then
						local tgt = e.hold or e.g
						if v < tgt - band then fuelWrite(e, tgt) else fuelNear += 1 end -- 接管失败回填也不加到满, 只回到不扣时的油量
					end
				elseif v < e.g - band then fuelWrite(e, e.g)
				elseif v < e.g then fuelNear += 1
				elseif v > e.g and e.g > 1 and v <= e.g * 1.05 then e.g = v end -- 只跟随容量的小幅变化; 不让异常大值把目标/质量越抬越高
			end
		end
	end
	local function setHold(v, quiet) -- 143「真·不扣油」开关: 钉住的油箱表接管读写 (往小里写就丢掉); 关掉 / 清档时还原
		if v then
			for _, e in ipairs(fuel) do
				local okRead, cv = pcall(function() return e.t[e.k] end)
				if okRead and type(cv) == "number" then e.hold = cv end -- 不扣的目标 = 不扣那一刻的油量
				holdOn(e.t, e.k)
			end
			local active, fallback, blocked = 0, 0, 0
			for _, e in ipairs(fuel) do
				local h = held[e.t]
				if h and h[e.k] ~= nil and heldMeta[e.t] == getmetatable(e.t) then active += 1
				else
					local okRead, value = pcall(function() return e.t[e.k] end)
					if okRead and type(value) == "number" then
						local okWrite = pcall(function() e.t[e.k] = value end)
						if okWrite then fallback += 1 else blocked += 1 end
					else blocked += 1 end
				end
			end
			if not quiet then toast((active + fallback) > 0 and `真·不扣油: 接管 {active} 处, 逐帧回填 {fallback} 处{blocked > 0 and ("; 不可写 " .. blocked .. " 处") or ""}` or "真·不扣油: 还没有可用油箱 (等下一次存档认领)") end
		else
			local n = 0
			for t in pairs(held) do holdOff(t); n += 1 end
			if n > 0 then toast(`真·不扣油: 已还原 {n} 张表`) end
		end
		return true
	end
	local function bname(b) -- 绑定 → 一行字
		if not b then return "无" end
		if b.cf then return `CFrame:{tostring(b.vk)}` end
		if b.vk then return `Vector3:{tostring(b.vk)}` end
		if b.rk then return `表9:{tostring(b.rk)}` end
		return table.concat(b, "/")
	end
	local function moved(c) -- 候选的值有没有自己动起来 (拷贝不会)
		local b, t = c.b, c.t
		if b.ck then local v = rawget(t, b.ck); if v ~= c.clock then return true end end
		if b.pos then local x, y, z = get3(t, b.pos); if x ~= c.px or y ~= c.py or z ~= c.pz then return true end end
		if b.vel then local x, y, z = get3(t, b.vel); if x ~= c.vx or y ~= c.vy or z ~= c.vz then return true end end
		if b.rot and rotSig(t, b.rot) ~= c.rs then return true end
		if b.spd and rawget(t, b.spd) ~= c.sp then return true end
		if b.bank and rawget(t, b.bank) ~= c.bk then return true end
		return false
	end
	local function rotAtt(e, snap) -- 活表姿态 + 当地铅垂线 → 坡度 (右翼高为正), 俯仰; 没姿态或没位置返回 nil
		local s, b = e.t, e.b
		if not b.rot then return nil, nil end
		local rx, ry, rz, ux, uy, uz, fx, fy, fz
		if b.rot.vk then
			local a, u, l = s[b.rot.vk].RightVector, s[b.rot.vk].UpVector, s[b.rot.vk].LookVector
			rx, ry, rz, ux, uy, uz, fx, fy, fz = a.X, a.Y, a.Z, u.X, u.Y, u.Z, l.X, l.Y, l.Z
		else
			local r = s[b.rot.rk]
			rx, ry, rz, ux, uy, uz, fx, fy, fz = r[1], r[4], r[7], r[2], r[5], r[8], -r[3], -r[6], -r[9]
		end
		local px, py, pz
		if b.pos and e.src ~= "运动" then px, py, pz = get3(s, b.pos) elseif snap then px, py, pz = snap.x, snap.y, snap.z else return nil, nil end -- 运动表的位置换了坐标系, 铅垂线拿存档的位置算
		local pl = math.sqrt(px * px + py * py + pz * pz)
		if pl < 1 then return nil, nil end
		return math.atan2((rx * px + ry * py + rz * pz) / pl, (ux * px + uy * py + uz * pz) / pl), math.asin(math.clamp((fx * px + fy * py + fz * pz) / pl, -1, 1))
	end
	local function turn(s, b, roll, pitch, yaw) -- 直接绕机体局部轴改姿态; 正值分别为抬头/右偏航/右滚
		pitch, yaw = pitch or 0, yaw or 0
		if b.vk then
			s[b.vk] = s[b.vk] * CFrame.Angles(0, 0, -roll) * CFrame.Angles(0, -yaw, 0) * CFrame.Angles(pitch, 0, 0)
			return
		end
		local r = s[b.rk]
		local rx, ry, rz, ux, uy, uz, fx, fy, fz = r[1], r[4], r[7], r[2], r[5], r[8], r[3], r[6], r[9]
		local c, sn
		if roll ~= 0 then
			c, sn = math.cos(roll), math.sin(roll)
			rx, ry, rz, ux, uy, uz = rx * c - ux * sn, ry * c - uy * sn, rz * c - uz * sn, ux * c + rx * sn, uy * c + ry * sn, uz * c + rz * sn
		end
		if yaw ~= 0 then
			c, sn = math.cos(yaw), math.sin(yaw)
			rx, ry, rz, fx, fy, fz = rx * c + fx * sn, ry * c + fy * sn, rz * c + fz * sn, fx * c - rx * sn, fy * c - ry * sn, fz * c - rz * sn
		end
		if pitch ~= 0 then
			c, sn = math.cos(pitch), math.sin(pitch)
			ux, uy, uz, fx, fy, fz = ux * c + fx * sn, uy * c + fy * sn, uz * c + fz * sn, fx * c - ux * sn, fy * c - uy * sn, fz * c - uz * sn
		end
		r[1], r[4], r[7], r[2], r[5], r[8], r[3], r[6], r[9] = rx, ry, rz, ux, uy, uz, fx, fy, fz
	end
	local function unit3(x, y, z) -- 归一成单位向量 (力度 = 每秒挪多少格, 跟表里那个方向向量多长无关)
		local m = math.sqrt(x * x + y * y + z * z)
		if m < 1e-9 then return nil end
		return x / m, y / m, z / m
	end
	local function rightOf(e) -- 这张表的右翼方向 (世界系, 单位向量): 自己的姿态优先, 没有就用存档那份; 都没有 = nil
		local s, b = e.t, e.b
		if b.rot then
			if b.rot.vk then
				local c = s[b.rot.vk]
				if typeof(c) == "CFrame" then local r = c.RightVector; return unit3(r.X, r.Y, r.Z) end
			elseif b.rot.rk then
				local r = s[b.rot.rk]
				return unit3(r[1], r[4], r[7])
			end
		end
		if snap and snap.r then return unit3(snap.r[1], snap.r[4], snap.r[7]) end
		return nil
	end
	local function fwdOf(e) -- 机头方向 (单位向量): 表里没有速度时, 加速/减速沿它挪
		local s, b = e.t, e.b
		if b.rot then
			if b.rot.vk then
				local c = s[b.rot.vk]
				if typeof(c) == "CFrame" then local l = c.LookVector; return unit3(l.X, l.Y, l.Z) end
			elseif b.rot.rk then
				local r = s[b.rot.rk]
				return unit3(-r[3], -r[6], -r[9])
			end
		end
		if snap and snap.r then return unit3(-snap.r[3], -snap.r[6], -snap.r[9]) end
		return nil
	end
	local function shift(s, b, ox, oy, oz) -- 把这张表里的位置挪 (ox, oy, oz): 位置键和姿态 CFrame 一起挪, 两边对得上
		if b.pos then
			-- 156: 相机表跳过 —— 「卡着 / 只在摄像机里变」的病根: 把镜头表当飞机挪, 镜头被拽着跑还跟真飞机打架。
			--   认法: 只有位置、没绑速度的表, 位置又跟 CurrentCamera 重合 → 相机表, 不挪 (座舱视角里真飞机表绑着速度, 不会误伤)
			if not b.vel then
				local cam = workspace.CurrentCamera
				if cam then
					local okc, cp = pcall(function() return cam.CFrame.Position end)
					if okc and cp then
						local x, y, z = get3(s, b.pos)
						if x and math.abs(x - cp.X) < 0.6 and math.abs(y - cp.Y) < 0.6 and math.abs(z - cp.Z) < 0.6 then return end
					end
				end
			end
			if b.pos.cf then set3(s, b.pos, ox, oy, oz) -- 位置只存在 CFrame 里: set3 收的是位移, 不是新位置
			else
				local x, y, z = get3(s, b.pos)
				set3(s, b.pos, x + ox, y + oy, z + oz)
			end
			wrP += 1
		end
		if b.rot and b.rot.vk and not (b.pos and b.pos.vk == b.rot.vk) then
			local c = s[b.rot.vk]
			if typeof(c) == "CFrame" then s[b.rot.vk] = c + Vector3.new(ox, oy, oz); wrP += 1 end
		end
	end
	local function assist(dt)
		tankStep(os.clock()) -- 143: 分帧收集油箱候选 (不再一口气翻完 GC)
		if cands then -- 候选要等它的值自己动起来 (拷贝不会) 才认领; 2 秒没动的丢掉
			local keep, n = {}, 0
			for i = 1, #cands do
				local c = cands[i]
				if moved(c) then
					if not liveOf[c.t] then
						liveOf[c.t] = true
						liveT[#liveT + 1] = { t = c.t, b = c.b, src = c.src }
						n += 1
						if n <= 8 then notes[#notes + 1] = `认领#{scanN}: 活表确认 [{c.src}] {shape(c.t)}` end
					end
				else keep[#keep + 1] = c end
			end
			if n > 8 then notes[#notes + 1] = `认领#{scanN}: 活表确认 …另有 {n - 8} 张` end
			cands = (#keep > 0 and os.clock() - candsAt < 2) and keep or nil
		end
		if #liveT == 0 or not needLive() then -- 只开无限油: 每帧补一次 (143: 不再 6 帧一次, 油表看着不掉)
			if F.pfuel then fuelTick() end
			return
		end
		local sgn = (F.paccel and 1 or 0) - (F.pdecel and 1 or 0) -- 按住加速 / 按住减速 (两个一起按 = 不动)
		local pmove = nn(S.pchan) ~= 2 -- 156: 通道 1 挪位置 / 2 按键油门 / 3 双管; 2 号通道不挪位置
		local side = (F.pshiftR and 1 or 0) - (F.pshiftL and 1 or 0) -- +1 右移, -1 左移 (两个一起按 = 不动)
		local dir = (F.prollR and 1 or 0) - (F.prollL and 1 or 0) -- +1 右滚 (顺时针), -1 左滚 (逆时针)

		local str = math.clamp(nn(S.pthrust), 0, THRUST_MAX) -- 力度: 每秒多走 (加速) / 少走 (减速) / 横着走 (左右移) 多少格
		local rate = math.clamp(nn(S.proll), 5, 720) * math.pi / 180 * dt -- 翻滚: 这一帧转多少弧度
		local resp = math.max(F.presp and math.clamp(nn(S.presp), 1, 1.9) - 1 or 0, F.pmaneuver and PMAN_BOOST or 0) -- 响应与高机动叠加时取大的: 高机动 = 固定 2.6× 原生角速度
		local air = not snap or snap.airborne ~= false -- 气动表没有 airborne, 拿存档的
		local gb, gp -- 先拿一张带姿态的镜像把坡度算出来给 bank 校准: 优先位置表
		for i = 1, #liveT do
			local e = liveT[i]
			if e.src == "位置" and not e.b.cam then gb, gp = rotAtt(e, snap); if gb then break end end
		end
		if not gb then
			for i = 1, #liveT do
				local e = liveT[i]
				if not e.b.cam then gb, gp = rotAtt(e, snap); if gb then break end end
			end
		end
		-- 实速 + 共用的运动方向: 找一张带速度的表, 没有就用存档的 (只有位置的表挪位置时用)
		local fx, fy, fz, fsp, ref
		for i = 1, #liveT do
			local e = liveT[i]
			if not e.b.cam and e.b.pos and not ref then ref = e end
			if not fx and e.b.vel and not e.b.cam then
				local x, y, z = get3(e.t, e.b.vel)
				local sp = math.sqrt(x * x + y * y + z * z)
				if sp > 1 then fx, fy, fz, fsp = x / sp, y / sp, z / sp, sp end
			end
		end
		if not fx and snap then
			local sp = math.sqrt(snap.vx * snap.vx + snap.vy * snap.vy + snap.vz * snap.vz)
			if sp > 1 then fx, fy, fz, fsp = snap.vx / sp, snap.vy / sp, snap.vz / sp, sp end
		end
		if ref then
			local x, y, z = get3(ref.t, ref.b.pos)
			local ap = ref.ap
			if ap then
				local sp = math.sqrt((x - ap[1]) ^ 2 + (y - ap[2]) ^ 2 + (z - ap[3]) ^ 2) / math.max(dt, 1e-4)
				vNow += (sp - vNow) * math.min(1, dt * 5)
			end
			ref.ap = { x, y, z }
		end
		for i = 1, #liveT do
			local e = liveT[i]
			local s, b = e.t, e.b
			if e.src == "气动" then
				if b.bank and gb then calib(b, s, gb, gp, "气动表校准") end
				if air then -- 在地面上不推不滚 (跟三维表那一路一样)
					-- 156: 写气动表.speed 回归 (通道1/3, v135 老路: 主人实测「135 是可以的」, 卡顿另修 —— 见 shift 里相机表跳过)
					if pmove and sgn ~= 0 and b.spd then
						local v = rawget(s, b.spd)
						if type(v) == "number" then
							local nv = v + sgn * str * dt * b.spdK
							s[b.spd] = nv > 0 and nv or 0; wrS += 1
						end
					end
					if b.bank and dir ~= 0 then
						local v = rawget(s, b.bank)
						if type(v) == "number" then s[b.bank] = v - dir * rate * b.bankK; wrB += 1 end
					end
				end
				if resp > 0 and b.pqr then
					local p, q, r = rawget(s, b.pqr[1]), rawget(s, b.pqr[2]), rawget(s, b.pqr[3])
					if type(p) == "number" and type(q) == "number" and type(r) == "number" then
						local pw = e.pw
						if pw then -- 放大这一帧相对上一帧的增量 (记的是写完的值, 放大的是游戏自己那一份)
							p, q, r = p + (p - pw[1]) * resp, q + (q - pw[2]) * resp, r + (r - pw[3]) * resp
							s[b.pqr[1]], s[b.pqr[2]], s[b.pqr[3]] = p, q, r
							wrA += 1
						end
						e.pw = { p, q, r }
					end
				else e.pw = nil end
			elseif not b.cam then -- 三维表: 相机表不碰; 绑上速度/姿态才写
				if rawget(s, "airborne") ~= false then
					-- 156: 写速度向量回归 (通道1/3); 「只在摄像机里变/卡着」的病根是把相机表当飞机挪 (shift 里跳过)
					local vx, vy, vz, vsp -- 这张表写之前的速度: 挪位置按它算方向和减速上限
					if b.vel then
						local x, y, z = get3(s, b.vel)
						vsp = math.sqrt(x * x + y * y + z * z)
						if vsp > 1 then vx, vy, vz = x / vsp, y / vsp, z / vsp end
					end
					if pmove and sgn ~= 0 and vsp and vsp > 1 then
						local a = 1 + sgn * str * dt / vsp -- 沿现在的速度方向加 (减速时减) str·dt, 减到 0 为止; 不看油门
						if a < 0 then a = 0 end
						set3(s, b.vel, vx * vsp * a, vy * vsp * a, vz * vsp * a)
						wrV += 1
					end
					if b.ang then
						local x, y, z = get3(s, b.ang)
						local ox, oy, oz = x, y, z
						if resp > 0 then
							local pw = e.pw
							x, y, z = x + (x - (pw and pw[1] or x)) * resp, y + (y - (pw and pw[2] or y)) * resp, z + (z - (pw and pw[3] or z)) * resp
						end
						if x ~= ox or y ~= oy or z ~= oz then set3(s, b.ang, x, y, z); wrA += 1 end
						e.pw = { x, y, z }
					end

					if b.rot and dir ~= 0 then turn(s, b.rot, dir * rate, 0, 0); wrR += 1 end
					if pmove and (sgn ~= 0 or side ~= 0) then -- 156: 挪位置回归 (通道1/3; 155 拆掉过 —— 主人实测「135 是可以的」)
						local ox, oy, oz = 0, 0, 0
						if sgn ~= 0 then
							local ux, uy, uz, usp = fx, fy, fz, fsp
							if vsp and vsp > 1 then ux, uy, uz, usp = vx, vy, vz, vsp end
							if not ux then ux, uy, uz = fwdOf(e) end
							if ux then
								local d = str * dt
								if sgn < 0 then d = -math.min(d, (usp or 0) * dt * 0.9) end -- 减速: 往回挪, 最多减掉这一帧九成的路程, 不倒着飞
								ox, oy, oz = ux * d, uy * d, uz * d
							end
						end
						if side ~= 0 then
							local rx, ry, rz = rightOf(e)
							if rx then ox, oy, oz = ox + rx * side * str * dt, oy + ry * side * str * dt, oz + rz * side * str * dt end
						end
						if ox ~= 0 or oy ~= 0 or oz ~= 0 then shift(s, b, ox, oy, oz) end
					end
				end
			end
		end
		if F.pfuel then fuelTick() end
	end
	local guardLines -- 飞机不损坏: 往 dump 里追加状态和备注 (下面那个函数里赋值)
	local function installGuard() -- ── 飞机不损坏: 拦住 Damage 模块里「往零件上记损坏」的函数; 我的飞机零件不参与命中查询 (射线 / 范围查询打不到它) ──
		-- 136 真机 dump: 界面有 DamageCallout (Part / What = HIT / BROKEN OFF / DESTROYED) 和 DamageCard (零件: 温度 °C / 上限 °C); 被打坏后是客户端自己发 Weapons "downed" 和 PlaneNet.Crashed —— 损坏在客户端算, 服务器只转发别人的开火和燃烧状态。
		-- ① RS 里的 Damage 模块: 名字带「让零件坏掉」意思的函数 (hit / damage / burn / blast …) 开着时不调; 有 hookfunction 连函数本体一起换 (别的模块先存下来的引用也算数), 否则只换模块表里的字段 (子表、工厂返回的对象、对象元表 __index 里的方法也算)。
		--    放行的: 查询 / 初始化 / 每帧维护 / 给界面看的这类名字; 第一个参数是别人飞机零件的 (别人的飞机照样冒烟掉件)。
		-- ② 我的飞机零件 CanQuery=false: 射线和范围查询打不到它。只在存档说在天上时改, 落地 / 进机库还原 (建造时点选零件靠它)。
		-- 不拦的: 名字带 crash / wreck / touch 的 (游戏自己的坠毁流程, 拦了会卡在「已判坠毁但没变残骸」) —— 撞地还是会坠毁。装了哪些函数、拦下 / 放行了哪些调用, 记在 dump 的「飞机不损坏」那几行里。
		-- (单独一个函数: 飞机段这一个块里的局部变量已顶到 Luau 的 200 个上限, 再加就编不过)
		-- 只在飞行中拦: 真机 09:11 那份日志 30 秒全在「未飞」, 却拦了 12,826 次 (holes 12,749), 等于在地面上也挡游戏自己的损坏记账
		local gVerb, gVerbOrd, gWasFlying = {}, {}, false -- 拦截明细: 哪个函数被拦了多少次 (清空 notes 也留得住)
		-- 真机 mods 探针列出的 Damage 21 个函数: 只数这些被调了多少次 (拦不拦另说), 下一份日志就能看出到底谁在拆件, 不用再猜名字
		local D_NAMES = {} for n in ("breaks carry distance halvesOf hit holes index lose match modules pose posed rehang rideHalvesOf subtree successor swingRideOf tearOf turnFrame turnsOf wentWith"):gmatch("%S+") do D_NAMES[n] = true end
		local gDmgN, gDmgO = {}, {}
		local gStuckRel, gLastMove, gLastPos = 0, 0, nil -- 卡住放行: 自机 4 秒没动就暂停拦截 5 秒, 让游戏自己把卡住的飞机弄出来 (机头撞地卡死)
		local function guardBlocking() return F.pguard and os.clock() > gStuckRel end -- 拦截总闸: 卡住期间一律放行
		local function trackStuck() -- 每 0.5 秒调: 用 ★我 那架的 ref 零件位置判断「动没动」
			local rp
			for _, pl in ipairs(planes) do if pl.mine and pl.ref and pl.ref.Parent then rp = pl.ref; break end end
			if not rp then return end
			local ok, pos = pcall(function() return rp.Position end)
			if not ok then return end
			if not gLastPos or (pos - gLastPos).Magnitude > 2 then gLastPos, gLastMove = pos, os.clock() end
			if F.pguard and os.clock() - gLastMove > 4 and os.clock() > gStuckRel then
				gStuckRel = os.clock() + 5
				gNote("卡住 >4 秒: 放行 5 秒让游戏自己恢复 (机头/机身撞地卡死)")
			end
		end
	local gHooks, gNotes, gSeen, gSeenP, gBlocked, gPassed, gParts, gAt, gWrapped, gSeenK, gStoreN, gOff = {}, {}, {}, {}, 0, 0, setmetatable({}, { __mode = "k" }), -1e9, setmetatable({}, { __mode = "k" }), {}, 0, 0
	local wCnt, wOrd = {}, {} -- Wreck 调用: {次数, 拦下, 首参类型}; 撞地/坠毁走这里, 不拦就一直坠毁
		guardWake = function() if F.pguard then gAt = -1e9; if #gHooks == 0 then gReAt = -1e9 end end end -- 第一次收到飞行存档就装, 不再等 10 秒那一档
		local gModule, gModuleTable
		ownTbl[gHooks], ownTbl[gNotes], ownTbl[gSeen], ownTbl[gSeenP], ownTbl[gWrapped], ownTbl[gSeenK] = true, true, true, true, true, true
		local function gNote(s) if #gNotes < 40 then gNotes[#gNotes + 1] = s end end
		local function args(...) -- 前 4 个参数的类型: 备注里看游戏是怎么调它的
			local t, n = {}, select("#", ...)
			for i = 1, math.min(n, 4) do t[i] = typeof((select(i, ...))) end
			return table.concat(t, ",")
		end
		local function hookOK() -- 执行器的 hookfunction 装完能不能拿到「原函数」: 拿不到就不能用 (壳里调回去会调到自己)
			if type(hookfunction) ~= "function" then return false end
			local a, b = function() return 1 end, function() return 2 end
			local ok, o = pcall(hookfunction, a, b)
			if not ok or type(o) ~= "function" then return false end
			local okCall, result = pcall(o)
			local okRestore = pcall(hookfunction, a, o)
			return okCall and result == 1 and okRestore
		end
		local HIT = { "hit", "damage", "hurt", "lose", "break", "destroy", "burn", "blast", "explode", "strike", "ignite", "detach", "sever", "overheat", "scorch", "smash", "shatter", "rupture", "inflict", "collide", "impact", "detonate", "holes", "onClient" } -- 名字里带这些就算「让零件坏掉」; holes/onClient 是真机 Damage 里实际调用、但旧名单漏掉的入口
		local SAFE = { "report", "summary", "card", "callout", "feed", "percent", "ratio", "share", "text", "label", "format", "color", "icon", "sound", "hud", "log", "count", "total", "info" } -- 带这些的是给界面看的, 拦了界面会炸
		local PRIO = { "parts", "design", "geometry", "wings", "fuselage", "owner", "ownerId", "userId", "player", "groups", "lost", "eject", "body" } -- 先找归属键, 别让大表把预算耗在无关字段
		local function has(list, n, from) for _, p in ipairs(list) do if n:find(p, from or 1, true) then return true end end end
		local function starts(list, n) for _, p in ipairs(list) do if n:sub(1, #p) == p then return true end end end
		local function mutates(n) -- 「让零件坏掉」的意思? (Lua 模式没有「或」, 一项一项找)
			n = n:lower()
			if starts({ "get", "is", "has", "find", "read", "count", "list", "each", "can", "should" }, n) or has(SAFE, n) then return false end
			return has(HIT, n) or (n:sub(1, 2) == "on" and has(HIT, n, 3)) or (starts({ "add", "set", "apply", "put", "push", "raise", "bump" }, n) and has({ "heat", "temp" }, n))
		end
		local function clo(f) return newcclosure and newcclosure(f) or f end
		local function which(a) -- 这个零件是谁的: 1 = 我飞机上的, 0 = 别人飞机上的, nil = 不在任何飞机上 / 查不了
			if typeof(a) ~= "Instance" then return nil end
			if gSeenK["@whichVer"] ~= scanVer then table.clear(gSeenK); gSeenK["@whichVer"] = scanVer end
			if gSeenK[a] ~= nil then if gSeenK[a] == -1 then return nil else return gSeenK[a] end end
			for _, p in ipairs(planes) do
				local m = p.model
				if typeof(m) == "Instance" then
					local ok, d = pcall(a.IsDescendantOf, a, m)
					if ok and d then gSeenK[a] = p.mine == true and 1 or 0; return gSeenK[a] end
				end
			end
			if type(workspace.FindFirstChild) == "function" then
				local ok, pb = pcall(workspace.FindFirstChild, workspace, "PlaneBuilderPlane") -- scan() 还没跑到: 自机的零件也算我的
				if ok and typeof(pb) == "Instance" then
					local ok2, d = pcall(a.IsDescendantOf, a, pb)
					if ok2 and d then gSeenK[a] = 1; return 1 end
				end
			end
			gSeenK[a] = -1
			return nil
		end
		local function keysOf(t) -- 表的键名 (最多 14 个), 给备注看游戏传进来的是什么
			local out, n = {}, 0
			for k in next, t do
				n += 1
				if n > 14 then out[#out + 1] = "…"; break end
				out[#out + 1] = tostring(k)
			end
			table.sort(out)
			return table.concat(out, ",")
		end
		local function mine(a) -- 首参所有权: 有界递归追踪机架表里的零件与 owner; 不完整时返 nil(不明)=放行; 只有能追到自机零件/owner 才拦
			if typeof(a) == "Instance" then return which(a) ~= 0 end
			if type(a) ~= "table" then return true end
			local stack, seen = { { t = a, d = 0 } }, {}
			local other, complete, budget = false, true, 256
			for _, k in ipairs(PRIO) do -- 先看归属键: GC 表的键序随机, parts 可能排在预算外
				local v = rawget(a, k)
				if v ~= nil then
					local ty = typeof(v)
					if ty == "Instance" then
						local w = which(v)
						if w == 1 then return true elseif w == 0 then other = true end
					elseif type(v) == "table" then
						stack[#stack + 1] = { t = v, d = 1 }
					end
					if k == "owner" or k == "ownerId" or k == "userId" or k == "player" then
						if v == me then return true end
						if (ty == "number" and v ~= me.UserId) or (ty == "string" and v ~= me.Name) or (ty == "Instance" and v ~= me) then other = true end
					end
				end
			end
			while #stack > 0 and budget > 0 do
				local e = table.remove(stack)
				if not seen[e.t] then
					seen[e.t] = true
					for k, v in next, e.t do
						budget -= 1
						if budget < 0 then complete = false; break end
						local ty = typeof(v)
						if ty == "Instance" then
							local w = which(v)
							if w == 1 then return true elseif w == 0 then other = true end
						elseif type(v) == "table" then
							if e.d < 4 then stack[#stack + 1] = { t = v, d = e.d + 1 }
							else complete = false end
						end
						if k == "owner" or k == "userId" or k == "ownerId" or k == "player" then
							if v == me then return true end
							if (ty == "number" and v ~= me.UserId) or (ty == "string" and v ~= me.Name) or (ty == "Instance" and v ~= me) then other = true end
						end
					end
				end
			end
			if #stack > 0 then complete = false end
			if other and complete then return false end
			local ok, ks = pcall(keysOf, a)
			if ok and not gSeenK[ks] then gSeenK[ks] = true; gNote(`认不出首参(表): {ks}{not complete and " (扫描到上限)" or ""}`) end
			return nil -- 不明: 放行 (以前这里返 true, 机库里 30 秒误拦 12826 次就是它)
		end
		local function wrap(t, depth, hk, names) -- 表里的函数换成带开关的壳 (子表 / 元表 __index 也换; 工厂返回的表由 call 接着换)
			if gWrapped[t] then return end
			gWrapped[t] = true
			local mt = getmetatable(t)
			local ix = mt and rawget(mt, "__index")
			if type(ix) == "table" and ix ~= t then wrap(ix, depth + 1, hk, names) end
			for k, f in pairs(t) do
				if type(f) == "function" then
					local n = tostring(k)
					local fac = starts({ "new", "create", "make", "for", "attach", "bind", "build" }, n:lower()) -- 工厂: 建状态用的, 一律放行
					local hit = not fac and mutates(n)
					names[#names + 1] = n
					local o, hk2 = nil, hk
					local function call(...) -- 工厂函数: 返回的表也装上钩子
						local rs = table.pack(o(...))
						if typeof(rs[1]) == "table" then wrap(rs[1], 1, hk, names) end
						return table.unpack(rs, 1, rs.n)
					end
					local h = clo(function(...)
						if guardBlocking() then -- 不再要求在天上: 真机反馈「地上撞一下机翼就碎」= 地面完全没保护; 归属判定用 which()==1 (明确是自机), 不再靠保守 true
						local dc = D_NAMES[n] and (gDmgN[n] or 0); if dc then if dc == 0 then gDmgO[#gDmgO + 1] = n end; gDmgN[n] = dc + 1 end
							local owner = if hit then mine((...)) else false
							if not hit or owner ~= true then
								gPassed += 1
								guardStat.p = gPassed
								if not gSeenP[n] then gSeenP[n] = true; gNote(`放行 {n}({args(...)})`) end
								if hit and owner == nil and not gSeenP[n .. ":unknown"] then gSeenP[n .. ":unknown"] = true; gNote(`归属不明，放行 {n}({args(...)})`) end
								if hit and owner == false and type((...)) == "table" and not gSeenP[n .. ":表"] then gSeenP[n .. ":表"] = true; gNote(`放行 {n}: 参数表指着别人的飞机`) end
							else
								gBlocked += 1
								guardStat.b = gBlocked
								if not gVerb[n] then gVerb[n] = 0; gVerbOrd[#gVerbOrd + 1] = n end
								gVerb[n] += 1
								if not gSeen[n] then gSeen[n] = true; gNote(`拦下 {n}({args(...)})`) end
								return
							end
						end
						if fac then return call(...) end
						return o(...)
					end)
					if hk2 then
						local ok, original = pcall(hookfunction, f, h)
						if ok and type(original) == "function" then o = original else o, hk2 = f, false end
					else o = f end
					local okSet, setErr = pcall(function() t[k] = h end)
					if not okSet then
						if hk2 then pcall(hookfunction, f, o) end
						error(`无法替换 Damage.{n}: {tostring(setErr)}`)
					end
					local e = { t = t, k = k, f = f, h = h, o = o, hk = hk2, n = n }
					ownTbl[e] = true
					gHooks[#gHooks + 1] = e
				elseif type(f) == "table" and depth < 2 then wrap(f, depth + 1, hk, names) end
			end
		end
		local function clearHooks()
			for _, e in ipairs(gHooks) do
				pcall(function() if e.t[e.k] == e.h then e.t[e.k] = e.f end end)
				if e.hk then pcall(hookfunction, e.f, e.o) end
			end
			table.clear(gHooks); table.clear(gWrapped); table.clear(gSeenK); table.clear(wCnt); table.clear(wOrd)
			gModule, gModuleTable = nil, nil
		end
		local function installWreck() -- 拦住「把自机变成残骸」的入口: 只在开着不损坏 + 在天上 + 首参属于自机/查不到归属时吞掉调用
			local pb = RS:FindFirstChild("PlaneBuilder")
			local ms = pb and pb:FindFirstChild("Wreck")
			if not (ms and ms:IsA("ModuleScript")) then return 0, "RS.PlaneBuilder 里找不到 Wreck 模块" end
			local okReq, M = pcall(require, ms)
			if not okReq or type(M) ~= "table" then return 0, `require 不了 Wreck ({tostring(M)})` end
			local hk, n = hookOK(), 0
			for _, name in ipairs({ "Destroy", "Report", "Adrift", "new" }) do
				local f = rawget(M, name)
				if type(f) == "function" and not wCnt[name] then
					local rec, orig = { 0, 0, "-" }, f
					local h = function(...)
						rec[1] += 1
						local first = select(1, ...)
						rec[3] = typeof(first)
						if guardBlocking() and mine(first) == true then
							rec[2] += 1
							if rec[2] == 1 then gNote(`拦 Wreck.{name}({rec[3]}) -- 撞地/坠毁入口被吞掉`) end
							return nil
						end
						return orig(...)
					end
					local entry = { t = M, k = name, f = f, h = h, n = "Wreck." .. name }
					local okH, old = false, nil
					if hk then okH, old = pcall(hookfunction, f, h) end
					if okH and type(old) == "function" then
						entry.o, entry.hk, orig = old, true, old
					elseif not pcall(function() rawset(M, name, h) end) then
						continue
					end
					wCnt[name] = rec; wOrd[#wOrd + 1] = name; gHooks[#gHooks + 1] = entry; n += 1
				end
			end
			return n
		end
		local function install()
			local ms = RS:FindFirstChild("Damage", true)
			if not (ms and ms:IsA("ModuleScript")) then return false, "RS 里找不到 Damage 模块" end
			local ok, M = pcall(require, ms)
			if not ok or type(M) ~= "table" then return false, `require 不了 Damage 模块 ({tostring(M)})` end
			if M == gModuleTable and #gHooks > 0 then return true, "already installed" end
			if #gHooks > 0 then clearHooks() end
			local names, hk = {}, hookOK()
			table.clear(gSeen); table.clear(gSeenP); table.clear(gWrapped)
			local okWrap, wrapErr = pcall(wrap, M, 1, hk, names)
			if not okWrap then clearHooks(); return false, `Damage 包装失败: {tostring(wrapErr)}` end
			local wn, werr = installWreck()
			gNote(if wn > 0 then "Wreck 撞地拦截: " .. wn .. " 个入口 (" .. table.concat(wOrd, ", ") .. ")" else "Wreck 拦截没装上: " .. tostring(werr))
			gModule, gModuleTable = ms, M
			gNote(`{ms:GetFullName()}: {hk and "hookfunction + 表字段" or "只换表字段"}; {#gHooks} 个函数: {table.concat(names, ", "):sub(1, 300)}`)
			pcall(function() -- 上值名字: 看它内部的状态叫什么 (有的环境没 debug.getupvalue)
				for i = 1, math.min(#gHooks, 24) do
					local e, ups, j = gHooks[i], {}, 1
					while debug.getupvalue and j < 9 do
						local n = debug.getupvalue(e.f, j)
						if not n then break end
						if n ~= "" then ups[#ups + 1] = n end
						j += 1
					end
					gNote(`  {e.n} @行{debug.info and debug.info(e.f, "l") or 0} 上值 {table.concat(ups, ","):sub(1, 100)}`)
				end
			end)
			return #gHooks > 0, (#gHooks > 0 and "installed" or "没有可用项")
		end
		local gReAt = 0 -- 上次重装钩子的时刻 (167)
		local STORE = { "bomb", "missile", "rocket", "torpedo", "warhead" } -- 143: 挂架上的弹药模型 (名字带这些的零件 / 它们的子件) 不关查询: 游戏要靠查询找它们
		local function isStore(d, root) -- d 往上 (到 root 之前) 有没有名字像弹药模型的
			local n = 0
			while d and d ~= root and n < 5 do
				local ok, nm = pcall(function() return d.Name end)
				if ok and type(nm) == "string" then
					local l = nm:lower()
					for _, w in ipairs(STORE) do if l:find(w, 1, true) then return true end end
				end
				local ok2, par = pcall(function() return d.Parent end)
				d = ok2 and par or nil
				n += 1
			end
			return false
		end
		-- Damage 拦截要求飞行 HUD 存在且最新存档明确 airborne=true；没有存档/状态未知时不挂钩，优先保护 GUI。
		local function flying()
			local pg = me and me:FindFirstChildOfClass("PlayerGui")
			if not (pg and pg:FindFirstChild("PlaneFlightHud")) then return false end
			return snap ~= nil and snap.airborne == true
		end
local clipSaved, clipOn, clipSeen = {}, false, 0 -- 飞机穿墙: 把自机零件的 CanCollide 关掉, 撞地时穿过去而不是卡在地形里
local function setClip(v)
	v = v and true or false
	if v == clipOn then return true end
	clipOn = v
	if not v then
		local n = 0
		for d in pairs(clipSaved) do if d.Parent and d.CanCollide == false then pcall(function() d.CanCollide = true end); n += 1 end end
		table.clear(clipSaved)
		gNote(`飞机穿墙: 关, 恢复 {n} 个零件的碰撞`)
		return true
	end
	clipSeen = 0
	gNote("飞机穿墙: 开, 每 0.5 秒把自机零件的 CanCollide 关掉 (撞地穿过去, 不卡地形)")
	return true
end
local function clipTick() -- 分帧补新零件: 飞机换件/重生后新零件也要关碰撞
	if not clipOn then return end
	local n = 0
	for _, pl in ipairs(planes) do
		if pl.mine and pl.model and pl.model.Parent then
			for _, d in ipairs(pl.model:GetDescendants()) do
				if d:IsA("BasePart") and d.CanCollide and not d.Anchored then
					clipSaved[d] = true
					if pcall(function() d.CanCollide = false end) then n += 1 end
				end
			end
		end
	end
	if n > 0 then clipSeen += n; gNote(`飞机穿墙: 本轮关掉 {n} 个零件碰撞 (累计 {clipSeen})`) end
end
local function setGuard(v)
        if v then
                if not flying() then
                        if #gHooks > 0 then clearHooks() end
                        restorePatches(gParts)
                        guardStat.s = "等飞行存档"
                        toast("已启用；收到 airborne=true 飞行存档后才安装保护钩子")
                        return true
                end
                guardStat.s = "安装中"
                gReAt, gAt = -1e9, -1e9 -- 让保护 tick 立刻装钩子 (它本来每 10 秒检查一次), 不在点击这一帧做扫描
                return true
        end
        if #gHooks > 0 then gNote(`关: {#gHooks} 个钩子已换回原函数`) end
        clearHooks()
        restorePatches(gParts)
        guardStat.s = "关"
        return true
		end
		feature{ kind = "tick", tick = function()
			if not F.pguard then return end
			local now = os.clock()
			if now - gAt < 0.5 then return end
			gAt = now
			if not flying() then
				if gWasFlying then
						gWasFlying = false
						local pg = me and me:FindFirstChildOfClass("PlayerGui")
						gNote(`飞行状态结束 (HUD={tostring(pg ~= nil and pg:FindFirstChild("PlaneFlightHud") ~= nil)} 存档 airborne={tostring(snap and snap.airborne)}, 拦 {gBlocked}); 钩子留着`)
				end
				-- 真机 05:22–05:29 记录: 钩子 48→0→48 来回掉了 6 次, 每次掉都是「最新存档 airborne 不是 true」; 落地/重生的存档一来保护就没了。装一次就留到用户关掉或本机模型没了。
				if next(gParts) then restorePatches(gParts) end
				gStoreN, gOff = 0, 0
				gReAt = 0
				return
			end
			if not gWasFlying then gWasFlying = true end
			if now - gReAt > (if #gHooks == 0 then 1 else 10) then -- 没装上时每秒重试一次 (别等 10 秒); 装上了才降到 10 秒一查 (模块被替换就重装)
				gReAt = now
				if scanVer == 0 then pcall(scan) end
				local ok, a, b = pcall(install)
				guardStat.s = (ok and a) and "已装" or ("未装: " .. tostring(ok and b or a))
				if ok and a then
					if b == "installed" then gNote("Damage 钩子已安装") end
				else gNote(`重装钩子没成: {tostring(ok and b or a)}`) end
			end
			gStoreN, gOff = 0, 0
				pcall(function() -- 飞机刚被销毁 / 换掉时这里会抛错, 不能让它把这一帧别的活儿带崩
					for _, p in ipairs(planes) do
						if p.mine and typeof(p.model) == "Instance" then
							for _, d in ipairs(p.model:GetDescendants()) do
								if d:IsA("BasePart") then
									if isStore(d, p.model) then gStoreN += 1 -- 143: 弹药模型留着, 别的零件照旧关掉
									elseif d.CanQuery then patchValue(gParts, d, "CanQuery", false)
									else gOff += 1 end -- 游戏自己已经关了查询: 不用补丁, 也不占还原记录
								end
							end
						end
					end
				end)
		end }
		guardLines = function(L)
			if not F.pguard and #gNotes == 0 then return end
			local np = 0
			for _ in pairs(gParts) do np += 1 end -- gParts 是集合 (零件当键), # 一直给 0
			L[#L + 1] = `-- 飞机不损坏: {tostring(F.pguard)} 钩子 {#gHooks} 拦 {gBlocked} 放 {gPassed} 零件 {np} 弹药模型 {gStoreN} 已关 {gOff} 状态={flying() and "飞行" or "未飞"} {guardStat.s}`
		if #gVerbOrd > 0 then
			local parts = {}
			for i = 1, math.min(#gVerbOrd, 6) do local n = gVerbOrd[i]; parts[#parts + 1] = `{n}×{gVerb[n]}` end
			L[#L + 1] = "  拦明细: " .. table.concat(parts, " ")
			if #gDmgO > 0 then
				local ds = {}
				for _, n in ipairs(gDmgO) do ds[#ds + 1] = `{n}×{gDmgN[n]}` end
				L[#L + 1] = "  Damage 调用: " .. table.concat(ds, " ")
			end
		end
			if #wOrd > 0 then
				local wl = {}
				for _, n in ipairs(wOrd) do wl[#wl + 1] = `{n}×{wCnt[n][1]}(拦 {wCnt[n][2]})` end
				L[#L + 1] = "  Wreck 调用: " .. table.concat(wl, " ")
			end
			for i = 1, math.min(#gNotes, 40) do L[#L + 1] = "  " .. gNotes[i] end
			table.clear(gNotes)
		end
		return setGuard
	end
	local setGuard = installGuard()
	local peakS, peakW, peakClock, inSpin = 0, 0, -1, false -- inSpin: 尾旋中 (角速大+速度低), 只在进入时记一条
	local dumpedFields = false -- 每架飞机只把存档字段全量列一次 (RCS 这类没钉上的资源靠它找)
 -- 本段飞行峰值: 速度/角速, clock 归零时清零
	local lastAim = nil -- 自动日志的方向标志候选上次输出表; 关掉探针后清空, 下次重新给全量
	local function planeLines(forLog)
		local pg = me:FindFirstChildOfClass("PlayerGui")
		local loadingGone = hadLoading and not (pg and pg:FindFirstChild("LoadingScreen"))
		if not forLog or scanVer == 0 or loadingGone or (#workspace:GetChildren() ~= wsN) or (os.clock() - lastRescanAt >= 15) then
			scan()
		end
		local L = {}
		if not forLog or logScan ~= scanVer then
			local envL = envSummary()
			local envS = table.concat(envL, "\n")
			local pL = {}
			for _, p in ipairs(planes) do
				local pos, vel = p.ref and fmt(p.ref.Position) or "?", p.ref and string.format("%.1f", p.ref.AssemblyLinearVelocity.Magnitude) or "?"
				pL[#pL + 1] = `  [{p.tag}] {p.path}{(p.mine and " ★我" or "")} | 件:{p.parts} 翼:{p.wings} 质量:{string.format("%.0f", p.mass)}{p.anchAsm and (" 锚组:" .. p.anchAsm) or ""}{p.infAsm and (" ∞组:" .. p.infAsm) or ""} 位置:{pos} 速:{vel}{(p.occ and " 乘员:" .. p.occ.Name or "")}`
				if #p.attrs > 0 then pL[#pL + 1] = `    attr: {table.concat(p.attrs, ", ")}` end
				if #p.vals > 0 then pL[#pL + 1] = `    vals: {table.concat(p.vals, ", ")}` end
				local hist = {}
				for nm, cnt in pairs(p.counts) do hist[#hist + 1] = `{nm}×{cnt}` end
				table.sort(hist)
				if #hist > 0 then
					local shown = {}
					for i = 1, math.min(#hist, 20) do shown[i] = hist[i] end
					pL[#pL + 1] = `    零件: {table.concat(shown, ", ")}{(#hist > 20 and ` …共{#hist}类` or "")}`
				end
				for _, r in ipairs(p.remotes) do pL[#pL + 1] = `    {r.ClassName} {r:GetFullName()}` end
			end
			local pS = table.concat(pL, "\n")
			local uiL = uiSummary()
			local uiDiff, uiCur = nil, nil
			if forLog then uiDiff, uiCur = logFmt.diff(lastUI, uiL, 60) end
			local gcL = if F.logdetail then gcProbe(if forLog then gcSeen else nil) else {}
			local chg = (not forLog) or (envS ~= lastEnvS) or (pS ~= lastPS) or (#remotes ~= lastRemN) or (forLog and #uiDiff > 0) or (#gcL > 0)
			if chg then
				L[#L + 1] = `-- Wing It 采集 · 飞机 {#planes} · Remote {#remotes} · 重扫于 {(scanAt or "从未")}`
				if not forLog or envS ~= lastEnvS then
					local same, now = 0, {}
					for _, s in ipairs(envL) do
						local k = envKey(s)
						now[k] = s
						if forLog and lastEnv[k] == s then same += 1 else L[#L + 1] = s end
					end
					if same > 0 then L[#L + 1] = `  (其余 {same} 行环境摘要同上)` end
					lastEnv, lastEnvS = now, envS
				end
				if not forLog or pS ~= lastPS then for _, s in ipairs(pL) do L[#L + 1] = s end; lastPS = pS end
				if not forLog or #remotes ~= lastRemN then
					L[#L + 1] = `-- Remote {#remotes}`
					for _, r in ipairs(remotes) do L[#L + 1] = `  {r.ClassName} {r:GetFullName()}` end
					lastRemN = #remotes
				end
				if forLog then
					lastUI = uiCur
					if #uiDiff > 0 then
						L[#L + 1] = `-- Wing It 界面读数 ({#uiL} 项, 只列相对上次变化; 全量用「写报告」)`
						for _, x in ipairs(uiDiff) do L[#L + 1] = "  " .. x end
					end
				elseif #uiL > 0 then
					L[#L + 1] = `-- Wing It 界面读数 ({#uiL})`
					for _, x in ipairs(uiL) do L[#L + 1] = x end
				end
				if #gcL > 0 then L[#L + 1] = `-- GC 气动/配置表 ({#gcL})`; for _, x in ipairs(gcL) do L[#L + 1] = x end end
			end
			if forLog then logScan = scanVer end
		end
		if flightOn() or snap then -- 开着或收到过存档就打 (对照日志要坡度/角速)
			local c = snap
			local roll = (F.prollR and "右" or "") .. (F.prollL and "左" or "")
			local maneuver = F.pmaneuver and string.format("高机动=开×%.1f", 1 + PMAN_BOOST) or "高机动=关"
			local holdActive, holdFallback, holdBlocked = 0, 0, 0
			if F.pfuelHold then
				for _, e in ipairs(fuel) do
					local h = held[e.t]
					if h and h[e.k] ~= nil and heldMeta[e.t] == getmetatable(e.t) then holdActive += 1
					else
						local okRead, value = pcall(function() return e.t[e.k] end)
						if okRead and type(value) == "number" then
							local okWrite = pcall(function() e.t[e.k] = value end)
							if okWrite then holdFallback += 1 else holdBlocked += 1 end
						else holdBlocked += 1 end
					end
				end
			end
			L[#L + 1] = `-- 飞行增强: 力度={S.pthrust}(生效 {string.format("%g", math.clamp(nn(S.pthrust), 0, THRUST_MAX))}) 按住加速={tostring(F.paccel)} 按住减速={tostring(F.pdecel)} 左移={tostring(F.pshiftL)} 右移={tostring(F.pshiftR)} {maneuver} 响应={tostring(F.presp)}/{S.presp} 翻滚={roll ~= "" and roll or "无"}/{S.proll} 油={tostring(F.oil)}(补满={tostring(F.pfuel)} 不扣={tostring(F.pfuelHold)}) 活表={#liveT}张 (候选 {(cands and #cands or 0)} / 钉 {#fuel} / 扫描 {scanN} / 未果 {fails} / 写 速{wrV} 气{wrS} 姿{wrR} 坡{wrB} 角{wrA} 移{wrP} 油{wrF} 省{fuelNear} / 钉 {tankPinN()}/{tankAll} 错钉 {tankMisN()} / 油箱表 {tankN}张 认{tankHits} 托{holdActive} 挡{holdDenied} 回填{holdFallback} 不可写{holdBlocked} 写失败{fuelWriteFail} / 位移速率 {string.format("%.0f", vNow)})`
			do -- 质量/油量读数: 判断「油是不是太多」只看这一行, 不靠「飞机倒没倒」这种主观描述
				local mOwn, oSum = 0, 0
				for _, p in ipairs(planes) do local pm = p.mass; if p.mine and type(pm) == "number" and pm > mOwn then mOwn = pm end end
				local inL, inO = 0, 0
				for _, e in ipairs(fuel) do local v = rawget(e.t, e.k); if type(v) == "number" then oSum += v; if e.kind == "liquid" then inL += v else inO += v end end end
				L[#L + 1] = `-- 质量: 装配体={mOwn > 0 and string.format("%.0f", mOwn) or "未知"} 钉住油合计={string.format("%.0f", oSum)} (液 {string.format("%.0f", inL)} / 氧 {string.format("%.0f", inO)}) 钉 {#fuel} 颗`
				do -- 能力清单: 依赖缺失的读数一律标 缺(依赖:x), 不用 —/0.0 冒充 (PlayerModule 缺失曾让一整块功能安静死掉 690 次)
					local function cap(n) local ok, v = pcall(function() return _G[n] end); return ok and v ~= nil end
					local ps = Players and Players.LocalPlayer and Players.LocalPlayer:FindFirstChild("PlayerScripts")
					L[#L + 1] = `-- 能力: getgc={cap("getgc") and "有" or "无"} getconnections={cap("getconnections") and "有" or "无"} getconstants={(cap("getconstants") or (debug and debug.getconstants)) and "有" or "无"} sethidden={cap("sethiddenproperty") and "有" or "无"} PlayerModule={ps and ps:FindFirstChild("PlayerModule") and "有" or "无"}`
				end
			end
			if c then
				local gb, gp = geoAtt(c.r, c.x, c.y, c.z)
				local spd = math.sqrt(c.vx * c.vx + c.vy * c.vy + c.vz * c.vz)
				local ang = math.sqrt(c.wx * c.wx + c.wy * c.wy + c.wz * c.wz)
				if c.clock < peakClock - 1 then peakS, peakW, inSpin, dumpedFields = 0, 0, false, false end -- clock 归零 = 换了一架
				peakClock = c.clock
				if spd > peakS then peakS = spd end
				if ang > peakW then peakW = ang end
				if ang > 1.2 and spd < 260 then
					if not inSpin then inSpin = true; L[#L + 1] = `  !! 进尾旋: 速={string.format("%.0f", spd)} 角速={string.format("%.2f", ang)} 油门={tostring(c.throttle)}` end
				elseif ang < 0.5 then
					if inSpin then inSpin = false; L[#L + 1] = "  !! 退出尾旋" end
				end
				L[#L + 1] = `  存档: clock={string.format("%.1f", c.clock)} airborne={tostring(c.airborne)} throttle={tostring(c.throttle)} 速={string.format("%.1f", math.sqrt(c.vx * c.vx + c.vy * c.vy + c.vz * c.vz))} 坡度={string.format("%.1f", math.deg(gb))}° 俯仰={string.format("%.1f", math.deg(gp))}° 角速=({string.format("%.3f", c.wx)},{string.format("%.3f", c.wy)},{string.format("%.3f", c.wz)}) levels={fmt(c.levels)} 本段峰值 速={string.format("%.0f", peakS)} 角速={string.format("%.2f", peakW)}`
				if F.pfuel or F.pfuelHold then L[#L + 1] = `  存档表加油: {tankSave.n} 处` .. (tankSave.ex and (" (例 " .. tankSave.ex .. ")") or "") end
				if F.pfuel then -- 每秒读一次 RCS 系统自己的量: 补满如果连 RCS 一起补上, 这个数就不该掉; 掉了说明 RCS 不在被钉的油箱里
					local okr, em = pcall(function()
						local pb = game:GetService("ReplicatedStorage"):FindFirstChild("PlaneBuilder")
						local fm = pb and pb:FindFirstChild("Fuel")
						local M = fm and require(fm)
						if type(M) ~= "table" then L[#L + 1] = "  RCS 液位: 拿不到 Fuel 模块"; return end
						local ok1, v1 = pcall(M.holds, "RCS", 1)
						local ok2, v2 = pcall(M.holds, "rcsFuel", 1)
						L[#L + 1] = `  RCS 液位: holds(RCS)={ok1 and tostring(v1) or "err"} holds(rcsFuel)={ok2 and tostring(v2) or "err"}`
					end)
					if not okr then L[#L + 1] = "  RCS 液位: 失败 " .. tostring(em) end
				end
				if not dumpedFields then -- 换机后第一次: 把存档顶层字段和每张油箱表的键全列出来
					dumpedFields = true
					local ks = {}
					for k in next, c do
						local v = rawget(c, k)
						ks[#ks + 1] = `{tostring(k)}:{type(v)}` .. (type(v) == "number" and ("=" .. string.format("%.6g", v)) or "")
					end
					table.sort(ks)
					L[#L + 1] = `  存档字段 ({#ks}): {table.concat(ks, " ")}`
					local tk = {}
					for name, t in pairs(c.tanks) do
						if type(t) == "table" then
							local sub = {}
							for k, v in next, t do sub[#sub + 1] = `{tostring(k)}=` .. (type(v) == "number" and string.format("%.6g", v) or type(v)) end
							table.sort(sub)
							tk[#tk + 1] = `{name}[{table.concat(sub, ",")}]`
						end
					end
					table.sort(tk)
					if #tk > 0 then L[#L + 1] = `  油箱字段: {table.concat(tk, " ")}` end
					local okRcs, errRcs = pcall(function() -- RCS 是独立资源 (HUD: "175 L of RCS fuel"): 用 Fuel 模块问一次它叫什么、怎么算
						local pb = game:GetService("ReplicatedStorage"):FindFirstChild("PlaneBuilder")
						local fm = pb and pb:FindFirstChild("Fuel")
						local okReq, mod = pcall(require, fm)
						if not okReq or type(mod) ~= "table" then L[#L + 1] = `  RCS 探针: Fuel 取不到 ({tostring(fm)})`; return end
						local out = {}
						for _, nm in ipairs({ "rcs", "RCS", "mono", "rcsFuel", "propellant", "oxidiser" }) do
							for _, fn in ipairs({ "contents", "capacity", "holds", "systems", "usable", "litres" }) do
								local f = rawget(mod, fn)
								if type(f) == "function" then
									local okc, r1, r2 = pcall(f, nm, 1)
									out[#out + 1] = `{fn}({nm})=` .. (okc and (tostring(r1) .. (r2 ~= nil and ("/" .. tostring(r2)) or "")) or ("err:" .. tostring(r1))):sub(1, 48)
								end
							end
						end
						for i = 1, #out, 3 do L[#L + 1] = "  RCS 探针: " .. table.concat(out, " ", i, math.min(i + 2, #out)) end
					end)
					if not okRcs then L[#L + 1] = "  RCS 探针: 失败 " .. tostring(errRcs) end
				end
				local n = 0
				for k, t in pairs(c.tanks) do
					n += 1
					if n > 2 then break end
					L[#L + 1] = `  tanks.{k}={fmt(t, 0, 300)}`
				end
			end
			for i = 1, math.min(#liveT, 8) do
				local e = liveT[i]
				local b, t, p = e.b, e.t, {}
				if b.pos then p[#p + 1] = `位置={bname(b.pos)}` end
				if b.vel then local x, y, z = get3(t, b.vel); p[#p + 1] = `速度={bname(b.vel)}={string.format("%.1f", math.sqrt(x * x + y * y + z * z))}` end
				if b.ang then p[#p + 1] = `角速={bname(b.ang)}` end
				if b.rot then p[#p + 1] = `姿态={bname(b.rot)}` end
				if b.thr then p[#p + 1] = `油门={tostring(b.thr)}` end
				if b.ck then p[#p + 1] = `时钟={tostring(b.ck)}={tostring(rawget(t, b.ck))}` end
				if b.spd then p[#p + 1] = `速度={b.spd}={string.format("%.2f", nn(rawget(t, b.spd)))}×{string.format("%.3f", b.spdK)}` end
				if b.bank then p[#p + 1] = `坡度={b.bank}={string.format("%.3f", nn(rawget(t, b.bank)))}×{string.format("%.3f", b.bankK)}` end
				if b.pqr then p[#p + 1] = "角速=p/q/r" end
				if b.cam then p[#p + 1] = "相机表(不写)" end
				L[#L + 1] = `  活表[{i}] [{e.src}] {table.concat(p, " ")}`
			end
			for i = 1, math.min(#fuel, 10) do
				local e = fuel[i]
				L[#L + 1] = `  钉[{i}] {e.n} = {tostring(e.t[e.k])} (目标 {e.g}){held[e.t] and " 接管" or ""}{F.pfuelHold and type(e.hold) == "number" and (" 不扣保持 " .. e.hold) or ""}`
			end
			if sumNote then L[#L + 1] = `  {sumNote}` end
			for i = 1, math.min(#notes, 18) do L[#L + 1] = `  {notes[i]}` end
			table.clear(notes)
			sumNote = nil
		end
		if F.pmaneuver or F.wdiag then
			local aimL = uiAimSummary()
			if forLog then
				local diff, cur = logFmt.diff(lastAim or {}, aimL, 40)
				lastAim = cur
				if #diff > 0 then
					L[#L + 1] = `-- 活动方向标志候选 ({#aimL} 项, 只列相对上次变化; 全量用「写报告」)`
					for _, line in ipairs(diff) do L[#L + 1] = "  " .. line end
				end
			else
				L[#L + 1] = `-- 活动方向标志候选 ({#aimL})`
				for _, line in ipairs(aimL) do L[#L + 1] = line end
			end
		else lastAim = nil end
		if guardLines then pcall(guardLines, L) end -- 保护状态异常时也不能让飞机段 dump 崩掉
		return L
	end

	local weapStatus -- 武器段装好后赋一个函数: 追加到飞机页状态行后面
	feature{ kind = "page", id = "plane", tab = "机", info = function()
		return `飞机={#planes}`
			.. (flightOn() and ` 加/减/左/右/滚/响/油={tostring(F.paccel)}/{tostring(F.pdecel)}/{tostring(F.pshiftL)}/{tostring(F.pshiftR)}/{(F.prollR and "右" or F.prollL and "左" or "无")}/{tostring(F.presp)}/{(F.oil or "fill")} 活表{#liveT} 钉{#fuel}` or "")
			.. (weapStatus and weapStatus() or "")
	end }
	feature{ group = "飞行",  kind = "num", key = "pthrust", def = 200, label = "力度" }
	feature{ group = "飞行",  key = "pbind", def = false, label = "后台绑活表" } -- 开着才在天上自动做整遍 GC 找活表: 1~2 次存档内绑好; 关着要按住飞行钮才找 -- 加速每秒多走多少格 / 减速每秒少走多少格 / 左右移每秒横着走多少格 (上限 3000)
	feature{ group = "飞行",  kind = "cycle", key = "pchan", save = "pchan", def = 1, cycle = { 1, 2, 3 }, -- 156 通道, 157 循环钮, 158 半行短文字
		text = { [1] = "挪位置", [2] = "按键油门", [3] = "双管齐下" }, lit = true,
		set = function(v) S.pchan = v end, init = function() S.pchan = F.pchan or 1 end } -- 156: 1 = v135 老路挪位置 (修了相机表误写); 2 = VIM 真键盘油门键 + 活表油门字段; 3 = 两个都上
	-- 记录输入边沿，不等下一次周期采样。相机与观察对象分开，不能把相机位移当机速。
	local function tracedHold(label)
		return function(v)
			if F.rec and F.logdetail and logFns.writeLog then pcall(function()
				local cam = workspace.CurrentCamera
				local subj = cam and cam.CameraSubject
				local part = subj and (if subj:IsA("BasePart") then subj elseif subj:IsA("Humanoid") then subj.RootPart else nil)
				local offset = if cam and part then tostring(part.CFrame:PointToObjectSpace(cam.CFrame.Position)) else "未知"
				logFns.initLog()
				logFns.writeLog(string.format("\n飞行输入 t=%.3f %s %s 通道=%s 镜头位置=%s 相对观察对象=%s\n", os.clock(),label,if v then "按下" else "松开",tostring(S.pchan),tostring(cam and cam.CFrame.Position),offset), false)
			end) end
			return setFlight(v)
		end
	end
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "paccel", label = "▲ 加速", h = 36, set = tracedHold("加速") }
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "pdecel", label = "▼ 减速", h = 36, set = tracedHold("减速") }
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "pshiftL", label = "◀ 左移", h = 36, set = tracedHold("左移") }
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "pshiftR", label = "▶ 右移", h = 36, set = tracedHold("右移") }
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "prollL", label = "↺ 左滚", h = 36, set = setFlight }
	feature{ group = "飞行",  kind = "hold", layout = "pair", w = 0.5, key = "prollR", label = "↻ 右滚", h = 36, set = setFlight }
	feature{ group = "飞行",  kind = "num", key = "proll", def = 90, label = "滚速°/秒" }
	-- 154 飞测: 按一下采 8 秒位移样本 (活表位置), 到点自动算 速度 初/末/最快 + 转弯率 均/峰, 写进日志和备注。
	--   加减速无用 / 转向很慢 两件事都拿数字说话: 测加速就按住 ▲加速, 测转弯就平飞拉一个弯
	local flyUntil, flyAt, flyS = 0, -1e9, nil -- 结束时刻 / 上次采样时刻 / 样本 {{t,x,y,z}}
	local function flyPos() -- 采样点: 活表位置优先 (每帧都动), 没有就拿存档位置 (5 秒一张, 只够粗测)
		for i = 1, #liveT do
			local e = liveT[i]
			if e.b.pos then
				local x, y, z = get3(e.t, e.b.pos)
				if x then return x, y, z end
			end
		end
		if snap then return snap.x, snap.y, snap.z end
		return nil
	end
	local function flyReport() -- 样本 → 速度 (初→末/最快) + 转弯率 (均/峰): 速度 = |Δ位移|/Δt, 转弯率 = 水平方向变化/Δt
		local s, n = flyS or {}, #(flyS or {})
		if n < 4 then
			return `飞测: 样本 {n} 个太少 (活表没认出? 上飞机按住「▲ 加速」一秒再松, 等下一次存档 (≤5 秒) 认出活表再测)`
		end
		local v0, v1, vmax, vsum, nV, trSum, trMax, nT, hPrev = nil, nil, 0, 0, 0, 0, 0, 0, nil
		for i = 2, n do
			local a, b = s[i - 1], s[i]
			local dt = b.t - a.t
			if dt > 0.01 then
				local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
				local v = math.sqrt(dx * dx + dy * dy + dz * dz) / dt
				if v > 0.5 then -- 停着不动的间隔不算速度; 转弯率只在动的时候有意义
					if v0 == nil then v0 = v end
					v1 = v
					vmax = math.max(vmax, v)
					vsum += v; nV += 1
					local h = math.deg(math.atan2(dx, dz)) -- 小段位移上的航向近似 (行星弯度忽略)
					if hPrev then
						local d = h - hPrev
						while d > 180 do d -= 360 end
						while d < -180 do d += 360 end
						trSum += math.abs(d) / dt; trMax = math.max(trMax, math.abs(d) / dt); nT += 1
					end
					hPrev = h
				end
			end
		end
		if nV == 0 then return `飞测: {n} 个样本飞机都没动 (停着测不出)` end
		local dv = v1 - v0
		return `飞测 {string.format("%.1f", s[n].t - s[1].t)}s {n}样本: 速度 {string.format("%.0f", v0)} → {string.format("%.0f", v1)} 格/秒 (Δ{string.format("%+.0f", dv)} 最快 {string.format("%.0f", vmax)}) | 转弯率 均 {string.format("%.1f", trSum / math.max(1, nT))}°/s 峰 {string.format("%.1f", trMax)}°/s (转弯率≈0 说明没转弯/活表是死值)`
	end
	local function flyTick()
		if not flyS then return end
		local now = os.clock()
		if now < flyUntil then
			if now - flyAt >= 0.15 then
				flyAt = now
				local x, y, z = flyPos()
				if x then flyS[#flyS + 1] = { t = now, x = x, y = y, z = z } end
			end
			return
		end
		local line = flyReport()
		flyS = nil
		notes[#notes + 1] = line
		toast(line)
		if logFns and logFns.initLog and logFns.writeLog then
			logFns.initLog()
			logFns.writeLog(`\n── 飞测 {os.date("%Y-%m-%d %H:%M:%S")} ──\n{line}\n`, false)
		end
	end
	feature{ group = "飞行",  kind = "btn", label = "飞测 8s", fn = function()
		flyS, flyAt, flyUntil = {}, -1e9, os.clock() + 8
		toast("飞测开始 (8 秒): 期间做 加速/减速/转弯 动作, 到点自动把速度和转弯率写进日志")
	end }
	feature{ group = "飞行",  key = "presp", label = "响应", num = { "presp", 1.5 }, set = setFlight }
	feature{ group = "飞行", layout = "pair", key = "pmaneuver", label = "高机动", set = setFlight }
	-- 167 去重: 「无限油」+「不扣油*」两个开关说同一件事 → 一个三档钮 (关 / 补满 / 不扣)。
		-- 内部仍用 F.pfuel (补满) 和 F.pfuelHold (接管写入), 只是不再各占一个控件。
		local function setOil(v, quiet)
			local want, hold = v ~= "off", v == "hold"
			if want ~= not not F.pfuel then
				F.pfuel = want
				if not setFlight(want) then F.pfuel = false; return false end
			end
			if hold ~= not not F.pfuelHold then F.pfuelHold = hold; setHold(hold, quiet) end
			return true
		end
		feature{ group = "保护", layout = "pair", kind = "cycle", key = "oil", save = "oil", def = "fill", cycle = { "off", "fill", "hold" },
			text = { off = "油 关", fill = "油 补满", hold = "油 不扣" }, lit = true, set = setOil, off = function() setOil("off") end,
			init = function()
				local ok, applied = pcall(setOil, F.oil or "fill", true)
				if not ok or applied == false then
					setOil("off")
					if W.pfuel then W.pfuel(false, true) end
					if W.pfuelHold then W.pfuelHold(false, true) end
					if W.oil then W.oil("off", true) else F.oil = "off" end
					toast("飞行增强未就绪: 油量模式已退回关闭")
				end
			end } -- 启动失败回退; 卸载时先解除油量表接管并恢复原元表
		feature{ group = "保护",  hidden = true, key = "pwatch", def = true, set = syncHook } -- 关掉飞行开关也记录坡度/角速
		feature{ group = "保护",  hidden = true, key = "pfuel", def = true, set = setFlight }
		feature{ group = "保护",  hidden = true, key = "pfuelHold", set = setHold }
	feature{ group = "保护", layout = "pair", key = "pguard", label = "飞机不损坏", set = setGuard, off = function() setGuard(false) end }
	feature{ group = "保护", layout = "pair", key = "pnoclip", label = "飞机穿墙", set = setClip, off = function() setClip(false) end } -- 撞地穿过去, 不卡地形
	feature{ kind = "tick", tick = function(dt)
		local fok = pcall(flyTick) -- 154 飞测采样/汇报: 出错就作废本轮, 不影响飞行增强
		if not statAt or os.clock() - statAt > 0.5 then
				pcall(trackStuck)
				pcall(clipTick)
			statAt = os.clock()
			local w = W.plane_status
			if w and w.Parent then w.Text = if F.pguard then `机 {#planes} · 不损坏 开 · 拦 {guardStat.b} / 放 {guardStat.p} · {guardStat.s}` else `机 {#planes} · 不损坏 关` end
		end
		if not fok then flyS = nil end
		pcall(thrIn, if nn(S.pchan) >= 2 then (F.paccel and 1 or 0) - (F.pdecel and 1 or 0) else 0) -- 156: 通道 2/3 才打油门键; 通道 1 传 0 (顺手把万一按着的键抬起)
		if not flightOn() then return end
		local ok, err = pcall(assist, dt)
		if not ok then
			cands, fails, lastFind, resetWhy = nil, 0, -1e9, "出错"
			table.clear(liveT); table.clear(liveOf)
			for i = #fuel, 1, -1 do holdOff(fuel[i].t) end
			table.clear(fuel)
			tankRetryAt, tankNoNew = -1e9, 0
			tankStale = true -- 143: 新飞机可能换一批油箱表: 下一步重走一遍候选 (分帧, 不卡)
			warn(`[Selfblox] 飞行增强: {tostring(err)}`)
		end
	end }
	feature{ group = "保护",  kind = "text", key = "plane_status", label = "就绪 · 录制开关在志页", init = function()
		if F.pfuel and not setFlight(true) then
			setOil("off")
			if W.pfuel then W.pfuel(false, true) end
			if W.pfuelHold then W.pfuelHold(false, true) end
			if W.oil then W.oil("off", true) end
			toast("飞行增强未就绪: 油量模式已退回关闭")
		end -- 默认开关要安装 hook; 失败时同步关闭油量模式并恢复接管状态
		pcall(scan)
	end }
	feature{ kind = "dump", key = "plane", dump = planeLines }

	installPlaneProbes({ RS = RS, ncAdd = ncAdd, feature = feature, planes = planes, liveT = liveT, get3 = get3 })
	pcall(syncHook) -- 注册完把记录钩子挂上
	weapStatus = installPlaneWeapons({ F = F, W = W, Http = Http, RS = RS, clock = clock, delay = delay, feature = feature, fmt = fmt, logFns = logFns, me = me, ncAdd = ncAdd, ncDel = ncDel, on = on, ownTbl = ownTbl, planes = planes, say = say, spawn = spawn, toast = toast })
end
installPlane(C)

local function installPrelude(C)
	local opt, F = C.opt, C.F
local only = opt("only", nil) -- _G.SB.only = {"moc","sibs"} 只装一部分
local function wanted(id) return type(only) ~= "table" or table.find(only, id) ~= nil end
-- 显示叠层独立于页签；保留旧配置及 only 中的 hud 模块名。
F.stats, F.arrow, F.esp = opt("stats", true), opt("arrow", true), opt("esp", true)
	C.wanted = wanted
end
installPrelude(C)
local function installHud(C)
	local wanted, runtimeHooks = C.wanted, C.runtimeHooks
	local clock, on, mk, hum, root, Players, RunService, me, ROOT, FONT, WHITE, gui, TS_TITLE, pos, F = C.clock, C.on, C.mk, C.hum, C.root, C.Players, C.RunService, C.me, C.ROOT, C.FONT, C.WHITE, C.gui, C.TS_TITLE, C.pos, C.F
if wanted("hud") and (F.stats or F.arrow or F.esp) then
	local Stats = game:GetService("Stats")
	local FX = mk("Folder", { Name = "Selfblox_FX" }, ROOT)
	runtimeHooks.FX = FX
	local bar, arrow, arrowTxt
	local esp, frames, fps, tick = {}, 0, 0, os.clock()
	local function espAdd(pl)
		if not F.esp or pl == me or esp[pl] then return end
		local hl = mk("Highlight", { FillTransparency = 0.6, OutlineTransparency = 0.2, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Enabled = false }, FX) -- ponytail: 引擎同时只画 31 个 Highlight, 更多人时超出的不显示
		local bb = mk("BillboardGui", { Size = UDim2.fromOffset(160, 16), StudsOffsetWorldSpace = Vector3.yAxis * 3.2, AlwaysOnTop = true, Enabled = false }, FX)
		esp[pl] = { hl, bb, mk("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = FONT, TextSize = TS_TITLE, TextStrokeTransparency = 0.5 }, bb) }
	end
	local function espDrop(pl) local e = esp[pl]; if e then e[1]:Destroy(); e[2]:Destroy(); esp[pl] = nil end end
	local function hudInit()
		bar = mk("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 2), Size = UDim2.fromOffset(0, 16), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, RichText = true, Font = Enum.Font.Gotham, TextSize = TS_TITLE, TextColor3 = WHITE, TextStrokeTransparency = 0.6 }, gui)
		arrow = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 3), BackgroundColor3 = Color3.fromRGB(150, 225, 200), BackgroundTransparency = 0.3, BorderSizePixel = 0, Visible = false }, gui)
		arrowTxt = mk("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(90, 14), BackgroundTransparency = 1, Font = FONT, TextSize = TS_TITLE, TextColor3 = Color3.fromRGB(150, 225, 200), TextStrokeTransparency = 0.5, Visible = false }, gui)
		for _, pl in ipairs(Players:GetPlayers()) do espAdd(pl) end
		on(Players.PlayerAdded, espAdd)
		on(Players.PlayerRemoving, espDrop)
	end
	local function hudRender()
		frames += 1
		local cam, r, now = workspace.CurrentCamera, root(), os.clock()
		local shown = false
		if F.arrow and cam then
			local h = hum()
			local a = h and h.SeatPart and h.SeatPart.AssemblyRootPart or r
			local v = a and a.AssemblyLinearVelocity
			if v and v.Magnitude > 0.5 then
				local from = a.Position + Vector3.yAxis * (a.Size.Y / 2 + 2)
				local p1, ok1 = cam:WorldToViewportPoint(from)
				local p2, ok2 = cam:WorldToViewportPoint(from + v.Unit * math.clamp(v.Magnitude * 0.16, 3, 8))
				if ok1 and ok2 then
					local d, cx, cy = Vector2.new(p2.X - p1.X, p2.Y - p1.Y), (p1.X + p2.X) / 2, (p1.Y + p2.Y) / 2
					arrow.Position, arrow.Size, arrow.Rotation = UDim2.fromOffset(cx, cy), UDim2.fromOffset(d.Magnitude, 3), math.deg(math.atan2(d.Y, d.X))
					arrowTxt.Position, arrowTxt.Text = UDim2.fromOffset(cx, cy - 4), string.format("%.0f", Vector3.new(v.X, 0, v.Z).Magnitude) .. (math.abs(v.Y) > 0.5 and string.format(" %+.0f", v.Y) or "")
					shown = true
				end
			end
		end
		arrow.Visible, arrowTxt.Visible = shown, shown
		if now - tick < 0.2 then return end
		fps, frames, tick = frames / (now - tick), 0, now
		bar.Visible = F.stats
		if F.stats then
			local pos = r and string.format("%.0f %.0f %.0f", r.Position.X, r.Position.Y, r.Position.Z) or "-"
			bar.Text = string.format("<font color='#89dceb'>%.0f</font>  <font color='%s'>%.0f</font>  <font color='#c8b4eb'>%.0f</font>  <font color='#ebc896'>%s</font>  <font color='#eb96aa'>%d/%d</font>  <font color='#d2d4de'>%s</font>",
				me:GetNetworkPing() * 1000, (if fps >= 50 then "#aae696" else "#eb7878"), fps, Stats:GetTotalMemoryUsageMb(), clock(), #Players:GetPlayers(), Players.MaxPlayers, pos) -- 数字不带单位, 靠颜色认: 青=延迟 绿/红=帧率 紫=内存 黄=时间 粉=人数 灰=坐标
		end
		for pl, e in pairs(esp) do
			local c = pl.Character
			local h, hr = c and c:FindFirstChildOfClass("Humanoid"), c and c:FindFirstChild("HumanoidRootPart")
			local show = F.esp and h ~= nil and hr ~= nil and h.Health > 0
			e[1].Enabled, e[2].Enabled = show, show
			if show then
				local colr = pl.Team and pl.TeamColor.Color or Color3.fromHSV((pl.UserId * 0.618) % 1, 0.65, 1)
				e[1].Adornee, e[1].FillColor, e[1].OutlineColor = c, colr, colr
				e[2].Adornee, e[3].TextColor3 = hr, colr
				e[3].Text = pl.DisplayName .. (r and string.format(" %.0f", (hr.Position - r.Position).Magnitude) or "")
			end
		end
	end
	hudInit()
	on(RunService.PreRender, hudRender)
end

end
installHud(C)
local function installFinalize(C)
	local opt, persistConfig, save, clock, withinScope, withScope, spawn, dumpKeys, on, mk, hum, root, lit, ord, ui, row, text, btn, toggle, num, toast, VERSION, RunService, Http, me, saved, needsConfigMigration, KNOWN, LOGFILE, DUMPFILE, alive, DUMP, rootScope, ownTbl, ROW, gui, TS_HEAD, heldReleases, cam0, vp, pos, title, body, scroll, fitActivePage, tabs, runtimeHooks, F, S, W, FEATURES, ACTIVE, FEATURE_RUNTIME, KIND, NOUI = C.opt, C.persistConfig, C.save, C.clock, C.withinScope, C.withScope, C.spawn, C.dumpKeys, C.on, C.mk, C.hum, C.root, C.lit, C.ord, C.ui, C.row, C.text, C.btn, C.toggle, C.num, C.toast, C.VERSION, C.RunService, C.Http, C.me, C.saved, C.needsConfigMigration, C.KNOWN, C.LOGFILE, C.DUMPFILE, C.alive, C.DUMP, C.rootScope, C.ownTbl, C.ROW, C.gui, C.TS_HEAD, C.heldReleases, C.cam0, C.vp, C.pos, C.title, C.body, C.scroll, C.fitActivePage, C.tabs, C.runtimeHooks, C.F, C.S, C.W, C.FEATURES, C.ACTIVE, C.FEATURE_RUNTIME, C.KIND, C.NOUI
	local wanted = C.wanted
for _, e in ipairs(FEATURES) do if e.kind == "page" and wanted(e.id) then ACTIVE[#ACTIVE + 1] = e end end
local pages, pageHeights, tabBtns, BUILT, FAILED = {}, {}, {}, {}, {}
-- 页面高度在构建时按实际排入的行高显式算好并写进 Frame.Size; 切页直接写 CanvasSize, 不依赖隐藏容器上的 AutomaticSize 重算。
local function show(name)
	local selected = pages[name]
	if not selected then return false end
	for n, pg in pairs(pages) do
		pg.Visible = n == name
		lit(tabBtns[n], n == name)
	end
	local height = pageHeights[name] or 0
	selected.Size = UDim2.new(1, 0, 0, height)
	scroll.CanvasSize = UDim2.new(0, 0, 0, height)
	scroll.CanvasPosition = Vector2.zero
	fitActivePage()
	save("tab", name)
	return true
end
do
	local page, pid, cur, used, curH, curKids
	local curGroup, curGName -- 当前分组容器/名称; 保留布局边界, 不显示独立标题
	-- 收行: 三列/两列/重要单列由 feature.layout 明确决定; 不足一行的遗留控件均分, 不留空白。
	local function closeRow()
		if cur and curKids and #curKids > 0 and used < 0.999 then
			local each = 1 / #curKids
			for _, c in ipairs(curKids) do
				if c and c.Parent then c.Size = UDim2.new(each, 0, c.Size.Y.Scale, c.Size.Y.Offset) end
			end
		end
		cur, curKids, used, curH = nil, nil, 0, nil
	end
	-- 显式记账: 行创建时就把自身高度累加到所属分组与当前页面, 页面/分组结束时写死 Size, 不再让引擎对隐藏容器做 AutomaticSize 重算。
	local pageH, groupH = 0, 0
	local function measure(container, h)
		local height = h or ROW
		if page == nil then return height end
		if curGroup ~= nil and container == curGroup then groupH += height end
		pageH += height
		return height
	end
	local function closeGroup()
		if curGroup and curGroup.Parent then curGroup.Size = UDim2.new(1, 0, 0, groupH) end
		groupH = 0
	end
	local function closePage()
		if page then page.Size = UDim2.new(1, 0, 0, pageH); pageHeights[pid] = pageH end
		pageH, groupH = 0, 0
	end
	for _, e in ipairs(FEATURES) do
		local k = if e.hidden then "tick" else e.kind or "toggle"
		if k == "page" then
			closeRow()
			closeGroup()
			closePage()
			page, pid, cur, curGroup, curGName = nil, e.id, nil, nil, nil
			if wanted(e.id) then
				page = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, Visible = false, LayoutOrder = ord() }, scroll)
				mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, page)
				pages[e.id] = page
				pageHeights[e.id] = 0
				tabBtns[e.id] = btn(tabs, e.tab, function() show(e.id) end, 1 / #ACTIVE)
			end
		elseif page then
			-- 分组只隔离排版, 不显示独立标题; 组内项目始终展开, 长页面统一由菜单滚动条浏览。
			if e.group ~= curGName then
				closeRow()
				closeGroup()
				curGName, cur, used, curH, curGroup = e.group, nil, 0, nil, nil
				if e.group then
					curGroup = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, LayoutOrder = ord() }, page)
					mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, curGroup)
				end
			end
			local parent, w, controlW, full = curGroup or page, e.w or (if k == "text" then 1 else 1/3), nil, false
			if NOUI[k] then -- 无控件，不消耗行宽
			elseif w < 1 then
				local h = e.h or ROW
				if not cur or used + (e.unitW or w) > 1.001 or curH ~= h then closeRow(); cur, curKids, used, curH = row(curGroup or page, measure(curGroup or page, h)), {}, 0, h end
				used, parent, controlW = used + w, cur, w
			else
				closeRow() -- 全宽控件自己一行; 后面的半行另起
				if e.h then cur, curKids, used, curH = row(curGroup or page, measure(curGroup or page, e.h)), {}, 0, nil; parent, controlW = cur, 1; full = true
				else parent, controlW, full = row(curGroup or page, measure(curGroup or page, ROW)), 1, true end
			end
			local ctl
			local featureScope = rootScope:child()
			ownTbl[featureScope] = true
			local ok, err = pcall(function()
				withScope(featureScope, function()
					ctl = KIND[k](e, parent, controlW)
					if e.init then e.init(page) end
					if e.tick then
						local tickConnection
						tickConnection = on(e.sig == "render" and RunService.PreRender or RunService.PreSimulation, function(dt)
							if not e.key or F[e.key] then
								local okTick, errTick = pcall(function() withinScope(featureScope, function() e.tick(dt) end) end)
								if not okTick then
									local runtime = FEATURE_RUNTIME[e]
									if runtime then runtime.failed = true end
									if e.key then
										if e.kind == "cycle" then
										F[e.key] = e.cycle[1]
										if type(W[e.key]) == "function" then W[e.key](e.cycle[1], true) end
										else
										F[e.key] = false
										if type(W[e.key]) == "function" then W[e.key](false, true) end
										end
									end
									pcall(function() tickConnection:Disconnect() end)
									if e.off then pcall(function() withinScope(featureScope, e.off) end) end
									-- 不 close 该功能作用域: 控件(trackInstance)挂在它下面, close 会把按钮 Destroy -> 一点就「没按钮了」; 停 tick(F 已置 false)即可, 作用域随 rootScope 卸载时再清
									warn(`[Selfblox] {(e.label or e.key)} tick: {tostring(errTick)}`)
								end
							end
						end)
					end
					if e.loop then spawn(function() -- 慢循环归属功能作用域; 卸载/初始化回滚时可取消
						while alive.value and not featureScope.closed do
							task.wait(type(e.every) == "function" and e.every() or e.every or 1)
							if alive.value and not featureScope.closed and (not e.key or F[e.key]) then
								local ok2, err2 = pcall(function() return withinScope(featureScope, e.loop) end)
								if not ok2 then if e.onerr then e.onerr(err2) else warn(`[Selfblox] {(e.label or e.key)}: {tostring(err2)}`) end end
							end
						end
					end) end
				end)
			end)
			if ok then
				local runtime = FEATURE_RUNTIME[e] or {}; runtime.page, runtime.scope = pid, featureScope; FEATURE_RUNTIME[e] = runtime
				if not NOUI[k] then
					if full then closeRow() elseif curKids and ctl then curKids[#curKids + 1] = ctl end
				end
				BUILT[#BUILT + 1] = e

				if e.dump then DUMP[e.key] = e.dump end
			else
				local runtime = FEATURE_RUNTIME[e] or {}
				runtime.page, runtime.scope, runtime.failed = pid, featureScope, true
				FEATURE_RUNTIME[e] = runtime
				if e.key then
					if e.kind == "cycle" then F[e.key] = e.cycle[1]; if type(W[e.key]) == "function" then W[e.key](e.cycle[1], true) end
					else F[e.key] = false; if type(W[e.key]) == "function" then W[e.key](false, true) end end
				end
				if e.off then pcall(function() withinScope(featureScope, e.off) end) end
				featureScope:close()
				local what = e.label or e.key or k
				FAILED[#FAILED + 1] = `{pid} {what}: {tostring(err)}`
				warn(`[Selfblox] {FAILED[#FAILED]}`)
				measure(page, ROW)
				text(page, `✗ {what}`)
			end
		end
	end
	closeRow() -- 最后一页最后一行也要摊平
	closeGroup()
	closePage()
end
if #ACTIVE > 0 then show(pages[opt("tab", "moc")] and opt("tab", "moc") or ACTIVE[1].id) end
do -- 旧版本留在 Selfblox.json 里本版不读不写的键: 清一次, 有删才写盘
	local stale = 0
	for k in pairs(saved) do if not KNOWN[k] then saved[k] = nil; stale += 1 end end
	if stale > 0 or needsConfigMigration then persistConfig() end
end

runtimeHooks.pageInfos = function() -- 各页运行态: 注册/成功/失败/控件/布局高度, 用于定位空白页
	local o = {}
	for _, p in ipairs(ACTIVE) do
		local ok, v = pcall(function()
			local registered, built, failed, controls = 0, 0, 0, 0
			local t = {}
			for _, e in ipairs(FEATURES) do
				local runtime = FEATURE_RUNTIME[e]
				if runtime and runtime.page == p.id then
					registered += 1
					if runtime.failed then failed += 1 else built += 1 end
					local k = e.kind or "toggle"
					if not runtime.failed and not NOUI[k] then controls += 1 end
					if not runtime.failed then
						if k == "toggle" then t[#t + 1] = `{e.label or e.key}={tostring(F[e.key])}`
						elseif k == "num" then t[#t + 1] = `{e.key}={tostring(S[e.key])}`
						elseif k == "cycle" then t[#t + 1] = `{e.key}={tostring(F[e.key])}` end
					end
				end
			end
			local pg = pages[p.id]
			local layout = pg and pg:FindFirstChildOfClass("UIListLayout")
			local layoutHeight = layout and layout.AbsoluteContentSize.Y or -1
			local pageHeight = pg and pg.AbsoluteSize.Y or -1
			local visible = pg and pg.Visible or false
			t[#t + 1] = string.format("页诊断[注册%d 成功%d 失败%d 控件%d 可见%s 内容高%.1f 页高%.1f]", registered, built, failed, controls, tostring(visible), layoutHeight, pageHeight)
			if p.info then t[#t + 1] = p.info() end
			return table.concat(t, " ")
		end)
		o[#o + 1] = `{p.id} {(ok and tostring(v) or ("INFO 报错: " .. tostring(v)))}`
	end
	return o
end

local function dumpLines()
	local L = { "==== Selfblox 诊断 " .. os.date("%Y-%m-%d ") .. clock(true) .. " ====",
		`脚本={VERSION} 页签={tostring(saved.tab)} place={game.PlaceId} 地图={tostring(game.Name)}`,
		`配置 {Http:JSONEncode(saved)}`,
		`执行器 isfile={tostring(isfile ~= nil)} writefile={tostring(writefile ~= nil)} appendfile={tostring(appendfile ~= nil)} listfiles={tostring(listfiles ~= nil)} delfile={tostring(delfile ~= nil)} setclipboard={tostring(setclipboard ~= nil)} gethui={tostring(gethui ~= nil)} hookmetamethod={tostring(hookmetamethod ~= nil)} newcclosure={tostring(newcclosure ~= nil)} getnamecallmethod={tostring(getnamecallmethod ~= nil)}`,
		"角色 " .. tostring(me.Name) .. " 队=" .. tostring(me.Team and me.Team.Name) .. " 坐=" .. tostring(hum() and hum().SeatPart and (hum().SeatPart:GetFullName())) .. " 根=" .. tostring(root() and root().Anchored) }
	local r = root()
	if r then L[#L + 1] = string.format("角色 位置=(%.0f,%.0f,%.0f) 速度=%.0f 血=%s", r.Position.X, r.Position.Y, r.Position.Z, r.AssemblyLinearVelocity.Magnitude, tostring(hum() and hum().Health)) end
	L[#L + 1] = "-- 模块状态"
	for _, line in ipairs(pageInfos()) do L[#L + 1] = `  {line}`end
	for _, f in ipairs(FAILED) do L[#L + 1] = `  ✗ {f}`end
	for _, k in ipairs(dumpKeys()) do local o, lines = pcall(DUMP[k], false); L[#L + 1] = `-- {k} dump`; if o then for _, x in ipairs(lines) do L[#L + 1] = "  " .. tostring(x) end else L[#L + 1] = "  dump 报错: " .. tostring(lines) end end
	if isfile and isfile(LOGFILE) and readfile then local okr, t = pcall(readfile, LOGFILE); if okr and type(t) == "string" then L[#L + 1] = "-- 日志尾部"; L[#L + 1] = t:sub(-1500) end end
	return L
end
runtimeHooks.dumpNow = function()
	local __ok, __err = pcall(function()
	local txt = table.concat(dumpLines(), "\n")
	local savedOk = false
	if writefile then
		local okw, errw = pcall(writefile, DUMPFILE, txt)
		savedOk = okw
		if not okw then warn(`[Selfblox] 诊断写入失败: {tostring(errw)}`) end
	end
	if setclipboard then pcall(setclipboard, txt) end
	toast(`诊断 {#txt} 字节` .. (if savedOk then ` → {DUMPFILE} / 剪贴板` else "（文件写入失败）"))
	end)
	if not __ok then pcall(function() toast(`[Selfblox] 写报告出错: {tostring(__err)}`) end) end -- 出错只提示, 绝不向按钮回调抛(抛了会关作用域销毁按钮)
end
_G.SB_DUMP = runtimeHooks.dumpNow

_G.SB_UNLOAD = function()
	if not alive.value then return end -- 重入保护: 连着卸两次, 第二遍会在已经 Destroy 的 gui 上炸
	alive.value = false
	for _, release in ipairs(heldReleases) do pcall(release) end -- 按住途中卸载: 把还按着的功能松开 (闪灯循环自己看 alive)
	for _, e in ipairs(BUILT) do if e.off then local runtime = FEATURE_RUNTIME[e]; pcall(function() withScope(runtime and runtime.scope or rootScope, e.off) end) end end -- 一个功能清理炸了不能拦住其他的
	rootScope:close() -- 连接、实例、定时任务与功能子作用域统一逆序清理
	_G.SB_DUMP = nil -- 卸载后调它会摸到已经 Destroy 的实例: pageInfos 和各页 DUMP 都不看 alive
	_G.SB_UNLOAD = nil
end
print(`[Selfblox] {VERSION} · {#ACTIVE} 模块 · _G.SB_UNLOAD() 卸载`)

end
installFinalize(C)
