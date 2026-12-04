-- Selfblox · 单文件 · 一次 loadstring · 一个面板 · 九页清单
--
-- Copyright (C) 2026 Sumicya
-- SPDX-License-Identifier: GPL-3.0-or-later
-- 修改记录: 2026-12-02 Wing It 全录补全起飞后自动重扫、buffer 解码、完整 Design JSON 与 GC 增量去重 (GPL-3 §5)
-- 修改记录: 2026-12-03 删掉没人用的 custom 控件种类、合并重复的自家界面判定、启动时清掉配置里的死键、拉取地址改指本分支 (GPL-3 §5)
-- 本程序是自由软件: 你可以按自由软件基金会发布的 GNU 通用公共许可证第 3 版(或你选择的更高版本)重新分发和/或修改它。
-- 本程序的发布是希望它有用, 但不含任何担保; 甚至不含对适销性或特定用途适用性的默示担保。详见 GNU 通用公共许可证。
-- 你应当随本程序收到一份 GNU 通用公共许可证副本(仓库里的 LICENSE); 如果没有, 见 <https://www.gnu.org/licenses/>。
-- 单文件被单独转走时, 这几行是唯一还跟着走的声明, 别删。
-- 版本: 下面的 VERSION 是唯一来源(五段 yy.m.d.当日序号.总序号, 序号按实际交付手动计数); 面板标题 / 诊断快照 / 启动打印都读它
-- 用法:  loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/arena/af7b2e01-selfblox/selfblox.lua"))()
-- 覆盖:  执行前 _G.SB = { spd = 60, flyspd = 80, only = {"moc", "sibs"} }
-- 优先级: _G.SB > Selfblox.json(面板里改过的值) > 默认值
-- 卸载:  _G.SB_UNLOAD()   重跑会自动先卸载
-- 检查:  提交前用官方 Luau 在 /tmp 里编一遍查语法 (编译器与假引擎替身都不入库); 真机行为以实测为准
--
-- 设计约定:
--   表驱动 —— 一个功能 = 一个顶层函数 + 清单里一行 feature{}; 建页 / 存盘 / 每帧连接 / 卸载 / 诊断都从清单生成,
--            核心不为新功能改一个字 (见下面「注册表」)。加功能三步: 写函数 → 在对应页的块里追加一行 → 上真机验
--   原生优先 —— 刹车 / 灯 / 秒互动 / ESP 走引擎原生属性, 拖拽走 UIDragDetector, 不自己造轮子
--   面向 Delta 最新版 —— hookmetamethod / newcclosure / UIDragDetector 当它一定有;
--            gethui / isfile / writefile 缺失时退回 CoreGui 并跳过存盘, 面板照样起得来
--   语法基线就是 Luau(运行环境就是它): 26.10.5.28 起用了字符串插值(`{}`)、复合赋值(+= 等)与 if 表达式(if c then a else b),
--            Lua 5.4 / fengari 都解析不了; 语法检查用官方 Luau 在 /tmp 里临时编, 不入库

local VERSION = "26.12.4.4.131" -- 单一版本来源: 五段 yy.m.d.当日序号.总序号 (日期按 UTC+8); 标签是 v<VERSION>, 打标签要先获主人授权

if rawget(_G, "SB_UNLOAD") then _G.SB_UNLOAD() end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local RS = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local me = Players.LocalPlayer
local ROOT = (pcall(gethui) and gethui()) or game:GetService("CoreGui") -- gethui 没有/报错都得能起面板, 退回 CoreGui

-- ───────── 配置: _G.SB 覆盖 > JSON > 默认 ─────────
local O = type(rawget(_G, "SB")) == "table" and _G.SB or {}
local FILE, saved = "Selfblox.json", {}
if isfile and isfile(FILE) then local okf, d = pcall(Http.JSONDecode, Http, readfile(FILE)); if okf and type(d) == "table" then saved = d end end -- 配置文件坏了不能连面板一起死
local KNOWN = {} -- 本版认得的配置键: opt 读过或 save 写过的, 启动末尾拿它清掉旧版本留在 Selfblox.json 里的死键
local function opt(k, d) KNOWN[k] = true; local v = O[k]; if v == nil then v = saved[k] end; if v == nil then v = d end; return v end
local function save(k, v)
	KNOWN[k] = true
	saved[k] = v
	if writefile then -- 存盘炸了不能连累调用它的那个功能 (改一个数值就整个面板报错)
		local okw, errw = pcall(function() writefile(FILE, Http:JSONEncode(saved)) end)
		if not okw then warn(`[Selfblox] 配置保存失败: {tostring(errw)}`) end
	end
end
local CLOCK12 = opt("clock", "12") ~= "24" -- 12 小时制默认; _G.SB = { clock = "24" } 切 24
local function clock(sec) return os.date(((if CLOCK12 then "%I" else "%H")) .. ((if sec then ":%M:%S" else ":%M"))) end

-- ───────── 公共 ─────────
local LOGFILE, PREVLOG, DUMPFILE = "Selfblox_log.txt", "Selfblox_log.prev.txt", "selfblox_dump.txt"
local alive, conns, DUMP = true, {}, {}
local ownTbl = setmetatable({ [O] = true, [saved] = true, [DUMP] = true, [KNOWN] = true }, { __mode = "k" }) -- 自家表登记: 避免 gun getgc 扫到 Selfblox 自己的配置/状态表
local function dumpKeys() local ks = {}; for k in pairs(DUMP) do ks[#ks + 1] = k end; table.sort(ks); return ks end
local function on(sig, fn) local c = sig:Connect(fn); conns[#conns + 1] = c; return c end
local function mk(cls, props, parent) local i = Instance.new(cls); for k, v in pairs(props) do i[k] = v end; i.Parent = parent; return i end
local function tap(i) return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 end
local function hum() local c = me.Character; return c and c:FindFirstChildOfClass("Humanoid") end
local function mine(d) local c = me.Character; return c ~= nil and (d == c or d:IsDescendantOf(c)) end -- 零件是不是我人物的: 重生那几秒 Character 是 nil, 直接 IsDescendantOf(nil) 在真引擎里会抛错
local function isChar(p) local m = p and p:FindFirstAncestorOfClass("Model"); return m ~= nil and m:FindFirstChildOfClass("Humanoid") ~= nil end
local function root() local c = me.Character; return c and (c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Root")) end
local function flat(v) v = Vector3.new(v.X, 0, v.Z); if v.Magnitude > 1e-3 then return v.Unit end; return nil end
local function reclipAll(col) for d in pairs(col) do if d.Parent then d.CanCollide = true end end; table.clear(col) end -- 穿墙还原: moc/sibs 原来各写了一份一模一样的
local function nn(v) return tonumber(v) or 0 end -- 诊断/日志里的引擎数字: 拿不到就 0, 不能因为一个属性缺失把整份 dump 弄炸
local function hint(name, list) name = name:lower(); for _, h in ipairs(list) do if name:find(h, 1, true) then return h end end; return nil end
local function idx(t, k) return t[k] end
local function fmt(v, depth, lim)
	local t = typeof(v)
	if t == "Instance" then return v:GetFullName()
	elseif t == "Vector3" then return string.format("(%.1f,%.1f,%.1f)", v.X, v.Y, v.Z)
	elseif t == "Vector2" then return string.format("(%.1f,%.1f)", v.X, v.Y)
	elseif t == "CFrame" then return fmt(v.Position)
	elseif t == "buffer" and buffer and buffer.len then
		local n = buffer.len(v)
		local b = {}
		for i = 0, math.min(n, 48) - 1 do b[i + 1] = string.format("%02x", buffer.readu8(v, i)) end
		return `buf[{n}]:{table.concat(b)}{(if n > 48 then "…" else "")}`
	elseif t == "string" then return '"' .. v:sub(1, lim or 120) .. '"'
	elseif t == "table" then
		if (depth or 0) >= 3 then return "{…}" end
		local o, maxK = {}, if (lim or 120) > 120 then 32 else 16
		for k, x in next, v do o[#o + 1] = `{tostring(k)}={fmt(x, (depth or 0) + 1, lim)}`; if #o >= maxK then break end end
		return "{" .. table.concat(o, ",") .. "}"
	end
	return tostring(v)
end

-- ───────── 共享 __namecall 钩子: 各模块登记 handler, 最后一个撤掉时才还原, 避免多模块互相覆盖 ─────────
local ncHandlers, ncRaw = {}, nil
local function ncDispatch(self, m, ...)
	for id, h in pairs(ncHandlers) do
		if h.methods[m] then
			local ok, rep = pcall(h.fn, self, m, ...)
			if ok and rep ~= nil then return table.unpack(rep, 1, rep.n) end
			if not ok and not h.warned then h.warned = true; warn(`[Selfblox] namecall handler {id}: {tostring(rep)}`) end
		end
	end
	local ok, f = pcall(idx, self, m) -- 直接取方法原函数调用, 不依赖执行器对 namecall 寄存器的保持
	if ok and type(f) == "function" then return f(self, ...) end
	return ncRaw(self, ...)
end
local function ncAdd(id, methods, fn)
	ncHandlers[id] = { methods = methods, fn = fn }
	if not ncRaw then
		if not (hookmetamethod and getnamecallmethod) then ncHandlers[id] = nil; return false end
		local wrap = newcclosure or function(f) return f end
		ncRaw = hookmetamethod(game, "__namecall", wrap(function(self, ...)
			return ncDispatch(self, getnamecallmethod(), ...)
		end))
	end
	return true
end
local function ncDel(id)
	ncHandlers[id] = nil
	if ncRaw and next(ncHandlers) == nil then
		hookmetamethod(game, "__namecall", ncRaw)
		ncRaw = nil
	end
end

-- ───────── UI: 一个 ScreenGui, 标题条(原生 UIDragDetector 拖) + 页签 + 每模块一页 ─────────
local FONT, WHITE = Enum.Font.GothamBold, Color3.new(1, 1, 1)
local BG, ON, OFF = Color3.fromRGB(20, 22, 28), Color3.fromRGB(38, 125, 85), Color3.fromRGB(48, 50, 60)
local LIT, CLEAR = Color3.fromRGB(150, 235, 170), 0.9 -- CLEAR = 面板底色透明度
local function lit(b, on) b.BackgroundColor3 = on and ON or OFF; b.TextColor3 = on and LIT or WHITE end -- 开着/按着/当前页: 底色只剩 10%, 看不出颜色了, 状态靠字色
local PW, ROW = 184, 26 -- 面板宽 200 → 184: 半行按钮 100 → 92, 一行两个左右更靠近。名字避开下面的控件表 W (自查发现的撞名: 174 行以后 W 是表不是数, 谁在后面拿它当宽度用就静默出错)
local FOLDW = 18 -- 折叠钮占宽 (原 26)。标题栏现在只放五段版本: 15 字符 × 最保守 7px @12 号 = 105, 折叠钮两侧各让 18 共 36, 合计 141 < 面板 184, 余 43px。原先带 "Selfblox " 前缀时 24 字符要 186px, 总序号一上三位数就撑爆 —— 面板宽度是主人定的 184, 所以动的是标题
local gui = mk("ScreenGui", { Name = "Selfblox", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 99999 }, ROOT)
local FX = mk("Folder", { Name = "Selfblox_FX" }, ROOT) -- Highlight / BillboardGui 放这里, 卸载一起删
local function ownGui(g) local p = g; while p do if p == gui or p == FX then return true end; p = p.Parent end; return false end -- 自家界面物件: moc 的界面探针和 grab 的按钮清单共用 (原来两处各写了一份)

local BASE = { BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = 12, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center }
local ORD = 0
local function ord() ORD = ORD + 1; return ORD end -- UIListLayout 按创建顺序排
local function ui(cls, parent, w, props) -- w=nil 整行, w=0.5 半行
	local i = Instance.new(cls)
	for k, v in pairs(BASE) do i[k] = v end
	i.Size, i.LayoutOrder = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), ord()
	for k, v in pairs(props or {}) do i[k] = v end
	i.Parent = parent
	return i
end
local function row(parent, h)
	local f = mk("Frame", { Size = UDim2.new(1, 0, 0, h or ROW), BackgroundTransparency = 1, LayoutOrder = ord() }, parent)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 0) }, f)
	return f
end
-- 帮助行要能自己长高: 184px 宽里放不下的会换行, 而 ui() 给的是固定 26px 高, 第二行等于写了看不见
-- (自查量出来两条帮助文字估 195px / 191px, 都超 184)。AutomaticSize.Y 让高度跟着换行走, 不用逐条数字数。
local function text(parent, s, w) return ui("TextLabel", parent, w, { Text = s, BackgroundTransparency = 1, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y }) end
local function btn(parent, s, fn, w)
	local b = ui("TextButton", parent, w, { Text = s })
	on(b.Activated, function() fn(b) end)
	return b
end
local function toggle(parent, s, init, fn, w) -- 返回 set(v): 代码里也能翻状态
	local b, st = ui("TextButton", parent, w), nil
	local function set(v, quiet) st = v; b.Text = s .. ((if v then " 开" else " 关")); lit(b, v); if not quiet then fn(v) end end
	set(init, true)
	on(b.Activated, function() set(not st) end)
	return set
end
local heldReleases = {} -- 还按着的按住钮; 卸载时逐个松开
local function hold(parent, s, fn, w) -- 按住 fn(true) 松开 fn(false)
	-- 按钮自己的 InputEnded 只在指针还在按钮上时才来: 滑出去松手 / 按住途中卸载, fn(false) 永远不会到 = 功能卡在"按着"
	local b, held, input = ui("TextButton", parent, w, { Text = s, AutoButtonColor = false }), false, nil
	local function release(i)
		if held and (i == nil or i == input) then -- 只释放按下它的那根手指, 多指触屏不互相串
			held, input = false, nil
			if b.Parent then lit(b, false) end
			pcall(fn, false)
		end
	end
	heldReleases[#heldReleases + 1] = function() release(nil) end
	on(b.InputBegan, function(i) if tap(i) and not held then held, input = true, i; lit(b, true); pcall(fn, true) end end)
	on(b.InputEnded, release)
	on(UIS.InputEnded, release) -- 全局兜底: 指针在哪儿松手都算
	on(UIS.WindowFocusReleased, function() release(nil) end)
end
local function num(parent, s, S, k, w, savek) -- 直接绑 S[k], 改完自动存盘; savek 缺省 = k
	local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, parent) -- 一行分两半: 左半标签, 右半输入框, 文字各在自己那半格里居中 (原来标签靠左 + 前面垫个空格, 和居中的按钮/输入框对不齐)
	if s then ui("TextLabel", f, nil, { Text = s, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) }) end
	local tb = mk("TextBox", { Size = UDim2.fromScale((if s then 0.5 else 1), 1), Position = UDim2.fromScale((if s then 0.5 else 0), 0), BackgroundTransparency = 1, Font = FONT, TextSize = 12, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[k]), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
	on(tb.FocusLost, function() local v = tonumber(tb.Text); if v and v == v and v ~= math.huge and v ~= -math.huge then S[k] = v; save(savek or k, v) end; tb.Text = tostring(S[k]) end) -- nan/inf 存进配置会让 JSONEncode 抛错, 之后每次改设置都失败
end

local cam0 = workspace.CurrentCamera
local vp = (cam0 and cam0.ViewportSize) or Vector2.new(800, 600) -- 相机还没就绪时读 ViewportSize 直接抛错, 面板一个都建不出来
local pos = opt("pos", { vp.X / 2 - PW / 2, vp.Y * 0.3 })
local title = mk("TextLabel", { Name = "SB_Title", Size = UDim2.fromOffset(PW, ROW), Position = UDim2.fromOffset(math.clamp(pos[1], 0, math.max(vp.X - PW, 0)), math.clamp(pos[2], 0, math.max(vp.Y - ROW, 0))), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = 12, TextColor3 = WHITE, Text = VERSION }, gui) -- 13 → 12: 跟面板里其它文字同号。原来写的是 `Selfblox {VERSION}`, 总序号进到三位数后
-- 24 字符 × 最保守 7px = 168 + 折叠钮 18 = 186 > 面板 184, 撑爆了。名字在这一栏是多余的(面板只有这一个,
-- 启动打印、日志头、诊断包里都带 [Selfblox] <版本>), 去掉它换来 61px 余量, 面板宽度一个字没动
local body = mk("Frame", { Name = "SB_Body", Size = UDim2.new(0, PW, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Position = title.Position + UDim2.fromOffset(0, ROW), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, gui)
mk("UIListLayout", { Padding = UDim.new(0, 0) }, body)
on(title:GetPropertyChangedSignal("Position"), function() body.Position = title.Position + UDim2.fromOffset(0, ROW) end)
local fitActivePage -- 页面/视口变动时, 按当前页真实高度把整块面板留在屏内
if cam0 then -- vp 只在上面读一次. 转屏、顶栏收放、窗口改大小都会改 ViewportSize, 不重夹就可能整块留在屏外,
	-- 而唯一能把它拖回来的热区就在标题自己身上 —— 出不去, 只能重进游戏. 重夹后 Position 的监听会把 body 一起带过去
	local function reclamp()
		local v = cam0.ViewportSize
		if v.X <= 0 or v.Y <= 0 then return end -- 相机交接时会瞬时读到 0, 那一下别把面板夹到左上角钉死
		local p = title.Position
		title.Position = UDim2.fromOffset(math.clamp(p.X.Offset, 0, math.max(v.X - PW, 0)), math.clamp(p.Y.Offset, 0, math.max(v.Y - ROW, 0)))
		if fitActivePage then fitActivePage() end
	end
	on(cam0:GetPropertyChangedSignal("ViewportSize"), reclamp)
end
local fold = mk("TextButton", { Size = UDim2.fromOffset(FOLDW, ROW), Position = UDim2.new(1, -FOLDW, 0, 0), BackgroundTransparency = 1, Font = FONT, TextSize = 16, TextColor3 = WHITE, Text = "–" }, title)
local foldHooks = {} -- 想知道"面板是折着还是开着"的模块挂这里
local function setFold(v) body.Visible = v; fold.Text = (if v then "–" else "+"); for _, f in ipairs(foldHooks) do f(v) end end
local drag = mk("UIDragDetector", { BoundingUI = gui }, title)
local flipT, down = -math.huge, nil
local function flip() -- 一次点按可能同时走下面三条路(拖拽器 / +按钮 / 标签自己的输入), 0.2 秒内只认第一条, 不然翻两次等于没翻. ponytail: 0.2 秒内连点两下会被当成一下
	if os.clock() - flipT > 0.2 then flipT = os.clock(); setFold(not body.Visible) end
end
on(drag.DragStart, function(p) down = p end) -- 事件名: 官方文档里 UIDragDetector 只有 DragStart / DragContinue / DragEnd, 没有 DragBegin (写错 = 真引擎直接抛错, 脚本死在这一行, 后面一个页签都没建)
on(drag.DragEnd, function(p) -- 抬手: 挪动 <8px = 点击 = 折叠, 否则是拖动 = 存位置. 手指必然会抖, 所以不能拿"有没有收到 DragContinue"来判
	if down and (p - down).Magnitude < 8 then flip() else
		if fitActivePage then fitActivePage() end
		save("pos", { title.Position.X.Offset, title.Position.Y.Offset })
	end
	down = nil
end)
on(fold.Activated, flip)
local pressPos -- 备用: 万一拖拽器不为纯点按发事件, 标签自己的输入也认"没挪动=点击"
on(title.InputBegan, function(i) if tap(i) then pressPos = title.AbsolutePosition end end)
on(title.InputEnded, function(i)
	if pressPos and tap(i) then
		local p = title.AbsolutePosition
		if math.abs(p.X - pressPos.X) + math.abs(p.Y - pressPos.Y) < 8 then flip() end
	end
	pressPos = nil
end)
local tabs = row(body)

local toastL = mk("TextLabel", { Name = "SB_Toast", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = BG, BackgroundTransparency = 0.2, BorderSizePixel = 0, Font = FONT, TextSize = 13, TextColor3 = WHITE, Visible = false }, gui)
mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, toastL)
local toastN = 0
local function toast(s) -- 卸载后 / 面板已销毁: 直接丢弃, 不往死标签上写字
	if not alive or not toastL.Parent then return end
	toastN = toastN + 1; local n = toastN
	local inset = GuiService:GetGuiInset()
	toastL.Position = UDim2.new(0.5, 0, 0, inset.Y + 8) -- ScreenGui 忽略安全区, 提示手动避开 Roblox 顶栏
	toastL.Text, toastL.Visible = s, true
	task.delay(2, function() if alive and toastN == n and toastL.Parent then toastL.Visible = false end end)
end
local dumpNow -- 启动完再赋值; 模块里的按钮闭包先引用这个局部变量

-- ═════════ 注册表 (表驱动): 一个功能 = 一个顶层函数 + 这里追加一行 feature{...} ═════════
-- 建页 / 存盘 / 每帧连接 / 卸载 / 诊断全从这张表生成, 核心不为新功能改一个字. 清单顺序 = 页内控件顺序.
-- 行字段 (按 kind 取用): id 页名 · kind 控件种类 (KIND 表, 缺省 toggle) · key 状态键 · label 文字 · w 宽 (缺省半行) · h 行高
--   save 存盘键 · def 默认值 · num={键, 默认} 紧跟的数字框 · set(v) 变了调 · tick(dt) 开着每帧调 (sig="render" 走 PreRender) · off() 关掉/卸载调
--   init(page) 建好后调一次 (接事件) · fn 按钮回调 · dump 诊断提供者 · info() 页状态追加
local F, S, W, FEATURES, ACTIVE = {}, {}, {}, {}, {} -- F 开关 / S 数值 / W 控件 (开关存 set(v) 句柄, 文字行存 TextLabel) / 清单 / 装上的页
ownTbl[F], ownTbl[S], ownTbl[W], ownTbl[FEATURES], ownTbl[ACTIVE], ownTbl[ncHandlers] = true, true, true, true, true, true
local pageInfos -- 启动完再赋值 (日志模块先引用)
local function say(key, s) local w = W[key]; if w then w.Text = s end end
local function feature(e)
	local k = e.kind or "toggle"
	if k == "toggle" or k == "cycle" then
		local v = e.def
		if e.save then v = opt(e.save, e.def) end
		if v == nil then if k == "toggle" then v = false else v = e.cycle[1] end end
		F[e.key] = v
	elseif k == "num" or k == "str" then S[e.key] = opt(e.key, e.def) end -- str 是文本框 (num 只收数字)
	local n = e.num
	e.num = nil
	FEATURES[#FEATURES + 1] = e
	if n then feature({ kind = "num", key = n[1], def = n[2], label = n.label }) end
end
local KIND = {
	toggle = function(e, p, w)
		W[e.key] = toggle(p, e.label, F[e.key], function(v)
			F[e.key] = v
			if e.set and e.set(v) == false then
				F[e.key] = false
				if W[e.key] then W[e.key](false, true) end
				return
			end
			if e.save then save(e.save, v) end
			if not v and e.off then e.off() end
		end, w)
	end,
	hold = function(e, p, w) hold(p, e.label, function(v) if e.key then F[e.key] = v end; if e.set then e.set(v) end end, w) end,
	btn = function(e, p, w) btn(p, e.label, e.fn, w) end,
	cycle = function(e, p, w) -- 一个按钮循环 e.cycle 里的值; e.text 是 值→文字 的表或函数; e.lit = 不在第一个值时亮
		local list = e.cycle
		local function txt(v) if type(e.text) == "function" then return e.text(v) end; return e.text[v] end
		btn(p, txt(F[e.key]), function(b)
			local v = list[(table.find(list, F[e.key]) or 0) % #list + 1]
			F[e.key] = v
			if e.save then save(e.save, v) end
			if e.set then e.set(v) end
			b.Text = txt(v)
			if e.lit then lit(b, v ~= list[1]) end
		end, w)
	end,
	num = function(e, p, w) num(p, e.label, S, e.key, w, e.key) end,
	str = function(e, p, w) -- 文本输入框 (num 只收数字): 存进 S[k], 空串就是没填, 不做数字校验
		local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, p)
		ui("TextLabel", f, nil, { Text = e.label, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) })
		local tb = mk("TextBox", { Size = UDim2.fromScale(0.5, 1), Position = UDim2.fromScale(0.5, 0), BackgroundTransparency = 1, Font = FONT, TextSize = 12, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[e.key] or ""), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
		on(tb.FocusLost, function() S[e.key] = tb.Text; save(e.key, tb.Text) end) -- 文本不做数字校验, 空串照存
		W[e.key] = tb
	end,
	text = function(e, p, w) W[e.key] = text(p, e.label, w) end,
	tick = function() end, dump = function() end, -- 没有控件的行: 只挂每帧 / 诊断
}
local NOUI = { tick = true, dump = true }

do -- ═════════ 动: 角色 (速度 / 飞行 / 高跳 / 旋转 / 无限跳 / 穿墙 / 夜视 / 秒互动) ═════════
	local STICK_DEAD = 0.05 -- 摇杆死区: 滤掉触屏松手尾抖, 又保住轻推灵敏度
	local moving, nvT, stopT, lastMd = false, 0, 0, Vector3.zero
	local pushN, tickN = 0, 0 -- 诊断: cframe 真推了几帧 / doSpeed 跑了几帧
	local lastPos, gateOpen, gateSpd, netSpd = nil, false, 0, 0 -- cframe 门: 上一帧推完位置 / 门开没开 / 游戏自己这一步 / 加完的净速度
	local touches, lastTouchT, lastKeyT, relT, pinNow, pinMd = {}, 0, 0, 0, false, 0 -- 屏幕上的手指: InputObject → 按下的位置 / 最近一次触摸 / 最近一次键鼠或手柄输入 (谁更近就按谁的规矩) / 手指离开摇杆区的时刻 / 这一帧在不在钉住 / 被钉住时游戏还想走多快 (信息行用)
	local PIN_MAX = 1.5 -- 手指离开后最多钉住这么久: 游戏输入要是卡死, 不能把人一直冻住
	local ctrlAlive, mdLive, lastHum = false, false, nil -- 确认输入源是否会归零, 用来判能否直接信摇杆而不等物理惯性
	local att, flyLV, flyAO, spinAV, cc, nvSaved
	local base = setmetatable({}, { __mode = "k" }) -- humanoid -> 原始 WalkSpeed/JumpPower/JumpHeight
	local col = setmetatable({}, { __mode = "k" }) -- 穿墙前 CanCollide=true 的部件
	local prompts = setmetatable({}, { __mode = "k" }) -- prompt -> 原始属性
	local function charBody() -- 角色在场才干活: 返回 character, humanoid, root (避免与外层 UI frame `body` 同名遮蔽)
		local c, h, r = me.Character, hum(), root()
		if c and h and r and r:IsDescendantOf(workspace) then return c, h, r end
		return nil, nil, nil
	end

	local function baseOf(h) local b = base[h]; if not b then b = { h.WalkSpeed, h.JumpPower, h.JumpHeight }; base[h] = b end; return b end
	-- 分开还原: 原来一个 restore() 三样一起写回, 关「高跳」会把速度也重置掉, 关「速度」会把跳跃也重置掉
	local function restoreSpeed() local h = hum(); local b = h and base[h]; if b then h.WalkSpeed = b[1] end end
	local function restoreJump() local h = hum(); local b = h and base[h]; if b then h.JumpPower, h.JumpHeight = b[2], b[3] end end
	local function attach(r) -- 飞行/旋转的约束都挂在这一个 Attachment 下, 删它就全删
		if not att or att.Parent ~= r then if att then att:Destroy() end; att = mk("Attachment", { Name = "SB_MOC" }, r); flyLV, flyAO, spinAV = nil, nil, nil end
		return att
	end
	local function stopFly() if flyLV then flyLV:Destroy(); flyAO:Destroy(); flyLV, flyAO = nil, nil end; local h = hum(); if h then h.PlatformStand = false end end
	local function doFly(r, h)
		local a = attach(r)
		if not flyLV then
			flyLV = mk("LinearVelocity", { Attachment0 = a, MaxForce = math.huge, VectorVelocity = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World }, a)
			flyAO = mk("AlignOrientation", { Attachment0 = a, Mode = Enum.OrientationAlignmentMode.OneAttachment, MaxTorque = math.huge, Responsiveness = 200 }, a)
			h.PlatformStand = true
		end
		local cam, md = workspace.CurrentCamera.CFrame, h.MoveDirection
		local look = flat(cam.LookVector) or Vector3.zAxis
		-- 水平跟摇杆, 前后分量带上相机俯仰, 上升/下降按钮叠加
		flyLV.VectorVelocity = md * S.flyspd + Vector3.yAxis * (S.flyspd * (cam.LookVector.Y * md:Dot(look) + ((if F.up then 1 else 0)) - ((if F.down then 1 else 0))))
		flyAO.CFrame = CFrame.lookAt(Vector3.zero, look)
	end
	local ctrl, ctrlT, stickFrom, stickRaw = nil, -1e9, false, Vector3.zero
	local ctrlWhy = "还没探过" -- 探不到控制模块时记下"为什么", 打进日志; 只报「模块=无」等于没报
	local ctrlPath = "" -- 认出来的是哪一路 (GetControls 直调 / GetModule 再一层), 打进日志
	-- 摇杆方向。两份真机日志把「哪个源能判松手」这个问题问到底了, 答案是: 这个游戏里两个都不能。
	--   26.10.15.5.63(287 条): Humanoid.MoveDirection 模长全是 1.00, 其中 #172–#286 连续 115 条(23.0 秒)
	--     人不动而摇杆满偏 ⟹ 它永不归零, 拿它当"有输入"就是永久推。
	--   26.10.15.6.89(162 条): ControlModule:GetMoveVector() 全是 0, 而同期人一直在动(相邻样本水平中位
	--     14.1 格/秒), 推=0/跑=489 ⟹ 它恒为零, 拿它当唯一源等于把功能整个关掉。
	-- 所以这里只管方向, 谁有输入用谁(模块活着的普通游戏两个源一起归零, 不会误判)。
	-- 判"松手"有两路: 屏幕上的手指 (stickHeld —— 摇杆那半边没有手指就是松手, 不再等游戏归零), 和游戏自己的位移门
	-- (doSpeed 里的 d —— 不依赖输入源、游戏怎么改控制都还成立的信号, 只留给读不到手指的场合)。
	local function stick()
		if not ctrl and os.clock() - ctrlT > 1 then -- 控制模块可能还没起来, 每秒重试; require 不能每帧调
			ctrlT = os.clock()
			local ps = me:FindFirstChildOfClass("PlayerScripts")
			local pm = ps and ps:FindFirstChild("PlayerModule")
			-- 真机两份日志 (26.10.14.5.58 的 367 条 + 26.10.15.3.61 的 140 条) 全是「模块=无」,
			-- 但"没找到"分不清是 PlayerScripts 整个不在, 还是它在、里头换了名字 —— 两种的修法完全不同。
			-- 所以把底下实际有什么打出来, 让下一份日志自己给答案, 不再猜第七次。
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
				-- 26.10.15.5.63 真机日志给出了确切错误串: "…:278: attempt to call missing method 'GetModule' of tab"。
				-- 那个 :278 就是本文件这一行 —— 执行器把 chunk 名换成了乱码, 行号没换。也就是说 require 成功了、
				-- 拿回来一张表, 是这张表上没有 GetModule。对照官方 PlayerModule 源码, require 出来的表公开方法只有
				-- GetCameras / GetControls / GetClickToMoveController, 压根没有 GetModule: 上一版凭空多插了一层,
				-- 于是六版以来每次都在这儿抛错, 每次都退回会冻的 Humanoid.MoveDirection —— 「停不下来」的真正来源。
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
					return Vector3.zero -- 已确认 GetMoveVector 在本游戏有效时, 归零即松手, 不回退吃 MoveDirection 的惯性拖尾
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
	-- 主人说这游戏有自己的跳跃和趴下滑竿(右边上下), 控制不走 Roblox 那套 ⟹ 真值不在 Humanoid 上;
	-- 而两份真机日志已经把两个官方源都排除了(见上面 stick() 的注释), 所以要认的是游戏自己的控件。
	-- 叫什么名字还不知道, 所以先扫不问: 每秒一次, 认「Position 变过」的子物件当滑块, 顺带把右半屏 Active
	-- 方块的父名/坐标/尺寸/子物件数报出来。
	-- 26.10.15.6.89(162 条)的实测: 「没认出滑块」, 右半屏 6 个 Unlocked/ImageIcon, 父名/类名/尺寸/子物件数
	-- 6 个全一样, 只有坐标能分 —— #0–#139 排成一行 y=109 60x60 (x 329/421/514/606/698/791, 间距 ~92),
	-- #140 起同一排变成 y=183 63x63 (x 1121…1611, 间距 98), Active 方块 54 → 64。是横排的一排图标, 还没认出来。
	local uiFound, uiSeen, uiInv, uiInvN, uiSent, uiSig, uiDone, uiT = {}, {}, "", 0, nil, "", false, -1e9
	local uiFull = {} -- 没截断的那份: 日志行有字节护栏, 诊断打包里没有, 全清单在打包里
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
		-- 先清掉已经不存在的: 游戏切场景/换 UI 会销毁重建控件, 死物件留着不光报假数据,
		-- 在真引擎上读它的 AbsoluteSize 还会抛。pairs 遍历中把已有键置 nil 是 Lua 明确允许的。
		for c, b in pairs(uiFound) do if not c.Parent or not b.Parent then uiFound[c] = nil end end
		for _ in pairs(uiFound) do nFound += 1 end
		-- 全清单: 一个筛选条件都不留。以前按 尺寸 / 屏幕区 / Active 层层筛, 还只留 6 个名额,
		-- 三份真机日志报出来的就全是顶部菜单条 —— 被筛掉的正好是要找的那个。现在树里每个不是自家的
		-- GuiObject 都列: 父名/名字/类名/位置/尺寸/可见/Active/子物件数, 排序保证日志可复现。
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
		local sigParts = {}
		for i, s in ipairs(inv) do sigParts[i] = s:match("^[^@]+") or s end
		uiSig = `{#inv}:{nFound}:` .. table.concat(sigParts, ";")
		-- 16KB 是护栏不是筛选: 日志超 S.logmax 就整个重写, 上千物件的清单会把速度样本全冲掉。砍了几个明写出来。
		local parts, used, cut = {}, 0, 0
		for i, s in ipairs(inv) do
			if used + #s > 16384 then cut = #inv - i + 1; break end
			parts[#parts + 1] = s
			used += #s + 1
		end
		uiInvN = #inv
		uiFull = inv
		uiInv = table.concat(parts, " ") .. (cut > 0 and `…还有 {cut} 个没列(超16KB, 全清单在「诊断打包」里)` or "")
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
	-- 松手即停: 摇杆方向来自游戏 (GetMoveVector / MoveDirection), 它们什么时候归零由游戏说了算 —— 摇杆回中有动画、输入卡一帧,
	-- 脚本就多推一段。这里另开一路直接数屏幕上的手指: 摇杆那半边 (屏幕下方 70%) 没有手指 = 松手, 不管游戏说什么。
	-- 只在"最近一次输入是触摸"时启用: 键鼠 / 手柄 (没有手指在屏上) 不拦, 否则按着键盘走会被判成松手; 「松手即停」关掉时也不拦。
	local function stickHeld()
		if F.joyside == "off" or lastTouchT <= lastKeyT then return true end
		local ok, list = pcall(UIS.GetTouchesInProgress, UIS) -- 兜底: 漏掉 TouchEnded 时这里会是空的
		if ok and type(list) == "table" then
			if #list == 0 then table.clear(touches) else lastTouchT = os.clock() end -- 屏上有手指 = 正在用触摸 (哪怕手指不动、没有事件)
		end
		local v, wantLeft = viewSize(), F.joyside ~= "right"
		for _, p in pairs(touches) do
			if (p.X < v.X * 0.5) == wantLeft and p.Y > v.Y * 0.3 then return true end
		end
		return false
	end
	on(UIS.TouchStarted, function(i) lastTouchT = os.clock(); touches[i] = i.Position end)
	on(UIS.TouchMoved, function(i) lastTouchT = os.clock(); if not touches[i] then touches[i] = i.Position end end)
	on(UIS.TouchEnded, function(i) lastTouchT = os.clock(); touches[i] = nil end)
	pcall(on, UIS.KeyboardInputBegan, function() lastKeyT = os.clock() end) -- 键鼠 / 手柄: 最近一次输入不是触摸就不拦
	pcall(on, UIS.GamepadInputBegan, function() lastKeyT = os.clock() end)
	pcall(on, UIS.GamepadInputChanged, function() lastKeyT = os.clock() end)
	local function doSpeed(r, h, dt)
		local md = stick()
		local held = stickHeld()
		local stale = md.Magnitude > 0 and not held -- 手指已经离开, 游戏还以为在走
		if stale then
			if relT == 0 then relT = os.clock() end
		else relT = 0 end
		local pin = stale and os.clock() - relT < PIN_MAX -- 钉住: 不推, 还要掐掉游戏自己想走的那一步
		pinNow, pinMd = pin, (stale and md.Magnitude or 0) -- 信息行要能看到"游戏还以为在走": 钉住之后 MoveDirection 已经被清零, 现读只能读到 0
		if pin then pcall(h.Move, h, Vector3.zero) end -- 物理步之前把 Humanoid 的走路输入清零 (游戏下一帧会再写回来, 所以每帧都清)
		lastMd = md
		tickN += 1
		gateOpen, gateSpd, netSpd = false, 0, 0
		if F.spdmode == "walk" then baseOf(h); h.WalkSpeed = S.spd
		elseif F.spdmode == "cframe" then
			local v = r.AssemblyLinearVelocity
			r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
			local p = r.CFrame.Position
			local d = lastPos and Vector3.new(p.X - lastPos.X, 0, p.Z - lastPos.Z) or nil
			if d then gateSpd = d.Magnitude / math.max(dt, 1e-6) end
			if ctrlAlive or mdLive then -- 输入源确认会回零: 推即走、转即跟、松即停, 不等物理加速也不放大松手滑行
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
		else -- root: 物理前与物理后双写水平速度, 松手后连续清零 0.25s 掐死 Humanoid 滑行惯性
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
	local function noclip(c) for _, p in ipairs(c:GetDescendants()) do if p:IsA("BasePart") and p.CanCollide then col[p] = true; p.CanCollide = false end end end
	local function doSpin(r)
		local a = attach(r)
		if not spinAV then spinAV = mk("AngularVelocity", { Attachment0 = a, MaxTorque = math.huge, RelativeTo = Enum.ActuatorRelativeTo.World }, a) end
		spinAV.AngularVelocity = Vector3.yAxis * S.spin
	end
	local function stopSpin() if spinAV then spinAV:Destroy(); spinAV = nil end end
	local function nvOn()
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		nvSaved = nvSaved or { Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.FogEnd, Lighting.GlobalShadows, atm and atm.Density }
		Lighting.Ambient, Lighting.OutdoorAmbient = Color3.fromRGB(160, 160, 160), Color3.fromRGB(160, 160, 160)
		Lighting.Brightness, Lighting.FogEnd, Lighting.GlobalShadows = math.max(Lighting.Brightness, 2), 1e6, false
		if atm then atm.Density = 0 end
		if not cc or not cc.Parent then cc = mk("ColorCorrectionEffect", { Name = "SB_NV", Brightness = 0.1, Contrast = 0.16, Saturation = 0.15 }, Lighting) end
	end
	local function nvOff()
		if cc then cc:Destroy(); cc = nil end
		if not nvSaved then return end
		local atm = Lighting:FindFirstChildOfClass("Atmosphere")
		Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.FogEnd, Lighting.GlobalShadows = nvSaved[1], nvSaved[2], nvSaved[3], nvSaved[4], nvSaved[5]
		if atm and nvSaved[6] then atm.Density = nvSaved[6] end
		nvSaved = nil
	end
	local function patch(p) -- 秒互动: 0 长按 / 超远距离 / 不要视线; 强制模式连 Enabled=false 的也打开
		if not p:IsA("ProximityPrompt") or prompts[p] or (F.nocd == "normal" and not p.Enabled) then return end
		prompts[p] = { p.HoldDuration, p.MaxActivationDistance, p.RequiresLineOfSight, p.Enabled }
		p.HoldDuration, p.MaxActivationDistance, p.RequiresLineOfSight, p.Enabled = 0, math.max(p.MaxActivationDistance, S.promptdist), false, true
	end
	local function setNocd(m)
		F.nocd = m
		for p, s in pairs(prompts) do if p.Parent then p.HoldDuration, p.MaxActivationDistance, p.RequiresLineOfSight, p.Enabled = s[1], s[2], s[3], s[4] end end
		table.clear(prompts)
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
	local function jumpTick() local _, h = charBody(); if h then baseOf(h); if h.UseJumpPower then h.JumpPower = S.jump else h.JumpHeight = S.jump end end end
	local function spinTick() local _, h, r = charBody(); if h then if h.SeatPart then if spinAV then stopSpin() end else doSpin(r) end end end
	local function clipTick() local c = charBody(); if c then noclip(c) end end
	local function nvTick() if charBody() and os.clock() - nvT > 0.5 then nvT = os.clock(); nvOn() end end -- 游戏会重置光照, 半秒补一次
	feature{ kind = "page", id = "moc", tab = "动", info = function() -- 摇杆在这里现读, 不在 doSpeed 里缓存: 速度关着也要能看出摇杆到底回没回中
		-- stick() 必须在这儿也调一次。上一版 info 只读 doSpeed 留下的 stickFrom/stickRaw, 而 doSpeed 只在速度开着时跑,
		-- 于是 26.10.15.4.62 那份日志前 90 条全是「模块=无(还没探过)」—— 探针根本没跑, 白等 18 秒才看到真成因。
		stick(); uiProbe()
		local held, nT = stickHeld(), 0 -- 指=摇杆那半边现在有没有手指 (括号里是屏幕上的手指总数), 拦=这一帧在不在钉住
		for _ in pairs(touches) do nT += 1 end
		local h, r = hum(), root()
		local md = (h and h.MoveDirection) or Vector3.zero
		local okS, st = pcall(function() return h and h:GetState() end)
		local q = r and r.Position or Vector3.zero
		-- 三个数并排打: 摇杆=Humanoid.MoveDirection(真机 26.10.15.5.63 的 287 条全是 1.00, 会冻),
		-- 模块=ControlModule:GetMoveVector(真机 26.10.15.6.89 的 162 条全是 0, 这游戏的控制不走 PlayerModule),
		-- 门=cframe 推不推的唯一依据(量游戏自己这一步的水平位移), 游=量出来的游戏自身速度。
		-- 源已经不再决定推不推了, 所以不打"谁在驱动", 打门开没开 —— 下一份日志一眼就能对账。
		local modTxt = stickFrom and string.format("(%.2f,%.2f,%.2f)|%.2f 路=%s", stickRaw.X, stickRaw.Y, stickRaw.Z, stickRaw.Magnitude, ctrlPath) or `无({ctrlWhy})`
		local gateTxt = (F.spdmode == "cframe") and (gateOpen and "开" or "关") or "—"
		-- 游=游戏自己这一步, 净=换成 spd 之后实际该有的速度。两个并排打, 真机上一眼看得出换没换成。
		return string.format("摇杆=(%.2f,%.2f,%.2f)|%.2f 指=%s(%d) 拦=%d(%.2f) 模块=%s 门=%s 游=%.1f 净=%.1f格/秒 推=%d/跑=%d 态=%s 位=(%.0f,%.0f,%.0f) 游戏=%s", md.X, md.Y, md.Z, md.Magnitude, held and "有" or "无", nT, pinNow and 1 or 0, pinMd, modTxt, gateTxt, gateSpd, netSpd, pushN, tickN, (okS and st and tostring(st.Name)) or "?", q.X, q.Y, q.Z, uiTxt())
	end }
	feature{ key = "speed", label = "速度", num = { "spd", 16 }, init = function() on(RunService.PostSimulation, speedPost) end, tick = speedTick, set = function(v) if v then moving, stopT, lastMd, lastPos, relT, pinNow = false, 0, Vector3.zero, nil, 0, false end end, off = function() stopMove(); restoreSpeed() end }
	feature{ kind = "cycle", key = "spdmode", save = "spdmode", def = "root", cycle = { "root", "walk", "cframe" }, text = function(v) return "模式 " .. v end, set = function() stopMove(); restoreSpeed() end, w = 1 }
	feature{ kind = "cycle", key = "joyside", save = "joyside", def = "left", cycle = { "left", "right", "off" }, text = function(v) return "松手即停 " .. ({ left = "左摇杆", right = "右摇杆", off = "关" })[v] end, w = 1 }
	feature{ key = "fly", label = "飞行", num = { "flyspd", 50 }, tick = flyTick, off = stopFly }
	feature{ key = "jump", label = "高跳", num = { "jump", 50 }, tick = jumpTick, off = restoreJump }
	feature{ key = "spin", label = "旋转", num = { "spin", 50 }, tick = spinTick, off = stopSpin }
	feature{ key = "infjump", label = "无限跳", init = function() on(UIS.JumpRequest, function() local h = hum(); if F.infjump and h then h:ChangeState(Enum.HumanoidStateType.Jumping) end end) end }
	feature{ key = "clip", label = "穿墙", tick = clipTick, off = function() reclipAll(col) end }
	feature{ key = "nv", label = "夜视", tick = nvTick, set = function(v) if v then nvOn() end end, off = nvOff }
	feature{ kind = "cycle", key = "nocd", def = "off", cycle = { "off", "normal", "force" }, text = { off = "秒互动 关", normal = "秒互动 普通", force = "秒互动 强制" }, lit = true, set = setNocd, off = function() setNocd("off") end,
		init = function() on(workspace.DescendantAdded, function(p) if F.nocd ~= "off" then patch(p) end end) end }
	feature{ kind = "hold", key = "up", label = "▲ 上升", h = 36 }
	feature{ kind = "hold", key = "down", label = "▼ 下降", h = 36 }
	feature{ kind = "num", key = "promptdist", def = 1000, label = "秒互动距离", w = 1 }
	feature{ kind = "tick", off = function() if att then att:Destroy(); att = nil end end } -- 只在卸载时: 飞行 / 旋转共用的 Attachment
	feature{ kind = "dump", key = "ui", dump = function(forLog)
		-- 日志行 16KB 护栏砍掉的那部分在这里补全: 3699 个物件砍掉 3381 个, 等于没列。
		if #uiFull == 0 then return { "还没扫过界面 (先让「动」页跑一轮再点诊断打包)" }, (if forLog then "empty" else nil) end
		local L = { `-- 界面物件全清单 {#uiFull} 个 (一个不筛、一个不砍, 按字符串排)` }
		for _, x in ipairs(uiFull) do L[#L + 1] = "  " .. x end
		-- 录明细时按 PlaceId+滑块有无去重: 避免切换商店/建造子面板就反复重写 1.3 万行 650KB 全清单 (手点诊断打包仍全吐)
		return L, (if forLog then `{game.PlaceId}:{next(uiFound) ~= nil}` else nil)
	end }
end

do -- ═════════ 枪: 无限子弹 / 子弹穿墙 / 探针报告 ═════════
	local AK = { "ammo", "clip", "magazine", "cartridge" } -- 弹药字段名 hint (不匹配伤害/射速等调参字段)
	local AK_BAD = { "noammo", "no_ammo", "needammo", "ammocost", "ammoprice", "ammosound", "ammoicon", "ammotext", "ammolabel", "ammotype", "ammomodel", "ammogui", "ammoui" } -- 排除非弹药数量字段 (实测 26.11.21 扫到过 NoAmmo=80)
	local vals = setmetatable({}, { __mode = "k" }) -- NumberValue/IntValue -> 原值
	local attrs = setmetatable({}, { __mode = "k" }) -- Instance -> { key = 原值 }
	local tbls = setmetatable({}, { __mode = "k" }) -- 配置表 -> { key = 原值 }
	local stat = { refills = 0, fields = 0, rays = 0, pierced = 0, wallHits = 0, misses = 0, inc = 0 }
	ownTbl[vals], ownTbl[attrs], ownTbl[tbls], ownTbl[stat], ownTbl[AK], ownTbl[AK_BAD] = true, true, true, true, true, true
	local hooked, gunAcc = false, 0

	local function isAmmoName(n)
		if hint(n, AK_BAD) then return false end
		return hint(n, AK) ~= nil
	end
	local function countFields()
		local n = 0
		for v in pairs(vals) do if v.Parent then n += 1 end end
		for i, t in pairs(attrs) do if i.Parent then for _ in pairs(t) do n += 1 end end end
		for _, t in pairs(tbls) do for _ in pairs(t) do n += 1 end end
		return n
	end
	local function containers() -- 只扫武器相关容器: 手持/背包 Tool + leaderstats; 弹药 GUI 按需再加
		local out, seen = {}, {}
		local function add(i) if i and not seen[i] then seen[i] = true; out[#out + 1] = i end end
		local c = me.Character
		if c then for _, d in ipairs(c:GetChildren()) do if d:IsA("Tool") then add(d) end end end
		local bp = me:FindFirstChildOfClass("Backpack")
		if bp then for _, d in ipairs(bp:GetChildren()) do if d:IsA("Tool") then add(d) end end end
		add(me:FindFirstChild("leaderstats"))
		return out
	end
	local function trackVal(v)
		if vals[v] == nil and (v:IsA("IntValue") or v:IsA("NumberValue")) and isAmmoName(v.Name) then vals[v] = v.Value end
	end
	local function trackAttrs(i)
		if not (i:IsA("Tool") or i:IsA("Model") or i:IsA("Folder") or i:IsA("Configuration")) then return end
		for k, x in pairs(i:GetAttributes()) do
			if type(x) == "number" and isAmmoName(k) then
				local t = attrs[i]; if not t then t = {}; attrs[i] = t end
				if t[k] == nil then t[k] = x end
			end
		end
	end
	local function scan(deep)
		for _, c in ipairs(containers()) do
			trackAttrs(c)
			for _, d in ipairs(c:GetDescendants()) do trackVal(d); trackAttrs(d) end
		end
		if deep and getgc then -- 深改只在开关/重扫时跑: getgc 全量遍历太贵, 不进每帧循环
			local ok, gc = pcall(getgc, true)
			if ok and type(gc) == "table" then
				for _, o in ipairs(gc) do
					if type(o) == "table" and o ~= _G and o ~= shared and not ownTbl[o] and tbls[o] == nil and not (table.isfrozen and table.isfrozen(o)) then
						local keys, hitK, bad = 0, false, false
						for k, x in next, o do
							keys += 1
							if keys > 128 then bad = true; break end
							if type(k) == "string" and type(x) == "number" and isAmmoName(k) then hitK = true end
						end
						if hitK and not bad then
							local t = {}
							for k, x in next, o do if type(k) == "string" and type(x) == "number" and isAmmoName(k) then t[k] = x end end
							tbls[o] = t
						end
					end
				end
			end
		end
		stat.fields = countFields()
	end
	local function refill()
		local amt = math.max(1, nn(S.ammo))
		local pruned = false
		for v in pairs(vals) do
			if v.Parent then
				if v.Value < amt and pcall(function() v.Value = amt end) then stat.refills += 1 end
			else vals[v] = nil; pruned = true end
		end
		for i, t in pairs(attrs) do
			if i.Parent then
				for k in pairs(t) do
					if (i:GetAttribute(k) or amt) < amt and pcall(function() i:SetAttribute(k, amt) end) then stat.refills += 1 end
				end
			else attrs[i] = nil; pruned = true end
		end
		for o, t in pairs(tbls) do
			for k in pairs(t) do
				if type(o[k]) == "number" and o[k] < amt and pcall(function() o[k] = amt end) then stat.refills += 1 end
			end
		end
		if pruned then stat.fields = countFields() end
	end
	local function restore()
		for v, orig in pairs(vals) do if v.Parent then pcall(function() v.Value = orig end) end end
		for i, t in pairs(attrs) do if i.Parent then for k, x in pairs(t) do pcall(function() i:SetAttribute(k, x) end) end end end
		for o, t in pairs(tbls) do for k, x in pairs(t) do pcall(function() o[k] = x end) end end
		table.clear(vals); table.clear(attrs); table.clear(tbls)
		stat.fields = 0
	end

	-- 穿墙: 只拦游戏脚本发起的 workspace.Raycast (checkcaller 滤掉执行器脚本); 内部用点调用绕过 __namecall, 天然无递归
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local function pierceCast(origin, dir, params)
		local res = workspace.Raycast(workspace, origin, dir, params) -- 点调用不走 __namecall
		stat.rays += 1
		if not res or isChar(res.Instance) then return res end
		local exclude, left = {}, math.max(1, math.floor(nn(S.pierce)))
		rp.IgnoreWater, rp.CollisionGroup = true, "Default"
		if params then
			if params.FilterType == Enum.RaycastFilterType.Include then stat.inc += 1; return res end -- 白名单射线语义不能改
			rp.IgnoreWater, rp.CollisionGroup = params.IgnoreWater, params.CollisionGroup
			for _, i in ipairs(params.FilterDescendantsInstances) do exclude[#exclude + 1] = i end
		end
		while res and left > 0 and not isChar(res.Instance) do
			exclude[#exclude + 1] = res.Instance
			rp.FilterDescendantsInstances = exclude
			res = workspace.Raycast(workspace, origin, dir, rp)
			left -= 1
			stat.pierced += 1
		end
		if res and isChar(res.Instance) then stat.wallHits += 1; return res end
		if res then stat.misses += 1; return nil end -- 穿完仍没打到人: 按未命中处理
		stat.misses += 1
		return nil
	end
	local function setWall(v)
		if v then
			if not hooked then
				if not ncAdd("gun", { Raycast = true }, function(self, _, origin, dir, params)
					if self ~= workspace or not F.gwall then return nil end
					if checkcaller and checkcaller() then return nil end
					if typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then return nil end
					local ok, res = pcall(pierceCast, origin, dir, params)
					if ok then return table.pack(res) end
					warn(`[Selfblox] gun raycast: {tostring(res)}`)
					return nil
				end) then
					toast("执行器没有 hookmetamethod")
					return false
				end
				hooked = true
			end
		elseif hooked then
			ncDel("gun"); hooked = false
		end
		return true
	end
	local function gunTick(dt)
		gunAcc += dt
		if gunAcc < 0.25 then return end
		gunAcc = 0
		if F.ginf then scan(); refill() end
		say("gun_status", string.format("字段 %d · 回填 %d · 射线 %d(穿%d/墙中%d)", stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits))
	end
	local function gunLines()
		local L = {
			string.format("inf=%s wall=%s amount=%d pierce=%d fields=%d refills=%d rays=%d pierced=%d wallHits=%d misses=%d inc=%d",
				tostring(F.ginf), tostring(F.gwall), math.max(1, nn(S.ammo)), math.max(1, math.floor(nn(S.pierce))), stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits, stat.misses, stat.inc),
			`-- 执行器: hookmetamethod={tostring(hookmetamethod ~= nil)} getgc={tostring(getgc ~= nil)} hookfunction={tostring(hookfunction ~= nil)}`,
			"-- 当前跟踪字段",
		}
		for v, orig in pairs(vals) do if v.Parent then L[#L + 1] = `  {v:GetFullName()} = {tostring(v.Value)} (原 {tostring(orig)})` end end
		for i, t in pairs(attrs) do if i.Parent then for k, x in pairs(t) do L[#L + 1] = `  attr {i:GetFullName()}.{k} = {tostring(i:GetAttribute(k))} (原 {tostring(x)})` end end end
		for o, t in pairs(tbls) do for k, x in pairs(t) do L[#L + 1] = `  tbl {k} = {tostring(o[k])} (原 {tostring(x)})` end end
		L[#L + 1] = "-- 手持工具"
		local c = me.Character
		if c then for _, d in ipairs(c:GetChildren()) do if d:IsA("Tool") then
			L[#L + 1] = `  {d:GetFullName()}`
			for k, x in pairs(d:GetAttributes()) do L[#L + 1] = `    attr {k}={fmt(x)}` end
			for _, v in ipairs(d:GetDescendants()) do if v:IsA("ValueBase") then L[#L + 1] = `    {v.ClassName} {v.Name}={fmt(v.Value)}` end end
		end end end
		return L
	end

	feature{ kind = "page", id = "gun", tab = "枪", info = function()
		return string.format("无限=%s 穿墙=%s 字段=%d 回填=%d 射线=%d/%d/墙中%d", tostring(F.ginf), tostring(F.gwall), stat.fields, stat.refills, stat.rays, stat.pierced, stat.wallHits)
	end }
	feature{ key = "ginf", label = "无限子弹", num = { "ammo", 999 }, set = function(v) if v then scan(true); refill() end end, off = restore }
	feature{ key = "gwall", label = "子弹穿墙", num = { "pierce", 16 }, set = setWall, off = function() setWall(false) end }
	feature{ kind = "btn", label = "重扫字段", fn = function()
		if not F.ginf then toast("先开 无限子弹"); return end
		local ok, err = pcall(function() scan(true); refill() end)
		toast(if ok then `字段 {stat.fields}` else `扫描失败: {tostring(err)}`)
	end }
	feature{ kind = "btn", label = "探针报告", fn = function() if dumpNow then dumpNow() end end }
	feature{ kind = "text", key = "gun_status", label = "拿上武器 → 开无限子弹; 没效果就发探针报告" }
	feature{ kind = "dump", key = "gun", dump = gunLines }
	feature{ kind = "tick", tick = gunTick }
end

do -- ═════════ 车: 载具 (坐着 = 控制座位所在装配体; 没坐 = 准星"换车"锁定 / 自动绑最近的空座位) ═════════
	S.turncap, S.hornkey, S.carmaxstuds, S.carswap = opt("turncap", 1), opt("hornkey", "H"), opt("carmaxstuds", 150), opt("carswap", true) -- 只读配置 (没有面板控件) -- maxstuds: 装配体外径超过这个数就不当成车(是地图/大容器). 量装配体不量 Model 容器: 车直接挂在超大容器里也认得出来
	local picked, pickSeat, pickPath, autoPick, curSeat, curMax, att, vf, lv, clipCar, lastCar, lastAnch
	local target, statT, autoT, swapT, brakeArmed = 0, 0, 0, 0, false
	local lamps, lampSaved, col = {}, setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	local lampGen = 0 -- 闪灯按住循环的代号: 松手/卸载时让旧循环当场作废
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local track, knob, kd, kdk, dragX -- 方向盘控件 (init 里建)
	local TRACK_W, TRACK_H, KNOB_R = 200, 36, 18 -- 轨道宽/高、圆点直径: 圆心行程 = TRACK_W/2 - KNOB_R = ±82, 建控件和算转向共用这一处
	local CENTER = UDim2.new(0.5, 0, 0.5, 0) -- 圆点的家: 正中
	local function seat() local h = hum(); return h and h.SeatPart end
	local function seatIn(m) return m:FindFirstChildWhichIsA("VehicleSeat", true) or m:FindFirstChildWhichIsA("Seat", true) end -- 官方继承链: VehicleSeat 和 Seat 互不相干 (都挂在 BasePart 下), 只查 "Seat" 会把带 VehicleSeat 的车当成"没座位"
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
	local function asmDims(r) -- 装配体的粗略外径(格) + 质量. 判"这是车还是地图"量装配体, 不量 Model 容器: 容器可能装着整条街而车只是里面一件; 反过来整块路面自己就是一个超大装配体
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
	local function scopeOf(p) -- 载具范围: 往上第一个"带座位"的 Model; 没有就取最近一个"尺寸像载具"的 Model; 绝不爬到整个街区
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
	local function keepRule(d) -- 只留轮胎碰撞; 一个轮子名都认不到时才退回"整车最低 0.5 格内"兜底, 不然车直接掉出世界
		if clipWheels then return wheelish(d) end
		return (clipBottom[d] or math.huge) <= (clipLow or math.huge) + 0.5
	end
	local function rejudge() for _, d in ipairs(clipList) do clipKeep[d] = keepRule(d) or nil end end -- 高度用第一次看到时的值: 悬挂压缩 / 车翻身都不改判, 不然轮子会被自己穿掉
	local function noclip(p, full) -- 只改本车装配体里的非锚定件, 绝不碰地面/别的车/人物; 全穿与轮胎穿墙切换时先还原再重判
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
		for _, d in ipairs(clipList) do if d.Parent and d.CanCollide and (full or not clipKeep[d]) then col[d] = true; d.CanCollide = false end end
	end
	local function dropLamps() for _, l in ipairs(lamps) do if lampSaved[l] ~= nil then l.Enabled = lampSaved[l] else l:Destroy() end end; table.clear(lamps) end
	local function asm(p) return p:GetConnectedParts(true) end -- 本车装配体的所有部件 (不是整个 Model 容器, 免得动到别人的车)
	local function setLamps(v)
		local p = part()
		if not p then return end
		local fwd = facing()
		if v and #lamps == 0 then
			for _, d in ipairs(asm(p)) do -- 先接车自己带的灯 (SpotLight/PointLight/SurfaceLight)
				if not mine(d) then
					for _, c in ipairs(d:GetChildren()) do if c:IsA("Light") then lampSaved[c] = c.Enabled; lamps[#lamps + 1] = c end end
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
		for _, l in ipairs(lamps) do l.Enabled = v end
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
		while node do -- 往上找最近一个"里面真的有座位"的 Model: 那才是载具. 座位 = 一辆车的共同点: 不管瞄到哪个零件, 绑的都是座位所在装配体的根
			s = seatIn(node)
			if s then seatM = node; break end
			node = node:FindFirstAncestorOfClass("Model")
		end
		local r = (s or inst).AssemblyRootPart
		if isChar(inst) then toast("打中的是人, 不是车"); return end
		if not s then -- 没座位才要判"是不是地图". 量将要绑的那个装配体, 不量祖先 Model: 车直接挂在超大容器 Model 里时, 量容器会把真车一起拒掉 (= "新构建绑不上车")
			local span, mass = asmDims(r)
			if span > S.carmaxstuds then toast(string.format("打中的是地图/大容器, 不是车 (装配体外径 %.0f 格 > 上限 %d, 质量 %.0f)", span, S.carmaxstuds, mass)); return end -- 数字打进提示: 下次误拒/漏拒, 报告自己就能说明为什么
		end
		if r.Anchored then toast("这个还锁着(锚定), 等游戏解锁"); return end
		picked, pickSeat, pickPath, autoPick = r, s, r:GetFullName(), false
		dropLamps()
		if s then toast(`锁定 {seatM.Name} · 座位 {s.Name}`)
		else toast(`锁定 {inst.Name} · 没座位(只能推/飞/翻转, 没油门)`) end
	end
	local function autoBind() -- 没坐没锁: 找最近的"空载具座位"绑上. ponytail: 每秒一次 150 格球查询; 极稠密的地图可改成 DescendantAdded 注册表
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

	local function applyDrag() -- 面板折叠才允许拖整条背景; 展开时只有圆点转向, 背景不接管触摸
		track.Active = not body.Visible
	end
	local REACH = TRACK_W / 2 - KNOB_R -- 圆心能走的单侧行程 (82)
	local function steer()
		local cx = track.AbsolutePosition.X + TRACK_W / 2
		local s = math.clamp((dragX or cx) - cx, -REACH, REACH)
		knob.Position = UDim2.new(0.5, s, 0.5, 0) -- 圆点是纯显示, 只跟手指
		return s / REACH
	end
	local function moveVec() -- 摇杆原始输入 (前推 Z=-1, 右推 X=1). 官方 UserInputService 没有 GetMoveVector (那是 PlayerModule.ControlModule 的方法), 真引擎里一调就抛错; 这里把 Humanoid.MoveDirection (相机相对的世界方向) 换回相机坐标
		local h, md = hum(), nil
		md = h and h.MoveDirection
		if not md or md.Magnitude < 1e-3 then return Vector3.zero end
		local r = flat(workspace.CurrentCamera.CFrame.RightVector) or Vector3.xAxis
		return Vector3.new(md:Dot(r), 0, -md:Dot(Vector3.yAxis:Cross(r)))
	end
	local function wheelInit() -- 建好页之后: 钉在屏幕底部的方向盘 (有副作用, 不能放块级)
		local sp = opt("steerpos", nil) -- 上次搬到的位置: 跟面板位置同一套做法, 存绝对像素、读回来夹回屏幕内
		local homeX, homeY = 0.25 * vp.X - TRACK_W / 2, vp.Y - 10 - TRACK_H -- 默认: 左下正中(左半幅的水平中点), 离底边 10px
		local sx = (if type(sp) == "table" and sp[1] then math.clamp(sp[1], 0, math.max(vp.X - TRACK_W, 0)) else homeX)
		local sy = (if type(sp) == "table" and sp[2] then math.clamp(sp[2], 0, math.max(vp.Y - TRACK_H, 0)) else homeY)
		track = mk("Frame", { Name = "SB_Steer", AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromOffset(sx, sy), Size = UDim2.fromOffset(TRACK_W, TRACK_H), BackgroundColor3 = BG, BackgroundTransparency = 0.4, BorderSizePixel = 0, Visible = false, ZIndex = 10 }, gui)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
		knob = mk("Frame", { Name = "SB_Knob", AnchorPoint = Vector2.new(0.5, 0.5), Position = CENTER, Size = UDim2.fromOffset(KNOB_R * 2, KNOB_R * 2), BackgroundColor3 = Color3.fromRGB(95, 65, 135), BorderSizePixel = 0, Active = true, ZIndex = 11 }, track) -- 圆点任何时候都能拖(转向)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
		-- 拖背景 = 搬整条滑条(横竖都行), 照抄标题条那套: 检测器只报手指坐标, 位置自己算并夹在屏幕内, 松手存盘
		kd = mk("UIDragDetector", { BoundingUI = gui }, track)
		local dragOff
		on(kd.DragStart, function(p) if body.Visible then return end -- 面板开着不许搬背景: 不只靠 track.Active, 处理函数自己也挡一道
			dragOff = Vector2.new(p.X - track.AbsolutePosition.X, p.Y - track.AbsolutePosition.Y)
		end)
		on(kd.DragContinue, function(p) -- DragContinue 给的是 inputPosition: Vector2(屏幕坐标), 不是 InputObject
			if not dragOff or body.Visible then return end
			track.Position = UDim2.fromOffset(math.clamp(p.X - dragOff.X, 0, math.max(vp.X - TRACK_W, 0)), math.clamp(p.Y - dragOff.Y, 0, math.max(vp.Y - TRACK_H, 0)))
		end)
		on(kd.DragEnd, function() if not dragOff then return end; dragOff = nil; save("steerpos", { track.AbsolutePosition.X, track.AbsolutePosition.Y }) end) -- 没真拖动过就不写盘
		local function release() dragX = nil; knob.Position = CENTER end -- 拖圆点松手即刻回正, 不等下一帧 steer()
		kdk = mk("UIDragDetector", { DragStyle = Enum.UIDragDetectorDragStyle.TranslateLine, DragAxis = Vector2.new(1, 0), BoundingUI = track }, knob) -- 拖圆点 = 转向(只横); 必须以轨道为边界: 圆点 36 / 轨道 200 → 行程正好 ±82, 拖不出去。上一版凭猜测把这个 BoundingUI 删了, 真机上圆点就能被拖出轨道
		on(kdk.DragContinue, function(p) dragX = p.X end)
		on(kdk.DragEnd, release)
		foldHooks[#foldHooks + 1] = applyDrag -- 折叠状态一变就重算可拖区
		applyDrag()
	end

	local function syncVehicle() -- 座位限速接管、自动绑车、锚定件改绑、状态提示与诊断快照缓存
		local s = seat()
		if s ~= curSeat then -- 换座: 还原旧座限速, 新座解限速, 灯重挂
			if curSeat and curMax then curSeat.MaxSpeed = curMax end
			curSeat, curMax = s, s and s:IsA("VehicleSeat") and s.MaxSpeed or nil
			if curMax then s.MaxSpeed = math.huge end
			dropLamps()
			if F.lamp then setLamps(true) end
		end
		if s and autoPick then picked, pickSeat, pickPath, autoPick = nil, nil, nil, false end -- 坐下了: 座位优先, 自动绑的作废; 下车后再找最近的
		local p, sp = part()
		if not p and not s and F.carauto and os.clock() - autoT > 1 then autoT = os.clock(); autoBind(); p, sp = part() end -- 一进游戏就绑: 没坐没锁时每秒找一次
		if p and not sp and p.Anchored and S.carswap and os.clock() - swapT > 1 then
			swapT = os.clock() -- 改绑跟 autoBind 一样每秒一次, 避免每帧做 30 格球查询 + 装配体遍历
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
			say("car_status", `{(m and m.Name or p.Name)} · {(math.floor(spd + 0.5))}{((if s then "" else " · 准星锁定"))}{((if anch then " · 锚定(等游戏解锁)" else ""))}{(F.carclip and not F.carclipall and #clipList > 0 and not clipWheels and " · 穿墙没认到轮子(按最低块兜底)" or "")}`)
		end
		if F.carclipall then noclip(p, true) elseif F.carclip then noclip(p, false) elseif clipCar then reclip() end
		if F.brake then -- 急刹状态机: 前进和倒车都可解除已就绪的急刹; 按住踏板期间点下急刹先驻车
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
		if not p then return { "没有载具 (先用 换车 锁定或坐上去, 再点诊断打包)" } end
		if cached and not (p:IsDescendantOf(workspace)) then
			return { `最近一辆: {tostring(lastCar.path)}`, "  已经不在 workspace 里了(被游戏销毁/回收) → 结构拿不到, 只能在车还在的时候点诊断打包" }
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
				p.AssemblyLinearVelocity.Magnitude, (if p.Anchored then " 锚定(引擎不让推)" else ""), tostring(F.cruise), target, tostring(F.cfly), tostring(F.carclip), tostring(F.carclipall), tostring(F.brake), holdInfo())
		end
		return `抓地={S.grip}/转向={S.turn}/过弯上限={S.turncap} 部件=-{seatInfo(nil)} 定速={tostring(F.cruise)}@{math.floor(target)} 飞车={tostring(F.cfly)} 穿墙={tostring(F.carclip)} 全穿={tostring(F.carclipall)} 急刹={tostring(F.brake)}{holdInfo()}`
	end
	local function carStop() brakeArmed = false; detach(); reclip(); dropLamps(); horn(false); if curSeat and curMax then curSeat.MaxSpeed = curMax end end
	feature{ kind = "page", id = "sibs", tab = "车", info = carInfo }
	feature{ kind = "num", key = "acc", def = 500, label = "加速" }
	feature{ kind = "num", key = "carfly", def = 60, label = "飞速" }
	feature{ kind = "num", key = "grip", def = 5, label = "抓地" }
	feature{ kind = "num", key = "turn", def = 2.2, label = "转向" }
	feature{ kind = "btn", label = "换车(准星)", fn = pick }
	feature{ key = "carclip", save = "carclip", label = "穿墙" }
	feature{ key = "carclipall", save = "carclipall", label = "全穿" }
	feature{ key = "cruise", label = "定速" }
	feature{ key = "cfly", label = "飞车" }
	feature{ kind = "btn", label = "翻转 180°", fn = flipCar }
	feature{ key = "lamp", label = "常亮", set = function(v) if v then setLamps(true) else dropLamps() end end }
	local function flash(v) -- 按住就持续闪, 松手还原常亮开关之前的灯状态
		lampGen += 1; local gen = lampGen
		if not v then if F.lamp then setLamps(true) else dropLamps() end; return end
		task.spawn(function()
			while alive and gen == lampGen and F.flash do
				if not alive or gen ~= lampGen then return end
				setLamps(true); task.wait(0.12)
				if not alive or gen ~= lampGen then return end
				setLamps(false); task.wait(0.12)
			end
			if alive and gen == lampGen then if F.lamp then setLamps(true) else dropLamps() end end
		end)
	end
	feature{ kind = "hold", key = "flash", label = "闪", set = flash }
	feature{ key = "carauto", save = "carauto", def = true, label = "自动绑车", w = 1 }
	feature{ key = "hornon", label = `常声({S.hornkey})`, set = horn }
	feature{ kind = "hold", label = "声", set = horn }
	feature{ key = "brake", label = "急刹", w = 1, h = 36, set = function(v) if not v then brakeArmed = false end end } -- 单占一行, 加高方便触屏急停
	feature{ kind = "hold", key = "accel", label = "▲ 加速", h = 36 }
	feature{ kind = "hold", key = "decel", label = "▼ 减速", h = 36 }
	feature{ kind = "hold", key = "cup", label = "飞 ↑", h = 36 }
	feature{ kind = "hold", key = "cdown", label = "飞 ↓", h = 36 }
	feature{ kind = "text", key = "car_status", label = "上车即控; 没车就对准它按 换车" }
	feature{ kind = "dump", key = "car", dump = carLines }
	feature{ kind = "tick", tick = carTick, init = wheelInit, off = carStop }
end

do -- ═════════ 漂: 人物推进 (开着就一直沿车头方向推, 不需要油门/刹车) ═════════
	local att, vf
	local function driftTick()
		local c = me.Character
		local r = c and c:FindFirstChild("Root") or root() -- 漂移游戏的车体叫 Root
		if not (r and r:IsDescendantOf(workspace)) or r.Anchored then if att then att:Destroy(); att = nil end; return end
		if not att or att.Parent ~= r then
			if att then att:Destroy() end
			att = mk("Attachment", { Name = "SB_DRIFT" }, r)
			vf = mk("VectorForce", { Attachment0 = att, Force = Vector3.zero, RelativeTo = Enum.ActuatorRelativeTo.World, ApplyAtCenterOfMass = true }, att)
		end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		vf.Force = look * (S.dacc * r.AssemblyMass) -- 力按质量给, 换车体不用重调数字
	end
	local function driftOff() if att then att:Destroy(); att = nil end end
	feature{ kind = "page", id = "drift", tab = "漂", info = function()
		local c = me.Character
		local r = c and c:FindFirstChild("Root") or root()
		if not (r and r:IsDescendantOf(workspace)) then return "加速=" .. tostring(S.dacc) .. " 无车体" end
		local look = flat(r.CFrame.LookVector) or Vector3.zAxis
		return string.format("加速=%s 前向速度=%.1f 质量=%.0f 锚=%s", tostring(S.dacc), r.AssemblyLinearVelocity:Dot(look), nn(r.AssemblyMass), tostring(r.Anchored))
	end }
	feature{ kind = "num", key = "dacc", def = 5, label = "加速" }
	feature{ key = "drift", save = "drift", def = true, label = "推进", tick = driftTick, off = driftOff }
end

do -- ═════════ 显: 数据条 / 速度箭头 / 玩家 ESP (原生 Highlight + BillboardGui) ═════════
	local bar, arrow, arrowTxt
	local esp, frames, fps, tick = {}, 0, 0, os.clock()
	local function espAdd(pl)
		if pl == me or esp[pl] then return end
		local hl = mk("Highlight", { FillTransparency = 0.6, OutlineTransparency = 0.2, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Enabled = false }, FX) -- ponytail: 引擎同时只画 31 个 Highlight, 更多人时超出的不显示
		local bb = mk("BillboardGui", { Size = UDim2.fromOffset(160, 16), StudsOffsetWorldSpace = Vector3.yAxis * 3.2, AlwaysOnTop = true, Enabled = false }, FX)
		esp[pl] = { hl, bb, mk("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = FONT, TextSize = 12, TextStrokeTransparency = 0.5 }, bb) }
	end
	local function espDrop(pl) local e = esp[pl]; if e then e[1]:Destroy(); e[2]:Destroy(); esp[pl] = nil end end
	local function hudInit() -- 建好页之后: 盖在游戏画面上的三个控件 + 接玩家进出 (有副作用, 不能放块级: _G.SB.only 没装的页不该建)
		bar = mk("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 2), Size = UDim2.fromOffset(0, 16), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, RichText = true, Font = Enum.Font.Gotham, TextSize = 14, TextColor3 = WHITE, TextStrokeTransparency = 0.6 }, gui)
		arrow = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 3), BackgroundColor3 = Color3.fromRGB(150, 225, 200), BackgroundTransparency = 0.3, BorderSizePixel = 0, Visible = false }, gui)
		arrowTxt = mk("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(90, 14), BackgroundTransparency = 1, Font = FONT, TextSize = 12, TextColor3 = Color3.fromRGB(150, 225, 200), TextStrokeTransparency = 0.5, Visible = false }, gui)
		for _, pl in ipairs(Players:GetPlayers()) do espAdd(pl) end
		on(Players.PlayerAdded, espAdd)
		on(Players.PlayerRemoving, espDrop)
	end
	local function hudRender()
		frames += 1
		local cam, r, now = workspace.CurrentCamera, root(), os.clock()
		local shown = false
		if F.arrow and cam then
			local h = hum()
			local a = h and h.SeatPart and h.SeatPart.AssemblyRootPart or r
			local v = a and a.AssemblyLinearVelocity
			if v and v.Magnitude > 0.5 then
				local from = a.Position + Vector3.yAxis * (a.Size.Y / 2 + 2)
				local p1, ok1 = cam:WorldToViewportPoint(from)
				local p2, ok2 = cam:WorldToViewportPoint(from + v.Unit * math.clamp(v.Magnitude * 0.16, 3, 8))
				if ok1 and ok2 then
					local d, cx, cy = Vector2.new(p2.X - p1.X, p2.Y - p1.Y), (p1.X + p2.X) / 2, (p1.Y + p2.Y) / 2
					arrow.Position, arrow.Size, arrow.Rotation = UDim2.fromOffset(cx, cy), UDim2.fromOffset(d.Magnitude, 3), math.deg(math.atan2(d.Y, d.X))
					arrowTxt.Position, arrowTxt.Text = UDim2.fromOffset(cx, cy - 4), string.format("%.0f", Vector3.new(v.X, 0, v.Z).Magnitude) .. (math.abs(v.Y) > 0.5 and string.format(" %+.0f", v.Y) or "")
					shown = true
				end
			end
		end
		arrow.Visible, arrowTxt.Visible = shown, shown
		if now - tick < 0.2 then return end
		fps, frames, tick = frames / (now - tick), 0, now
		bar.Visible = F.stats
		if F.stats then
			local pos = r and string.format("%.0f %.0f %.0f", r.Position.X, r.Position.Y, r.Position.Z) or "-"
			bar.Text = string.format("<font color='#89dceb'>%.0f</font>  <font color='%s'>%.0f</font>  <font color='#c8b4eb'>%.0f</font>  <font color='#ebc896'>%s</font>  <font color='#eb96aa'>%d/%d</font>  <font color='#d2d4de'>%s</font>",
				me:GetNetworkPing() * 1000, (if fps >= 50 then "#aae696" else "#eb7878"), fps, Stats:GetTotalMemoryUsageMb(), clock(), #Players:GetPlayers(), Players.MaxPlayers, pos) -- 数字后面不带单位, 靠颜色认: 青=延迟 绿/红=帧率 紫=内存 黄=时间 粉=人数 灰=坐标
		end
		for pl, e in pairs(esp) do
			local c = pl.Character
			local h, hr = c and c:FindFirstChildOfClass("Humanoid"), c and c:FindFirstChild("HumanoidRootPart")
			local show = F.esp and h ~= nil and hr ~= nil and h.Health > 0
			e[1].Enabled, e[2].Enabled = show, show
			if show then
				local colr = pl.Team and pl.TeamColor.Color or Color3.fromHSV((pl.UserId * 0.618) % 1, 0.65, 1)
				e[1].Adornee, e[1].FillColor, e[1].OutlineColor = c, colr, colr
				e[2].Adornee, e[3].TextColor3 = hr, colr
				e[3].Text = pl.DisplayName .. (r and string.format(" %.0f", (hr.Position - r.Position).Magnitude) or "")
			end
		end
	end
	feature{ kind = "page", id = "hud", tab = "显" }
	feature{ kind = "tick", sig = "render", tick = hudRender, init = hudInit, off = function() for pl in pairs(esp) do espDrop(pl) end end }
	feature{ key = "stats", save = "stats", def = true, label = "数据条" }
	feature{ key = "arrow", save = "arrow", def = true, label = "速度箭头" }
	feature{ key = "esp", save = "esp", def = true, label = "玩家 ESP", w = 1 }
end

do -- ═════════ 志: 统一长时录制 / 25MB 自动切片 / 诊断打包 ═════════
	local SLICE_KB = 24000 -- 24000 KiB = 24,576,000 B, 严格低于 25MB (25,000,000 B 与 25 MiB) 上传上限
	local count, written, sliceIdx, inited, lastCfg, lastDump = 0, 0, 0, false, nil, {}
	local function readLog()
		if not (isfile and readfile) then return "" end
		local okr, cur = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or "" end)
		return okr and type(cur) == "string" and cur or ""
	end
	local function sliceCap()
		local kb = nn(S.logmax)
		return if kb > 0 then kb * 1024 elseif F.logslice then SLICE_KB * 1024 else 0
	end
	local function nextSliceName()
		local n = sliceIdx + 1
		if isfile then while n < 10000 and isfile(string.format("Selfblox_log_%03d.txt", n)) do n += 1 end end
		sliceIdx = n
		return string.format("Selfblox_log_%03d.txt", n)
	end
	local function writeLog(txt, reset)
		if not reset and appendfile and pcall(appendfile, LOGFILE, txt) then written += #txt; return true end
		if not writefile then return false end
		local bodyTxt = reset and txt or (readLog() .. txt)
		if pcall(writefile, LOGFILE, bodyTxt) then written = #bodyTxt; return true end
		return false
	end
	local function archiveOversized(cur, cap) -- 把启动前已超限的旧日志按行切进多片, 每片 <= cap
		if not writefile then return false end
		local pos, len, made = 1, #cur, false
		while pos <= len do
			local stop = math.min(pos + cap - 1, len)
			if stop < len then
				local revNL = cur:sub(pos, stop):match("^.*()\n")
				if revNL and revNL > 1 then stop = pos + revNL - 1 end
			end
			if not pcall(writefile, nextSliceName(), cur:sub(pos, stop)) then return false end
			made = true; pos = stop + 1
		end
		return made
	end
	local function archiveLog(cur, cap, note)
		if writefile and type(cur) == "string" and #cur > 0 then
			local ok = if cap > 0 and #cur > cap then archiveOversized(cur, cap) else pcall(writefile, nextSliceName(), cur)
			if not ok then pcall(writefile, PREVLOG, cur) end
		end
		lastCfg = nil; table.clear(lastDump)
		writeLog(`---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ({note}) ----\n`, true)
	end
	local function initLog()
		if inited then return end
		inited = true
		local cur = readLog()
		written = #cur
		local cap = sliceCap()
		if cap > 0 and #cur >= cap then archiveLog(cur, cap, "已满自动切片")
		else writeLog(`---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ----\n`, false) end
	end
	local function logTick() -- 每 S.logint 秒一轮 (清单的 loop 每轮 pcall: 某个页的状态函数 / 序列化 / 写盘抛错, 记录也不会永久停)
		initLog()
		local L = { `[{clock(true)}] #{count}` }
		local cfg = Http:JSONEncode(saved)
		if cfg ~= lastCfg then L[#L + 1] = `配置 {cfg}`; lastCfg = cfg end -- 配置不变不重复刷进长时日志
		for _, line in ipairs(pageInfos()) do L[#L + 1] = line end
		if F.logdetail then
			for _, k in ipairs(dumpKeys()) do
				local ok, lines, sig = pcall(DUMP[k], true)
				if not ok then
					L[#L + 1] = `-- {k} dump 报错: {tostring(lines)}`
				elseif #lines > 0 then
					local key = sig or table.concat(lines, "\n")
					if k == "plane" or key ~= lastDump[k] then
						lastDump[k] = key
						L[#L + 1] = `-- {k} dump`
						for _, x in ipairs(lines) do L[#L + 1] = "  " .. tostring(x) end
					end
				end
			end
		end
		local txt = `{table.concat(L, "\n")}\n`
		local cap = sliceCap()
		if cap > 0 and written > 0 and written + #txt > cap then -- 满片前先归档为 Selfblox_log_001.txt... 再续写新卷
			local cur = ""
			if isfile and readfile then
				local okr, s = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or "" end)
				if okr and type(s) == "string" then cur = s end
			end
			archiveLog(cur, cap, `第 {sliceIdx + 1} 片续卷`)
		end
		if not writeLog(txt, false) then say("log_status", "写盘失败 (缺 writefile/appendfile)"); return end
		count += 1
		local lim = if cap > 0 then `{math.floor(cap / 1024)}KB` else "不限"
		local sl = if sliceIdx > 0 then `已切{sliceIdx}片 · ` else ""
		say("log_status", `#{count} · {math.floor(written / 1024)}KB / {lim} · {sl}{(if F.logdetail then "明细" else "简略")}`)
	end
	feature{ kind = "page", id = "log", tab = "志" }
	feature{ kind = "text", key = "log_status", label = `开 录制 后持续追加 {LOGFILE} (默认24MB自动切片)` }
	feature{ kind = "btn", label = "诊断打包 (快照→剪贴板)", w = 1, fn = function() if dumpNow then dumpNow() end end }
	feature{ kind = "num", key = "logint", def = 2, label = "间隔s" }
	feature{ kind = "num", key = "logmax", def = 0, label = "上限KB(0自动)" }
	feature{ key = "rec", save = "rec", label = "录制", loop = logTick, every = function() return math.max(0.2, nn(S.logint)) end,
		onerr = function(err) say("log_status", `记录出错 (下一轮再试): {tostring(err)}`) end }
	feature{ key = "logdetail", save = "logdetail", label = "录明细", set = function(v) if v then table.clear(lastDump) end end }
	feature{ key = "logslice", save = "logslice", def = true, label = "25MB切片", w = 1 }
end

do -- ═════════ 机: Wing It 全录 (全量 Remote 收发 / 机体结构 / UI 实时读数 / GC 气动表) ═════════
	local WING_REMOTES = { "planenet", "plane", "blueprint", "cargo", "runner", "weapon", "raid", "war", "boss", "crash", "rearm", "qops", "admin", "playerstats" }
	local WING_PARTS = { "wing", "tailplane", "fin", "canard", "cockpit", "fuselage", "intake", "engine", "fuel", "pylon", "cone", "coupler", "aileron", "rudder", "elevator", "flap", "propeller", "rotor", "stabilizer" }
	local GC_KEYS = { "thrust", "stall", "lift", "drag", "canard", "airspeed", "aoa", "gforce", "wing", "flap", "aileron", "elevator", "rudder", "fuel", "planenet", "blueprint", "rearm", "climb", "mach", "ryanj", "mass", "centre", "center", "tailarea", "tiptwist", "sweep", "span", "taper", "flaptravel", "incidence", "tailplane", "airbrake", "altitude", "tanks", "controls", "wings", "chord", "dihedral", "engine", "throttle", "balance", "maxthrust", "isp", "bypass", "afterburner", "drythrust", "wetthrust", "fuelburn", "airdensity", "cd0", "clmax", "stallangle", "wingarea", "aspectratio", "loadfactor", "maxg", "maxspeed", "gimbal", "vector" }
	local planes, remotes, sent, got, sentIdx, gotIdx, hooked, watchConns, gcSeen = {}, {}, {}, {}, {}, {}, setmetatable({}, { __mode = "k" }), {}, {}
	ownTbl[WING_PARTS], ownTbl[GC_KEYS], ownTbl[planes], ownTbl[remotes], ownTbl[sent], ownTbl[got], ownTbl[sentIdx], ownTbl[gotIdx], ownTbl[gcSeen] = true, true, true, true, true, true, true, true, true
	local CAP, rev, scanVer, logRev, logScan, scanAt, lastRescanAt, lastRemN, lastEnv, lastEnvS, lastPS, lastUS, wsN, hadLoading, needRescan = 2000, 0, 0, 0, -1, nil, 0, -1, {}, "", "", "", -1, false, false
	local function isRemote(d) return d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") end
	local function wantRemote(d) return F.pall or hint(d:GetFullName(), WING_REMOTES) ~= nil end
	local function args(a) local o = {}; for i = 1, a.n do local ok, s = pcall(fmt, a[i], 0, 8000); o[i] = ok and s or tostring(a[i]) end; return table.concat(o, ", ") end
	local function keyOf(a)
		local v = a[1]
		if typeof(v) == "Instance" then return v:GetFullName()
		elseif type(v) == "string" then return v:sub(1, 40)
		elseif type(v) == "boolean" then return tostring(v) end
		return ""
	end
	local function push(log, idxMap, k, s) -- 按 (Remote, 目标/首参) 折叠: 高频 PlaneNet.State 多机交错也不占满 CAP
		rev += 1
		local e = idxMap[k]
		if e then e.n, e.t1, e.s1, e.rev = e.n + 1, clock(true), s, rev; return end
		local t = clock(true)
		e = { k = k, n = 1, t0 = t, t1 = t, s0 = s, s1 = s, rev = rev }
		log[#log + 1] = e
		idxMap[k] = e
		if #log > CAP then
			local old = table.remove(log, 1)
			if old then idxMap[old.k] = nil end
		end
	end
	local function tot(log) local n = 0; for _, e in ipairs(log) do n += e.n end; return n end
	local function fmtEntry(e, o)
		o[#o + 1] = `  {(e.n > 1 and e.t0 .. "→" .. e.t1 .. " ×" .. e.n .. " " or e.t0 .. " ")}{e.s0}`
		if e.n > 1 and e.s1 ~= e.s0 then o[#o + 1] = `      末 {e.s1}` end
	end
	local function attachRemote(r)
		if not F.watch or hooked[r] then return end
		if (r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent")) and wantRemote(r) then
			hooked[r] = true
			watchConns[#watchConns + 1] = r.OnClientEvent:Connect(function(...)
				local a = table.pack(...)
				pcall(function() local p = r:GetFullName(); push(got, gotIdx, `{p} <- {keyOf(a)}`, `{p} <- {args(a)}`) end)
			end)
		end
	end
	local function setWatch(v)
		for _, c in ipairs(watchConns) do c:Disconnect() end
		table.clear(watchConns)
		table.clear(hooked)
		if not v then return end
		for _, r in ipairs(remotes) do attachRemote(r) end
	end
	local function setSpy(v)
		if v then
			if not ncAdd("plane", { FireServer = true, InvokeServer = true }, function(self, m, ...)
				if not F.spy then return end
				local a = table.pack(...)
				pcall(function()
					if wantRemote(self) then
						local p = self:GetFullName()
						if p:find("Design", 1, true) or p:find("CargoRemote", 1, true) then needRescan = true end
						push(sent, sentIdx, `{p}:{m} {keyOf(a)}`, `{p}:{m} {args(a)}`)
					end
				end)
			end) then
				toast("执行器没有 hookmetamethod")
				return false
			end
		else
			ncDel("plane")
		end
		return true
	end
	local function inspectPlane(m, tag)
		local p = { model = m, path = m:GetFullName(), tag = tag, parts = 0, mass = 0, wings = 0, seat = false, occ = nil, mine = false, counts = {}, attrs = {}, vals = {}, remotes = {}, ref = nil }
		for k, v in pairs(m:GetAttributes()) do
			p.attrs[#p.attrs + 1] = `{k}={fmt(v)}`
			if (k:lower():find("owner", 1, true) or k:lower():find("pilot", 1, true)) and (v == me or v == me.Name or v == me.UserId) then p.mine = true end
		end
		table.sort(p.attrs)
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
				if not d.Anchored then p.mass += nn(d.AssemblyMass) end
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
		needRescan = false
		local pg = me:FindFirstChildOfClass("PlayerGui")
		hadLoading = (pg and pg:FindFirstChild("LoadingScreen") ~= nil) or false
		if F.watch then setWatch(true) end
		say("plane_status", `Wing It · 机 {#planes} · Remote {#remotes} · 发 {tot(sent)}/{#sent}组 收 {tot(got)}/{#got}组`)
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
	local function envKey(s) return s:match("^%s*([^(:]+)") end -- 行首标签: Workspace / RS.PlaneBuilder脚本 / 玩家属性 …
	local function uiSummary()
		local pg = me:FindFirstChildOfClass("PlayerGui")
		if not pg then return {} end
		local out = {}
		for _, rootGui in ipairs(pg:GetChildren()) do
			if rootGui.Name ~= "KeyStore" and rootGui.Name ~= "PhoneGame" and rootGui.Name ~= "LoadingScreen" and (not rootGui:IsA("ScreenGui") or rootGui.Enabled) then
				for _, d in ipairs(rootGui:GetDescendants()) do
					if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
						local tx = d.Text
						if type(tx) == "string" and #tx > 0 and #tx <= 120 then
							local full = d:GetFullName()
							if not full:find("Tiles.", 1, true) and not full:find("EngineCatalogue", 1, true) then
								out[#out + 1] = `  {full:gsub("^.*PlayerGui%.", "")} = "{tx:gsub("\n", " ")}"`
							end
						end
					end
				end
			end
		end
		table.sort(out)
		if #out > 150 then local n = #out; while #out > 150 do table.remove(out) end; out[#out + 1] = `  …UI 读数共 {n} 条(已截留前 150)` end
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
	-- 真机 2026-12-04 10:17 的日志 (Selfblox_log-2.txt, 脚本 26.12.3.1.128, 178 轮) 判了「直接写存档带出去的表」那一版的错:
	--   · 存档带出去的 state 每次都是新表 (同表 0 / 换表 27), 往里写没有用: 推力开着 (30, 后来 9000) 存档速度 342.2 → 340.0 → 338.6 照旧;
	--     无限油开着质量照样 9984 → 9622 烧到空 (levels 归 0), 之后一路滑翔减速 515 → 129。
	--   · levels 不是油量, 是各发动机组的供油/功率: 跟着油门走 (1.1 / 0.7955), 油烧光后归 0。
	--   · 油量在各油箱表里: 存档里 tanks.<油箱> = {余量, 容量}; 余量每 4 秒少一截 (54.5 → 52 → 49.74 …), 容量不变 (216.86 / 1457.9 / 3720.61)。
	--   · 余量在存档里被舍到两位小数, 按值找活表要 ±0.005, 不能用全等。
	-- 真机 2026-12-04 11:11 的日志 (Selfblox_log-3.txt, 245 轮, 8 次扫描) 判了「按值在 GC 里找活表」那一版的错:
	--   · 每次扫描都是「状态候选 0, 油箱命中 0 处 (容量表 0)」, 121 个「飞行增强」段全是 活表=无; 245 轮里有 123 轮 dump 整段报错 (cands 是 nil 时 #cands 炸)。
	--   · 当时把原因归给「这个执行器的 getgc(false) 不给表」。这个判断没有证据: 下一份日志两份列表合起来有 15.5–23.4 万张表, 但没分开数, 判不了表在不在 getgc(false) 里;
	--     log-3 那 8 次扫描全 0 的原因仍然不明 (v3 的源码没有进仓库, 没法比对)。这一版仍然两份都扫, 并把两份列表各自的表数分开写进结论行。
	-- 真机 2026-12-04 02:18 的日志 (Selfblox_log-4.txt, 脚本 26.12.4.1.128, 510 轮, 7 次扫描, dump 0 次报错) 判了上一版 (26.12.4.1.128) 的对错:
	--   · 无限油成了: 打开 2 秒后 tanks.wing:2 从 87.81 回到 216.86/216.86, wing:1 从 971.43 回到 2399.05/2399.08, 之后 7 分钟满油门一直满着;
	--     质量从 13179.2 跳到 17078.9 后一直平着 (不烧油了), 油写入 37326 次。油箱表里的 liquid 是模拟器真读的输入 (第 7 次扫描钉上登记项 g / k 之后才完全平住)。
	--   · 推力没成: 打开前后存档速度的斜率没变 (开之前 +10.3/秒, 开之后 +10.4/秒), 11045 次写入全被游戏每帧覆盖 —— 活表里的速度只比存档快 5～8 (一帧的量)。
	--     后来速度涨到 700 是玩家开了自动驾驶 (autopilot.speed=375.66, power="set", 高度目标 20700), 跟推力无关; 那一段轮次时间戳只走了 92 秒而游戏时钟走了 678 秒,
	--     同一份日志里设备时钟在两次会话之间倒退了约 9 小时 (横幅 11:11:58 → 02:18:06), 所以更可能是设备时钟在会话中途被往回拨了约 586 秒, 不是游戏的时间加速。
	--   · 响应没成: 活表里角速度绑不上 (存档的 w 是世界系取反, 表里的 omega 对不上), 角写入 0 次。
	--   · 改平没成: 按住的 8 秒里坡度从 51.6° 走到 76.6°, 写进 rotation 的值同样被覆盖。
	--   ⟹ 位置/速度/姿态对得上存档的那几张表是模拟器的输出 (镜像), 不是输入; 输入在别处:
	--     日志里有一张时钟对得上存档的表: alpha beta p q r bank pitch heading speed climb load inputRoll inputPitch inputYaw flap altitude x z time ——
	--     飞行模型自己的状态表 (下称「气动表」), speed / bank / p q r 才是模拟器一步步积分的量。
	-- 这一版: 认领全部会动的候选 (不再只认第一张); 另按「时钟对得上 + 气动键齐全 + 高度 / 速度 / xz 之一对得上」认气动表;
	--   推力 (开关或按住, 都不看油门) 写 速度向量 和 气动表.speed; 翻滚/改平写 姿态 和 气动表.bank (坡度按实测校准符号和单位); 响应放大 omega 和 p q r 的帧间增量。
	--   翻滚只写这两处: 游戏自己的 inputRoll / roll 符号没法校准, 猜错会把校准好的坡度那一路抵消掉, 所以不碰。
	--   存档那一刻把跟存档对不上的活表丢掉 (换飞机/重生后不用等 clear)。
	-- 真机 2026-12-04 03:53 的日志 (Selfblox_log-5.txt, 脚本 26.12.4.2.129, 80 轮, 飞机 Trainer copy) 判了上一版的对错:
	--   · 无限油没成: 这架飞机的油箱在存档里是 section:4={14716.93, 0}、wing:2={170.44, 0} —— 第二个数是 0, 上一版拿它当容量, 于是整架飞机没有一个油箱算数,
	--     连扫描都没触发 (扫描 0 / 钉 0 / 写油 0), 油照烧 (14716.93 → 14284.93)。第二个数不是容量: 旧日志里 wing:4={3.59, 0} 也一直在烧。
	--     它是氧化剂存量 (活表里 liquid / liquidCapacity / oxidiser / oxidiserCapacity 四个字段), 容量只在油箱表自己的 liquidCapacity 里。
	--   · 加速 / 翻滚 / 改平没反应: 主人是在起飞前按的, 那时还没有第一次存档; 活表只在存档那一刻按值找得到, 之后没有任何飞行开关开着, 所以一次都没扫 (扫描 0)。
	-- 这一版: 油箱按结构认 —— 表里同时有 liquid 和 liquidCapacity 就是油箱表, 各自钉到自己的容量; liquid 对得上存档里某个油箱的数才算本机 (存档舍到两位小数),
	--   对不上时退一步看表的 key 是不是存档里的油箱名 (空油箱只能靠名字); 登记项 {g 余量, k 比例, n 名字, t 油箱表} 指向已认领的油箱表时, g 钉到容量、k 钉到 1。
	--   不再按「存档里的第二个数」找表, 也不再把它当钉的目标。没认上的油箱表把 key / liquid / oxidiser / mixture / system 打进备注, 下一份日志能直接看到。
	--   加按住「▼ 减速」(和加速同一个力度, 减到 0 为止); 按过飞行按钮后哪怕已经松开, 下一次存档也会把活表找好, 没认领时按下会提示要等存档。
	local snap, liveT, cands, liveOf, candsAt = nil, {}, nil, {}, 0 -- 最近一次存档带出去的表 (只读参照) / 验过「值自己会动」的活表 { { t = 表, b = 绑定, src = "位置"|"运动"|"气动" } } / 刚找到还没验的候选 / 活表去重 / 候选找到的时刻
	local fuel = {} -- 钉住的油箱余量: { t 表, k 键, n 名字, g 目标, tank 存档里的油箱名, kind liquid/oxidiser/g/k }
	local notes = {} -- 认领结果: 下一次 dump 打出来就清
	local scanN, lastFind, fails, wrV, wrS, wrR, wrB, wrA, wrF = 0, -1e9, 0, 0, 0, 0, 0, 0, 0
	local armed = false -- 刚按过飞行按钮 (哪怕已经松开): 下一次存档顺手把活表找好
	local THRUST_MAX = 3000 -- 推力上限: 3000 格/秒² 再大没有意义, 阻力也封不住
	local STATE_NUM = { "x", "y", "z", "vx", "vy", "vz", "wx", "wy", "wz", "clock" }
	local DKEYS = { "tanks", "airborne", "flapStage", "gearDown", "twister", "afloat", "throttle", "levels", "airbrakes", "clock" } -- 存档 state 的门面键: 活表键名不同也能靠它认出来
	local FMKEYS = { p = true, q = true, r = true, alpha = true, beta = true, bank = true, heading = true, speed = true } -- 气动表的数字键: 八个里至少五个才当它是飞行模型
	local sumNote -- 最近一次扫描的结论行 (dump 先打它, 细节在 notes 里)
	local lastScan = -1e9 -- 两次全量扫描至少隔 2 秒: 反复开关 / 按住按钮会把 lastFind 清零, 不能让它们连着扫
	local resetWhy = "首扫" -- 下一次扫描的触发原因 (首扫 / 开关 / clear / resume / 换表), 扫完清掉, 之后都算「到点」
	ownTbl[FMKEYS], ownTbl[liveT], ownTbl[liveOf] = true, true, true
	local function near(a, b) return math.abs(a - b) <= 1e-6 * (1 + math.abs(b)) end -- 活表里的数可能是 float32 来的, 不能只认全等
	local function vecPos(v, s) -- Vector3 / CFrame 的位置是不是存档那个位置: 是 1, 不是 0
		local t = typeof(v)
		if (t == "Vector3" or t == "CFrame") and near(v.X, s.x) and near(v.Y, s.y) and near(v.Z, s.z) then return 1 end
		return 0
	end
	local function geoAtt(r, px, py, pz) -- 存档姿态 (三列: 右/上/后) + 位置 → 坡度 (右翼高为正), 俯仰 (机头高为正); 星球在原点, 当地铅垂线 = 位置方向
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
	local function calib(b, t, gb, gp, why) -- 气动表的 bank 按实测坡度校准: bank = bankK × 坡度 (右翼高为正); 反号或差 1.5 倍才改 (原来的假设错了); 大坡度小俯仰时测得准, 持续修正
		if not b.bank or not gb or math.abs(gb) < 0.05 or math.abs(gb) > 2 or (gp and math.abs(gp) > 1) then return end -- 坡度太小测不准; 机头快竖起来时欧拉角没定义; 接近倒飞 (±π) 时 bank 可能回绕成反号, 不拿来校准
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
	local function flightOn() return F.pthrust or F.paccel or F.pdecel or F.presp or F.plevel or F.prollL or F.prollR or F.pfuel end
	local function needLive() return F.pthrust or F.paccel or F.pdecel or F.presp or F.plevel or F.prollL or F.prollR end
	local function isState(o) -- 存档参数里那张表的形状: 油量/油箱/姿态是表, 位置/线速度/角速度/时钟是数字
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
		if b.vk then s[b.vk] = Vector3.new(x, y, z) else s[b[1]], s[b[2]], s[b[3]] = x, y, z end
	end
	local function tri(o, n1, n2, n3, x, y, z, cfOk) -- 三个数字键 (值全等), 或唯一一个分量对得上的 Vector3 键 (位置也接受 CFrame), 再不行就找三个各自只出现一次的值对得上的数字键; 有歧义就不绑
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
		if vn == 1 then return { vk = vk } end -- 有 Vector3 就先认它: 姿态 CFrame 的位置常常也是飞机位置, 两个都算就会「有歧义」绑不上
		if vn == 0 and cn == 1 then return { vk = ck } end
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
	local function bindRot(o, sr) -- 姿态: 九个数字的表 (列: 右/上/后), 或 CFrame (右 = X 轴, 上 = Y 轴, 后 = -Z 轴); 只能有一个对得上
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
		if not b.ang then -- 角速度只给「响应」用: 存档的 w 是世界系取反, 名字对不上就找唯一一个分量都等于 -w 的 Vector3 键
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
	local function pin(t, k, n, g, tank, kind)
		if table.isfrozen and table.isfrozen(t) then return end
		for _, e in ipairs(fuel) do if e.t == t and e.k == k then return end end
		fuel[#fuel + 1] = { t = t, k = k, n = n, g = g, tank = tank, kind = kind }
	end
	local function bstr(b) -- 绑定 → 短字 (备注用; 给界面看的 bname 在后面)
		if not b then return "-" end
		if b.vk then return `V:{tostring(b.vk)}` end
		if b.rk then return `表9:{tostring(b.rk)}` end
		return table.concat(b, "/")
	end
	local function gcFind(s, outer, why) -- 存档那一刻在 GC 里找: 状态表 (位置或时钟对得上, 速度/角速度/姿态再逐项对) 和油箱表 (按 liquid / liquidCapacity 这两个字段认, 再用存档里的 liquid 对上号)
		scanN += 1
		lastFind, lastScan = os.clock(), os.clock()
		if #notes > 24 then table.clear(notes) end
		local lists, nFalse, nTrue = {}, 0, 0
		for i = 1, 2 do -- 执行器对 getgc 的参数约定不统一 (log-3 只扫 false 时一张表都没找到, 原因不明), 两份都扫, 按身份去重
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
			if type(k) == "string" then tankName[k] = true end
			if type(t) == "table" and type(t[1]) == "number" then tk[#tk + 1] = { k = k, amt = t[1] } end -- 存档的油箱 = {liquid, 氧化剂}: 容量不在存档里, 在油箱表自己的 liquidCapacity
		end
		cands = {}
		local hits, seen = 0, {}
		local nT, nF, nU, nH, nB, nZ, nDup, nFrz, nSkip, nSt, nTk, nFace, nPos, nMot, nAer, nTkT, nLink, nReg = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		local linked, tankL, reg, unl = {}, {}, {}, {} -- 认领到的油箱表 → 存档里的油箱名 / 它们的列表 / 登记项 {g, k, n, t} / 没认上的油箱表

		local sv = math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
		local mvOn = sv > 1 -- 速度不是 0 才按「速度 + 姿态」找表 (0 到处都是, 认谁都不对)
		local r1, r5, r9 = s.r[1], s.r[5], s.r[9] -- 姿态只比 RightVector.X / UpVector.Y / LookVector.Z 三个分量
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
							if rawget(o, "clock") == s.clock then ck = "clock" end -- 时钟键优先; 别的键名只在时钟不是 0 且按值找 (0 到处都有, 认谁都不对); 多个键都等于时钟时只认叫 clock / time 的
							local kx, ky, kz, pv, tn, cnt, fm, mv, mr = nil, nil, nil, 0, nil, 0, 0, nil, nil
							for k, v in next, o do
								cnt += 1
								local tv = type(v)
								if tv == "number" then
									if FMKEYS[k] then fm += 1 end
									if not kx and near(v, s.x) then kx = k elseif not ky and near(v, s.y) then ky = k elseif not kz and near(v, s.z) then kz = k end
									if not ck and s.clock ~= 0 and near(v, s.clock) then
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
							if type(lq) == "number" and type(lc) == "number" then -- 油箱表: 自己的 liquid / liquidCapacity 就是油量和容量 (存档里没有容量)
								nTkT += 1
								local hit, d = nil, 1
								for i = 1, #tk do
									if tk[i].amt > 0 then
										local dd = math.abs(lq - tk[i].amt)
										if dd <= 0.0051 then hit = tk[i]; break end -- 存档里的 liquid 舍到两位小数
										if dd / tk[i].amt < d then d = dd / tk[i].amt end
									end
								end
								local tkey = rawget(o, "key")
								if not hit and type(tkey) == "string" and tankName[tkey] then hit = { k = tkey, amt = 0 } end -- 量对不上 (空油箱) 时看名字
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
			if nm and not e.frz then
				local lc, lq = rawget(e.t, "liquidCapacity"), rawget(e.t, "liquid")
				if type(lc) == "number" and lc > 0 and type(lq) == "number" and math.abs(e.g - lq) <= 0.01 + 1e-3 * lc then
					pin(e.o, "g", `油箱.{nm}.g`, lc, nm, "g")
					if type(e.k) == "number" and e.k >= 0 and e.k <= 1 and math.abs(e.k - lq / lc) <= 1e-3 then pin(e.o, "k", `油箱.{nm}.k`, 1, nm, "k") end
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
	local function ours(e, s) -- 存档这一刻这张活表还是不是本机的: 时钟 / 位置 / 速度+姿态 有一项对得上就算 (留 0.1 秒飞行的余量: 存档和表不一定同一帧取样; 换飞机后差的是几秒)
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
			snap = s
			if #liveT > 0 then -- 存档这一刻跟存档对不上的活表: 换飞机 / 重生过了, 丢掉, 下一次存档立刻重找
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
			local unc = 0 -- 存档里有油、却没有哪颗 liquid 钉子对得上的油箱数 (容量不在存档里, 只能看钉子)
			if F.pfuel then
				for k, t in pairs(s.tanks) do
					if type(t) == "table" and type(t[1]) == "number" and t[1] > 0 then
						local ok = false
						for _, e in ipairs(fuel) do
							if e.tank == k and e.kind == "liquid" then
								local v = e.t[e.k]
								if type(v) == "number" and math.abs(v - t[1]) <= 0.01 + 0.02 * math.max(v, t[1]) then ok = true; break end
							end
						end
						if not ok then unc += 1 end
					end
				end
			end
			local want = needLive() or armed -- 刚按过飞行按钮 (哪怕已经松开): 这一次存档顺手把活表找好
			if (not want or #liveT > 0) and (not F.pfuel or unc == 0) then fails = 0 end
			if os.clock() - lastFind > 5 + math.min(fails, 6) * 30 and os.clock() - lastScan > 2 and ((want and #liveT == 0) or (F.pfuel and unc > 0)) then
				fails += 1
				armed = false
				local ok, err = pcall(gcFind, s, c, resetWhy or "到点")
				if not ok then sumNote = `认领#{scanN}: 出错 {tostring(err)}` end
			end
		elseif b == "clear" or b == "resume" then -- 这一趟飞行结束或要换新表: 旧表和钉住的油量一起作废
			snap, cands, fails, lastFind, resetWhy = nil, nil, 0, -1e9, b
			table.clear(liveT); table.clear(liveOf); table.clear(fuel)
		end
	end
	local function setFlight(v) -- 开关和按住按钮共用: 第一个按下时挂上存档钩子, 最后一个松开时撤掉 (手里的表留着, 再打开立刻能用)
		if v then
			if not ncAdd("pflight", { InvokeServer = true }, onInvoke) then toast("执行器没有 hookmetamethod"); return false end
			fails, lastFind, resetWhy = 0, -1e9, "开关" -- 下一次存档立刻找一次
			if needLive() then -- 活表只在存档那一刻按值找得到: 没认领时按住没反应, 得让主人知道要等
				if #liveT == 0 and not cands then toast("活表还没认领: 下一次存档 (最多 5 秒) 时扫描, 按住别松") end -- 候选还在等「值自己动起来」的不算
				armed = true
			end
		elseif not flightOn() and not armed then
			ncDel("pflight")
		end
		return true
	end
	local function fuelTick()
		for i = #fuel, 1, -1 do
			local e = fuel[i]
			local v = e.t[e.k]
			if type(v) ~= "number" then table.remove(fuel, i)
			elseif v < e.g then e.t[e.k] = e.g; wrF += 1
			elseif v > e.g and e.g > 1 then e.g = v end -- 加注到目标以上: 目标跟着见过的最大走
		end
	end
	local function bname(b) -- 绑定 → 一行字
		if not b then return "无" end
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
	local function rotAtt(e, snap) -- 活表姿态 + 当地铅垂线 → 坡度 (右翼高为正), 俯仰 (机头高为正); 没姿态或没位置就返回 nil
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
	local function turn(s, b, th) -- 绕机头轴转 th 弧度 (正 = 右滚, 顺时针): 右' = 右·cos − 上·sin, 上' = 上·cos + 右·sin
		if b.vk then s[b.vk] = s[b.vk] * CFrame.Angles(0, 0, -th); return end
		local r, c, sn = s[b.rk], math.cos(th), math.sin(th)
		local rx, ry, rz, ux, uy, uz = r[1], r[4], r[7], r[2], r[5], r[8]
		r[1], r[4], r[7] = rx * c - ux * sn, ry * c - uy * sn, rz * c - uz * sn
		r[2], r[5], r[8] = ux * c + rx * sn, uy * c + ry * sn, uz * c + rz * sn
	end
	local function assist(dt)
		if cands then -- 候选要等它的值自己动起来 (拷贝不会) 才认领; 2 秒还没动的丢掉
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
		if #liveT == 0 then
			if F.pfuel then fuelTick() end
			return
		end
		local sgn = (F.pthrust or F.paccel) and 1 or 0 -- 推力开关 / 按住加速
		if F.pdecel then sgn -= 1 end -- 按住减速: 反向, 减到 0 为止 (两个一起按 = 不动)
		local dir = (F.prollR and 1 or 0) - (F.prollL and 1 or 0) -- +1 右滚 (顺时针), -1 左滚 (逆时针)
		local str = math.clamp(nn(S.pthrust), 0, THRUST_MAX)
		local rate = math.clamp(nn(S.proll), 5, 720) * math.pi / 180 * dt -- 翻滚: 这一帧转多少弧度
		local resp = F.presp and math.clamp(nn(S.presp), 1, 1.9) - 1 or 0
		local air = not snap or snap.airborne ~= false -- 气动表没有 airborne, 拿存档的
		local gb, gp -- 先拿一张带姿态的镜像把坡度算出来, 给气动表的 bank 校准符号和单位: 优先位置表; 相机表的姿态不是飞机的, 不用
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
		for i = 1, #liveT do
			local e = liveT[i]
			local s, b = e.t, e.b
			if e.src == "气动" then
				if b.bank and gb then calib(b, s, gb, gp, "气动表校准") end
				if air then -- 在地面上不推不滚 (跟三维表那一路一样)
					if sgn ~= 0 and b.spd then
						local v = rawget(s, b.spd)
						if type(v) == "number" then
							local nv = v + sgn * str * dt * b.spdK
							s[b.spd] = nv > 0 and nv or 0; wrS += 1
						end
					end
					if b.bank then
						if dir ~= 0 then
							local v = rawget(s, b.bank)
							if type(v) == "number" then s[b.bank] = v - dir * rate * b.bankK; wrB += 1 end
						end
						if F.plevel then
							local v = rawget(s, b.bank)
							if type(v) == "number" and v ~= 0 then s[b.bank] = v - v * math.min(1, 2.5 * dt); wrB += 1 end
						end
					end
				end
				if resp > 0 and b.pqr then
					local p, q, r = rawget(s, b.pqr[1]), rawget(s, b.pqr[2]), rawget(s, b.pqr[3])
					if type(p) == "number" and type(q) == "number" and type(r) == "number" then
						local pw = e.pw
						if pw then -- 放大这一帧相对上一帧的增量 (跟 omega 那一路一样: 记的是写完的值, 放大的是游戏自己那一份)
							p, q, r = p + (p - pw[1]) * resp, q + (q - pw[2]) * resp, r + (r - pw[3]) * resp
							s[b.pqr[1]], s[b.pqr[2]], s[b.pqr[3]] = p, q, r
							wrA += 1
						end
						e.pw = { p, q, r }
					end
				else e.pw = nil end
			elseif not b.cam then -- 三维表: 相机表不碰; 绑上速度/姿态才写
				if rawget(s, "airborne") ~= false then
					if sgn ~= 0 and b.vel then
						local x, y, z = get3(s, b.vel)
						local sp = math.sqrt(x * x + y * y + z * z)
						if sp > 1 then
							local a = 1 + sgn * str * dt / sp -- 沿现在的速度方向加 (减速时减) str·dt, 减到 0 为止 (不看油门: v4 跟着油门走, 油门 0 时等于没开)
							if a < 0 then a = 0 end
							set3(s, b.vel, x * a, y * a, z * a)
							wrV += 1
						end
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
					if b.rot and (dir ~= 0 or (F.plevel and gb and gp and math.abs(gp) < 1.5)) then
						turn(s, b.rot, dir ~= 0 and dir * rate or math.clamp(gb * 2.5 * dt, -0.2, 0.2))
						wrR += 1
					end
				end
			end
		end
		if F.pfuel then fuelTick() end
	end
	local function planeLines(forLog)
		local pg = me:FindFirstChildOfClass("PlayerGui")
		local loadingGone = hadLoading and not (pg and pg:FindFirstChild("LoadingScreen"))
		if not forLog or scanVer == 0 or needRescan or loadingGone or (#workspace:GetChildren() ~= wsN) or (os.clock() - lastRescanAt >= 15) then
			scan()
		end
		local L = {}
		if not forLog or logScan ~= scanVer then
			local envL = envSummary()
			local envS = table.concat(envL, "\n")
			local pL = {}
			for _, p in ipairs(planes) do
				local pos, vel = p.ref and fmt(p.ref.Position) or "?", p.ref and string.format("%.1f", p.ref.AssemblyLinearVelocity.Magnitude) or "?"
				pL[#pL + 1] = `  [{p.tag}] {p.path}{(p.mine and " ★我" or "")} | 件:{p.parts} 翼:{p.wings} 质量:{string.format("%.0f", p.mass)} 位置:{pos} 速:{vel}{(p.occ and " 乘员:" .. p.occ.Name or "")}`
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
			local uiS = table.concat(uiL, "\n")
			local gcL = if F.pgc then gcProbe(if forLog then gcSeen else nil) else {}
			local chg = (not forLog) or (envS ~= lastEnvS) or (pS ~= lastPS) or (#remotes ~= lastRemN) or (uiS ~= lastUS) or (#gcL > 0)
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
				if #uiL > 0 and (not forLog or uiS ~= lastUS) then
					L[#L + 1] = `-- Wing It 界面读数 ({#uiL})`
					for _, x in ipairs(uiL) do L[#L + 1] = x end
					lastUS = uiS
				end
				if #gcL > 0 then L[#L + 1] = `-- GC 气动/配置表 ({#gcL})`; for _, x in ipairs(gcL) do L[#L + 1] = x end end
			end
			if forLog then logScan = scanVer end
		end
		if not forLog then
			L[#L + 1] = `-- 发 {tot(sent)} 条 / {#sent} 组 (上限 {CAP} 组; 按 Remote+目标 折叠)`
			for _, e in ipairs(sent) do fmtEntry(e, L) end
			L[#L + 1] = `-- 收 {tot(got)} 条 / {#got} 组`
			for _, e in ipairs(got) do fmtEntry(e, L) end
		else
			local maxR, ds, dg = logRev, {}, {}
			for _, e in ipairs(sent) do if e.rev > logRev then fmtEntry(e, ds); if e.rev > maxR then maxR = e.rev end end end
			for _, e in ipairs(got) do if e.rev > logRev then fmtEntry(e, dg); if e.rev > maxR then maxR = e.rev end end end
			if #ds > 0 then L[#L + 1] = `-- 发增量 ({#ds} 行, 累计 {tot(sent)} 条/{#sent} 组)`; for _, x in ipairs(ds) do L[#L + 1] = x end end
			if #dg > 0 then L[#L + 1] = `-- 收增量 ({#dg} 行, 累计 {tot(got)} 条/{#got} 组)`; for _, x in ipairs(dg) do L[#L + 1] = x end end
			logRev = maxR
		end
		if flightOn() then -- 开着才打, 关着不给日志添字节
			local c = snap
			local roll = (F.prollR and "右" or "") .. (F.prollL and "左" or "")
			L[#L + 1] = `-- 飞行增强: 推力={tostring(F.pthrust)}/{S.pthrust}(生效 {string.format("%g", math.clamp(nn(S.pthrust), 0, THRUST_MAX))}) 按住加速={tostring(F.paccel)} 按住减速={tostring(F.pdecel)} 响应={tostring(F.presp)}/{S.presp} 改平={tostring(F.plevel)} 翻滚={roll ~= "" and roll or "无"}/{S.proll} 无限油={tostring(F.pfuel)} 活表={#liveT}张 (候选 {(cands and #cands or 0)} / 钉 {#fuel} / 扫描 {scanN} / 未果 {fails} / 写 速{wrV} 气{wrS} 姿{wrR} 坡{wrB} 角{wrA} 油{wrF})`
			if c then
				local gb, gp = geoAtt(c.r, c.x, c.y, c.z)
				L[#L + 1] = `  存档: clock={string.format("%.1f", c.clock)} airborne={tostring(c.airborne)} throttle={tostring(c.throttle)} 速={string.format("%.1f", math.sqrt(c.vx * c.vx + c.vy * c.vy + c.vz * c.vz))} 坡度={string.format("%.1f", math.deg(gb))}° 俯仰={string.format("%.1f", math.deg(gp))}° 角速=({string.format("%.3f", c.wx)},{string.format("%.3f", c.wy)},{string.format("%.3f", c.wz)}) levels={fmt(c.levels)}`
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
				L[#L + 1] = `  钉[{i}] {e.n} = {tostring(e.t[e.k])} (目标 {e.g})`
			end
			if sumNote then L[#L + 1] = `  {sumNote}` end
			for i = 1, math.min(#notes, 18) do L[#L + 1] = `  {notes[i]}` end
			table.clear(notes)
			sumNote = nil
		end
		return L
	end

	local weapStatus -- 武器段 (飞机页最后一段) 装好之后赋一个函数: 返回要追加到飞机页状态行后面的文字
	feature{ kind = "page", id = "plane", tab = "机", info = function()
		return `飞机={#planes} Remote={#remotes} 发={tot(sent)}/{#sent}组 收={tot(got)}/{#got}组 侦听={tostring(F.spy)} 收={tostring(F.watch)} 全录={tostring(F.pall)}`
			.. (flightOn() and ` 推/加/减/滚/响/平/油={tostring(F.pthrust)}/{tostring(F.paccel)}/{tostring(F.pdecel)}/{(F.prollR and "右" or F.prollL and "左" or "无")}/{tostring(F.presp)}/{tostring(F.plevel)}/{tostring(F.pfuel)} 活表{#liveT} 钉{#fuel}` or "")
			.. (weapStatus and weapStatus() or "")
	end }
	feature{ kind = "btn", label = "重扫", fn = scan }
	feature{ kind = "btn", label = "写报告", fn = function() scan(); if dumpNow then dumpNow() end end }
	feature{ key = "spy", save = "pspy", def = true, label = "发侦听", set = setSpy, off = function() ncDel("plane") end }
	feature{ key = "watch", save = "pwatch", def = true, label = "收侦听", set = setWatch, off = function() setWatch(false) end }
	feature{ key = "pall", save = "pall", def = true, label = "全录", set = function() scan() end }
	feature{ key = "pgc", save = "pgc", def = true, label = "抓GC表" }
	feature{ key = "autoscan", label = "自动 5s", loop = scan, every = 5 }
	feature{ kind = "btn", label = "清空记录", fn = function() table.clear(sent); table.clear(got); table.clear(sentIdx); table.clear(gotIdx); logRev = rev end }
	feature{ key = "pthrust", label = "推力", num = { "pthrust", 30 }, set = setFlight }
	feature{ kind = "hold", key = "paccel", label = "▲ 加速", h = 36, set = setFlight }
	feature{ kind = "hold", key = "pdecel", label = "▼ 减速", h = 36, set = setFlight }
	feature{ kind = "hold", key = "prollL", label = "↺ 左滚", h = 36, set = setFlight }
	feature{ kind = "hold", key = "prollR", label = "↻ 右滚", h = 36, set = setFlight }
	feature{ kind = "num", key = "proll", def = 90, label = "滚速°/秒" }
	feature{ key = "presp", label = "响应", num = { "presp", 1.5 }, set = setFlight }
	feature{ kind = "hold", key = "plevel", label = "按住改平", set = setFlight }
	feature{ key = "pfuel", label = "无限油", set = setFlight }
	feature{ kind = "tick", tick = function(dt) -- 出错就把活表和钉丢掉, 等下一次存档重新认领, 不每帧刷错误
		if not flightOn() then return end
		local ok, err = pcall(assist, dt)
		if not ok then
			cands, fails, lastFind, resetWhy = nil, 0, -1e9, "出错"
			table.clear(liveT); table.clear(liveOf); table.clear(fuel)
			warn(`[Selfblox] 飞行增强: {tostring(err)}`)
		end
	end }
	feature{ kind = "text", key = "plane_status", label = "Wing It 全录就绪: 开 志→录制+录明细 或点 写报告", init = function()
		if F.spy and not setSpy(true) then F.spy = false; if W.spy then W.spy(false, true) end end
		on(RS.DescendantAdded, function(d) if isRemote(d) and wantRemote(d) then if not table.find(remotes, d) then remotes[#remotes + 1] = d end; attachRemote(d) end end)
		on(workspace.DescendantAdded, function(d) if isRemote(d) and wantRemote(d) then if not table.find(remotes, d) then remotes[#remotes + 1] = d end; attachRemote(d) end end)
		pcall(scan)
	end }
	feature{ kind = "dump", key = "plane", dump = planeLines }

	local function installWeapons() -- ═════════ 武: 无限导弹 / 无限子弹 / 无限炸弹 / 无限武器 + 武器探针 ═════════
		-- 武器: 无限导弹 / 无限子弹 / 无限炸弹 / 无限武器 + 武器探针 (放在飞机页的最后, 不单独开页)
		-- 包在一个 local function 里: 飞机段的局部量 + 这一段的会超过 Luau 每个函数 200 个寄存器的上限 (编译器直接报错), 自己的函数作用域就没有这个问题
		-- 依据两份真机日志 (都是脚本 26.12.4.3.130, 当时还没有这一段):
		--   · Selfblox_log1.txt (2026-12-04 04:40, 289 轮): 主人那架飞机全程 radials: [] = 没挂武器, 日志里没有任何弹药数字段。
		--   · Selfblox_log-6.txt (2026-12-04 07:24, 63 轮): 主人挂了 mg151×8 + aim9b×2 + an_m64×2, 自己发出去的 Design JSON 里三条 radial 都不带 lostMask;
		--     机炮开火是 PlaneNet.Weapons:FireServer("trigger", true, nil)。别人的飞机在服务器广播里带 lostMask (r73 对称 2 → 1 / 2 / 3),
		--     发射广播最后两个参数是型号和 "u<uid>:<第几个>" (哪个挂点打掉了)。玩家属性 FlightParts = "engine:merlin1d,radial:gun:mg151,radial:missile:aim9b,radial:bomb:an_m64"
		--     列了本机装了什么; 补弹后服务器广播 Weapons "rearmed", <id>, true。
		--   · 挂载武器记在设计表的 radials[] 上: kind = missile / gun / gunpod / bomb, 每条带 symmetry (装了几个) 和 lostMask (哪几个已经没了的位掩码);
		--     机身段里也能带导弹: {"missile":"aim9l","missiles":2,"uid":2}。
		--     lostMask 不只武器有: 起落架 / 减速板 / 干扰弹 / 雷达 / 发动机舱也带, 所以只动 missile / gun / gunpod / bomb 和带 missile 的机身段。
		--   · 发射 / 扳机 / 干扰弹都走 PlaneNet.Weapons; 补弹接口是 PlaneNet.Rearm (RemoteFunction; 日志里一次都没调用过, 参数不知道)。
		--   · 机炮余弹 / 过热 / 炸弹计数在哪, 两份日志都答不了 (要靠下面的探针在挂了武器的飞机上抓一次)。这一段没有上真机。
		-- 这一段做三件事:
		--   ① 认出自己的设计表 (自己发出去的 Design JSON; 没抓到就用服务器广播回来带自己 id 的那份), 把导弹 / 机炮 / 炸弹的 lostMask 一直清回「没丢」,
		--      探针顺带钉住找到的弹药数和机炮热量 (钉在见过的最大 / 最小值);
		--   ② 探针: GC 里所有跟武器沾边的表、自己飞机上的武器部件、界面读数、武器模块的源码与返回表、Weapons / Rearm 的收发, 全打进日志;
		--   ③ 两个手动按钮: 试补弹 (Rearm:InvokeServer()) 和 重发设计 (清掉 lostMask 再发一次 Design), 用来判服务器认不认。
		-- 开关不存盘, 每次启动默认关。
		local SUB = { "wmissile", "wammo", "wbomb" } -- 三个分开关; 总开关 wall = 三个都开
		local KINDS = { missile = "wmissile", gun = "wammo", gunpod = "wammo", bomb = "wbomb" } -- 设计表里的 kind → 哪个开关管它
		local SEC_KEYS = { missiles = "wmissile", bombs = "wbomb", rounds = "wammo", ammo = "wammo" } -- 机身段上的弹药数
		local WID_KIND = { raiju = "wmissile", r77 = "wmissile", qm7 = "wmissile", aim9b = "wmissile", aim9x = "wmissile", aim9l = "wmissile", r27r = "wmissile", irist = "wmissile", r73 = "wmissile", r60m = "wmissile", aim120 = "wmissile", aim54 = "wmissile", aim7m = "wmissile", agm88 = "wmissile", agm114k = "wmissile", agm114l = "wmissile", agm65d = "wmissile", asm135 = "wmissile", asraam = "wmissile", kh29t = "wmissile", magic2 = "wmissile", sraam = "wmissile", torpedo = "wmissile", an_m64 = "wbomb", mk84 = "wbomb", an_m30 = "wbomb", an_m56 = "wbomb", an_m57 = "wbomb", an_m65 = "wbomb", mk82 = "wbomb", blu109 = "wbomb", blu27 = "wbomb", fab5000 = "wbomb", gbu10 = "wbomb", gbu12 = "wbomb", gbu24 = "wbomb", gbu31 = "wbomb", gbu38 = "wbomb", grandslam = "wbomb", napalm = "wbomb", m61 = "wammo", gau8 = "wammo", gau13 = "wammo", mg151 = "wammo", mg303 = "wammo", hispano = "wammo", m4 = "wammo", mk108 = "wammo", ns37 = "wammo", gpu5 = "wammo", yoyota = "wammo", upk23 = "wammo", phm30 = "wammo" } -- 武器型号 → 哪一路 (真机日志 Cards/radial:<kind>:<型号> 的名单; 认不出的型号靠表自己的 kind)
		local WIDS = { dispenser = true, launcher = true, aegis = true } -- 干扰弹发射器也算武器型号 (只用来认表, 不钉)
		local REPORT_KINDS = { flares = true, rocketpod = true } -- 只报不钉的 kind (火箭巢主人没要, 探针里看得见就行)
		for k in pairs(WID_KIND) do WIDS[k] = true end
		local COUNT_KEYS = { ammo = true, rounds = true, magazine = true, clip = true, cartridge = true, belt = true, shots = true, salvo = true, charges = true, stock = true, remaining = true, left = true, loaded = true, count = true } -- 弹药数
		local PIN_COUNT = { ammo = true, rounds = true, magazine = true, clip = true, cartridge = true, belt = true, salvo = true, charges = true, stock = true, remaining = true } -- 只钉这几个: left / shots / loaded / count 意思太多, 不碰
		local HEAT_KEYS = { heat = true, temperature = true, overheat = true } -- 机炮过热
		local WEAK_KEYS = { n = true, max = true, capacity = true, used = true, fired = true, spent = true, ready = true, armed = true, available = true, cooldown = true, cool = true, burst = true, trigger = true, lock = true, target = true, durability = true, health = true, hp = true, empty = true, depleted = true } -- 太泛, 只跟着强标签一起报
		local WPART = { "missile", "bomb", "gun", "flare", "chaff", "rocket", "torp", "pylon", "rail", "launcher", "dispenser", "ammo", "ordnance", "store", "aim9", "aim7", "r77", "qm7", "raiju", "irist", "sraam", "m61", "gau", "mg151", "mg303", "hispano", "gpu5", "yoyota", "upk23", "an_m64", "mk84", "sidewinder", "amraam" }
		local PART_FLARE = { "flare", "chaff", "decoupler", "droptank" }
		local PART_ROCKET = { "rocket" } -- 火箭巢 (kind=rocketpod): 主人没要, 不当导弹钉
		local PART_MISSILE = { "missile", "aim9", "aim7", "r77", "qm7", "raiju", "irist", "sraam", "sidewinder", "amraam", "torp", "rocket" }
		local PART_BOMB = { "bomb", "an_m64", "mk84" }
		local PART_GUN = { "gun", "ammo", "m61", "gau", "mg151", "mg303", "hispano", "gpu5", "yoyota", "upk23" }
		local HPATH = { "weapon", "strike", "hold", "stage", "ammo", "missile", "bomb", "gun", "flare", "chaff", "lock", "radar", "target", "shell", "shot", "trigger", "pylon", "rail", "ordnance" }
		local MODS = { "Armament", "Missiles", "MissileReach", "Bombs", "Gunnery", "Weapons", "GunHeat", "PlaneBuilderWeapons", "Flares", "FlareKinds", "Strike", "StrikeCard", "StrikeHud", "HoldButtons", "StageStack", "Rockets", "Railgun", "WeaponPick", "WeaponHelp", "SpectatorWeapons", "PlaneBuilderPods", "PlaneBuilderWeaponHelp" }
		local pinsA, pinsB, mapA, mapB, designs = {}, {}, {}, {}, {} -- 便宜扫描钉的 / 探针钉的 / 各自的 表 → { 键 → 钉 } / 认出的自己的设计表
		local ownJSON, ownArgs, ownRef, srvJSON, srvLost = nil, nil, nil, nil, {} -- 自己发出去的 Design JSON / 那次调用的全部参数 / 解码后的参照 / 服务器广播回来带自己 id 的那份 / 那份里带 lostMask 的 radial
		local dirty, lastScan, scanN, wr, probeN, lastProbe = true, -1e9, 0, 0, 0, -1e9
		local sumFull, sumShallow = "  GC 全量探针还没跑过 (点「全量探针」)", "  探针还没跑过 (开着任一开关 10 秒, 或点「全量探针」)"
		local secHead, secGC, secMod, secParts = {}, {}, {}, {} -- 探针各段: 前三段稳定 (进 wprobe), 部件和界面读数变得勤 (进 wparts)
		local traffic, evN, evEx, stat = {}, {}, {}, { des = 0, unk = 0, rad = 0, ownDes = 0 }
		local hooked, evHooked, hookT, acc, lastSig, lastN, modSrc, armT = false, false, 0, 0, "", 0, {}, -1e9
		local dbg = type(debug) == "table" and debug or {}
		ownTbl[pinsA], ownTbl[pinsB], ownTbl[mapA], ownTbl[mapB], ownTbl[designs], ownTbl[traffic], ownTbl[evN], ownTbl[evEx], ownTbl[stat], ownTbl[srvLost], ownTbl[secHead], ownTbl[secGC], ownTbl[secMod], ownTbl[secParts] = true, true, true, true, true, true, true, true, true, true, true, true, true, true

		local function note(dir, s) -- 收发记录: 连着一样的只累加次数, 免得「扳机」那种每帧一条的把别的挤掉
			local sig = dir .. "|" .. s
			if sig == lastSig then
				lastN += 1
				traffic[#traffic] = `{clock(true)} {dir} {s} (连续第 {lastN} 次)`
				return
			end
			lastSig, lastN = sig, 1
			traffic[#traffic + 1] = `{clock(true)} {dir} {s}`
			if #traffic > 24 then table.remove(traffic, 1) end
		end
		local function fa(a, from) -- 一包参数打成一行的字
			local o, i0 = {}, from or 1
			for i = i0, math.min(a.n, i0 + 13) do
				local ok, s = pcall(fmt, a[i], 0, 400)
				o[#o + 1] = ok and s or tostring(a[i])
			end
			return table.concat(o, ", ")
		end
		local function shape(t) -- 一张表的键和值 (数字/字符串/布尔打值, 表打长度), 最多 48 个键
			local out, n = {}, 0
			for k, v in next, t do
				n += 1
				if n > 48 then out[#out + 1] = "…"; break end
				local tv = typeof(v)
				if tv == "number" or tv == "string" or tv == "boolean" then out[#out + 1] = `{tostring(k)}={fmt(v, 0, 60)}`
				elseif tv == "table" then out[#out + 1] = `{tostring(k)}:表{#v}`
				else out[#out + 1] = `{tostring(k)}:{tv}` end
			end
			table.sort(out)
			return "{" .. table.concat(out, " ") .. "}"
		end
		local function rkey(r) -- 一条 radial 的身份
			return table.concat({ tostring(rawget(r, "kind")), tostring(rawget(r, "size")), tostring(rawget(r, "uid")), string.format("%.6f", nn(rawget(r, "station"))), tostring(rawget(r, "on")), tostring(rawget(r, "wing")) }, "|")
		end
		local function radSig(rd) -- 一张设计表的 radials 签名: 每条的身份排序后拼起来 (不靠 #rd: 活表里未必是数组)
			local o = {}
			for _, r in next, rd do
				if type(r) == "table" then o[#o + 1] = rkey(r) end
			end
			table.sort(o)
			return table.concat(o, ";")
		end
		local function refKeys() -- 参照设计里每条 radial 的身份
			local m = {}
			local rd = type(ownRef) == "table" and rawget(ownRef, "radials") or nil
			if type(rd) == "table" then
				for _, r in next, rd do
					if type(r) == "table" then m[rkey(r)] = true end
				end
			end
			return m
		end
		local function refIds() -- 参照设计里装了的武器型号 (含机身段上的 missile)
			local m = {}
			if type(ownRef) ~= "table" then return m end
			local rd = rawget(ownRef, "radials")
			if type(rd) == "table" then
				for _, r in next, rd do
					if type(r) == "table" then
						local sz, kd = rawget(r, "size"), rawget(r, "kind")
						if type(sz) == "string" and KINDS[kd] then m[sz] = true end
					end
				end
			end
			local fu = rawget(ownRef, "fuselage")
			local fs = type(fu) == "table" and rawget(fu, "sections") or nil
			if type(fs) == "table" then
				for _, s in next, fs do
					if type(s) == "table" and type(rawget(s, "missile")) == "string" then m[rawget(s, "missile")] = true end
				end
			end
			return m
		end
		local function sameDesign(o) -- 这张表是不是参照设计那张 (radials 逐条身份全等, payload 不冲突)
			local rd, rr = rawget(o, "radials"), rawget(ownRef, "radials")
			if type(rd) ~= "table" or type(rr) ~= "table" or radSig(rd) ~= radSig(rr) then return false end
			local a, b = rawget(o, "payload"), rawget(ownRef, "payload")
			return a == nil or b == nil or a == b
		end
		local function gcTables() -- GC 里的表 (真机上 getgc(false) 那份 120 万项里一张表都没有, 所以先扫 true)
			local out, seen = {}, {}
			for i = 1, 2 do
				local ok, gc = pcall(getgc, i == 1)
				if ok and type(gc) == "table" then
					for _, o in next, gc do
						if type(o) == "table" and not seen[o] then seen[o] = true; out[#out + 1] = o end
					end
					if #out > 0 then break end
				end
			end
			return out
		end
		local function drop(list, map, i)
			local e = list[i]
			list[i] = list[#list]; list[#list] = nil
			local m = map[e.t]
			if m then
				m[e.k] = nil
				if next(m) == nil then map[e.t] = nil end
			end
		end
		local function pin(list, map, t, k, kind, n, g, heat) -- 钉一张表的一个数字键: 以后每帧把它拉回目标 (计数取见过的最大, 热量取见过的最小)
			local m = map[t]
			if not m then m = {}; map[t] = m end
			local e = m[k]
			if e then
				if g ~= nil and (e.g == nil or (heat and g < e.g) or (not heat and g > e.g)) then e.g = g end
				return
			end
			if #list >= 400 then return end
			e = { t = t, k = k, kind = kind, n = n, g = g, heat = heat == true }
			list[#list + 1] = e
			m[k] = e
		end
		local function scanSections(o, fresh) -- 机身段: 带 missile 的段清 lostMask; 段上的弹药数钉在见过的最大值
			local fu = rawget(o, "fuselage")
			local fs = type(fu) == "table" and rawget(fu, "sections") or nil
			if type(fs) ~= "table" then return end
			local rf = type(ownRef) == "table" and rawget(ownRef, "fuselage") or nil
			local rs = type(rf) == "table" and rawget(rf, "sections") or nil
			for i, s in next, fs do
				if type(s) == "table" then
					local hit, r = false, type(rs) == "table" and rawget(rs, i) or nil
					local uid = rawget(s, "uid")
					if type(r) ~= "table" or (uid ~= nil and rawget(r, "uid") ~= uid) then -- 下标对不上就按 uid 找
						r = nil
						if uid ~= nil and type(rs) == "table" then
							for _, x in next, rs do
								if type(x) == "table" and rawget(x, "uid") == uid then r = x; break end
							end
						end
					end
					for kk, kd2 in pairs(SEC_KEYS) do
						local v = rawget(s, kk)
						if type(v) == "number" then
							local g = v > 0 and v or nil
							local rv = type(r) == "table" and rawget(r, kk) or nil
							if type(rv) == "number" and rv > 0 then g = math.max(g or 0, rv) end
							pin(pinsA, mapA, s, kk, kd2, `设计.sections[{tostring(i)}].{kk}`, g)
							hit = true
						end
					end
					local ms = rawget(s, "missile")
					if type(ms) == "string" then
						pin(pinsA, mapA, s, "lostMask", "wmissile", `设计.sections[{tostring(i)}] {ms}`)
						hit = true
					end
					if hit then fresh[s] = true end
				end
			end
		end
		local function scanA() -- 便宜的一遍: 每个表只看 lostMask / kind / radials, 认自己的设计表和武器表
			scanN += 1
			lastScan = os.clock()
			dirty = false
			local keys, fresh, nRad, nDes, nUnk, nOwn = refKeys(), {}, 0, 0, 0, 0
			table.clear(designs)
			for _, o in ipairs(gcTables()) do
				if not ownTbl[o] and not (table.isfrozen and table.isfrozen(o)) then
					local rd = rawget(o, "radials")
					if type(rd) == "table" and type(rawget(o, "fuselage")) == "table" then
						nDes += 1
						if not ownRef or not sameDesign(o) then nUnk += 1
						else
							designs[o] = true
							nOwn += 1
							for i, r in next, rd do
								if type(r) == "table" then
									local kd = rawget(r, "kind")
									if type(kd) == "string" and KINDS[kd] then
										pin(pinsA, mapA, r, "lostMask", KINDS[kd], `设计.radials[{tostring(i)}] {kd} {tostring(rawget(r, "size"))}`)
										fresh[r] = true
									end
								end
							end
							scanSections(o, fresh)
						end
					end
					local kd = rawget(o, "kind") -- 自家 radial 的其它副本 (服务器广播解码出来的那些): 不管现在有没有 lostMask 都先钉上
					if type(kd) == "string" and KINDS[kd] and keys[rkey(o)] then
						nRad += 1
						pin(pinsA, mapA, o, "lostMask", KINDS[kd], `表 {kd} {tostring(rawget(o, "size"))}`)
						fresh[o] = true
					end
				end
			end
			for i = #pinsA, 1, -1 do
				if not fresh[pinsA[i].t] then drop(pinsA, mapA, i) end
			end
			stat.des, stat.unk, stat.rad, stat.ownDes = nDes, nUnk, nRad, nOwn
		end
		local function applyList(list, map)
			for i = #list, 1, -1 do
				local e = list[i]
				local t, k, v = e.t, e.k, rawget(e.t, e.k)
				if k ~= "lostMask" and type(v) ~= "number" then
					drop(list, map, i) -- 计数字段没了: 这张表换掉了
				elseif F[e.kind] then
					if k == "lostMask" then
						if type(v) == "number" and v > 0 then
							if pcall(function() t[k] = nil end) then wr += 1 else drop(list, map, i); note("写", `写不动 {e.n} (只读表?)`) end
						end
					elseif e.heat then
						if e.g and v > e.g and pcall(function() t[k] = e.g end) then wr += 1 end
					elseif e.g and v < e.g and pcall(function() t[k] = e.g end) then wr += 1 end
				end
			end
		end
		local function apply() -- 每帧: 把钉住的键拉回目标
			applyList(pinsA, mapA)
			applyList(pinsB, mapB)
		end

		local function partKind(nm) -- 部件名 → 哪一路武器 (干扰弹 / 火箭巢 / 副油箱 / 挂架之类不算)
			if hint(nm, PART_FLARE) or hint(nm, PART_ROCKET) then return nil end
			if hint(nm, PART_MISSILE) then return "wmissile" end
			if hint(nm, PART_BOMB) then return "wbomb" end
			if hint(nm, PART_GUN) then return "wammo" end
			return nil
		end
		local function ownPlane() return workspace:FindFirstChild("PlaneBuilderPlane") end
		local function weaponParts() -- 自己飞机上的武器部件
			local m, out = ownPlane(), {}
			if not m then return out end
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("BasePart") and hint(d.Name, WPART) then out[#out + 1] = d end
			end
			return out
		end
		local function partLines() -- 自机武器部件: 按名字计数 + 前 48 个的路径、属性、子数值对象
			local parts = weaponParts()
			local byName, names, s = {}, {}, {}
			for _, d in ipairs(parts) do
				if not byName[d.Name] then byName[d.Name] = 0; names[#names + 1] = d.Name end
				byName[d.Name] += 1
			end
			table.sort(names)
			for _, n in ipairs(names) do s[#s + 1] = `{n}×{byName[n]}` end
			local L = { `  自机武器部件 {#parts} 个{#s > 0 and ": " .. table.concat(s, ", ") or ""}` }
			local pm = ownPlane()
			if pm then
				local at = {}
				for k, v in pairs(pm:GetAttributes()) do at[#at + 1] = `{k}={fmt(v, 0, 200)}` end
				table.sort(at)
				L[#L + 1] = `  自机模型属性: {#at > 0 and table.concat(at, ", ") or "无"}`
			end
			for i = 1, math.min(#parts, 48) do
				local d = parts[i]
				local at = {}
				for k, v in pairs(d:GetAttributes()) do at[#at + 1] = `{k}={fmt(v, 0, 120)}` end
				table.sort(at)
				local vb = {}
				for _, c in ipairs(d:GetChildren()) do
					if c:IsA("ValueBase") then vb[#vb + 1] = `{c.Name}={fmt(c.Value, 0, 120)}` end
				end
				table.sort(vb)
				L[#L + 1] = `    {d:GetFullName()} {d.ClassName} 透明={string.format("%.2f", nn(d.Transparency))} 碰撞={tostring(d.CanCollide)} 锚={tostring(d.Anchored)}{#at > 0 and " 属:" .. table.concat(at, ",") or ""}{#vb > 0 and " 值:" .. table.concat(vb, ",") or ""}`
			end
			return L
		end
		local function hudLines() -- 界面里跟武器有关的读数 (飞行界面排前面)
			local pg = me:FindFirstChildOfClass("PlayerGui")
			if not pg then return { "  界面武器读数: 没有 PlayerGui" } end
			local out = {}
			for _, d in ipairs(pg:GetDescendants()) do
				if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
					local tx = d.Text
					if type(tx) == "string" and #tx > 0 and #tx <= 120 and hint(d:GetFullName(), HPATH) then
						out[#out + 1] = `{d:GetFullName():gsub("^.*PlayerGui%.", "")} = "{tx:gsub("\n", " ")}"`
					end
				end
			end
			table.sort(out, function(a, b)
				local fa2, fb2 = a:find("PlaneFlightHud", 1, true) ~= nil, b:find("PlaneFlightHud", 1, true) ~= nil
				if fa2 ~= fb2 then return fa2 end
				return a < b
			end)
			local L = { `  界面武器读数 {#out} 条{#out > 80 and " (只列前 80)" or ""}` }
			for i = 1, math.min(#out, 80) do L[#L + 1] = "    " .. out[i] end
			return L
		end
		local function srcLines(m) -- 一个模块的源码 (只反编译一次)
			local L = {}
			if type(decompile) == "function" then
				local ok, src = pcall(decompile, m)
				if ok and type(src) == "string" and #src > 0 then
					local take = math.min(#src, 40000)
					L[#L + 1] = `    -- 源码 {#src} 字节{take < #src and ` (只留前 {take})` or ""}`
					for line in (src:sub(1, take):gsub("\r", "") .. "\n"):gmatch("([^\n]*)\n") do L[#L + 1] = "    | " .. line end
				else
					L[#L + 1] = `    decompile 失败: {tostring(src)}`
				end
			elseif type(getscriptbytecode) == "function" then
				local ok, bc = pcall(getscriptbytecode, m)
				L[#L + 1] = `    字节码 {ok and tostring(typeof(bc) == "string" and #bc or bc) or `取不到 ({tostring(bc)})`} (没有 decompile, 读不了)`
			else
				L[#L + 1] = "    没有 decompile / getscriptbytecode, 看不到源码"
			end
			return L
		end
		local function moduleScan(withSrc) -- 武器模块: 源码 + 返回表的键 + 函数的 upvalue 名; 返回 (行, 返回表列表)
			local L, tabs = {}, {}
			local pb = RS:FindFirstChild("PlaneBuilder")
			if not pb then return { "  RS.PlaneBuilder 不在" }, tabs end
			local loaded = {}
			if type(getloadedmodules) == "function" then
				local ok, ms = pcall(getloadedmodules)
				if ok and type(ms) == "table" then
					for _, m in ipairs(ms) do
						if typeof(m) == "Instance" then loaded[m] = true end
					end
				end
			end
			for _, nm in ipairs(MODS) do
				local m = pb:FindFirstChild(nm, true)
				if m and m:IsA("LuaSourceContainer") then
					L[#L + 1] = `  模块 {m:GetFullName()} ({m.ClassName}, {loaded[m] and "已加载" or "未加载"})`
					if withSrc then
						if not modSrc[nm] then modSrc[nm] = srcLines(m) end
						for _, x in ipairs(modSrc[nm]) do L[#L + 1] = x end
					end
					if loaded[m] then
						local ok, t = pcall(require, m)
						if ok and type(t) == "table" then
							tabs[#tabs + 1] = t
							local ks = {}
							for k, v in next, t do ks[#ks + 1] = `{tostring(k)}:{typeof(v)}` end
							table.sort(ks)
							L[#L + 1] = `    返回表 \{{table.concat(ks, " ")}\}`
							local nf = 0
							for k, v in next, t do
								if type(v) == "function" and nf < 20 then
									nf += 1
									local s = `    fn {tostring(k)}`
									if type(dbg.getinfo) == "function" then
										local oki, inf = pcall(dbg.getinfo, v, "S")
										if oki and type(inf) == "table" then s ..= ` {tostring(inf.short_src)}:{tostring(inf.linedefined)}` end
									end
									if type(dbg.getupvalue) == "function" then
										local ups, i = {}, 1
										while #ups < 10 do
											local oku, un, uv = pcall(dbg.getupvalue, v, i)
											if not oku or un == nil then break end
											ups[#ups + 1] = `{tostring(un)}:{typeof(uv)}`
											i += 1
										end
										if #ups > 0 then s ..= ` up[{table.concat(ups, " ")}]` end
									end
									L[#L + 1] = s
								end
							end
						elseif not ok then
							L[#L + 1] = `    require 报错: {tostring(t)}`
						end
					end
				end
			end
			return L, tabs
		end
		local function evSummary()
			local ks, o = {}, {}
			for k in pairs(evN) do ks[#ks + 1] = k end
			table.sort(ks)
			for _, k in ipairs(ks) do o[#o + 1] = `{k}×{evN[k]}` end
			return #o > 0 and table.concat(o, " ") or "无"
		end

		local function probe(full) -- 探针: full = 全 GC 一遍 + 模块源码 (手动按钮); 否则只从自己的设计表和武器模块往外走几层 (自动, 不卡)
			probeN += 1
			lastProbe = os.clock()
			if dirty or os.clock() - lastScan > 8 then pcall(scanA) end
			local keys, ownIds = refKeys(), refIds()
			local pm = ownPlane()
			local parts = weaponParts()
			local wp = {}
			if pm then wp[pm] = true end
			for _, d in ipairs(parts) do wp[d] = true end
			local ownRad = {}
			for d in pairs(designs) do
				local rd = rawget(d, "radials")
				if type(rd) == "table" then
					for _, r in next, rd do
						if type(r) == "table" then ownRad[r] = true end
					end
				end
			end
			local fresh = {}
			local function visit(o) -- 看一张表: 打标签; 自家武器表上的弹药数钉在见过的最大值, 热量钉在见过的最小值
				local tags, strong, own, kdOf, nk, capOf = {}, false, false, nil, 0, nil
				local lm, kd = rawget(o, "lostMask"), rawget(o, "kind")
				if type(lm) == "number" then tags[#tags + 1] = "lostMask"; strong = true end
				if type(kd) == "string" and (KINDS[kd] or REPORT_KINDS[kd]) then tags[#tags + 1] = "kind=" .. kd; strong = true end
				if not kdOf and type(kd) == "string" and KINDS[kd] then kdOf = KINDS[kd] end -- 型号认不出时, 表自己的 kind 说了算
				if type(rawget(o, "radials")) == "table" and type(rawget(o, "fuselage")) == "table" then tags[#tags + 1] = "设计表"; strong = true end
				if type(kd) == "string" and keys[rkey(o)] then tags[#tags + 1] = "自家radial"; strong = true; own = true end
				local hasCnt = false
				for k, v in next, o do
					nk += 1
					if nk > 96 then break end
					local tk, tv = type(k), type(v)
					if tk == "string" then
						if COUNT_KEYS[k] or HEAT_KEYS[k] then tags[#tags + 1] = "数:" .. k; strong = true; hasCnt = true
						elseif (k == "max" or k == "capacity") and type(v) == "number" then
							tags[#tags + 1] = "弱:" .. k
							if capOf == nil or v > capOf then capOf = v end
						elseif WEAK_KEYS[k] then tags[#tags + 1] = "弱:" .. k
						end
					end
					if tv == "string" then
						if WIDS[v] then tags[#tags + 1] = "型号:" .. v; strong = true end
						if ownIds[v] then own = true end
						if not kdOf and WID_KIND[v] then kdOf = WID_KIND[v] end
					elseif typeof(v) == "Instance" then
						if wp[v] then
							tags[#tags + 1] = "引用自家部件"; strong = true; own = true
							if not kdOf then kdOf = partKind(v.Name) end
						end
					elseif tv == "table" then
						if ownRad[v] then
							tags[#tags + 1] = "引用自家radial"; strong = true; own = true
							local rk = rawget(v, "kind")
							if not kdOf and type(rk) == "string" and KINDS[rk] then kdOf = KINDS[rk] end
						end
					end
				end
				if own and hasCnt and kdOf and nk <= 24 then
					local nm = shape(o)
					for k, v in next, o do
						if type(k) == "string" and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
							if HEAT_KEYS[k] then
								if kdOf == "wammo" then pin(pinsB, mapB, o, k, kdOf, `探针 {nm}`, v, true); fresh[o] = true end
							elseif PIN_COUNT[k] then
								pin(pinsB, mapB, o, k, kdOf, `探针 {nm}`, capOf and math.max(capOf, v) or v)
								fresh[o] = true
							end
						end
					end
				end
				if #tags > 1 then table.sort(tags) end
				return tags, strong, own
			end
			local modL, modT = moduleScan(full)
			local seen, queue, nT, nHit = {}, {}, 0, 0
			local sigN, sigEx, ownEx = {}, {}, {}
			local function record(o, tags, strong, own)
				if not strong then return end
				nHit += 1
				local s = table.concat(tags, ",")
				sigN[s] = (sigN[s] or 0) + 1
				local ex = sigEx[s]
				if not ex then ex = {}; sigEx[s] = ex end
				if #ex < 2 then ex[#ex + 1] = shape(o)
				elseif own and #ownEx < 60 then ownEx[#ownEx + 1] = `{s} {shape(o)}` end
			end
			local function push(t, d)
				if type(t) ~= "table" and type(t) ~= "function" then return end
				if seen[t] or (type(t) == "table" and (ownTbl[t] or (table.isfrozen and table.isfrozen(t)))) or #queue >= 20000 then return end
				seen[t] = true
				queue[#queue + 1] = { o = t, d = d }
			end
			local function pushFn(f, d) -- 函数的 upvalue: 表和函数都跟进去 (模块自己的局部状态就藏在这儿)
				if type(dbg.getupvalue) ~= "function" then return end
				for i = 1, 16 do
					local ok, un, uv = pcall(dbg.getupvalue, f, i)
					if not ok or un == nil then break end
					if type(uv) == "table" or type(uv) == "function" then push(uv, d) end
				end
			end
			for d in pairs(designs) do push(d, 0) end
			for r in pairs(ownRad) do push(r, 0) end
			for _, t in ipairs(modT) do push(t, 0) end
			local qi = 1
			while qi <= #queue do
				local e = queue[qi]
				qi += 1
				if type(e.o) == "table" then
					nT += 1
					local tags, strong, own = visit(e.o)
					record(e.o, tags, strong, own)
					if e.d < 5 then
						local nk = 0
						for _, v in next, e.o do
							nk += 1
							if nk > 128 then break end
							if type(v) == "table" or type(v) == "function" then push(v, e.d + 1) end
						end
					end
				elseif e.d < 5 then
					pushFn(e.o, e.d + 1)
				end
			end
			if full then
				for _, o in ipairs(gcTables()) do
					if not seen[o] and not ownTbl[o] and not (table.isfrozen and table.isfrozen(o)) then
						nT += 1
						local tags, strong, own = visit(o)
						record(o, tags, strong, own)
					end
				end
				for i = #pinsB, 1, -1 do
					if not fresh[pinsB[i].t] then drop(pinsB, mapB, i) end
				end
			end
			-- 头一段: 参照设计
			local okA, fp = pcall(function() return me:GetAttribute("FlightParts") end) -- 玩家属性: "engine:merlin1d,radial:gun:mg151,radial:missile:aim9b,radial:bomb:an_m64"
			local H = { `-- 武器探针 #{probeN} {clock(true)}{full and " (全 GC + 模块源码)" or " (只走自家和模块)"}`,
				`  玩家属性 FlightParts={okA and type(fp) == "string" and '"' .. fp .. '"' or "无"}`,
				`  执行器: decompile={tostring(type(decompile) == "function")} getscriptbytecode={tostring(type(getscriptbytecode) == "function")} getloadedmodules={tostring(type(getloadedmodules) == "function")} debug.getinfo={tostring(type(dbg.getinfo) == "function")} debug.getupvalue={tostring(type(dbg.getupvalue) == "function")} debug.getstack={tostring(type(dbg.getstack) == "function")} debug.getconstants={tostring(type(dbg.getconstants) == "function")} hookfunction={tostring(type(hookfunction) == "function")}`,
				`  参照设计: {ownJSON and `自己发的 {#ownJSON} 字节` or (srvJSON and `服务器广播的 {#srvJSON} 字节` or "没有")}; GC 设计表 {stat.des} 张 (不是自家 {stat.unk} / 自家 {stat.ownDes}); 钉 {#pinsA}+{#pinsB}` }
			local rd = type(ownRef) == "table" and rawget(ownRef, "radials") or nil
			if type(rd) == "table" then
				local i = 0
				for _, r in next, rd do
					i += 1
					if type(r) == "table" and i <= 40 then H[#H + 1] = `    radial[{i}] {shape(r)}` end
				end
			end
			local fu = type(ownRef) == "table" and rawget(ownRef, "fuselage") or nil
			local fs = type(fu) == "table" and rawget(fu, "sections") or nil
			if type(fs) == "table" then
				local i = 0
				for _, s in next, fs do
					i += 1
					if type(s) == "table" then
						local w = {}
						for kk in pairs(SEC_KEYS) do
							if rawget(s, kk) ~= nil then w[#w + 1] = `{kk}={tostring(rawget(s, kk))}` end
						end
						if rawget(s, "missile") ~= nil then w[#w + 1] = `missile={tostring(rawget(s, "missile"))}` end
						if rawget(s, "lostMask") ~= nil then w[#w + 1] = `lostMask={tostring(rawget(s, "lostMask"))}` end
						if #w > 0 then H[#H + 1] = `    机身段[{i}] {table.concat(w, " ")}` end
					end
				end
			end
			H[#H + 1] = `  服务器广播里带 lostMask 的 radial: {#srvLost > 0 and table.concat(srvLost, "; ") or "无"}`
			secHead = H
			ownTbl[H] = true
			local sigList = {}
			for s in pairs(sigN) do sigList[#sigList + 1] = s end
			table.sort(sigList)
			local sum = `  GC: 表 {nT} 张, 命中 {nHit} 张, 标签组合 {#sigList} 种`
			if full then
				local G = {}
				for _, s in ipairs(sigList) do
					if #G >= 120 then G[#G + 1] = `    …还有 {#sigList - 120} 种标签组合没列`; break end
					G[#G + 1] = `    [{s}] ×{sigN[s]}`
					for _, sh in ipairs(sigEx[s]) do G[#G + 1] = `      {sh}` end
				end
				for _, x in ipairs(ownEx) do G[#G + 1] = `    自家 {x}` end
				secGC = G
				ownTbl[G] = true
				sumFull = sum .. " (全 GC)"
			else
				sumShallow = sum .. " (只走自家和模块)"
			end
			secMod = modL
			ownTbl[modL] = true
			secParts = partLines()
			for _, x in ipairs(hudLines()) do secParts[#secParts + 1] = x end
			ownTbl[secParts] = true
		end

		local function onCall(self, m, ...) -- 自己发出去的 Design / Weapons / Rearm
			local nm = self.Name
			if nm ~= "Design" and nm ~= "Weapons" and nm ~= "Rearm" then return end
			if not self:GetFullName():find("PlaneNet", 1, true) then return end
			local a = table.pack(...)
			if nm == "Design" then
				if type(a[1]) == "string" and a[1]:sub(1, 1) == "{" then
					ownJSON, ownArgs = a[1], a
					local ok, d = pcall(Http.JSONDecode, Http, a[1])
					if ok and type(d) == "table" then ownRef = d; ownTbl[d] = true; dirty = true end
				end
				note("发", `Design:{m} 第1参 {type(a[1]) == "string" and #a[1] or 0} 字节; 其余 {fa(a, 2)}`)
			else
				note("发", `{nm}:{m} {fa(a)}`)
			end
		end
		local function onDesign(...) -- 服务器广播的设计: (机主id, 名字, JSON, …), 带自己 id 的那份就是服务器眼里我的飞机
			local id, _, js = ...
			if id ~= me.UserId or type(js) ~= "string" then return end
			srvJSON = js
			local ok, d = pcall(Http.JSONDecode, Http, js)
			if not ok or type(d) ~= "table" then return end
			table.clear(srvLost)
			local rd = rawget(d, "radials")
			if type(rd) == "table" then
				for _, r in next, rd do
					if type(r) == "table" and rawget(r, "lostMask") ~= nil then srvLost[#srvLost + 1] = `{tostring(rawget(r, "kind"))} {tostring(rawget(r, "size"))} uid={tostring(rawget(r, "uid"))} lostMask={tostring(rawget(r, "lostMask"))}` end
				end
			end
			if not ownRef then ownRef = d; ownTbl[d] = true end
			dirty = true
		end
		local function onWeapons(...) -- 服务器广播的武器事件: 带自己 id 的记下来; 每种事件名留两个样本
			local a = table.pack(...)
			local nm = tostring(a[1])
			evN[nm] = (evN[nm] or 0) + 1
			local ex = evEx[nm]
			if not ex then ex = {}; evEx[nm] = ex end
			if #ex < 2 then ex[#ex + 1] = fa(a) end
			for i = 1, a.n do
				if a[i] == me.UserId then
					note("收", `Weapons {fa(a)}`)
					if nm == "rearmed" then dirty = true end -- 本机补过弹: 表可能换了, 下次重扫
					break
				end
			end
		end
		local function hook() -- 名字调用钩子 + Design / Weapons 两个事件的监听; 事件那边没接上就下次再试
			if not hooked then
				if not ncAdd("weap", { FireServer = true, InvokeServer = true }, onCall) then return false end
				hooked = true
			end
			if not evHooked then
				local pn = RS:FindFirstChild("PlaneNet")
				local d, w = pn and pn:FindFirstChild("Design"), pn and pn:FindFirstChild("Weapons")
				if d and d:IsA("RemoteEvent") then on(d.OnClientEvent, onDesign) end
				if w and w:IsA("RemoteEvent") then on(w.OnClientEvent, onWeapons) end
				if d and w then evHooked = true end
			end
			return true
		end
		local function status()
			return `设计={ownRef and "已认" or "未认"} 表{stat.ownDes} 钉{#pinsA}+{#pinsB} 写{wr} 扫描{scanN} 探针{probeN}`
		end
		local function anyOn() return F.wmissile or F.wammo or F.wbomb end
		local function sync() -- 三个都开 = 总开关亮
			local all = F.wmissile and F.wammo and F.wbomb
			if F.wall ~= all then
				F.wall = all
				if W.wall then W.wall(all, true) end
			end
		end
		local function onSub() -- 单个开关: 钩子得先装上, 再让总开关跟着亮/灭
			if not hook() then toast("执行器没有 hookmetamethod"); return false end
			dirty = true
			sync()
			return true
		end
		local function onAll(v) -- 总开关: 三个一起翻
			if not hook() then toast("执行器没有 hookmetamethod"); return false end
			for _, k in ipairs(SUB) do
				F[k] = v
				if W[k] then W[k](v, true) end
			end
			dirty = true
			return true
		end
		local function tryRearm() -- 手动: 按游戏自己的补弹接口调一次, 看服务器怎么答
			local pn = RS:FindFirstChild("PlaneNet")
			local r = pn and pn:FindFirstChild("Rearm")
			if not r then toast("没有 PlaneNet.Rearm"); return end
			task.spawn(function()
				local ok, res = pcall(function() return r:InvokeServer() end)
				local s = `试补弹 Rearm:InvokeServer() → {ok and "返回 " .. fmt(res, 0, 300) or "报错 " .. tostring(res)}`
				note("试", s)
				toast(s)
				dirty = true
			end)
		end
		local function resendDesign(b) -- 手动 (两次点按): 把 lostMask 清掉再发一次自己的设计, 看服务器认不认
			if not ownJSON or not ownArgs then toast("还没抓到自己发出去的 Design (起飞那一刻才有)"); return end
			if os.clock() - armT > 4 then
				armT = os.clock()
				if b then b.Text = "再点一次确认" end
				toast("重发设计: 4 秒内再点一次才发 (服务器可能把飞机重新生成 / 拉回机库)")
				return
			end
			armT = -1e9
			if b then b.Text = "重发设计" end
			local ok, d = pcall(Http.JSONDecode, Http, ownJSON)
			if not ok or type(d) ~= "table" then toast("Design JSON 解不开"); return end
			local n = 0
			local rd = rawget(d, "radials")
			if type(rd) == "table" then
				for _, r in next, rd do
					if type(r) == "table" and rawget(r, "lostMask") ~= nil then r.lostMask = nil; n += 1 end
				end
			end
			local pn = RS:FindFirstChild("PlaneNet")
			local rem = pn and pn:FindFirstChild("Design")
			if not rem then toast("没有 PlaneNet.Design"); return end
			local args = table.pack(Http:JSONEncode(d))
			for i = 2, ownArgs.n do args[i] = ownArgs[i] end
			args.n = math.max(ownArgs.n, 1)
			local okf, err = pcall(function() rem:FireServer(table.unpack(args, 1, args.n)) end)
			local s = `重发设计 (清掉 {n} 条 lostMask, {#args[1]} 字节) → {okf and "已发" or "报错 " .. tostring(err)}; 看下一条收的 Design 里 lostMask 有没有跟着清`
			note("试", s)
			toast(s)
		end
		local function weapTick(dt)
			if not evHooked and os.clock() - hookT > 2 then hookT = os.clock(); pcall(hook) end
			if not anyOn() then return end
			local now, scanned = os.clock(), false
			if (dirty or now - lastScan > 8) and now - lastScan > 2.5 then
				scanned = true
				local ok, err = pcall(scanA)
				if not ok then warn(`[Selfblox] 武器扫描: {tostring(err)}`) end
			end
			apply()
			if F.wprobe and not scanned and now - lastProbe > 10 then
				local ok, err = pcall(probe, false)
				if not ok then warn(`[Selfblox] 武器探针: {tostring(err)}`) end
			end
			acc += dt
			if acc >= 0.5 then
				acc = 0
				say("weap_status", status())
			end
		end
		local function weapLines()
			local L = { `-- 武器: 导弹={tostring(F.wmissile)} 子弹={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} 武器={tostring(F.wall)} {status()}`,
				`  GC 设计表 {stat.des} 张 (不是自家 {stat.unk} / 自家 {stat.ownDes}); 自家 radial 表 {stat.rad} 张; Weapons 事件: {evSummary()}` }
			if srvJSON then L[#L + 1] = `  服务器广播带自己 id 的 Design: {#srvJSON} 字节; 带 lostMask 的 radial: {#srvLost > 0 and table.concat(srvLost, "; ") or "无"}` end
			for i = 1, math.min(#pinsA + #pinsB, 40) do
				local e = pinsA[i] or pinsB[i - #pinsA]
				L[#L + 1] = `  钉[{i}] {e.n} {e.k}={tostring(rawget(e.t, e.k))}{e.g and ` (目标 {e.g})` or ""}`
			end
			local eks = {}
			for nm in pairs(evEx) do eks[#eks + 1] = nm end
			table.sort(eks)
			for _, nm in ipairs(eks) do
				for j, x in ipairs(evEx[nm]) do L[#L + 1] = `  样本 {nm}#{j}: {x}` end
			end
			for i = 1, #traffic do L[#L + 1] = `  {traffic[i]}` end
			return L
		end
		local function probeDump()
			if #secHead == 0 then return {} end
			local L = { sumFull, sumShallow }
			for _, x in ipairs(secHead) do L[#L + 1] = x end
			for _, x in ipairs(secGC) do L[#L + 1] = x end
			for _, x in ipairs(secMod) do L[#L + 1] = x end
			return L, table.concat(secHead, "\n", 2) .. "\n" .. table.concat(secGC, "\n") .. "\n" .. table.concat(secMod, "\n")
		end
		local function partsDump()
			return secParts, table.concat(secParts, "\n")
		end

		feature{ kind = "text", key = "weap_title", label = "── 武器: 挂了武器的飞机起飞后开 ──" }
		feature{ key = "wmissile", label = "无限导弹", set = onSub }
		feature{ key = "wammo", label = "无限子弹", set = onSub }
		feature{ key = "wbomb", label = "无限炸弹", set = onSub }
		feature{ key = "wall", label = "无限武器", set = onAll }
		feature{ kind = "btn", label = "全量探针", fn = function()
			toast("全量探针开始 (要反编译武器模块, 可能卡几秒)…")
			local ok, err = pcall(probe, true)
			toast(ok and `探针 #{probeN}: 结果在 wprobe / wparts (日志或诊断包里)` or `探针出错: {tostring(err)}`)
		end }
		feature{ kind = "btn", label = "试补弹", fn = tryRearm }
		feature{ kind = "btn", label = "重发设计", w = 1, fn = resendDesign }
		feature{ key = "wprobe", def = true, label = "自动探针", w = 1 }
		feature{ kind = "text", key = "weap_status", label = "挂武器的飞机起飞后开开关; 没反应就点 全量探针 再发日志", init = hook, off = function() ncDel("weap") end }
		weapStatus = function() -- 飞机页状态行 (每轮日志) 追加: 没开武器开关也没扫过就什么都不加
			if not (F.wmissile or F.wammo or F.wbomb or scanN > 0) then return "" end
			return ` 武器: 导弹={tostring(F.wmissile)} 子弹={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} {status()}`
		end
		feature{ kind = "dump", key = "weap", dump = weapLines }
		feature{ kind = "dump", key = "wparts", dump = partsDump }
		feature{ kind = "dump", key = "wprobe", dump = probeDump }
		feature{ kind = "tick", tick = weapTick }
	end -- ═════════ 武 完 ═════════
	installWeapons()
end

do -- ═════════ 抓: 抓部件 + 抓界面 (物件名一个都不认) ═════════
	-- 真机 26.10.16.6.96 那份日志 (place=133363783004873 地图=Ugc) 给的事实:
	--   · 能卖的东西是未锚定部件, 身上带 SellReadyAt + SellToken 两个属性 (JellyFish / Revolver / Gem …);
	--     地图上的 Metal / Body / Black 这类装饰件同样未锚定, 但一个属性都没有。
	--     ⟹ 分得开的那条线是「有没有属性」, 不是名字。
	--   · 半径 40 内 84 个, 扫描半径 300 内 936 个 —— 东西不缺, 缺的是挑。
	--   · 界面 3693 个物件, 上一版 16KB 护栏砍掉 3375 个, 报出来的 318 个几乎全是 Label, 按钮反而没露头。
	-- 所以这版: 抓取分三档 (散 / 属 / 全), 锚定的改成直接搬 CFrame; 界面单独一段, 只列可点的, 且能按名字点。
	-- dead = 「速度写进去了但读回来没吃」的件数; pp/btns 为 nil 表示还没清过点 (0 和 没数过 不能混成一个 0)
	local st = { n = 0, pulled = 0, moved = 0, dead = 0, clicked = 0, btns = nil, pp = nil }
	local ppAcc = 0 -- 自动触发的节流: 半秒一轮, 每帧遍历 workspace 一遍不值当

	local function attrCnt(o) -- 属性个数: 「属」这一档就靠它挑, 这游戏的可卖件全带 SellReadyAt/SellToken
		local ok, a = pcall(function() return o:GetAttributes() end)
		if not ok or type(a) ~= "table" then return 0 end
		local n = 0
		for _ in pairs(a) do n += 1 end
		return n
	end
	local function attrTxt(o) -- 属性常常是 Owner / ItemId / SellToken 这类关键信息, 一个不漏地带上
		local ok, a = pcall(function() return o:GetAttributes() end)
		if not ok or type(a) ~= "table" then return "" end
		local t = {}
		for k, v in pairs(a) do t[#t + 1] = `{k}={tostring(v)}` end
		table.sort(t) -- pairs 顺序不保证, 排一下日志才可复现
		return #t > 0 and (" 属:" .. table.concat(t, ",")) or ""
	end
	local function chars() local o = {}; for _, pl in ipairs(Players:GetPlayers()) do local c = pl.Character; if c then o[#o + 1] = c end end; return o end
	local function someones(p, cs) -- 别人身上的零件也是没锚定的部件, 不排掉就会把玩家拽过来
		for _, c in ipairs(cs) do if p:IsDescendantOf(c) then return true end end
		return false
	end
	local function inRadius(radius)
		local r = root()
		if not r then return {}, nil end
		local ok, hit = pcall(function() return workspace:GetPartBoundsInRadius(r.Position, radius) end)
		if not ok or type(hit) ~= "table" then return {}, r end
		local cs, o = chars(), {}
		for _, p in ipairs(hit) do
			pcall(function()
				if p:IsA("BasePart") then o[#o + 1] = { p = p, mine = mine(p), who = someones(p, cs), na = attrCnt(p) } end
			end)
		end
		return o, r
	end
	-- 三档范围。「人物身上的」哪一档都不抓 —— 那是把玩家拽过来, 不是抓东西。
	local RANGE = {
		loose = function(x) return not x.p.Anchored end, -- 散: 没锚定的 (默认; 这游戏的可卖件都在这一档里)
		attr = function(x) return x.na > 0 end,          -- 属: 带属性的 (可卖件带 SellToken, 地图装饰件一个属性都没有)
		all = function() return true end,                -- 全: 连锚定的一起搬 (会把地图件也拖过来, 自己掂量)
	}
	local function targets(radius)
		local all, r = inRadius(radius)
		local keep = RANGE[F.grange] or RANGE.loose -- cycle 存的是 F 不是 S (读错表就永远停在第一档)
		local o = {}
		for _, x in ipairs(all) do if not x.mine and not x.who and keep(x) then o[#o + 1] = x.p end end
		return o, r
	end
	-- 「速度写进去有没有被吃」这件事只能在机器上问出来, 所以写完当场读回来对一遍。
	-- 26.10.16.7.97 真机 641 条: 散件档每帧写 65 个; 半径 400 那 49 条里 272 个件每帧都在写,
	-- 却没有一个进过 1 格以内 (写入/在半径内 = 1.00) —— 客户端写的速度一个都没生效的味儿很足
	-- (所有权在服务端 / 装配体根是锚定的)。所以推法留三档: 自动 = 先写速度, 读回来发现没吃就改搬
	-- CFrame; 只写速度 / 只搬位 是把这两条路分开验的开关, 别再靠猜。
	local function nudge(p, d, dt) -- 直接搬 CFrame: 锚定不锚定、谁握着所有权, 客户端这一侧都认
		local step = math.min(S.gspeed * math.max(dt or 1 / 60, 1 / 240), d.Magnitude - 0.5)
		p.CFrame = p.CFrame + d.Unit * step
		st.moved += 1
	end
	local function pull(dt)
		local list, r = targets(S.gradius)
		st.n = #list
		if not r then return end
		local mode = F.gmode or "auto"
		for _, p in ipairs(list) do
			pcall(function()
				local d = Vector3.new(r.Position.X - p.Position.X, 0, r.Position.Z - p.Position.Z)
				if d.Magnitude < 1 then return end -- 已经到手边, 再推就从人身上穿过去了
				if mode ~= "frame" and not p.Anchored then
					-- 只写水平速度, Y 留给引擎: 三个分量全写死会把地上的东西顶上天
					local v = p.AssemblyLinearVelocity
					local want = Vector3.new(d.Unit.X * S.gspeed, v.Y, d.Unit.Z * S.gspeed)
					p.AssemblyLinearVelocity = want
					st.pulled += 1
					if mode == "auto" then
						local got = p.AssemblyLinearVelocity
						-- 读回来的水平分量对不上 = 这个件不认客户端写的速度, 改搬位置
						if (Vector3.new(got.X, 0, got.Z) - Vector3.new(want.X, 0, want.Z)).Magnitude > S.gspeed * 0.5 then
							st.dead += 1
							nudge(p, d, dt)
						end
					end
				else
					nudge(p, d, dt)
				end
			end)
		end
	end

	-- ── 界面: 3693 个物件里绝大多数是 Label, 真正点得着的是 GuiButton ──
	local function btnText(b) -- ImageButton 自己没有文字, 名字常常是无意义的图, 得去子物件里找一行字
		local ok, t = pcall(function()
			if b:IsA("TextButton") and type(b.Text) == "string" and b.Text ~= "" then return b.Text end
			for _, c in ipairs(b:GetDescendants()) do
				if c:IsA("TextLabel") and type(c.Text) == "string" and c.Text ~= "" then return c.Text end
			end
		end)
		return (ok and t) or ""
	end
	local function guiBtns() -- 全部可点按钮: 不筛可见、不筛尺寸、不设名额 (上一版按可见性筛, 隐着的按钮整个漏掉)
		local o, trees = {}, {}
		local pg = me:FindFirstChildOfClass("PlayerGui")
		if pg then trees[#trees + 1] = pg end
		if ROOT and ROOT ~= pg then trees[#trees + 1] = ROOT end
		for _, tree in ipairs(trees) do
			local okD, list = pcall(function() return tree:GetDescendants() end)
			if okD and type(list) == "table" then
				for _, g in ipairs(list) do
					pcall(function()
						if not g:IsA("GuiButton") or ownGui(g) then return end
						local sz, ap = g.AbsoluteSize, g.AbsolutePosition
						o[#o + 1] = { g = g, s = string.format("%s:%s@%s,%s %sx%s %s%s 「%s」",
							g:GetFullName(), g.ClassName,
							(ap and tostring(math.floor(ap.X))) or "?", (ap and tostring(math.floor(ap.Y))) or "?",
							(sz and tostring(math.floor(sz.X))) or "?", (sz and tostring(math.floor(sz.Y))) or "?",
							g.Visible ~= false and "V" or "v", g.Active == true and "A" or "-", btnText(g)) }
					end)
				end
			end
		end
		table.sort(o, function(a, b) return a.s < b.s end) -- 按全路径排: 同一个菜单的按钮挨在一起, 好扫
		st.btns = #o
		return o
	end
	local function clickAt(b) -- 客户端点不了别人的 Activated, 只能让执行器发一次真鼠标事件
		local sz, ap = b.AbsoluteSize, b.AbsolutePosition
		if not sz or not ap then return false end
		local cx, cy = ap.X + sz.X / 2, ap.Y + sz.Y / 2
		local ok = pcall(function()
			VIM:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
			VIM:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
		end)
		return ok
	end
	local function clickMatched()
		local k = tostring(S.gkey or "")
		if k == "" then toast("先在「按钮名」里填一段字, 空着不点"); return end
		local hit = 0
		for _, x in ipairs(guiBtns()) do
			pcall(function()
				local nm, tx = x.g.Name, btnText(x.g)
				if nm:lower():find(k:lower(), 1, true) or tx:lower():find(k:lower(), 1, true) then
					if clickAt(x.g) then hit += 1 end
				end
			end)
		end
		st.clicked = hit
		toast(`按钮名「{k}」: 点了 {hit} 个`)
	end

	-- ── 收纳槽: 抓到手边只是第一步, 还得替主人按下去 ──
	-- 26.10.16.7.97 真机清单: 全场只有 4 个 ProximityPrompt (Workspace.1.Prompt / MailPart /
	-- Portal.EventInteract / VIPModel.Handle.Prompt), 「秒互动」已经把长按时长改 0、距离拉到 1000,
	-- 剩下的就是发一次触发。键不猜 E —— 问提示自己要 KeyboardKeyCode, 跟不猜物件名一个道理。
	local function firePrompt(pp)
		if type(fireproximityprompt) == "function" then -- 执行器直发 (Delta 有): 不挑键、不挑距离、不挑朝向
			if pcall(fireproximityprompt, pp) then return true end
		end
		return pcall(function() -- 退回发一次真键盘 (按下 + 抬起, 只按不抬下一次就不认了)
			local k = pp.KeyboardKeyCode
			VIM:SendKeyEvent(true, k, false, game)
			VIM:SendKeyEvent(false, k, false, game)
		end)
	end
	local ppList, ppListT = nil, -1e9
	local function promptsNear(force)
		-- 缓存 1 秒: 自动档半秒一轮, 每轮都全树遍历一次, 真机大地图几万个物件是能感知的卡顿。
		-- 代价是新冒出来的提示最多晚 1 秒才被看见; 手动按「触发提示」传 force 拿当场的新清单。
		if not force and ppList and os.clock() - ppListT < 1 then return ppList end
		local r = root()
		local o = {}
		local okD, list = pcall(function() return workspace:GetDescendants() end)
		if not okD or type(list) ~= "table" then ppList, ppListT = o, os.clock() return o end
		for _, d in ipairs(list) do
			pcall(function()
				if not d:IsA("ProximityPrompt") or not d.Enabled then return end
				local par = d.Parent
				if not par or not par:IsA("BasePart") then return end
				if r and (par.Position - r.Position).Magnitude > S.promptdist then return end
				o[#o + 1] = d
			end)
		end
		ppList, ppListT = o, os.clock()
		return o
	end
	local function firePrompts(quiet, force)
		local o, sent = promptsNear(force), 0
		for _, pp in ipairs(o) do if firePrompt(pp) then sent += 1 end end
		st.pp = #o
		if not quiet then toast(`提示: 范围内 {#o} 个, 发出去 {sent} 个`) end
	end

	local function grabLines(forLog) -- 现场清单: 不筛、不猜、不设名额, 按距离从近到远排, 截断只砍最远的
		local r = root()
		local L = {}
		if not r then L[#L + 1] = "没有角色 (进游戏再点诊断打包)"; return L end
		L[#L + 1] = string.format("角色位置=(%.0f,%.0f,%.0f) 范围=%s 抓取半径=%s 拉力=%s 扫描半径=%s 按钮名=%s",
			r.Position.X, r.Position.Y, r.Position.Z, tostring(F.grange), tostring(S.gradius), tostring(S.gspeed), tostring(S.gscan), tostring(S.gkey))
		local all = inRadius(S.gscan)
		local nA, nL, nAt = 0, 0, 0
		local rows = {}
		for _, x in ipairs(all) do
			nA += 1
			if not x.mine and not x.who then
				if not x.p.Anchored then nL += 1 end
				if x.na > 0 then nAt += 1 end
			end
			pcall(function()
				local p = x.p
				rows[#rows + 1] = { d = (p.Position - r.Position).Magnitude, s = string.format("%s/%s 锚%s (%.0f,%.0f,%.0f) 尺寸(%.0f,%.0f,%.0f) 速%.1f%s%s",
					p.Name, p.ClassName, p.Anchored and "A" or "a", p.Position.X, p.Position.Y, p.Position.Z,
					p.Size.X, p.Size.Y, p.Size.Z, p.AssemblyLinearVelocity.Magnitude,
					(if x.mine then " 我" elseif x.who then " 人" else ""), attrTxt(p)) }
			end)
		end
		table.sort(rows, function(a, b) return a.d < b.d end) -- 近的排前面: 32KB 砍掉的是最远的地图件, 手边一个不丢
		L[#L + 1] = `-- 扫描半径内部件 {nA} 个, 其中 未锚定非人物 {nL} 个 / 带属性非人物 {nAt} 个 (近 → 远, 最多列 32KB)`
		local used, cut = 0, 0
		for i, x in ipairs(rows) do
			local line = string.format("  %6.1f %s", x.d, x.s)
			if used + #line > 32768 then cut = #rows - i + 1; break end
			L[#L + 1] = line
			used += #line
		end
		if cut > 0 then L[#L + 1] = `  …还有 {cut} 个没列(超32KB)` end
		-- 收纳槽要么是 ProximityPrompt, 要么是某个名字的触发块; Remote 是「推进去怎么算数」的另一条路。两样都全列。
		local pr = {}
		local okD, list = pcall(function() return workspace:GetDescendants() end)
		local nAll = 0
		if okD and type(list) == "table" then
			for _, d in ipairs(list) do
				pcall(function()
					nAll += 1
					if d:IsA("ProximityPrompt") then
						local par = d.Parent
						pr[#pr + 1] = string.format("  提示 %s 长按=%.1f 距离=%.0f 视线=%s 开=%s 离角色=%.0f", (par and par:GetFullName()) or "?",
							d.HoldDuration, d.MaxActivationDistance, tostring(d.RequiresLineOfSight), tostring(d.Enabled),
							(par and par:IsA("BasePart")) and (par.Position - r.Position).Magnitude or -1)
					end
				end)
			end
		end
		table.sort(pr)
		L[#L + 1] = `-- workspace 共 {nAll} 个物件, 其中 ProximityPrompt {#pr} 个 (全列)`
		for _, x in ipairs(pr) do L[#L + 1] = x end
		local rem = {}
		for _, tree in ipairs({ RS, workspace }) do
			local okR, rl = pcall(function() return tree:GetDescendants() end)
			if okR and type(rl) == "table" then
				for _, d in ipairs(rl) do pcall(function() if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then rem[#rem + 1] = `  {d.ClassName} {d:GetFullName()}` end end) end
			end
		end
		table.sort(rem)
		L[#L + 1] = `-- Remote {#rem} 个 (全列)`
		for _, x in ipairs(rem) do L[#L + 1] = x end
		-- 界面: 整棵树几万个物件, 全列会把上面三段全冲掉, 所以这一段只收可点的 ——
		-- 但「可点」不是筛选出来的猜测, 是 GuiButton 这个类; 隐着的、Active=false 的一个不落。
		local gb = guiBtns()
		L[#L + 1] = `-- 界面可点按钮 {#gb} 个 (按全路径排, 最多列 32KB; 「」里是它自己或子物件上的文字)`
		local u2, cut2 = 0, 0
		for i, x in ipairs(gb) do
			local line = "  " .. x.s
			if u2 + #line > 32768 then cut2 = #gb - i + 1; break end
			L[#L + 1] = line
			u2 += #line
		end
		if cut2 > 0 then L[#L + 1] = `  …还有 {cut2} 个没列(超32KB)` end
		local grabKey = if F.pull or F.autopull then tostring(nL) else tostring(nL > 0)
		local sig = if forLog then `{grabKey}:{nAt}:{#pr}:{#rem}:{#gb}:{tostring(F.grange)}:{tostring(S.gradius)}:{tostring(S.gspeed)}:{tostring(S.gscan)}:{tostring(S.gkey)}` else nil
		return L, sig
	end
	feature{ kind = "page", id = "grab", tab = "抓", info = function()
		-- info 里只数不推: 关着也报半径内有几个, 才知道是半径小了还是这游戏根本没散件; 推的动作只在开关/按住时发生
		local list = targets(S.gradius)
		st.n = #list
		-- 「没吃」是这次真机最缺的那个数: 速度写进去但读回来对不上, 说明这个件不认客户端写的速度。
		-- 界面按钮/提示 没清点过就写「未清点」, 不写 0 —— 0 和 没数过 混成一个 0 会当成「这游戏没按钮」。
		return string.format("按住=%s 自动=%s 范围=%s 推法=%s 半径内=%d 速度写=%d 没吃=%d 搬位=%d 累计=%d 提示=%s 界面按钮=%s",
			tostring(F.pull == true), tostring(F.autopull), tostring(F.grange), tostring(F.gmode or "auto"), st.n,
			st.pulled, st.dead, st.moved, st.pulled + st.moved,
			tostring(st.pp or "未清点"), tostring(st.btns or "未清点"))
	end }
	feature{ kind = "hold", key = "pull", label = "抓取", h = 36 } -- 页签已经叫「抓」, 同名会让 findBtn 抓错按钮
	feature{ key = "autopull", label = "自动抓" }
	feature{ kind = "cycle", key = "grange", save = "grange", def = "loose", cycle = { "loose", "attr", "all" },
		text = { loose = "范围 散件", attr = "范围 带属性", all = "范围 全部" }, lit = true }
	feature{ kind = "cycle", key = "gmode", save = "gmode", def = "auto", cycle = { "auto", "vel", "frame" },
		text = { auto = "推法 自动", vel = "推法 只写速度", frame = "推法 只搬位" }, lit = true }
	feature{ kind = "num", key = "gradius", def = 40, label = "半径" } -- 原写「抓取半径」: 4 汉字≈48px, 半行标签槽只有 46px, 末字被切
	feature{ kind = "num", key = "gspeed", def = 60, label = "拉力" }
	feature{ kind = "num", key = "gscan", def = 300, label = "扫描半径", w = 1 }
	feature{ kind = "str", key = "gkey", def = "", label = "按钮名" }
	feature{ kind = "btn", label = "点按钮", fn = clickMatched, w = 1 }
	feature{ kind = "btn", label = "触发提示", fn = function() firePrompts(false, true) end, w = 1 }
	feature{ key = "autoprompt", label = "自动触发" } -- 默认关: 半秒发一次全场提示, 主人没要求就别自己按
	feature{ kind = "tick", tick = function(dt)
		if F.pull or F.autopull then pull(dt) end
		if F.autoprompt then
			ppAcc += dt or 1 / 60
			if ppAcc >= 0.5 then ppAcc = 0; firePrompts(true) end -- 自动的不出提示音, 不然半秒一条把日志冲掉
		end
	end }
	feature{ kind = "dump", key = "grab", dump = grabLines }
	feature{ kind = "text", key = "grab_status", label = "散=未锚定 属=带属性 全=连锚定搬" }
end

do -- ═════════ 弹: 子弹追踪 (自己刚打出去的弹丸, 每帧朝目标拐一点; 参数全在页里) ═════════
	-- 认弹丸不认名字: 各家游戏的弹丸叫 Bullet / Projectile / 随机 GUID / 空名字都有, 认名字等于绑定某一张图。
	-- 能认的只有三件事 —— 这几帧刚出现在 workspace 里、没锚定、速度够快; 再加一条离自己不远 (弹是从自己枪口出来的)。
	-- 人物身上的零件一律不算 (那是人, 不是弹)。
	-- 拐弯只改方向、不改大小: 弹丸的命中判定多半看速度或者靠 Touched, 速度一改小就落地或者根本不触发。
	local cand, live = {}, {} -- 这一帧新出现的零件 / 正在追的 { p = 零件, lv = LinearVelocity 约束, born = 认下来的时刻 }
	local stat = { seen = 0, lock = 0, noTgt = 0 } -- 诊断: 认下来几颗 / 拐了几次 / 有弹没目标几帧
	local lastTgt, statT = nil, 0
	local function rot(v, axis, rad) -- 罗德里格斯: v 绕 axis 转 rad 弧度。只做向量运算, 不建 CFrame —— 每帧每颗弹一次, 少一份垃圾
		local c, s = math.cos(rad), math.sin(rad)
		return v * c + axis:Cross(v) * s + axis * (axis:Dot(v) * (1 - c))
	end
	local function spawn(d) -- 只排进候选, 重活留到每帧去做: 地图流式加载会一口气灌进来几千个零件
		if not F.bhome or not d:IsA("BasePart") then return end
		if #cand >= 256 then table.clear(cand) end -- 一帧里灌进太多时整批丢掉重来: 弹丸总是刚生成的, 老的候选本来也来不及认
		cand[#cand + 1] = d
	end
	local function targets() -- 每帧一次 (不是每颗弹一次): 活着的敌对目标
		local o, myTeam = {}, me.Team
		for _, pl in ipairs(Players:GetPlayers()) do
			if pl ~= me and not (F.bteam and myTeam ~= nil and pl.Team == myTeam) then
				local c = pl.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				local core = c and c:FindFirstChild("HumanoidRootPart")
				if h and core and h.Health > 0 then
					local part = core
					if F.bpart == "head" then part = c:FindFirstChild("Head") or core end -- 没有 Head 就退回根件, 别整个目标丢掉
					o[#o + 1] = { pos = part.Position, vel = part.AssemblyLinearVelocity, name = pl.DisplayName or pl.Name }
				end
			end
		end
		return o
	end
	local function aimTick(dt) -- 每帧: 候选转正 → 逐颗拐向目标
		local now, r, step = os.clock(), root(), math.max(dt or 0, 0)
		-- 1) 候选转正。只判这一帧新出现的零件, 判完就清空: 地上那些不动的散件不该每帧重判一遍
		if r then
			local max = math.max(1, math.floor(nn(S.bmax) + 0.5)) -- nn: _G.SB 里手抄成字符串也别让整页每帧抛错
			local o = {}
			for _, p in ipairs(cand) do
				if #o >= max - #live then break end
				pcall(function()
					if not p.Parent or p.Anchored then return end
					if (p.Position - r.Position).Magnitude > S.bradius then return end -- 别人的弹 / 远处的零件: 半径按「自己枪口能打到哪」给
					if p.AssemblyLinearVelocity.Magnitude < S.bspdmin then return end -- 站着不动的零件不是弹
					if mine(p) or isChar(p) then return end
					o[#o + 1] = { p = p, lv = p:FindFirstChildOfClass("LinearVelocity"), born = now }
				end)
			end
			for _, e in ipairs(o) do live[#live + 1] = e; stat.seen += 1 end
		end
		table.clear(cand)
		-- 2) 逐颗拐弯。任何一颗出问题 (零件被删、属性读到 nil) 只丢它自己, 不连累别的
		local tg = nil
		for i = #live, 1, -1 do
			local e = live[i]
			local keep = false
			local ok = pcall(function()
				local p = e.p
				if not p.Parent or p.Anchored or now - e.born > S.blife then return end -- 到时间没打中就当它飞丢了, 别一直追着算
				local v = p.AssemblyLinearVelocity
				local sp = v.Magnitude
				if sp < 1 then return end
				if not tg then tg = targets() end
				local dir, best, bestAng = v.Unit, nil, nil
				for _, t in ipairs(tg) do
					local d = t.pos - p.Position
					local dist = d.Magnitude
					if dist > 0.5 and dist <= S.brange then -- 超出射程的不算目标
						local ang = math.deg(math.acos(math.clamp(dir:Dot(d.Unit), -1, 1)))
						if ang <= S.bfov and (bestAng == nil or ang < bestAng) then best, bestAng = t, ang end -- 同一颗弹只咬最正对的那个
					end
				end
				if not best then stat.noTgt += 1; keep = true; return end -- 没目标不算失败: 弹还在飞, 下一帧说不定就进射角了
				local fly = (best.pos - p.Position).Magnitude / sp -- 飞过去还要多久
				local want = best.pos + best.vel * (fly * S.blead) - p.Position -- 提前量: 按飞行时间推到目标届时的位置
				if want.Magnitude < 0.5 then keep = true; return end
				local wdir = want.Unit
				local maxRad = math.rad(S.bturn) * step -- 每帧最多拐这么多: 这就是「转向速度」, 调大 = 拐得急
				local ang = math.acos(math.clamp(dir:Dot(wdir), -1, 1))
				local ndir = wdir
				if ang > maxRad then
					local axis = dir:Cross(wdir)
					ndir = axis.Magnitude < 1e-4 and wdir or rot(dir, axis.Unit, maxRad) -- 正对着或者正背着时叉积为零, 直接给目标方向
				end
				if e.lv then -- 用 LinearVelocity 驱动的弹: 游戏每帧按约束重算速度, 只写零件速度会被立刻盖回去, 得改约束本身
					pcall(function()
						if e.lv.RelativeTo == Enum.ActuatorRelativeTo.World and e.lv.Parent then e.lv.VectorVelocity = ndir * e.lv.VectorVelocity.Magnitude end
					end)
				end
				p.AssemblyLinearVelocity = ndir * sp -- 方向换成新的, 大小原样保留
				stat.lock += 1
				lastTgt = best.name
				keep = true
			end)
			if not ok or not keep then table.remove(live, i) end
		end
		statT += step -- 页上那行状态: 四分之一秒刷一次就够, 每帧写字反而看不清
		if statT >= 0.25 then statT = 0; say("aim_status", `追 {#live} · 目标 {tostring(lastTgt)} · 认 {stat.seen} · 无目标 {stat.noTgt} · 偏转 {stat.lock}`) end
	end
	local function aimOff() table.clear(cand); table.clear(live); lastTgt, statT = nil, 0 end
	local function aimLines()
		local L = { `追={#live} 认={stat.seen} 偏转={stat.lock} 无目标={stat.noTgt} 目标={tostring(lastTgt)}` }
		if #live == 0 then L[#L + 1] = "  没有在追的弹丸: 开着「追踪」打一发再看 (射线类武器没有实体弹丸, 这页认不到)" end
		for _, e in ipairs(live) do
			local p = e.p
			L[#L + 1] = string.format("  %s 速=%.0f 龄=%.1fs%s", p:GetFullName(), nn(p.AssemblyLinearVelocity.Magnitude), os.clock() - e.born, e.lv and " (LinearVelocity)" or "")
		end
		return L
	end
	feature{ kind = "page", id = "aim", tab = "弹", info = function() -- info 只读不写: 打包诊断时不能顺手拐一下弹
		return `追={#live} 目标={tostring(lastTgt)} 认={stat.seen} 偏转={stat.lock} 无目标={stat.noTgt} 转向={S.bturn}°/s 视角={S.bfov}°`
	end }
	-- 每帧连接挂在开关本身上 (和漂移那条一样): 关着就一帧都不跑, 不用在 tick 里自己判一遍
	feature{ key = "bhome", save = "bhome", label = "追踪", w = 1, init = function() on(workspace.DescendantAdded, spawn) end, tick = aimTick, off = aimOff }
	feature{ key = "bteam", save = "bteam", def = true, label = "忽略队友" }
	feature{ kind = "cycle", key = "bpart", save = "bpart", def = "core", cycle = { "core", "head" },
		text = { core = "瞄 身体", head = "瞄 头" }, lit = true }
	feature{ kind = "num", key = "bturn", def = 90, label = "转向°/s" } -- 每帧最多拐多少: 60 以下像导弹, 180 以上基本是贴脸拐
	feature{ kind = "num", key = "bfov", def = 60, label = "视角°" }     -- 目标要在弹丸前进方向的这个锥体内才算
	feature{ kind = "num", key = "brange", def = 500, label = "目标距" }
	feature{ kind = "num", key = "bmax", def = 3, label = "个数" }       -- 同时追几颗, 多了会互相抢目标
	feature{ kind = "num", key = "blife", def = 2, label = "秒" }        -- 一颗弹最多追多久, 追不上就放掉
	feature{ kind = "num", key = "bspdmin", def = 10, label = "最低速" } -- 低于这个速度的不认成弹 (地上的散件)
	feature{ kind = "num", key = "bradius", def = 300, label = "弹半径" } -- 只认离自己这么近的弹, 免得替别人拐
	feature{ kind = "num", key = "blead", def = 0.5, label = "提前量" }   -- 0 = 打目标当前位置, 1 = 全按飞行时间预判
	feature{ kind = "text", key = "aim_status", label = "开着「追踪」打一发再看这行; 射线武器没有实弹, 认不到弹丸" }
	feature{ kind = "dump", key = "aim", dump = aimLines }
end

-- ───────── 启动: 按清单建页 / 控件 / 每帧连接; 一个功能装不上不拖累别的 (记下来, 页里写一行) ─────────
local only = opt("only", nil) -- _G.SB.only = {"moc","sibs"} 只装一部分
local function wanted(id) return type(only) ~= "table" or table.find(only, id) ~= nil end
for _, e in ipairs(FEATURES) do if e.kind == "page" and wanted(e.id) then ACTIVE[#ACTIVE + 1] = e end end
local pages, tabBtns, BUILT, FAILED = {}, {}, {}, {}
local activePage
local function pageHeight(pg)
	local h = 0
	for _, child in ipairs(pg:GetChildren()) do
		if child.ClassName ~= "UIListLayout" then
			local y = child.Size and child.Size.Y
			local n = y and y.Offset or 0
			if child.AutomaticSize == Enum.AutomaticSize.Y then n = math.max(n, child.AbsoluteSize.Y) end
			h += n
		end
	end
	return h
end
fitActivePage = function()
	local pg = pages[activePage]
	local v = cam0 and cam0.ViewportSize or vp
	if not pg or v.Y <= 0 then return end
	local maxY = math.max(v.Y - ROW * 2 - pageHeight(pg) - 8, 0) -- 标题+页签+当前页+8px 底边距
	local p = title.Position
	local y = math.clamp(p.Y.Offset, 0, maxY)
	if y ~= p.Y.Offset then title.Position = UDim2.fromOffset(p.X.Offset, y); save("pos", { p.X.Offset, y }) end
end
local function show(name)
	for n, pg in pairs(pages) do pg.Visible = n == name; lit(tabBtns[n], n == name) end
	activePage = name
	fitActivePage()
	save("tab", name)
end
do
	local page, pid, cur, used, curH
	for _, e in ipairs(FEATURES) do
		local k = e.kind or "toggle"
		if k == "page" then
			page, pid, cur = nil, e.id, nil
			if wanted(e.id) then
				page = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = ord() }, body)
				mk("UIListLayout", { Padding = UDim.new(0, 0) }, page)
				pages[e.id] = page
				tabBtns[e.id] = btn(tabs, e.tab, function() show(e.id) end, 1 / #ACTIVE)
			end
		elseif page then
			local parent, w, controlW = page, e.w or ((if k == "text" then 1 else 0.5)), nil
			if NOUI[k] then w = 1
			elseif w < 1 then -- 半行控件两两并一行; 行高变了或装不下就另起一行
				local h = e.h or ROW
				if not cur or used + w > 1.001 or curH ~= h then cur, used, curH = row(page, e.h), 0, h end
				used, parent, controlW = used + w, cur, w
			elseif e.h then
				cur, used, curH = row(page, e.h), 0, nil -- 全宽控件也按声明高度填满单独一行; 后续半行另起行
				parent, controlW = cur, 1
			else cur = nil end
			local ok, err = pcall(function()
				KIND[k](e, parent, controlW)
				if e.init then e.init(page) end
			end)
			if ok then
				e._page = pid
				BUILT[#BUILT + 1] = e
				if e.dump then DUMP[e.key] = e.dump end
				if e.tick then on(e.sig == "render" and RunService.PreRender or RunService.PreSimulation, function(dt) if not e.key or F[e.key] then e.tick(dt) end end) end
				if e.loop then task.spawn(function() -- 慢循环: 每 every 秒一轮, 开关开着才跑; 每一轮 pcall (task.spawn 里的错不会自己恢复, 一次出错不能让它永久死掉)
					while alive do
						task.wait(type(e.every) == "function" and e.every() or e.every or 1)
						if alive and (not e.key or F[e.key]) then
							local ok2, err2 = pcall(e.loop)
							if not ok2 then if e.onerr then e.onerr(err2) else warn(`[Selfblox] {(e.label or e.key)}: {tostring(err2)}`) end end
						end
					end
				end) end
			else
				local what = e.label or e.key or k
				FAILED[#FAILED + 1] = `{pid} {what}: {tostring(err)}`
				warn(`[Selfblox] {FAILED[#FAILED]}`)
				text(page, `✗ {what}`)
			end
		end
	end
end
if #ACTIVE > 0 then show(pages[opt("tab", "moc")] and opt("tab", "moc") or ACTIVE[1].id) end
do -- 旧版本留在 Selfblox.json 里的键本版不读不写 (真机日志的配置行里 oignore / steeropen / dbrake 就是这种): 清一次, 有删才写盘
	local stale = 0
	for k in pairs(saved) do if not KNOWN[k] then saved[k] = nil; stale += 1 end end
	if stale > 0 and writefile then pcall(function() writefile(FILE, Http:JSONEncode(saved)) end) end
end

pageInfos = function() -- 各页状态, 一页一行 (给日志 / 诊断快照用): 清单行按 开关=值 生成, 页自己的 info() 追加详细状态
	local o = {}
	for _, p in ipairs(ACTIVE) do
		local ok, v = pcall(function()
			local t = {}
			for _, e in ipairs(BUILT) do
				if e._page == p.id then
					local k = e.kind or "toggle"
					if k == "toggle" then t[#t + 1] = `{e.label}={tostring(F[e.key])}`
					elseif k == "num" then t[#t + 1] = `{e.key}={tostring(S[e.key])}`
					elseif k == "cycle" then t[#t + 1] = `{e.key}={tostring(F[e.key])}`end
				end
			end
			if p.info then t[#t + 1] = p.info() end
			return table.concat(t, " ")
		end)
		o[#o + 1] = `{p.id} {(ok and tostring(v) or ("INFO 报错: " .. tostring(v)))}`
	end
	return o
end

local function dumpLines()
	local L = { "==== Selfblox 诊断 " .. os.date("%Y-%m-%d ") .. clock(true) .. " ====",
		`脚本={VERSION} 页签={tostring(saved.tab)} place={game.PlaceId} 地图={tostring(game.Name)}`,
		`配置 {Http:JSONEncode(saved)}`,
		`执行器 isfile={tostring(isfile ~= nil)} writefile={tostring(writefile ~= nil)} appendfile={tostring(appendfile ~= nil)} setclipboard={tostring(setclipboard ~= nil)} gethui={tostring(gethui ~= nil)} hookmetamethod={tostring(hookmetamethod ~= nil)} newcclosure={tostring(newcclosure ~= nil)} getnamecallmethod={tostring(getnamecallmethod ~= nil)}`,
		"角色 " .. tostring(me.Name) .. " 队=" .. tostring(me.Team and me.Team.Name) .. " 坐=" .. tostring(hum() and hum().SeatPart and (hum().SeatPart:GetFullName())) .. " 根=" .. tostring(root() and root().Anchored) }
	local r = root()
	if r then L[#L + 1] = string.format("角色 位置=(%.0f,%.0f,%.0f) 速度=%.0f 血=%s", r.Position.X, r.Position.Y, r.Position.Z, r.AssemblyLinearVelocity.Magnitude, tostring(hum() and hum().Health)) end
	L[#L + 1] = "-- 模块状态"
	for _, line in ipairs(pageInfos()) do L[#L + 1] = `  {line}`end
	for _, f in ipairs(FAILED) do L[#L + 1] = `  ✗ {f}`end
	for _, k in ipairs(dumpKeys()) do local o, lines = pcall(DUMP[k], false); L[#L + 1] = `-- {k} dump`; if o then for _, x in ipairs(lines) do L[#L + 1] = "  " .. tostring(x) end else L[#L + 1] = "  dump 报错: " .. tostring(lines) end end
	if isfile and isfile(LOGFILE) and readfile then local okr, t = pcall(readfile, LOGFILE); if okr and type(t) == "string" then L[#L + 1] = "-- 日志尾部"; L[#L + 1] = t:sub(-1500) end end
	return L
end
dumpNow = function()
	local txt = table.concat(dumpLines(), "\n")
	local savedOk = false
	if writefile then
		local okw, errw = pcall(writefile, DUMPFILE, txt)
		savedOk = okw
		if not okw then warn(`[Selfblox] 诊断写入失败: {tostring(errw)}`) end
	end
	if setclipboard then pcall(setclipboard, txt) end
	toast(`诊断 {#txt} 字节` .. (if savedOk then ` → {DUMPFILE} / 剪贴板` else "（文件写入失败）"))
end
_G.SB_DUMP = dumpNow

_G.SB_UNLOAD = function()
	if not alive then return end -- 重入保护: 连着卸两次, 第二遍会在已经 Destroy 的 gui 上炸
	alive = false
	for _, release in ipairs(heldReleases) do pcall(release) end -- 按住途中卸载: 把还按着的功能松开 (闪灯循环自己看 alive, 不用在这里通知)
	for _, e in ipairs(BUILT) do if e.off then pcall(e.off) end end -- 一个功能清理炸了不能拦住其他的
	for _, c in ipairs(conns) do c:Disconnect() end
	gui:Destroy()
	FX:Destroy()
	_G.SB_DUMP = nil -- 卸载后调它会摸到已经 Destroy 的实例: dumpLines 里 pageInfos 和各页 DUMP 都不看 alive
	_G.SB_UNLOAD = nil
end
print(`[Selfblox] {VERSION} · {#ACTIVE} 模块 · _G.SB_UNLOAD() 卸载`)
