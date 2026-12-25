-- SPDX-License-Identifier: GPL-3.0-or-later
-- 飞机 dump 自动日志差分自测: 从 src/features/plane.luau 提取 logFmt, 验证
-- 首次全量、结构不变为空、增/改/删、单块上限与控制字符转义。
-- 跑法 (仓库根目录): python3 tools/run_plane_log_test.py [--luau /path/to/luau]
local LOG = [==[
--@@PLANELOG@@
]==]
if not LOG:find("logFmt.diff = function", 1, true) then
	error("这个文件要经 tools/run_plane_log_test.py 合并后再跑 (缺 logFmt 段)")
end

local logFmt = loadstring("return function()\n" .. LOG .. "\nreturn logFmt\nend")()()

local okN, failN = 0, 0
local function check(name, pass, note)
	if pass then okN += 1; print("  ok   " .. name)
	else failN += 1; print("  FAIL " .. name .. (note and ("  [" .. tostring(note) .. "]") or "")) end
end
local function joined(t) return table.concat(t, " | ") end

do
	local a = logFmt.key("[GAME] A.B:TextLabel @12,34 5x6 = \"x\"")
	check("键只取路径:类, 位置变化算同一条", a == "[GAME] A.B:TextLabel", a)
	local b = logFmt.key("[AIM-CAM] viewport=1x2 look=(0,0,1)")
	check("相机行没有位置坐标时整行当键", b == "[AIM-CAM] viewport=1x2 look=(0,0,1)", b)
end

do
	local lines = { "  [GAME] A:TextLabel @1,2 text=\"10\"", "  [GAME] B:Frame @3,4" }
	local d1, cur = logFmt.diff({}, lines, 60)
	check("首次输出全量并加 +", joined(d1) == "+ [GAME] A:TextLabel @1,2 text=\"10\" | + [GAME] B:Frame @3,4", joined(d1))
	local d2 = logFmt.diff(cur, lines, 60)
	check("内容不变返回空", #d2 == 0, joined(d2))
	local d3, cur3 = logFmt.diff(cur, { "  [GAME] A:TextLabel @1,3 text=\"10\"", "  [GAME] B:Frame @3,4" }, 60)
	check("同键位置变化只列 ~ 一行", #d3 == 1 and d3[1]:sub(1, 2) == "~ " and d3[1]:find("A:TextLabel @1,3", 1, true) ~= nil, joined(d3))
	local d4, cur4 = logFmt.diff(cur3, { "  [GAME] A:TextLabel @1,3 text=\"10\"", "  [GAME] B:Frame @3,4", "  [GAME] C:Frame @5,6" }, 60)
	check("新增项只列 +", #d4 == 1 and d4[1] == "+ [GAME] C:Frame @5,6", joined(d4))
	local d5 = logFmt.diff(cur4, { "  [GAME] A:TextLabel @1,3 text=\"10\"", "  [GAME] C:Frame @5,6" }, 60)
	check("删除项只列 - 键", #d5 == 1 and d5[1] == "- [GAME] B:Frame", joined(d5))
end

do
	local lines = {}
	for i = 1, 5 do lines[i] = "  [AIM] P" .. i .. ":Frame @1,1" end
	local d = logFmt.diff({}, lines, 2)
	check("超过上限明写剩余项数", #d == 3 and d[3]:find("还有 3 项变化未列", 1, true) ~= nil, joined(d))
end

do
	local e = logFmt.esc("坏\n名\1")
	check("控制字符转成 \\xNN", e == "坏\\x0a名\\x01", e)
	check("转义后没有裸控制字符", e:find("\n", 1, true) == nil and e:find("\1", 1, true) == nil, e)
end

print(string.format("plane log self-test: %d ok, %d FAIL", okN, failN))
if failN > 0 then print("PLANE_LOG_FAIL") else print("PLANE_LOG_OK") end
