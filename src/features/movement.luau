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
	local uiFound, uiSeen, uiInv, uiInvN, uiSent, uiSig, uiDone, uiT = {}, {}, "", 0, nil, "", false, -1e9
	local uiFull = {} -- 没截断的那份: 日志行有字节护栏, 写报告里没有
	local UI_DIFF_MAX = 120 -- 自动日志每轮最多列这么多条结构变化; 全量清单走「写报告」
	local uiCounts, uiLoggedSig, uiLoggedCounts = {}, nil, nil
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
						inv[#inv + 1] = string.format("%s/%s:%s@%s,%s %sx%s %s%s 子%d", (par and par.Name) or "?", g.Name, g.ClassName,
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
		-- 16KB 是护栏不是筛选: 日志超 S.logmax 就整个重写, 上千物件的清单会把速度样本全冲掉。砍了几个明写出来。
		local parts, used, cut = {}, 0, 0
		for i, s in ipairs(inv) do
			if used + #s > 16384 then cut = #inv - i + 1; break end
			parts[#parts + 1] = s
			used += #s + 1
		end
		uiInvN = #inv
		uiFull = inv
		uiInv = table.concat(parts, " ") .. (cut > 0 and `…还有 {cut} 个没列(超16KB, 全清单在「写报告」里)` or "")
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
		-- 结构签名(去像素坐标)不变就不重打 16KB 清单: 否则 1px 动画/浮动条会每轮把全清单刷进日志。
		if uiSig == uiSent then return `没认出滑块 (视口 {vp.X}x{vp.Y}; 物件 {uiInvN} 个, 清单同上)` end
		uiSent = uiSig
		return `没认出滑块 (视口 {vp.X}x{vp.Y}; 物件 {uiInvN} 个; 全清单: {uiInv})`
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

