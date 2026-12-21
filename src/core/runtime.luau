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

