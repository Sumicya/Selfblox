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
