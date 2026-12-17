local function installDrift(C) -- ═════════ 漂: 人物推进 (开着就一直沿车头方向推, 不需要油门/刹车) ═════════
	local F, S, UIS, feature, flat, hum, me, mk, nn, num, on, save, tap = C.F, C.S, C.UIS, C.feature, C.flat, C.hum, C.me, C.mk, C.nn, C.num, C.on, C.save, C.tap
	local att, vf
	local pedals = {}
	local pedalNames = { gas=1, throttle=1, accelerate=1, accelerator=1, brake=-1, decelerate=-1, ["油门"]=1, ["刹车"]=-1 }
	local function nativePedals()
		on(UIS.InputBegan, function(i)
			if not F.drift or not tap(i) then return end
			local pg = me:FindFirstChildOfClass("PlayerGui")
			if not pg then return end
			for _, hit in ipairs(pg:GetGuiObjectsAtPosition(i.Position.X, i.Position.Y)) do
				local b = if hit:IsA("GuiButton") then hit else hit:FindFirstAncestorWhichIsA("GuiButton")
				if b then
					pedals[i] = pedalNames[b.Name:lower()] or (b:IsA("TextButton") and pedalNames[b.Text:lower()]) or nil
					return
				end
			end
		end)
		on(UIS.InputEnded, function(i) pedals[i] = nil end)
		on(UIS.WindowFocusReleased, function() table.clear(pedals) end)
	end
	local function driftRoot(c)
		local h = c and c:FindFirstChildOfClass("Humanoid")
		local seat = h and h.SeatPart
		return (seat and seat.AssemblyRootPart) or (c and c:FindFirstChild("Root")), h, seat
	end
	local function driftTick(dt)
		local c = me.Character
		local r, hum, seat = driftRoot(c)
		if not (r and r:IsDescendantOf(workspace)) or r.Anchored then if att then att:Destroy(); att = nil end; return end
		-- 157 自查 (真机日志「推进=true 质量=inf」): 这钮在飞机里一直在给整架飞机加幽灵推力 (5×质量, 越飞越快, 转弯率随速度掉),
		--   质量=inf 时力=inf 还会弄坏物理。两道闸: 人形角色身上不推 (漂移游戏的车体是另一个叫 Root 的零件); 质量非有限不推
		if hum and r == hum.RootPart then if att then att:Destroy(); att = nil end; return end
		local m = r.AssemblyMass
		if not (type(m) == "number" and m == m and m > 0 and m < 1e6) then if att then att:Destroy(); att = nil end; return end
		if not att or att.Parent ~= r then
			if att then att:Destroy() end
			att = mk("Attachment", { Name = "SB_DRIFT" }, r)
			vf = mk("VectorForce", { Attachment0 = att, Force = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World, ApplyAtCenterOfMass = true }, att)
		end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		local axis = if seat and seat:IsA("VehicleSeat") then seat.ThrottleFloat else 0
		for _, pedal in pairs(pedals) do if pedal < 0 then axis = -1; break elseif axis >= 0 then axis = 1 end end
		if axis < 0 then
			local v = r.AssemblyLinearVelocity
			local planar = Vector3.new(v.X, 0, v.Z)
			local speed = planar.Magnitude
			vf.Force = if speed > 0 and dt > 0 then -planar.Unit * (m * math.min(math.max(0, S.ddec), speed / dt)) else Vector3.zero
		else
			vf.Force = look * (math.max(0,S.dacc) * axis * m)
		end
	end
	local function driftOff() if att then att:Destroy(); att = nil end end
	feature{ kind = "page", id = "drift", tab = "漂", info = function()
		local c = me.Character
		local r = driftRoot(c)
		if not (r and r:IsDescendantOf(workspace)) then return "加速=" .. tostring(S.dacc) .. " 无车体" end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		return string.format("加速=%s 前向速度=%.1f 质量=%.0f 锚=%s", tostring(S.dacc), r.AssemblyLinearVelocity:Dot(look), nn(r.AssemblyMass), tostring(r.Anchored))
	end }
	feature{ key = "drift", save = "drift", def = false, label = "推进", init = nativePedals, tick = driftTick, off = function() table.clear(pedals); driftOff() end }
	feature{ kind = "num", key = "dacc", def = 5, label = "加速" }
	feature{ kind = "num", key = "ddec", def = 5, label = "减速" }
end
installDrift(C)

