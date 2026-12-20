-- SPDX-License-Identifier: GPL-3.0-or-later
-- 武器事件纯逻辑回归: 由 run_weapon_event_test.py 注入 plane.luau 的真实 helper，不模拟 Roblox。
local WEAPON = [==[
local wTrail, wTrailOf, wCount, wSent, wGot, wPend = {}, {}, 0, 0, 0, {}
local stamp, wDropped = 0, 0
local function clock()
	stamp += 1
	return string.format("T%02d", stamp)
end
local os = { clock = function() return stamp end }
--@@WEAPON_EVENTS@@
return {
	wLine = wLine, verbInfo = verbInfo, shotInfo = shotInfo, wRec = wRec,
	state = function() return { wTrail = wTrail, wTrailOf = wTrailOf, wCount = wCount, wSent = wSent, wGot = wGot, wPend = wPend, wDropped = wDropped } end,
}
]==]
if not WEAPON:find("local function shotInfo", 1, true) or not WEAPON:find("local function wRec", 1, true) then
	error("缺少从 plane.luau 提取的武器事件函数")
end
local W = loadstring(WEAPON)()

local NOK, NFAIL = 0, 0
local function check(name, ok, detail)
	if ok then NOK += 1; print("  ok   " .. name)
	else NFAIL += 1; print("  FAIL " .. name .. (detail ~= nil and (" → " .. tostring(detail)) or "")) end
end

print("── A 动词分类: 只计明确开火动词")
do
	local raw, key, shot = W.shotInfo("rockets")
	check("字符串 rockets", raw == "rockets" and key == "rockets" and shot == true, raw .. "/" .. key)
	raw, key, shot = W.shotInfo("bomb")
	check("炸弹 bomb", key == "bomb" and shot == true)
	raw, key, shot = W.shotInfo("launch")
	check("导弹 launch", key == "launch" and shot == true)
	raw, key, shot = W.shotInfo("rocketHits")
	check("命中回报不算发射", key == "rockethits" and shot == false)
	raw, key, shot = W.shotInfo("shieldOff")
	check("护盾状态不算发射", key == "shieldoff" and shot == false)
	raw, key, shot = W.shotInfo("unknownVerb")
	check("未知事件保留但不冒充发射", key == "unknownverb" and shot == false)
	local enum = setmetatable({}, { __tostring = function() return "Enum.WeaponType.rockets" end })
	raw, key, shot = W.shotInfo(enum)
	check("枚举显示名归一化", raw == "Enum.WeaponType.rockets" and key == "rockets" and shot == true, raw .. "/" .. key)
end

print("── B 往来记录: 重复事件逐条保留")
do
	W.wRec("收", "trigger", "5186730807 true")
	wRec("收", "trigger", "5186730807 true")
	local state = W.state()
	local key = W.wLine("收", "trigger", "5186730807 true")
	local summary = state.wTrailOf[key]
	check("B1 重复事件两次入队且时间戳不同", #state.wPend == 2 and state.wPend[1] ~= state.wPend[2] and state.wPend[1]:sub(1, 3) == "T01" and state.wPend[2]:sub(1, 3) == "T02")
	check("B2 dump 摘要仍聚合次数", summary ~= nil and summary.n == 2 and state.wCount == 1 and state.wGot == 2)
	W.wRec("发", "rockets", "1 1 4:1")
	state = W.state()
	check("B3 收发计数和事件顺序", state.wSent == 1 and state.wGot == 2 and #state.wPend == 3 and state.wPend[3]:find("发 rockets", 1, true) ~= nil)
end

print(string.format("weapon event self-test: %d ok, %d FAIL", NOK, NFAIL))
if NFAIL == 0 then print("WEAPON_EVENT_OK") end
