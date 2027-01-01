-- SPDX-License-Identifier: GPL-3.0-or-later
-- 飞行增强自测: 从 src/features/plane.luau 取飞行增强子路径, 放进一个假游戏里跑 (不碰 Roblox, 不发包, 不读文件)。
-- 跑法 (仓库根目录): python3 tools/run_flight_test.py [--luau /path/to/luau]
--   runner 把 WRAP 表里那一行占位符 (两个 @ 夹着 FLIGHT 的注释) 换成 selfblox.lua 的飞行段 (「飞行增强」注释 … planeLines 的 feature 行), 再用 luau 跑合并出来的临时文件。
--   直接 luau tools/flight_test.lua 会在占位符检查那里退出。
-- 假游戏: 飞机在星球表面上空沿切线飞; 两张表 —— 镜像表 (position / velocity / rotation / omega) 和气动表 (speed / bank / p q r / time …)。
--   aeroIn   = 游戏读气动表的 speed / bank 当输入 (不重写它们)
--   mirrorIn = 游戏读镜像表的 velocity / rotation 当输入
--   两个都关 = 游戏每帧把两张表都重写 (v4 在真机上遇到的情形: 写进去就被覆盖)
--   posIn    = 游戏读镜像表的位置当输入 (true: position; "cf": rotation 的位置) —— 脚本挪过的位置接着用 (游戏只是「位置 += 速度·dt」)
--   cfOnly / noVel / noRot = 镜像表没有 position / velocity / rotation 键 (真机 3 张活表里有 2 张没有速度)
--   油箱表 (liquid / liquidCapacity / oxidiser / oxidiserCapacity / key) 每帧被游戏烧掉一点, 登记项 {g, k, n, t} 跟着走;
--   存档每 5 秒一张新表: tanks.<名字> = {liquid 舍到两位小数, 氧化剂} (容量不在存档里)。登记项是输入还是读数由 regIn 决定。

local realTypeof = typeof
local SIDE = setmetatable({}, { __mode = "k" }) -- userdata → 它的字段 (真 Vector3 / CFrame 是 userdata, 不是表; 这里也不可变, 换值就是换对象)
local function myTypeof(v)
	local mt = getmetatable(v)
	if mt and mt.__type then return mt.__type end
	return realTypeof(v)
end

-- ───────── 桩: Vector3 / CFrame (userdata) ─────────
local function mkUD(mt) -- Luau 的 setmetatable 只收表: 每个 userdata 拿 newproxy(true) 自带的那份元表, 把共用字段抄进去
	local u = newproxy(true)
	local m = getmetatable(u)
	for k, v in pairs(mt) do m[k] = v end
	return u
end
local VMT = { __type = "Vector3" }
local function vec3(x, y, z)
	local u = mkUD(VMT)
	SIDE[u] = { X = x, Y = y, Z = z }
	return u
end
VMT.__index = function(v, k) -- 属性要算出来: __index 得是函数, 放表里会把函数本身返回去
	local d = SIDE[v]
	if k == "X" or k == "Y" or k == "Z" then return d[k] end
	if k == "Magnitude" then return math.sqrt(d.X * d.X + d.Y * d.Y + d.Z * d.Z) end
	if k == "Unit" then local m = math.sqrt(d.X * d.X + d.Y * d.Y + d.Z * d.Z); return vec3(d.X / m, d.Y / m, d.Z / m) end
	return nil
end
VMT.__tostring = function(v) local d = SIDE[v]; return string.format("(%.3f,%.3f,%.3f)", d.X, d.Y, d.Z) end
local Vector3 = { new = vec3 }

local CFMT = { __type = "CFrame" }
local function cf(px, py, pz, xx, xy, xz, yx, yy, yz, zx, zy, zz) -- x / y / z 三列 = 右 / 上 / 后
	local u = mkUD(CFMT)
	SIDE[u] = { X = px, Y = py, Z = pz, x = { xx, xy, xz }, y = { yx, yy, yz }, z = { zx, zy, zz } }
	return u
end
local function rot(d, a, b, c) -- d 的三列作用在 (a, b, c) 上
	return d.x[1] * a + d.y[1] * b + d.z[1] * c, d.x[2] * a + d.y[2] * b + d.z[2] * c, d.x[3] * a + d.y[3] * b + d.z[3] * c
end
CFMT.__index = function(c, k) -- Position / RightVector / UpVector / LookVector 都是算出来的; x / y / z 给测试里取三列用
	local d = SIDE[c]
	if k == "X" or k == "Y" or k == "Z" or k == "x" or k == "y" or k == "z" then return d[k] end
	if k == "Position" then return vec3(d.X, d.Y, d.Z) end
	if k == "RightVector" then return vec3(d.x[1], d.x[2], d.x[3]) end
	if k == "UpVector" then return vec3(d.y[1], d.y[2], d.y[3]) end
	if k == "LookVector" then return vec3(-d.z[1], -d.z[2], -d.z[3]) end
	return nil
end
CFMT.__mul = function(a, b)
	local da, db = SIDE[a], SIDE[b]
	if getmetatable(b) == VMT then
		local x, y, z = rot(da, db.X, db.Y, db.Z)
		return vec3(da.X + x, da.Y + y, da.Z + z)
	end
	local xx, xy, xz = rot(da, db.x[1], db.x[2], db.x[3])
	local yx, yy, yz = rot(da, db.y[1], db.y[2], db.y[3])
	local zx, zy, zz = rot(da, db.z[1], db.z[2], db.z[3])
	local px, py, pz = rot(da, db.X, db.Y, db.Z)
	return cf(da.X + px, da.Y + py, da.Z + pz, xx, xy, xz, yx, yy, yz, zx, zy, zz)
end
CFMT.__add = function(a, b) -- CFrame + Vector3: 只平移, 姿态不动
	local da, db = SIDE[a], SIDE[b]
	return cf(da.X + db.X, da.Y + db.Y, da.Z + db.Z, da.x[1], da.x[2], da.x[3], da.y[1], da.y[2], da.y[3], da.z[1], da.z[2], da.z[3])
end
local CFrame = {
	new = cf,
	Angles = function(rx, ry, rz) -- XYZ 欧拉旋转桩; 飞行姿态测试会分别使用 X/Y/Z 局部轴
		local function axis(x, y, z)
			local cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
			local ax = cf(0, 0, 0, 1, 0, 0, 0, cx, sx, 0, -sx, cx)
			local ay = cf(0, 0, 0, cy, 0, -sy, 0, 1, 0, sy, 0, cy)
			local az = cf(0, 0, 0, cz, sz, 0, -sz, cz, 0, 0, 0, 1)
			return ax * ay * az
		end
		return axis(rx or 0, ry or 0, rz or 0)
	end,
}

local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function norm(a) local m = math.sqrt(dot(a, a)); return { a[1] / m, a[2] / m, a[3] / m } end

-- ───────── 假游戏 ─────────
local function newWorld(o)
	o = o or {}
	local W = {
		simT = 0, clock = o.clock or 776.23,
		throttle = o.throttle == nil and 1 or o.throttle,
		engine = o.engine or 0, -- 发动机加速度 (单位/秒²)
		burn = o.burn == nil and 2 or o.burn, -- 每秒烧掉的油
		regIn = o.regIn == true, -- true: 游戏从登记项 g 里扣, 油箱表的 liquid 跟着 g 走; false: 游戏从 liquid 里扣, 登记项是读数
		airborne = o.airborne ~= false,
		aeroIn = o.aeroIn ~= false, mirrorIn = o.mirrorIn == true, omegaIn = o.omegaIn == true, pIn = o.pIn == true,
		posIn = o.posIn, cfOnly = o.cfOnly == true, noVel = o.noVel == true, noRot = o.noRot == true,
		spdK = o.spdK or 1, -- 气动表 speed 的单位 ÷ 存档速度单位
		bankK = o.bankK or -1, -- 气动表 bank = bankK × 坡度 (弧度, 右翼高为正); -1 = 航空惯例 (右翼低为正)
		pos = { o.x or 1234.5, o.y or 5000.25, o.z or -2345.75 },
		gb = o.gb or 0, -- 坡度: 右翼高为正
		speed = o.speed or 300,
		omk = o.omegaNeg and "angVel" or "omega", -- 角速度键的名字 (omegaNeg: 换名字, 存档的 w 是它的相反数)
		lag = false, -- 测试用: 镜像表比存档晚一帧
	}
	function W.u() return norm(W.pos) end
	local u = W.u()
	local d = u[1]
	W.f0 = norm({ 1 - u[1] * d, -u[2] * d, -u[3] * d }) -- 航向: 切向单位向量
	function W.r0() return cross(W.f0, W.u()) end
	function W.alt() return math.sqrt(dot(W.pos, W.pos)) - 4000 end
	function W.att() -- 右 / 上 / 后 三列
		local u2, r0 = W.u(), W.r0()
		local c, s = math.cos(W.gb), math.sin(W.gb)
		return { r0[1] * c + u2[1] * s, r0[2] * c + u2[2] * s, r0[3] * c + u2[3] * s }, { u2[1] * c - r0[1] * s, u2[2] * c - r0[2] * s, u2[3] * c - r0[3] * s }, { -W.f0[1], -W.f0[2], -W.f0[3] }
	end
	local function planeCF(p, st) -- 位置 p + 姿态 (缺省用当前姿态; st = { gb, f0 } 用指定的)
		local r, up, bk
		if st then
			local u2, f0 = W.u(), st.f0
			local r0 = cross(f0, u2)
			local c, s = math.cos(st.gb), math.sin(st.gb)
			r, up, bk = { r0[1] * c + u2[1] * s, r0[2] * c + u2[2] * s, r0[3] * c + u2[3] * s }, { u2[1] * c - r0[1] * s, u2[2] * c - r0[2] * s, u2[3] * c - r0[3] * s }, { -f0[1], -f0[2], -f0[3] }
		else r, up, bk = W.att() end
		return cf(p[1], p[2], p[3], r[1], r[2], r[3], up[1], up[2], up[3], bk[1], bk[2], bk[3])
	end
	function W.makeTables()
		local f = W.f0
		W.mirror = {
			name = "mirror", airborne = W.airborne,
			position = not W.cfOnly and vec3(W.pos[1], W.pos[2], W.pos[3]) or nil,
			velocity = not W.noVel and vec3(f[1] * W.speed, f[2] * W.speed, f[3] * W.speed) or nil,
			rotation = not W.noRot and planeCF(W.pos) or nil, [W.omk] = vec3(0, 0, 0),
			throttle = W.throttle, -- 155: 油门 = 输入 (游戏读它, 不重写; 真机存档样张带 throttle 0..1)
		}
		W.aero = {
			alpha = 0.05, beta = 0.01, p = 0, q = 0, r = 0, bank = W.gb * W.bankK, pitch = 0.1, heading = 1.2,
			speed = W.speed * W.spdK, climb = 0, load = 1, inputRoll = 0, inputPitch = 0, inputYaw = 0, flap = 0,
			altitude = W.alt(), x = W.pos[1], z = W.pos[3], time = W.clock,
		}
		W.tanks = o.tanks or {
			-- 真机 Trainer copy 2 的样子: wing:1 带氧化剂 (存档里第二个数 = 氧化剂), wing:2 / section:3 只有燃油 (第二个数 = 0)
			["wing:1"] = { key = "wing:1", liquid = 971.4349, liquidCapacity = 2399.0827, oxidiser = 2399.0827, oxidiserCapacity = 2399.0827, mixture = 1, system = "rocket", auto = false, spread = 1 },
			["wing:2"] = { key = "wing:2", liquid = 87.80935, liquidCapacity = 216.8564, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 },
			["section:3"] = { key = "section:3", liquid = 4, liquidCapacity = 10, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 },
			["wing:4"] = { key = "wing:4", liquid = 0, liquidCapacity = 14.29, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 }, -- 空油箱: 量对不上, 只能靠 key
		}
		W.reg = {}
		for name, tk in pairs(W.tanks) do W.reg[name] = { g = tk.liquid, k = tk.liquid / tk.liquidCapacity, n = name, t = tk } end
		W.design = { key = "wing:2", liquid = 216.8564, liquidCapacity = 216.8564, oxidiser = 216.8564, oxidiserCapacity = 216.8564, mixture = 1, system = "rocket", auto = false, spread = 1 } -- 部件目录里的默认油箱: 名字一样, 满的
		W.cam, W.mirrorB = nil, nil
		if o.cam then -- 追尾相机: 位置和姿态跟飞机一样, 带 aim / targets
			W.cam = { aim = vec3(1, 0, 0), targets = {}, eye = vec3(0, 0, 0), position = W.mirror.position, rotation = W.mirror.rotation }
		end
		if o.frameB then -- 换了坐标系的镜像: 位置差一个平移, 速度和姿态一样
			W.mirrorB = { position = vec3(W.pos[1] + 1000, W.pos[2] + 2000, W.pos[3] + 3000), velocity = W.mirror.velocity, rotation = planeCF({ W.pos[1] + 1000, W.pos[2] + 2000, W.pos[3] + 3000 }) }
		end
	end
	function W.write()
		local f = W.f0
		if W.lag and W.prev then -- 镜像表写的是上一步的值
			local pv = W.prev
			W.mirror.position = vec3(pv.pos[1], pv.pos[2], pv.pos[3])
			W.mirror.velocity = vec3(pv.f0[1] * pv.speed, pv.f0[2] * pv.speed, pv.f0[3] * pv.speed)
			W.mirror.rotation = planeCF(pv.pos, pv)
		else
			if not W.cfOnly then W.mirror.position = vec3(W.pos[1], W.pos[2], W.pos[3]) end
			if not W.mirrorIn then
				if not W.noVel then W.mirror.velocity = vec3(f[1] * W.speed, f[2] * W.speed, f[3] * W.speed) end
				if not W.noRot then W.mirror.rotation = planeCF(W.pos) end
			end
		end
		local om = W.mirror[W.omk]
		if W.omegaIn then W.mirror[W.omk] = vec3(om.X + 0.01, om.Y, om.Z)
		else W.mirror[W.omk] = vec3(0.01 * math.sin(W.simT * 3), 0.02, 0.03 * math.cos(W.simT * 2)) end
		if W.cam then W.cam.position, W.cam.rotation = W.mirror.position, (o.camTurn and W.mirror.rotation * CFrame.Angles(0, 0, math.pi / 2) or W.mirror.rotation) end
		if W.mirrorB then W.mirrorB.velocity, W.mirrorB.rotation = W.mirror.velocity, planeCF({ W.pos[1] + 1000, W.pos[2] + 2000, W.pos[3] + 3000 }) end
		local a = W.aero
		a.time, a.altitude, a.x, a.z = W.clock, W.alt(), W.pos[1], W.pos[3]
		if W.pIn then a.p += 0.01 else a.p = 0.01 * math.sin(W.simT * 3) end
		if not W.aeroIn then a.speed, a.bank = W.speed * W.spdK, W.gb * W.bankK end
	end
	function W.step(dt)
		W.prev = { pos = { W.pos[1], W.pos[2], W.pos[3] }, speed = W.speed, gb = W.gb, f0 = { W.f0[1], W.f0[2], W.f0[3] } }
		if W.posIn then -- 位置表是输入: 脚本挪过的位置接着用 (游戏只是「位置 += 速度·dt」)
			local p = W.posIn == "cf" and W.mirror.rotation.Position or W.mirror.position
			W.pos = { p.X, p.Y, p.Z }
		end
		W.simT, W.clock = W.simT + dt, W.clock + dt
		if W.aeroIn then
			if type(W.aero.speed) == "number" then W.speed = W.aero.speed / W.spdK end
			if type(W.aero.bank) == "number" then W.gb = W.aero.bank / W.bankK end
		end
		if W.mirrorIn then
			local v, c = W.mirror.velocity, W.mirror.rotation
			W.speed = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
			local u2 = W.u()
			W.gb = math.atan2(dot(c.x, u2), dot(c.y, u2))
			W.f0 = { -c.z[1], -c.z[2], -c.z[3] }
		end
		if type(W.mirror.throttle) == "number" then W.throttle = W.mirror.throttle end -- 155: 游戏读活表油门字段当输入 (假设, 待真机验证)
		W.speed += W.engine * W.throttle * dt
		for i = 1, 3 do W.pos[i] += W.f0[i] * W.speed * dt end
		for name, tk in pairs(W.tanks) do
			local r = W.reg[name]
			if W.regIn then -- 登记项是输入
				r.g = math.max(0, r.g - W.burn * W.throttle * dt)
				tk.liquid = r.g
				r.k = tk.liquid / tk.liquidCapacity
			else -- 油箱表是输入
				tk.liquid = math.max(0, tk.liquid - W.burn * W.throttle * dt)
				r.g, r.k = tk.liquid, tk.liquid / tk.liquidCapacity
			end
		end
		W.write()
	end
	function W.saveState() -- 存档带出去的 state: 每次一张新表
		local r, up, bk
		if W.mirrorIn then r, up, bk = W.mirror.rotation.x, W.mirror.rotation.y, W.mirror.rotation.z else r, up, bk = W.att() end
		local f = W.f0 -- 存档的速度是游戏当前的速度 (镜像表是输入时才取镜像表里的; 镜像表晚一帧时不能用它)
		local vx, vy, vz
		if W.mirrorIn then local v = W.mirror.velocity; vx, vy, vz = v.X, v.Y, v.Z else vx, vy, vz = f[1] * W.speed, f[2] * W.speed, f[3] * W.speed end
		local s = {
			clock = W.clock, x = W.pos[1], y = W.pos[2], z = W.pos[3], vx = vx, vy = vy, vz = vz,
			wx = o.omegaNeg and -W.mirror[W.omk].X or 0, wy = o.omegaNeg and -W.mirror[W.omk].Y or 0, wz = o.omegaNeg and -W.mirror[W.omk].Z or 0,
			r = { r[1], up[1], bk[1], r[2], up[2], bk[2], r[3], up[3], bk[3] },
			throttle = W.throttle, levels = { 1, 2 }, tanks = {}, mass = 15000, altitude = W.alt(), airborne = W.airborne,
			autopilot = { altitude = 2720.22, speed = 375.66, power = "hold" },
		}
		for k, tk in pairs(W.tanks) do
			s.tanks[k] = { math.floor(tk.liquid * 100 + 0.5) / 100, math.floor(tk.oxidiser * 100 + 0.5) / 100 } -- {liquid, 氧化剂}: 容量不在存档里
		end
		return s
	end
	function W.makeGC()
		local noise = {}
		for i = 1, 300 do noise[i] = { i = i, v = i * 1.5, s = "n" .. i, t = { i } } end
		noise[#noise + 1] = function() end
		noise[#noise + 1] = newproxy()
		noise[#noise + 1] = coroutine.create(function() end)
		W.other = { alpha = 0, beta = 0, p = 0, q = 0, r = 0, bank = 0, heading = 0, speed = 120, time = W.clock, altitude = 99999, x = 10, z = 20 } -- 别人的飞机: 时钟一样, 高度不一样
		W.frozen = table.freeze({ position = W.mirror.position, velocity = W.mirror.velocity, rotation = W.mirror.rotation }) -- 存档那一刻的冻结拷贝
		W.copy = { position = W.mirror.position, velocity = W.mirror.velocity, rotation = W.mirror.rotation } -- 没冻结的拷贝: 不会自己动
		W.gcFalse = { W.mirror, W.aero, W.other, W.frozen, W.copy, W.design }
		for _, tk in pairs(W.tanks) do W.gcFalse[#W.gcFalse + 1] = tk end
		if o.ambiguousTank then
			local source = W.tanks["wing:2"]
			W.ambiguousTank = { key = "wing:2", liquid = source.liquid, liquidCapacity = source.liquidCapacity, oxidiser = source.oxidiser, oxidiserCapacity = source.oxidiserCapacity }
			W.ambiguousReg = { g = source.liquid, k = source.liquid / source.liquidCapacity, n = "wing:2", t = W.ambiguousTank }
			W.gcFalse[#W.gcFalse + 1] = W.ambiguousTank
			W.gcFalse[#W.gcFalse + 1] = W.ambiguousReg
		end
		if o.staleRegistration then
			local source = W.tanks["wing:2"]
			source.key = nil -- 只剩登记关系: 让重复 n/t 候选走 exactRegValue 消歧分支
			W.staleTank = { key = "stale:wing:2", liquid = source.liquid + 50, liquidCapacity = source.liquidCapacity, oxidiser = source.oxidiser, oxidiserCapacity = source.oxidiserCapacity }
			W.staleReg = { g = W.staleTank.liquid, k = W.staleTank.liquid / W.staleTank.liquidCapacity, n = "wing:2", t = W.staleTank }
			W.gcFalse[#W.gcFalse + 1] = W.staleTank
			W.gcFalse[#W.gcFalse + 1] = W.staleReg
		end
		if o.foreignNamedTank then
			local source = W.tanks["wing:2"]
			source.key = nil
			W.reg["wing:2"] = nil
			W.foreignTank = { key = "wing:2", liquid = source.liquid + 50, liquidCapacity = source.liquidCapacity, oxidiser = source.oxidiser, oxidiserCapacity = source.oxidiserCapacity }
			W.foreignReg = { g = W.foreignTank.liquid, k = W.foreignTank.liquid / W.foreignTank.liquidCapacity, n = "wing:2", t = W.foreignTank }
			W.gcFalse[#W.gcFalse + 1] = W.foreignTank
			W.gcFalse[#W.gcFalse + 1] = W.foreignReg
		end
		if o.nearForeignNamedTank then
			local source = W.tanks["wing:2"]
			source.key = nil
			W.reg["wing:2"] = nil
			W.nearForeignTank = { key = "wing:2", liquid = source.liquid + 0.5, liquidCapacity = source.liquidCapacity, oxidiser = source.oxidiser, oxidiserCapacity = source.oxidiserCapacity }
			W.nearForeignReg = { g = W.nearForeignTank.liquid, k = W.nearForeignTank.liquid / W.nearForeignTank.liquidCapacity, n = "wing:2", t = W.nearForeignTank }
			W.gcFalse[#W.gcFalse + 1] = W.nearForeignTank
			W.gcFalse[#W.gcFalse + 1] = W.nearForeignReg
		end
		if o.registrationOnly then -- 油箱表只从登记项 t 可达: 不在 getgc 顶层出现
			for i = #W.gcFalse, 1, -1 do if W.gcFalse[i] == W.tanks["wing:2"] then table.remove(W.gcFalse, i) end end
		end
		for _, r in pairs(W.reg) do W.gcFalse[#W.gcFalse + 1] = r end
		if o.missingTank then -- 油箱表从 GC 和登记项都消失: 只能等待重扫
			for i = #W.gcFalse, 1, -1 do
				local v = W.gcFalse[i]
				if v == W.tanks["wing:2"] or v == W.reg["wing:2"] then table.remove(W.gcFalse, i) end
			end
		end
		if W.cam then W.gcFalse[#W.gcFalse + 1] = W.cam end
		if W.mirrorB then
			if o.frameBFirst then table.insert(W.gcFalse, 1, W.mirrorB) else W.gcFalse[#W.gcFalse + 1] = W.mirrorB end
		end
		for i = 1, #noise do W.gcFalse[#W.gcFalse + 1] = noise[i] end
		W.gcTrue = table.move(W.gcFalse, 1, #W.gcFalse, 1, {}) -- 两份一样: 测去重
	end
	-- 飞机不损坏: Damage 模块 (名字像「让零件坏掉」的函数会往 heat 上记; 其余是查询 / 维护 / 给界面看的) + 我的飞机零件
	local PQ = setmetatable({}, { __mode = "k" })
	local PMT = { __type = "Instance" }
	PMT.__index = function(p, k) if k == "CanQuery" then return PQ[p] end; return rawget(p, k) end
	PMT.__newindex = function(p, k, v)
		if k == "CanQuery" then
			if p.Parent == nil then error("零件已经不在了, 不能写它") end
			PQ[p] = v
			return
		end
		rawset(p, k, v)
	end
	local function mkPart(n, parent, q) -- q = false: 游戏自己关掉查询的零件 (装饰件)
		local p = { Name = n, Parent = parent, IsA = function(_, c) return c == "BasePart" end, IsDescendantOf = function(self, m) return m == self.Parent end }
		PQ[p] = q ~= false
		return setmetatable(p, PMT)
	end
	W.descCalls, W.ccN = 0, 0 -- GetDescendants 调了几次 / newcclosure 调了几次
	W.model = setmetatable({ GetDescendants = function() W.descCalls += 1; return W.parts end }, { __type = "Instance" })
	W.otherModel = setmetatable({ GetDescendants = function() return W.otherParts end }, { __type = "Instance" })
	W.parts = { mkPart("Fuselage", W.model), mkPart("Wing", W.model), mkPart("Deco", W.model, false), mkPart("Tail", W.model) }
	W.otherParts = { mkPart("OtherWing", W.otherModel) }
	W.stray = mkPart("Stray", nil) -- 不在任何飞机模型下面
	W.broken = setmetatable({ Name = "Broken", IsA = function(_, c) return c == "BasePart" end, IsDescendantOf = function() error("查不了") end }, { __type = "Instance" }) -- 查它属于谁时会炸
	W.planes = { { mine = false, model = W.otherModel }, { mine = true, model = W.model } } -- 别人的排前面: 「认不出是谁的」不能顺着第一架飞机算
	W.ds = { heat = 0, upd = 0, owner = 0, cool = 0, n = {} }
	local function rec(k) W.ds.n[k] = (W.ds.n[k] or 0) + 1 end
	W.cls = { damage = function(_, amt) rec("cls.damage"); W.ds.heat += amt end, cool = function() rec("cls.cool"); W.ds.cool += 1 end } -- 对象的方法放在元表 __index 里
	W.dmg = {
		hit = function(_, amt) rec("hit"); W.ds.heat += amt end,
		cut = function(_, amt) rec("cut"); W.ds.heat += amt end,
		lose = function() rec("lose"); W.ds.heat += 17 end,
		holes = function(_, amt) rec("holes"); W.ds.heat += amt end,
		onClient = function(_, _, what) rec("onClient"); W.ds.heat += 3 end,
		blast = function() rec("blast"); W.ds.heat += 50 end,
		onCrash = function() rec("onCrash"); W.ds.heat += 999 end,
		addHeat = function(_, amt) rec("addHeat"); W.ds.heat += amt end,
		touch = function() rec("touch"); W.ds.heat += 1 end,
		getHeat = function() rec("getHeat"); return W.ds.heat end,
		isBroken = function() rec("isBroken"); return W.ds.heat > 100 end,
		heat = function() rec("heat"); return W.ds.heat end,
		update = function() rec("update"); W.ds.upd += 1 end,
		reset = function() rec("reset"); W.ds.heat = 0 end,
		setOwner = function() rec("setOwner"); W.ds.owner += 1 end,
		teardown = function() rec("teardown"); W.ds.owner = 0 end,
		report = function() rec("report"); return { 1, 2 } end,
		damageReport = function() rec("damageReport"); return { 3, 4 } end,
		new = function() rec("new"); return { damage = function(_, amt) rec("obj.damage"); W.ds.heat += amt end } end,
		createDamage = function() rec("createDamage"); return { hit = function(_, amt) rec("obj2.hit"); W.ds.heat += amt end } end,
		newClass = function() rec("newClass"); return setmetatable({}, { __index = W.cls }) end,
		forPlane = function() rec("forPlane"); return W.shared end, -- 两次返回同一张表
		nested = { burn = function() rec("burn"); W.ds.heat += 7 end, cool = function() rec("cool"); W.ds.cool += 1 end },
	}
	local function countF(t) -- 模块里 (含子表) 一共几个函数
		local n = 0
		for _, v in pairs(t) do if type(v) == "function" then n += 1 elseif type(v) == "table" then n += countF(v) end end
		return n
	end
	W.shared = { damage = function(_, amt) rec("shared.damage"); W.ds.heat += amt end }
	W.sharedOrig = W.shared.damage
	W.dmgN = countF(W.dmg)
	W.dmgScript = { Name = "Damage", IsA = function(_, c) return c == (o.dmgNotModule and "Folder" or "ModuleScript") end, GetFullName = function() return "ReplicatedStorage.PlaneBuilder.Damage" end }
	W.ups = setmetatable({}, { __mode = "k" }) -- 每个函数的上值名字 (真机的 debug.getupvalue 给的)
	W.ups[W.dmg.hit], W.ups[W.dmg.blast] = { "heat", "limits" }, { "heat", "parts", "" }
	W.requireCalls = 0
	function W.require(ms)
		W.requireCalls += 1
		if ms ~= W.dmgScript then error("require 了一个不认识的东西") end
		if W.requireErr then error("模块还没加载好") end
		return W.dmg
	end
	W.hookCalls = 0
	if o.hookfunction then -- 假 hookfunction: 只记账, 把「原函数」原样交回去 (真机上会连本体一起换; 这里靠表字段那一条路生效)
		W.hookfunction = function(f, g) W.hookCalls += 1; if type(g) ~= "function" then W.hookBad = true end; if o.hookNil or (o.hookNilFor and f == W.dmg[o.hookNilFor]) then return nil end; return f end
	end
	return W
end

-- ───────── 把飞行段装进一个函数 (每个用例一份新的局部状态) ─────────
local FLIGHT = [==[
--@@FLIGHT@@
]==]
if not FLIGHT:find("local snap, liveT, cands", 1, true) then
	error("这个文件要经 tools/run_flight_test.py 合并后再跑 (缺飞行段)")
end
local WRAP = table.concat({
	"return function(P)",
	"local F, S, W, feature, ownTbl, ncAdd, ncDel, toast, fmt, nn, on, me, workspace, RS, warn, logFns, opt = P.F, P.S, P.W, P.feature, P.ownTbl, P.ncAdd, P.ncDel, P.toast, P.fmt, P.nn, P.on, P.me, P.workspace, P.RS, P.warn, P.logFns, P.opt",
	"local Http = P.Http",
	"local patchValue, restorePatches = P.patchValue, P.restorePatches",
		"local os, getgc, typeof, Vector3, CFrame, VIM, Enum = P.os, P.getgc, P.typeof, P.Vector3, P.CFrame, P.VIM, P.Enum",
	"local require, hookfunction, newcclosure, debug = P.require, P.hookfunction, P.newcclosure, P.debug or debug",
	"local game = {}",
	"local scan, envSummary, uiSummary, gcProbe, envKey, tot, fmtEntry = function() end, function() return {} end, function() return {} end, function() return {} end, function() return '' end, function() return 0 end, function() end",
	"local CAP, planes, remotes, sent, got, hadLoading, needRescan = 2000, P.planes or {}, {}, {}, {}, false, false",
	"local lastEnv, lastEnvS, lastPS, lastUS, lastRemN, lastRescanAt, logScan, logRev, scanVer, scanAt, wsN = {}, '', '', '', 0, 0, 1, 0, 1, '测试', 0",
	"local setSpy, setWatch, isRemote, wantRemote, attachRemote = function() end, function() end, function() end, function() end, function() end",
	FLIGHT,
	"end",
}, "\n")

local REMOTE = { Name = "CargoRemote" }
local function fmt(v)
	if type(v) == "table" then
		local o = {}
		for i, x in ipairs(v) do o[#o + 1] = tostring(x) end
		return "{" .. table.concat(o, ",") .. "}"
	end
	return tostring(v)
end
local function nn(v) return tonumber(v) or 0 end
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

local function newCase(o)
	local W = newWorld(o)
	W.makeTables(); W.write(); W.makeGC()
	local F, S, WUI, FEATS, warns, toasts = {}, {}, {}, {}, {}, {}
	local handler, hookMask, logs, keys = nil, nil, {}, {} -- 154: 钩子掩码 (FireServer/InvokeServer 都要挂) + 飞测写日志的收集箱; 155: VIM 按键记录
	local function feature(e)
		local k = e.kind or "toggle"
		if k == "toggle" then F[e.key] = e.def == true
		elseif k == "num" then S[e.key] = e.def
		elseif k == "hold" then F[e.key] = false end
		local n = e.num
		e.num = nil
		FEATS[#FEATS + 1] = e
		if n then feature({ kind = "num", key = n[1], def = n[2], label = e.label }) end
		if e.init then e.init() end -- 真注册表建完控件后调一次
	end
	loadstring(WRAP)()({
		F = F, S = S, W = WUI, feature = feature, ownTbl = setmetatable({}, { __mode = "k" }), patchValue = patchValue, restorePatches = restorePatches,
		Http = { JSONDecode = function(_, value) return value end },
		ncAdd = function(_, mask, fn) handler = fn; hookMask = mask; return true end, ncDel = function() handler = nil end,
		logFns = { initLog = function() end, writeLog = function(s) logs[#logs + 1] = s end },
		opt = function(k, d) return d end, -- 155: 存档键 (ackey/deckey) 在测试里一律用默认键名
		VIM = { SendKeyEvent = function(_, down, key, rep, inst) keys[#keys + 1] = { down = down, key = tostring(key), rep = rep } end }, -- 155: 真键盘油门键
		Enum = { KeyCode = setmetatable({}, { __index = function(_, k) return k end }) },
		toast = function(m) toasts[#toasts + 1] = m end, fmt = fmt, nn = nn, on = function() end,
		me = { FindFirstChildOfClass = function() return nil end }, workspace = { GetChildren = function() return {} end, CurrentCamera = o.aim and { CFrame = o.aim, ViewportSize = { X = 1280, Y = 720 }, FieldOfView = 70 } or nil },
		RS = { DescendantAdded = {}, FindFirstChild = function(_, name, rec) return (name == "Damage" and rec) and W.dmgScript or nil end },
		planes = W.planes, require = W.require, hookfunction = W.hookfunction, newcclosure = function(f) W.ccN += 1; return f end,
		debug = { info = function(_, what) return what == "l" and 42 or nil end, getupvalue = function(f, i) local u = W.ups[f]; return u and u[i] end },
		warn = function(m) warns[#warns + 1] = m end,
		os = { clock = function() return W.simT end, date = function() return "1970-01-01 00:00:00" end }, getgc = function(inc) return inc and W.gcTrue or W.gcFalse end,
		typeof = myTypeof, Vector3 = Vector3, CFrame = CFrame,
	})
	local C = { W = W, F = F, S = S, FEATS = FEATS, warns = warns, toasts = toasts, logs = logs, keys = keys, Http = { JSONDecode = function(_, value) return value end } }
	function C.mask() return hookMask end -- 154: 存档钩子挂的掩码 (真机 log-5: 只挂 InvokeServer 时收不到 FireServer 存档)
	function C.feat(key, kind)
		for _, e in ipairs(FEATS) do
			if e.key == key and (kind == nil or (e.kind or "toggle") == kind) then return e end
		end
		return nil
	end
	function C.hooked() return handler ~= nil end
	function C.setToggle(key, v)
		for _, e in ipairs(FEATS) do
			if e.key == key and (e.kind or "toggle") == "toggle" then F[key] = v; if e.set and e.set(v) == false then F[key] = false end; return end
		end
		error("没有开关 " .. key)
	end
	function C.off(key)
		for _, e in ipairs(FEATS) do
			if e.key == key and e.off then e.off(); return end
		end
		error("没有清理入口 " .. key)
	end
	function C.hold(key, v)
		for _, e in ipairs(FEATS) do
			if e.key == key and e.kind == "hold" then F[key] = v; if e.set then e.set(v) end; return end
		end
		error("没有按住钮 " .. key)
	end
	function C.tick(dt)
		for _, e in ipairs(FEATS) do if e.kind == "tick" and e.tick then e.tick(dt) end end
	end
	function C.invoke(a, b, c) handler(REMOTE, "InvokeServer", a, b, c) end
	function C.fire(a, b, c) handler(REMOTE, "FireServer", a, b, c) end -- 154: 游戏的 flight save 走的就是这条
	function C.design(design) handler({ Name = "Design" }, "FireServer", design) end -- 模拟游戏发出自机设计 JSON
	function C.save() C.invoke("flight", "save", { state = W.saveState(), plane = "Trainer copy 2", slot = 12 }) end
	function C.run(n, dt)
		dt = dt or 1 / 60
		for _ = 1, n do C.tick(dt); W.step(dt) end
	end
	function C.claim() C.save(); C.run(2) end
	function C.lines()
		for _, e in ipairs(FEATS) do if e.key == "plane" then return e.dump(true) end end
		error("没有 dump")
	end
	function C.hasIn(L, pat)
		for _, l in ipairs(L) do if l:find(pat, 1, true) then return true end end
		return false
	end
	function C.hasLine(L, exact) -- 整行一模一样
		for _, l in ipairs(L) do if l == exact then return true end end
		return false
	end
	function C.has(pat) return C.hasIn(C.lines(), pat) end -- 备注只打一次就清: 要连续查几条就拿 C.stat() 返回的那份行
	function C.live()
		local n = 0
		for _, l in ipairs(C.lines()) do if l:find("活表[", 1, true) then n += 1 end end
		return n
	end
	function C.stat() -- 头行里的计数 + 全部行
		local L = C.lines()
		local h
		for _, l in ipairs(L) do if l:find("-- 飞行增强:", 1, true) then h = l end end
		if not h then return { live = -1 }, L end
		local t = {
			live = tonumber(h:match("活表=(%d+)张")), cands = tonumber(h:match("候选 (%d+)")), pins = tonumber(h:match("钉 (%d+)")),
			scans = tonumber(h:match("扫描 (%d+)")), fails = tonumber(h:match("未果 (%d+)")),
		}
		local a, b, c, d, e, f, g = h:match("写 速(%d+) 气(%d+) 姿(%d+) 坡(%d+) 角(%d+) 移(%d+) 油(%d+)")
		t.wrV, t.wrS, t.wrR, t.wrB, t.wrA, t.wrP, t.wrF = tonumber(a), tonumber(b), tonumber(c), tonumber(d), tonumber(e), tonumber(f), tonumber(g)
		t.vNow = tonumber(h:match("位移速率 (%d+)"))
		return t, L
	end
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
local function fuelBand(cap) return math.min(cap * 0.5, math.max(0.05, cap * 0.005)) end
local function inFuelBand(v, cap, extra) return v <= cap + 1e-9 and v >= cap - fuelBand(cap) - (extra or 0) - 1e-6 end

print("P 临时属性补丁所有权")
do
	local object = { speed = 16, optional = nil }
	local patches = setmetatable({}, { __mode = "k" })
	patchValue(patches, object, "speed", 80)
	patchValue(patches, object, "speed", 120)
	object.external = "game-owned"
	object.optional = "temporary"
	restorePatches(patches)
	check("P1 重复写入只保留初始值, 不碰未补丁的属性", object.speed == 16 and object.optional == "temporary", tostring(object.speed))
	patchValue(patches, object, "speed", 90)
	object.speed = 33 -- 游戏在补丁生效期间接管了这个属性
	restorePatches(patches)
	check("P2 游戏后续写入不被卸载覆盖", object.speed == 33, tostring(object.speed))
	patchValue(patches, object, "speed", 90)
	object.speed = 44
	patchValue(patches, object, "speed", 120)
	restorePatches(patches)
	check("P3 重复应用补丁前吸收游戏的新值作为恢复基线", object.speed == 44, tostring(object.speed))
end


do
	print("A 认领 + 无限油")
	local C = newCase({ cam = true })
	local W = C.W
	C.setToggle("pfuel", true)
	C.save()
	C.run(2) -- 分帧走一遍 GC 收候选 (走完就认, 不用等下一次存档)
	local st, L1 = C.stat()
	check("A1 只开无限油: 不做整遍扫描 (不卡), 分帧收候选认下 13 颗油箱钉 (liquid / oxidiser / g / k)", st.scans == 0 and st.pins == 13 and C.hasIn(L1, "油箱表 5张 认13 托0"), `扫描 {st.scans} 钉 {st.pins}`)
        local Cp = newCase({ cam = true })
        Cp.setToggle("pbind", true)
        Cp.save(); Cp.run(20)
        local sp = Cp.stat()
        check("A26 后台绑活表: 没按任何飞行钮, 存档后自己把活表绑上", sp.live > 0, `活表 {sp.live}`)
        local Cq = newCase({ cam = true })
        Cq.save()
        local _, LF = Cq.stat()
        check("A27 换机后第一次存档把字段全列出来 (找 RCS 这类没钉上的资源)", C.hasIn(LF, "存档字段 (") and C.hasIn(LF, "油箱字段:") and C.hasIn(LF, "RCS 探针:"), "无字段行")
check("A28 不损坏接了撞地入口: Wreck.Destroy/Report/Adrift/new 都包上, 只在开着+在天上+自机时吞掉", FLIGHT:find("local function installWreck()", 1, true) ~= nil and FLIGHT:find("Wreck 撞地拦截", 1, true) ~= nil and FLIGHT:find("local okRcs, errRcs = pcall", 1, true) ~= nil and FLIGHT:find("table.clear(wCnt); table.clear(wOrd)", 1, true) ~= nil, "Wreck 接线不全")
check("A29 无限油: 一颗钉都没有时扫描加码 (步子×8 / 预算×8) + 0.25 秒重试 + 拒绝样本带数值", FLIGHT:find("if #fuel == 0 then step, budget = TANK_STEP * 8, TANK_BUDGET * 8 end", 1, true) ~= nil and FLIGHT:find("wait = 0.25", 1, true) ~= nil and FLIGHT:find("local rejEx", 1, true) ~= nil and FLIGHT:find("if c >= step or", 1, true) ~= nil, "加速/样本没接上")
check("A30 无限油: 一颗钉都没有时按登记关系认领 (不校验油量), 有钉子时不走这条路", FLIGHT:find("local function regClaim(name)", 1, true) ~= nil and FLIGHT:find("if not key and #fuel == 0 then", 1, true) ~= nil and FLIGHT:find("按登记认领", 1, true) ~= nil, "登记认领没接上")
do
	local Cg = newCase({ throttle = 0 })
	Cg.setToggle("pfuel", true)
	Cg.save(); Cg.run(2)
	local capG = Cg.W.tanks["wing:1"].liquidCapacity
	local stG = Cg.W.saveState()
	stG.tanks["wing:1"][1] = capG * 0.5
	Cg.invoke("flight", "save", { state = stG, plane = "Trainer copy 2", slot = 12 })
	-- 语义改了: 只抬到「这份存档里见过的最高液位」, 不抬到表上的容量。真机 wing:1 表容量 49804, 存档液位一直在 499 上下, 按容量补 = 油量翻 100 倍, 质量一边倒, 飞机直接倒。
	check("A31 存档表加油: 只抬到见过的最高液位, 不按表容量 (按容量补会把油量放大到质量一边倒)", math.abs(stG.tanks["wing:1"][1] - capG * 0.5) <= 1e-6 and stG.tanks["wing:1"][1] < capG - 1e-6, `{stG.tanks["wing:1"][1]} vs 见过 {capG * 0.5} / 容量 {capG}`)
end
do
	local Ci = newCase({ throttle = 0 })
	Ci.setToggle("pguard", true)
	Ci.save(); Ci.run(30)
	local lbl = Ci.W and Ci.W.plane_status
	check("A32 不损坏开关不再自己弹回, 面板那行能显示状态", Ci.F.pguard == true and (lbl == nil or tostring(lbl.Text):find("不损坏", 1, true) ~= nil), `pguard={tostring(Ci.F.pguard)} text={tostring(lbl and lbl.Text)}`)
end

	do
		check("A33 落地存档不再拆钩子 (真机 05:22-05:29 钩子 48->0 掉了 6 次): 源码里 not flying 分支不再 clearHooks", FLIGHT:find('if #gHooks > 0 then gNote("离开飞行状态，已恢复 Damage 原函数"); clearHooks() end', 1, true) == nil and FLIGHT:find('钩子留着', 1, true) ~= nil)
	end

	-- 活表 (加速 / 横移 / 翻滚要用的镜像表) 还得整遍扫 GC: 按了飞行按钮才扫
	local Ca = newCase({ cam = true })
	Ca.hold("paccel", true)
	Ca.claim()
	local sa, La = Ca.stat()
	check("A2 按住飞行钮: 整遍扫一次; 别人的气动表没认", sa.scans == 1 and Ca.hasIn(La, "不是本机"), `扫描 {sa.scans}`)
	local concl
	for _, l in ipairs(La) do if l:find("GC false=", 1, true) then concl = l end end
	local gcN, gcT = #Ca.W.gcFalse, 0
	for _, o in ipairs(Ca.W.gcFalse) do if type(o) == "table" then gcT += 1 end end
	check("A2b 结论行写了两份列表各自的表数", concl ~= nil and concl:find(`false={gcN}(表 {gcT})`, 1, true) ~= nil and concl:find(`true={gcN}(表 {gcT})`, 1, true) ~= nil, concl and string.sub(concl, 1, 70))
	Ca.run(2)
	local st2, L2 = Ca.stat()
	check("A3 活表 3 张 (镜像/气动/相机); 拷贝还在候选里等 2 秒", st2.live == 3 and st2.cands == 1, `活表 {st2.live} 候选 {st2.cands}`)
	check("A4 认出了位置表和气动表", Ca.hasIn(L2, "[位置]") and Ca.hasIn(L2, "[气动]"))
	check("A5 相机表标成不写", Ca.hasIn(L2, "相机表(不写)"))
	check("A6 镜像表绑定: 位置/速度/角速/姿态", Ca.hasIn(L2, "位置=Vector3:position") and Ca.hasIn(L2, "速度=Vector3:velocity") and Ca.hasIn(L2, "角速=Vector3:omega") and Ca.hasIn(L2, "姿态=Vector3:rotation"))
	check("A7 气动表绑定: 时钟/速度/坡度/角速", Ca.hasIn(L2, "时钟=time=") and Ca.hasIn(L2, "速度=speed=") and Ca.hasIn(L2, "坡度=bank=") and Ca.hasIn(L2, "角速=p/q/r"))
	C.run(58)
	local st3 = C.stat()
	local drip = W.burn / 60 -- 最后一步游戏又烧掉的一点
	check("A8 油写入了", st3.wrF > 0, `油 {st3.wrF}`)
	check("A8b 只开无限油时不跑飞行那段 (位移速率不更新, 速度/位置/姿态/坡度/角速一个都没写)", st3.vNow == 0 and st3.wrV == 0 and st3.wrP == 0 and st3.wrS == 0 and st3.wrR == 0 and st3.wrB == 0 and st3.wrA == 0, `位移速率 {st3.vNow} 速 {st3.wrV} 移 {st3.wrP}`)
	check("A9 wing:1 补满且落在死区内", inFuelBand(W.tanks["wing:1"].liquid, 2399.0827, drip), d2(W.tanks["wing:1"].liquid))
	check("A10 wing:2 补满且落在死区内 (存档里第二个数是 0 也算)", inFuelBand(W.tanks["wing:2"].liquid, 216.8564, drip), d2(W.tanks["wing:2"].liquid))
	check("A11 section:3 和空油箱 wing:4 补满且落在死区内 (空油箱靠 key 名字)", inFuelBand(W.tanks["section:3"].liquid, 10, drip) and inFuelBand(W.tanks["wing:4"].liquid, 14.29, drip), d2(W.tanks["section:3"].liquid) .. " / " .. d2(W.tanks["wing:4"].liquid))
	check("A12 存档里油仍在死区内", inFuelBand(W.saveState().tanks["wing:1"][1], 2399.05, drip), d2(W.saveState().tanks["wing:1"][1]))
	Ca.run(150)
	local st4 = Ca.stat()
	check("A14 2 秒后拷贝被丢掉, 候选 0", st4.cands == 0 and st4.live == 3, `候选 {st4.cands} 活表 {st4.live}`)
	check("A13 无警告/提示", #C.warns == 0 and #C.toasts == 0 and #Ca.warns == 0, table.concat(C.warns, " / ") .. table.concat(C.toasts, " / "))
	local Cb = newCase({ cam = true })
	Cb.setToggle("pfuel", true)
	Cb.save()
	Cb.run(1) -- 第 1 帧: 走完候选 + 认领 + 补第一次
	local w1 = Cb.stat().wrF
	Cb.run(1)
	local w2 = Cb.stat().wrF
	Cb.run(2)
	local w3 = Cb.stat().wrF
	check("A15 补满模式把油贴住容量 (0.02% 内, 保证 HUD 绿色), 不是停在死区", w1 > 0 and w2 > w1 and w3 > w2, `{w1} → {w2} → {w3}`)
	-- 空油箱 / 没认上的油箱: 不退避, 每次存档都再认一遍
	local Cc = newCase({ throttle = 1 })
	Cc.setToggle("pfuel", true)
	Cc.save(); Cc.run(2); Cc.save(); Cc.run(2); Cc.save(); Cc.run(2)
	local sc = Cc.stat()
	check("A16 每次存档都认一遍 (不退回 30 秒 / 2 分钟), 钉子不重复", sc.scans == 0 and sc.pins == 13 and Cc.has("认39"), `扫描 {sc.scans} 钉 {sc.pins}`)

	-- 真机 09:21:38: 存档油量与当前满油油箱差几十, 旧逻辑把钉子全释放, 补油停止.
	-- 只有同名、同容量、当前和存档液量都在满油死区, 且候选唯一时, 才接受漂移.
	local Cd = newCase({ throttle = 0 })
	Cd.setToggle("pfuel", true)
	Cd.save(); Cd.run(2)
	local before = Cd.stat().pins
	local cap1 = Cd.W.tanks["wing:1"].liquidCapacity
	Cd.W.tanks["wing:1"].liquid = cap1
	local stale = Cd.W.saveState()
	stale.tanks["wing:1"][1] = cap1 - fuelBand(cap1) * 0.5
	Cd.invoke("flight", "save", { state = stale, plane = "Trainer copy 2", slot = 12 })
	Cd.run(2)
	local after, afterL = Cd.stat()
	check("A17 满油存档漂移仍保留旧钉子并继续补油", before == 13 and after.pins == 13 and after.wrF > 0 and Cd.hasIn(afterL, "接受 1 个满油漂移的旧油箱"), `前 {before} 后 {after.pins} 油 {after.wrF}`)
	local Ce = newCase({ throttle = 0 })
	Ce.setToggle("pfuel", true)
	Ce.save(); Ce.run(2)
	local before2 = Ce.stat().pins
	local cap2 = Ce.W.tanks["wing:1"].liquidCapacity
	Ce.W.tanks["wing:1"].liquid = cap2
	local low = Ce.W.saveState()
	low.tanks["wing:1"][1] = cap2 - 1000
	Ce.invoke("flight", "save", { state = low, plane = "Trainer copy 2", slot = 12 })
	Ce.run(2)
	check("A18 不再满油的存档漂移不得宽松接受", before2 == 13 and Ce.stat().pins < before2, `前 {before2} 后 {Ce.stat().pins}`)
	-- RCS/mono: wing:3/wing:4 是推进剂油箱; 只有 key 同名, 油量非满或为 0, 旧逻辑不认.
	local Cf = newCase({ throttle = 1, tanks = {
		["wing:5"] = { key = "wing:5", liquid = 208, liquidCapacity = 216.8564, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "mono", auto = false, spread = 1 },
		["wing:6"] = { key = "wing:6", liquid = 0, liquidCapacity = 100, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "mono", auto = false, spread = 1 },
	} })
	Cf.setToggle("pfuel", true)
	local rcs = Cf.W.saveState()
	rcs.tanks["wing:5"][1] = 210.89 -- 当前 208, 存档 210.89: 非满漂移; 旧逻辑会拒绝
	Cf.invoke("flight", "save", { state = rcs, plane = "Trainer copy 2", slot = 12 })
	Cf.run(2)
	local rst, rL = Cf.stat()
	check("A19 mono/RCS 非满油箱按 key 认领并补满", rst.pins >= 2 and near(Cf.W.tanks["wing:5"].liquid, 216.8564, 0.1) and Cf.hasIn(rL, "按 key 认领"), `钉 {rst.pins} wing:5 {d2(Cf.W.tanks["wing:5"].liquid)}`)
	check("A20 空 mono/RCS 油箱也按 key 认领并补满", near(Cf.W.tanks["wing:6"].liquid, 100, 0.1), `wing:6 {d2(Cf.W.tanks["wing:6"].liquid)}`)
	-- 非有限容量/异常大值: 不钉到 inf, 不让目标越抬越高.
	local Cg = newCase({ throttle = 0, tanks = {
		["wing:7"] = { key = "wing:7", liquid = 1, liquidCapacity = math.huge, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "mono", auto = false, spread = 1 },
	} })
	Cg.setToggle("pfuel", true)
	Cg.save(); Cg.run(2)
	check("A21 容量 inf 的油箱候选不钉", Cg.stat().pins == 0 and Cg.W.tanks["wing:7"].liquid == 1, `钉 {Cg.stat().pins} 油 {Cg.W.tanks["wing:7"].liquid}`)
	local Ch = newCase({ throttle = 0, tanks = {
		["wing:8"] = { key = "wing:8", liquid = 100, liquidCapacity = 100, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "liquid", auto = false, spread = 1 },
	} })
	Ch.setToggle("pfuel", true)
	Ch.save(); Ch.run(2)
	Ch.W.tanks["wing:8"].liquid = 150 -- 游戏给了一个超过容量的异常值
	Ch.run(2)
	check("A22 超过容量的异常值不把目标/油量越抬越高", Ch.stat().pins > 0 and Ch.W.tanks["wing:8"].liquid == 150, `钉 {Ch.stat().pins} 油 {Ch.W.tanks["wing:8"].liquid}`)
	local Ci = newCase({ throttle = 0, registrationOnly = true })
	Ci.setToggle("pfuel", true)
	Ci.save(); Ci.run(2)
	check("A23 油箱表只能从登记项 t 到达时也进入候选并补满", Ci.stat().pins > 0 and near(Ci.W.tanks["wing:2"].liquid, Ci.W.tanks["wing:2"].liquidCapacity, 0.1), `钉 {Ci.stat().pins} 油 {d2(Ci.W.tanks["wing:2"].liquid)}`)
	local Cj = newCase({ throttle = 0, missingTank = true })
	Cj.setToggle("pfuel", true)
	Cj.save(); Cj.run(2)
	local sj, Lj = Cj.stat()
	check("A24 无新候选时缺口仍排了重扫 (一颗钉都没钉上时窗口缩短到 2 秒)", sj.pins < 13 and Cj.hasIn(Lj, "后重扫 GC"), `钉 {sj.pins}`)
	-- 149: 氧化剂 (RCS/火箭推进剂) 与首版一致灌满到容量(RCS 才无限), 燃油照常补满
	local Ck = newCase({ throttle = 1, tanks = {
		["wing:9"] = { key = "wing:9", liquid = 50, liquidCapacity = 100, oxidiser = 10, oxidiserCapacity = 200, mixture = 4, system = "rocket", auto = false, spread = 1 },
	} })
	Ck.setToggle("pfuel", true)
	local rs = Ck.W.saveState()
	Ck.invoke("flight", "save", { state = rs, plane = "Trainer copy 2", slot = 12 })
	Ck.run(2)
	check("A25 RCS/氧化剂灌满到容量(200), 燃油照常补满", Ck.W.tanks["wing:9"].oxidiser == 200 and near(Ck.W.tanks["wing:9"].liquid, 100, 0.1), `氧化剂 {Ck.W.tanks["wing:9"].oxidiser} 燃油 {d2(Ck.W.tanks["wing:9"].liquid)}`)
end

do
	print("B 默认状态")
	local C = newCase({ throttle = 0 })
	local W = C.W
	check("B1 无限油默认开, 启动时自己装上存档钩子", C.F.pfuel == true and C.hooked() and #C.warns == 0 and #C.toasts == 0)
	check("B1b 默认补油档是首版的补满 (液体油和氧化剂都顶到容量)", C.F.pfuel == true and C.F.pfuelHold ~= true)
	check("B2 力度默认 200, 滚速 90, 响应 1.5; 高机动无额外数值", C.S.pthrust == 200 and C.S.proll == 90 and C.S.presp == 1.5 and C.S.pmanrate == nil)
	check("B3 推力开关 / 按住改平 已经删掉", C.feat("pthrust", "toggle") == nil and C.feat("plevel", "hold") == nil and C.F.pthrust == nil and C.F.plevel == nil)
	check("B4 高机动仅保留单个开关, 不生成独立方向键/速率控件", C.feat("pmaneuver", "toggle") ~= nil and C.feat("pmYawL") == nil and C.feat("pmYawR") == nil and C.feat("pmPitchUp") == nil and C.feat("pmPitchDown") == nil and C.feat("pmanrate", "num") == nil)
	local v0 = W.speed
	C.run(60)
	check("B5 不按任何东西: 速度不变", near(W.speed, v0, 1e-9))
	C.setToggle("pfuel", false)
	check("B6 无限油能关", C.F.pfuel == false)
end

do
	print("C 按住加速/减速 (155/156 通道2: 真键盘油门键 + 油门字段当输入; 表每帧被游戏重写 = 真机同款)")
	local C = newCase({ throttle = 0, engine = 200, aeroIn = false }) -- aeroIn=false: 游戏每帧重写两张表 (真机 v135/155 观察到的), 写输出必被盖
	local W = C.W
	C.S.pchan = 2 -- 156: 这段测通道 2 (按键油门)
	C.hold("paccel", true)
	C.claim()
	C.run(3) -- 认表比按键晚一两帧: 等活表立起来, 油门字段才钉得到
	check("C1 按住加速: 真键盘按住 W, 活表油门拉满 (量程 0..1)", #C.keys >= 1 and C.keys[1].down == true and C.keys[1].key == "W" and W.mirror.throttle == 1, tostring(W.mirror.throttle))
	local v1 = W.speed
	C.run(60)
	check("C2 油门=1 跑 1 秒: 速度 + 发动机加速度 200", near(W.speed - v1, 200, 0.01), d2(W.speed - v1))
	check("C3 头行显示按住加速=true", C.has("按住加速=true"))
	C.hold("paccel", false)
	local v2 = W.speed
	C.run(60)
	check("C4 松开: 键抬起 + 油门回到按前的 0, 不再加速", C.keys[#C.keys].down == false and W.mirror.throttle == 0 and near(W.speed, v2, 1e-9), tostring(W.mirror.throttle))
	check("C5 头行显示按住加速=false", C.F.paccel == false and C.has("按住加速=false"))
	C.hold("paccel", true)
	C.hold("pdecel", true)
	local v3 = W.speed
	C.run(30)
	check("C6 加速和减速一起按 = 不动 (键抬起, 油门复原)", C.keys[#C.keys].down == false and near(W.speed, v3, 1e-9), d2(W.speed - v3))
	C.hold("paccel", false)
	C.run(30)
	local v4 = W.speed
	C.run(60)
	check("C7 按住减速: 真键盘按住 S + 油门归零, 速度不涨", C.keys[#C.keys].down == true and C.keys[#C.keys].key == "S" and W.mirror.throttle == 0 and near(W.speed, v4, 1e-9), tostring(W.mirror.throttle))
	check("C8 全程没有警告", #C.warns == 0, table.concat(C.warns, " / "))
end

do
	print("D 翻滚 (气动表是输入, bank = -坡度 弧度)")
	local C = newCase({})
	local W = C.W
	C.hold("prollR", true)
	C.claim()
	check("D1 滚速默认 90", C.S.proll == 90)
	local g0, s0 = W.gb, C.stat()
	C.run(60)
	local s1 = C.stat()
	check("D2 右滚 1 秒 = 右翼低 90°", near(math.deg(W.gb - g0), -90, 0.5), d2(math.deg(W.gb - g0)))
	check("D3 写了气动表坡度", s1.wrB - s0.wrB == 60, `坡 {s1.wrB - s0.wrB}`)
	C.hold("prollR", false)
	C.hold("prollL", true)
	local g1 = W.gb
	C.run(60)
	check("D4 左滚 1 秒 = 回到 0°", near(math.deg(W.gb - g1), 90, 0.5), d2(math.deg(W.gb - g1)))
	C.hold("prollL", false)
	local g2 = W.gb
	C.run(30)
	check("D5 松手不动", near(W.gb, g2, 1e-9))
	C.hold("prollL", true)
	C.hold("prollR", true)
	local g3 = W.gb
	C.run(30)
	check("D6 左右一起按 = 不滚", near(W.gb, g3, 1e-9))
	check("D7 头行显示 翻滚=右左", C.has("翻滚=右左"))
	C.hold("prollL", false)
	C.S.proll = 45
	local g4 = W.gb
	C.run(60)
	check("D8 滚速改成 45°/秒", near(math.deg(W.gb - g4), -45, 0.5), d2(math.deg(W.gb - g4)))
	check("D9 头行显示 翻滚=右/45", C.has("翻滚=右/45"))
	local Cm = newCase({ omegaIn = true, pIn = true })
	Cm.setToggle("pmaneuver", true); Cm.claim()
	local mo0, mp0 = Cm.W.mirror.omega.X, Cm.W.aero.p
	Cm.run(60)
	check("D10 高机动: p 的增量是游戏的 2.6 倍", near((Cm.W.aero.p - mp0) / 0.6, 2.6, 0.03), d2((Cm.W.aero.p - mp0) / 0.6))
	check("D11 高机动: omega 的增量也是游戏的 2.6 倍", near((Cm.W.mirror.omega.X - mo0) / 0.6, 2.6, 0.03), d2((Cm.W.mirror.omega.X - mo0) / 0.6))
	local Cn = newCase({ omegaIn = true, pIn = true })
	Cn.claim()
	local mo1, mp1 = Cn.W.mirror.omega.X, Cn.W.aero.p
	Cn.run(60)
	check("D12 对照: 不开高机动是 1 倍", near((Cn.W.aero.p - mp1) / 0.6, 1, 0.02) and near((Cn.W.mirror.omega.X - mo1) / 0.6, 1, 0.02), d2((Cn.W.aero.p - mp1) / 0.6))

end

do
	print("E 翻滚 + 推力 (镜像表是输入)")
	local C = newCase({ aeroIn = false, mirrorIn = true, throttle = 0 })
	local W = C.W
	C.hold("prollR", true)
	C.claim()
	local g0, v0 = W.gb, W.speed
	C.run(60)
	check("E1 右滚 1 秒 = 右翼低 90°", near(math.deg(W.gb - g0), -90, 0.5), d2(math.deg(W.gb - g0)))
	local r, up = W.mirror.rotation.x, W.mirror.rotation.y
	local u = W.u()
	check("E2 镜像的右翼真的朝下", dot(r, u) < -0.99 and math.abs(dot(up, u)) < 0.1, `右·铅垂 {d2(dot(r, u))} 上·铅垂 {d2(dot(up, u))}`)
	C.hold("prollR", false)
	C.hold("paccel", true)
	local v1 = W.speed
	C.run(60)
	check("E3 按住加速 1 秒 +200 (通道1 挪位置/写速度)", near(W.speed - v1, 200, 0.01), d2(W.speed - v1))
	check("E4 速度沿机头方向", near(dot(norm({ W.mirror.velocity.X, W.mirror.velocity.Y, W.mirror.velocity.Z }), W.f0), 1, 1e-9))
end

do
	print("F 左右移 (位置表是输入)")
	local C = newCase({ throttle = 0, posIn = true })
	local W = C.W
	C.hold("pshiftR", true)
	C.claim()
	check("F1 头行显示 右移=true", C.has("右移=true"))
	local p0, r0, f0, v0 = { W.pos[1], W.pos[2], W.pos[3] }, W.r0(), W.f0, W.speed
	C.run(60)
	local d = { W.pos[1] - p0[1], W.pos[2] - p0[2], W.pos[3] - p0[3] }
	check("F2 右移 1 秒: 横着走 200 格, 航向上照旧 300 格", near(dot(d, r0), 200, 1) and near(dot(d, f0), v0, 1), `右 {d2(dot(d, r0))} 前 {d2(dot(d, f0))}`)
	check("F3 速度 / 坡度没动 (只是位置挪了)", near(W.speed, v0, 1e-9) and near(W.gb, 0, 1e-9))
	C.hold("pshiftR", false)
	local p1 = { W.pos[1], W.pos[2], W.pos[3] }
	C.run(30)
	local e = { W.pos[1] - p1[1], W.pos[2] - p1[2], W.pos[3] - p1[3] }
	check("F4 松手后不再横着走", math.abs(dot(e, W.r0())) < 2, d2(dot(e, W.r0())))
	C.hold("pshiftL", true)
	local p2, r5 = { W.pos[1], W.pos[2], W.pos[3] }, norm(W.r0())
	C.run(60)
	local f = { W.pos[1] - p2[1], W.pos[2] - p2[2], W.pos[3] - p2[3] }
	check("F5 左移 1 秒: 往左 200 格", near(dot(f, r5), -200, 1), d2(dot(f, r5)))
	C.hold("pshiftR", true)
	local p3, r6 = { W.pos[1], W.pos[2], W.pos[3] }, norm(W.r0())
	C.run(60)
	local g = { W.pos[1] - p3[1], W.pos[2] - p3[2], W.pos[3] - p3[3] }
	check("F6 左右一起按 = 不横着走", math.abs(dot(g, r6)) < 1, d2(dot(g, r6)))
	local C2 = newCase({ throttle = 0 }) -- 位置被游戏每帧覆盖: 写了但飞机没动
	C2.hold("pshiftR", true)
	C2.claim()
	local q0, s0 = { C2.W.pos[1], C2.W.pos[2], C2.W.pos[3] }, C2.stat()
	C2.run(60)
	local s1 = C2.stat()
	local h = { C2.W.pos[1] - q0[1], C2.W.pos[2] - q0[2], C2.W.pos[3] - q0[3] }
	check("F7 位置被游戏覆盖时: 位置键和 CFrame 都写了 (各 60 次), 飞机没横着走", s1.wrP - s0.wrP == 120 and math.abs(dot(h, C2.W.r0())) < 1e-6, `移 {s1.wrP - s0.wrP}`)
	local C3 = newCase({ throttle = 0, airborne = false, posIn = true })
	C3.hold("pshiftR", true)
	C3.claim()
	local s2 = C3.stat()
	C3.run(60)
	check("F8 地面不横着走", C3.stat().wrP - s2.wrP == 0)
	local C4 = newCase({ throttle = 0, posIn = true, cam = true })
	C4.hold("pshiftR", true)
	C4.claim()
	local s3 = C4.stat()
	C4.run(60)
	check("F9 相机表不碰 (只写镜像表的位置键 + CFrame 各 60 次)", C4.stat().wrP - s3.wrP == 120, `移 {C4.stat().wrP - s3.wrP}`)
	local C5 = newCase({ throttle = 0, posIn = true, noRot = true }) -- 表里没有姿态: 右翼方向拿存档的
	C5.hold("pshiftR", true)
	C5.claim()
	local a0, b0 = { C5.W.pos[1], C5.W.pos[2], C5.W.pos[3] }, norm(C5.W.r0())
	C5.run(60)
	local k = { C5.W.pos[1] - a0[1], C5.W.pos[2] - a0[2], C5.W.pos[3] - a0[3] }
	check("F10 表里没有姿态: 拿存档的右翼方向横着走 200 格", near(dot(k, b0), 200, 1) and not C5.hasIn(C5.lines(), "姿态="), d2(dot(k, b0)))
end

do
	print("G 游戏每帧把两张表都重写 (v4 在真机上的情形)")
	local C = newCase({ aeroIn = false, mirrorIn = false, throttle = 0 })
	local W = C.W
	C.hold("paccel", true)
	C.hold("prollR", true)
	C.claim()
	local v, g, s0 = W.speed, W.gb, C.stat()
	C.run(60)
	local s1 = C.stat()
	check("G1 写是写了 (气/速/姿/坡 各 60 次, 位置键 + CFrame 各 60 次)", s1.wrS - s0.wrS == 60 and s1.wrV - s0.wrV == 60 and s1.wrR - s0.wrR == 60 and s1.wrB - s0.wrB == 60 and s1.wrP - s0.wrP == 120, `气 {s1.wrS - s0.wrS} 速 {s1.wrV - s0.wrV} 姿 {s1.wrR - s0.wrR} 坡 {s1.wrB - s0.wrB} 移 {s1.wrP - s0.wrP}`)
	check("G2 但飞机没变 (被游戏覆盖)", near(W.speed, v, 1e-9) and near(W.gb, g, 1e-9))
	check("G3 无警告", #C.warns == 0)
end

do
	print("H 相机表 / 换了坐标系的镜像")
	local C = newCase({ cam = true, frameB = true })
	local W = C.W
	C.hold("prollR", true)
	C.claim()
	local hL = C.lines()
	check("H1 活表 4 张, 其中一张是「运动」", C.live() == 4 and C.hasIn(hL, "[运动]"), tostring(C.live()))
	local s0 = C.stat()
	C.run(60)
	local s1 = C.stat()
	check("H2 姿态只写了镜像表和运动表各 60 次 (相机表没写)", s1.wrR - s0.wrR == 120, `姿 {s1.wrR - s0.wrR}`)
	check("H3 相机姿态 = 飞机姿态", W.cam.rotation == W.mirror.rotation)
	C.hold("paccel", true)
	local s2 = C.stat()
	C.run(60)
	local s3 = C.stat()
	check("H5 加速: 速度只写镜像表和运动表各 60 次 (相机表没写); 位置: 镜像表 位置键 + CFrame 各 60, 运动表只有 CFrame 60 (它的位置换了坐标系, 绑不上)", s3.wrV - s2.wrV == 120 and s3.wrP - s2.wrP == 180, `速 {s3.wrV - s2.wrV} 移 {s3.wrP - s2.wrP}`)
end

do
	print("I 换飞机 (旧表不再更新)")
	local C = newCase({ cam = true })
	local W = C.W
	C.hold("paccel", true)
	C.claim()
	check("I1 原来 3 张", C.live() == 3, tostring(C.live()))
	local oldMirror, oldCam = W.mirror, W.cam
	W.pos = { 3000.5, 4800.25, -1500.75 }
	W.gb, W.speed, W.clock, W.simT = 0.2, 250, W.clock + 5, W.simT + 5 -- 真机上两次存档隔 5 秒
	W.makeTables(); W.write(); W.makeGC()
	C.run(2) -- 这两步脚本还在写旧表
	C.save()
	local iL = C.lines()
	check("I2 旧表被丢掉", C.hasIn(iL, "丢掉 3 张"))
	local oldV, oldR, oldP = oldMirror.velocity, oldCam.rotation, oldMirror.position
	C.run(2)
	check("I3 新表认领回来 3 张", C.live() == 3, tostring(C.live()))
	check("I4 旧表不再被写 (速度 / 姿态 / 位置都不动)", oldMirror.velocity == oldV and oldCam.rotation == oldR and oldMirror.position == oldP)
	local v1 = W.speed
	C.run(60)
	check("I5 加速作用在新飞机上", near(W.speed - v1, 200, 0.01), d2(W.speed - v1))
end

do
	print("J clear / resume")
	local C = newCase({})
	C.setToggle("pfuel", true)
	C.hold("paccel", true)
	C.claim()
	local st0 = C.stat()
	check("J1 认领 2 张 + 钉 15 个", st0.live == 2 and st0.pins == 15, `活表 {st0.live} 钉 {st0.pins}`)
	C.run(65) -- 开着飞行钮: 每帧都补 (65 不是 6 的倍数: 6 帧补一次的话会差两步)
	local stF = C.stat()
	local dripJ = C.W.burn * C.W.throttle / 60
	check("J1b 开着飞行钮也会补油 (死区内不重复写)", stF.wrF > st0.wrF and inFuelBand(C.W.tanks["wing:2"].liquid, 216.8564, dripJ), `油 {stF.wrF - st0.wrF} wing:2 {d2(C.W.tanks["wing:2"].liquid)}`)
	C.invoke("flight", "clear")
	local st1 = C.stat()
	check("J2 clear 后全清", st1.live == 0 and st1.pins == 0 and st1.cands == 0, `活表 {st1.live} 钉 {st1.pins} 候选 {st1.cands}`)
	C.run(150)
	local st2 = C.stat()
	check("J3 clear 后不再写", st2.wrF - st1.wrF == 0 and st2.wrS - st1.wrS == 0 and st2.wrV - st1.wrV == 0 and st2.wrP - st1.wrP == 0, `油 {st2.wrF - st1.wrF} 气 {st2.wrS - st1.wrS} 速 {st2.wrV - st1.wrV} 移 {st2.wrP - st1.wrP}`)
	C.save()
	C.run(2)
	local st3 = C.stat()
	check("J4 下一次存档重新认领 + 重新钉", st3.live == 2 and st3.pins == 15 and st3.scans == 2, `活表 {st3.live} 钉 {st3.pins} 扫描 {st3.scans}`)
	C.invoke("flight", "resume")
	check("J5 resume 也清", C.stat().live == 0)
end

do
	print("K 响应 (放大角速度的帧间增量)")
	local C = newCase({ omegaIn = true, pIn = true })
	local W = C.W
	C.setToggle("presp", true)
	check("K1 响应默认 1.5", C.S.presp == 1.5)
	C.claim()
	local o0, p0 = W.mirror.omega.X, W.aero.p
	C.run(60)
	check("K2 omega 的增量是游戏的 1.5 倍", near((W.mirror.omega.X - o0) / 0.6, 1.5, 0.02), d2((W.mirror.omega.X - o0) / 0.6))
	check("K3 p 的增量是游戏的 1.5 倍", near((W.aero.p - p0) / 0.6, 1.5, 0.02), d2((W.aero.p - p0) / 0.6))
	local C2 = newCase({ omegaIn = true, pIn = true })
	local o1, p1 = C2.W.mirror.omega.X, C2.W.aero.p
	C2.run(60)
	check("K4 对照: 不开响应是 1 倍", near((C2.W.mirror.omega.X - o1) / 0.6, 1, 0.02) and near((C2.W.aero.p - p1) / 0.6, 1, 0.02))
	local C3 = newCase({ omegaIn = true, omegaNeg = true }) -- 角速度键不叫 omega, 值是存档 w 的相反数
	C3.setToggle("presp", true)
	C3.claim()
	local o2 = C3.W.mirror.angVel.X
	C3.run(60)
	check("K5 角速度键换了名字 (值 = -w) 也认出来并放大", near((C3.W.mirror.angVel.X - o2) / 0.6, 1.5, 0.02) and C3.has("角速=Vector3:angVel"), d2((C3.W.mirror.angVel.X - o2) / 0.6))
end

do
	print("L 气动表的单位和符号校准")
	local C = newCase({ bankK = -180 / math.pi, spdK = 0.28, gb = 0.5 }) -- bank 用「度」, speed 用别的单位
	local W = C.W
	C.hold("prollR", true)
	C.claim()
	check("L1 认领时校准了 bank", C.has("bank/坡度"))
	local g0 = W.gb
	C.run(60)
	check("L2 右滚 1 秒 = 右翼低 90°", near(math.deg(W.gb - g0), -90, 0.5), d2(math.deg(W.gb - g0)))
	C.hold("prollR", false)
	C.hold("paccel", true)
	local v0 = W.speed
	C.run(60)
	check("L3 按住加速 1 秒 +200 (speed 单位不同)", near(W.speed - v0, 200, 0.05), d2(W.speed - v0))
	local C4 = newCase({ bankK = -180 / math.pi, gb = 0.5, cam = true, camTurn = true, frameB = true, frameBFirst = true }) -- 排在最前面的是运动表和姿态歪了 90° 的相机表
	C4.hold("prollR", true)
	C4.claim()
	local g4 = C4.W.gb
	C4.run(60)
	check("L6 坡度取自位置表 (运动表在前、相机表姿态歪 90° 也不带偏)", near(math.deg(C4.W.gb - g4), -90, 0.5) and C4.hasIn(C4.lines(), "bank/坡度 从 -1.000 改成 -57.296"), d2(math.deg(C4.W.gb - g4)))
	local C2 = newCase({ bankK = 1, gb = 0.5 }) -- 符号完全反过来
	C2.hold("prollR", true)
	C2.claim()
	check("L4 记下了改符号", C2.has("bank/坡度 从 -1.000 改成 1.000"))
	local g1 = C2.W.gb
	C2.run(60)
	check("L5 反号的表也滚对方向", near(math.deg(C2.W.gb - g1), -90, 0.5), d2(math.deg(C2.W.gb - g1)))
end

do
	print("M 地面 / 数值范围")
	local C = newCase({ airborne = false, throttle = 0 })
	local W = C.W
	C.hold("paccel", true)
	C.hold("prollR", true)
	C.hold("pshiftR", true)
	C.claim()
	local v, g, s0 = W.speed, W.gb, C.stat()
	C.run(60)
	check("M1 airborne=false 时不推不滚不挪", near(W.speed, v, 1e-9) and near(W.gb, g, 1e-9) and C.stat().wrP - s0.wrP == 0)
	local C2 = newCase({ throttle = 0 })
	C2.S.proll = 0
	C2.hold("prollR", true)
	C2.claim()
	local g2 = C2.W.gb
	C2.run(60)
	check("M4 滚速下限 5°/秒", near(math.deg(C2.W.gb - g2), -5, 0.2), d2(math.deg(C2.W.gb - g2)))
end

do
	print("N 不该认的表")
	local C = newCase({})
	local W = C.W
	C.hold("paccel", true)
	C.claim()
	check("N1 活表只有镜像 + 气动 (冻结拷贝/普通拷贝/别人的气动表都没认)", C.live() == 2, tostring(C.live()))
	C.run(200)
	C.save()
	local st = C.stat()
	check("N2 认领后不再重扫, 候选清空", st.scans == 1 and st.cands == 0 and st.live == 2, `扫描 {st.scans} 候选 {st.cands} 活表 {st.live}`)
	check("N3 拷贝没被写", W.copy.velocity == W.frozen.velocity and W.copy.rotation == W.frozen.rotation and W.copy.position == W.frozen.position)
	check("N4 别人的气动表没被写", W.other.speed == 120 and W.other.bank == 0)
	check("N5 无警告", #C.warns == 0)
end

do
	print("O 存档和活表差一帧")
	local C = newCase({ throttle = 0 })
	local W = C.W
	C.hold("paccel", true)
	C.claim()
	check("O1 认领 2 张", C.live() == 2, tostring(C.live()))
	W.lag = true -- 从现在起镜像表比存档晚一帧 (位置差 5 个单位左右)
	local dropped = false
	for _ = 1, 4 do
		C.run(300)
		C.save()
		if C.has("丢掉") then dropped = true end
	end
	local st = C.stat()
	check("O2 晚一帧的镜像表没有被丢掉", st.live == 2 and not dropped, `活表 {st.live} 丢过={tostring(dropped)}`)
	local v = W.speed
	C.run(60)
	check("O3 加速照常", near(W.speed - v, 200, 0.01), d2(W.speed - v))
end

do
	print("P 按住减速 (通道1 挪位置)")
	local C = newCase({ throttle = 0 })
	local W = C.W
	C.hold("pdecel", true)
	C.claim()
	local v1 = W.speed
	C.run(60)
	check("P1 按住 1 秒 -200", near(W.speed - v1, -200, 0.01), d2(W.speed - v1))
	check("P2 头行显示按住减速=true", C.has("按住减速=true"))
	C.hold("pdecel", false)
	local v2 = W.speed
	C.run(60)
	check("P3 松开不再减速", near(W.speed, v2, 1e-9))
	C.hold("paccel", true)
	C.hold("pdecel", true)
	local v3 = W.speed
	C.run(60)
	check("P4 加速和减速一起按 = 不动", near(W.speed, v3, 1e-9))
	C.hold("paccel", false)
	C.run(600)
	check("P5 减到 0 为止, 不会倒着飞", near(W.speed, 0, 1e-9), d2(W.speed))
	local C2 = newCase({ throttle = 0, aeroIn = false, mirrorIn = true })
	C2.hold("pdecel", true)
	C2.claim()
	local u1 = C2.W.speed
	C2.run(60)
	check("P6 镜像表是输入时也减速", near(C2.W.speed - u1, -200, 0.01), d2(C2.W.speed - u1))
	local C3 = newCase({ throttle = 0, spdK = 0.28 })
	C3.hold("pdecel", true)
	C3.claim()
	local w1 = C3.W.speed
	C3.run(60)
	check("P7 气动表 speed 单位不同也减对", near(C3.W.speed - w1, -200, 0.05), d2(C3.W.speed - w1))
	local C4 = newCase({ throttle = 0, airborne = false })
	C4.hold("pdecel", true)
	C4.claim()
	local x1 = C4.W.speed
	C4.run(60)
	check("P8 地面不减速", near(C4.W.speed, x1, 1e-9))
end

do local okW, errW = pcall(function() -- Q 段异常也只报一行, 不再让整个套件中断
	print("Q 油箱按结构认")
	local C = newCase({ throttle = 1 })
	local W = C.W
	C.setToggle("pfuel", true)
	C.save()
	C.run(2)
	local st, L = C.stat()
	check("Q1 不扫描也能认 (存档里第二个数是 0 也算): 候选 5 张 → 15 颗钉", st.scans == 0 and st.pins == 15 and C.hasIn(L, "油箱表 5张 认15 托0"), `扫描 {st.scans} 钉 {st.pins}`)
	-- 整遍扫描 (按住飞行钮才做) 的油箱备注还照旧
	local Cq = newCase({ throttle = 1 })
	Cq.setToggle("pfuel", true)
	Cq.hold("paccel", true)
	Cq.save()
	local Lq = Cq.lines()
	check("Q2 结论行写了油箱表张数", Cq.hasIn(Lq, "油箱表 5 张 (认领 5 / 没认 0 / 登记 4)"), "")
	check("Q3 备注里有每个油箱的钉法", Cq.hasIn(Lq, "油箱 wing:2 liquid=87.80935 → 216.8564") and Cq.hasIn(Lq, "油箱 wing:4 liquid=0 → 14.29"), "")
	C.run(600) -- 10 秒
	local s = W.saveState()
	check("Q4 四个油箱都满 (空油箱也加满)", near(s.tanks["wing:1"][1], 2399.05, 0.01) and near(s.tanks["wing:2"][1], 216.82, 0.01) and near(s.tanks["section:3"][1], 9.97, 0.01) and near(s.tanks["wing:4"][1], 14.26, 0.01),
		`wing:1 {s.tanks["wing:1"][1]} wing:2 {s.tanks["wing:2"][1]} section:3 {s.tanks["section:3"][1]} wing:4 {s.tanks["wing:4"][1]}`)
	check("Q5 氧化剂钉到自己的容量, 没被当成燃油容量", near(W.tanks["wing:1"].oxidiser, 2399.0827, 1e-9) and W.tanks["wing:2"].oxidiser == 0 and s.tanks["wing:2"][2] == 0, "")
	check("Q6 部件目录里的默认油箱没被写坏", near(W.design.liquid, 216.8564, 1e-9) and near(W.design.liquidCapacity, 216.8564, 1e-9), "")
	local C2 = newCase({ throttle = 1, regIn = true })
	C2.setToggle("pfuel", true)
	C2.save()
	C2.run(600)
	local s2 = C2.W.saveState()
	for _ = 1, 6 do C2.tick(1 / 60) end -- 脚本再跑 6 帧 (第 6 帧补油) 把 g / k 钉回容量; 不走游戏那一步, 所以没烧
	check("Q7 登记项是输入时也满 (g / k 钉住了)", near(s2.tanks["wing:1"][1], 2399.05, 0.01) and near(s2.tanks["wing:2"][1], 216.82, 0.01) and near(C2.W.reg["wing:2"].k, 1, 1e-9) and near(C2.W.reg["wing:2"].g, 216.8564, 1e-9),
		`wing:1 {s2.tanks["wing:1"][1]} wing:2 {s2.tanks["wing:2"][1]} g {C2.W.reg["wing:2"].g} k {C2.W.reg["wing:2"].k}`)
	local C3 = newCase({ throttle = 1 })
	C3.setToggle("pfuel", true)
	C3.save(); C3.run(300); C3.save(); C3.run(300); C3.save()
	check("Q8 只开无限油: 钉住之后也不做整遍扫描 (候选每 2 分钟才重走一遍)", C3.stat().scans == 0 and C3.stat().pins == 15, tostring(C3.stat().scans))
	local C4 = newCase({ throttle = 1, tanks = {
		["section:4"] = { key = "section:4", liquid = 14716.93, liquidCapacity = 20000, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 },
		["wing:9"] = { key = "wing:9", liquid = 5, liquidCapacity = 50, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 },
	} })
	C4.setToggle("pfuel", true)
	C4.hold("paccel", true) -- 整遍扫描的备注 (没认上的油箱表) 要按住飞行钮才有
	C4.save()
	local st4, L4 = C4.stat()
	check("Q9 没认上的油箱表进了备注 (key / liquid / oxidiser / mixture / system)", st4.pins == 6 and C4.hasIn(L4, "油箱表(没认) key=wing:2 liquid=216.8564/216.8564 oxidiser=216.8564/216.8564 mixture=1 system=rocket"), `钉 {st4.pins}`)
	local C5 = newCase({ throttle = 1, ambiguousTank = true })
	C5.setToggle("pfuel", true); C5.save(); C5.run(2)
	local ambiguous = C5.W.ambiguousTank
	check("Q10 同 key/同油量的重复 GC 油箱候选不做歧义认领, 避免误写别的飞机", C5.stat().pins == 12 and ambiguous.liquid == 87.80935 and C5.W.tanks["wing:2"].liquid < 87.80935, tostring(C5.stat().pins) .. "/" .. tostring(ambiguous.liquid))
	local C6 = newCase({ throttle = 1, staleRegistration = true })
	C6.setToggle("pfuel", true); C6.save(); C6.run(2)
	check("Q11 同名重复登记候选按存档油量消歧, 正确油箱补满且陈旧候选不被写入",
		C6.stat().pins == 15 and near(C6.W.tanks["wing:2"].liquid, C6.W.tanks["wing:2"].liquidCapacity - 2 / 60, 1e-6) and near(C6.W.staleTank.liquid, 137.80935, 1e-9),
		`pins={C6.stat().pins} actual={C6.W.tanks["wing:2"].liquid} stale={C6.W.staleTank.liquid}`)
	local C7 = newCase({ throttle = 1, foreignNamedTank = true })
	C7.setToggle("pfuel", true); C7.save(); C7.run(2)
	check("Q12 同 key/同登记名但油量属于别的飞机时拒绝认领, 回退到唯一存档数值候选",
		C7.stat().pins == 15 and near(C7.W.tanks["wing:2"].liquid, C7.W.tanks["wing:2"].liquidCapacity - 2 / 60, 1e-6) and near(C7.W.foreignTank.liquid, 137.80935, 1e-9),
		`pins={C7.stat().pins} actual={C7.W.tanks["wing:2"].liquid} foreign={C7.W.foreignTank.liquid}`)
	local C8 = newCase({ throttle = 1, nearForeignNamedTank = true })
	C8.setToggle("pfuel", true); C8.save(); C8.run(2)
	check("Q13 油量差 0.5L 的同名外机候选不能通过身份校验",
		C8.stat().pins == 15 and near(C8.W.tanks["wing:2"].liquid, C8.W.tanks["wing:2"].liquidCapacity - 2 / 60, 1e-6) and near(C8.W.nearForeignTank.liquid, 88.30935, 1e-9),
		`pins={C8.stat().pins} actual={C8.W.tanks["wing:2"].liquid} foreign={C8.W.nearForeignTank.liquid}`)
	local C9 = newCase({ throttle = 1, foreignNamedTank = true })
	C9.setToggle("pfuel", true); C9.setToggle("paccel", true); C9.save(); C9.run(2)
	check("Q14 GC 活表扫描不得用非零油量的 key 回退抢认外机油箱",
		C9.stat().pins == 15 and near(C9.W.tanks["wing:2"].liquid, C9.W.tanks["wing:2"].liquidCapacity - 2 / 60, 1e-6) and near(C9.W.foreignTank.liquid, 137.80935, 1e-9),
		`pins={C9.stat().pins} actual={C9.W.tanks["wing:2"].liquid} foreign={C9.W.foreignTank.liquid}`)
	local C10 = newCase({ throttle = 1 })
	local W10 = C10.W
	C10.setToggle("pfuel", true); C10.save(); C10.run(2)
	local oldTank = W10.tanks["wing:2"]
	local newTank = { key = "wing:2", liquid = 120, liquidCapacity = 216.8564, oxidiser = 0, oxidiserCapacity = 0, mixture = 0, system = "jet", auto = false, spread = 1 }
	local newReg = { g = 120, k = 120 / 216.8564, n = "wing:2", t = newTank }
	W10.tanks["wing:2"], W10.reg["wing:2"] = newTank, newReg
	W10.gcFalse[#W10.gcFalse + 1], W10.gcTrue[#W10.gcTrue + 1] = newTank, newTank
	W10.gcFalse[#W10.gcFalse + 1], W10.gcTrue[#W10.gcTrue + 1] = newReg, newReg
	oldTank.liquid = 17 -- 模拟换机后旧对象仍留在 GC, 但已不属于当前存档
	C10.save(); C10.run(2); C10.run(60)
	check("Q15 换机后同名油箱对象重建: 旧表解绑, GC 重扫并认领新表",
		C10.stat().pins == 15 and near(newTank.liquid, newTank.liquidCapacity - 2 / 60, 1e-6) and near(oldTank.liquid, 17, 1e-9),
		`pins={C10.stat().pins} new={newTank.liquid} old={oldTank.liquid}`)
	local C11 = newCase({ throttle = 1 })
	local W11 = C11.W
	C11.setToggle("pfuel", true); C11.save()
	local delayedTank = W11.tanks["wing:2"]
	for i = #W11.gcTrue, 1, -1 do if W11.gcTrue[i] == delayedTank then table.remove(W11.gcTrue, i) end end
	C11.run(2)
	check("Q16a 首轮 GC 漏掉一张油箱表时, 其他油箱先正常认领且保留重扫状态", C11.stat().pins > 0 and C11.stat().pins < 15, tostring(C11.stat().pins))
	W11.gcTrue[#W11.gcTrue + 1] = delayedTank -- 模拟执行器/GC 首轮快照漏项后对象重新可见
	C11.run(905) -- 15 秒重试窗口
	check("Q16b 首轮漏认的油箱在 15 秒后自动重扫并补齐", C11.stat().pins == 15 and near(delayedTank.liquid, delayedTank.liquidCapacity - 2 / 60, 1e-6), `pins={C11.stat().pins} liquid={delayedTank.liquid}`)
end); if not okW then print("  Q 段异常中止: " .. tostring(errW)) end end

do
	print("R 按下时还没有活表")
	local C = newCase({ throttle = 0 })
	C.hold("paccel", true)
	check("R1 没认领时按下有提示", #C.toasts == 1 and C.toasts[1]:find("下一次存档", 1, true) ~= nil, C.toasts[1] or "")
	C.hold("paccel", false)
	C.run(120)
	C.save() -- 这一次存档没有任何开关开着 (松开后钩子还留着, 就是为了等这一下)
	C.hold("paccel", true)
	C.run(2) -- 第一步游戏还没动, 第二步候选的值动了才认领
	check("R2 松手后下一次存档已经把活表找好 (只扫了 1 次, 这次按下不用再等)", C.live() == 2 and C.stat().scans == 1, `活表 {C.live()} 扫描 {C.stat().scans}`)
	check("R3 候选还在等验证时再按不重复提示", #C.toasts == 1, tostring(#C.toasts))
	local v = C.W.speed
	C.run(60)
	check("R4 立刻生效", near(C.W.speed - v, 200, 0.01), d2(C.W.speed - v))
end

do
	print("S 挪位置 (位置表是输入: 游戏只是「位置 += 速度·dt」)")
	local C = newCase({ throttle = 0, posIn = true, aeroIn = false })
	local W = C.W
	C.hold("paccel", true)
	C.claim()
	local p0, f0, v0, s0 = { W.pos[1], W.pos[2], W.pos[3] }, W.f0, W.speed, C.stat()
	C.run(60)
	local d = { W.pos[1] - p0[1], W.pos[2] - p0[2], W.pos[3] - p0[3] }
	check("S1 加速 1 秒: 航向上多走 200 格", near(dot(d, f0) - v0, 200, 1), d2(dot(d, f0) - v0))
	check("S2 表里的速度没变 (只挪了位置)", near(W.speed, v0, 1e-9))
	check("S3 位置键 + CFrame 各写了 60 次", C.stat().wrP - s0.wrP == 120)
	C.run(120)
	check("S4 头行的位移速率 ≈ 500 (300 + 200; 头行那个数是平滑过的)", math.abs(C.stat().vNow - 500) < 1, tostring(C.stat().vNow))
	local C2 = newCase({ throttle = 0, posIn = true, aeroIn = false })
	C2.hold("pdecel", true)
	C2.claim()
	local q0, g0, u0 = { C2.W.pos[1], C2.W.pos[2], C2.W.pos[3] }, C2.W.f0, C2.W.speed
	C2.run(60)
	local e = { C2.W.pos[1] - q0[1], C2.W.pos[2] - q0[2], C2.W.pos[3] - q0[3] }
	check("S5 减速 1 秒: 航向上少走 200 格", near(dot(e, g0) - u0, -200, 1), d2(dot(e, g0) - u0))
	local C3 = newCase({ throttle = 0, posIn = true, aeroIn = false })
	C3.S.pthrust = 3000
	C3.hold("pdecel", true)
	C3.claim()
	local r0, h0, w0 = { C3.W.pos[1], C3.W.pos[2], C3.W.pos[3] }, C3.W.f0, C3.W.speed
	C3.run(60)
	local f = { C3.W.pos[1] - r0[1], C3.W.pos[2] - r0[2], C3.W.pos[3] - r0[3] }
	check("S6 力度再大也只减掉九成: 飞机还往前飞, 不倒着走", near(dot(f, h0), w0 * 0.1, 1), d2(dot(f, h0)))
	local C4 = newCase({ throttle = 0, posIn = "cf", cfOnly = true, aeroIn = false }) -- 位置只存在 CFrame 里
	C4.hold("paccel", true)
	C4.claim()
	local a0, k0, m0, s4 = { C4.W.pos[1], C4.W.pos[2], C4.W.pos[3] }, C4.W.f0, C4.W.speed, C4.stat()
	C4.run(60)
	local g = { C4.W.pos[1] - a0[1], C4.W.pos[2] - a0[2], C4.W.pos[3] - a0[3] }
	check("S7 位置只存在 CFrame 里: 照样挪, 一次只挪一份 (60 次)", near(dot(g, k0) - m0, 200, 1) and C4.stat().wrP - s4.wrP == 60 and C4.hasIn(C4.lines(), "位置=CFrame:rotation"), `多走 {d2(dot(g, k0) - m0)} 移 {C4.stat().wrP - s4.wrP}`)
	local C5 = newCase({ throttle = 0, posIn = true, noVel = true, aeroIn = false }) -- 表里没有速度: 方向拿存档的
	C5.hold("paccel", true)
	C5.claim()
	local b0, n0, o0, s5 = { C5.W.pos[1], C5.W.pos[2], C5.W.pos[3] }, C5.W.f0, C5.W.speed, C5.stat()
	C5.run(60)
	local h = { C5.W.pos[1] - b0[1], C5.W.pos[2] - b0[2], C5.W.pos[3] - b0[3] }
	check("S8 表里没有速度: 拿存档的速度方向挪, 不写速度", near(dot(h, n0) - o0, 200, 1) and C5.stat().wrV - s5.wrV == 0, d2(dot(h, n0) - o0))
end
do local okW, errW = pcall(function() -- T 段异常也只报一行, 不再让整个套件中断
	print("T 飞机不损坏")
	check("T0 防回归: 飞机结构/挂载恢复必须直接使用 own, 不得对 pinned 形状候选调用", FLIGHT:find('if F.pguard and type(own) == "table" then restoreWingDamage(own) end', 1, true) ~= nil and FLIGHT:find('for _, design in ipairs(pinned)', 1, true) == nil and FLIGHT:find('restoreSectionWeapons', 1, true) == nil and FLIGHT:find('clearDamageMask(rawget(design, "radials"))', 1, true) ~= nil and FLIGHT:find('clearDamageMask(rawget(wing, "controls"))', 1, true) ~= nil and FLIGHT:find('clearDamageMask(rawget(wing, "mounts"))', 1, true) ~= nil and FLIGHT:find('clearDamageMask(type(fuselage) == "table" and rawget(fuselage, "sections") or nil)', 1, true) ~= nil and FLIGHT:find('rawget(wing, "lostMask")', 1, true) ~= nil, "own identity / controls / mounts")
	local C0 = newCase()
	local ownDesign = { radials = { { kind = "bomb", size = 1, uid = "guard-only", lostMask = 1 } }, fuselage = { sections = { { lostMask = 4 }, [3] = { lostMask = 5 } } }, wings = { { lostMask = 2, controls = { { lostMask = 7 } }, mounts = { { lostMask = 3 } }, cutLeft = 2, cutRight = 4 }, [3] = { lostMask = 13, controls = { { lostMask = 14 } }, mounts = { { lostMask = 15 } }, cutLeft = 1, cutRight = 1 } } }
	local enemyDesign = { radials = { { kind = "bomb", size = 1, uid = "guard-only", lostMask = 11 } }, fuselage = { sections = { { lostMask = 12 }, [3] = { lostMask = 16 } } }, wings = { { lostMask = 10, controls = { { lostMask = 9 } }, mounts = { { lostMask = 5 } }, cutLeft = 6, cutRight = 8 }, [3] = { lostMask = 17, controls = { { lostMask = 18 } }, mounts = { { lostMask = 19 } }, cutLeft = 2, cutRight = 2 } } }
	C0.W.gcTrue[#C0.W.gcTrue + 1] = enemyDesign
	C0.W.gcFalse[#C0.W.gcFalse + 1] = enemyDesign
	C0.design(ownDesign); C0.save()
	C0.setToggle("pguard", true) -- 故意不打开任何无限武器开关
	C0.run(180)
	check("T0a 只开飞机不损坏: 恢复 own 的挂载/舱段/机翼/舵面/挂架/切损, 同挂载特征的敌机候选保持原样",
		C0.F.wmissile ~= true and C0.F.wammo ~= true and C0.F.wbomb ~= true and C0.stat().cands == 0 and ownDesign.radials[1].lostMask == nil and ownDesign.fuselage.sections[1].lostMask == nil and ownDesign.fuselage.sections[3].lostMask == nil and ownDesign.wings[1].lostMask == nil and ownDesign.wings[1].controls[1].lostMask == nil and ownDesign.wings[1].mounts[1].lostMask == nil and ownDesign.wings[1].cutLeft == 0 and ownDesign.wings[1].cutRight == 0 and ownDesign.wings[3].lostMask == nil and ownDesign.wings[3].controls[1].lostMask == nil and ownDesign.wings[3].mounts[1].lostMask == nil and ownDesign.wings[3].cutLeft == 0 and ownDesign.wings[3].cutRight == 0 and enemyDesign.radials[1].lostMask == 11 and enemyDesign.fuselage.sections[1].lostMask == 12 and enemyDesign.fuselage.sections[3].lostMask == 16 and enemyDesign.wings[1].lostMask == 10 and enemyDesign.wings[1].controls[1].lostMask == 9 and enemyDesign.wings[1].mounts[1].lostMask == 5 and enemyDesign.wings[1].cutLeft == 6 and enemyDesign.wings[1].cutRight == 8 and enemyDesign.wings[3].lostMask == 17 and enemyDesign.wings[3].controls[1].lostMask == 18 and enemyDesign.wings[3].mounts[1].lostMask == 19 and enemyDesign.wings[3].cutLeft == 2 and enemyDesign.wings[3].cutRight == 2,
		`own={tostring(ownDesign.radials[1].lostMask)}/{tostring(ownDesign.wings[1].controls[1].lostMask)}/{tostring(ownDesign.wings[1].mounts[1].lostMask)} enemy={tostring(enemyDesign.radials[1].lostMask)}/{tostring(enemyDesign.wings[1].controls[1].lostMask)}/{tostring(enemyDesign.wings[1].mounts[1].lostMask)} cut={enemyDesign.wings[1].cutLeft}/{enemyDesign.wings[1].cutRight}`)
	local C = newCase()
	local W, N = C.W, C.W.dmgN
	C.run(2)
	W.dmg.hit(W.parts[1], 5) -- 没开: 照常记损坏
	check("T1 默认关: 不装钩子, 零件照常参与查询, Damage 模块照常记损坏", C.F.pguard == false and W.ds.heat == 5 and W.ds.n.hit == 1 and W.parts[1].CanQuery == true and not C.has("-- 飞机不损坏"), table.concat(C.lines(), " | "):sub(1, 200))
	C.setToggle("pguard", true)
	local L = C.lines()
	check("T2 开: 装上钩子 (模块 + 子表里的函数), 备注列出模块、函数名、上值", C.F.pguard == true and C.hasIn(L, "-- 飞机不损坏: true 钩子 " .. N .. " ") and C.hasIn(L, "ReplicatedStorage.PlaneBuilder.Damage: 只换表字段; " .. N .. " 个函数") and C.hasIn(L, "addHeat") and C.hasIn(L, "burn") and C.hasIn(L, "cool") and C.hasLine(L, "    hit @行42 上值 heat,limits") and C.hasLine(L, "    blast @行42 上值 heat,parts") and W.ccN == N, table.concat(L, " | "):sub(1, 400))
	local h0 = W.ds.heat
	W.dmg.hit(W.parts[1], 5); W.dmg.cut(W.parts[1], 4); W.dmg.blast(); W.dmg.addHeat(W.parts[1], 3); W.dmg.nested.burn()
	check("T3 开着: hit / cut / blast / addHeat / 子表里的 burn 都不调, 损坏没记上", W.ds.heat == h0 and W.ds.n.hit == 1 and not (W.ds.n.cut or W.ds.n.blast or W.ds.n.addHeat or W.ds.n.burn), tostring(W.ds.heat))
	local g1, b1, r1, d1 = W.dmg.getHeat(), W.dmg.isBroken(), W.dmg.report(), W.dmg.damageReport()
	W.dmg.update(); W.dmg.reset(); W.dmg.setOwner(); W.dmg.teardown(); W.dmg.nested.cool(); W.dmg.heat(); W.dmg.onCrash(); W.dmg.touch()
	check("T4 开着: 查询 / 初始化 / 维护 / 给界面看的 (report / damageReport) / crash / touch 这类名字照常放行 (getHeat / isBroken / heat / update / reset / setOwner / teardown / cool / onCrash / touch)", g1 == h0 and b1 == false and r1[2] == 2 and d1[2] == 4 and W.ds.upd == 1 and W.ds.owner == 0 and W.ds.cool == 1 and W.ds.n.heat == 1 and W.ds.n.onCrash == 1 and W.ds.n.touch == 1 and W.ds.heat == 1000, string.format("%s %s %s %s %s %s %s", tostring(g1), tostring(b1), tostring(r1[2]), tostring(W.ds.upd), tostring(W.ds.owner), tostring(W.ds.cool), tostring(W.ds.heat)))
	local L2 = C.lines()
	check("T5 状态行: 拦 5 放 12, 备注记下每个被拦 / 被放行的函数和参数类型", C.hasIn(L2, "拦 5 放 12") and C.hasIn(L2, "拦下 hit(Instance,number)") and C.hasIn(L2, "拦下 cut(Instance,number)") and C.hasIn(L2, "拦下 blast()") and C.hasIn(L2, "拦下 addHeat(Instance,number)") and C.hasIn(L2, "拦下 burn()") and C.hasIn(L2, "放行 onCrash()") and C.hasIn(L2, "放行 touch()") and C.hasIn(L2, "放行 report()") and C.hasIn(L2, "放行 nested.cool") == false, table.concat(L2, " | "):sub(1, 500))
	C.save() -- 存档说在天上
	C.run(40) -- 0.67 秒: 0.5 秒那一档该跑过了
	check("T6 在天上: 我的零件 CanQuery=false, 别人的零件不动; 0.5 秒才查一次 (40 帧里 GetDescendants 2 次)", W.parts[1].CanQuery == false and W.parts[2].CanQuery == false and W.otherParts[1].CanQuery == true and W.descCalls == 2 and W.parts[3].CanQuery == false and W.parts[4].CanQuery == false, tostring(W.descCalls))
	W.parts[2].Parent = nil -- 游戏把机翼拆了 / 换了一架飞机: 这块零件已经不在了
	W.airborne = false
	C.save()
	C.run(40)
	check("T7 落地 / 进机库: 零件还原 (建造时还要点选); 游戏自己关掉查询的零件不碰; 已经不在的零件不去写它 (写了会报错)", W.parts[1].CanQuery == true and W.parts[2].CanQuery == false and W.parts[3].CanQuery == false and W.parts[4].CanQuery == true and #C.warns == 0)
	W.airborne = true
	C.save()
	C.run(40)
	local off0, h8 = W.parts[1].CanQuery, W.ds.heat
	W.parts[4].Parent = nil -- 开关还开着的时候尾翼没了
	C.setToggle("pguard", false)
	W.dmg.hit(W.parts[1], 5); W.dmg.nested.burn()
	C.run(40)
	check("T8 关: 表字段换回去, 损坏照常记; 零件的 CanQuery 立刻还原, 之后也不再改", off0 == false and W.ds.heat == h8 + 12 and W.ds.n.hit == 2 and W.parts[1].CanQuery == true and W.parts[2].CanQuery == false and W.parts[3].CanQuery == false and W.parts[4].CanQuery == false and C.hasIn(C.lines(), "关: " .. N .. " 个钩子已换回原函数"), string.format("%s %s %s", tostring(off0), tostring(W.ds.heat), tostring(W.parts[1].CanQuery)))
	local h9 = W.ds.heat
	C.setToggle("pguard", true)
	W.dmg.hit(W.parts[1], 5)
	check("T9 再开: 重新装上, 不套两层", W.ds.heat == h9 and W.ds.n.hit == 2 and C.has("钩子 " .. N .. " "), tostring(W.ds.heat) .. " | " .. table.concat(C.lines(), " | "):sub(1, 120))
	check("T10 全程无警告", #C.warns == 0, table.concat(C.warns, " / "))
	local h18 = W.ds.heat
	W.dmg.hit(W.otherParts[1], 5)
	check("T18 第一个参数是别人飞机的零件: 放行 (别人的飞机照样冒烟掉件)", W.ds.heat == h18 + 5 and W.ds.n.hit == 3, tostring(W.ds.heat))
	local h19 = W.ds.heat
	W.dmg.hit(W.stray, 5); W.dmg.hit(W.broken, 5); W.dmg.hit(nil, 5); W.dmg.hit(7, 5)
	check("T19 认不出是谁的零件 / 查它属于谁时出错 / 第一个参数不是零件: 宁可多拦, 而且不炸", W.ds.heat == h19 and W.ds.n.hit == 3 and #C.warns == 0, tostring(W.ds.heat))
	local h20 = W.ds.heat
	local obj = W.dmg.new()
	obj.damage(W.parts[1], 9)
	check("T20 工厂函数 new() 返回的对象: 返回的表也装上钩子, damage 不调", W.ds.heat == h20 and W.ds.n.new == 1 and not W.ds.n["obj.damage"] and C.has("钩子 " .. (N + 1) .. " "), tostring(W.ds.heat) .. " | " .. table.concat(C.lines(), " | "):sub(1, 120))
	local o2 = W.dmg.newClass()
	o2.damage(W.parts[1], 9)
	o2.cool()
	check("T21 对象的方法在元表 __index 里: 也装上钩子 (damage 不调, cool 放行)", W.ds.heat == h20 and W.ds.n.newClass == 1 and not W.ds.n["cls.damage"] and W.ds.n["cls.cool"] == 1 and C.has("钩子 " .. (N + 3) .. " "), tostring(W.ds.heat) .. " | " .. table.concat(C.lines(), " | "):sub(1, 120))
	local st = W.dmg.createDamage() -- 工厂名字里带 damage: 照样放行, 返回的表装钩子
	st.hit(W.parts[1], 9)
	check("T24 工厂名字里带 damage (createDamage): 工厂本身放行 (不拦, 不然换一架飞机就没损坏状态了), 返回的对象照样拦", W.ds.heat == h20 and W.ds.n.createDamage == 1 and not W.ds.n["obj2.hit"] and C.has("钩子 " .. (N + 4) .. " "), tostring(W.ds.heat) .. " | " .. table.concat(C.lines(), " | "):sub(1, 120))
	local sh1, sh2 = W.dmg.forPlane(), W.dmg.forPlane()
	sh1.damage(W.parts[1], 9); sh2.damage(W.parts[1], 9)
	check("T25 工厂两次返回同一张表: 只装一次钩子 (不套两层), 照样拦", W.ds.heat == h20 and W.ds.n.forPlane == 2 and not W.ds.n["shared.damage"] and C.has("钩子 " .. (N + 5) .. " "), tostring(W.ds.heat) .. " | " .. table.concat(C.lines(), " | "):sub(1, 120))
	C.setToggle("pguard", false)
	obj.damage(W.parts[1], 9); o2.damage(W.parts[1], 4); st.hit(W.parts[1], 6); W.shared.damage(W.parts[1], 9)
	check("T22 关: 工厂对象上的钩子也换回去 (同一张表上的也是原函数)", W.ds.heat == h20 + 28 and W.ds.n["obj.damage"] == 1 and W.ds.n["cls.damage"] == 1 and W.ds.n["obj2.hit"] == 1 and W.ds.n["shared.damage"] == 1 and rawequal(W.shared.damage, W.sharedOrig), tostring(W.ds.heat))
	C.setToggle("pguard", true)
	local o3, sh3 = W.dmg.new(), W.dmg.forPlane()
	o3.damage(W.parts[1], 9); sh3.damage(W.parts[1], 9)
	check("T23 再开: 工厂对象重新装上 (上次装过的表不算数)", W.ds.heat == h20 + 28 and W.ds.n["obj.damage"] == 1 and W.ds.n["shared.damage"] == 1, tostring(W.ds.heat) .. " " .. tostring(W.ds.n["obj.damage"]))

	local C2 = newCase({ hookfunction = true })
	local N2 = C2.W.dmgN
	C2.setToggle("pguard", true)
	local hk0 = C2.W.hookCalls
	C2.W.dmg.hit(C2.W.parts[1], 5)
	check("T11 有 hookfunction: 连函数本体一起换 (N+1 次: 试一次 + N 个函数), 照样拦", C2.W.ds.heat == 0 and hk0 == N2 + 1 and C2.hasIn(C2.lines(), "hookfunction + 表字段"), "hook " .. hk0 .. " heat " .. C2.W.ds.heat)
	C2.setToggle("pguard", false)
	C2.W.dmg.hit(C2.W.parts[1], 5)
	check("T12 关: hookfunction 换回原函数 (N 次), 表字段也换回", C2.W.ds.heat == 5 and C2.W.hookCalls == N2 + 1 + N2, "hook " .. C2.W.hookCalls .. " heat " .. C2.W.ds.heat)

	local C3 = newCase({ hookfunction = true, hookNil = true })
	C3.setToggle("pguard", true)
	C3.W.dmg.hit(C3.W.parts[1], 5)
	check("T13 hookfunction 没交回原函数: 不敢用 (会自己调自己), 只换表字段, 照样拦", C3.W.ds.heat == 0 and C3.hasIn(C3.lines(), "只换表字段") and C3.W.hookCalls == 1, "hook " .. C3.W.hookCalls .. " heat " .. C3.W.ds.heat)

	local C8 = newCase({ hookfunction = true, hookNilFor = "blast" })
	C8.setToggle("pguard", true)
	C8.W.dmg.hit(C8.W.parts[1], 5); C8.W.dmg.blast()
	local ok27, err27 = pcall(function() C8.setToggle("pguard", false); C8.W.dmg.blast(); C8.W.dmg.hit(C8.W.parts[1], 5) end)
	check("T27 hookfunction 只对一个函数没交回原函数: 那个函数退回「只换表字段」, 照样拦, 关了照样还原 (还原时不拿 nil 去调 hookfunction)", C8.W.ds.heat == 55 and ok27 and #C8.warns == 0 and not C8.W.hookBad, tostring(C8.W.ds.heat) .. " " .. tostring(err27))

	local C4 = newCase()
	local W4, ms4 = C4.W, C4.W.dmgScript
	W4.dmgScript = nil
	C4.setToggle("pguard", true)
	check("T14 缺模块：开关回关并给出原因", not C4.F.pguard and C4.toasts[1]:find("保护未启动",1,true) ~= nil)
	W4.dmgScript = ms4
	C4.run(150)
	check("T15 失败后不在后台重试",W4.requireCalls==0)
	local C5=newCase(); C5.W.requireErr=true; C5.setToggle("pguard",true); C5.run(700)
	check("T16 加载失败不假亮",not C5.F.pguard and C5.W.requireCalls==1)
	local C6=newCase(); C6.W.dmg=5; C6.setToggle("pguard",true)
	check("T17 返回类型错误回关",not C6.F.pguard and #C6.warns==0)
	local C7=newCase({dmgNotModule=true}); C7.setToggle("pguard",true)
	check("T26 非模块不 require",not C7.F.pguard and C7.W.requireCalls==0)
end); if not okW then print("  T 段异常中止: " .. tostring(errW)) end end

do
	print("U 认领的容差 (float32 来的数)")
	local C = newCase({ x = 9000, y = 100 }) -- x 比 y 大得多: y 拿错成 x 的容差也看得出来
	local W = C.W
	local s = W.saveState()
	local function at(k, d) return s[k] + d * (1 + math.abs(s[k])) end -- 相对差 d × (1 + |值|)
	local function posT(dx, dy, dz) return { x = at("x", dx), y = at("y", dy), z = at("z", dz), vel = vec3(s.vx, s.vy, s.vz) } end
	local function aeroT(d) local a = table.clone(W.aero); a.time = at("clock", d); return a end
	-- 容差是 1e-6 × (1 + |值|): 差 5e-7 的算候选; 差 2e-6 的不算; y 差 5e-4 (绝对) 不算
	local extra = { posT(5e-7, 5e-7, 5e-7), aeroT(5e-7), posT(2e-6, 0, 0), posT(0, 2e-6, 0), posT(0, 0, 2e-6), posT(0, 5e-4, 0), aeroT(2e-6) }
	for _, t in ipairs(extra) do W.gcFalse[#W.gcFalse + 1] = t; W.gcTrue[#W.gcTrue + 1] = t end
	C.hold("paccel", true) -- 143: 整遍扫描只给飞行按钮用
	C.save()
	local st, L = C.stat()
	check("U1 差 5e-7 的位置表 / 气动表算候选 (3 + 2); 差 2e-6 和 y 差 5e-4 的不算, 也不留「状态表(对不上)」", st.scans == 1 and st.cands == 5 and not C.hasIn(L, "状态表(对不上"), `扫描 {st.scans} 候选 {st.cands}`)

	local C2 = newCase({ clock = 0 }) -- 存档的时钟是 0: 不按值找时钟键 (0 到处都是), 气动表的 time = 0 不算
	C2.hold("paccel", true)
	C2.save()
	C2.run(2)
	local s2 = C2.stat()
	check("U2 时钟是 0: 只认位置对得上的镜像; 气动表 (time = 0) 不认", s2.live == 1 and s2.cands == 1, `活表 {s2.live} 候选 {s2.cands}`)

	local C3 = newCase({})
	local W3 = C3.W
	local gc = {}
	for _, tk in pairs(W3.tanks) do gc[#gc + 1] = tk end
	for _, r in pairs(W3.reg) do gc[#gc + 1] = r end
	gc[#gc + 1] = W3.design
	W3.gcFalse, W3.gcTrue = gc, table.clone(gc) -- GC 里只有油箱: 没有状态候选, 活表 0 张
	C3.setToggle("pfuel", true)
	C3.save()
	C3.run(12)
	local w0 = C3.stat().wrF
	C3.setToggle("pfuel", false)
	C3.hold("paccel", true)
	C3.run(60)
	check("U3 无限油关着 (按住加速、还没有活表) 不补油", w0 > 0 and C3.stat().wrF == w0, `补油前 {w0} 关掉后 {C3.stat().wrF}`)

	local C4 = newCase({})
	C4.save()
	local r4 = C4.W.reg["wing:2"] -- 比例钉的目标是 1: 值超过 1 时不写, 目标也不跟着走
	r4.k = 1.5
	for _ = 1, 6 do C4.tick(1 / 60) end
	r4.k = 1.2
	for _ = 1, 6 do C4.tick(1 / 60) end
	check("U4 比例钉 (目标 1) 不跟着超过 1 的值走", r4.k == 1.2, tostring(r4.k))

	local C5 = newCase({})
	C5.save()
	C5.tick(1 / 60) -- 走完候选 + 认领
	local p0 = C5.stat().pins
	C5.W.design.liquid = "x" -- 油箱表里的数被换成字符串: 这颗钉子作废, 下一次补油时拔掉
	for _ = 1, 6 do C5.tick(1 / 60) end
	check("U5 钉子的值不再是数字: 下一次补油时拔掉 (15 → 14)", p0 == 15 and C5.stat().pins == 14, `钉 {p0} → {C5.stat().pins}`)
	local C6 = newCase({})
	C6.setToggle("pfuel", true)
	local emptyTank = C6.W.tanks["wing:2"]
	emptyTank.liquid = 0
	C6.W.reg["wing:2"].g, C6.W.reg["wing:2"].k = 0, 0
	C6.save(); C6.run(120)
	check("U6 空油箱通过登记项 n/t 认领, 即使存档油量为 0 也持续补回", emptyTank.liquid == emptyTank.liquidCapacity and C6.stat().pins >= 15, tostring(emptyTank.liquid) .. "/" .. tostring(emptyTank.liquidCapacity) .. " pins=" .. tostring(C6.stat().pins))
end

do local okW, errW = pcall(function() -- T续 段异常也只报一行, 不再让整个套件中断
	print("T (续) 首参是表 / 弹药模型")
	local C = newCase()
	local W = C.W
	C.setToggle("pguard", true)
	local h0 = W.ds.heat
	W.dmg.hit({ parts = { W.otherParts[1] } }, 5) -- 表里指着别人飞机的零件
	check("T28 首参是表, 表里指着别人飞机的零件: 放行 + 备注", W.ds.heat == h0 + 5 and C.has("放行 hit: 首参表指着别人的飞机"), tostring(W.ds.heat))
	local h1 = W.ds.heat
	W.dmg.hit({ parts = { W.parts[1] } }, 5) -- 表里指着我的零件
	W.dmg.hit({ parts = { W.otherParts[1] }, mine = W.parts[2] }, 5) -- 两边都有: 有我的就拦
	W.dmg.hit({ x = 1, y = 2 }, 5) -- 认不出是谁的: 拦, 备注记下键名
	W.dmg.hit({ owner = 999 }, 5) -- 主人字段是别人: 放行
	check("T29 表里指着我的零件 → 拦; 认不出的表 → 拦 (备注带键名); 主人字段是别人 → 放行", W.ds.heat == h1 + 5 and W.ds.n.hit == 2 and C.has("认不出首参(表): x,y") and #C.warns == 0, tostring(W.ds.heat) .. " / 实际调了 " .. tostring(W.ds.n.hit))
	local h2 = W.ds.heat
	W.dmg.lose({ design = { geometry = { parts = { W.parts[1] } } }, eject = {}, groups = {}, lost = {} }, {}, {})
	check("T31 日志中的 lose(table,table,table) 被识别为损坏入口; 深层自机零件引用被拦", W.ds.heat == h2 and not W.ds.n.lose, tostring(W.ds.heat))
	local h3 = W.ds.heat
	W.dmg.lose({ design = { geometry = { parts = { W.otherParts[1] } } }, eject = {}, groups = {}, lost = {} }, {}, {})
	check("T32 lose 的深层参数明确指向别人飞机时放行", W.ds.heat == h3 + 17 and W.ds.n.lose == 1, tostring(W.ds.heat))
	local h4 = W.ds.heat
	W.dmg.lose({ design = { geometry = { ownerId = 999 } }, eject = {}, groups = {}, lost = {} }, {}, {})
	check("T33 lose 的嵌套 ownerId/owner 信息能证明外机归属时放行", W.ds.heat == h4 + 17 and W.ds.n.lose == 2, tostring(W.ds.heat))
	local h5 = W.ds.heat
	local cyclic = { design = {} }; cyclic.design.back = cyclic
	W.dmg.lose(cyclic, {}, {})
	check("T34 lose 的循环机架表有界终止, 未识别归属时保守拦截", W.ds.heat == h5 and W.ds.n.lose == 2, tostring(W.ds.heat))
		local h6 = W.ds.heat
		W.dmg.lose({ design = {}, eject = {}, groups = {}, lost = {} }, { parts = { W.parts[1] } }, {})
		check("T35 自机零件只出现在第二参数时仍拦截", W.ds.heat == h6 and W.ds.n.lose == 2, tostring(W.ds.heat))
		local h7 = W.ds.heat
		W.dmg.lose({ design = {}, eject = {}, groups = {}, lost = {} }, { parts = { W.otherParts[1] } }, {})
		check("T36 外机零件只出现在第二参数时放行", W.ds.heat == h7 + 17 and W.ds.n.lose == 3, tostring(W.ds.heat))
		local h8 = W.ds.heat
		W.dmg.lose({ parts = { W.otherParts[1] } }, { parts = { W.parts[1] } }, {})
		check("T37 多参数同时含外机和自机引用时以自机引用优先拦截", W.ds.heat == h8 and W.ds.n.lose == 3, tostring(W.ds.heat))
		local h9 = W.ds.heat
		W.dmg.holes({ parts = { W.parts[1] } }, 5)
		check("T38 真机漏掉的 holes(table,table) 入口也按自机零件拦截", W.ds.heat == h9 and W.ds.n.holes == nil, tostring(W.ds.heat))
		local h10 = W.ds.heat
		W.dmg.holes({ parts = { W.otherParts[1] } }, 5)
		check("T39 holes 指向别人飞机时仍放行", W.ds.heat == h10 + 5 and W.ds.n.holes == 1, tostring(W.ds.heat))
		local h11 = W.ds.heat
		W.dmg.onClient({ parts = { W.parts[1] } }, {}, "hit")
		check("T40 真机实际调用的 onClient(table,table,string) 也按自机零件拦截", W.ds.heat == h11 and W.ds.n.onClient == nil, tostring(W.ds.heat))
		local h12 = W.ds.heat
		W.dmg.onClient({ parts = { W.otherParts[1] } }, {}, "hit")
		check("T41 onClient 指向别人飞机时仍放行", W.ds.heat == h12 + 3 and W.ds.n.onClient == 1, tostring(W.ds.heat))
		local noise = {}
		for i = 1, 200 do noise["k" .. i] = i end
		noise.parts = { W.parts[1] }
		local h13 = W.ds.heat
		W.dmg.hit(noise, 5)
		check("T42 大表首参里 parts 在噪声键后仍按自机拦截", W.ds.heat == h13 and W.ds.n.hit == 2, tostring(W.ds.heat))
		noise.parts = { W.otherParts[1] }
		local h14 = W.ds.heat
		W.dmg.hit(noise, 5)
		check("T42b 大表首参里明确外机 parts 仍放行", W.ds.heat == h14 + 5 and W.ds.n.hit == 3, tostring(W.ds.heat))
	local C2 = newCase()
	local W2 = C2.W
	W2.parts[4].Name = "Bomb" -- 挂架上的弹药模型
	W2.parts[2].Name = "MissileFin" -- 弹药模型的子件
	C2.setToggle("pguard", true)
	C2.save() -- 在天上
	C2.run(40)
	check("T30 名字像弹药模型的零件不关查询 (游戏要靠查询找它们), 别的零件照旧关掉", W2.parts[4].CanQuery == true and W2.parts[2].CanQuery == true and W2.parts[1].CanQuery == false and C2.has("零件 1 弹药模型 2") and #C2.warns == 0,
		`Bomb {tostring(W2.parts[4].CanQuery)} Fin {tostring(W2.parts[2].CanQuery)} 机身 {tostring(W2.parts[1].CanQuery)}`)
	C2.setToggle("pguard", false)
	check("T30b 关掉: 弹药模型本来就没动过", W2.parts[4].CanQuery == true and W2.parts[1].CanQuery == true)
end); if not okW then print("  T续 段异常中止: " .. tostring(errW)) end end

do
	print("V 真·不扣油 (实验开关)")
	check("V0 防回归: 油箱写入必须单字段 pcall + 读回验证, 不能让一个字段异常中断 assist", FLIGHT:find("local function fuelWrite(e, target)", 1, true) ~= nil and FLIGHT:find("fuelWrite(e, e.g)", 1, true) ~= nil and FLIGHT:find("tankStale, tankRetryAt = true, -1e9", 1, true) ~= nil and FLIGHT:find("pcall(rawset, t, k, nil)", 1, true) ~= nil and FLIGHT:find("pcall(rawset, e.t, e.k, nil)", 1, true) ~= nil, "isolated write / readback / rescan")
	local C8 = newCase({})
	C8.setToggle("pfuel", true); C8.save(); C8.run(2)
	local blocked = C8.W.tanks["wing:1"]
	local blockedValue = blocked.liquid
	rawset(blocked, "liquid", nil)
	setmetatable(blocked, { __index = function(_, k) if k == "liquid" then return blockedValue end end, __newindex = function(o, k, v) if k == "liquid" then error("read-only tank field") end; rawset(o, k, v) end })
	C8.tick(1 / 60)
	check("V15 单个只读油箱写入失败: 其他油箱仍正常补满, 写失败被记录而不打断飞行增强", C8.W.tanks["wing:2"].liquid == C8.W.tanks["wing:2"].liquidCapacity and C8.has("写失败"), tostring(C8.W.tanks["wing:2"].liquid) .. " / " .. tostring(C8.W.tanks["wing:2"].liquidCapacity))

	local C = newCase({})
	local W = C.W
	C.setToggle("pfuel", true)
	C.save(); C.run(2)
	check("V1 默认关: 油表照常被游戏烧, 每帧补回 (托 0)", C.stat().pins == 15 and C.has("托0"), "钉 " .. tostring(C.stat().pins))
	C.setToggle("pfuelHold", true)
	check("V2 开: 15 处油量全接管 (头行 托15, 钉子行带「接管」)", C.has("托15") and C.has("接管"), table.concat(C.lines(), " | "):sub(1, 200))
	C.run(120)
	check("V3 游戏往小里写: 油一点不掉 (2 秒后还是满的)", near(W.tanks["wing:1"].liquid, 2399.0827, 1e-9) and near(W.tanks["wing:1"].oxidiser, 2399.0827, 1e-9) and near(W.tanks["wing:2"].liquid, 216.8564, 1e-9) and near(W.reg["wing:2"].g, 216.8564, 1e-9) and near(W.reg["wing:2"].k, 1, 1e-9),
		`wing:1 ${d2(W.tanks["wing:1"].liquid)} wing:2 ${d2(W.tanks["wing:2"].liquid)} g ${d2(W.reg["wing:2"].g)} k ${d2(W.reg["wing:2"].k)}`)
	check("V3b 存档里也是满的", near(W.saveState().tanks["wing:1"][1], 2399.08, 0.005) and near(W.saveState().tanks["wing:2"][1], 216.86, 0.005), d2(W.saveState().tanks["wing:1"][1]))
	W.tanks["wing:1"].liquid = 3000 -- 游戏加注: 往大里写要留得住
	C.run(1)
	check("V4 往大里写: 留着, 目标跟着涨", near(W.tanks["wing:1"].liquid, 3000, 1e-9), d2(W.tanks["wing:1"].liquid))
	W.tanks["wing:1"].liquid = 100 -- 再往小里写: 丢掉
	C.run(1)
	check("V5 再往小里写: 丢掉", near(W.tanks["wing:1"].liquid, 3000, 1e-9), d2(W.tanks["wing:1"].liquid))
	rawset(W.tanks["wing:2"], "liquid", 50) -- 游戏绕过元表直接写
	C.run(1)
	check("V6 游戏绕过元表 rawset: 下一帧挪回接管的值", near(W.tanks["wing:2"].liquid, 216.8564, 1e-9), d2(W.tanks["wing:2"].liquid))
	C.setToggle("pfuelHold", false)
	check("V7 关: 元表摘掉, 数值写回表里", getmetatable(W.tanks["wing:1"]) == nil and getmetatable(W.reg["wing:2"]) == nil and near(W.tanks["wing:1"].liquid, 3000, 1e-9) and C.has("托0"), d2(W.tanks["wing:1"].liquid))
	local C6 = newCase({})
	C6.setToggle("pfuel", true); C6.save(); C6.run(2); C6.setToggle("pfuelHold", true)
	local replaced = C6.W.reg["wing:2"]
	rawset(replaced, "g", "game-owned")
	C6.run(1)
	check("V7a 游戏把被接管字段换成非数字: 保留外部值并停止接管该键", replaced.g == "game-owned", tostring(replaced.g))
	C6.setToggle("pfuelHold", false)
	check("V7b 关闭不覆盖游戏替换的字段", replaced.g == "game-owned", tostring(replaced.g))
	local C6n = newCase({})
	C6n.setToggle("pfuel", true); C6n.save(); C6n.run(2); C6n.setToggle("pfuelHold", true)
	local replacedNormally = C6n.W.reg["wing:2"]
	replacedNormally.g = "game-owned"
	check("V7c 普通赋值改成非数字: 立即放弃该键接管并保留外部值", replacedNormally.g == "game-owned", tostring(replacedNormally.g))
	C6n.setToggle("pfuelHold", false)
	check("V7d 普通赋值后关闭: 不覆盖游戏替换的字段", replacedNormally.g == "game-owned", tostring(replacedNormally.g))
	local C7 = newCase({})
	C7.setToggle("pfuel", true); C7.save(); C7.run(2); C7.setToggle("pfuelHold", true)
	local tank = C7.W.tanks["wing:1"]
	local foreignMeta = { __index = function(_, key) if key == "foreign" then return true end end }
	rawset(tank, "liquid", 100) -- 模拟游戏绕过旧接管写入较低油量
	setmetatable(tank, foreignMeta)
	C7.run(1) -- 接管运行中检测到外部替换, 立即撤销旧元表并进入回填
	C7.tick(1 / 60) -- 单独推进一次回填 tick, 不再模拟下一次游戏燃耗
	check("V7e 游戏替换接管元表: 下一次回填后保留外部元表并恢复容量", getmetatable(tank) == foreignMeta and tank.liquid == tank.liquidCapacity and tank.foreign == true, tostring(tank.liquid))
	C7.setToggle("pfuelHold", false)
	check("V7f 关闭后仍保留游戏元表", getmetatable(tank) == foreignMeta and tank.liquid ~= nil and tank.foreign == true, tostring(tank.liquid))
	C.run(30)
	check("V8 关了之后: 每帧补回, 但游戏烧得掉 (只差最后一步)", near(W.tanks["wing:2"].liquid, 216.8564 - 2 / 60, 1e-6), d2(W.tanks["wing:2"].liquid))
	local C2 = newCase({})
	C2.setToggle("pfuelHold", true)
	check("V9 还没钉住油箱就开: 提示, 不炸", #C2.toasts == 1 and C2.toasts[1]:find("还没有钉住的油箱", 1, true) ~= nil and #C2.warns == 0, C2.toasts[1] or "")
	C2.save(); C2.run(2)
	check("V10 之后认领的油箱: 认的时候就接管", C2.has("托15") and C2.has("接管"), table.concat(C2.lines(), " | "):sub(1, 200))
	local C3 = newCase({})
	local tk = C3.W.tanks["wing:2"]
	setmetatable(tk, { __index = function() return nil end }) -- 表自己带元表: 不碰
	C3.setToggle("pfuelHold", true)
	C3.save(); C3.run(2)
	C3.run(120) -- 不支持元表接管的这一箱逐帧回填; 游戏最后一步消耗应只留一帧差额
	check("V11a 表自己带元表: 逐帧回填也不加到满, 保持在开启时油量 (~87.8, 不是容量)", C3.has("托14 回填1 不可写0") and near(tk.liquid, 87.80935, 0.7) and tk.liquid < tk.liquidCapacity * 0.9 and #C3.warns == 0, d2(tk.liquid))
	C3.tick(1 / 60)
	check("V11b 下一次回填 tick 仍保持在开启时油量 (不恢复到容量)", near(tk.liquid, 87.80935, 0.7), d2(tk.liquid))
	local C4 = newCase({})
	C4.setToggle("pfuel", true)
	C4.setToggle("pfuelHold", true)
	C4.save(); C4.run(2)
	C4.invoke("flight", "clear") -- 换飞机: 接管中的表全部还原
	check("V12 clear: 接管中的表全部还原, 当前钉数与诊断计数归零", getmetatable(C4.W.tanks["wing:1"]) == nil and near(C4.W.tanks["wing:1"].liquid, 2399.0827, 1e-9) and C4.stat().pins == 0 and C4.has("托0 回填0 不可写0"), d2(C4.W.tanks["wing:1"].liquid))
	local C5 = newCase({})
	C5.setToggle("pfuel", true); C5.save(); C5.run(2); C5.setToggle("pfuelHold", true)
	local heldTank = C5.W.tanks["wing:1"]
	check("V13 油量不扣模式已接管", getmetatable(heldTank) ~= nil and C5.F.pfuelHold == true)
	C5.off("oil")
	check("V14 卸载油量功能会摘除接管元表并还原字段", getmetatable(heldTank) == nil and heldTank.liquid ~= nil and C5.F.pfuel == false and C5.F.pfuelHold == false, tostring(heldTank.liquid))
		-- 149 自查: 不扣 = 保持在开启那一刻的油量, 绝不回填到容量; 补满才加到容量 (这俩别再混为一谈)
		local Ca = newCase({})
		Ca.setToggle("pfuelHold", true) -- 只开不扣 (不补满)
		local ta = Ca.W.tanks["wing:2"]
		setmetatable(ta, { __index = function() return nil end }) -- 强制走「接管失败 → 逐帧回填」这条路
		Ca.save(); Ca.run(120)
		local Cb = newCase({})
		Cb.setToggle("pfuel", true) -- 补满
		Cb.save(); Cb.run(120)
		check("V16 不扣接管失败也不回填到容量 (保持开启时油量); 补满才到容量", ta.liquid < ta.liquidCapacity * 0.9 and Cb.W.tanks["wing:2"].liquid > ta.liquid + ta.liquidCapacity * 0.4, `不扣 ${d2(ta.liquid)} 补满 ${d2(Cb.W.tanks["wing:2"].liquid)} 容量 ${d2(ta.liquidCapacity)}`)
		local Cd = newCase({})
		Cd.setToggle("pfuel", true); Cd.save(); Cd.run(2); Cd.setToggle("pfuelHold", true)
		local td = Cd.W.tanks["wing:1"]
		local keep = td.liquid
		td.liquid = keep - 50 -- 游戏往小里写
		Cd.run(2)
		local denied = 0
		for _, ln in ipairs(Cd.lines()) do local n = ln:match("挡(%d+)"); if n then denied = math.max(denied, tonumber(n)) end end
		check("V17 不扣挡下调: 游戏往小里写被挡下并计数", near(td.liquid, keep, 1e-6) and denied >= 1, `保持 ${d2(keep)} 现在 ${d2(td.liquid)} 挡 ${denied}`)
end

do
	print("Z 记录飞行存档: 关掉所有飞行开关也要记坡度/角速 (对照日志要用)")
	local C = newCase({})
	C.off("oil")
	C.fire("flight", "save", { state = C.W.saveState(), plane = "Trainer copy 2", slot = 12 })
	C.run(2)
	check("Z1 关油也收到存档并写进日志", C.F.pfuel ~= true and C.has("存档:"), `补满=${tostring(C.F.pfuel)} 存档行=${tostring(C.has("存档:"))}`)
end

do
	print("W 154/155/156: 存档走 FireServer 也认 + 飞测 8s + 真键盘油门")
	local C = newCase({ cam = true })
	C.S.pchan = 2 -- 这段测通道 2 (按键油门)
	check("W1 存档钩子 InvokeServer 和 FireServer 都挂 (真机 log-5: flight save 走 FireServer, 只挂 InvokeServer → 活表 0 → 加减速全瞎)", C.mask() ~= nil and C.mask().FireServer == true and C.mask().InvokeServer == true)
	C.setToggle("pfuel", true)
	C.hold("paccel", true) -- 按住飞行钮: 存档那一刻整遍扫 GC (A2 同款流程)
	C.fire("flight", "save", { state = C.W.saveState(), plane = "Trainer copy 2", slot = 12 })
	C.run(2)
	local st = C.stat()
	check("W2 FireServer 存档也扫出活表", st.scans >= 1 and st.live == 3, `扫描 {st.scans} 活表 {st.live}`)
	check("W2b 按住加速先打真键盘油门键 (不需要活表)", #C.keys >= 1 and C.keys[1].down == true and C.keys[1].key == "W")
	C.hold("paccel", false)
	local btn
	for _, e in ipairs(C.FEATS) do if e.label == "飞测 8s" then btn = e end end
	check("W3 飞测按钮在 (计时采样, 不挡 flightOn)", btn ~= nil)
	btn.fn()
	C.run(60 * 9) -- 采 8 秒出结果
	local logged = table.concat(C.logs, "\n")
	check("W4 飞测到点写日志: 速度和转弯率都有数", logged:find("飞测", 1, true) ~= nil and logged:find("样本", 1, true) ~= nil and logged:find("速度", 1, true) ~= nil and logged:find("转弯率", 1, true) ~= nil, (logged:gsub("\n", " | ")):sub(-170))
	check("W5 全程不惊动警告", #C.warns == 0, table.concat(C.warns, " / "))
end

print(string.format("flight self-test: %d ok, %d FAIL", okN, failN))
if failN > 0 then print("FLIGHT_FAIL") else print("FLIGHT_OK") end
