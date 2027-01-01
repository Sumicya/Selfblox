local function installPlaneWeapons(P) -- ═════════ 武: 无限导弹 / 无限子弹 / 无限炸弹 / 无限武器 ═════════
	local F, Http, RS, W, clock, delay, feature, fmt, logFns, me, ncAdd, ncDel, on, ownTbl, planes, say, spawn, toast = P.F, P.Http, P.RS, P.W, P.clock, P.delay, P.feature, P.fmt, P.logFns, P.me, P.ncAdd, P.ncDel, P.on, P.ownTbl, P.planes, P.say, P.spawn, P.toast
	local weapStatus
	-- ── 武段主体 ──
		-- 真机日志 (Selfblox_log-6, 26.12.4.3.130): 自己发出去的 Design JSON 里 radials[] 带 kind / size / uid / symmetry, 不带 lostMask; 别人的飞机同名字段带 lostMask (已经打掉的挂点 / 舵面位掩码, 不是弹药数); 机身段 fuselage.sections[] 里还能带 {"missile":"aim9l","missiles":2}; 补弹接口 PlaneNet.Rearm (0 个参数)。
		-- 133 / 134 真机: 三个开关全开, 丢了 2 颗炸弹 14 发火箭, 界面上的弹药数 2→1 / 14→4, 写 0 —— 钉住的那张设计表上根本没出现 lostMask。所以 135 起不猜字段名, 加了一条不靠表的: 开关开着 + 游戏存档没说在地面 → 调游戏自己的 PlaneNet.Rearm。
		-- 139 真机 (Selfblox_log-9): 三个开关都没开, 只开了武器诊断 —— A 拍到 149958 张表 (带武器字样 3791 张), B 扫到 60945/150000 没扫完, 所以日志里没有「变了哪些表」。
		--    这份日志倒是把方向弄清楚了: (1) "rearmed", <UserId>, true 是服务器广播「谁补弹了」(收, 不是发); 自己开火发的是 "trigger" / "launch" / "burst", 不带 id。
		--    (2) 界面上的弹药数在 PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count (炸弹 4→3, 火箭 14→12→10, 开一炮就变)。 (3) 自己的 Design JSON 里只有挂点, 没有弹药数。
		-- 140 起: 开火那一刻顺着调用栈翻游戏函数的上值找弹药计数 (见下面「140」那段); 界面数字当裁判 + 重放游戏自己的 "rearmed" 处理函数; B 快照只查便宜指纹变了 / 新出现 / 键多又带武器字样的表, 几秒出结果。
		-- 142 起: 再加一条「按形状找」—— 141 真机 (selfblox_dump-4) 开了 2 发导弹 + 2 次机炮, 上面这套没认出弹药计数 (钉 0); 武器诊断 B 拍到了游戏自己的弹药表:
		--    导弹 { left, most, name, next }、机炮 { firing, most, name, left }、炸弹 { bay, level, position, shown, kind, stack, slot }, 都是开火之后才出现的表, 不在开火函数的上值里。
		-- 148 真机 (selfblox_dump-6 / Selfblox_log-11, 26.12.10.4.147, 09:36–09:40): 四个开关全开打了 20 炮 (rockets ×14 / launch ×2 / burst ×2 / bomb ×2, 另有 trigger ×22)。
		--    三层里只有形钉在干活 (形钉867 形拉839 —— 弱键记录被回收时计数漏减, 867 是虚的): 炸弹 2/2 拉回来了; 但导弹 1/2、火箭 6/14 没拉满,
		--    40 张 20MM 表里 2/3 是「掉过 0 次」的漏钉 (掉在 0.4 秒窗口外 / 表开出来就在亏空上), 形状行只按名字列 40 张, 火箭 / 导弹的表全藏在「另 174 张」里看不见。
		--    重放 0 次 (getconnections 缺失或取不到连接, 一声不吭把自己关了, 日志里连原因都没留); 服务器补弹 09:38:51→09:39:02 共 3 次全 {ok=false} 后锁死
		--    (145 真机在天 22 次 + 这次 3 次, 25 次全拒)。148 因此: ① 名字对得上自己挂的武器、又比目标少的候选直接补钉 (20MM↔mg151 / HYDRA↔lau68 别名
		--    + 界面武器项的 size), 不再只认 0.4 秒窗口里掉过的; ② 重放走不了要把原因写进状态行 (重放×(原因)), getconnections 不行就按常量表找
		--    Weapons 的处理函数 (同时认识 rearmed 和开火动词的) 重放; ③ 游戏说在空中就不再问服务器 (25 次全拒, 白烧 3 次额度还锁死), 落地 / 没存档才问;
		--    ④ 形钉计数改成「现在钉着 / 累计钉过」, 形状行低于目标的排前面 + 按名汇总, 漏钉的不再被按名字排序埋掉。
		local KIND_SW = { missile = "wmissile", missiles = "wmissile", gun = "wammo", guns = "wammo", gunpod = "wammo", rocketpod = "wammo", rockets = "wammo", rocket = "wammo", bomb = "wbomb", bombs = "wbomb" } -- 设计表里的 kind → 哪个开关管它 (火箭巢算子弹; 复数形式真机没见过, 备着)。148 重构: 不叫 KIND —— 外面同名的 KIND 是控件分发表 (toggle/hold/btn/…), 同名遮蔽过
		local SUB = { "wmissile", "wammo", "wbomb" } -- 三个分开关; 总开关 wall = 三个都开 (167: 总开关不再占控件, 只当内部状态)
		local DOWN_VERBS = { downed = true, crashed = true, destroyed = true, wreck = true } -- 自己发出去的「已坠毁/已摧毁」上报: 开着飞机不损坏时拦下, 撞地不再被服务器认毁
		-- ── 167 武器全录: 「全录」原来只记 Remote 清单 / 设计参数 / 界面读数, 武器收发一条都没进日志 ——
		--    主人问「为什么武器不在全录里面录」, 答案就是这个。现在不管开关开没开, 只要录制 (或录明细) 开着,
		--    PlaneNet 的武器往来 (自己发出去的开火 / 补弹, 服务器推回来的广播) 就逐条写进日志, 也进 weap dump。
		local wTrail, wTrailOf, wCount, wSent, wGot, wPend = {}, {}, 0, 0, 0, {}
		local wShots, wShotTotal = {}, 0 -- 每次实际发出的开火事件独立记时; 不做同类合并
		ownTbl[wShots] = true
		local wConn, wLastFlush, wDropped = nil, -1e9, 0
		local function wArg(v)
			local t = type(v)
			if t == "string" then return (v:gsub("[%c]", " "):sub(1, 48))
			elseif t == "number" or t == "boolean" then return tostring(v)
			elseif t == "table" then
				local o, n = {}, 0
				for k, x in next, v do
					if n >= 6 then o[#o + 1] = "…"; break end
					n += 1
					o[#o + 1] = `{tostring(k)}={if type(x) == "string" then x:sub(1, 20) else tostring(x)}`
				end
				return "{" .. table.concat(o, " ") .. "}"
			end
			return typeof(v)
		end
		local function wLine(dir, verb, body) return `{dir} {tostring(verb)} {body}` end
		local function verbInfo(v) -- Remote 首参可能是字符串或带 __tostring 的枚举值; 以显示名末段归一化, 原始显示名仍保留在日志
			local raw = tostring(v)
			local key = (raw:match("([%w_]+)$") or raw):lower()
			return raw, key
		end
		local function wShot(verb, body) -- 每次开火独立留时间戳, 同一武器连续发射也不合并
			local stamp = clock(true)
			wShotTotal += 1
			wShots[#wShots + 1] = { at = stamp, verb = tostring(verb), body = body }
			if #wShots > 256 then table.remove(wShots, 1) end
		end
		local function wRec(dir, verb, body)
			if dir == "发" then wSent += 1 else wGot += 1 end
			local key = wLine(dir, verb, body)
			local stamp = clock(true)
			-- 逐条事件写入队列, 即使内容完全相同也保留时刻与顺序; 仅 dump 摘要做计数合并。
			if #wPend < 512 then wPend[#wPend + 1] = `{stamp} {key}` else wDropped += 1 end
			local e = wTrailOf[key]
			if e then e.n += 1; e.t = os.clock(); e.at = stamp; return end
			wCount += 1
			local r = { t = os.clock(), at = stamp, dir = dir, verb = tostring(verb), body = body, n = 1 }
			wTrailOf[key] = r
			wTrail[#wTrail + 1] = r
			if #wTrail > 160 then local old = table.remove(wTrail, 1); wTrailOf[wLine(old.dir, old.verb, old.body)] = nil end
		end
		local function wFlush() -- 日志写入节流: 0.5 秒一批, 录制 / 录明细都没开就只留在内存 (dump 里还看得到)
			if #wPend == 0 then return end
			if not (F.rec or F.logdetail) or not logFns.writeLog then table.clear(wPend); return end
			local now = os.clock()
			if now - wLastFlush < 0.5 then return end
			wLastFlush = now
			local txt = table.concat(wPend, "\n") .. (wDropped > 0 and (`\n  （另有 {wDropped} 条事件因队列上限未写）`) or "")
			table.clear(wPend)
			wDropped = 0
			pcall(function() logFns.initLog(); logFns.writeLog("\n── 武器往来 ──\n" .. txt .. "\n", false) end)
		end
		logFns.newSession = function() -- 新日志会话从零计武器事件; 不把上一会话尚未刷盘的队列混进新文件
			table.clear(wTrail); table.clear(wTrailOf); table.clear(wPend); table.clear(wShots)
			wCount, wSent, wGot, wShotTotal, wDropped, wLastFlush = 0, 0, 0, 0, 0, -1e9
		end
		local wNoOn = false
		local function wWire() -- 服务器 → 客户端: 挂上 Weapons 的 OnClientEvent, 收到什么记什么
			if wConn or wNoOn then return end
			if type(on) ~= "function" then wNoOn = true; return end
			local pn = RS:FindFirstChild("PlaneNet")
			local w = pn and pn:FindFirstChild("Weapons")
			if not w then return end
			wConn = on(w.OnClientEvent, function(...)
				local a = table.pack(...)
				local parts = {}
				for i = 2, math.min(a.n, 6) do parts[#parts + 1] = wArg(a[i]) end
				wRec("收", a[1], table.concat(parts, " "))
			end)
		end
		local own, pinned, notes, noteN = nil, {}, {}, {} -- 自己发出去的 Design 解码结果 / GC 里认成同一份的表 / 探针 + 诊断输出 (每种一行; noteN[行] = 探针数到几张表都是这个样)
		local side, sideN, sideT = {}, {}, {} -- 钩子顺手记的: 每种调用一行; sideN[文本] = 累计几次; sideT[文本] = 末次时刻 (147: 原来每次一行「(第 N 次)」, 每轮 dump 都原样再打一遍, 看着像每轮又调了三遍)
		local uiItems, uiMax, uiAt, uiWatched = {}, {}, -1e9, setmetatable({}, { __mode = "k" }) -- 界面上的武器项 "kind:size" → Count 标签 / 见过的最大数 / 上次扫界面 / 已经挂了信号的标签
		local uiGen = 0 -- 界面武器项重建过几代 (148: 名字对照表要跟着重建)
		local uiLine, lineMax, lineMap = nil, {}, {} -- 143: PlaneFlightHud/Weapons 那一行文字 / 行里每个数字见过的最大值 / 数字前面的词 → 哪个开关管它
		local learn = setmetatable({}, { __mode = "k" }) -- 表 / 函数 → { [键] = 记录 { o, k, up, last, max, seen, hits, need, sw, path, t, noisy, pinned, dead, fails } }; 弱键: 游戏把表换掉 / 回收了, 记录自己就没了
		local pinSet = setmetatable({}, { __mode = "k" }) -- 认准的弹药计数: 表 / 函数 → { [键] = 记录 }
		local pins = {} -- 认准的弹药计数 (最多 64 个), pinStores 每帧拉回最大值
		local fireN, learnN, pinN, pinFail = 0, 0, 0, 0 -- 学过几次开火 / 手上的记录数 / 拉回过几次 / 写不进去的次数
		local lastFireAt, shortSince = -1e9, nil -- 上次开火 (学了一次) 的时刻 / 界面数字从哪一刻起一直低于见过的最大值
		local replayAt, replayN, replayOK, replayOff, replayWhy = -1e9, 0, nil, false, nil -- 重放游戏自己的 "rearmed" 处理: 上次时刻 / 次数 / 有没有生效 / 试了几次没反应就停 / 走不了的原因 (148: 状态行要写明, 不能一声不吭关掉)
		ownTbl[side], ownTbl[sideN], ownTbl[sideT], ownTbl[pins] = true, true, true, true
		local dirty, lastScan, scanN, wr, acc, hooked = true, -1e9, 0, 0, 0, false
		local rearmAt, rearmN, rearmRes = -1e9, 0, "" -- 自动补弹: 上次调的时刻 / 调了几次 / 上次返回
		local diagTry = -1e9 -- 上次开始拍 A 的时刻 (空表 / 第二张没拍到时隔 2 秒重拍)
		local beginA, beginB, stepDiag -- 登记拍第一张 / 拍第二张 / 诊断状态机每帧走一步 (下面才赋值; 钩子 / tick / 开关里先引用)
		local learnWalk, pinStores, replayRearm, hudWatch, learnSweep -- 开火那一刻学一次 / 每帧拉回 / 重放游戏的补弹处理 / 给界面数字挂信号 / 每半秒把记录过一遍 (下面才赋值; 钩子 / tick / 开关里先引用)
		local shapeStep -- 142: 每帧: 分帧扫 GC 找形状对的弹药表 → 平时记着值 → 我们刚开过炮的窗口里掉下来的钉住 → 拉回 (下面才赋值)
		local cand, shapeJob, shotWin, shotAt = setmetatable({}, { __mode = "k" }), nil, nil, -1e9 -- 142: 形状候选 (表 → 记录, 弱键: 游戏把表换掉记录自己就没了) / 正在分帧过的 GC 名单 / 刚开过一炮的窗口 { till, sw, verb } / 上次开火时刻
		local postAt = -1e9 -- 143: 上次「开火后补拍一份 GC 名单」的时刻
		local shapeN, shapePin, shapePinEver, shapePull, shapeFail = 0, 0, 0, 0, 0 -- 142: 候选表数 / 现在钉着的 (148: 每帧重数, 弱键记录被回收不再漏减) / 累计钉过 / 拉回过几次 / 写不进去的次数
		local rearmDead, rearmOff, rearmTries, rearmSkip = 0, false, 0, false -- 自动补弹连着几次没给补 (报错 / 不是表 / ok=false / wanted=0): 连着 3 次就停 (rearmOff); rearmTries: 这一回弹药掉了问了几次, 问满 6 次还没回来也停; 开关动一下才清零; rearmSkip (148): 游戏说在空中, 不问
		ownTbl[cand] = true
		local air -- 游戏存飞行存档时带的 airborne (CargoRemote:InvokeServer("flight","save",…)); nil = 还没见过存档 / 已清。真机 dump 里飞机的座位没有乘员, 所以不拿座位判断在不在飞机上
		ownTbl[pinned], ownTbl[notes], ownTbl[noteN] = true, true, true
		local FIRE = { bomb = true, rockets = true, rocket = true, launch = true, missile = true, trigger = true, gun = true, guns = true, torpedo = true, rail = true } -- 自己发出的明确开火动词; 未知事件仍记录但不计为发射
		local function shotInfo(v) -- 仅明确动词计入开火; 先统一处理字符串/枚举显示名
			local raw, key = verbInfo(v)
			return raw, key, FIRE[key] == true
		end
		local snapA, attrA, shotVerb, snapAt, armExpiry = nil, nil, nil, 0, nil -- 诊断快照 A / 飞机属性快照 / 已经开的那一炮 / 快照时刻 / 2 分钟过期 (下面才赋值; 钩子里先引用, 所以先声明)
		local job = nil -- 正在拍的快照: kind "A"/"B", ph "collect"/"scan"/"diff", list 表名单, i / j 游标, v 指纹, n / hot / fail / err / raw / tries / got / bad / why, t0, wd / mine, verb, rows / quiet / newN / goneN / ex
		local diagGen = 0 -- 每次开关诊断 +1: 排队的「0.4 秒后拍第二张」过期就作废
		local function note(s) if #notes < 320 then notes[#notes + 1] = s end end
		local function sideNote(s) -- 147: 同一种调用只记一行, 次数和末次时刻另算
			if not sideN[s] then if #side >= 20 then return end; side[#side + 1] = s end
			sideN[s] = (sideN[s] or 0) + 1
			sideT[s] = clock(true)
		end
		-- 界面上的弹药数: PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count (139 真机: 炸弹 4→3、火箭 14→12→10, 开一炮界面就跟着变)
		local function uiScan() -- 在 PlayerGui 里找这些武器项 (整个界面扫一遍, 只在没找到 / 隔了一阵子时做)
				local pg = me and me:FindFirstChildOfClass("PlayerGui")
				if not pg then return end
				uiAt = os.clock()
				local ok, ds = pcall(pg.GetDescendants, pg)
				if not ok or type(ds) ~= "table" then return end
				local found = {}
				for _, d in ipairs(ds) do
						local ok1, nm = pcall(function() return d.Name end)
						if ok1 and type(nm) == "string" and nm:sub(1, 5) == "Item_" then
								local ok2, c = pcall(d.FindFirstChild, d, "Count")
								if ok2 and c then
										local ok3, isL = pcall(c.IsA, c, "TextLabel")
										if ok3 and isL then found[nm:sub(6)] = c end
								end
						end
				end
				table.clear(uiItems) -- 界面重开 / 换飞机时标签会换一批: 整个重建, 旧的作废
				for k, c in pairs(found) do uiItems[k] = c end
				uiGen += 1
				uiLine = nil
				for _, d in ipairs(ds) do -- 143: 141 真机 dump 里整个界面只有 PlaneFlightHud/Weapons 这一行写着弹药数
					local ok1, nm = pcall(function() return d.Name end)
					if ok1 and nm == "Weapons" then
						local ok2, isL = pcall(d.IsA, d, "TextLabel")
						local ok3, par = false, nil -- (不能写成 ok2 and isL and pcall(...): and 表达式只出一个值, par 会是 nil)
						if ok2 and isL then ok3, par = pcall(function() return d.Parent end) end
						if ok3 and par and par.Name == "PlaneFlightHud" then uiLine = d; table.clear(lineMax); break end
					end
				end
		end
		local function uiCounts(scan) -- 读界面上的弹药数: { "bomb:an_m64" = 3, … }; 顺便记下见过的最大数。scan: 读不到 / 隔了一分钟就重扫一遍界面
				local function read()
						local out = {}
						for k, c in pairs(uiItems) do
								local ok, s = pcall(function() return c.Text end)
								local v = ok and tonumber(s) or nil
							if v then out[k] = v; if not uiMax[k] or v > uiMax[k] then uiMax[k] = v end end
						end
						return out
				end
				local out = read()
				if scan then
						local now = os.clock()
						if (next(out) == nil and now - uiAt > (next(uiItems) == nil and 20 or 5)) or now - uiAt > 60 then
								uiScan()
								out = read()
						end
				end
				return out
		end
		local function uiText() -- 状态行 / dump 用: "bomb:an_m64=3 missile:aim9b=4"
			local c, ks, p = uiCounts(false), {}, {}
			for k in pairs(c) do ks[#ks + 1] = k end
			table.sort(ks)
			for _, k in ipairs(ks) do p[#p + 1] = `{k}={c[k]}` end
			return table.concat(p, " ")
		end
		local function norm(s) return (s:lower():gsub("[^%w]", "")) end
		local function lineCounts() -- 143: 那一行文字里的数字: { "AIM-9B#1" = 2, … }。名字里的数字 (MG151 / AIM-9B / AN-M64) 是一个词, 不算
			local out = {}
			local ok, s = false, nil -- (同上: uiLine and pcall(...) 只出一个值)
			if uiLine then ok, s = pcall(function() return uiLine.Text end) end
			if not ok or type(s) ~= "string" then return out end
			local i, n, word, ord = 1, #s, "?", {}
			while i <= n do
				local a = s:find("[%a%d]", i)
				if not a then break end
				local e
				if s:sub(a, a):match("%a") then -- 字母开头的词 (可带数字 / - / _)
					e = s:find("[^%w%-_]", a) or (n + 1)
					word = s:sub(a, e - 1)
				else -- 单独的数字
					e = s:find("[^%d]", a) or (n + 1)
					local num = tonumber(s:sub(a, e - 1))
					ord[word] = (ord[word] or 0) + 1
					local key = word .. "#" .. ord[word]
					if num then
						out[key] = num
						if not lineMax[key] or num > lineMax[key] then lineMax[key] = num end
					end
				end
				i = e
			end
			return out
		end
		local function lineSwitch(word) -- 这一行的词是哪种武器: 按自己设计表里的挂点 (kind / size) 对; 对不上再按字面
			local nw = norm(word)
			if lineMap[nw] ~= nil then return lineMap[nw] or nil end
			local sw
			for _, r in ipairs(rawget(own or {}, "radials") or {}) do
				local sz, kd = type(r) == "table" and rawget(r, "size"), type(r) == "table" and rawget(r, "kind")
				if type(sz) == "string" and kd and KIND_SW[kd] then
					local ns = norm(sz)
					if ns ~= "" and (nw == ns or nw:find(ns, 1, true)) then sw = KIND_SW[kd]; break end
				end
			end
			if not sw then
				if nw:find("bomb", 1, true) then sw = "wbomb"
				elseif nw:find("missile", 1, true) then sw = "wmissile"
				elseif nw:find("gun", 1, true) or nw:find("rocket", 1, true) or nw:find("ammo", 1, true) or nw:find("cannon", 1, true) then sw = "wammo" end
			end
			lineMap[nw] = sw or false
			return sw
		end

		-- ── 140: 弹药数在哪张表里, 不再猜字段名。139 真机日志: 自己发出去的 Design JSON 里只有挂点 (kind / size / uid / symmetry), 没有弹药数;
		--    服务器广播的 "rearmed", <UserId>, true 是「谁补弹了」(收, 不是发); 自己开火发出去的是 "trigger" / "launch" / "burst" (不带 id)。
		--    所以: 开火那一刻顺着调用栈找到游戏自己的函数, 翻它的上值 (表、函数的上值, 最多 4 层), 记下每个非负整数; 两次开火之间「掉下来」的整数
		--    就是弹药计数 —— 名字像 count / ammo / left… 的掉一次就认, 其余的要掉两次 (还得跟界面上同类武器见过的最大数对得上);
		--    平时自己会变的 (计时器 / 帧数 / 油量) 每半秒对一遍, 「没开火却变了」就永不录用。认准的每帧拉回见过的最大值。
		--    界面上的弹药数 (PlaneFlightFan.Area.Picker.Item_<kind>:<size>.Count) 还当裁判: 数字掉了 2 秒还没回来, 就把游戏自己的 "rearmed"
		--    处理函数按 (me.UserId, true) 重放一遍 (getconnections); 两条路都不通, 才每 5 秒调一次服务器的 PlaneNet.Rearm。
		local LEARN_SW = { launch = "wmissile", missile = "wmissile", bomb = "wbomb", torpedo = "wbomb", rockets = "wammo", rocket = "wammo", burst = "wammo", gun = "wammo", guns = "wammo", rail = "wammo" } -- 开火动词 → 哪个开关管它
		local AMMO_NAMES = { count = true, counts = true, ammo = true, left = true, remaining = true, rounds = true, shots = true, missiles = true, bombs = true, rockets = true, stores = true, charges = true, magazine = true, clip = true, stock = true, qty = true, quantity = true, num = true, loaded = true, capacity = true, avail = true, available = true } -- 名字像弹药数的: 掉一次就认
		local NOT_AMMO = { heat = true, temperature = true, temp = true, clock = true, time = true, tick = true, fuel = true, hp = true, health = true, damage = true, speed = true, velocity = true, vel = true, pos = true, position = true, x = true, y = true, z = true, vx = true, vy = true, vz = true, wx = true, wy = true, wz = true, throttle = true, altitude = true, height = true, mass = true, alpha = true, beta = true, mach = true, gload = true, frame = true, frames = true, seed = true, id = true, uid = true, index = true, idx = true, slot = true, group = true, stage = true, phase = true, age = true, delay = true, cooldown = true, countdown = true, wait = true, timer = true, next = true, last = true, since = true, ["until"] = true, at = true, t = true, dt = true, r = true, g = true, level = true, rank = true, money = true, cash = true, price = true, cost = true, score = true, xp = true, kills = true, deaths = true, ping = true, fps = true, shotsfired = true, fired = true, spent = true, used = true } -- 名字像别的东西的: 不记
		local ownWords, ownWordsFor = {}, nil -- 自己这架飞机的武器名 (aim9b / an_m64 / lau68 / mg151 …) 和挂点种类: 路径里带它的也算「像弹药数」
		local function nameKind(p) -- 叶子自己的名字 (路径最后一段): true = 像弹药数 (掉一次就认) / false = 像别的东西 (不记) / nil = 说不上来 (掉两次、且最大值跟界面上同类武器对得上才认)
				-- 上值表的名字 (stores / mounts / misc…) 不算: 同一张表里跟着掉一次的别的计数 (salvo、冷却…) 会混进来
				if ownWordsFor ~= own then
						table.clear(ownWords)
						for _, r in ipairs(rawget(own or {}, "radials") or {}) do
								if type(r) == "table" then
										for _, k in ipairs({ "kind", "size" }) do local x = rawget(r, k); if type(x) == "string" then ownWords[x:lower()] = true end end
								end
						end
						ownWordsFor = own
				end
				local leaf = p:match("([^%.]+)$") or p
				if leaf:sub(1, 1) == "#" then return nil end -- 数组下标: 说不上来
				local l = leaf:lower()
				if NOT_AMMO[l] then return false end
				if AMMO_NAMES[l] or ownWords[l] then return true end
				local s = leaf:gsub("(%l)(%u)", "%1_%2"):gsub("(%u)(%u%l)", "%1_%2") -- bombCount / ammo_left / missilesLeft… 拆成词再认一遍
				local good
				for w in s:gmatch("%a+") do
						w = w:lower()
						if NOT_AMMO[w] then return false end
						if AMMO_NAMES[w] or ownWords[w] then good = true end
				end
				return good
		end
		local function upGet() return (debug and debug.getupvalue) or getupvalue end
		local function upSet() return (debug and debug.setupvalue) or setupvalue end
		local function hudOK(r) -- 名字说不上来的叶子: 最大值得跟界面上某个同类武器见过的最大数一样才录用 (界面上没有武器项时没得比, 照样录用)
				if next(uiItems) == nil then return true end
				for key, mx in pairs(uiMax) do
						if KIND_SW[key:match("^([^:]+)") or ""] == r.sw and mx == r.max then return true end
				end
				return false
		end
		local function pin(r) -- 认准了: 进名单 (最多 64 个)
				if r.pinned or r.dead or #pins >= 64 then return end
				r.pinned = true
				local m = pinSet[r.o]
				if not m then m = {}; pinSet[r.o] = m end
				m[r.k] = r
				pins[#pins + 1] = r
		end
		local function unpin(r) -- 不认了: 摘掉 (记录留着, learnSweep 顺手清)
				if not r.pinned then return end
				r.pinned, r.dead = false, true
				local m = pinSet[r.o]
				if m then m[r.k] = nil end
		end
		local function slot(o, k, v, p, up, sw, touched, fresh) -- 记一个整数叶子: 第一次见只建档, 之后跟上次比
				local m = learn[o]
				if not m then m = {}; learn[o] = m end
				local r = m[k]
				if not r then
						if learnN >= 4000 or fresh[1] >= 800 or v ~= math.floor(v) or v < 0 or v > 1e6 or nameKind(p) == false then return end -- 只记非负整数; 名字像别的东西的不记
						learnN += 1; fresh[1] += 1
						m[k] = { o = o, k = k, up = up, last = v, max = v, seen = v, hits = 0, need = nameKind(p) and 1 or 2, sw = nil, path = p, t = os.clock(), noisy = false, pinned = false, dead = false, fails = 0 }
						return
				end
				if r.dead then return end
				local last = r.last
				r.last, r.seen = v, v
				if v == last then return end
				touched[#touched + 1] = { r = r, prev = last }
				if r.noisy then return end
				if v > last then -- 往上涨: 不是弹药计数 (或者是刚补满): 重新学
						if v > r.max then r.max = v end
						r.hits = 0; unpin(r)
						return
				end
				if last - v > 64 or r.max - v > 64 or v < 0 then -- 掉太多: 不像弹药数
						r.hits = 0; unpin(r)
						return
				end
				r.hits += 1
				if sw then r.sw = sw end
				if r.hits >= r.need and r.sw and F[r.sw] and (r.need == 1 or hudOK(r)) then pin(r) end
		end
		learnWalk = function(sw) -- 开火 / 界面数字变了的那一刻: 顺着调用栈翻游戏函数的上值, 把整数叶子过一遍
				local getup, info = upGet(), debug and debug.info
				if not (getup and info) then return end
				fireN += 1
				lastFireAt = os.clock()
				local okS, mySrc = pcall(info, 1, "s")
				if not okS then mySrc = nil end
				local seenT, seenF, touched, fresh, nodes, fnN = {}, {}, {}, { 0 }, 0, 0
				local walkT, walkF
				walkT = function(tb, path, d)
						if seenT[tb] or nodes >= 500 then return end
						seenT[tb] = true; nodes += 1
						local n, k = 0, nil
						while n < 64 do
								local ok, nk, v = pcall(next, tb, k)
								if not ok or nk == nil then break end
								k = nk; n += 1
								local tk, tv = type(k), type(v)
								local p = path .. "." .. (tk == "string" and k or (tk == "number" and "#" .. k or "?"))
								if tv == "number" then slot(tb, k, v, p, false, sw, touched, fresh)
								elseif tv == "table" and d < 4 then walkT(v, p, d + 1)
								elseif tv == "function" and d < 2 then walkF(v, p, d + 1) end
						end
				end
				walkF = function(f, path, d)
						if seenF[f] or fnN >= 40 then return end
						seenF[f] = true; fnN += 1
						local i = 1
						while true do
								local ok, name, v = pcall(getup, f, i)
								if not ok or name == nil then break end
								local p = path .. "^" .. (type(name) == "string" and name or "?")
								local tv = type(v)
								if tv == "number" then slot(f, i, v, p, true, sw, touched, fresh)
								elseif tv == "table" then walkT(v, p, d + 1)
								elseif tv == "function" and d < 2 then walkF(v, p, d + 1) end
								i += 1
						end
				end
				for lvl = 2, 14 do
						local ok1, f = pcall(info, lvl, "f")
						local ok2, src = pcall(info, lvl, "s")
						if not ok1 or not ok2 then break end
						if type(f) ~= "function" then
								if src == nil then break end -- 栈到底了
						elseif mySrc == nil or src ~= mySrc then walkF(f, "栈" .. lvl, 0) end
				end
				if #touched == 0 then return end
				-- 界面当参照: 这一下之前界面上的数字 (还没刷新) 就是「满」的数: 叶子掉之前的值跟它对得上, 最大值就按界面上见过的最大数算
				local c = uiCounts(false)
				for _, e in ipairs(touched) do
						local r = e.r
						if r.sw and not r.noisy and not r.dead then
								for key, v in pairs(c) do
										if KIND_SW[key:match("^([^:]+)") or ""] == r.sw and v == e.prev and uiMax[key] and uiMax[key] > r.max then r.max = uiMax[key] end
								end
						end
				end
		end
		pinStores = function() -- 每帧: 认准的弹药计数拉回见过的最大值 (只管开关开着的)
				local getup, setup = upGet(), upSet()
				if not getup then return end
				for i = #pins, 1, -1 do
						local r = pins[i]
						if r.dead then table.remove(pins, i) else
								if F[r.sw] and (not r.up or setup) then
										local ok, nm, cur
										if r.up then ok, nm, cur = pcall(getup, r.o, r.k) else ok, cur = pcall(rawget, r.o, r.k) end
										if not ok or type(cur) ~= "number" then r.dead = true; unpin(r)
										elseif cur < r.max and cur >= 0 and r.max - cur <= 64 then
												local ok2
												if r.up then ok2 = pcall(setup, r.o, r.k, r.max) else ok2 = pcall(rawset, r.o, r.k, r.max) end
											if ok2 then pinN += 1; r.last, r.seen, r.fails = r.max, r.max, 0
												else pinFail += 1; r.fails += 1; if r.fails > 30 then r.dead = true; unpin(r) end end
										end
								end
						end
				end
		end
		learnSweep = function(now) -- 每半秒把记录过一遍: 没开火却自己变了的 (计时器 / 帧数 / 油量) 永不录用; 够格又没钉的钉上; 记录太多就清掉没用的
				local getup = upGet()
				if not getup then return end
				local quiet, n = now - lastFireAt > 0.6, 0
				for o, m in pairs(learn) do
						for k, r in pairs(m) do
								if r.dead then m[k] = nil else
										n += 1
										local ok, nm, cur
											if r.up then ok, nm, cur = pcall(getup, o, k) else ok, cur = pcall(rawget, o, k) end
										if not ok or type(cur) ~= "number" then r.dead = true; unpin(r)
										else
											if cur ~= r.seen then
												if quiet then r.noisy = true; r.hits = 0; unpin(r) end
											r.seen = cur
										end
										if not r.noisy and not r.pinned and r.sw and F[r.sw] and r.hits >= r.need and (r.need == 1 or hudOK(r)) then pin(r) end
										end
								end
						end
				end
				learnN = n -- 弱键表里的记录会被回收悄悄带走: 每次对账重新数一遍
				if n > 1500 then -- 记录太多: 没钉、没掉过、10 秒没动过的清掉, 给新表腾地方
						for o, m in pairs(learn) do
								for k, r in pairs(m) do
										if not r.pinned and r.hits == 0 and now - r.t > 10 then m[k] = nil end
								end
						end
				end
		end
		-- ── 142: 按形状找弹药表。141 真机 (selfblox_dump-4): 上面那套「顺着调用栈翻上值」没认出弹药计数 (2 发导弹 + 2 次机炮, 钉 0);
		--    武器诊断 B 拍到了游戏自己的弹药表 —— 导弹 { left = 2, most = 2, name = "AIM-9B", next = true }、机炮 { firing = false, most = 2000, name = "20MM", left = 1656 }、
		--    炸弹 { bay = 3, level = 1, position = …, shown = …, kind = "an_m64", stack = 5, slot = 4 } —— 都是开火之后才出现的表, 不在开火函数的上值里, 上面那套摸不到。
		--    做法: 跟着设计表那次 getgc (8 秒一遍) 把 GC 名单分帧过一遍 (一帧几千张), 形状对的表收成候选、平时记着值;
		--    只有「我们自己刚开了一炮的 0.4 秒里掉下来」的候选才钉 (别人的飞机 / 自己会变的表不会正好在这个窗口里跟着掉); 钉住的每帧拉回 most (没有 most 的拉回见过的最大值);
		--    钉住之后还在窗口外自己往下掉的 (冷却条 / 计时器) 记一次过, 两次就永不录用。
		local SHAPE_WIN, SHAPE_STEP, SHAPE_BUDGET, SHAPE_MAX, SHAPE_DROP = 0.4, 6000, 0.004, 4000, 4096 -- 开炮后多久之内掉下来才算数 (秒) / 一帧最多过这么多张表 / 这么多秒 / 候选最多这么多张 / 一次最多掉多少还算弹药
		local SHAPE_SW = { trigger = "wammo" } -- trigger (按住 / 松开机炮) 也算开了一炮, 按机炮算
		-- 148: 游戏弹药表上的名字跟挂点 size 对不上 —— 机炮弹药叫 20MM (挂点是 mg151 / m61), 火箭叫 HYDRA (挂点是 lau68), 只认 size 就全漏。
		local GAME_SW = { mg151 = "wammo", ["20mm"] = "wammo", m61 = "wammo", vulcan = "wammo", lau68 = "wammo", hydra = "wammo", hydra70 = "wammo", ffar = "wammo", ["25mm"] = "wammo", ["30mm"] = "wammo", ["23mm"] = "wammo", ["37mm"] = "wammo", ["57mm"] = "wammo", ["127mm"] = "wammo" } -- 游戏弹药表名字 → 开关 (名字本身就说清了武器种类, 不用等开火窗口)
		local nameSwFor, nameSwMap, nameGen = nil, {}, -1 -- 名字对照表 / 建表时的界面世代: 换飞机 / 界面重建了就再建一遍
		local function nameSw(nm) -- 148: 表上的名字 → 哪个开关管它 (nil = 不是自己挂的武器); 规整后对不上再按包含关系 (aim9b2 含 aim9b 算一个)
			if type(nm) ~= "string" then return nil end
			if nameSwFor ~= own or nameGen ~= uiGen then
				nameSwFor, nameGen = own, uiGen
				table.clear(nameSwMap)
				for k, sw in pairs(GAME_SW) do nameSwMap[k] = sw end
				for _, r in ipairs(rawget(own or {}, "radials") or {}) do
					if type(r) == "table" then
						local sw = KIND_SW[rawget(r, "kind")]
						if sw then
							for _, k in ipairs({ "kind", "size" }) do
								local x = rawget(r, k)
								if type(x) == "string" then nameSwMap[norm(x)] = sw end
							end
						end
					end
				end
				-- 真实设计日志: 炸弹/导弹也可装在 fuselage.sections, 不一定出现在 radials.
				local fuselage = rawget(own or {}, "fuselage")
				for _, section in ipairs(type(fuselage) == "table" and rawget(fuselage, "sections") or {}) do
					if type(section) == "table" then
						for field, sw in pairs({ bomb = "wbomb", missile = "wmissile", rocket = "wammo", torpedo = "wbomb" }) do
							local model, count = rawget(section, field), rawget(section, field .. "s")
							if type(model) == "string" and model ~= "" and (type(count) ~= "number" or count > 0) then nameSwMap[norm(model)] = sw end
						end
					end
				end
			end
			local n = norm(nm)
			local sw = nameSwMap[n]
			if sw then return sw end
			for key, s in pairs(nameSwMap) do
				if #key >= 4 and #n >= 4 and (n:find(key, 1, true) or key:find(n, 1, true)) then return s end
			end
			return nil
		end
		local function ownHit(nm) -- 143: 表上的名字是不是自己挂的武器 (AIM-9B / an_m64 …): 是的话掉一次就钉, 不用等第二次 (148: 别名也算)
			return nameSw(nm) ~= nil
		end
		local function shapeCheck(o) -- 这张表是不是弹药表: 是 → (计数字段, 容量字段或 nil, 名字); 不是 → nil
			if ownTbl[o] or (table.isfrozen and table.isfrozen(o)) then return end
			local l, m = rawget(o, "left"), rawget(o, "most")
			if type(l) == "number" and type(m) == "number" and l >= 0 and m >= l and m >= 1 and m <= 1e7 and l == math.floor(l) and m == math.floor(m) then
				local nm = rawget(o, "name")
				if type(nm) == "string" and #nm > 0 and #nm <= 40 then return "left", "most", nm end
			end
			local s = rawget(o, "stack")
			if type(s) == "number" and s >= 0 and s <= 1e7 and s == math.floor(s) then
				local kd = rawget(o, "kind")
				if type(kd) == "string" and #kd > 0 and #kd <= 40 and (rawget(o, "slot") ~= nil or rawget(o, "bay") ~= nil or rawget(o, "level") ~= nil) then return "stack", nil, kd end
			end
		end
		local function shapeRows() -- 形状候选现在长什么样 (dump / 诊断报告里带上: 开火前后对一下)
			local list, n, groups = {}, 0, {}
			for o, r in pairs(cand) do
				n += 1
				list[n] = { k = r.name .. " " .. r.key, o = o, r = r }
				local g = groups[r.name]
				if not g then g = { n = 0, pin = 0, short = 0, full = 0 }; groups[r.name] = g end
				g.n += 1
				local v = rawget(o, r.key)
				if r.pinned then g.pin += 1 end
				if type(v) == "number" and v < r.target then g.short += 1 else g.full += 1 end
			end
			-- 148: 低于目标又没钉住的排前面 (dump-6: 漏钉的全被按名字排序埋在「另 174 张」里), 其余按名字
			table.sort(list, function(x, y)
				local xs = not x.r.pinned and (rawget(x.o, x.r.key) or 0) < x.r.target
				local ys = not y.r.pinned and (rawget(y.o, y.r.key) or 0) < y.r.target
				if xs ~= ys then return xs end
				return x.k < y.k
			end)
			local out = { `形状表 {n} 张` }
			local names = {}
			for k in pairs(groups) do names[#names + 1] = k end
			table.sort(names)
			local seg = {}
			for _, k in ipairs(names) do
				local g = groups[k]
				seg[#seg + 1] = `{k}×{g.n}(钉{g.pin} 缺{g.short} 满{g.full})`
			end
			out[#out + 1] = "  按名 " .. table.concat(seg, " ")
			for i = 1, math.min(n, 40) do
				local x = list[i]
				local r = x.r
				out[#out + 1] = `  形状[{i}] {x.k}={tostring(rawget(x.o, r.key))}{r.cap and (" " .. r.cap .. "=" .. tostring(rawget(x.o, r.cap))) or ""} (目标 {tostring(r.target)}, 掉过 {r.hits} 次{r.drop and (" 最近 -" .. r.drop .. " @" .. tostring(r.verb)) or ""}{r.pinned and (" 钉 " .. r.sw .. (r.late and "(补)" or "")) or ""}{r.bad and " 永不录用" or ""})`
			end
			if n > 40 then out[#out + 1] = `  …另 {n - 40} 张` end
			return out
		end
		local function same(a, b) -- 两张设计表是不是同一架飞机: 挂点个数一样, 每个挂点的 kind / size / uid 都对得上 (143: shapeStep 也调它, 得放在它前面)
			if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b or #a == 0 then return false end
			for i = 1, #a do
				local x, y = a[i], b[i]
				if type(x) ~= "table" or type(y) ~= "table" or rawget(x, "kind") ~= rawget(y, "kind") or rawget(x, "size") ~= rawget(y, "size") or rawget(x, "uid") ~= rawget(y, "uid") then return false end
			end
			return true
		end
		shapeStep = function(now) -- 每帧: 分帧扫 → 比对 → 拉回
			local win = shotWin
			if win and now > win.till then shotWin, win = nil, nil end
			local j = shapeJob
			if j then -- 143: 分帧过 GC 名单: 设计表 (跟自己的同一份) 和形状候选一起收; 走完才换上新认的设计表
				local t0, c = os.clock(), 0
				local step = j.fast and 60000 or (win and 24000 or SHAPE_STEP) -- 补拍的名单 / 刚开过炮: 走快一点 (开火那一刻才建的表要赶在窗口里扫到)
				local gc, done = j.gc, false
				local w = win or j.win -- 名单是开火后补拍的: 扫到的时候窗口可能已经关了, 按补拍那一刻的窗口算
				while true do
					local ok, k, v = pcall(next, gc, j.k)
					if not ok or k == nil then done = true; break end -- 走完了 (或这份名单出了错)
					j.k = k
					c += 1
					local o = type(v) == "table" and v or (type(k) == "table" and k or nil)
					if o and not ownTbl[o] then
						local frz = table.isfrozen and table.isfrozen(o)
						if not frz then
							if j.own and same(rawget(o, "radials"), j.own) then j.pin[#j.pin + 1] = o end
							if (F.wmissile or F.wammo or F.wbomb) and not cand[o] and shapeN < SHAPE_MAX then
								local key, cap, name = shapeCheck(o)
								if key then
									local x = rawget(o, key)
									local ow = ownHit(name)
									local r = { key = key, cap = cap, name = name, own = ow, last = x, max = x, target = cap and rawget(o, cap) or x, sw = nil, pinned = false, hits = 0, fails = 0, strikes = 0, bad = false, drop = nil, verb = nil }
									cand[o] = r
									shapeN += 1 -- 扫描过程中同步计数, 让 SHAPE_MAX 真正限制本轮新增候选
									if w and ((cap and x < r.target and r.target - x <= SHAPE_DROP) or (ow and not cap)) then -- 开火那一刻才建的表: 建出来就比 most 少 (自己的武器名、没有 most 的也认) → 算掉了一次
										r.hits, r.drop, r.verb = 1, cap and (r.target - x) or nil, w.verb
										local psw = nameSw(name) or w.sw -- 148: 钉在名字认出来的开关上
										if psw and F[psw] then r.pinned, r.sw = true, psw; shapePinEver += 1 end
									end
								end
							end
						end
					end
					if c >= step or (c % 64 == 0 and os.clock() - t0 > SHAPE_BUDGET) then break end
				end
				if done then
					table.clear(pinned)
					for _, o in ipairs(j.pin) do pinned[#pinned + 1] = o end
					shapeJob = nil
				end
			end
			local n, cur = 0, 0
			for o, r in pairs(cand) do
				local v = rawget(o, r.key)
				if type(v) ~= "number" or v < 0 or v ~= math.floor(v) then -- 游戏把表换掉了 / 字段没了: 摘掉 (148: 形钉数每帧重数, 这里不用减)
					cand[o] = nil
				else
					n += 1
					if r.cap then local m = rawget(o, r.cap); if type(m) == "number" and m >= v and m <= 1e7 then r.target = m end end
					if v > r.max then r.max = v; if not r.cap then r.target = v end end
					if v ~= r.last then
						if v < r.last and win and r.last - v <= SHAPE_DROP then -- 掉在刚开过炮的窗口里: 认成我们的弹药
							r.hits += 1; r.drop, r.verb = r.last - v, win.verb
							local psw = nameSw(r.name) or win.sw -- 148: 钉在名字认出来的开关上 (20MM 钉 wammo), 窗口只是「确实掉过」的证据
							if not r.pinned and not r.bad and psw and F[psw] and r.hits >= ((r.cap or r.own) and 1 or 2) then r.pinned, r.sw = true, psw; shapePinEver += 1 end
							if r.pinned and not r.cap then r.target = r.max end
						elseif v < r.last and r.pinned then -- 钉住了还在窗口外往下掉: 自己挂的武器=弹药掉得晚(服务器回包晚于 0.4s 窗口), 不能当冷却条; 无名/别人的才当冷却条
							if r.own then
								r.drop, r.verb = r.last - v, "掉(own)" -- 保持钉住, 循环末尾拉回目标
							else
								r.strikes += 1
								if r.strikes >= 2 then r.bad = true end
								r.pinned = false
							end
						end
						r.last = v
					end
					if not r.pinned and not r.bad and (win or now - shotAt <= 30) then -- 148: 没在窗口里掉过的也补钉: 名字是自己挂的武器、又比目标少 (dump-6: 20MM 40 张里 2/3「掉过 0 次」, 导弹 1/2、火箭 6/14 没拉满)
						local psw = nameSw(r.name)
						if psw and F[psw] and v < r.target and r.target - v <= SHAPE_DROP then
							r.pinned, r.sw, r.late = true, psw, true
							if not r.cap then r.target = r.max end
							shapePinEver += 1
						end
					end
					if r.pinned and F[r.sw] and v < r.target then
						if pcall(rawset, o, r.key, r.target) then shapePull += 1; r.last, r.fails = r.target, 0
						else shapeFail += 1; r.fails += 1; if r.fails > 30 then r.pinned = false; r.bad = true end end
					end
					if r.pinned then cur += 1 end -- 这一轮处理完才数 (当帧钉住的也算)
				end
			end
			shapeN, shapePin = n, cur -- 148: 形钉 = 现在钉着几张 (弱键记录被回收不漏减), 累计钉过看 shapePinEver
		end
		hudWatch = function() -- 给界面上的 Count 标签挂「数字变了」的信号: 游戏改数字那一下也有调用栈, 顺着它再学一遍 (开火函数里摸不到弹药表时靠它)
				for key, c in pairs(uiItems) do
						if not uiWatched[c] then
								local ok, sig = pcall(c.GetPropertyChangedSignal, c, "Text")
								if ok and sig then
										local ok2 = pcall(sig.Connect, sig, function()
											if not (F.wmissile or F.wammo or F.wbomb) then return end
											local sw = KIND_SW[key:match("^([^:]+)") or ""]
											if sw and F[sw] then pcall(learnWalk, sw) end
										end)
										if ok2 then uiWatched[c] = true end
						end
					end
				end
		end
		local function scanRearmed() -- 148: getconnections 走不通时的第二条路: 按常量表找 Weapons 的 OnClientEvent 处理函数 (同时认识 rearmed 和开火动词的就是它; 只认识 rearmed 的别的函数不乱调)
			local getcon = getconstants or (debug and debug.getconstants)
			if not getcon then return nil, "没 getconnections / getconstants" end
			if not getgc then return nil, "没 getgc" end
			local ok, gc = pcall(getgc, true)
			if not ok or type(gc) ~= "table" then return nil, "getgc 不可用" end
			local hits, onlyR, rSample = {}, {}, nil -- onlyR: 只认 rearmed 的函数 (兜底); rSample: 它们认的别的常量样本
			local t0, n = os.clock(), 0
			for k, v in pairs(gc) do
				local f = type(v) == "function" and v or (type(k) == "function" and k or nil)
				if f then
					n += 1
					local ok2, cs = pcall(getcon, f)
					if ok2 and type(cs) == "table" then
						local hasR, hasW = false, false
						for _, c in pairs(cs) do
							if c == "rearmed" then hasR = true
							elseif c == "launch" or c == "burst" or c == "trigger" or c == "downed" then hasW = true end
						end
						if hasR and hasW then
							hits[#hits + 1] = f
							if #hits >= 3 then break end
						elseif hasR then
							onlyR[#onlyR + 1] = f -- 只认 rearmed、不认开火动词: 兜底用, 并记下它认的别的常量
							if #onlyR >= 3 and not rSample then
								local o = {}
								for _, c in pairs(cs) do if type(c) == "string" and #o < 6 then o[#o + 1] = c end end
								rSample = table.concat(o, "/")
							end
						end
					end
				end
				if n % 256 == 0 and os.clock() - t0 > 0.12 then break end -- 手机上别卡死: 最多扫 0.12 秒
			end
			if #hits == 0 then
				if #onlyR > 0 then return onlyR, nil, `兜底: 只认 rearmed 的 {#onlyR} 个 (别的常量 {tostring(rSample)})` end -- 判据放宽到「认 rearmed」: 先能用, 原因写进日志
				return nil, `没找到 rearmed 处理 (扫 {n} 个函数, 认得 rearmed 的 {#onlyR} 个)`
			end
			return hits
		end
		replayRearm = function() -- 把游戏自己的 "rearmed" 处理函数按 (me.UserId, true) 重放一遍: 服务器广播「谁补弹了」时, 客户端跑的就是它
			local pn = RS:FindFirstChild("PlaneNet")
			local w = pn and pn:FindFirstChild("Weapons")
			local uid = me and me.UserId
			if not (w and uid) then replayOff = true; replayWhy = "没有 PlaneNet.Weapons"; return false end
			local fns = {}
			if getconnections then
				local ok, cs = pcall(getconnections, w.OnClientEvent)
				if ok and type(cs) == "table" then
					for _, c in ipairs(cs) do
						local f = type(c) == "function" and c or (type(c) == "table" and (rawget(c, "Function") or rawget(c, "fn") or rawget(c, "func")) or nil)
						if type(f) == "function" then fns[#fns + 1] = f end
					end
				end
			end
			if #fns == 0 then -- 148: 没连接 / 连接里没函数: 按常量表找处理函数; 两条路都走不通就把原因写下来, 不能一声不吭关掉
				local found, why = scanRearmed()
				if not found then replayOff = true; replayWhy = why or "走不了"; return false end
				fns = found
			end
			local before = uiCounts(false)
			local lbefore = lineCounts()
			local sbefore = {}
			for o, r in pairs(cand) do if not r.pinned then sbefore[o] = rawget(o, r.key) end end
			local called = 0
			for _, f in ipairs(fns) do
				if pcall(f, "rearmed", uid, true) then called += 1 end
			end
			if called == 0 then replayOff = true; replayWhy = "处理函数全报错"; return false end
			replayN += 1
			delay(0.6, function()
				local rose = false
				for k, v in pairs(uiCounts(false)) do if (before[k] or 0) < v then rose = true end end
				for k, v in pairs(lineCounts()) do if (lbefore[k] or 0) < v then rose = true end end
				for o, v in pairs(sbefore) do
					local r = cand[o]
					if r and not r.pinned and (rawget(o, r.key) or 0) > v then rose = true end
				end
				if rose then
					if replayOK ~= true then toast("无限武器: 重放游戏的补弹处理生效了") end
					replayOK = true
				else
					replayOK = false
					if not replayOff then replayOff = true; toast("无限武器: 重放补弹没反应, 改问服务器 (看 weap 明细)") end -- 147: 试一次没反应就不再试 (原来试 4 次)
				end
			end)
			return true
		end
		-- 167 开火即补: 原来只在「界面数字掉下去 2 秒」之后才重放 / 问服务器, 开着机炮时根本追不上。
		--   现在开火当刻先自己把钉住的表拉回满; 一张表都还没认出来, 就立刻重放一次游戏自己的补弹处理 (1 秒最多一次)。
		local fireFixN = 0
		local function fireFix(sw)
			if not (sw and F[sw]) then return end
			local n = 0
			for i = 1, #pins do
				local r = pins[i]
				if r.sw == sw and not r.dead and not r.up then
					local cur = rawget(r.o, r.k)
					if type(cur) == "number" and cur < r.max and pcall(rawset, r.o, r.k, r.max) then n += 1 end
				end
			end
			if n > 0 then fireFixN += n end
		end
		local function pinShapeFor(sw) -- 开火那一刻先把这一类武器「有容量上限」的弹药表钉住 (哪怕现在还是满的): 之后一掉就拉回, 不依赖恰好抓到窗口里的减量
			if not (sw and F[sw]) then return end
			for o, r in pairs(cand) do
				if r.cap and not r.bad and not r.pinned and nameSw(r.name) == sw then r.pinned, r.sw = true, sw; shapePinEver += 1 end
			end
		end
		local function onCall(self, m, ...)
			if F.pguard and m == "FireServer" and (self.Name == "Crashed" or self.Name == "Crash") then return table.pack(true) end -- 撞地认毁: 拦下客户端上报的坠毁事件, 本地残骸/动画仍由游戏自己演
			if self.Name == "Design" then
				local ok, d = pcall(Http.JSONDecode, Http, (...))
				if ok and type(d) == "table" then
					local f = logFns.autoParams; if f then pcall(f, d) end -- 153: 每份设计发出去都自动记参数 + 跟上次的差
					if type(rawget(d, "radials")) == "table" then own = d; ownTbl[d] = true; dirty = true; table.clear(lineMap) end
				end
			elseif self.Name == "Weapons" and m == "FireServer" then
				local a = table.pack(...)
				local v = a[1]
				local verbText, verbKey, isShot = shotInfo(v)
				if F.pguard and DOWN_VERBS[verbKey] then return table.pack(true) end -- 撞地认毁: 自己的 downed/destroyed 不上报服务器
				local parts = {}
				for i = 2, math.min(a.n, 12) do parts[#parts + 1] = wArg(a[i]) end
				if a.n > 12 then parts[#parts + 1] = `…另有 {a.n - 12} 个参数` end
				if type(v) ~= "string" then parts[#parts + 1] = `verbType={type(v)}/{typeof(v)}` end
				wRec("发", verbText, table.concat(parts, " "))
				local sw = LEARN_SW[verbKey]
				if isShot then wShot(verbText, table.concat(parts, " ")) end -- 每次开火独立计时, 不受参数类型影响
				if sw and F[sw] then pcall(learnWalk, sw) end
				local ssw = sw or SHAPE_SW[verbKey]
				if isShot and ssw then pcall(pinShapeFor, ssw) end
				if isShot and ((ssw and F[ssw]) or F.wdiag) then shotWin = { till = os.clock() + SHAPE_WIN, sw = ssw, verb = verbKey }; shotAt = os.clock() end
				if ssw and F[ssw] then
					delay(0.03, function() pcall(fireFix, ssw) end)
					delay(0.35, function() pcall(fireFix, ssw) end)
				end
				if isShot and not shotVerb then -- 诊断开着: 这一炮之后再拍一张
					if snapA and not job then
						shotVerb = verbKey
						local g = diagGen
						delay(0.4, function()
							if g ~= diagGen then return end
							local ok, err = pcall(beginB, verbKey)
							if not ok then warn(`[Selfblox] 武器诊断: {tostring(err)}`) end
						end)
					elseif job and job.kind == "A" and not job.warned then
						job.warned = true
						toast("武器诊断: 还在扫描, 扫完再开一炮")
					end
				end
			elseif self.Name == "Rearm" then -- 游戏自己或补弹按钮调用: 参数记下来
				local a = table.pack(...)
				sideNote(`Rearm 调用: {m} {a.n} 个参数 {fmt(a[1], 0, 60)} {fmt(a[2], 0, 60)}`)
			elseif self.Name == "CargoRemote" then -- 游戏存飞行存档: 顺手记下 airborne
				local a, b, c = ...
				if a == "flight" then
					if b == "save" and type(c) == "table" and type(rawget(c, "state")) == "table" then air = rawget(rawget(c, "state"), "airborne")
					elseif b == "clear" or b == "resume" then air = nil end
				end
			end
		end
		local function hook() -- 记下自己发出去的 Design (起飞那一刻): 之后靠它认 GC 里同一份的表
				if hooked then return true end
				hooked = ncAdd("weap", { FireServer = true, InvokeServer = true }, onCall)
				return hooked
		end
		local function scan(fast) -- GC 里找跟自己同一份的设计表 (游戏真正在读的那张) + 把名单交给形状扫描分帧过 (142)。143: 只调一次 getgc, 设计表也放到分帧里认 (不再整遍同步遍历)
			if not (own and getgc) then return end
			local ok, gc = pcall(getgc, true)
			if not ok or type(gc) ~= "table" then return end
			shapeJob = { gc = gc, k = nil, own = rawget(own, "radials"), pin = {}, win = shotWin, fast = fast == true }
		end
		local function clearDamageMask(list)
			if type(list) ~= "table" then return end
			for _, part in pairs(list) do
				if type(part) == "table" and rawget(part, "lostMask") ~= nil and pcall(rawset, part, "lostMask", nil) then
					wr += 1
				end
			end
		end
		local WING_CUT_FIELDS = { "cutLeft", "cutRight" }
		local function restoreWingDamage(design)
			if type(design) ~= "table" then return end
			-- 自机设计里的挂载武器、机身舱段也有 lostMask; 不依赖无限武器开关。
			clearDamageMask(rawget(design, "radials"))
			local fuselage = rawget(design, "fuselage")
			clearDamageMask(type(fuselage) == "table" and rawget(fuselage, "sections") or nil)
			local wings = rawget(design, "wings")
			if type(wings) ~= "table" then return end
			for _, wing in pairs(wings) do
				if type(wing) == "table" then
					if rawget(wing, "lostMask") ~= nil and pcall(rawset, wing, "lostMask", nil) then wr += 1 end
					clearDamageMask(rawget(wing, "controls"))
					clearDamageMask(rawget(wing, "mounts"))
					for _, field in ipairs(WING_CUT_FIELDS) do
						if rawget(wing, field) ~= nil and rawget(wing, field) ~= 0 and pcall(rawset, wing, field, 0) then
							wr += 1
						end
					end
				end
			end
		end
		local function apply() -- 结构损伤只恢复本机发出的 own; pinned 只供武器候选识别, 绝不用于机体恢复
			-- own 来自本机 CargoRemote/PlaneNet 发出的 Design。pinned 的 radials 匹配只是挂载指纹,
			-- 敌机可以使用完全相同的 kind/size/uid; 因此禁止从 pinned 恢复 radials / fuselage / wings。
			if F.pguard and type(own) == "table" then restoreWingDamage(own) end
		end
		local function status()
				local d = not F.wdiag and "" or job and ` 诊断{job.kind} {job.ph == "collect" and "等 getgc" or job.i .. "/" .. (job.ph == "cheap" and (job.rawList and #job.rawList or 0) or job.ph == "scan" and #job.list or #job.list + #snapA.list)}` or snapA and " 诊断: 等开炮" or " 诊断: 等重拍"
				local u = next(uiItems) and ` 界面 {uiText()}` or ""
				local rp = replayN > 0 and ` 重放{replayN}{replayOK and "✓" or (replayOff and "×" or "?")}` or (replayOff and ` 重放×({replayWhy or "走不了"})` or "")
				return `设计={own and "已认" or "未认(起飞一次)"} 表{#pinned} 写{wr} 扫{scanN} 补{rearmN}{rearmOff and "×" or ""}{air == true and " 跳(空)" or ""} 学表{fireN} 事件开火{wShotTotal} 钉{#pins} 拉回{pinN}{pinFail > 0 and (" 写不进" .. pinFail) or ""}` .. ` 形{shapeN} 形钉{shapePin}/{shapePinEver} 形拉{shapePull}{shapeFail > 0 and (" 形写不进" .. shapeFail) or ""}` .. rp .. d .. u .. ` 往来{wSent}发{wGot}收`
		end
		local function rearmNow(manual) -- 144: 「补弹」这一步只有这一份: 调游戏自己的 PlaneNet.Rearm (0 个参数)。手动按钮和自动补弹共用 (原来是 autoRearm / rearm 两份一模一样的)
			local pn = RS:FindFirstChild("PlaneNet")
			local r = pn and pn:FindFirstChild("Rearm")
			if not r then if manual then toast("没有 PlaneNet.Rearm") end return false end
			rearmN += 1
			wRec("发", "Rearm", if manual then "手动" else "自动")
			spawn(function()
				local ok, res = pcall(function() return r:InvokeServer() end)
				rearmRes = ok and fmt(res, 0, 80) or tostring(res)
				wRec("收", "Rearm 返回", rearmRes)
				if manual then -- 手动按的: 报结果、催一次重扫; 不数进「服务器没给补」
					toast(`补弹 → {ok and fmt(res, 0, 200) or tostring(res)}`)
					dirty = true
					return
				end
				-- 147: {ok=false} 也是「没给补」(145 真机连着 22 次都是它; 原来只认 wanted=0, 于是每 5 秒问一次问个没完)。连着 3 次没给补就停, 不再重试
				if not ok or type(res) ~= "table" or res.ok == false or res.wanted == 0 then
					rearmDead += 1
					if rearmDead >= 3 then rearmOff = true; toast("无限武器: 服务器补弹 3 次都没给补, 不再问服务器 (关掉再开开关才重试)") end
				else
					rearmDead = 0
				end
			end)
			return true
		end
		local function tick(dt)
				local now = os.clock()
				pcall(wWire) -- 167: 武器往来 (服务器推送) —— 开关没开也要挂, 全录才收得到
				pcall(wFlush) -- 攒的往来行写进日志 (0.5 秒一批)
				if F.wdiag then stepDiag(now); pcall(shapeStep, now) end -- 诊断分帧跑: 每帧只扫几毫秒, 不卡游戏 (135 真机一开诊断就卡死); 形状扫描顺手一起走 (142)
				local want = F.wmissile or F.wammo or F.wbomb
				if not want then
						if F.pguard then -- 飞机不损坏独立维护自机设计表, 不依赖无限武器开关
							if (dirty or now - lastScan > 8) and now - lastScan > 2.5 then
								dirty, lastScan = false, now; scanN += 1
								local ok, err = pcall(scan)
								if not ok then warn(`[Selfblox] 飞机损坏恢复扫描: {tostring(err)}`) end
							end
							if not F.wdiag then pcall(shapeStep, now) end -- 诊断分支在本 tick 开头已经推进过一次
							apply()
						end
						if F.wdiag then acc += dt; if acc >= 0.5 then acc = 0; say("weap_status", status()) end end
						return
				end
				if (dirty or now - lastScan > 8) and now - lastScan > 2.5 then
						dirty, lastScan = false, now; scanN += 1
						local ok, err = pcall(scan)
						if not ok then warn(`[Selfblox] 武器扫描: {tostring(err)}`) end
				end
				if shotWin and not F.wdiag and now - postAt > 4 and now - lastScan > 1 then -- 143: 刚开过炮: 弹药表可能是开火那一刻才建的 (141 真机 dump-4: 三张都在开火之后才出现在 GC 里), 补拍一份新名单赶在窗口里扫 (4 秒最多一次)
					postAt, lastScan = now, now; scanN += 1
					local ok, err = pcall(scan, true)
					if not ok then warn(`[Selfblox] 武器扫描: {tostring(err)}`) end
				end
				pcall(shapeStep, now) -- 142: 形状候选: 分帧扫 / 比对 / 拉回 (143: 设计表也在这步认, 所以排在 apply 前面)
				apply()
				pcall(pinStores)
				if shapeN == 0 and now - shotAt > 1 and now - shotAt < 3 then dirty = true end -- 142: 开了炮手上还没有形状候选: 弹药表多半是开火那一刻才建的, 催一次重扫
				acc += dt
				if acc >= 0.5 then
						acc = 0
						pcall(learnSweep, now)
						pcall(hudWatch)
						-- 界面当裁判: 开关开着的武器, 界面数字低于见过的最大值、连着 2 秒没回来 → 重放游戏自己的 "rearmed" 处理 (6 秒一次)
						local short = false
						for k, v in pairs(uiCounts(true)) do
								local sw = KIND_SW[k:match("^([^:]+)") or ""]
								if sw and F[sw] and uiMax[k] and v < uiMax[k] then short = true end
						end
						for k, v in pairs(lineCounts()) do -- 143: PlaneFlightHud/Weapons 那一行里的数字
								local sw = lineSwitch(k:match("^(.-)#") or "")
								if sw and F[sw] and v < lineMax[k] then short = true end
						end
						for o, r in pairs(cand) do -- 143: 形状候选里掉过、现在还低于见过的最大值、又没钉住的 (148: 判成冷却条 / 计时器的不算)
								local sw = r.sw or (r.verb and (LEARN_SW[r.verb] or SHAPE_SW[r.verb]))
								if sw and F[sw] and not r.pinned and not r.bad then
									local v = rawget(o, r.key)
									if type(v) == "number" and r.max and v < r.max then short = true; break end
								end
						end
						shortSince = short and (shortSince or now) or nil
						local replayDue = shortSince and now - shortSince > 2 and now - replayAt > 6 and not replayOff
						if replayDue then replayAt = now; pcall(replayRearm) end
						-- 147: 一次只走一条路, 都有上限 —— 数字掉了 2 秒没回来: 先重放一次游戏自己的 "rearmed" 处理; 重放走不了 / 没反应 (0.6 秒后才知道) 才问服务器, 5 秒一次, 连着 3 次没给补就停。什么都不掉就不问 (145 真机: 开关开着什么也没打, 2 分半里问了 22 次, 每次都是 {ok=false})
						if not short then rearmTries = 0 end -- 数字回来了: 下一回掉了重新数
						local replaySettled = (replayOff or replayOK == false) and now - replayAt > 1
						-- 148: 游戏说在空中就别问 (145 真机在天 22 次 + dump-6 那趟 3 次, 25 次全 {ok=false}, 白烧 3 次额度还锁死); 落地 / 没存档才问
						if not replayDue and replaySettled and not F.wdiag and short and not rearmOff and rearmTries < 6 and now - rearmAt >= 5 then
							if air == true then rearmSkip = true
							else rearmAt = now; rearmTries += 1; if rearmTries >= 6 then rearmOff = true; toast("无限武器: 弹药掉了问服务器 6 次还没回来, 不再问 (关掉再开开关才重试)") end; rearmNow(false) end
						end
						say("weap_status", status())
				end
		end
		-- ── 武器诊断: 弹药数存在哪张表里, 日志答不了。133 真机: 三个开关全开, 丢了 2 颗炸弹 14 发火箭, 写 0, 钉住的设计表上没出现 lostMask。
		--    做法: 开「武器诊断」拍一张快照 A, 自己开一炮 0.4 秒后拍 B, 把变了的表 (新增 / 消失 / 布尔 / 字符串 / 整数; 带武器字样的表连小数也列) 写进探针输出。
		--    135 真机: 一开诊断就卡死 —— 开关里一口气 getgc 再把 GC 里每张表都算一遍指纹。136 起分帧: 开关只登记, getgc 放到下一帧; 指纹每帧最多 256 张 / 5 毫秒;
		--    两次 getgc 至少隔 2 秒 (空表就 true / false 轮着再试, 连着 4 次空表就放弃); 一张表最多走 3000 条, 子表最多 80 条; 扫完之前开火不算数。
		local WORDS = { lostMask = true, radials = true, ammo = true, rounds = true, magazine = true, clip = true, shots = true, heat = true, overheat = true, missiles = true, bombs = true, rockets = true, guns = true, bomb = true, missile = true, gun = true, rocket = true, spent = true, used = true, charges = true, stores = true, armament = true, weapons = true, mounts = true, pods = true, flares = true, chaff = true, trigger = true, count = true, left = true, remaining = true } -- 带这些字样的表算「像武器状态」
		local LIM = 120 -- 一张表最多摊开这么多条; 超过只记条数和校验和
		local STEP, SUBMAX = 3000, 80 -- 一张表最多走这么多条 (子表也算) / 子表最多走这么多条: 135 真机一开诊断就卡死, 多半是大表套大表走了几百万条
		local SNAP_MAX = 150000 -- 一次最多收这么多张表 (GC 再大也不把内存吃光)
		local PER_TICK, BUDGET = 256, 0.005 -- 每帧最多扫这么多张表 / 这么多秒, 到点下一帧接着扫
		local function words() -- 通用武器字样 + 这架飞机的武器名 + 挂点号 ("3:1" = 第 3 个径向的第 1 个挂点); 返回 (精确字样表, 自己的武器名列表)
			local w, mine, rs = {}, {}, rawget(own or {}, "radials")
			for k in pairs(WORDS) do w[k] = true end
			if type(rs) == "table" then
				for i, r in ipairs(rs) do
					if type(r) == "table" then
						for _, k in ipairs({ "kind", "size" }) do local x = rawget(r, k); if type(x) == "string" then w[x] = true; if not table.find(mine, x) then mine[#mine + 1] = x end end end
						local uid = tonumber(rawget(r, "uid"))
						for j = 1, tonumber(rawget(r, "symmetry")) or 1 do w[`{i}:{j}`] = true; if uid then w[`{uid}:{j}`] = true end end
					end
				end
			end
			return w, mine
		end
		local function sig(t, wd, mine) -- 一张表的指纹: "路径\2值" 用 \1 连起来 (层与层之间 \3); 带武器字样前面加 !; 超过 LIM 条只记 "#条数:校验和"
			local parts, n, h, hot, left = {}, 0, 0, false, STEP
			local function walk(x, pre, d, cap)
				for k, v in next, x do
					n += 1
					left -= 1
					cap -= 1
					local ks = type(k) == "string"
					if ks and not hot then -- 键名带武器字样 (ammo=200 这种全数字的表也认)
						if wd[k] then hot = true else for _, w in ipairs(mine) do if k:find(w, 1, true) then hot = true; break end end end
					end
					local tv = type(v)
					if n <= LIM then -- 前 LIM 条: 路径和值都拼出来
						local p = pre .. (ks and k or tostring(k)) -- 布尔 / 表 / userdata 键都拼得起来 (拼不了这张表的指纹就整个失败)
						if tv == "number" or tv == "boolean" then
							local s = tostring(v)
							h = (h * 31 + #s + s:byte(1) + s:byte(math.ceil(#s / 2)) + s:byte(-1)) % 1000003
							parts[#parts + 1] = p .. "\2" .. s
						elseif tv == "string" then
							if wd[v] then hot = true end
							h = (h * 31 + #v) % 1000003
							parts[#parts + 1] = p .. "\2" .. v:gsub("%c", "?")
						elseif tv == "table" then
							if d > 0 and left > 0 and cap > 0 then walk(v, p .. "\3", d - 1, SUBMAX) end
						else
							h = (h * 31 + 7) % 1000003
							parts[#parts + 1] = p .. "\2" .. typeof(v) .. ":" .. tostring(v):sub(1, 24)
						end
					else -- 后面的只喂校验和, 不拼字符串 (大表拼字符串会把手机拖死)
						if tv == "number" then
							local q = v % 1000003
							if q ~= q then q = 0 end -- nan / inf
							h = (h * 31 + q) % 1000003
						elseif tv == "boolean" then h = (h * 31 + (v and 3 or 1)) % 1000003
						elseif tv == "string" then h = (h * 31 + #v) % 1000003
						elseif tv == "table" then
							h = (h * 31 + 5) % 1000003
							if d > 0 and left > 0 and cap > 0 then walk(v, pre, d - 1, SUBMAX) end
						else h = (h * 31 + 7) % 1000003 end
					end
					if left <= 0 or cap <= 0 then break end
				end
			end
			walk(t, "", 3, STEP)
			return (hot and "!" or "") .. (n > LIM and "#" .. n .. ":" .. math.floor(h) or table.concat(parts, "\1"))
		end
		local gcAt = -1e9 -- 上一次调 getgc 的时刻: 任意两次至少隔 2 秒 (135 真机每 2 秒连调 3 次, 游戏一直卡)
		local function newJob(kind, verb) -- 一张快照分三步: collect (调一次 getgc, 收下表名单) → scan (分帧算指纹) → diff (只有 B: 分帧跟 A 比)
			local wd, mine = words()
			local j = { kind = kind, ph = "collect", verb = verb, list = nil, i = 1, j = 1, v = {}, n = 0, hot = 0, fail = 0, err = nil, raw = 0, tries = 0, got = false, bad = false, why = nil, t0 = gcAt, wd = wd, mine = mine, rows = {}, quiet = 0, newN = 0, goneN = 0, ex = {}, fp = {}, rawList = nil, all = kind == "B" and {} or nil }
			ownTbl[j], ownTbl[j.v], ownTbl[j.rows], ownTbl[j.ex], ownTbl[j.fp], ownTbl[wd], ownTbl[mine] = true, true, true, true, true, true -- 自己家的表: 不进快照, 也不出现在差里
			if j.all then ownTbl[j.all] = true end
			return j
		end
		local function hotIn(A, o) local s = rawget(A.v, o); return s ~= nil and s:sub(1, 1) == "!" end -- A 快照里这张表带武器字样
		local function cheap(o, d, st) -- 便宜指纹: 最多走 256 条、3 层, 键名 / 值搅成一个数 (不拼字符串, 跟遍历顺序无关); 走不完返回 nil (键多的表遍历顺序一变就说不清)
				d = d or 0 -- 顶层是 nil: 拿 nil 跟 3 比会炸
				st = st or { n = 0, h = 0 }
				for k, v in pairs(o) do
						st.n += 1
						if st.n > 256 then return nil end
						local tk, tv = type(k), type(v)
						local a = tk == "number" and k or (tk == "string" and (#k * 131 + (k:byte(1) or 0) + (k:byte(-1) or 0) * 7) or 0)
						local b = 0
						if tv == "number" then b = v
						elseif tv == "string" then b = #v * 131 + (v:byte(1) or 0) + (v:byte(-1) or 0) * 7
						elseif tv == "boolean" then b = v and 1 or 2
						elseif tv == "table" and d < 3 then
								if cheap(v, d + 1, st) == nil then return nil end -- 子表的条目直接搅进同一个累加器
						end
						st.h = (st.h + (a % 1000003) * 1000003 + (b % 1000003)) % 2147483647
				end
				return st.h
		end
		local function collect(j) -- 调一次 getgc, 把表名单收进数组 (数组 / 带洞 / 集合三种形状都收); 空表 = false
				-- A: 全收, 指纹阶段顺手记下每张表的便宜指纹。B (139 真机扫到 60945/150000 没扫完): 先全收, 再分帧过一遍便宜指纹, 只留下「便宜指纹跟 A 不一样 / A 之后新出现 /
				-- 指纹说不清又带武器字样」的表, 几十张就扫完。
				gcAt = os.clock()
				local ok, g = pcall(getgc, j.tries % 2 == 0) -- true / false 轮着试: 执行器对参数约定不统一
				j.tries += 1
				if not ok or type(g) ~= "table" then
						if not ok then j.bad = true end
						j.why = j.why or tostring(g)
						return false
				end
				j.got = true
				local list, n, A = {}, 0, j.kind == "B" and snapA or nil
				for k, v in pairs(g) do
						local o = type(v) == "table" and v or (type(k) == "table" and k or nil)
						if o then
								n += 1
								if #list < SNAP_MAX then list[#list + 1] = o end
								if A then j.all[o] = true end -- 这次 getgc 里出现过的表 (B 只查一部分, 「消失」要靠它)
						end
				end
				j.raw = n
				if n == 0 then return false end
				if A then j.rawList, j.list = list, {} else j.list = list end
				ownTbl[list] = true
				if not shapeJob then shapeJob = { gc = list, k = nil, own = own and rawget(own, "radials") or nil, pin = {}, win = nil, fast = false } end -- 142: 顺手让形状扫描也过一遍这份名单
				if A then ownTbl[j.list] = true end
				return true
		end
		local function attrSnap() -- 自己飞机每个部件的属性 (弹药也可能挂在部件上); 返回 (路径.属性 = 值, 条数)
			local m, n = {}, 0
			ownTbl[m] = true
			for _, p in ipairs(planes or {}) do
				if p.mine and typeof(p.model) == "Instance" then
					for _, d in ipairs(p.model:GetDescendants()) do
						local ok, at = pcall(d.GetAttributes, d)
						if ok and next(at) ~= nil then
							local path = d:GetFullName()
							for k, v in pairs(at) do m[path .. "." .. k] = tostring(v); n += 1 end
						end
					end
				end
			end
			return m, n
		end
		local function unsig(s) -- 指纹 → { 路径 = 值 }; 大表返回 nil
			if s:sub(1, 1) == "#" or s:sub(2, 2) == "#" then return nil end -- 大表: "#条数:校验和" (前面可能还有一个 !)
			local m = {}
			for e in s:gmatch("[^\1]+") do
				local p, v = e:match("^(.-)\2(.*)$")
				if p then m[p:sub(1, 1) == "!" and p:sub(2) or p] = v end -- 最前面那个 ! 是「带武器字样」标记, 粘在第一条路径上, 去掉
			end
			return m
		end
		local function show(v) return v == nil and "∅" or (#v > 48 and v:sub(1, 48) .. "…" or v) end
		local function rowOf(A, B, t, rows) -- 一张变了的表 → 记一行; 返回 true = 只是不带武器字样的小数 / 遍历顺序变了, 不列
			local a, s = A.v[t], B.v[t]
			local da, db = unsig(a), unsig(s)
			local hot = s:sub(1, 1) == "!"
			local sc, det = hot and 50 or 0, {}
			if da and db then
				local diff = false
				for p, x in pairs(da) do if db[p] ~= x then diff = true end end
				for p in pairs(db) do if da[p] == nil then diff = true end end
				if not diff then return true end -- 只是遍历顺序变了 (加键会触发重排), 内容没变
				for p, x in pairs(da) do
					local y = db[p]
					if y == nil then sc += 10; det[#det + 1] = `{(p:gsub("\3", "."))}: {show(x)} → ∅`
					elseif y ~= x then
						local both = tonumber(x) and tonumber(y)
						local k = both and ((x:match("^-?%d+$") and y:match("^-?%d+$")) and "整数" or "小数") or "改"
						if k ~= "小数" or hot then
							sc += k == "整数" and 3 or 10
							det[#det + 1] = `{(p:gsub("\3", "."))}: {show(x)} → {show(y)}`
						end
					end
				end
				for p, y in pairs(db) do if da[p] == nil then sc += 10; det[#det + 1] = `{(p:gsub("\3", "."))}: ∅ → {show(y)}` end end
			else
				sc += 1; det[1] = `大表 {show(a)} → {show(s)}`
			end
			if sc == 0 then return true end
			rows[#rows + 1] = { sc = sc, hot = hot, det = det }
			return false
		end
		local hotA = {}; ownTbl[hotA] = true -- A 快照里带武器字样的表 (短的在前, 最多 25 条)
		local function hotLine(s) return "  热 " .. s:sub(2, 280):gsub("[\1\3]", " "):gsub("\2", "=") end
		armExpiry = function() -- 2 分钟没开火: 快照丢掉, 开关弹回关
			delay(120, function()
				if snapA and not job and os.clock() - snapAt > 119 then
					snapA, attrA, shotVerb = nil, nil, nil
					F.wdiag = false
					if W.wdiag then W.wdiag(false, true) end
					toast("武器诊断: 2 分钟没开火, 快照已丢")
				end
			end)
		end
		local function finishA(j) -- A 扫完: 存下快照, 先列带武器字样的表, 等开火
			job = nil
			snapA, shotVerb, snapAt = j, nil, os.clock()
			local nAttr
			attrA, nAttr = attrSnap()
			table.clear(hotA)
			for _, s in pairs(j.v) do if s:sub(1, 1) == "!" then hotA[#hotA + 1] = s end end
			table.sort(hotA, function(x, y) return #x < #y end)
			table.clear(notes)
			note(`诊断 A: GC 表 {j.n} 张 (getgc 给 {j.raw} 个, 试 {j.tries} 次; 指纹失败 {j.fail} 个{j.err and (": " .. j.err) or ""}), 带武器字样 {#hotA} 张; 飞机属性 {nAttr} 条。还没开火: 先列带武器字样的表 (短的在前, 前 25 张)`)
			for i = 1, math.min(#hotA, 25) do note(hotLine(hotA[i])) end
			for _, x in ipairs(shapeRows()) do note(x) end -- 142: 形状表开火前长什么样
			toast(`武器诊断: 拍到 {j.n} 张表 — 开一炮 (炸弹 / 火箭 / 导弹 / 机炮), 再点 写报告`)
			armExpiry()
		end
		local function finishB(j) -- B 扫完 + 比完: 出报告, 开关弹回关
			local A, aA = snapA, attrA or {}
			job, snapA, attrA, shotVerb = nil, nil, nil, nil
			local rows = j.rows
			table.sort(rows, function(x, y) return x.sc > y.sc end)
			local out = {}
			out[1] = `诊断 A: GC 表 {A.n} 张 (getgc 给 {A.raw} 个; 指纹失败 {A.fail} 个), 带武器字样 {A.hot} 张`
				out[2] = `诊断 B: 开火 {j.verb} 后变了 {#rows + j.quiet} 张表 (只查了便宜指纹变了 / 新出现 / 指纹说不清又带武器字样的 {j.n} 张; 按可疑程度列前 30; 另有 {j.quiet} 张只是不带武器字样的小数在变, 没列); 新增 {j.newN} 张, 消失 {j.goneN} 张`
			for i = 1, math.min(#rows, 30) do
				local r = rows[i]
				out[#out + 1] = ` 变[{i}] {r.hot and "带武器字样 " or ""}分{r.sc}`
				for k = 1, math.min(#r.det, 6) do out[#out + 1] = "    " .. r.det[k] end
				if #r.det > 6 then out[#out + 1] = `    …另 {#r.det - 6} 条` end
			end
			for _, x in ipairs(j.ex) do out[#out + 1] = x end
			local AB, na = attrSnap(), 0
			for k, v in pairs(AB) do if aA[k] ~= v then na += 1; if na <= 12 then out[#out + 1] = ` 属性 {k}: {show(aA[k])} → {show(v)}` end end end
			for k, v in pairs(aA) do if AB[k] == nil then na += 1; if na <= 12 then out[#out + 1] = ` 属性 {k}: {show(v)} → ∅` end end end
			out[#out + 1] = `飞机属性变了 {na} 条`
			out[#out + 1] = `── A 快照里带武器字样的表 ({#hotA} 张, 短的在前, 前 25 张) ──`
			for i = 1, math.min(#hotA, 25) do out[#out + 1] = hotLine(hotA[i]) end
			for _, x in ipairs(shapeRows()) do out[#out + 1] = x end -- 142: 形状表开火后长什么样 (跟 A 那份对一下)
			table.clear(notes)
			for i = 1, math.min(#out, 320) do note(out[i]) end
			F.wdiag = false
			if W.wdiag then W.wdiag(false, true) end
			toast(`武器诊断: 开火 {j.verb} 前后变了 {#rows + j.quiet} 张表 → 点 写报告 看 weap`)
		end
		beginA = function() job = newJob("A"); diagTry = os.clock() end -- 只登记: getgc 放到下一帧的 tick 里调, 不卡开关
		beginB = function(verb) if snapA and not job then job = newJob("B", verb) end end
		stepDiag = function(now) -- 诊断状态机: 每帧走一步
			local j = job
			if j and j.kind == "B" and not snapA then job = nil; return end -- 快照 A 没了 (开关重开 / 过期): 这一张不算
			if not j then
				if not snapA and now - diagTry > 2 then beginA() end -- 开着但没拍到 (空表 / 第二张没拍到): 隔 2 秒重拍 A
				return
			end
			if j.ph == "collect" then
				if now - j.t0 < 2 then return end -- getgc 很贵: 两次至少隔 2 秒 (135 真机: 每 2 秒连调 3 次, 游戏一直卡)
				if collect(j) then
					j.ph, j.t0, j.i = j.kind == "B" and "cheap" or "scan", os.clock(), 1
				elseif j.bad or j.tries >= 4 then
					job = nil
					if j.kind == "A" then -- getgc 不可用 / 连着 4 次空表: 别重试了, 开关弹回关
						warn(`[Selfblox] 武器诊断: {j.bad and (j.why or "getgc 不可用") or "getgc 连续 4 次给空表"}`)
						F.wdiag = false
						if W.wdiag then W.wdiag(false, true) end
						toast(j.bad and "武器诊断: getgc 不可用 (看日志)" or "武器诊断: getgc 连着 4 次给空表, 放弃")
					else -- 第二张没拍到: 这次不算, 2 秒后重拍 A, 开关留着
						table.clear(notes)
						note(`诊断: 开火 {j.verb} 后第二张没拍到 (getgc 试 {j.tries} 次{j.why and (", " .. j.why) or ""}); 这次不算, 2 秒后重拍, 再开一炮`)
						toast("武器诊断: 第二张没拍到, 2 秒后重拍, 再开一炮")
						snapA, attrA, shotVerb = nil, nil, nil
						diagTry = now
					end
				else
					j.t0 = now -- 空表: 2 秒后换个参数再试
				end
				return
			end
			local t0, c = os.clock(), 0
			local function spent() c += 1; return c >= PER_TICK or (c % 16 == 0 and os.clock() - t0 > BUDGET) end
				if j.ph == "cheap" then -- B: 分帧过一遍便宜指纹 (一帧最多 4000 张 / 8 毫秒), 只留下可能变了的表
						local raw, A, i, c2 = j.rawList or j.list or {}, snapA, j.i, 0
						while i <= #raw do
								local o = raw[i]
								i += 1
								if not ownTbl[o] then
										local ok, c = pcall(cheap, o)
										if not ok then c = nil end
										local a = A and A.fp[o]
										if (c ~= nil and a ~= nil and c ~= a) or (a == nil and c ~= nil) or (c == nil and A and hotIn(A, o)) then j.list[#j.list + 1] = o end
								end
									c2 += 1
									if c2 >= 4000 or (c2 % 64 == 0 and os.clock() - t0 > 0.008) then break end
						end
						j.i = i
						if i > #raw then j.ph, j.i = "scan", 1 end
						return
				end
				if j.ph == "scan" then -- 分帧算指纹
				local list, v, wd, mine, i = j.list, j.v, j.wd, j.mine, j.i
				while i <= #list do
					local o = list[i]
					i += 1
					if not ownTbl[o] and not v[o] then
						local ok, s = pcall(sig, o, wd, mine)
						if ok then
							v[o] = s
							j.n += 1
							if s:sub(1, 1) == "!" then j.hot += 1 end
						else
							j.fail += 1
							if not j.err then j.err = tostring(s) end
						end
						if j.kind == "A" then -- 便宜指纹顺手记下 (B 靠它挑表)
							local ok2, c = pcall(cheap, o)
							if ok2 then j.fp[o] = c end
						end
					end
					if spent() then break end
				end
				j.i = i
				if i > #list then
					if j.kind == "A" then finishA(j) else j.ph, j.i = "diff", 1 end -- 比对从头走 (游标 i 扫完已经在末尾了)
				end
				return
			end
			-- diff: B 跟 A 逐张比 (先 B 的名单, 再 A 里消失的表)
			local A, i = snapA, j.i
			while i <= #j.list do
				local o = j.list[i]
				i += 1
				local s = j.v[o]
				if A.v[o] then
					if s and A.v[o] ~= s and rowOf(A, j, o, j.rows) then j.quiet += 1 end
				elseif s then
					j.newN += 1 -- 新出现的表: 太多, 只记数; 带武器字样的留几条样本
					if s:sub(1, 1) == "!" and #j.ex < 8 then j.ex[#j.ex + 1] = `新增 {hotLine(s)}` end
				end
				if spent() then break end
			end
			j.i = i
			if i > #j.list then
				local al, k, k2 = A.list, j.j, 0
				while k <= #al do
					local o = al[k]
					k += 1
								if A.v[o] and not j.all[o] then
										j.goneN += 1 -- A 里有、这次 getgc 里没了的表
						if A.v[o]:sub(1, 1) == "!" and #j.ex < 16 then j.ex[#j.ex + 1] = `消失 {hotLine(A.v[o])}` end
					end
									k2 += 1
									if k2 >= 20000 then break end
				end
				j.j = k
				if k > #al then finishB(j) end
			end
		end

		local function sync() -- 三个都开 = 总开关亮
			local all = F.wmissile and F.wammo and F.wbomb
			if F.wall ~= all then F.wall = all; if W.wall then W.wall(all, true) end end
		end
		local function onSub(v) -- 分开关: 钩子装上 (记自己发出去的 Design), 再让总开关跟着亮/灭
			if v and not hook() then toast("执行器没有 hookmetamethod"); return false end
				if v then pcall(hudWatch) end -- 界面上的弹药数字: 挂上信号, 数字变了也学一次
			rearmDead, rearmOff, rearmTries, rearmSkip = 0, false, 0, false -- 147: 开关动一下: 重新允许问服务器
			dirty = true
			sync()
			return true
		end
		local function onAll(v) -- 总开关: 三个一起翻
			if not onSub(v) then return false end
			for _, k in ipairs(SUB) do F[k] = v; if W[k] then W[k](v, true) end end
			sync()
			return true
		end
		-- 167: 三个分开关摆出来 (一行三格), 总开关不再占控件 —— 原来只有一个「无限武器」, 想单开一种都没有入口
		feature{ group = "武器", layout = "triple", key = "wmissile", label = "导弹", set = onSub }
		feature{ group = "武器", layout = "triple", key = "wammo", label = "机炮", set = onSub }
		feature{ group = "武器", layout = "triple", key = "wbomb", label = "炸弹", set = onSub }
		feature{ group = "武器",  hidden = true, key = "wall", label = "无限武器", set = onAll }
		-- 「武器诊断」和「探针」是录制件: 控件在志页, 函数留在这里
		logFns.setWdiag = function(v)
			diagGen += 1
			if not v then snapA, attrA, shotVerb, job = nil, nil, nil, nil; return true end
			if not getgc then toast("执行器没有 getgc"); return false end
			beginA() -- 只登记: getgc 放到下一帧的 tick 里调, 不卡开关
			toast("武器诊断: 开始扫描 GC (分帧扫, 不卡)…")
			return true
		end
		feature{ group = "武器",  kind = "btn", w = 0.5, label = "补弹", fn = function() rearmNow(true) end } -- 146: 按一下只问一次服务器 (144 并进来的「先重放再问服务器」是同一个补弹跑两遍)
		feature{ group = "武器",  kind = "text", key = "weap_status", label = "开关开着才补; 武器事件随普通录制写入", init = function() hook(); pcall(wWire); pcall(wFlush) end, off = function() ncDel("weap") end } -- 157 查实: 这行是活状态 (武器诊断每半秒刷), 不能删
		feature{ kind = "dump", key = "weap", dump = function(forLog)
			local L = { `-- 武器: 导弹={tostring(F.wmissile)} 机炮={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} {status()} 自动补弹上次返回={rearmRes}` }
				L[#L + 1] = `-- 武器往来: 记到 {wCount} 种 (发 {wSent} / 收 {wGot}), 服务器推送连接={wConn and "已挂" or "没挂 (PlaneNet.Weapons 还没出现)"}, 日志={if (F.rec or F.logdetail) then "开" else "关 (只留在这里)"}, 开火即补={fireFixN} 次`
				L[#L + 1] = `-- 武器使用时刻: 累计 {wShotTotal} 次, 保留最近 {#wShots} 次`
				if forLog then -- 逐条开火/往来已由 wFlush 写入「武器往来」事件流, 自动日志不重复; 写报告仍给全量
					if #wShots > 0 or #wTrail > 0 then L[#L + 1] = `  (自动日志不重复列逐条开火/往来: 见事件流; 全量用「写报告」)` end
				else
					for i = math.max(1, #wShots - 39), #wShots do local r = wShots[i]; L[#L + 1] = `  开火#{i + wShotTotal - #wShots} {r.at} {r.verb} {r.body}` end
				end
				for _, x in ipairs(notes) do L[#L + 1] = "  探针 " .. x .. ((noteN[x] or 1) > 1 and ` ×{noteN[x]}` or "") end -- 147: 探针数到几张一样的表就 ×N
				for _, x in ipairs(side) do L[#L + 1] = `  钩子 {x} ×{sideN[x]} (累计, 末次 {sideT[x]})` end -- 147: 累计几次 + 末次时刻, 不再每行一条「(第 N 次)」
				if not forLog then for i = math.max(1, #wTrail - 30), #wTrail do local r = wTrail[i]; L[#L + 1] = `  往来 {r.at} {r.dir} {r.verb} {r.body}{(r.n > 1 and " ×" .. r.n or "")}` end end
				for i, r in ipairs(pins) do
						if not r.dead then L[#L + 1] = `  钉[{#pins - i + 1}] {r.sw} {r.path} = {tostring(r.last)} (最大 {r.max}, 掉过 {r.hits} 次{r.up and ", 上值" or ""}{r.noisy and ", 自己会变" or ""})` end
				end
				for _, x in ipairs(shapeRows()) do L[#L + 1] = "  " .. x end
				if uiLine then -- 143: 界面上那一行弹药数 + 每个数字归哪个开关
					local ok, s = pcall(function() return uiLine.Text end)
					local lc, ks, p = lineCounts(), {}, {}
					for k in pairs(lc) do ks[#ks + 1] = k end
					table.sort(ks)
					for _, k in ipairs(ks) do p[#p + 1] = `{k}={lc[k]}/{lineMax[k]}({tostring(lineSwitch(k:match("^(.-)#") or ""))})` end
					L[#L + 1] = `  界面行: {tostring(ok and s or "?")}`
					L[#L + 1] = `  界面行数字: {table.concat(p, " ")}`
				end
				if learnN > 0 and #pins == 0 then L[#L + 1] = `  学: 手上有 {learnN} 个整数记录, 还没有认准的弹药计数 (开一炮看看)` end
				return L
		end }
		feature{ kind = "tick", tick = tick }
		weapStatus = function() -- 飞机页状态行追加: 开关都没开也没扫过就什么都不加
			if not (F.wmissile or F.wammo or F.wbomb or scanN > 0) then return "" end
			return ` 武器: 导弹={tostring(F.wmissile)} 子弹={tostring(F.wammo)} 炸弹={tostring(F.wbomb)} {status()}`
		end
	return weapStatus
end -- ═════════ 武 完 ═════════
