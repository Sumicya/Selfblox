local function installFinalize(C)
	local opt, persistConfig, save, clock, withinScope, withScope, spawn, dumpKeys, on, mk, hum, root, lit, ord, ui, row, text, btn, toggle, num, toast, VERSION, RunService, Http, me, saved, needsConfigMigration, KNOWN, LOGFILE, DUMPFILE, alive, DUMP, rootScope, ownTbl, ROW, gui, TS_HEAD, heldReleases, cam0, vp, pos, title, body, scroll, fitActivePage, tabs, runtimeHooks, F, S, W, FEATURES, ACTIVE, FEATURE_RUNTIME, KIND, NOUI = C.opt, C.persistConfig, C.save, C.clock, C.withinScope, C.withScope, C.spawn, C.dumpKeys, C.on, C.mk, C.hum, C.root, C.lit, C.ord, C.ui, C.row, C.text, C.btn, C.toggle, C.num, C.toast, C.VERSION, C.RunService, C.Http, C.me, C.saved, C.needsConfigMigration, C.KNOWN, C.LOGFILE, C.DUMPFILE, C.alive, C.DUMP, C.rootScope, C.ownTbl, C.ROW, C.gui, C.TS_HEAD, C.heldReleases, C.cam0, C.vp, C.pos, C.title, C.body, C.scroll, C.fitActivePage, C.tabs, C.runtimeHooks, C.F, C.S, C.W, C.FEATURES, C.ACTIVE, C.FEATURE_RUNTIME, C.KIND, C.NOUI
	local wanted = C.wanted
for _, e in ipairs(FEATURES) do if e.kind == "page" and wanted(e.id) then ACTIVE[#ACTIVE + 1] = e end end
local pages, pageHeights, tabBtns, BUILT, FAILED = {}, {}, {}, {}, {}
-- 页面高度在构建时按实际排入的行高显式算好并写进 Frame.Size; 切页直接写 CanvasSize, 不依赖隐藏容器上的 AutomaticSize 重算。
local function show(name)
	local selected = pages[name]
	if not selected then return false end
	for n, pg in pairs(pages) do
		pg.Visible = n == name
		lit(tabBtns[n], n == name)
	end
	local height = pageHeights[name] or 0
	selected.Size = UDim2.new(1, 0, 0, height)
	scroll.CanvasSize = UDim2.new(0, 0, 0, height)
	scroll.CanvasPosition = Vector2.zero
	fitActivePage()
	save("tab", name)
	return true
end
do
	local page, pid, cur, used, curH, curKids
	local curGroup, curGName -- 当前分组容器/名称; 保留布局边界, 不显示独立标题
	-- 收行: 三列/两列/重要单列由 feature.layout 明确决定; 不足一行的遗留控件均分, 不留空白。
	local function closeRow()
		if cur and curKids and #curKids > 0 and used < 0.999 then
			local each = 1 / #curKids
			for _, c in ipairs(curKids) do
				if c and c.Parent then c.Size = UDim2.new(each, 0, c.Size.Y.Scale, c.Size.Y.Offset) end
			end
		end
		cur, curKids, used, curH = nil, nil, 0, nil
	end
	-- 显式记账: 行创建时就把自身高度累加到所属分组与当前页面, 页面/分组结束时写死 Size, 不再让引擎对隐藏容器做 AutomaticSize 重算。
	local pageH, groupH = 0, 0
	local function measure(container, h)
		local height = h or ROW
		if page == nil then return height end
		if curGroup ~= nil and container == curGroup then groupH += height end
		pageH += height
		return height
	end
	local function closeGroup()
		if curGroup and curGroup.Parent then curGroup.Size = UDim2.new(1, 0, 0, groupH) end
		groupH = 0
	end
	local function closePage()
		if page then page.Size = UDim2.new(1, 0, 0, pageH); pageHeights[pid] = pageH end
		pageH, groupH = 0, 0
	end
	for _, e in ipairs(FEATURES) do
		local k = if e.hidden then "tick" else e.kind or "toggle"
		if k == "page" then
			closeRow()
			closeGroup()
			closePage()
			page, pid, cur, curGroup, curGName = nil, e.id, nil, nil, nil
			if wanted(e.id) then
				page = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, Visible = false, LayoutOrder = ord() }, scroll)
				mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, page)
				pages[e.id] = page
				pageHeights[e.id] = 0
				tabBtns[e.id] = btn(tabs, e.tab, function() show(e.id) end, 1 / #ACTIVE)
			end
		elseif page then
			-- 分组只隔离排版, 不显示独立标题; 组内项目始终展开, 长页面统一由菜单滚动条浏览。
			if e.group ~= curGName then
				closeRow()
				closeGroup()
				curGName, cur, used, curH, curGroup = e.group, nil, 0, nil, nil
				if e.group then
					curGroup = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, LayoutOrder = ord() }, page)
					mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, curGroup)
				end
			end
			local parent, w, controlW, full = curGroup or page, e.w or (if k == "text" then 1 else 1/3), nil, false
			if NOUI[k] then -- 无控件，不消耗行宽
			elseif w < 1 then
				local h = e.h or ROW
				if not cur or used + (e.unitW or w) > 1.001 or curH ~= h then closeRow(); cur, curKids, used, curH = row(curGroup or page, measure(curGroup or page, h)), {}, 0, h end
				used, parent, controlW = used + w, cur, w
			else
				closeRow() -- 全宽控件自己一行; 后面的半行另起
				if e.h then cur, curKids, used, curH = row(curGroup or page, measure(curGroup or page, e.h)), {}, 0, nil; parent, controlW = cur, 1; full = true
				else parent, controlW, full = row(curGroup or page, measure(curGroup or page, ROW)), 1, true end
			end
			local ctl
			local featureScope = rootScope:child()
			ownTbl[featureScope] = true
			local ok, err = pcall(function()
				withScope(featureScope, function()
					ctl = KIND[k](e, parent, controlW)
					if e.init then e.init(page) end
					if e.tick then
						local tickConnection
						tickConnection = on(e.sig == "render" and RunService.PreRender or RunService.PreSimulation, function(dt)
							if not e.key or F[e.key] then
								local okTick, errTick = pcall(function() withinScope(featureScope, function() e.tick(dt) end) end)
								if not okTick then
									local runtime = FEATURE_RUNTIME[e]
									if runtime then runtime.failed = true end
									if e.key then
										if e.kind == "cycle" then
										F[e.key] = e.cycle[1]
										if type(W[e.key]) == "function" then W[e.key](e.cycle[1], true) end
										else
										F[e.key] = false
										if type(W[e.key]) == "function" then W[e.key](false, true) end
										end
									end
									pcall(function() tickConnection:Disconnect() end)
									if e.off then pcall(function() withinScope(featureScope, e.off) end) end
									-- 不 close 该功能作用域: 控件(trackInstance)挂在它下面, close 会把按钮 Destroy -> 一点就「没按钮了」; 停 tick(F 已置 false)即可, 作用域随 rootScope 卸载时再清
									warn(`[Selfblox] {(e.label or e.key)} tick: {tostring(errTick)}`)
								end
							end
						end)
					end
					if e.loop then spawn(function() -- 慢循环归属功能作用域; 卸载/初始化回滚时可取消
						while alive.value and not featureScope.closed do
							task.wait(type(e.every) == "function" and e.every() or e.every or 1)
							if alive.value and not featureScope.closed and (not e.key or F[e.key]) then
								local ok2, err2 = pcall(function() return withinScope(featureScope, e.loop) end)
								if not ok2 then if e.onerr then e.onerr(err2) else warn(`[Selfblox] {(e.label or e.key)}: {tostring(err2)}`) end end
							end
						end
					end) end
				end)
			end)
			if ok then
				local runtime = FEATURE_RUNTIME[e] or {}; runtime.page, runtime.scope = pid, featureScope; FEATURE_RUNTIME[e] = runtime
				if not NOUI[k] then
					if full then closeRow() elseif curKids and ctl then curKids[#curKids + 1] = ctl end
				end
				BUILT[#BUILT + 1] = e

				if e.dump then DUMP[e.key] = e.dump end
			else
				local runtime = FEATURE_RUNTIME[e] or {}
				runtime.page, runtime.scope, runtime.failed = pid, featureScope, true
				FEATURE_RUNTIME[e] = runtime
				if e.key then
					if e.kind == "cycle" then F[e.key] = e.cycle[1]; if type(W[e.key]) == "function" then W[e.key](e.cycle[1], true) end
					else F[e.key] = false; if type(W[e.key]) == "function" then W[e.key](false, true) end end
				end
				if e.off then pcall(function() withinScope(featureScope, e.off) end) end
				featureScope:close()
				local what = e.label or e.key or k
				FAILED[#FAILED + 1] = `{pid} {what}: {tostring(err)}`
				warn(`[Selfblox] {FAILED[#FAILED]}`)
				measure(page, ROW)
				text(page, `✗ {what}`)
			end
		end
	end
	closeRow() -- 最后一页最后一行也要摊平
	closeGroup()
	closePage()
end
if #ACTIVE > 0 then show(pages[opt("tab", "moc")] and opt("tab", "moc") or ACTIVE[1].id) end
do -- 旧版本留在 Selfblox.json 里本版不读不写的键: 清一次, 有删才写盘
	local stale = 0
	for k in pairs(saved) do if not KNOWN[k] then saved[k] = nil; stale += 1 end end
	if stale > 0 or needsConfigMigration then persistConfig() end
end

runtimeHooks.pageInfos = function() -- 各页运行态: 注册/成功/失败/控件/布局高度, 用于定位空白页
	local o = {}
	for _, p in ipairs(ACTIVE) do
		local ok, v = pcall(function()
			local registered, built, failed, controls = 0, 0, 0, 0
			local t = {}
			for _, e in ipairs(FEATURES) do
				local runtime = FEATURE_RUNTIME[e]
				if runtime and runtime.page == p.id then
					registered += 1
					if runtime.failed then failed += 1 else built += 1 end
					local k = e.kind or "toggle"
					if not runtime.failed and not NOUI[k] then controls += 1 end
					if not runtime.failed then
						if k == "toggle" then t[#t + 1] = `{e.label or e.key}={tostring(F[e.key])}`
						elseif k == "num" then t[#t + 1] = `{e.key}={tostring(S[e.key])}`
						elseif k == "cycle" then t[#t + 1] = `{e.key}={tostring(F[e.key])}` end
					end
				end
			end
			local pg = pages[p.id]
			local layout = pg and pg:FindFirstChildOfClass("UIListLayout")
			local layoutHeight = layout and layout.AbsoluteContentSize.Y or -1
			local pageHeight = pg and pg.AbsoluteSize.Y or -1
			local visible = pg and pg.Visible or false
			t[#t + 1] = string.format("页诊断[注册%d 成功%d 失败%d 控件%d 可见%s 内容高%.1f 页高%.1f]", registered, built, failed, controls, tostring(visible), layoutHeight, pageHeight)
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
		`执行器 isfile={tostring(isfile ~= nil)} writefile={tostring(writefile ~= nil)} appendfile={tostring(appendfile ~= nil)} listfiles={tostring(listfiles ~= nil)} delfile={tostring(delfile ~= nil)} setclipboard={tostring(setclipboard ~= nil)} gethui={tostring(gethui ~= nil)} hookmetamethod={tostring(hookmetamethod ~= nil)} newcclosure={tostring(newcclosure ~= nil)} getnamecallmethod={tostring(getnamecallmethod ~= nil)}`,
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
runtimeHooks.dumpNow = function()
	local __ok, __err = pcall(function()
	local txt = table.concat(dumpLines(), "\n")
	local savedOk = false
	if writefile then
		local okw, errw = pcall(writefile, DUMPFILE, txt)
		savedOk = okw
		if not okw then warn(`[Selfblox] 诊断写入失败: {tostring(errw)}`) end
	end
	if setclipboard then pcall(setclipboard, txt) end
	toast(`诊断 {#txt} 字节` .. (if savedOk then ` → {DUMPFILE} / 剪贴板` else "（文件写入失败）"))
	end)
	if not __ok then pcall(function() toast(`[Selfblox] 写报告出错: {tostring(__err)}`) end) end -- 出错只提示, 绝不向按钮回调抛(抛了会关作用域销毁按钮)
end
_G.SB_DUMP = runtimeHooks.dumpNow

_G.SB_UNLOAD = function()
	if not alive.value then return end -- 重入保护: 连着卸两次, 第二遍会在已经 Destroy 的 gui 上炸
	alive.value = false
	for _, release in ipairs(heldReleases) do pcall(release) end -- 按住途中卸载: 把还按着的功能松开 (闪灯循环自己看 alive)
	for _, e in ipairs(BUILT) do if e.off then local runtime = FEATURE_RUNTIME[e]; pcall(function() withScope(runtime and runtime.scope or rootScope, e.off) end) end end -- 一个功能清理炸了不能拦住其他的
	rootScope:close() -- 连接、实例、定时任务与功能子作用域统一逆序清理
	_G.SB_DUMP = nil -- 卸载后调它会摸到已经 Destroy 的实例: pageInfos 和各页 DUMP 都不看 alive
	_G.SB_UNLOAD = nil
end
print(`[Selfblox] {VERSION} · {#ACTIVE} 模块 · _G.SB_UNLOAD() 卸载`)

end
installFinalize(C)
