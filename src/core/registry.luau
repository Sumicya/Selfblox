-- ═════════ 注册表 (表驱动): 一个功能 = 一个顶层函数 + 这里追加一行 feature{...} ═════════
-- 建页 / 存盘 / 每帧连接 / 卸载 / 诊断全从这张表生成. 清单顺序 = 页内控件顺序.
-- 行字段: id 页名 · kind 控件种类 (缺省 toggle) · key 状态键 · label 文字 · w 宽 (缺省半行, text 整行) · h 行高 · save 存盘键 · def 默认值 · num={键, 默认} 紧跟的数字框 · set(v) 变了调 (返回 false = 弹回关) · tick(dt) 开着每帧调 (sig="render" 走 PreRender) · off() 关掉/卸载调 · init(page) 建好后调一次 · fn 按钮回调 · dump 诊断提供者 · info() 页状态追加
local F, S, W, FEATURES, ACTIVE = {}, {}, {}, {}, {} -- F 开关 / S 数值 / W 控件 (开关存 set 句柄, 文字行存 TextLabel) / 清单 / 装上的页
local FEATURE_RUNTIME = setmetatable({}, { __mode = "k" }) -- 描述保持不可变; 页/作用域等运行态单独存放
ownTbl[F], ownTbl[S], ownTbl[W], ownTbl[FEATURES], ownTbl[ACTIVE], ownTbl[ncHandlers], ownTbl[ncOrder] = true, true, true, true, true, true, true
ownTbl[FEATURE_RUNTIME] = true
ownTbl[alive], ownTbl[runtimeHooks] = true, true

local logFns = {} -- 志页日志写入、参数变化与武器诊断
local function say(key, s) local w = W[key]; if w then w.Text = s end end
local function feature(definition)
	local e = {}
	for k, v in pairs(definition) do e[k] = v end -- 调用方描述不被注册器改写
	-- 明确布局语义: triple=功能/数值/模式, pair=功能/功能, important=重要功能独占一行。
	local layoutWidth = { triple = 1/3, pair = 1/2, important = 1 }
	if e.layout and layoutWidth[e.layout] then e.w = layoutWidth[e.layout] end
	FEATURE_RUNTIME[e] = {}
	local k = e.kind or "toggle"
	if k == "hold" and e.key then F[e.key] = false end
	if k == "cycle" and e.save then CONFIG_SCHEMA[e.save] = { kind = "enum", values = e.cycle } end
	if k == "toggle" or k == "cycle" then
		local v = e.def
		if e.save then v = opt(e.save, e.def) end
		if v == nil then if k == "toggle" then v = false else v = e.cycle[1] end end
		F[e.key] = v
	elseif k == "num" or k == "str" then S[e.key] = opt(e.key, e.def) end
	local n = e.num
	e.num = nil
	if n and e.kind ~= "num" and e.kind ~= "str" then e.unitW = math.min(1, (e.w or 1/3) * 2) end
	FEATURES[#FEATURES + 1] = e
	if n then feature({ kind = "num", key = n[1], def = n[2], label = n.label, group = e.group, w = e.w, bare = true }) end
end
local function featureFailed(e)
	local state = FEATURE_RUNTIME[e]
	return state ~= nil and state.failed == true
end
local function cleanupFeature(e)
	if not e.off then return end
	local state = FEATURE_RUNTIME[e]
	pcall(withinScope, state and state.scope or rootScope, e.off)
end
local function inFeatureScope(e, fn, ...)
	local state = FEATURE_RUNTIME[e]
	if state and state.failed then return false, true end
	local scope = state and state.scope or rootScope
	local result = table.pack(pcall(withinScope, scope, fn, ...))
	if not result[1] then
		if state then state.failed = true end
		cleanupFeature(e)
		-- 不 close 作用域: 控件(trackInstance)挂在它下面, 回调出错就 close 会把按钮 Destroy -> 一点就「没按钮了」; 已 F=false 停用, 作用域随 rootScope 卸载再清
		if e.key then
			if e.kind == "cycle" then
				F[e.key] = e.cycle[1]
				if type(W[e.key]) == "function" then pcall(W[e.key], e.cycle[1], true) end
			else
				F[e.key] = false
				if type(W[e.key]) == "function" then pcall(W[e.key], false, true) end
			end
		end
		warn(`[Selfblox] {(e.label or e.key or e.kind or "feature")} callback: {tostring(result[2])}`)
		return false, true
	end
	return table.unpack(result, 2, result.n)
end
local KIND = {
	toggle = function(e, p, w)
		local set, inst = toggle(p, e.label, F[e.key], function(v)
			if featureFailed(e) then if W[e.key] then W[e.key](false, true) end; return end
			F[e.key] = v
			if e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then
					if not failed then cleanupFeature(e) end
					F[e.key] = false
					if W[e.key] then W[e.key](false, true) end
					return
				end
			end
			if e.save then save(e.save, v) end
			if not v and e.off then inFeatureScope(e, e.off) end
		end, w)
		W[e.key] = set
		return inst
	end,
	hold = function(e, p, w)
		return hold(p, e.label, function(v)
			if featureFailed(e) then return false end
			if e.key then F[e.key] = v end
			if e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then if not failed then cleanupFeature(e) end; return false end
				return applied
			end
			return true
		end, w)
	end,
	btn = function(e, p, w)
		return btn(p, e.label, function() if not featureFailed(e) then return inFeatureScope(e, e.fn) end end, w)
	end,
	cycle = function(e, p, w) -- 循环值先应用副作用, 成功后再提交状态与配置
		local list = e.cycle
		local function txt(v) if type(e.text) == "function" then return e.text(v) end; return e.text[v] end
		local inst
		local function apply(v, quiet)
			if not quiet and featureFailed(e) then
				local fallback = list[1]
				F[e.key] = fallback
				if inst then inst.Text = txt(fallback); if e.lit then lit(inst, false) end end
				return false
			end
			local previous = F[e.key]
			F[e.key] = v
			if not quiet and e.set then
				local applied, failed = inFeatureScope(e, function() return e.set(v) end)
				if applied == false then
					if not failed then cleanupFeature(e) end
					local rollback = if failed then list[1] else previous
					F[e.key] = rollback
					if inst then inst.Text = txt(rollback); if e.lit then lit(inst, rollback ~= list[1]) end end
					return false
				end
			end
			if not quiet and e.save then save(e.save, v) end
			if inst then inst.Text = txt(v); if e.lit then lit(inst, v ~= list[1]) end end
			return true
		end
		inst = btn(p, txt(F[e.key]), function()
			local v = list[(table.find(list, F[e.key]) or 0) % #list + 1]
			apply(v, false)
		end, w)
		if e.lit then lit(inst, F[e.key] ~= list[1]) end -- 初建就按当前值点亮(补满/不扣应为绿色), 否则要等点一下才亮
		W[e.key] = apply
		return inst
	end,
	num = function(e, p, w) return num(p, (if e.bare then nil else e.label), S, e.key, w, e.key) end,
	str = function(e, p, w) -- 文本输入框 (num 只收数字): 存进 S[k], 空串就是没填
		local f = mk("Frame", { Size = w and UDim2.new(w, 0, 1, 0) or UDim2.new(1, 0, 0, ROW), LayoutOrder = ord(), BackgroundColor3 = OFF, BackgroundTransparency = CLEAR, BorderSizePixel = 0 }, p)
		ui("TextLabel", f, nil, { Text = e.label, BackgroundTransparency = 1, Size = UDim2.fromScale(0.5, 1) })
		local tb = mk("TextBox", { Size = UDim2.fromScale(0.5, 1), Position = UDim2.fromScale(0.5, 0), BackgroundTransparency = 1, Font = FONT, TextSize = TS, TextColor3 = Color3.fromRGB(255, 225, 140), Text = tostring(S[e.key] or ""), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, ClearTextOnFocus = false }, f)
		on(tb.FocusLost, function()
			local value = tb.Text
			if save(e.key, value) then S[e.key] = value else tb.Text = tostring(S[e.key] or "") end
		end) -- 文本键仍允许空串，但拒绝超长/错误类型输入
		W[e.key] = tb
		return f
	end,
	text = function(e, p, w) local t = text(p, e.label, w); W[e.key] = t; return t end,
	tick = function() end, dump = function() end, -- 没有控件的行: 只挂每帧 / 诊断
}
local NOUI = { tick = true, dump = true }
-- 显式运行上下文: 功能模块只从 C 取得共享依赖, 不再依赖 core 的词法闭包。
