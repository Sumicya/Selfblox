local function installFinalize(C)
	local opt, persistConfig, save, clock, withinScope, withScope, spawn, dumpKeys, on, mk, hum, root, lit, ord, ui, row, text, btn, toggle, num, toast, VERSION, RunService, Http, me, saved, needsConfigMigration, KNOWN, LOGFILE, DUMPFILE, alive, DUMP, rootScope, ownTbl, ROW, gui, TS_HEAD, heldReleases, cam0, vp, pos, title, body, fold, fitActivePage, tabs, runtimeHooks, F, S, W, FEATURES, ACTIVE, FEATURE_RUNTIME, KIND, NOUI = C.opt, C.persistConfig, C.save, C.clock, C.withinScope, C.withScope, C.spawn, C.dumpKeys, C.on, C.mk, C.hum, C.root, C.lit, C.ord, C.ui, C.row, C.text, C.btn, C.toggle, C.num, C.toast, C.VERSION, C.RunService, C.Http, C.me, C.saved, C.needsConfigMigration, C.KNOWN, C.LOGFILE, C.DUMPFILE, C.alive, C.DUMP, C.rootScope, C.ownTbl, C.ROW, C.gui, C.TS_HEAD, C.heldReleases, C.cam0, C.vp, C.pos, C.title, C.body, C.fold, C.fitActivePage, C.tabs, C.runtimeHooks, C.F, C.S, C.W, C.FEATURES, C.ACTIVE, C.FEATURE_RUNTIME, C.KIND, C.NOUI
	local wanted = C.wanted
for _, e in ipairs(FEATURES) do if e.kind == "page" and wanted(e.id) then ACTIVE[#ACTIVE + 1] = e end end
local pages, tabBtns, BUILT, FAILED = {}, {}, {}, {}
local activePage
local function pageHeight(pg)
	local h = 0
	for _, child in ipairs(pg:GetChildren()) do
		if child.ClassName ~= "UIListLayout" and child.Visible then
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
	if y ~= p.Y.Offset then
		title.Position = UDim2.new(p.X.Scale, p.X.Offset, 0, y)
		save("pos", { title.AbsolutePosition.X, y })
	end
end
local function show(name)
	for n, pg in pairs(pages) do pg.Visible = n == name; lit(tabBtns[n], n == name) end
	activePage = name
	fitActivePage()
	save("tab", name)
end
do
	local page, pid, cur, used, curH, curKids
	local curGroup, curGName -- 158: 当前组容器/组名 (建页游标, 跟 cur/used/curH 一起)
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
	for _, e in ipairs(FEATURES) do
		local k = if e.hidden then "tick" else e.kind or "toggle"
		if k == "page" then
			closeRow()
			page, pid, cur, curGroup, curGName = nil, e.id, nil, nil, nil
			if wanted(e.id) then
				page = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = ord() }, body)
				mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, page)
				pages[e.id] = page
				tabBtns[e.id] = btn(tabs, e.tab, function() show(e.id) end, 1 / #ACTIVE)
			end
		elseif page then
			-- 158 分组折叠 (主人选「分组折叠」): e.group = "组名" 的控件收进可折叠容器, 点组头展开/收起, 折没折存盘记住
			if e.group then
				if e.group ~= curGName then
					closeRow()
					curGName, cur, used, curH = e.group, nil, 0, nil
					local head = ui("TextButton", page, nil, { TextSize = TS_HEAD })
					curGroup = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = ord() }, page)
					mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 0) }, curGroup)
					local gk = `fold.{pid}.{e.group}`
					local groupFrame = curGroup
					local gopen = opt(gk, true)
					curGroup.Visible = gopen
					head.Text = (if gopen then `▾ {e.group}` else `▸ {e.group}`)
					on(head.Activated, function()
						gopen = not groupFrame.Visible
						groupFrame.Visible = gopen
						head.Text = (if gopen then `▾ {e.group}` else `▸ {e.group}`)
						save(gk, gopen)
					end)
				end
			end
			local parent, w, controlW, full = curGroup or page, e.w or (if k == "text" then 1 else 1/3), nil, false
			if NOUI[k] then -- 无控件，不消耗行宽
			elseif w < 1 then
				local h = e.h or ROW
				if not cur or used + (e.unitW or w) > 1.001 or curH ~= h then closeRow(); cur, curKids, used, curH = row(curGroup or page, e.h), {}, 0, h end
				used, parent, controlW = used + w, cur, w
			else
				closeRow() -- 全宽控件自己一行; 后面的半行另起
				if e.h then cur, curKids, used, curH = row(curGroup or page, e.h), {}, 0, nil; parent, controlW = cur, 1; full = true
				else parent, controlW, full = row(curGroup or page, ROW), 1, true end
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
									featureScope:close()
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
				text(page, `✗ {what}`)
			end
		end
	end
	closeRow() -- 最后一页最后一行也要摊平
end
if #ACTIVE > 0 then show(pages[opt("tab", "moc")] and opt("tab", "moc") or ACTIVE[1].id) end
do -- 旧版本留在 Selfblox.json 里本版不读不写的键: 清一次, 有删才写盘
	local stale = 0
	for k in pairs(saved) do if not KNOWN[k] then saved[k] = nil; stale += 1 end end
	if stale > 0 or needsConfigMigration then persistConfig() end
end

runtimeHooks.pageInfos = function() -- 各页状态, 一页一行 (给日志 / 诊断快照用): 清单行按 开关=值 生成, info() 追加
	local o = {}
	for _, p in ipairs(ACTIVE) do
		local ok, v = pcall(function()
			local t = {}
			for _, e in ipairs(BUILT) do
				local runtime = FEATURE_RUNTIME[e]
				if runtime and runtime.page == p.id then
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
runtimeHooks.dumpNow = function()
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
