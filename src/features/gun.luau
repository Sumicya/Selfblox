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
	feature{ group = "子弹",  kind = "text", hidden = true, key = "gun_status", label = "拿上武器开无限子弹; 没效果去志页写报告" }
	feature{ kind = "dump", key = "gun", dump = gunLines }
	feature{ kind = "tick", tick = gunTick }
end
installGun(C)

