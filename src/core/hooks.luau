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

