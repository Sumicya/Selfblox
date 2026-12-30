local function installRecorder(C) -- ═════════ 志: 统一长时录制 / 25MB 自动切片 / 写报告 / 各页的录制控件 ═════════
	local DUMP, F, Http, LOGFILE, PREVLOG, S, VERSION, btn, clock, dumpKeys, feature, flat, logFns, nn, num, pos, save, saved, say, text, runtimeHooks = C.DUMP, C.F, C.Http, C.LOGFILE, C.PREVLOG, C.S, C.VERSION, C.btn, C.clock, C.dumpKeys, C.feature, C.flat, C.logFns, C.nn, C.num, C.pos, C.save, C.saved, C.say, C.text, C.runtimeHooks
	local pageInfos = function(...) local fn = runtimeHooks.pageInfos; if fn then return fn(...) end; return {} end
	local SLICE_KB = 24000 -- 24000 KiB = 24,576,000 B, 严格低于 25MB 上传上限
	local count, written, sliceIdx, inited, lastCfg, lastPage, lastDump = 0, 0, 0, false, nil, nil, {}
	local cleanupStatus, autoPrev = "旧日志尚未清理", nil
	local lastPlaneDumpAt = -1e9 -- 飞行功能诊断采样节流
	local function readLog()
		if not (isfile and readfile) then return "" end
		local okr, cur = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or "" end)
		return okr and type(cur) == "string" and cur or ""
	end
	local function sliceCap()
		return if F.logslice then SLICE_KB * 1024 else 0
	end
	local function appendMode()
		return F.logwrite == "append"
	end
	local function nextSliceName()
		local n = sliceIdx + 1
		if isfile then while n < 10000 and isfile(string.format("Selfblox_log_%03d.txt", n)) do n += 1 end end
		sliceIdx = n
		return string.format("Selfblox_log_%03d.txt", n)
	end
	local function writeLog(txt, reset)
		if not reset and appendfile then
			local okAppend, result = pcall(appendfile, LOGFILE, txt)
			if okAppend and result ~= false then written += #txt; return true end
		end
		if not writefile then return false end
		local bodyTxt = reset and txt or (readLog() .. txt)
		local okWrite, result = pcall(writefile, LOGFILE, bodyTxt)
		if not okWrite or result == false then return false end
		if reset and isfile and readfile then
			local okRead, savedText = pcall(function() return isfile(LOGFILE) and readfile(LOGFILE) or nil end)
			if not okRead or savedText ~= bodyTxt then return false end
		end
		written = #bodyTxt
		return true
	end
	local function cleanupOldLogs() -- 仅清理本模块命名空间中的旧日志副本/切片/失败备份, 保留当前主日志
		if type(listfiles) ~= "function" or type(delfile) ~= "function" or type(isfile) ~= "function" then
			return "旧日志未清理(缺 listfiles/delfile/isfile, 无法枚举并复核)"
		end
		local paths, seenPath = {}, {}
		for _, directory in ipairs({ "", "." }) do
			local ok, found = pcall(listfiles, directory)
			if ok and type(found) == "table" then
				for _, path in ipairs(found) do
					if type(path) == "string" and not seenPath[path] then
						seenPath[path] = true
						paths[#paths + 1] = path
					end
				end
			end
		end
		if #paths == 0 then return "旧日志清理未确认(目录枚举为空或失败)" end
		local baseName = tostring(LOGFILE):gsub("\\\\", "/"):match("([^/]+)$") or tostring(LOGFILE)
		local prevName = tostring(PREVLOG):gsub("\\\\", "/"):match("([^/]+)$") or tostring(PREVLOG)
		local candidates, removed, failed, remaining = 0, 0, 0, 0
		for _, path in ipairs(paths) do
			local normalized = path:gsub("\\\\", "/")
			local name = normalized:match("([^/]+)$") or normalized
			local oldSession = name == prevName
				or name:match("^Selfblox_log_%d+%.txt$") ~= nil
				or name:match("^Selfblox_log_%d+%(%d+%)%.txt$") ~= nil
				or name:match("^Selfblox_log%(%d+%)%.txt$") ~= nil
			if oldSession and name ~= baseName then
				candidates += 1
				local existsBeforeOk, existsBefore = pcall(isfile, path)
				if existsBeforeOk and existsBefore then
					local okDelete, result = pcall(delfile, path)
					local okCheck, existsAfter = pcall(isfile, path)
					if okDelete and result ~= false and okCheck and not existsAfter then
						removed += 1
					else
						failed += 1
						if not okCheck or existsAfter then remaining += 1 end
					end
				elseif not existsBeforeOk then
					failed += 1
					remaining += 1
				end
			end
		end
		return "旧日志清理: 候选 " .. candidates .. " / 删除确认 " .. removed .. " / 失败 " .. failed .. " / 残留 " .. remaining
	end
	local function archiveOversized(cur, cap) -- 把当前会话日志按行切片, 每片 <= cap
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
		lastCfg, lastPage = nil, nil; table.clear(lastDump)
		writeLog(`---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ({note}) ----\n`, true)
	end
	local function initLog()
		if inited then return end
		inited = true
		count, written, sliceIdx = 0, 0, 0
		lastCfg, lastPage = nil, nil; table.clear(lastDump); autoPrev = nil
		lastPlaneDumpAt = -1e9
		local header = `---- Selfblox {VERSION} {os.date("%Y-%m-%d ")}{clock(true)} ----\n`
		if appendMode() then
			written = #readLog() -- 追加模式的实际文件大小, 切片和状态行都按总大小算
			if writeLog(header, false) then
				cleanupStatus = "追加模式: 保留旧日志"
				writeLog(cleanupStatus .. "\n", false)
				if logFns.newSession then pcall(logFns.newSession) end
			else
				cleanupStatus = "追加失败(缺 appendfile/writefile)"
			end
		elseif writeLog(header, true) then
			cleanupStatus = cleanupOldLogs()
			writeLog(cleanupStatus .. "\n", false) -- 清理结果进入新会话主日志, 可离线复核
			if logFns.newSession then pcall(logFns.newSession) end
		else
			cleanupStatus = "旧日志未清理(新主日志重置失败)"
			writeLog(header, false) -- 保留原有降级录制能力, 但明确提示未清理
		end
	end
	local function logTick() -- 每 S.logint 秒一轮 (loop 每轮 pcall: 某页的状态函数抛错, 记录也不会永久停)
		initLog()
		local L = { `[{clock(true)}] #{count}` }
		local cfg = Http:JSONEncode(saved)
		if cfg ~= lastCfg then L[#L + 1] = `配置 {cfg}`; lastCfg = cfg end -- 配置不变不重复刷进长时日志
		local pageLines = pageInfos()
		local pageKey = table.concat(pageLines, "\n")
		if pageKey ~= lastPage then
			for _, line in ipairs(pageLines) do L[#L + 1] = line end
			lastPage = pageKey
		end
		if F.logdetail then
			for _, k in ipairs(dumpKeys()) do
				local ok, lines, sig = pcall(DUMP[k], true)
				if not ok then
					L[#L + 1] = `-- {k} dump 报错: {tostring(lines)}`
				elseif #lines > 0 then
					local key = sig or table.concat(lines, "\n")
					if key ~= lastDump[k] then
						lastDump[k] = key
						L[#L + 1] = `-- {k} dump`
						for _, x in ipairs(lines) do L[#L + 1] = "  " .. tostring(x) end
					end
				end
			end
		end
		local autoKeys = { "probe", "weap", "crash", "mods", "fuelp" }
		local now = os.clock()
		if not F.logdetail and (F.pfuel or F.pmaneuver or F.pguard) and now - lastPlaneDumpAt >= math.max(1, nn(S.logint)) then
			autoKeys[#autoKeys + 1] = "plane" -- 油箱钉子 / 活动方向标志 / Damage 状态共用飞机诊断
			lastPlaneDumpAt = now
		end
		for _, pk in ipairs(autoKeys) do -- 录制默认收集探针; 活动飞机功能时额外采集 plane dump
			local pfn = DUMP[pk]
			if pfn then
				local pok, plines, psig = pcall(pfn, true)
				if not pok then L[#L + 1] = `-- {pk} 探针报错: {tostring(plines)}`
				elseif type(plines) == "table" and #plines > 0 then
					local pkey = psig or table.concat(plines, "\n")
					if pkey ~= lastDump[pk] then
						lastDump[pk] = pkey
						L[#L + 1] = `-- {pk} 探针`
						for _, x in ipairs(plines) do L[#L + 1] = "  " .. tostring(x) end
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
		say("log_status", `#{count} · {math.floor(written / 1024)}KB / {lim} · {sl}{(if F.logdetail then "明细" else "简略")} · {cleanupStatus}`)
	end
	feature{ kind = "page", id = "log", tab = "志" }
	feature{ group = "录制",  kind = "text", key = "log_status", label = "开录制持续写日志 · 24MB自动切片" }
	-- 145: 报告只留这一个按钮 (原来三个按钮都调同一个 dumpNow: 写 selfblox_dump.txt + 复制剪贴板)
	-- 146: 不再先 logFns.scan(): 飞机那段出报告时自己会扫一遍 (planeLines), 原来按一下扫两遍
	-- 151 抓参数: 把最新 Design JSON(游戏真正发给服务器的页面参数)梳成名 = 值写进日志 —— 截图读数不可信, 以后都以这份为准
	local function fmtVal(v)
		if type(v) == "number" then
			if v == math.floor(v) and math.abs(v) < 2 ^ 31 then return tostring(math.floor(v)) end
			return (string.format("%.4g", v))
		elseif type(v) == "string" then
			return (v:gsub("[\r\n]+", "⏎"):sub(1, 120))
		end
		return tostring(v)
	end
	local function fmtDesign(d)
		local out, n = {}, 0
		local active, visited = {}, {}
		local function walk(t, path, depth)
			if n >= 4000 then return end
			if active[t] then n += 1; out[#out + 1] = path .. " = <循环引用>"; return end
			if visited[t] then n += 1; out[#out + 1] = path .. " = <重复引用>"; return end
			if depth >= 32 then n += 1; out[#out + 1] = path .. " = <深度上限>"; return end
			active[t], visited[t] = true, true
			local keys = {}
			for k in next, t do keys[#keys + 1] = k end
			table.sort(keys, function(a, b)
				local ta, tb = type(a), type(b)
				if ta ~= tb then return ta < tb end
				if ta == "number" then return a < b end
				return tostring(a) < tostring(b)
			end)
			for _, k in ipairs(keys) do
				if n >= 4000 then break end
				local v = rawget(t, k)
				local p = if type(k) == "number" then `{path}[{k}]` elseif path == "" then tostring(k) else `{path}.{k}`
				if type(v) == "table" then
					if next(v) ~= nil then walk(v, p, depth + 1) else n += 1; out[#out + 1] = p .. " = {}" end -- 空表也留一行, 免得像"没这个参数"
				else
					n += 1
					out[#out + 1] = `{p} = {fmtVal(v)}`
				end
			end
			active[t] = nil
		end
		walk(d, "", 0)
		if n >= 4000 then out[#out + 1] = "…还有没列的 (行数上限 4000)" end
		return out
	end
	logFns.writeLog, logFns.initLog = writeLog, initLog -- 154: 飞测结果要写进日志
	logFns.autoParams = function(d) -- 153 自动抓参数: 游戏每发一份设计 (动一下滑条) 自动记「改了哪几处」+ 全量 name = 值, 不用按按钮
		if type(d) ~= "table" then return end
		initLog()
		local lines = fmtDesign(d)
		local flat = {}
		for _, l in ipairs(lines) do
			local k, v = l:match("^(.-) = (.*)$")
			if k then flat[k] = v end
		end
		local first, diff = autoPrev == nil, {}
		for k, v in pairs(flat) do
			local o = autoPrev and autoPrev[k]
			if not first and o ~= v then diff[#diff + 1] = `  {k}: {o or "(新)"} → {v}` end
		end
		if not first then
			for k, v in pairs(autoPrev) do
				if flat[k] == nil then diff[#diff + 1] = `  {k}: {v} → (删)` end
			end
			table.sort(diff)
		end
		autoPrev = flat
		if not first and #diff == 0 then
			writeLog(`页面参数(自动) {clock(true)}: 跟上次一样 (又发了一遍)\n`, false)
			return
		end
		local what = if first then "首次" else `跟上次比改 {#diff} 处`
		local js = ""
		if first then -- 157: 抓参数按钮去掉后, 原始 JSON 改在首发时自动附一次 (参数永不漏)
			local okj, j = pcall(Http.JSONEncode, Http, d)
			js = "\n原始 JSON (全量, 防漏, 首发一次): " .. (if okj then j else "(JSONEncode 报错)") .. "\n"
		end
		writeLog(`\n── 页面参数(自动) {os.date("%Y-%m-%d ")}{clock(true)} {what} ──\n` .. (#diff > 0 and (table.concat(diff, "\n") .. "\n") or "") .. table.concat(lines, "\n") .. "\n" .. js, false)
	end
	-- 157: 「抓参数」按钮去掉了 (153 起自动抓, 主人原话「不用按按钮」); 要全量+原始 JSON 就翻日志里的「页面参数(自动)」段
	feature{ group = "录制",  kind = "num", key = "logint", def = 2, label = "间隔s" }
	feature{ group = "录制",  key = "rec", save = "rec", label = "录制", set = function(v) if v then inited = false; count, written, sliceIdx = 0, 0, 0; cleanupStatus = "新会话待启动" end end, loop = logTick, every = function() return math.max(0.2, nn(S.logint)) end,
		onerr = function(err) say("log_status", `记录出错 (下一轮再试): {tostring(err)}`) end }
	feature{ group = "录制",  key = "logdetail", save = "logdetail", label = "录明细", set = function(v) if v then table.clear(lastDump) end end }
	feature{ group = "录制",  key = "logslice", save = "logslice", def = true, label = "25MB切片" }
	feature{ group = "录制",  kind = "cycle", key = "logwrite", save = "logwrite", def = "overwrite", label = "日志写入",
		cycle = { "overwrite", "append" }, text = { overwrite = "写入 覆盖", append = "写入 追加" },
		set = function(v) inited = false; count, written, sliceIdx = 0, 0, 0; if v == "append" then cleanupStatus = "追加模式待启动" else cleanupStatus = "覆盖模式待启动" end end }
	-- 录制相关的控件全在这一页: 下面这些原来在 机 / 枪 页, 函数还在各自的块里, 通过 logFns 调
	feature{ group = "录制",  key = "wdiag", label = "武器探针", set = function(v) if not logFns.setWdiag then return false end; return logFns.setWdiag(v) end }
end
installRecorder(C)

