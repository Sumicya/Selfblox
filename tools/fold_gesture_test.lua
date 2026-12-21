-- SPDX-License-Identifier: GPL-3.0-or-later
-- 从 core/runtime.luau 提取真实标题栏手势状态机，验证点击/拖动互斥。
local ENUM = {
 UserInputType = { Touch = "Touch", MouseButton1 = "MouseButton1", MouseMovement = "MouseMovement" },
}
local Enum = ENUM
--@@FOLD_GESTURE@@
local ok, failed = 0, 0
local function check(name, value)
 if value then ok += 1; print("  ok   "..name) else failed += 1; print("  FAIL "..name) end
end
local function vec(x, y) return setmetatable({ X = x, Y = y }, { __sub = function(a,b) return vec(a.X-b.X,a.Y-b.Y) end, __index = function(v,k) if k == "Magnitude" then return math.sqrt(v.X*v.X+v.Y*v.Y) end end }) end
local function input(kind, id, x, y) return { UserInputType = kind, id = id, Position = vec(x or 0, y or 0) } end
local count = 0
local g = newFoldGesture(function() count += 1 end)
local touch = input(Enum.UserInputType.Touch, 1)
local mouse = input(Enum.UserInputType.MouseButton1, 2)
local mouseMove = input(Enum.UserInputType.MouseMovement, 3, 12, 0)
local otherTouch = input(Enum.UserInputType.Touch, 4)
local move = input(Enum.UserInputType.MouseMovement, 3)

print("── 顶栏整条短按折叠")
g.begin(touch)
touch.Position = vec(4, 0)
g.move(touch)
check("阈值内轻微抖动仍算短按", g.finish(touch) == true and count == 1)
check("重复释放不重复触发", g.finish(touch) == false and count == 1)
g.begin(mouse)
check("鼠标短按触发展开", g.finish(mouse) == true and count == 2)

print("── 拖动与点击互斥")
g.begin(touch)
touch.Position = vec(12, 0)
g.move(touch)
check("触屏位移越阈值不折叠", g.finish(touch) == false and count == 2)
g.begin(mouse)
g.move(mouseMove)
check("鼠标拖动位移越阈值不折叠", g.finish(mouse) == false and count == 2)
g.begin(touch)
g.drag()
check("UIDragDetector 拖动事件也取消点击", g.finish(touch) == false and count == 2)
check("拖动后状态已清理", g.finish(touch) == false and count == 2)
g.begin(touch)
check("新一轮短按仍可折叠", g.finish(touch) == true and count == 3)

print("── 输入隔离与失焦")
g.begin(touch)
check("另一根手指释放不结束当前按压", g.finish(otherTouch) == false and count == 3)
check("原输入释放仍触发", g.finish(touch) == true and count == 4)
g.begin(touch)
g.cancel()
check("失焦取消不触发折叠", g.finish(touch) == false and count == 4)
g.begin(move)
check("鼠标移动输入不会开始点击", g.finish(move) == false and count == 4)

print(string.format("fold gesture self-test: %d ok, %d FAIL", ok, failed))
if failed == 0 then print("FOLD_GESTURE_OK") end
