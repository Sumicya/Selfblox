-- SPDX-License-Identifier: GPL-3.0-or-later
-- 「动」页速度模块自测: 把 src/features/movement.luau 的 installMovement(C) 加载到假游戏, 放进一个假游戏里跑 (不碰 Roblox, 不发包, 不读文件)。
-- 跑法 (仓库根目录): python3 tools/run_moc_test.py [--luau /path/to/luau]
--   runner 把下面那行占位符 (两个 @ 夹着 MOC 的注释) 换成 selfblox.lua 的「动」段 (do -- ═══ 动 … 到它自己的 end), 再用 luau 跑合并出来的临时文件。
--   直接 luau tools/moc_test.lua 会在占位符检查那里退出。
-- 假游戏: 一个角色 (Humanoid + HumanoidRootPart) + 游戏自己的控制脚本 (每帧按摇杆状态调 Humanoid:Move) + 一个极简物理步。
--   · 摇杆状态: 手指在不在屏上 (joy 触摸) / 测试强制推 (gamePush) / 松手后游戏还要拖 lag 秒才归零 / stuck = 永不归零
--   · 物理步: 脚本写进 AssemblyLinearVelocity 的速度 和 Humanoid 想走的那一步 (WalkSpeed × MoveDirection) 取大者 ——
--     脚本在物理步前后清零, 拦不住 Humanoid 在物理步里已经走出去的那一步; 只有物理步之前把 MoveDirection 清掉 (钉住) 才停得住
--   · 触摸: TouchStarted / TouchMoved / TouchEnded 三个信号 (noUIS = 一个信号都没有)
--   · 键鼠 / 手柄: InputBegan (UserInputType 不是 Touch 就算键鼠 / 手柄; 只用来记"最近一次输入是谁")
--   · 假 UserInputService 取不存在的成员直接抛错, 跟真引擎一样 (131 就是死在 UserInputService.KeyboardInputBegan 上)

-- ───────── 桩: Vector3 / CFrame (表, 带元表; 「动」段不靠 typeof 认它们) ─────────
local VMT = {}
local function vec3(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, VMT) end
VMT.__index = function(v, k)
	if k == "Magnitude" then return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z) end
	if k == "Unit" then local m = v.Magnitude; return vec3(v.X / m, v.Y / m, v.Z / m) end
	return nil
end
VMT.__add = function(a, b) return vec3(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
VMT.__sub = function(a, b) return vec3(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
VMT.__mul = function(a, s) return vec3(a.X * s, a.Y * s, a.Z * s) end
VMT.__unm = function(a) return vec3(-a.X, -a.Y, -a.Z) end
VMT.__tostring = function(v) return string.format("(%.2f,%.2f,%.2f)", v.X, v.Y, v.Z) end
local Vector3 = { new = vec3, zero = vec3(0, 0, 0), xAxis = vec3(1, 0, 0), yAxis = vec3(0, 1, 0), zAxis = vec3(0, 0, 1) }

local CFMT = {}
local function cf(p) return setmetatable({ p = p or vec3(0, 0, 0) }, CFMT) end
CFMT.__index = function(c, k)
	if k == "Position" then return c.p end
	if k == "LookVector" then return vec3(0, 0, -1) end
	if k == "RightVector" then return vec3(1, 0, 0) end
	return nil
end
CFMT.__add = function(c, v) return cf(vec3(c.p.X + v.X, c.p.Y + v.Y, c.p.Z + v.Z)) end
CFMT.__sub = function(c, v) return cf(vec3(c.p.X - v.X, c.p.Y - v.Y, c.p.Z - v.Z)) end
local CFrame = { new = cf, lookAt = function() return cf() end }
local Vector2 = { new = function(x, y) return { X = x, Y = y } end }

local function flat(v) v = Vector3.new(v.X, 0, v.Z); if v.Magnitude > 1e-3 then return v.Unit end; return nil end -- selfblox.lua 里的原样
local function patchValue(store, object, property, value)
	local fields = store[object]
	if not fields then fields = {}; store[object] = fields end
	local state = fields[property]
	local current = object[property]
	if not state then state = { original = current, written = false }; fields[property] = state
	elseif state.written and current ~= state.last then state.original = current end
	object[property] = value
	state.last, state.written = object[property], true
	return true
end
local function restorePatches(store)
	for object, fields in pairs(store) do
		local attached = object.__type ~= "Instance" or object.Parent ~= nil
		if attached then for property, state in pairs(fields) do if state.written and object[property] == state.last then object[property] = state.original end end end
	end
	table.clear(store)
end
local function signal()
	local s = { h = {} }
	function s:Connect(fn) self.h[#self.h + 1] = fn; return { Connected = true } end
	function s:Fire(...) for _, fn in ipairs(self.h) do fn(...) end end
	return s
end

-- ───────── 假游戏 ─────────
local function newGame(o)
	o = o or {}
	local G = {
		t = 100, dt = 1 / 60, walk = o.walk or 16, lag = o.lag or 0, stuck = o.stuck == true,
		-- (时钟从 100 起: 真机的 os.clock() 不会正好是 0, 0/0 会让"最近一次输入"判成打平)
		dir = vec3(0, 0, -1), -- 游戏认的摇杆方向 (单位向量)
		joy = nil, gamePush = false, fingerAt = -1e9, touches = {}, inTick = false,
		pos = vec3(0, 3, 0), vel = vec3(0, 0, 0), zeroInTick = 0, moves = 0,
	}
	local h = { WalkSpeed = G.walk, JumpPower = 50, JumpHeight = 7.2, Health = 100, SeatPart = nil, MoveDirection = Vector3.zero }
	function h:Move(d) self.MoveDirection = d; G.moves += 1; if G.inTick and d.Magnitude == 0 then G.zeroInTick += 1 end end
	function h:GetState() return { Name = "Running" } end
	local r = {}
	setmetatable(r, {
		__index = function(_, k)
			if k == "CFrame" then return cf(G.pos) end
			if k == "Position" then return G.pos end
			if k == "AssemblyLinearVelocity" then return G.vel end
			if k == "IsDescendantOf" then return function() return true end end
			return nil
		end,
		__newindex = function(_, k, v)
			if k == "CFrame" then G.pos = v.Position
			elseif k == "AssemblyLinearVelocity" then G.vel = v
			else rawset(r, k, v) end
		end,
	})
	local c = {}
	function c:FindFirstChildOfClass(cls) if cls == "Humanoid" then return h end; return nil end
	function c:FindFirstChild(n) if n == "HumanoidRootPart" then return r end; return nil end
	function c:IsDescendantOf() return true end
	G.h, G.r, G.c = h, r, c
	local UIS = o.noUIS and {} or { TouchStarted = signal(), TouchMoved = signal(), JumpRequest = signal(), InputBegan = signal() }
	if not o.noUIS then UIS.TouchEnded = signal() end
	setmetatable(UIS, { __index = function(_, k) error(k .. " is not a valid member of UserInputService") end })
	G.UIS = UIS
	G.RS = { PostSimulation = signal() }
	G.vp = { X = 1000, Y = 600 }
	G.workspace = { CurrentCamera = { ViewportSize = G.vp, CFrame = cf() }, DescendantAdded = signal(), GetDescendants = function() return {} end }
	G.me = { Character = c, FindFirstChildOfClass = function() return nil end } -- 没有 PlayerScripts / PlayerGui: 走 MoveDirection 这一路
	if o.gui then -- 假 PlayerGui: 只给 uiProbe 扫, 不参与控制路径
		local function gnode(cls, name, parent, x)
			local g = { ClassName = cls, Name = name, Parent = parent, Visible = true, Active = false,
				AbsoluteSize = { X = 100, Y = 20 }, AbsolutePosition = { X = x or 0, Y = 0 },
				Position = { X = { Scale = 0, Offset = 0 }, Y = { Scale = 0, Offset = 0 } }, _kids = {} }
			function g:IsA(k)
				if k == "GuiObject" then return self.ClassName ~= "ScreenGui" and self.ClassName ~= "PlayerGui" end
				return self.ClassName == k
			end
			function g:GetChildren() return self._kids end
			function g:GetDescendants()
				local out = {}
				for _, kid in ipairs(self._kids) do
					out[#out + 1] = kid
					for _, d in ipairs(kid:GetDescendants()) do out[#out + 1] = d end
				end
				return out
			end
			if parent then parent._kids[#parent._kids + 1] = g end
			return g
		end
		local pg = gnode("PlayerGui", "PlayerGui")
		local screen = gnode("ScreenGui", "屏幕", pg)
		G.gui = { pg = pg, screen = screen, gnode = gnode, button = gnode("TextButton", "按钮", screen, 10), panel = gnode("Frame", "面板", screen, 200) }
		G.me.FindFirstChildOfClass = function(_, cls) if cls == "PlayerGui" then return pg end; return nil end
	end
	G.Lighting = { Ambient = 0, OutdoorAmbient = 0, Brightness = 1, FogEnd = 1000, GlobalShadows = true, FindFirstChildOfClass = function() return nil end }
	local Enum = { HumanoidStateType = { Jumping = "Jumping" }, ActuatorRelativeTo = { World = "World" }, OrientationAlignmentMode = { OneAttachment = "OneAttachment" }, UserInputType = { Touch = "Touch" } }

	function G.control() -- 游戏自己的控制脚本 (每帧在物理步之前): 手指在就推; 松手后还要拖 lag 秒才归零; stuck = 永不归零
		if G.joy or G.gamePush then h:Move(G.dir)
		elseif G.stuck or G.t - G.fingerAt < G.lag then h:Move(G.dir)
		else h:Move(Vector3.zero) end
	end
	function G.step(dt) -- 物理步: 脚本写的速度 和 Humanoid 想走的那一步取大者
		local vh = h.MoveDirection * h.WalkSpeed
		local v = G.vel.Magnitude >= vh.Magnitude and G.vel or vh
		G.pos = vec3(G.pos.X + v.X * dt, G.pos.Y, G.pos.Z + v.Z * dt)
	end
	function G.touchDown(x, y, joy)
		local i = { Position = vec3(x, y, 0), UserInputType = Enum.UserInputType.Touch }
		G.touches[#G.touches + 1] = i
		if joy ~= false then G.joy = i end
		G.UIS.TouchStarted:Fire(i)
		G.UIS.InputBegan:Fire(i) -- 真引擎两路都发; 段里靠 InputBegan 认出「这次输入不是触摸」
		return i
	end
	function G.touchUp(i)
		for k, x in ipairs(G.touches) do if x == i then table.remove(G.touches, k) end end
		if G.joy == i then G.joy = nil; G.fingerAt = G.t end
		G.UIS.TouchEnded:Fire(i)
	end
	function G.moved(from) return math.sqrt((G.pos.X - from.X) ^ 2 + (G.pos.Z - from.Z) ^ 2) end
	return G, Enum
end

-- ───────── 把「动」段装进一个函数 (每个用例一份新的局部状态) ─────────
local MOC = [==[
--@@MOC@@
]==]
if not MOC:find("local STICK_DEAD", 1, true) then
	error("这个文件要经 tools/run_moc_test.py 合并后再跑 (缺「动」段)")
end
local WRAP = table.concat({
	"return function(P)",
	"local C = P",
	"local workspace, Enum, Color3, os = P.workspace, P.Enum, P.Color3, P.os",
	"local game = P.game",
	"local Vector3, CFrame, Vector2 = P.Vector3, P.CFrame, P.Vector2",
	MOC,
	"end",
}, "\n")

local function newCase(o)
	local G, Enum = newGame(o)
	local F, S, WUI, FEATS = {}, {}, {}, {}
	local function feature(definition)
		local e = {}; for k, v in pairs(definition) do e[k] = v end
		local k = e.kind or "toggle"
		if k == "toggle" then F[e.key] = e.def == true
		elseif k == "cycle" then F[e.key] = e.def or e.cycle[1]
		elseif k == "num" then S[e.key] = e.def
		elseif k == "hold" then F[e.key] = false end
		local n = e.num
		e.num = nil
		FEATS[#FEATS + 1] = e
		if n then feature({ kind = "num", key = n[1], def = n[2], label = e.label }) end
	end
	loadstring(WRAP)()({
		F = F, S = S, W = WUI, feature = feature, on = function(sig, fn) sig:Connect(fn) end,
		mk = function(cls, props, parent) local i = { ClassName = cls, Parent = parent }; for k, v in pairs(props or {}) do i[k] = v end; return i end,
		hum = function() return G.h end, root = function() return G.r end, flat = flat,
		game = { PlaceId = 123 }, me = G.me, workspace = G.workspace, vp = G.vp, ownGui = function() return false end, ROOT = nil,
		Lighting = G.Lighting, UIS = G.UIS, RunService = G.RS, Enum = Enum,
		Color3 = { fromRGB = function() return { R = 0, G = 0, B = 0 } end }, os = { clock = function() return G.t end },
		Vector3 = Vector3, CFrame = CFrame, Vector2 = Vector2,
		body = {}, clock = function() return "" end, down = nil, hold = function() end, lit = function() end,
		num = function() end, patchValue = patchValue, reclipAll = function(store) restorePatches(store) end,
		restorePatches = restorePatches, save = function() end, text = function() end, ui = function() end,
	})
	local initFailed = {} -- 真注册表: 每个功能的 init 都 pcall, 装不上只记一笔
	for _, e in ipairs(FEATS) do if e.init then local ok, err = pcall(e.init); if not ok then initFailed[#initFailed + 1] = tostring(err) end end end
	local C = { G = G, F = F, S = S, FEATS = FEATS, initFailed = initFailed }
	function C.setToggle(key, v)
		for _, e in ipairs(FEATS) do
			if e.key == key and (e.kind or "toggle") == "toggle" then F[key] = v; if e.set then e.set(v) end; return end
		end
		error("没有开关 " .. key)
	end
	function C.cycle(key, v)
		for _, e in ipairs(FEATS) do
			if e.key == key and e.kind == "cycle" then F[key] = v; if e.set then e.set(v) end; return end
		end
		error("没有循环钮 " .. key)
	end
	function C.tick(dt) for _, e in ipairs(FEATS) do if e.tick and (not e.key or F[e.key]) then e.tick(dt) end end end
	function C.post() G.RS.PostSimulation:Fire(G.dt) end
	function C.frame(n) -- 一帧: 游戏控制脚本 → PreSimulation → 物理步 → PostSimulation
		for _ = 1, (n or 1) do
			G.control()
			G.inTick = true; C.tick(G.dt); G.inTick = false
			G.step(G.dt)
			C.post()
			G.t += G.dt
		end
	end
	function C.info() for _, e in ipairs(FEATS) do if e.kind == "page" then return e.info() end end; error("没有页") end
	return C
end

-- ───────── 断言 ─────────
local okN, failN = 0, 0
local function check(name, cond, detail)
	if cond then okN += 1; print("  ok   " .. name .. (detail and ("  [" .. detail .. "]") or ""))
	else failN += 1; print("  FAIL " .. name .. (detail and ("  [" .. detail .. "]") or "")) end
end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 1e-6) end
local function d2(x) return string.format("%.2f", x) end
local function section(s) print(s) end
local SPD = 60 -- 自测用的速度 (格/秒); 游戏的 WalkSpeed 是 16

section("T 没见过触摸 (键鼠 / 手柄): 行为跟旧版一样")
do
	local C = newCase({})
	C.S.spd = SPD
	C.setToggle("speed", true)
	local p0 = C.G.pos
	C.G.gamePush = true; C.frame(60)
	check("T1 root: 游戏推 1 秒, 走了 spd", near(C.G.moved(p0), SPD, 0.5), d2(C.G.moved(p0)))
	local p1 = C.G.pos
	C.G.gamePush = false; C.frame(30)
	check("T2 root: 游戏归零后立刻停", near(C.G.moved(p1), 0, 1e-6) and C.G.zeroInTick == 0, d2(C.G.moved(p1)))
	C.cycle("spdmode", "cframe")
	local p2 = C.G.pos
	C.G.gamePush = true; C.frame(60)
	check("T3 cframe: 游戏推 1 秒, 走了 spd", near(C.G.moved(p2), SPD, 0.5), d2(C.G.moved(p2)))
	local p3 = C.G.pos
	C.G.gamePush = false; C.frame(30)
	check("T4 cframe: 游戏归零后立刻停", near(C.G.moved(p3), 0, 1e-6), d2(C.G.moved(p3)))
end

section("O 「松手即停」关掉: 手指抬了、游戏还在推的那一段照旧跟着走")
do
	local C = newCase({ lag = 0.5 })
	C.S.spd = SPD
	C.setToggle("speed", true)
	C.cycle("joyside", "off")
	local t = C.G.touchDown(200, 450)
	local p0 = C.G.pos
	C.frame(30)
	check("O1 手指按着: 正常推", near(C.G.moved(p0), SPD * 0.5, 0.5), d2(C.G.moved(p0)))
	C.G.touchUp(t)
	local p1 = C.G.pos
	C.frame(30) -- 0.5 秒: 游戏还没归零
	check("O2 松手后 0.5 秒里游戏还在推, 脚本也照推 (旧行为)", near(C.G.moved(p1), SPD * 0.5, 0.5), d2(C.G.moved(p1)))
end

section("F root + 手指门")
do
	local C = newCase({ lag = 0.5 })
	C.S.spd = SPD
	C.setToggle("speed", true)
	local t = C.G.touchDown(200, 450)
	local p0 = C.G.pos
	C.frame(60)
	check("F1 手指按在左下: 1 秒走 spd", near(C.G.moved(p0), SPD, 0.5), d2(C.G.moved(p0)))
	C.G.touchUp(t)
	local p1 = C.G.pos
	C.frame(40) -- 手指已抬: 前 0.5 秒游戏还在推, 之后才归零
	check("F2 松手即停: 游戏还在推的这 0.5 秒里一步没走", C.G.moved(p1) < 0.01, d2(C.G.moved(p1)))
	check("F3 这 0.5 秒里每帧都把 Humanoid 的走路输入清零", C.G.zeroInTick >= 25 and C.G.zeroInTick <= 32, tostring(C.G.zeroInTick))
	local z = C.G.zeroInTick
	C.frame(60) -- 游戏已经归零
	check("F4 游戏归零后不再钉, 也没动", C.G.zeroInTick == z and C.G.moved(p1) < 0.01, tostring(C.G.zeroInTick - z))
end
do
	local C = newCase({})
	C.S.spd = SPD
	C.setToggle("speed", true)
	C.G.touchDown(200, 450) -- 先让脚本见过触摸
	C.G.touchUp(C.G.touches[1])
	C.G.gamePush = true -- 之后游戏一直推 (输入卡死)
	local p0 = C.G.pos
	C.frame(30)
	check("F5 手指在右半边 (拖视角) 而游戏在推: 不推, 钉住", C.G.moved(p0) < 0.01 and C.G.zeroInTick > 0, d2(C.G.moved(p0)))
	local z = C.G.zeroInTick
	C.frame(120) -- 超过 PIN_MAX (1.5 秒)
	local dz = C.G.zeroInTick - z
	check("F6 只钉 1.5 秒左右就放手 (不把人一直冻住)", dz >= 50 and dz <= 70, tostring(dz))
	local p1 = C.G.pos
	C.frame(60)
	check("F7 放手后也不按 spd 推 (只按游戏自己的 WalkSpeed 走)", near(C.G.moved(p1), 16, 0.5), d2(C.G.moved(p1)))
	local t = C.G.touchDown(200, 450)
	local p1 = C.G.pos
	C.frame(60)
	check("F8 手指再按下: 立刻恢复推", near(C.G.moved(p1), SPD, 0.5), d2(C.G.moved(p1)))
	C.G.touchUp(t)
end

section("G cframe + 手指门")
do
	local C = newCase({ lag = 0.5 })
	C.S.spd = SPD
	C.setToggle("speed", true)
	C.cycle("spdmode", "cframe")
	C.frame(2) -- 先让摇杆读一次零 (确认它会归零), 之后走"信摇杆"的主路
	local t = C.G.touchDown(200, 450)
	local p0 = C.G.pos
	C.frame(60)
	check("G1 手指按在左下: 1 秒走 spd", near(C.G.moved(p0), SPD, 0.5), d2(C.G.moved(p0)))
	C.G.touchUp(t)
	local p1 = C.G.pos
	C.frame(30)
	check("G2 松手即停: 游戏还在推的这 0.5 秒里一步没走", C.G.moved(p1) < 0.01, d2(C.G.moved(p1)))
	local cam = C.G.touchDown(800, 450, false) -- 右半边再放一根手指 (拖视角)
	C.frame(30)
	check("G3 右半边有手指也不算按住摇杆", C.G.moved(p1) < 0.01, d2(C.G.moved(p1)))
	C.G.touchUp(cam)
end

section("R 右摇杆 / Y 屏幕上方")
do
	local C = newCase({})
	C.S.spd = SPD
	C.setToggle("speed", true)
	C.cycle("joyside", "right")
	local t = C.G.touchDown(800, 450)
	local p0 = C.G.pos
	C.frame(60)
	check("R1 右摇杆: 手指在右下才推", near(C.G.moved(p0), SPD, 0.5), d2(C.G.moved(p0)))
	C.G.touchUp(t)
	local t2 = C.G.touchDown(200, 450)
	local p1 = C.G.pos
	C.frame(30)
	check("R2 右摇杆: 手指在左下不推", C.G.moved(p1) < 0.01, d2(C.G.moved(p1)))
	C.G.touchUp(t2)
	local C2 = newCase({})
	C2.S.spd = SPD
	C2.setToggle("speed", true)
	local t3 = C2.G.touchDown(200, 100) -- 屏幕上方 30% 以内 (面板 / 顶栏那一带)
	local p2 = C2.G.pos
	C2.frame(30)
	check("Y1 手指按在屏幕上方不算摇杆", C2.G.moved(p2) < 0.01, d2(C2.G.moved(p2)))
	C2.G.touchUp(t3)
end

section("N 键鼠 / 手柄: 最近一次输入不是触摸就不拦")
do
	local C = newCase({ lag = 0.5 })
	C.S.spd = SPD
	C.setToggle("speed", true)
	local t = C.G.touchDown(200, 450)
	C.frame(10)
	C.G.touchUp(t)
	C.G.UIS.InputBegan:Fire({ UserInputType = "KeyW" }) -- 手指刚抬, 按了一下键盘: 现在算键鼠
	local p0 = C.G.pos
	C.frame(20) -- 游戏还在推 (0.5 秒拖尾还没走完)
	check("N1 摸过屏又按了键盘: 照旧跟着游戏推, 不钉", near(C.G.moved(p0), SPD * 20 / 60, 0.5) and C.G.zeroInTick == 0, d2(C.G.moved(p0)) .. " 钉" .. C.G.zeroInTick)

	local C2 = newCase({})
	C2.S.spd = SPD
	C2.setToggle("speed", true)
	C2.G.UIS.InputBegan:Fire({ UserInputType = "Gamepad1" })
	C2.G.gamePush = true
	local p1 = C2.G.pos
	C2.frame(30)
	check("N2 手柄推着走: 照旧推", near(C2.G.moved(p1), SPD * 0.5, 0.5) and C2.G.zeroInTick == 0, d2(C2.G.moved(p1)))
	local t2 = C2.G.touchDown(200, 450) -- 手柄还推着, 手指也放上来: 屏上有手指 = 触摸优先
	local p2 = C2.G.pos
	C2.frame(30)
	check("N3 手指放上摇杆: 改按触摸的规矩, 照推不钉", near(C2.G.moved(p2), SPD * 0.5, 0.5) and C2.G.zeroInTick == 0, d2(C2.G.moved(p2)))
	C2.G.touchUp(t2)
end

section("J 游戏输入抖一下 (没有手指)")
do
	local C = newCase({})
	C.S.spd = SPD
	C.setToggle("speed", true)
	C.G.touchDown(200, 450)
	C.frame(5)
	C.G.touchUp(C.G.touches[1])
	C.G.gamePush = true
	local p0 = C.G.pos
	C.frame(100) -- 1.67 秒: 钉满 1.5 秒后已经放手
	check("J1 钉满之后游戏还在推: 放手的这 0.17 秒按游戏自己的速度走", C.G.moved(p0) > 0, d2(C.G.moved(p0)))
	local z = C.G.zeroInTick
	C.G.gamePush = false
	C.frame(1) -- 游戏输入归零一帧
	C.G.gamePush = true
	local p1 = C.G.pos
	C.frame(30)
	check("J2 归零一帧后又推 (没有手指): 重新钉住, 一步不走", C.G.zeroInTick - z == 30 and C.G.moved(p1) < 0.01, "钉" .. (C.G.zeroInTick - z) .. " 走" .. d2(C.G.moved(p1)))
end

section("S W walk 模式 / K 位移门兜底 / M 信息行")
do
	local C2 = newCase({})
	C2.S.spd = SPD
	C2.setToggle("speed", true)
	C2.cycle("spdmode", "walk")
	C2.frame(5)
	check("W1 walk 模式: 只改 WalkSpeed, 不看手指", C2.G.h.WalkSpeed == SPD and C2.G.zeroInTick == 0, tostring(C2.G.h.WalkSpeed))

	local C3 = newCase({ stuck = true }) -- 没见过触摸 + 游戏输入永不归零: 只剩位移门
	C3.S.spd = SPD
	C3.setToggle("speed", true)
	C3.cycle("spdmode", "cframe")
	local p3 = C3.G.pos
	C3.frame(60)
	check("K1 位移门兜底还在: 游戏自己在走就跟着推 (头一帧要先看到游戏动了才推, 少 0.27)", near(C3.G.moved(p3), SPD, 1.0), d2(C3.G.moved(p3)))
	local t5 = C3.G.touchDown(200, 450)
	local p5 = C3.G.pos
	C3.frame(30)
	check("K2 位移门 + 手指按着: 跟着推", near(C3.G.moved(p5), SPD * 0.5, 0.5), d2(C3.G.moved(p5)))
	C3.G.touchUp(t5)
	local p6 = C3.G.pos
	C3.frame(30)
	check("K3 位移门 + 松手: 游戏还在推也不动", C3.G.moved(p6) < 0.01, d2(C3.G.moved(p6)))

	local C4 = newCase({ lag = 0.5 })
	C4.S.spd = SPD
	C4.setToggle("speed", true)
	local t4 = C4.G.touchDown(200, 450)
	C4.frame(2)
	local s1 = C4.info()
	check("M1 信息行: 手指在 = 摇杆满偏, 指=有(1), 不拦", s1:find("摇杆=(0.00,0.00,-1.00)|1.00 指=有(1) 拦=0(0.00)", 1, true) ~= nil, s1:sub(1, 50))
	C4.G.touchUp(t4)
	C4.frame(5)
	local s2 = C4.info()
	check("M2 信息行: 松手且游戏还在推 = 指=无(0) 拦=1(1.00)", s2:find("指=无(0) 拦=1(1.00)", 1, true) ~= nil, s2:sub(1, 50))
end

section("X 加载期: UserInputService 上一个信号都没有 (131 / 132 的死法)")
do
	local C = newCase({ noUIS = true }) -- 段本身装不上 (取了不存在的信号没接住) 就整个崩在这里
	check("X1 取不存在的信号直接抛错: 段照样装上, 不死", C ~= nil)
	check("X2 装不上的功能 (无限跳的 init) 只记一笔, 不拖累别的", #C.initFailed == 1, table.concat(C.initFailed, " | "))
	C.S.spd = SPD
	C.setToggle("speed", true)
	local p0 = C.G.pos
	C.G.gamePush = true; C.frame(30)
	check("X3 没信号时按旧路走: 游戏推就跟着推", near(C.G.moved(p0), SPD * 0.5, 0.5), d2(C.G.moved(p0)))
	check("X4 信息行照出", C.info():find("指=有(0)", 1, true) ~= nil, C.info():sub(1, 60))
end

section("U 界面清单: 自动日志只记结构增删, 全量留给写报告")
do
	local C = newCase({ gui = true })
	C.frame(2)
	C.info() -- 触发 uiProbe
	local e
	for _, f in ipairs(C.FEATS) do if f.kind == "dump" and f.key == "ui" then e = f end end
	check("U1 界面 dump 已注册", e ~= nil)
	local l1, s1 = e.dump(true)
	check("U2 首次自动 dump: 只写摘要, 不写全量", e ~= nil and #l1 <= 3 and l1[1]:find("自动录制只列结构变化", 1, true) ~= nil and s1 ~= nil, #l1)
	local l2, s2 = e.dump(true)
	check("U3 结构不变: 自动 dump 返回空", #l2 == 0 and s2 == s1)
	C.G.gui.gnode("TextLabel", "新提示", C.G.gui.screen, 30)
	C.frame(61); C.info()
	local txt3 = table.concat(e.dump(true), "\n")
	check("U4 结构变化: 只列 + 增项", txt3:find("+ 屏幕/新提示:TextLabel ×1", 1, true) ~= nil and not txt3:find("屏幕/按钮:TextButton", 1, true), txt3:sub(1, 120))
	table.remove(C.G.gui.screen._kids, 1)
	C.frame(61); C.info()
	local txt4 = table.concat(e.dump(true), "\n")
	check("U5 删除物件: 只列 - 减项", txt4:find("- 屏幕/按钮:TextButton ×1", 1, true) ~= nil, txt4:sub(1, 120))
	local full = e.dump(false)
	check("U6 写报告仍给全量清单", #full >= 3 and table.concat(full, "\n"):find("屏幕/面板:Frame", 1, true) ~= nil, #full)
	local info = C.info()
	check("U7 状态行不再内嵌全量清单", info:find("全清单", 1, true) == nil and info:find("全量清单用「写报告」", 1, true) ~= nil, info:sub(-90))
	C.G.gui.gnode("TextLabel", "坏\n名\1", C.G.gui.screen, 40)
	C.frame(61); C.info()
	local esc = e.dump(false)
	local escTxt, rawCtrl = table.concat(esc, "\n"), false
	for _, line in ipairs(esc) do if line:find("\n", 1, true) or line:find("\1", 1, true) then rawCtrl = true end end
	check("U8 物件名控制字符转义为一行", not rawCtrl and escTxt:find("\\x0a", 1, true) ~= nil and escTxt:find("\\x01", 1, true) ~= nil, escTxt:sub(1, 90))
end

print(string.format("moc self-test: %d ok, %d FAIL", okN, failN))
if failN > 0 then print("MOC_FAIL") else print("MOC_OK") end
