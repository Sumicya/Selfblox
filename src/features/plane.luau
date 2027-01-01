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

