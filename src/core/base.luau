-- Selfblox · 单文件 · 一次 loadstring · 一个面板 · 六页清单
--
-- Copyright (C) 2026 Sumicya
-- SPDX-License-Identifier: GPL-3.0-or-later
-- 本程序是自由软件: 你可以按自由软件基金会发布的 GNU 通用公共许可证第 3 版(或你选择的更高版本)重新分发和/或修改它。
-- 本程序的发布是希望它有用, 但不含任何担保; 甚至不含对适销性或特定用途适用性的默示担保。详见 GNU 通用公共许可证。
-- 你应当随本程序收到一份 GNU 通用公共许可证副本(仓库里的 LICENSE); 如果没有, 见 <https://www.gnu.org/licenses/>。
-- 单文件被单独转走时, 这几行是唯一还跟着走的声明, 别删。
--
-- 用法:  loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/main/selfblox.lua"))()
-- 覆盖:  执行前 _G.SB = { spd = 60, flyspd = 80, only = {"moc", "sibs"} }; 优先级 _G.SB > Selfblox.json > 默认值
-- 卸载:  _G.SB_UNLOAD() (重跑会自动先卸载); 版本: 下面的 VERSION 是唯一来源, 面板标题 / 诊断快照 / 启动打印都读它
-- 核对:  用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务都拿官方 API dump 对过一遍 (tools/apiscan.py)。取不存在的属性本身就会抛错 —— 131 / 132 就是加载期取了 UserInputService.KeyboardInputBegan, 整份脚本没加载。

-- 约定:  一个功能 = 一个顶层函数 + 清单里一行 feature{}; 原生属性优先; 语法基线是 Luau (字符串插值 / 复合赋值 / if 表达式), Lua 5.4 解析不了。
-- 结构:  六页各自包在 (function() ... end)(); 里。Luau 一个函数里同时在作用域内的局部变量最多 200 个, 超了整份脚本编译失败、loadstring 返回 nil (140 就是这么没菜单的);
--        显式安装器后主块约 154 个局部; plane 安装器约 165 个 (含上下文参数), 接近 200 上限。新增 plane 逻辑优先抽成局部 helper/独立职责, 不要继续堆顶层 local; 提交前跑 tools/compilecheck.py (-O0/-O1/-O2 三档都要编得过)。

local VERSION = "26.12.20.3.179" -- 单一版本来源; tools/run_*_test.py 会核对这里和 VERSION 文件一致

if rawget(_G, "SB_UNLOAD") then _G.SB_UNLOAD() end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local RS = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local me = Players.LocalPlayer
local rootOk, rootValue = false, nil
if type(gethui) == "function" then rootOk, rootValue = pcall(gethui) end
local ROOT = (rootOk and typeof(rootValue) == "Instance" and rootValue) or game:GetService("CoreGui") -- gethui 失败/返回无效值时退回 CoreGui

