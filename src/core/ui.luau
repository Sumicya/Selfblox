-- ───────── UI: 一个 ScreenGui, 标题条(原生 UIDragDetector 拖) + 页签 + 每模块一页 ─────────
local FONT, WHITE = Enum.Font.GothamBold, Color3.new(1, 1, 1)
local BG, ON, OFF = Color3.fromRGB(20, 22, 28), Color3.fromRGB(38, 125, 85), Color3.fromRGB(48, 50, 60)
local LIT, CLEAR = Color3.fromRGB(150, 235, 170), 0.9 -- CLEAR = 面板底色透明度
local function lit(b, on) b.BackgroundColor3 = on and ON or OFF; b.TextColor3 = on and LIT or WHITE end -- 开着/按着/当前页: 底色只剩 10%, 看不出颜色, 状态靠字色
local PW, ROW = 184, 26 -- 面板宽 200 → 184, 半行按钮 100 → 92; 名字避开下面的控件表 W
local BODY_MAX_H = 420 -- 菜单固定视口高度, 超出内容通过上下滚动查看
local gui = mk("ScreenGui", { Name = "Selfblox", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 99999 }, ROOT)
local runtimeHooks = { pageInfos = nil, dumpNow = nil, FX = nil } -- finalize/HUD 填充的晚绑定运行时引用
local function ownGui(g) local p = g; while p do if p == gui or p == runtimeHooks.FX then return true end; p = p.Parent end; return false end -- 自家界面物件: moc 的界面探针和 grab 的按钮清单共用

-- 167: 字号统一小: 控件 10 / 小字 9 / 组头 10 / 标题 11 (原来 11/12/13/14/16 混着, 挤进 1/3 格的反而更小)
local TS, TS_TIP, TS_HEAD, TS_TITLE = 10, 9, 10, 11
local BASE = { BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = TS, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center }
local ORD = 0
local function ord() ORD = ORD + 1; return ORD end -- UIListLayout 按创建顺序排
local function ui(cls, parent, w, props) -- w=nil 整行, w=0.5 半行
	local i = trackInstance(Instance.new(cls))
	for k, v in pairs(BASE) do i[k] = v end
	i.Size, i.LayoutOrder = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), ord()
	for k, v in pairs(props or {}) do i[k] = v end
	i.Parent = parent
	return i
end
local function row(parent, h)
	local f = mk("Frame", { Size = UDim2.new(1, 0, 0, h or ROW), BackgroundTransparency = 1, LayoutOrder = ord() }, parent)
	mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 0) }, f)
	return f
end
-- 帮助行要能自己长高: 184px 宽里放不下的会换行, 而 ui() 给的是固定 26px 高, 第二行等于写了看不见。
local function text(parent, s, w) return ui("TextLabel", parent, w, { Text = s, BackgroundTransparency = 1, TextSize = TS_TIP, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd }) end -- 158: 说明压一行小字, 放不下末尾省略 (主人选「压成一行小字」)
local function btn(parent, s, fn, w)
	local b = ui("TextButton", parent, w, { Text = s })
	on(b.Activated, function() fn(b) end)
	return b
end
local function toggle(parent, s, init, fn, w) -- 返回 set(v): 代码里也能翻状态 (第二个返回值是按钮本身, 排版用)
	local b, st = ui("TextButton", parent, w), nil
	local function set(v, quiet) st = v; b.Text = s .. ((if v then " 开" else " 关")); lit(b, v); if not quiet then fn(v) end end
	set(init, true)
	on(b.Activated, function() set(not st) end)
	return set, b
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
	local releaseOnClose = function() release(nil) end
	heldReleases[#heldReleases + 1] = releaseOnClose
	currentScope():defer(releaseOnClose)
	on(b.InputBegan, function(i)
		if tap(i) and not held then
			held, input = true, i
			lit(b, true)
			local ok, applied = pcall(fn, true)
			if not ok or applied == false then release(nil) end
		end
	end)
	on(b.InputEnded, release)
	on(UIS.InputEnded, release) -- 全局兜底: 指针在哪儿松手都算
	on(UIS.WindowFocusReleased, function() release(nil) end)
	return b
end
local function num(parent, s, S, k, w, savek) -- 直接绑 S[k], 改完自动存盘; savek 缺省 = k
	local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, parent) -- 整行分两格: 左 0.6 标签, 右 0.4 输入框 (157: 标签槽 0.5→0.6, 4+ 汉字不再切)
	if s then ui("TextLabel", f, nil, { Text = s, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) }) end -- 158: 对称 0.5/0.5 (157 的 0.6/0.4 把居中搞歪了, 主人「居中给你改成东倒西歪」)
	local tb = mk("TextBox", { Size = UDim2.fromScale((if s then 0.5 else 1), 1), Position = UDim2.fromScale((if s then 0.5 else 0), 0), BackgroundTransparency = 1, Font = FONT, TextSize = TS, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[k]), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
	on(tb.FocusLost, function() local v = tonumber(tb.Text); if v and v == v and v ~= math.huge and v ~= -math.huge then S[k] = v; save(savek or k, v) end; tb.Text = tostring(S[k]) end) -- nan/inf 存进配置会让 JSONEncode 抛错, 之后每次改设置都失败
	return f
end

local cam0 = workspace.CurrentCamera
local vp = (cam0 and cam0.ViewportSize) or Vector2.new(800, 600) -- 相机还没就绪时读 ViewportSize 直接抛错, 面板一个都建不出来
local pos = opt("pos", { vp.X / 2 - PW / 2, vp.Y * 0.3 })
local title = mk("TextButton", { Name = "SB_Title", Size = UDim2.fromOffset(PW, ROW), Position = UDim2.fromOffset(math.clamp(pos[1], 0, math.max(vp.X - PW, 0)), math.clamp(pos[2], 0, math.max(vp.Y - ROW, 0))), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Font = FONT, TextSize = TS_TITLE, TextColor3 = WHITE, Text = VERSION, TextXAlignment = Enum.TextXAlignment.Center, AutoButtonColor = false }, gui)
mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, title)
local bodyH = math.max(ROW * 2, math.min(BODY_MAX_H, vp.Y - ROW * 2 - 12))
local folded = opt("fold", false)
local body = mk("Frame", { Name = "SB_Body", Size = UDim2.fromOffset(PW, bodyH), Position = title.Position + UDim2.fromOffset(0, ROW), BackgroundColor3 = BG, BackgroundTransparency = CLEAR, BorderSizePixel = 0, Visible = not folded }, gui)
local gesture = newFoldGesture(function() folded = not folded; body.Visible = not folded; save("fold", folded) end)
on(title.InputBegan, gesture.begin)
on(UIS.InputChanged, gesture.move) -- 触屏/鼠标移动达到阈值立即取消点击
on(UIS.InputEnded, gesture.finish) -- 全局松开兜底
on(UIS.WindowFocusReleased, gesture.cancel)
on(title:GetPropertyChangedSignal("Position"), function() body.Position = title.Position + UDim2.fromOffset(0, ROW) end)
local tabs = row(body)
tabs.Size = UDim2.new(1, 0, 0, ROW)
local scroll = mk("ScrollingFrame", { Name = "SB_MenuScroll", Position = UDim2.fromOffset(0, ROW), Size = UDim2.new(1, 0, 1, -ROW), Active = true, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageTransparency = 0.25, VerticalScrollBarInset = Enum.ScrollBarInset.None, ScrollingDirection = Enum.ScrollingDirection.Y, CanvasSize = UDim2.new(0, 0, 0, 0), ElasticBehavior = Enum.ElasticBehavior.WhenScrollable }, body)
mk("UIPadding", { PaddingBottom = UDim.new(0, 4) }, scroll)
local fitActivePage -- 视口变化时夹住标题栏; 短页收掉多余高度, 长页仍由菜单滚动
fitActivePage = function()
	local v = cam0 and cam0.ViewportSize or vp
	if v.X <= 0 or v.Y <= 0 then return end
	local contentH = scroll.CanvasSize.Y.Offset
	local h = math.max(ROW * 2, math.min(BODY_MAX_H, v.Y - ROW * 2 - 12, ROW + contentH + 4))
	body.Size = UDim2.fromOffset(PW, h)
	local p = title.Position
	local y = math.clamp(p.Y.Offset, 0, math.max(v.Y - ROW - h - 8, 0))
	local x = math.clamp(p.X.Offset, 0, math.max(v.X - PW, 0))
	if x ~= p.X.Offset or y ~= p.Y.Offset then title.Position = UDim2.fromOffset(x, y); save("pos", { x, y }) end
end
local drag = mk("UIDragDetector", { BoundingUI = gui }, title)
on(drag.DragStart, gesture.drag) -- 只有实际进入拖动状态才取消本次点击
on(drag.DragEnd, function() save("pos", { title.Position.X.Offset, title.Position.Y.Offset }) end)
if cam0 then on(cam0:GetPropertyChangedSignal("ViewportSize"), fitActivePage) end

local toastL = mk("TextLabel", { Name = "SB_Toast", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = BG, BackgroundTransparency = 0.2, BorderSizePixel = 0, Font = FONT, TextSize = TS_TITLE, TextColor3 = WHITE, Visible = false }, gui)
mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, toastL)
local toastN = 0
local function toast(s) -- 卸载后 / 面板已销毁: 直接丢弃, 不往死标签上写字
	if not alive.value or not toastL.Parent then return end
	toastN = toastN + 1; local n = toastN
	local inset = GuiService:GetGuiInset()
	toastL.Position = UDim2.new(0.5, 0, 0, inset.Y + 8) -- ScreenGui 忽略安全区, 提示手动避开 Roblox 顶栏
	toastL.Text, toastL.Visible = s, true
	delay(2, function() if alive.value and toastN == n and toastL.Parent then toastL.Visible = false end end)
end

