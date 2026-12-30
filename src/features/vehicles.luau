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
	local function seatInfo(s)
		if not s then return " 没坐(准星锁定)"
		elseif s:IsA("VehicleSeat") then return string.format(" 座=%s 油门=%.2f 方向=%.2f", s.Name, nn(s.Throttle), nn(s.Steer))
		else return ` 座={s.Name}(普通座, 无油门/方向)` end
	end
	local function holdInfo() return ((if F.accel then " 按加速" else "")) .. ((if F.decel then " 按减速" else "")) .. ((if F.cup then " 按升" else "")) .. ((if F.cdown then " 按降" else "")) end
	local function carInfo()
		local p, s = part()
		if p and vf then
			return string.format("抓地=%s/转向=%s/过弯上限=%s 部件=%s%s 推力=%.0f(%.1f/kg) 质量=%.0f 速度=%.0f%s 定速=%s@%.0f 飞车=%s 穿墙=%s 全穿=%s 急刹=%s%s",
				S.grip, S.turn, S.turncap, p:GetFullName(), seatInfo(s), vf.Force.Magnitude, vf.Force.Magnitude / math.max(p.AssemblyMass, 1), p.AssemblyMass,
				p.AssemblyLinearVelocity.Magnitude, (if p.Anchored then " 锚定(引擎不让推)" else ""), tostring(F.cruise), target, tostring(F.cfly), tostring(F.carclip), tostring((F.carclip and F.clipmode == "all")), tostring(F.brake), holdInfo())
		end
		return `抓地={S.grip}/转向={S.turn}/过弯上限={S.turncap} 部件=-{seatInfo(nil)} 定速={tostring(F.cruise)}@{math.floor(target)} 飞车={tostring(F.cfly)} 穿墙={tostring(F.carclip)} 全穿={tostring((F.carclip and F.clipmode == "all"))} 急刹={tostring(F.brake)}{holdInfo()}`
	end
	local function carStop() brakeArmed = false; detach(); reclip(); dropLamps(); restorePatches(seatPatches); curSeat = nil; horn(false) end
	feature{ kind = "page", id = "sibs", tab = "车", info = carInfo }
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
	feature{ group = "控制",  kind = "text", hidden = true, key = "car_status", label = "上车即控; 没车对准按换车" }
	feature{ kind = "dump", key = "car", dump = carLines }
	feature{ kind = "tick", tick = carTick, init = wheelInit, off = carStop }
end
installVehicles(C)

