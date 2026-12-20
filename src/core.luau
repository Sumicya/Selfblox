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
--        显式安装器后主块约 154 个局部; plane 安装器约 165 个 (含上下文参数), 接近 200 上限。新增 plane 逻辑优先抽成局部 helper/独立职责, 不要继续堆顶层 local; 提交前跑 tools/compilecheck.py (-O0/-O1/-O2 三档都要编得过)。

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
local FILE, BACKUP_FILE, saved = "Selfblox.json", "Selfblox.json.bak", {}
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
local backupData, backupRevision, backupLegacy, backupFuture = readConfig(BACKUP_FILE)
local configRevision, needsConfigMigration = 0, false
local configReadOnly = mainFuture == true or backupFuture == true -- 任一文件来自未来 schema 都不覆盖, 避免写盘时抹掉较新的备份
if mainData and not mainLegacy then
	saved, configRevision = mainData, mainRevision
elseif backupData and not backupLegacy then
	saved, configRevision, needsConfigMigration = backupData, backupRevision, true
elseif mainData then
	saved, configRevision, needsConfigMigration = mainData, mainRevision, true
elseif backupData then
	saved, configRevision, needsConfigMigration = backupData, backupRevision, true
end
local function cloneConfig(data)
	local copy = {}
	for k, v in pairs(data) do copy[k] = v end
	return copy
end
local diskSnapshot = cloneConfig(saved)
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
	local okBackupEncode, backupText = pcall(encodeConfig, diskSnapshot, configRevision)
	local okMainEncode, mainText = pcall(encodeConfig, saved, nextRevision)
	if not okBackupEncode or not okMainEncode then
		warn("[Selfblox] 配置编码失败，保留上次有效文件")
		return false
	end
	-- 先写入上次确认有效的数据作为备份；备份失败时不覆盖主文件。
	local okBackup, backupError = pcall(writefile, BACKUP_FILE, backupText)
	if not okBackup then warn(`[Selfblox] 配置备份失败: {tostring(backupError)}`); return false end
	local okMain, mainError = pcall(writefile, FILE, mainText)
	if not okMain then warn(`[Selfblox] 配置保存失败: {tostring(mainError)}`); return false end
	diskSnapshot = cloneConfig(saved)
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
local ownTbl = setmetatable({ [O] = true, [saved] = true, [diskSnapshot] = true, [DUMP] = true, [KNOWN] = true, [CONFIG_SCHEMA] = true, [CONFIG_WARNED] = true, [rootScope] = true, [activeScopes] = true, [MAIN_THREAD] = true }, { __mode = "k" }) -- 自家表登记: 避免 GC 扫到 Selfblox 自己的状态表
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
local scroll = mk("ScrollingFrame", { Name = "SB_MenuScroll", Position = UDim2.fromOffset(0, ROW), Size = UDim2.new(1, 0, 1, -ROW), Active = true, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageTransparency = 0.25, VerticalScrollBarInset = Enum.ScrollBarInset.None, ScrollingDirection = Enum.ScrollingDirection.Y, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(0, 0, 0, 0), ElasticBehavior = Enum.ElasticBehavior.WhenScrollable }, body)
mk("UIPadding", { PaddingBottom = UDim.new(0, 4) }, scroll)
local fitActivePage -- 视口变化时夹住标题栏, 菜单内容固定高度并独立滚动
fitActivePage = function()
	local v = cam0 and cam0.ViewportSize or vp
	if v.X <= 0 or v.Y <= 0 then return end
	local h = math.max(ROW * 2, math.min(BODY_MAX_H, v.Y - ROW * 2 - 12))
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
		scope:close()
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


