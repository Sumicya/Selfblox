## 2026-12-31：飞机诊断探针按职责拆分

### 问题边界与事实
- 观测：`src/features/plane.luau` 的末段同时注册 Fuel 函数探针、PlaneBuilder 模块接口、触地/坠毁和真零件/状态表探针，与飞行增强、 Damage 保护混在同一文件；`src/manifest.json` 已支持确定性 ordered-byte-concatenation。
- 目标：把这四个独立诊断入口抽成一个显式依赖的安装器，保持注册顺序、dump 键、日志格式和单文件一次 `loadstring`；不改飞行、武器、配置、 Damage 或日志行为。同时让 `deadscan.py --manifest` 按 manifest 拼接扫描全源码，单文件模式保持原行为。
- 约束：当前分支 `arena/12de5141-selfblox`，基线 HEAD `e3791fcfedd200d5a7f83ca87877914d491b5518`；不新增运行时依赖、workflow、发布或部署，不改测试来消除既有失败。
- 读证：`https://github.com/Sumicya/selfs/blob/e94c127aa4998bf86f96fc764eddb9f1e5e1d065/GLOBAL.md`；提交 `e94c127aa4998bf86f96fc764eddb9f1e5e1d065`；20014 B；已读全文（本地副本 SHA-256 `449a70e5bab7c67f1d85b1effbf5eb100e85c1c9eea1c769622d57270c48bfd0`）。
- 基线读数（2026-12-31 13:57:43 +0800）：`selfblox.lua` 6262 行 / 356562 B，SHA-256 `04f6026c73564670d75e2033aacfcacb17fe33bf7e2ce3b43310bbee3d1dfd55`；`src/features/plane.luau` 2277 行 / 125835 B。

### 四问
一、顶尖实践还会补什么：诊断安装器应显式接收依赖，而不是继续捕获飞机页的大词法闭包；共享的 `planes`、`liveT` 和 `get3` 只传引用，不复制状态，注册顺序仍由调用点决定。
二、应从哪份原始材料入手：`src/features/plane.luau` 的 `fuelp` / `mods` / `crash` / `probe` 段、`src/manifest.json`、现有 Luau runner 与 `tools/blindspots.json`；规范以上述读证为准。
三、用什么方法和工具：新建 `src/features/plane_probes.luau` 的 `installPlaneProbes(P)`，把原段原样移动并只调整依赖别名，在原调用位置以显式表调用；manifest 按依赖先后加入，再由 `tools/build.py` 重建单文件。`deadscan.py` 增加 `--manifest` 模式，按同一顺序分析主代码并映回源文件。
四、用什么外部指标证明结果正确：四类 dump 键及注册顺序不变；`build.py --check`、Luau `-O0/-O1/-O2`、deadscan、Python unittest 和现有 Luau 测试与基线逐项比较；改前改后用 `wc -l`、`wc -c` 和 `sha256sum` 复算。Delta 真机行为不在本轮宣称通过。

### 验收判据
- 新安装器只负责四类诊断注册，`plane.luau` 不再包含这四段实现；生成 bundle 与 manifest 字节一致，`deadscan.py --manifest` 覆盖全部 19 个运行时源文件。
- 已通过的测试保持通过，原有失败测试只允许与改前基线相同，不新增失败；未运行的 Delta 验收继续记录为未验证。

### 实施与验证记录
- 观测：原探针段 8148 B 与新文件中的移动段逐字节相同；只新增安装器、显式依赖表和 manifest 顺序。`plane.luau` 的四类 dump 实现已移出，调用位置及 `fuelp → mods → crash → probe` 顺序不变。
- 构建读数：改前 `selfblox.lua` 6262 行 / 356562 B，SHA-256 `04f6026c73564670d75e2033aacfcacb17fe33bf7e2ce3b43310bbee3d1dfd55`；改后 6266 行 / 356838 B，SHA-256 `ab1c482cb9685ac13c90fdb621423ce802c2f4f0b845ec9f3017c8e7fb8fa30d`。复算：`wc -l -c selfblox.lua && sha256sum selfblox.lua`。
- 本地检查：`python3 tools/build.py --check`、Luau 0.751 `-O0/-O1/-O2`、默认 `deadscan` 和 `deadscan.py --manifest`（19 个源文件）、API Dump 扫描均通过；Python unittest 为 55 项通过。9 个现有 Luau runner 与改前退出码及标准化输出相同：layout/moc/log/plane_log 通过，flight/fold_gesture/steer/weap/weapon_event 沿用既有失败。
- API 读证：`MaximumADHD/Roblox-Client-Tracker` 提交 `8e75c3d726b12912b6abf3334a4924d3c2537b2e` 的 `API-Dump.json`，8083914 B，SHA-256 `a54aff836124321fd6d4d5d8083a2113848e66b15c678eca0b0aa7a0a8b121b3`；`tools/apiscan.py selfblox.lua` 返回 0 个定义问题，未知类型人工列表保留为人工复核项。
- 单独扫描 `src/features/plane_probes.luau` 会因跨文件引用把 `installPlaneProbes` 误报为疑似死码；`deadscan.py --manifest` 按真实拼接顺序扫描全源码为 0，单文件模式的该限制已写入 `tools/blindspots.json`。
- 未验证：Delta 真机的 Fuel hook、crash namecall、mods require、真零件/状态表采样和完整功能行为；本轮不 bump VERSION、不打 tag、不出包、不发布。

## 2026-12-30（三）：无限油 / 高机动 / 飞机不损坏统一自动诊断

### 问题边界与四问
- 观测：录制器简略模式默认写入 `probe/weap/crash/mods/fuelp`，但飞机的 `planeLines` 只在「录明细」时遍历；Fuel 的油箱钉子状态、`uiAimSummary` 活动方向标志候选、Damage 的拦截/放行计数与备注都在 `planeLines`。因此只开录制时，三项功能的关键诊断没有进入日志。
- 顶尖实践：诊断应跟随功能开关自动采集；采集频率有上限，内容签名去重；不要求用户额外打开明细，也不让每个日志 tick 都扫描完整界面。
- 原始材料：`src/features/recorder.luau` 的 `logTick` 自动探针列表；`src/features/plane.luau` 的 `planeLines`、`uiAimSummary`、`guardLines`、`fuelp`；`tools/log_test.lua` 的 C 段。
- 方法与工具：当 `F.pfuel/F.pmaneuver/F.pguard` 任一开启且 `F.logdetail=false` 时，将 `DUMP.plane` 加入自动采集；采样间隔至少 1 秒，默认跟随日志间隔；复用 `lastDump` 签名去重。录明细开启时仍走原全量路径，避免重复调用。
- 外部判据：关闭三项时简略日志不出现 plane dump；分别开启无限油、高机动、飞机不损坏时，简略日志分别出现油箱钉子、活动方向标志、Damage 状态；1 秒内不重复采集，窗口到期后恢复；`tools/run_log_test.py` 与项目构建检查通过。

### 实施
- 录制器新增按功能开关触发的 `plane` 自动诊断；最大采样频率 1 Hz，日志间隔大于 1 秒时遵循日志间隔。
- 一份日志即可同时记录三项功能状态；Fuel API 真实调用由既有 `fuelp` 透明探针提供，油箱认领状态由 `plane` 诊断提供。
- 高机动的方向标志候选和飞机保护的 Damage 钩子状态不再依赖用户开启「录明细」。

## 2026-12-30（二）：Fuel 模块函数透明探针

### 问题边界与四问
- 观测：真机 `-- fuelp` 已确认飞机零件没有 fuel/liquid/oxid 属性；`PlaneBuilder.Fuel` 导出 `capacity/contents/holds/litres/mixtureOf/mixtureText/systems/usable`。当前油箱表补写仍存在认领不稳，不能把字段名列表当作函数调用契约。
- 顶尖实践：先在真实调用路径上取得函数参数与返回结构，再决定从哪个函数读取或更新；探针必须透明，不改变函数参数、返回值和异常。
- 原始材料：2026-12-30 真机 `Selfblox_log.txt` 的 `-- fuelp`、`-- mods`、油箱认领行，以及当前 `src/features/plane.luau`。
- 方法与工具：对 `Fuel` 模块八个已知导出函数用 `hookfunction` 包装；记录前四次调用的参数/返回类型及浅层表键；保留原函数返回值与多返回值；不调用未知函数、不构造参数、不改模块字段。
- 外部判据：真机日志能给出各函数的真实调用参数/返回结构；模块原有行为不变；`tools/build.py --check` 的产物字节与源码拼接一致。函数探针的运行结果仍需真机采样。

### 本轮实现
- `src/features/plane.luau` 的 `fuelp` 改为一次安装、持续读取的透明函数探针；仅对真实模块已导出的八个函数安装 hookfunction。未调用的函数标记「尚无调用」，挂钩失败逐项报告。
- 探针只保留浅层摘要，不持有游戏对象引用；最多记录每个函数前四次调用的参数/返回结构；自动录制模式不输出不断变化的调用计数，避免每轮日志重复刷屏。
- 未改变油箱认领、补油目标或真实模块行为；下一步依据真机函数样本确定可安全读取的 Fuel 数据路径，再替换不稳定的 GC 认领分支。
- 本地 Luau runner 不可用，本轮未运行 Luau 编译与 `run_flight_test.py`；构建产物按 manifest 拼接并核对字节一致性。真机未验证。

# 需求记录

## 2026-12-30（十五）：RCS 没有被无限油覆盖 —— 先加字段全量打印

### 事实
- 真机日志（1.61 MB / 13,334 行，`26.12.20.3.179`）：状态行 `高机动=开×2.6 活表=3张 (候选 0 / 钉 4 / 扫描 2 / 写 速0 气0 姿0 坡0 角2542 油21692 省15650)` —— 绑表这条通了。
- 钉上的是 `油箱.wing:1.liquid/oxidiser` 与 `油箱.section:3.liquid/oxidiser`；`wing:2` 一直是 `未匹配 (wing:2=90.11/0)`，容量 0。
- 游戏 HUD：`175 L of RCS fuel on board (178 kg), enough for about 5 s` —— RCS 是**独立资源**，不在我们钉的两类字段里。
- Fuel 模块探针：`systems` 返回 `{fuselage=fuselage, wing:1=fuselage, wing:2=fuselage}`，`contents` 只有 `liquid`（kerosene），没有任何 RCS 字段出现在存档表或油箱表里。
- 结论：RCS **没有被无限油覆盖**，原因是字段都没找到，不是「补不满」。

### 四问
一、顶尖实践：补资源前先把「资源到底存在哪个字段」用日志钉死，而不是照着已有字段猜一个。
二、入手：`src/features/plane.luau` 的飞机 dump 段。
三、方法：换机后第一份存档时，把存档顶层键（名:类型=值）和每张油箱表的键全量列一次（`存档字段 (N)` / `油箱字段`），每架飞机只列一次，换机（clock 回退）重置。
四、外部指标：真机日志出现 `存档字段 (` 行，且其中能看到 RCS 相关字段名；看不到就说明 RCS 不在存档里，得换路径（Fuel 模块 systems/holds 或零件属性）。

### 验收
- 新增 A27：新飞机存档后 dump 里出现 `存档字段 (` 与 `油箱字段:`；A26（后台绑活表）仍通过。
- build 357,844 B / `8255d499`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 156/27（27 项均为既有失败家族 J/Q/T0/U5/U6/V）。真机未验证。

## 2026-12-30（十四）：活表从来没绑上——搜索根本没启动；加「后台绑活表」开关

### 事实
- 真机日志状态行：`活表=0张 (候选 0 / 钉 0 / 扫描 0 / 未果 0)`，`按住加速/减速/左移/右移/响应/翻滚` 全是 false。`扫描 0` 说明整遍 GC 搜索一次都没跑过，不是搜了没找到。
- 代码路径：`want = needLive() or armed`，`needLive()` 只认按住类飞行钮（加速/减速/左右移/响应/翻滚/高机动）；没按就不搜，所以永远绑不上。
- 这是有意为之：A1/A16 断言「只开无限油不做整遍扫描（不卡）」，整遍 `getgc` 会掉帧，不能无条件常开。

### 四问
一、顶尖实践：把「用户想用飞行增强」和「用户只要无限油」分开；前者要绑活表，后者不能背上扫描成本。
二、入手：`src/features/plane.luau` 的 `want` 判定与 `飞行` 页特性表。
三、方法：新增开关 `pbind`（后台绑活表，默认关）。打开后只要存档 `airborne=true` 就把 `want` 置真，下一次存档即开始分帧找活表，1–2 次存档内绑好；关着仍是原来的「按住才找」。写入仍只由按住类开关触发，绑上不等于会写。
四、外部指标：状态行 `活表` 不再长期是 0；`扫描` 计数随空中时间增长一次。

### 验收
- 新增 A26：开 `pbind`、不按任何飞行钮，存档后 `活表 3`（其余 27 项 FAIL 与基线逐条一致）。
- build 356,562 B / `04f6026c`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 51；真机未验证。

## 2026-12-30（十三）：抬头的来源 —— 代码没写俯仰，重量和翼位在起作用

### 事实
- 真机日志（184 KB / 4 个存档）：`18.3` 秒时地面 `速 22.8 俯仰 -0.2`（平的），`22.4` 秒空中 `速 83.5 俯仰 +63.5 坡度 -157.4 油门 0`，`26.4` 秒 `速 60.4 俯仰 -76.6`。4 秒内从平到抬头 63° 再翻过去，油门全程接近 0。
- 同一次日志写入计数 `写 速0 气0 姿0 坡0 角0 移0 油924`：脚本没有写任何姿态字段，只写油。
- 只钉上机翼油箱：`钉[1] 油箱.wing:1.liquid`、`钉[2] 油箱.wing:1.oxidiser` 各 8 次，机身 5 个 section 油箱一处都没钉上，`未匹配 (wing:1=…, wing:2=…)` 反复出现。
- 设计数据：主翼 `position 0.5838`，重心在 payload `0.5` 附近；平尾 `0.8756`、升降舵 `travel 15`。

### 四问
一、顶尖实践：把「谁改了姿态」和「谁改了质量」分开看；质量分布变化同样能造成抬头，不能只看姿态写入计数。
二、入手：`src/features/plane.luau` 的 `claimTanks` 未匹配分支。
三、方法：补满模式下一旦出现「有油箱没认出来」，额外记一条「补满只钉上 N 颗钉, M 个油箱没认出来 -- 重量堆在已钉的油箱上, 重心会偏」。只加提示。
四、外部指标：日志出现该提示时，用户能立刻知道补满正在偏重心。

### 验收
- build 356,314 B / `8ff096f9`；compilecheck 三档；deadscan 0；flight 154/27（与基线逐条一致）；真机未验证。

## 2026-12-30（十二）：无限油——换机后钉不上就一直钉不上，已缩短重试；重复提示去重

### 事实
- 真机日志（2.2 MB / 9 分钟）里，`03:50:11` 到 `03:53:56` 整整 3 分 45 秒 `钉 0`，期间飞机在飞（速度 35–214）。补油那段时间等于关着。
- 原因：换机后候选被大量拒绝（每秒 `拒绝 20–46 个名称/登记相符但油量不符的候选`），重扫 GC 的窗口按 15 秒 → 30 秒退避，钉不上就一直钉不上。
- 日志体积构成（19,383 行）：游戏消息缩进行 11,746 行里约 2,500 行、飞行探针 4 行×300、`飞行增强` 292 行、`存档` 238 行；`拒绝` 提示 78 行、`释放` 提示 14 行。
- 试过「钉子对得上就跳过扫描」的快速通道：钉子里有按 key 认领、名字对不上的，测试里 `快/慢` 计数器一直是 `快 0 慢 4→7`，会误判，已撤掉，没有硬塞。

### 四问
一、顶尖实践：功能「开着但不工作」比没开更糟，要有可观测的「多久没钉上」指标；重复提示应按数值+时间去重而不是每条都写。
二、入手：`src/features/plane.luau` 的 `claimTanks` 重扫窗口与提示写入。
三、方法：`#fuel == 0 and hits == 0` 时把重扫窗口压到 2 秒（一颗钉都没钉上 = 补油等于关着）；`拒绝 N 个候选` 与 `释放 N 个旧钉子` 两条提示按「数值变化或 10 秒」去重。只改节奏，不改认领判据。
四、外部指标：真机日志里换机后 `钉` 能在几秒内恢复非 0；`拒绝/释放` 提示不再是每秒一行。

### 验收
- build 356,124 B / `6e2d485d`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout 通过；unittest 51；flight 154/27（与基线逐条一致，A24 断言改为「排了重扫」）；真机未验证。

## 2026-12-30（十一）：认到尾旋——失控是尾旋，不是脚本改姿态

### 事实
- 真机日志 2.2 MB / 19,383 行（`03:45:26` 起，补满全程，不损坏开）：9 分钟 6 段飞行，每段 13–25 秒就进入乱转。
- 乱转时角速 1.27 / 1.21 / 1.49 / 2.15 / 4.42 rad/s，对应速度只有 143 / 214 / 110 / 92 / 150 —— 低速大角速，是尾旋特征，不是高速发散。
- `钉 0`（脚本一滴油都没写）时同样尾旋：`03:50:11` 速 214 角速 1.21、`03:54:27` 速 48 角速 1.59、`03:54:37` 速 27 角速 1.42。
- 进尾旋前的姿态都是倒扣俯冲：`03:48:25` 坡度 -20.5° 俯仰 -60.0°；`03:54:06` 坡度 141.5° 俯仰 -49.1°。
- 本次写入计数 `写 速0 气0 姿0 坡0 角0 移0 油10165`，`活表=0`：脚本只写油，姿态/速度一个字节没写。
- 不损坏拦住 `holes×43 lose×6`，飞机不炸，所以它带着尾旋继续滚。

### 四问
一、顶尖实践：先给现象命名（尾旋 vs 发散 vs 结构失效），再谈修法；判据要能写进日志，而不是靠肉眼描述。
二、入手：`src/features/plane.luau` 存档行（已有 速/坡度/俯仰/角速）。
三、方法：新增 `inSpin`，当角速 > 1.2 且速度 < 260 时判定进入尾旋，记一条「!! 进尾旋: 速/角速/油门」；角速 < 0.5 记「!! 退出尾旋」；换机清零。只加记录。
四、外部指标：日志出现「!! 进尾旋」和「!! 退出尾旋」配对，且进尾旋时刻的速度/角速/油门可直接读。

### 验收
- build 355,561 B / `dd55f2e8`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout 通过；unittest 51；flight 154/27（与基线逐条一致）；真机未验证。

## 2026-12-30（十）：存档行加「本段峰值 速/角速」，并修正上一轮的错误结论

### 事实
- 真机日志（1.48 MB / 11,450 行，`03:08:44` 起，不损坏开、油补满）：`拦明细: holes×56 lose×6`，62 次拦截全部落在 `03:08:44`–`03:10:21`，之后没有再拦。
- 同一次飞行最高速 589、角速最大 0.97（只在开头），之后 0.1–0.5，持续约 4.5 分钟没有翻滚。
- 上一轮「关掉不损坏」的对照最高速只有 586，从未进入 700 以上；因此那次「不损坏导致翻滚」的结论不成立，撤回。
- 现有四段数据：1189→角速 3.87（滚）、771→1.55（滚）、589→≤0.5（不滚）、586→≤0.79（不滚）。翻滚只出现在 700 以上。

### 四问
一、顶尖实践：对照实验必须让两组进入同一工况，否则变量没被隔离；峰值指标应当随机采集，而不是事后人工统计。
二、「入手」：`src/features/plane.luau` 存档行输出与飞行段计时。
三、方法：新增 `peakS/peakW/peakClock`，按存档更新本段速度与角速峰值，`clock` 回退即视为换机清零；峰值直接追加在 `存档:` 行尾。只加记录。
四、外部指标：日志 `存档:` 行末尾出现「本段峰值 速=… 角速=…」，换机后归零。

### 验收
- build 355,147 B / `a3780131`；compilecheck 三档；deadscan 0；plane_log/unittest 51；flight 154/27（与基线逐条一致）。

## 2026-12-30（九）：拦截明细 + 飞行状态结束（查清打滚是不是「不损坏」造成）

### 事实
- 用户按上一条做对照：关掉「飞机不损坏」、油照补满，飞了 1.27 MB / 10,963 行（`03:00:57` 起，`oil=fill` 全程 171 次，`飞机不损坏: false`）。
- 该次日志：存档去重 57 个采样，角速最大 0.79 rad/s；三段飞行都是「高速后直接结束并重开」（`03:01:26` t=147.4 速 586 → `03:01:34` t=0.2 速 49，新飞机）。
- 对照上一份（不损坏开着）：角速最大 3.87 rad/s，且拦截计数在翻滚那一刻从 0 跳到 8、再到 116、135。
- 结论（推断，非直证）：打滚不是加油造成的，是「飞机不损坏」拦下伤害后飞机没被销毁、也没恢复到能飞的状态，留着残局继续翻。
- 缺口：`拦` 只有一个总数，看不出拦的是哪个函数；`飞机不损坏` 的 notes 打完就清空，日志里留不住。

### 四问
一、顶尖实践：拦截类保护必须能回答「拦了什么、拦了几次、拦完之后对象处于什么状态」，否则保护本身就是故障源。
二、入手：`src/features/plane.luau` 的 Damage 包装器 `gBlocked` 分支与 `guardLines`。
三、方法：新增 `gVerb/gVerbOrd` 记每个被拦函数名的次数，`guardLines` 固定输出「拦明细: a×n b×m」（不清空，最多 6 个）；新增 `gWasFlying` 在飞行状态转为未飞时记一条「飞行状态结束 (存档 airborne=…, 拦 N)」。只加记录，不改拦截行为。
四、外部指标：开着「飞机不损坏」飞一段，日志里能看到 `拦明细:` 行与「飞行状态结束」行。

### 验收
- build 354,630 B / `7beccb72`；compilecheck 三档；deadscan 0；unittest 51；flight 154/27（与基线逐条一致）；log/moc/plane_log/layout 通过；真机未验证。

## 2026-12-30（八）：关掉飞行开关也要记录飞行存档（对照日志的前提）

### 事实
- 用户按我上一条的要求关掉油飞了一段，交回的 311 KB / 2,126 行与 383 KB / 3,472 行两份日志里，关油那份一行「存档」都没有：坡度、俯仰、角速全缺，没法做对照。
- 根因：存档钩子只在 `setFlight(true)` 时挂（`plane.luau` 原 1135 行），全关时 `syncHook` 会摘钩；`存档` 行又在 `if flightOn()` 里，关油就不打。等于我让用户做的对照实验本身采集不到数据。
- 那份日志仍给出飞机设计：机身 5 段（第 1/2/4/5 段液体、第 3 段火箭，长度 5/4/20/4/0.1），两侧翼各只有 1% 的小油箱（rocket / mono）。

### 四问
一、顶尖实践：对照实验必须先保证采集链路在对照组也工作；探针要能区分「没执行到 / 执行了没生效 / 生效」。
二、入手：`src/features/plane.luau` 的 `setFlight` / `syncHook` 与状态行输出条件。
三、方法：新增隐藏开关 `pwatch`（记录飞行存档，默认开），`syncHook` 在「任意飞行开关开着 或 pwatch 开着」时保持钩子；状态行条件由 `flightOn()` 改为 `flightOn() or snap`。只改采集，不改任何写入与飞行逻辑。
四、外部指标：关掉油以后日志里仍有 `存档: clock=… 坡度=… 角速=…`；flight 用例 Z1 覆盖。

### 验收
- build 354,000 B / `d1412083`；compilecheck 三档；deadscan 0；unittest 51；flight 154/27（新增 Z1 通过，其余与基线逐条一致）；log/moc/plane_log/layout 通过；真机未验证。

## 2026-12-30（七）：恢复首版补油默认「补满」，撤销默认改不扣

### 事实
- 用户：第一版补油很有用，这轮被改成默认不扣就废了；并指出我没查 CHANGELOG。
- CHANGELOG 2026-12-29 已写明：首版 `328173a`/`c87b944` 的氧化剂是 `pin(..., "oxidiser", ..., oc, ...)` 灌满到容量，本会话曾误改成「接近满才补」，之后已恢复灌满。
- 我这轮又把默认档从补满改成不扣（`def="hold"` + 一次性迁移），等于把已经验证有用的「补满」从默认位上撤掉。

### 四问
一、顶尖实践：默认档必须跟已验证有效的首版一致；动默认值之前先查 CHANGELOG 的历史结论，不能凭当场推断。
二、入手：`src/features/plane.luau` 的 oil cycle `def`、两处 `F.oil or "..."` 回退，以及上一轮加的 `oilhold1` 迁移。
三、方法：`def` 与两处回退都回到 `"fill"`；删掉一次性迁移；保留本轮加的「挡」计数（纯诊断，不改写入）；`tools/tests/test_oil_default.py` 改为守住「默认=补满、不得出现 hold 回退、不得有迁移」；flight 增加 B1b。
四、外部指标：新装或旧存档启动后状态行是 `油=fill`；不扣仍可手动切；B1b 在默认被改回 hold 时立刻失败。

### 验收
- build 353,518 B / `b49b18cd`；unittest 51；flight 153/27（B1b 通过，其余与基线逐条一致）；compilecheck 三档；deadscan 0；真机未验证。

## 2026-12-30（六）：不扣油加「挡」计数，真机才能证伪

### 事实
- 用户问「确定不扣有用吗」。真机日志那次全程是 `oil=fill`（补满），不扣一次都没跑过，所以没有真机证据。
- 本地模拟有证据：V16 不扣停在 87.54 不回填容量；新加 V17 把 wing:1 写小 50，油保持 2399.02，挡下 9 次。
- 原来的状态行只有 `托/回填/不可写`，看不出「游戏想降油时到底被拦了几次」，不扣开没开成一个样。

### 四问
一、顶尖实践：一个功能要能被日志证伪。接管类功能必须能回答「到底拦下了几次」，否则等于没证据。
二、入手：`src/features/plane.luau` 的 `holdOn` 元表 `__newindex`。
三、方法：`val < cur` 时 `holdDenied += 1`，状态行加 `挡{N}`（放在 `托` 后面）；不改写入策略、不放宽任何判断。
四、外部指标：真机开不扣飞一段，状态行 `挡>0` 且 `存档 tanks.*` 不掉 = 不扣真的在拦；`挡=0` 而油在掉 = 钉错表，得先修认领。

### 验收
- flight 152/27（新增 V17 通过，其余与基线逐条一致）；unittest 52；compilecheck 三档；deadscan 0；真机未验证。

## 2026-12-30（五）：无限油默认档其实是「补满」，导致失控

### 事实
- 用户反馈：无限油有用，但会失控。日志 7 次配置全是 `"oil":"fill"`。
- 代码里 `def = "hold"` 只决定按钮初值；真正跑的模式来自 `F.oil or "fill"`（启动一处、状态行一处）。没有存档时按「补满」跑，所以对用户来说默认就是补满。
- 补满会把氧化剂也灌到容量：真机 130,986（燃油 49,804），质量骤增；日志里补满的段落坡度 -91°/-96°/125°，角速最高 15.34 rad/s。
- 上一轮我把这归成「用户手切」，是我看错了。

### 四问
一、顶尖实践：默认值只能有一处定义，而且默认必须是最安全的档；会让飞机失控的模式不该是默认。
二、入手：`src/features/plane.luau` 的 `F.oil or "fill"`（状态行 1915、启动 2029）。
三、方法：两处改 `"hold"`；加一次性迁移，把存档里的 `fill` 改成 `hold`（标记 `oilhold1`，只迁一次，想补满再点一下）；启动应用改为静默（`setOil(v, quiet)`），不弹提示；状态行照常显示当前档位。
四、外部指标：新装或旧存档启动后状态行是 `油=hold`；按一下能回补满；`tools/tests/test_oil_default.py` 在旧代码上失败、新代码通过。

### 验收
- unittest 52 OK（新增 4 条，旧代码注入后 2 条失败）；flight 151/27 与基线逐条一致；compilecheck 三档、deadscan 0、log/moc/plane_log/layout 通过；真机未验证。


## 2026-12-29（九）：触地/坠毁探针并入自动录制

### 事实
- 不损坏“触地还炸”：guard 明写不拦 crash/wreck/touch，需先知道触地走哪个调用。
### 四问
一、顶尖实践：先记录再拦截，别盲拦（盲拦会卡“已判坠毁无残骸”）。
二、入手：`features/plane.luau` 加 `ncAdd("crashprobe", …)` + `feature{kind="dump",key="crash"}`；`recorder` 列表加 "crash"。
三、方法：按方法名聚合记录次数+首参类型，放行不改行为；随录制自动落盘。
四、外部指标：log 34/0、flight 151/27、weap 29/8、moc 43、plane_log 10、unittest 47、三档编译、deadscan 0。
### 验收
- 日志含 `-- crash 探针`；真机未验证。

## 2026-12-29（八）：删除写报告按钮，探针并入自动录制

### 事实
- 用户拒绝点「写报告」，要求删按钮、探针进自动录制日志。
### 四问
一、顶尖实践：诊断数据应自动随录制落盘，不该依赖手动按钮。
二、入手：`features/recorder.luau`（删 btn、logTick 加 probe/weap）。
三、方法：删 `写报告` 按钮与 `dumpNow` 本地；`logTick` 默认遍历 DUMP["probe"]/["weap"] 写日志（按内容去重）。
四、外部指标：log 34/0、flight 151/27、weap 29/8、moc 43、plane_log 10、unittest 47、compilecheck 三档、deadscan 0。
### 验收
- 源码无写报告按钮；开「录制」后日志含 `-- probe 探针`/`-- weap 探针`。真机未验证。

## 2026-12-29（七）：飞行探针（真零件 vs 状态表）

### 事实
- 位移/高机动/翻滚都只改 GC 状态表(b.pos/b.vel/b.ang/b.pqr)，从不碰真飞机零件；历史多次改这条表都“看不出”。
### 四问
一、顶尖实践：黑盒反查先装探针取真相，不猜。
二、入手：`features/plane.luau` 新增 `feature{kind="dump",key="probe"}`。
三、方法：把 `planes` 里 mine 的 model 取一个 BasePart，读真实 `Position/AssemblyLinearVelocity/AssemblyAngularVelocity`，与 liveT 状态表镜像并排打进写报告。
四、外部指标：compilecheck 三档、deadscan 0、unittest 47、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10。
### 验收
- 写报告含 `probe dump`；真机跑一次即可判定“写表是否落到物理”。真机未验证。

## 2026-12-29（六）：RCS/氧化剂恢复无限（按首版历史）

### 事实
- 用户指出 RCS 无无限油。查 git 历史：首版 `328173a`/`c87b944` 为 `pin(o,"oxidiser",…, oc, …)`，即氧化剂灌满到容量；本会话早前改成“接近满才补、否则停在当前值”，RCS 为空时目标=0 永不补。
### 四问
一、顶尖实践：改机制前先查历史首版，别臆测。
二、入手：`features/plane.luau` 两处 oxidiser pin。
三、方法：恢复 `pin(...,"oxidiser",..., oc, ...)`（灌满到容量）；若灌满引起抬头/失速，用「不扣」模式保持开机那刻油量。
四、外部指标：flight 151/27（A25 由“不灌满”改为“灌满 200”）、weap/moc/log/plane_log 与基线一致。
### 验收
- compilecheck 三档、deadscan 0、unittest 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10。真机未验证。

## 2026-12-29（五）：写报告按钮消失的根因（回调报错关作用域销毁控件）

### 事实
- 全量读代码定位：`core/registry.luau` 的 `inFeatureScope` 在功能回调报错时执行 `scope:close()`；控件由 `runtime.trackInstance` 登记在同一 `featureScope`，`close` 会把它们 `Destroy`。`写报告` 是 `KIND.btn`，点击走 `inFeatureScope(e, e.fn)`，`e.fn` 调 `dumpNow`；`dumpNow`/`dumpLines` 中 `Http:JSONEncode(saved)` 等一旦抛出，就触发 `scope:close()` → 按钮消失。
### 四问
一、顶尖实践：按钮回调出错不能销毁按钮本身；诊断写入要自吞异常。
二、入手：`core/registry.luau` 错误分支；`startup/finalize.luau` 的 `dumpNow`。
三、方法：错误分支不再 `scope:close()`（保留控件，仅停用功能）；`dumpNow` 整体 `pcall` 包裹，出错只 toast。
四、外部指标：三档编译、deadscan、unittest、flight/weap/moc/log/plane_log 与基线一致。
### 验收
- compilecheck 三档、deadscan 0、unittest 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10。
- 未验证：真机点「写报告」按钮是否始终保留（机制上已不再销毁）。

## 2026-12-29（四）：自有武器窗口外掉数不再误判冷却条

### 事实
- `shapeStep` 旧逻辑：已钉住的表若在开火 0.4s 窗口外掉数 → `strikes+=1`，两次 → `bad=true`、`pinned=false`（当冷却条）。服务器回包晚于窗口时，自有武器（IRIS-T/20MM 等）会被误杀，掉数后再不拉回。
### 四问
一、顶尖实践：自有武器名的弹药表掉数就是弹药，不能等同于冷却条；冷却条名（RELOAD/无名）才该判 bad。
二、入手：`src/features/plane_weapons.luau` `shapeStep` 的 `elseif v < r.last and r.pinned` 分支。
三、方法：若 `r.own`（表名是自己挂的武器，`ownHit`）→ 保留钉住、记 `掉(own)`、循环末尾拉回；否则维持原冷却条判罚。
四、外部指标：各测试与基线一致（无回归）；真机需看导弹是否不再掉。
### 验收
- compilecheck 三档、deadscan 0、unittest 47 OK、weap 29/8、flight 151/27、moc 43、log 35、plane_log 10 与改前一致。
- 未验证：真机 IRIS-T 是否拉回（dump 里 `掉过0次` 的 24 属未钉副本，另一类，需结合 `nameSw`/设计 size 再判）。

## 2026-12-29（三）：无限油认领按「活表是否变化」消歧

### 问题边界与事实
- 观测：`Selfblox_log.txt`（26.12.20.3.179，992,322 B）全程 `油箱表 135 张 / 认46 / 钉≤2`，反复 `存档认领: 拒绝 24 个名称/登记相符但油量不符的候选`。
- 推断：`claimTanks` 的 `keyClaim` 在 GC 里同 key 有多张表（活的飞机油箱表 + 设计目录模板副本）时会判歧义放弃（`bestN>1 → nil`），导致钉不上去；这与第一份日志 `钉2` 一致，是既有问题。

### 四问
一、顶尖实践还会补什么：认领要能区分「活表」与「不动模板」，又不越过既有防串线约束。
二、从哪入手：`src/features/plane.luau` 的 `claimTanks`/`keyClaim`。
三、方法和工具：新增弱键表 `tankPrev` 记录每个候选上一轮 `liquid`；`keyClaim` 同分时优先「liquid 变过」的候选（活油箱会被烧/变化，模板不动），仍要求唯一才认；每次 `claimTanks` 末尾刷新 `tankPrev`。
四、外部指标：各 Lua 自测与改前基线一致（无回归）；首次运行 `tankPrev` 为空时行为不变（tie 仍按原逻辑）。

### 验收
- `tools/build.py` 三档编译、`deadscan` 0、`unittest` 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10，与改前一致。
- 未验证：真机下一份日志 `钉` 是否上升（需真机，模板/活表副本的真实变化率未知）。

## 2026-12-29（二）：移除配置 `.bak` 备份文件

### 问题边界与事实
- 观测：`src/core/config.luau` 用 `BACKUP_FILE="Selfblox.json.bak"`，`persistConfig` 先写备份再写主文件（第 153-155 行），启动时 `readConfig(BACKUP_FILE)` 兜底（第 28-38 行）。
- 用户决定：去掉该 `.bak`。这是需求方取舍，不是缺陷；去掉后若主文件写入中途失败，不再有备份回退。

### 四问
一、顶尖实践还会补什么：配置只需一个文件；若担心写坏，可保留「写失败保留上次文件」的报错，但不额外落一个 `.bak`。
二、从哪入手：`src/core/config.luau` 的 `BACKUP_FILE`、启动读取分支、`persistConfig`。
三、方法和工具：删 `BACKUP_FILE` 与备份读取分支、`persistConfig` 去掉备份写；删仅服务备份的 `diskSnapshot`；保留 `configReadOnly`（未来 schema 只读）与整套 `validConfig` 校验。
四、外部指标：构建/三档编译/死码扫描（确认 `diskSnapshot` 无残留）/单元测试/各 Lua 自测与改前一致；`grep -r "BACKUP_FILE\|Selfblox.json.bak" src` 为空。

### 验收
- 改动后 `grep -rn "BACKUP_FILE\|Selfblox.json\.bak" src/` 无输出。
- `tools/build.py`、`compilecheck.py`、`deadscan.py`、`unittest discover`、`run_moc/log/plane_log/weap/flight` 读数与改前基线一致。
- 未验证：真机写入失败时的回退行为（已按需求放弃备份，不再回退）。

## 2026-12-29：无限油状态失常（不扣语义）与本会话其余四项

状态：本会话早先的 pmaneuver / 氧化剂 / 撞地认毁 / 无限武器 / 质量显示 改动**先于四问落地**，违反「实施前先登记四问」，此处为补登记，不能追溯合规；`不扣` 语义这一项的四问在下文，作为后续同类改动的模板。

### 问题边界与事实

1. 观测（用户真机）：`Selfblox_log.txt` 版本 `26.12.20.3.179`，575,879 B；同一场只开无限油时 `写 速0 气0 姿0 坡0 角0 移0 油N`，脚本只写油；`质量` 出现 `inf`（速=0 的帧）与 `11318838/12579555`（飞行帧）。用户实测「脚本关=正常」，据此锁定状态失常来自无限油写入，非飞机设计。
2. 推断（代码 + changelog 历史）：`质量` 巨大是 `inspectPlane` 对每个零件累加 `AssemblyMass`（每条装配体同一数值）导致按件数翻倍（11318838/407≈27810、12579555/407≈30908），`inf` 是锚定装配体 `AssemblyMass=inf`；两者皆为显示口径问题，已在 `plane.luau` 按根件去重并单列 `锚组/∞组`。
3. 推断（代码 + `git show adffb63`）：`补满` 自 adffb63（2026-12-25）起会按 key 认领空/mono 油箱并贴满容量（凭空注入质量）；`不扣` 在元表接管装不上时回填到**容量**（`plane.luau:1171` 旧），等于退化成补满，故用户「不扣疑似没用」。
4. 不知道：`不扣` 关闭时飞机是否完全正常；真机油箱是否大量带元表导致接管失败。需下一份真机日志。

### 四问（不扣语义）

一、顶尖实践还会补什么：无限油不得改变机体质量/姿态；「不扣」必须真正「保持」而非退化为「补满」；诊断行要能直接区分不扣（保持 X）与补满（到容量）。

二、从哪份原始材料入手：用户 `Selfblox_log.txt`（`26.12.20.3.179`，575,879 B）的 `质量`/`钉[i]`/`形钉`/`高机动=待识别方向标志`/`发 downed crash` 行；`CHANGELOG.md` 历史条目；`git show adffb63`。

三、用什么方法和工具：逐行解析日志（Python）；`git` 历史定位 adffb63；官方 Luau 0.751（`~/luau_bin`）；修改 `src/features/plane.luau` 的 `fuelTick`/`setHold`；`tools/flight_test.lua` 加 `V16` 并在回退版本上对比失败集合。

四、用什么外部指标证明结果正确：`run_flight_test` 中 `V16` 通过（不扣 87.54 / 补满 216.79 / 容量 216.86）；回退「本次改动」后重编，与改动后的失败集合 diff 为空（仅 V11b 转通过），即无新增失败；`compilecheck` 三档、`deadscan` 0、`unittest discover` 47 OK。

### 验收与复验

- `python3 tools/build.py` → `selfblox.lua` bytes=343443 sha256=`9bbf2def…`（对象=工作树产物，采样 2026-12-29 +08:00）。
- `python3 tools/compilecheck.py` → 三档通过；`python3 tools/deadscan.py` → 问题 0；`python3 -m unittest discover -s tools/tests` → 47 OK。
- `python3 tools/run_flight_test.py`：改前 ok149/fail28 → 改后 ok151/fail27；复算 `… | grep -c '  ok '` 与 `'  FAIL '`。`run_weap_test` 29/8、`run_moc_test` 43、`run_log_test` 35、`run_plane_log_test` 10 与基线一致。
- 盲区：`tools/apiscan.py` 直接运行需 `ROBLOX_API_DUMP`，本轮未跑，由 `tools/tests/test_apiscan.py`（含于 47）覆盖；真机不扣是否消除状态失常，需下一份日志证明。


## 2026-12-20：Selfblox 菜单、飞机保护与日志去重

状态：本记录在本轮代码修改后补写，不能追溯替代修改前的四问记录流程；后续改动必须在实施前先登记四问。

### 问题边界与事实

1. 用户反馈其他页面存在多余空白。静态检查发现 `src/startup/finalize.luau` 在 `e.group` 从有值切换为 nil 时，没有清空 `curGroup`，后续未分组控件会继续挂在旧分组容器。该实现缺陷已确认；它是否解释所有真机留白仍需设备验收。
2. 用户要求顶栏整体可折叠、去掉加减标识、标题居中。原实现使用左对齐标题和独立的 `SB_Fold` 加减按钮；本轮改为整个标题栏可点击折叠，并居中标题。点击与拖动的事件冲突尚未真机验证。
3. 用户怀疑「飞机不损坏」会破坏 GUI。当前日志报告 Damage 包装钩子 44 个、拦截 3219 次、放行 3183 次、零件补丁 0。相同日志还记录 `PlaneFlightHud.GroupEditor`，并出现 `airborne=false` 的飞行存档。由此可确认：仅凭 `PlaneFlightHud` 存在不能判定正在飞行；旧逻辑在状态未知时仍可能安装钩子，且旧所有权函数把未知参数当成自机。这构成 GUI/建造流程误拦截风险，但不能据此声称 GUI 已经实际损坏。
4. 日志探针曾列出约 25700 个 GUI 物件；原自动去重键只用 PlaceId 与是否识别到滑块，界面树增删可能无法触发新快照。录制器还会重复写未变化的页面状态，并强制重复写飞机 dump。 日志中还重复出现「换机后重装钩子」，但旧安装函数在模块实例未变化时实际返回 already installed。

### 四问

**一、顶尖实践还会补什么？**

- Damage 拦截必须采用明确归属原则：只对已证明属于本机的损坏调用执行拦截；敌机、未知归属、参数扫描不完整均放行。
- 保护钩子必须绑定真实飞行状态，不能把常驻 HUD 当作飞行证明；离开飞行状态立即恢复原函数和属性补丁。
- 菜单交互应把折叠区域做成明确、足够大的点击目标，同时保留拖动；分组布局状态必须在有组/无组转换时重置。
- 日志按稳定结构签名去重，内容未变不重复写；结构变化必须能重新触发快照。不能用过度筛选丢失诊断证据。

**二、应从哪份原始材料入手？**

- 当前会话上传的 `Selfblox_log.txt`，重点是 Damage 钩子计数、`PlaneFlightHud.GroupEditor`、`airborne=false` 和 UI 全量清单。
- 当前 `main` 的 `src/features/plane.luau`、`src/features/movement.luau`、`src/features/recorder.luau`、`src/startup/finalize.luau`、`src/core.luau`。
- 原有验收入口：`tools/run_layout_test.py`、`tools/run_log_test.py`、`tools/run_flight_test.py`、`tools/compilecheck.py`、`tools/deadscan.py`。

**三、用什么方法和工具？**

- 对照原始日志与当前源码，分别识别观测事实、静态代码缺陷和仍未知的真机行为。
- 修改分组状态转换、标题栏输入处理、Damage hook 的归属判定与飞行门槛、日志页面/飞机 dump/UI 树签名。
- 保留现有完整 UI 清单供手动报告；自动录制使用结构签名避免重复刷屏。
- 通过现有 Luau/Python 项目测试、构建字节一致性检查和 Delta 真机飞行/建造场景验收，不用字符串匹配代替行为测试。

**四、用什么外部指标证明结果正确？**

- `python3 tools/run_layout_test.py`：顶栏折叠行为、标题居中、分组切换、控件宽度与顺序通过。
- `python3 tools/run_log_test.py`：页面状态不变不重复写、飞机 dump 同签名不重复写、签名变化会重新写。
- `python3 tools/run_flight_test.py`：飞行增强行为回归通过；另需增加可区分自机、敌机、未知归属的 Damage hook 行为测试。
- `python3 tools/compilecheck.py`：O0/O1/O2 编译全部通过；`python3 tools/deadscan.py`：无未处理扫描问题。
- Delta 真机：机库/建造界面开关启用时不安装 Damage hook、不破坏 GUI；飞行且存档明确 `airborne=true` 时才安装；自机不受损、敌机正常受损、坠毁流程正常；每个页面无异常留白；标题栏点击折叠与拖动互不冲突。

### 本轮实施与未完成项

本轮已修改菜单标题栏、分组容器转换、Damage 保护归属与飞行门槛、录制器页面/飞机 dump 去重、UI 清单结构签名，并同步 `selfblox.lua`。版本保持 `26.12.20.3.179`。构建内容按 manifest 重新拼接后与 bundle 完全一致；但本轮没有可运行的本地 Luau 工具链，未运行上述 Python/Luau 测试，也没有 Delta 真机结果。Damage hook 的真实行为仍未验收。


## 2026-12-20：武器录制证据利用与新会话日志清理

状态：本节在本次新增实现之前登记；当前仅完成视频与源码初步审查，后续实现和验收结果另记。

### 问题边界与已知事实

1. 用户补充本次视频也包含武器录制，要求利用能取得的全部信息，不得只围绕飞机保护做局部修改。视频为约 60.3 秒、约 96.96 fps、1584×720 的游戏录屏。画面可观察到飞机飞行、HUD 仪表、圆形方向/目标指示器及飞机周围紫色效果；仅凭画面不能把紫色效果判定为开火或弹药，也不能从缩略画面读取完整日志文字。必须将可读画面、日志原文、武器探针与源码对应，区分观测和推断。
2. 当前源码已有武器往来录制历史：CHANGELOG 记载 PlaneNet.Weapons 双向 FireServer / OnClientEvent、Rearm 调用与返回、批量日志、weap dump、武器相关 UI 读数优先保留，以及开火即补弹逻辑。但历史记录不能证明当前视频中的每种武器事件都被成功捕获；应检查当前 plane.luau / gun.luau / weapon_status.luau 实现及视频对应日志，查明发射、接收、弹药变化、目标/归属、补弹与失败路径的证据覆盖。
3. 当前 recorder.luau 对主日志达到切片阈值时会写 Selfblox_log_###.txt，并在新会话初始化时读取已有 Selfblox_log.txt；代码没有看到对历史切片的统一清理。用户明确要求新录日志时自动清理旧日志。清理边界应限定为 Selfblox 自己生成的会话日志文件，不能误删报告、配置、脚本或用户其他文件；清理应在新日志成功建立后执行，并保留本次会话切片。
4. 需要核对执行器提供的文件枚举/删除能力、文件名规则、切片顺序、写盘失败行为与已有测试。若执行器不支持安全枚举或删除，不得伪造能力或静默跳过。

### 四问

**一、顶尖实践还会补什么？**

- 建立一次录制会话的明确边界：会话启动标记、当前主日志、该会话产生的切片及报告相互可辨；旧会话清理只匹配精确命名白名单。
- 先成功写入新会话头并确认可读，再清理旧会话文件；清理失败要逐项报告，不能把失败伪装成成功，也不能删除当前会话文件。
- 武器诊断按事件链建模：玩家/飞机实例、武器标识、FireServer 发出、服务器事件返回、弹药/装载 UI 前后状态、Rearm 请求/结果、开火时刻与方向/目标指示读数；未知字段保留原始值，禁止从特效颜色推断武器类型。
- 通过同一时间轴关联视频与日志，分别标记已观测、由源码推断、未采集；对短时开火事件检查采样频率和事件钩子，不以周期快照替代事件记录。

**二、应从哪份原始材料入手？**

- 本轮上传的视频 Record_2026-12-20-12-05-51_080032403b0f3d7ce099ec68649d222a.mp4，逐段检查 HUD、圆形方向指示器、武器效果、弹药读数与结束状态。
- 当前会话可用的 Selfblox 日志原文（若挂载可读），以及 src/features/plane.luau、src/features/gun.luau、src/features/weapon_status.luau、src/features/recorder.luau、tools/log_test.lua、tools/run_log_test.py、tools/blindspots.json 和 CHANGELOG 中的武器录制历史。
- 当前 main 的文件命名/执行器适配层，确认 listfiles、delfile、isfile、readfile、writefile 的真实能力和失败语义。

**三、用什么方法和工具？**

- 用视频逐帧/分段抽样和可读区域放大定位事件；对可读取的日志按时间戳、事件类型、武器标识、弹药和状态做结构化分析。
- 源码审查武器钩子的安装条件、参数序列化、批量合并、事件丢失、开火补弹路径及 UI 读数采集；为真实边界增加行为测试，不用字符串匹配代替运行测试。
- 日志清理采用精确白名单、当前会话保护、写入成功后清理、删除失败可见和幂等策略；用模拟文件系统测试正常、写入失败、枚举失败、删除失败、切片保留和相似文件名不误删。
- 同步更新源码、测试、盲区和 CHANGELOG；如产物存在则按 manifest 重建并核对完全一致。

**四、用什么外部指标证明结果正确？**

- 武器事件链可由视频时间段与日志时间戳交叉定位；至少区分开火请求、服务端回传、弹药/UI 变化、Rearm 请求/结果；无法观测的环节明确列出，不得宣称完整捕获。
- 真实测试证明武器事件在短按/连续开火/不同武器类型/切换飞机/无目标/远近目标等情形下不会因批处理或去重丢失关键事件；保留原始计数与事件顺序。
- 日志清理测试证明新主日志成功建立后只删除旧会话的 Selfblox_log 精确匹配文件，当前主日志与新会话切片保留；不匹配文件不变；任一文件 API 失败时有明确状态且不报告成功。
- 运行项目现有日志、武器、编译、静态扫描测试；无可用工具链或执行器时明确列为未运行，并以 Delta 真机新开录制验证实际目录结果。

### 实施边界

本轮范围为：完整利用本轮视频与可读日志中已有的武器证据；检查并补齐当前武器录制的可观测缺口；实现新会话启动时清理旧 Selfblox 会话日志；补充可区分真实行为的测试和盲区记录。不得删除用户报告、配置、脚本或非 Selfblox 文件；不得把紫色特效直接解释为武器发射；不得把视频画面代替服务器事件证据。


### 实施结果与证据（2026-12-20）

- 视频已读取：约 60.3 秒、1584×720、约 96.96 fps。画面可见飞机飞行、HUD、圆形方向指示器和紫色效果；仅凭视频像素不能可靠区分紫色效果属于发动机尾焰、弹药还是其他视觉特效，未将其直接标记为开火。
- 同轮 Selfblox_log.txt 实际 wc -c 为 3,717,076 B、61,663 行。末段武器 dump 记录发出 122、接收 445；事件样例包含发 rockets、收 chaff/flares/seeker/hostileLaunch/trigger/rockets/kill。飞机存档记录 airborne=true，速度约 312.6，坡度 -90.0°、俯仰 3.9°、角速度 (0.474, 0.055, 0.307)。这些数据证明武器收发探针有采集，不证明视频与日志必然来自同一秒级会话。
- 原代码 wRec 遇到完全相同的事件时只增加聚合次数并更新末次时刻，提前 return，未将重复事件逐次写入 wPend；因此日志不能完整保留连续重复事件的时间顺序。现改为每次收发都入队，摘要仍聚合；Remote 首参显示名末段归一化后分类，非字符串首参记录 type/typeof；参数上限由 5 个载荷参数提高到 11 个并保留超出数量提示。状态行把原「开火」学习计数改为「学表」，另列事件开火计数。
- 当前日志中「武器使用时刻累计 0」与 122 条发出事件不一致，最可能的代码路径是开火分类过度依赖 type(v)==string；现加入枚举显示名末段归一化和明确 FIRE 表识别，但真实首参类型仍需下一份 Delta 日志验证。不能把这次修复报告为真机已证实。
- 活动方向标志采集现在在高机动或武器探针开启时都运行；未识别前仍不把相机中心当目标，也没有新增飞机姿态写入闭环。- 新会话启动先重置主日志并在可读回时核验，再枚举删除 Selfblox_log_数字.txt 与 PREVLOG 备份；重新开启录制重置会话状态和武器事件队列。listfiles/delfile 缺失、枚举失败或删除失败会在状态行提示。内存文件系统测试新增 C13/C14 及 B24 用例，但未执行；Delta 的真实文件 API 仍待真机验证。
- 本轮未生成 selfblox.lua bundle，也未升级 VERSION；容器无法访问 GitHub 网络，且没有 luau / luau-compile。不得将当前源文件提交描述为可直接加载的完整产物。


### 后续构建更正

- 在上述实施结果记录之后，已按 src/manifest.json 顺序重新拼装 11 个源文件并更新 selfblox.lua；生成内容 UTF-8 计数为 325,761 B，VERSION 唯一声明仍为 26.12.20.3.179。该计数由构建字符串的 UTF-8 编码长度计算，尚未用本地构建脚本的 wc -c 复核；最终交付前应以实际仓库产物的 wc -c 为准。
- 该 bundle 更新已提交，但 Luau 编译、项目测试和 Delta 真机验证仍未运行。


### 武器事件分类与行为测试补强

- 从本轮日志逐条统计，发出事件 122 条，分布为 rockets 75、rocketHits 26、bomb 10、blast 10、shieldOff 1；接收事件 445 条。落盘的武器往来行共 471 条，其中发出 122 条、接收 349 条，少掉的 96 条与旧 wRec 对重复事件提前 return、未逐条入队的行为一致。
- 开火时刻为 0 与 85 条明确发射动词（rockets + bomb）不相称。现在抽出 shotInfo，使用 FIRE 明确白名单分类；未知动词仍录制，但不计作开火。非字符串首参附带 type/typeof 诊断字段。
- 新增 tools/run_weapon_event_test.py 与 tools/weapon_event_test.lua：运行时提取并执行 plane.luau 中真实的 verbInfo、shotInfo、wLine、wRec 函数，验证字符串与枚举显示名、明确开火动词、非开火/未知动词、重复事件逐条入队和摘要聚合。
- 此测试尚未运行（无 Luau 工具链）；以上修改仍需 Delta 真机新录制确认，特别是武器 Remote 首参类型、开火计数与服务器回传对应关系。


### 测试运行器前置校验修正

- 发现 tools/luau_runner.py 原版本正则要求 VERSION 行在引号后立即结束，但实际 selfblox.lua 的唯一声明带行尾注释，会导致所有调用 verify_runtime_version 的测试在执行 Luau 前误报找不到版本。现允许可选行尾注释和空白；VERSION 文件与唯一声明的值仍需完全相同。
- 此修正未在本地 Python 环境运行验证；需要后续在完整仓库中运行 Python 单测和 Luau runner。


### 最终源文件与 bundle 同步状态

- 在武器事件 helper 与行为测试新增后，再次按 src/manifest.json 的 11 个源文件顺序重建 selfblox.lua；当前 bundle 与该次源文件拼接结果一致，VERSION 仍为 26.12.20.3.179。此前记录的 325,761 B 是更早一次拼接的 UTF-8 计数，不代表最终 bundle 大小；由于没有本地仓库文件，最终产物尚未执行 wc -c 复核。
- 最终 bundle 提交为 1cd2ed02e7b58753d9380de89a44a075fcc324b5；后续提交只改了测试运行器、测试资产和文档，没有再改 manifest 中的运行时源文件。


### 飞机设计与武器 UI/事件进一步交叉提取

- 自动设计快照（11:51:18）记录：主翼 wings[1] rootChord=7.5、span=15、sweep=-30°、taper=0.02、thickness=0.1、camber=0.02、incidence=-0.1；襟翼 flapTravel=60，副翼 travel=20。尾翼 wings[2] 为 tailplane，rootChord=10、span=10、sweep=60°，升降舵 travel=40；垂尾 wings[3] sweep=60°、方向舵 travel=15；鸭翼 wings[4] sweep=52°、dihedral=30°、rootChord=6.155、span=8.124、升降舵 travel=15。机身长 14.1、宽/高 5；发动机挂点为 Raptor，机体零件清单有 Engine_engine×2、Flame×6。
- 同一设计快照记录 fuselage.sections[2].missile=aim120、missiles=40；武器 UI 快照显示 B109 炸弹 Count 10 后变为 7，AIM-120 Count=26，S13 火箭 Count=80。AIM-120 设计数量 40 与 UI 26 不一致，可能是当前可用数/已消耗数/显示语义差异，现有数据不足以定论。
- 逐条 Remote 日志有 10 条发 bomb，序号 1–10，时间集中在 11:53:16–11:53:19；另有 75 条发 rockets，载荷含序号/挂点与坐标。接收侧包含 launch、seeker、hostileLaunch、chaff、flares、burst、burning、kill 等事件。B109 Count 10→7 与炸弹发射事件在时间上相邻，但后续未再读到 B109 Count，不能仅凭缺失 UI 行断言最终弹药归零。
- 视频画面中可见飞机两侧紫色尾迹/喷焰样效果；结合日志中两台 Raptor 发动机与 Flame 零件，视觉上更像发动机效果的候选解释，但不能排除其他特效。画面可见圆形活动方向标志；本轮未把相机中心作为方向目标。
- 视频文件名时间为 12:05:51，日志最后事件时刻为 11:54:02；二者不是可直接逐帧对齐的同一时间轴。后续需要同一轮录制同时开日志并拍视频，才能做逐秒对应。
- 机动设计分析结论仅限参数结构：该机采用前掠主翼、鸭翼、强后掠尾翼和较大控制面，具有高操纵响应的设计取向；但高机动性还取决于质量、推重比、失速/过载模型与控制律。当前日志给出存档速度 312.6、坡度 -90°、俯仰 3.9°、角速 (0.474,0.055,0.307)，不足以单独证明稳定盘旋或持续高过载能力。后续应将控制面参数与实测角速、载荷、速度衰减和方向标志误差关联。


## 2026-12-20：顶栏整体折叠无法操作的修复

### 问题边界与四问（实现前登记）

**已知事实**：当前 src/core.luau 在第 507–512 行将整个 SB_Title 建成 TextButton，并通过 title.Activated 切换 SB_Body.Visible；第 529–530 行又在同一标题按钮上挂 UIDragDetector。现有 tools/run_layout_test.py 只检查存在 Activated 字符串、状态保存和初始 Visible，不模拟真实触摸/鼠标输入，也不检查拖动与点击竞争。因此测试通过并不能证明真机能折叠。用户反馈实际不能折叠，功能区因此无法展开使用。README 第 51 行只规定面板展开/折叠后的车页操作，没有把当前标题按钮实现确认为验收依据。

**一、顶尖实践还会补什么？**

- 把标题栏交互定义成明确的手势状态机：按下、拖动、点击、松开、失焦；点击与拖动互斥，短按整条标题栏折叠/展开，超过移动阈值才移动面板。
- 触屏和鼠标均支持；只响应开始按下的同一输入，避免多指/其他鼠标输入误触；失焦、GUI 销毁时清理暂存输入状态。
- 折叠时隐藏完整功能主体（页签、页面、滚动区），只保留整条居中标题栏作为拖动/展开入口；展开时恢复主体，不增加加减号按钮。
- 测试需验证点击折叠、再次点击展开、拖动不折叠、点击不移动、初始 fold 配置、状态持久化和窗口尺寸变化。

**二、应从哪份原始材料入手？**

- 当前 main 的 src/core.luau 标题栏、UIDragDetector、SB_Body 创建和位置同步代码。
- tools/run_layout_test.py 与 selfblox.lua 构建入口，确认当前测试只做静态匹配而未覆盖输入事件。
- README.md 关于整面板、顶栏、拖动与折叠的现行说明；以用户本轮反馈作为真机故障证据，不以先前代码意图否定反馈。

**三、用什么方法和工具？**

- 先审查 Roblox UIDragDetector 与 GuiButton Activated 的事件竞争；将点击/拖动拆为一个输入状态机，保留一个唯一折叠状态和原有 fold 配置键。
- 扩展项目布局测试，验证真实状态机逻辑及边界，不仅检查源代码字符串；重建单文件 bundle 并检查与 manifest 拼接一致。
- 在可用时运行项目布局测试、编译检查、死代码扫描；Delta 安卓真机短按标题栏、拖动标题栏、连续折叠展开、多指与失焦复测。

**四、用什么外部指标证明结果正确？**

- 标题栏短按一次后 SB_Body.Visible 变为 false；再次短按变回 true；每次只切换一次。
- 标题栏拖动超过阈值只改变位置，不切换折叠状态；拖动结束位置保存；轻触位置变化小于阈值则折叠/展开且不产生明显位移。
- 折叠状态下页签与功能内容整体不可见，标题栏仍可触摸并重新展开；无加减号控件。
- Delta 安卓触屏真机完成短按/拖动验收；未真机运行时明确标注未验证，不将静态测试当真机结论。

### 实施边界

仅修复顶栏整条点击折叠与拖动互不冲突的问题；保留居中标题、现有 fold 配置键和面板位置保存。不得引入独立加减号按钮，不得隐藏标题栏，不改页签/功能控件布局，不扩大到无关模块。


### 实施结果（2026-12-20）

- 旧代码把折叠绑定在 title.Activated，同时在同一 TextButton 上挂 UIDragDetector；用户实机反馈无法折叠。当前实现不再依赖 Activated，整条标题栏通过同一输入对象的 InputBegan/InputEnded 判定短按，UIDragDetector.DragStart 标记真实拖动并取消本次折叠；失焦时清空按压状态。原有 fold 配置保存、居中标题、标题栏拖动和加减号移除状态均保留。
- 新增 tools/fold_gesture_test.lua 与 tools/run_fold_gesture_test.py，直接提取 core.luau 中 tap/newFoldGesture 真实 helper，覆盖触屏/鼠标短按、拖动抑制、错误输入释放隔离、失焦取消和下一次手势恢复。tools/run_layout_test.py 改为检查新的事件接线。
- 本次提交后需要重新构建 selfblox.lua；测试和真机验收结果尚未取得。目标真机验收：短按整条顶栏切换主体显示，拖动只移动不折叠，折叠后仍能点顶栏展开。


### Bundle 同步更正

- 已在顶栏运行时代码修改后，按 src/manifest.json 顺序重新拼接 11 个源文件并更新 selfblox.lua；VERSION 保持 26.12.20.3.179。随后仅更新 CHANGELOG 与盲区/需求记录，不再改 manifest 中的运行时源文件。
- Bundle 与 manifest 拼接结果已做文本一致性比较；本轮未在本地取得仓库工作树，未执行 wc -c、Python 项目测试、Luau 编译或 Delta 真机测试。不得把 bundle 一致性等同于可运行验收。


## 2026-12-20：页面留白、滚动条、飞机保护与顶栏拖动误触

### 问题边界与四问（实现前登记）

本轮同时处理四项：其他页切换后仍出现空白/无内容；滚动条应保留可见但不得为其额外预留内容宽度；飞机不损坏当前策略与初版行为差异并恢复有效保护；标题栏拖动不得被识别为短按折叠。不得用隐藏滚动条代替消除留位，不得把页面空白简单用占位文字掩盖。

**一、顶尖实践还会补什么？**

- 页面布局按实际可见控件测量内容高度，隐藏页不参与滚动范围；对空页/失败页区分没有注册控件和功能初始化失败，提供可定位诊断而不是静默空白。
- ScrollingFrame 保持正数 ScrollBarThickness 与可见 ScrollBarImageTransparency；VerticalScrollBarInset 设为 None，避免为滚动条额外缩窄内容区。- Damage 保护按明确所有权分级：明确敌机放行，自机拦截；未知归属恢复初版保守拦截策略，并用真实日志中大量放行计数作为回归判据。
- 标题栏手势使用起点到当前点的位移阈值判断拖动，不能依赖 UIDragDetector.DragStart 的时序；鼠标移动与触屏移动都应取消点击，只有同一按压完成且位移未越阈值才折叠。

**二、应从哪份原始材料入手？**

- 当前 main 的 src/core.luau、src/startup/finalize.luau、src/features/plane.luau、manifest、折叠行为测试及本轮 Selfblox 日志。
- Damage 初版对照提交 2c842f92e75db25600a0e54c92a6868fedb7378c 及其父提交；当前策略与日志中的拦截/放行计数逐项核对。
- 页面创建、切换、分组、AutomaticSize、ScrollingFrame 的实际属性与 feature 注册表；不以页面源码存在作为运行时显示证据。

**三、用什么方法和工具？**

- 修改前后对比页面容器和滚动区域尺寸语义；扩展手势 helper 的位移阈值行为测试，验证小幅抖动仍视为点击、大幅移动不折叠、输入隔离和失焦清理。
- Damage 所有权判定以明确敌机作为唯一放行证据；未知归属回到初版拦截。保留自机/敌机/未知三类测试。
- 保留滚动条本体，移除 inset 留位；对所有页面逐个核对注册控件数、构建失败数、可见内容高度与切换结果。
- 按 manifest 顺序重建 selfblox.lua，并运行项目布局/手势/飞机行为/编译/静态扫描测试；无 Luau 工具链时如实标未运行，不能以源码匹配代替。

**四、用什么外部指标证明结果正确？**

- 每个可用页切换后都有预期控件，页面内容高度与实际可见控件匹配；没有控件的页必须有明确诊断，不能呈现无解释空白。
- 滚动条可见、厚度大于 0；VerticalScrollBarInset 为 None；内容区不再因滚动条额外留出一条空带，且仍可滚动到末尾。
- Damage 行为测试：明确自机拦截、明确敌机放行、未知归属拦截；真机日志拦截计数不再长期为 0 且自机受损停止，敌机仍可受损。
- 手势行为测试：移动低于阈值短按切换；移动超过阈值只拖动不折叠；松开不同输入不结束原输入；失焦清理；Delta 触屏实测。
- 构建产物与 manifest 字节拼接完全一致；项目测试、编译、死代码扫描和 Delta 真机结果分别报告。


### 本轮实施状态与证据

- `src/core.luau`：新增按 10px 位移阈值识别拖动；触屏移动仅由同一触摸输入更新，鼠标移动由 MouseMovement 更新；触屏结束严格匹配原输入，避免第二根手指释放误结束；保留 UIDragDetector.DragStart 作为额外取消信号。滚动条仍为 4px 且可见，设置 VerticalScrollBarInset=None 取消内容区额外留位。
- `src/startup/finalize.luau`：切换页签后立即重置滚动位置，并在下一次 Heartbeat 后再次重置/刷新视口，处理 AutomaticCanvasSize 与 UIListLayout 在可见性切换后的延迟更新。该修改针对旧页滚动范围影响新页视口的风险；所有页面逐项真机显示仍未验证，不能宣称页面空白已彻底消失。
- `src/features/plane.luau`：未知归属/扫描不完整恢复为初版保守拦截；只有明确证据证明属于敌机才放行。对比当前旧策略（仅 owner==true 拦截）与初版策略（明确敌机放行，其余拦截），确认这是日志中拦截 0、放行 7964 的直接策略原因。该恢复尚未在 Delta 验证自机与敌机行为。
- `tools/fold_gesture_test.lua` 增加小于阈值抖动、触屏越阈值、鼠标越阈值、UIDragDetector 拖动、多指隔离用例；`tools/run_layout_test.py` 增加滚动条可见/无 inset 与位移阈值接线断言。当前容器无 luau/luau-compile，项目 Luau 测试、编译、deadscan 均未运行。
- `selfblox.lua` 已按 manifest 的 11 个源文件重新拼接；从 GitHub 重新读取后与拼接结果完全相同，VERSION 仍为 26.12.20.3.179。尚未执行 Actions 构建或 Delta 真机验收。


## 2026-12-20：第一版飞机保护、页面空白与旧日志清理复核

### 四问与验收标准（实现前）

**一、顶尖实践还会补什么？** 以已知有效的历史版本作行为基准，不把“拦截更多”当作保护更好；对 Damage 函数名分类、UI 安全名单、参数所有权分别设反例。页面诊断必须同时记录每页注册项、构建成功项、构建失败项、实际内容高度和当前页状态，区分无内容、构建失败与布局不可见。日志清理必须列出枚举到的候选文件、逐个删除结果和删除后复核结果，清理失败要写进日志，不只显示在临时 UI 文本。

**二、应从哪份原始材料入手？** 飞机保护以提交 `2c842f92e75db25600a0e54c92a6868fedb7378c` 的 `src/features/plane.luau` 为行为基准，并检查后续 `194f8d3857d6eec06ba7209226e7c79163996008` 多参数所有权扩展与当前 `HIT` 词表扩张；页面以当前 `src/startup/finalize.luau` 和完整 FEATURES 注册表为依据；日志以 `src/features/recorder.luau` 的 `cleanupOldLogs/initLog/archiveLog` 和用户最新日志为依据。

**三、用什么方法和工具？** 逐行比较历史保护实现，恢复第一版 `HIT` 词表及首参数所有权行为，保留明确 UI 安全名过滤；为 `tearOf`、`cut/crack/rip`、UI `report/card/callout` 和真实 `damage/lose` 调用建立行为反例。对页面增加运行时计数与高度诊断，避免猜测空白原因。日志清理覆盖本模块生成的主日志旧副本、切片和 prev 备份；每次删除后用 isfile 复核，并把结果落盘。按 manifest 重建 bundle，运行可用测试和静态检查。

**四、用什么外部指标证明正确？** 飞机保护：UI/查询/显示调用原样放行，明确自机损坏调用被拦，明确敌机损坏调用放行；日志中不得再出现对 UI `tearOf` 等非损坏接口的拦截。页面：每个页签的注册数、成功数、失败数、布局高度可观测；空白页须能由具体计数/错误定位，不能仅凭延迟刷新宣称修复。日志：启动新会话后候选旧文件数、删除成功数、删除失败数、残留数可核对；新主日志可读且旧切片不存在。项目测试、编译、Delta 实机分别报告。


### 本轮实施记录（2026-12-20）

- 飞机保护恢复到历史提交 `2c842f92e75db25600a0e54c92a6868fedb7378c` 中 `HIT/SAFE/mutates/which/mine` 的原始代码段，并恢复首参数调用方式。直接证据：历史首版 HIT 词表不含 `cut/crack/tear/rip`；当前此前版本加入这些词后，最新日志明确记录了 `tearOf(table)` 归属不明放行，证明 `tear` 已将 UI/结构辅助函数纳入损坏候选。此次恢复移除这四个扩张词，不再采用未知归属一律拦截的多参数策略。仍需真机确认自机损坏拦截、敌机损坏放行、UI 正常。
- 日志清理改为合并枚举 `listfiles("")` 与 `listfiles(".")`，覆盖 `Selfblox_log_NNN.txt`、重复后缀 `Selfblox_log_NNN(1).txt`、`Selfblox_log(1).txt` 和 prev 备份；每次删除后调用 `isfile` 验证，统计候选/删除确认/失败/残留，并把结果写入新主日志。扩展 `tools/log_test.lua` 对重复命名和删除失败的反例。Luau 测试因本环境无 luau/lua 执行器，未运行。
- 页面空白仍未宣称修复。`src/startup/finalize.luau` 的 pageInfos 新增每页注册数、成功数、失败数、可见控件数、UIListLayout 内容高度和 Frame 实际高度，供下一份日志准确区分“没有注册控件/构建失败/布局高度异常”。此前只刷新 CanvasPosition 并不能证明页面内容已显示；本轮先补可观测性，页面根因仍待新日志数据定位。
- `selfblox.lua` 在以上源文件和测试改动完成后需按 manifest 重新生成并复核；无本地 Luau 工具链，不得报告 Luau 自测、编译或 Delta 通过。

## 2026-12-20：README 规范指针改为动态 main 入口

### 四问（实施前）

**一、顶尖实践还会补什么？** 指针应指向规范仓库的 main 当前文件，避免固定提交 SHA 造成规范更新后 README 永久指向旧版本；链接文字和目标都应直观、稳定，不附生效 SHA。

**二、应从哪份原始材料入手？** 指定生效提交 `fda5eb617926f0ddf76a37fbd70d0e73de6d53f9` 的完整 `GLOBAL.md`、Selfblox/main 当前 `README.md`，并核对 Selfblox 当前分支头与 README 末行。

**三、用什么方法和工具？** 读取完整规范与 README，记录路径、提交 SHA、字节数和首中尾行；只替换 README 末尾规范指针为 `https://github.com/Sumicya/selfs/blob/main/GLOBAL.md`，随后重新读取文件核对末行和提交结果。提交说明使用「类型: 中文摘要」。

**四、用什么外部指标证明结果正确？** README 末行链接精确指向 selfs/main/GLOBAL.md，文本不包含固定 SHA；GitHub 远端重新读取结果与预期完全一致，Selfblox/main 头指向本次提交且提交说明符合格式。

### 实施结果

- README 末行规范指针更新为 `[Sumicya/selfs GLOBAL.md](https://github.com/Sumicya/selfs/blob/main/GLOBAL.md)`，不固定规范提交 SHA。
- 本次不改 VERSION；用户已划除版本号任务。
- 以 GitHub 远端读取结果作为复核依据；本轮不创建分支、不发 PR，直接更新 main。

## 2026-12-21：README 规范结构与切页空白根因

### 问题边界与四问（实现前登记）

本轮两项：一是 README 按 GLOBAL.md §8 调整，首行 `# Selfblox` 与 `## 是什么` 之间那句「单文件、单面板……」移进「## 是什么」，末行原样写 `规范：https://github.com/Sumicya/selfs/blob/main/GLOBAL.md`；二是修切页后页面空白或没有内容的根因（docs/requirements.md 第 194、217 行）。页面空白的静态根因：`src/startup/finalize.luau` 把每个页面 Frame 设为 `Size = UDim2.new(1, 0, 0, 0)` 加 `AutomaticSize = Enum.AutomaticSize.Y`，分组 Frame 也设 `AutomaticSize = Enum.AutomaticSize.Y`；`src/core.luau` 的菜单 ScrollingFrame 设 `AutomaticCanvasSize = Enum.AutomaticSize.Y` 且子页没有 UIListLayout。隐藏页在 `Visible = false` 下建完控件，切页只在下一次 Heartbeat 重设 `CanvasPosition`，页面高度与画布高度全靠引擎在可见性切换后重算，上一轮只补了诊断读数，没有消除这条依赖。第二处验证链路缺陷：`tools/luau_runner.py` 在提交 `176c5f7` 中被写成未闭合字符串并复制了四份 `run_luau_test`，`python3 -m py_compile` 报 `SyntaxError: unterminated string literal`，所有 `tools/run_*_test.py` 无法启动。

**一、顶尖实践还会补什么？**

- 页面与分组高度在构建时按实际排入的行高显式计算并写死到 `Frame.Size`；ScrollingFrame 关闭 `AutomaticCanvasSize`，`show()` 按当前页高度显式写 `CanvasSize`。不依赖隐藏容器上的 AutomaticSize 重算，也不靠下一帧补写。
- 布局验收直接跑真实 `installFinalize` 建页代码，断言每页高度等于其直接子控件高度之和，页面与分组不带 AutomaticSize，ScrollingFrame 不带 AutomaticCanvasSize。
- 检查工具能修就修并真跑：修好 `tools/luau_runner.py` 后，用本地编译的 Luau 0.751 运行三档编译与各测试 runner，替代「无工具链未运行」。

**二、应从哪份原始材料入手？**

- `Sumicya/selfs` 生效提交 `9f58b1cc643bd60db09539e1b4f18e3e59b681ca` 的 `GLOBAL.md`（19099 B，153 行）；当前 `README.md`；`docs/requirements.md` 第 194、217 行；`src/startup/finalize.luau`、`src/core.luau`；`tools/run_layout_test.py`、`tools/luau_runner.py`；`git show 176c5f7 -- tools/luau_runner.py`。

**三、用什么方法和工具？**

- 建页循环里给每张行记账：`hero` 同级的 `newRow(container, h)` 累加 `h or ROW` 到容器与所属页面；失败提示 `text(page, ...)` 再记 `ROW`；分组与页面结束时写 `Size = UDim2.new(1, 0, 0, 高度)`；`show()` 写 `scroll.CanvasSize = UDim2.new(0, 0, 0, heights[selected] or 0)`；删除依赖 AutomaticCanvasSize 的下一帧重设。
- 修复 `tools/luau_runner.py` 为单份 `verify_runtime_version` 与 `run_luau_test`，版本正则允许行尾注释；更新 `tools/run_layout_test.py` 的桩与断言到新契约。
- 从 GitHub `luau-lang/luau` 0.751 源码本地编译 `luau` 与 `luau-compile`，运行 `tools/compilecheck.py`（-O0/-O1/-O2）、各 `tools/run_*_test.py`、`python3 -m unittest discover -s tools/tests -v` 与 `python3 tools/build.py --check`。

**四、用什么外部指标证明结果正确？**

- 六个页面 Frame 的 `Size.Y.Offset` 等于其直接子控件（行、分组）高度之和；页面和分组 Frame 不带 AutomaticSize；ScrollingFrame 不带 AutomaticCanvasSize；`show()` 写入的 CanvasSize 等于目标页高度。
- `python3 tools/build.py --check` 输出 `BUILD_OK`；`tools/compilecheck.py` 三档编译通过；各 `run_*_test.py` 输出成功标记；`python3 -m unittest discover -s tools/tests -v` 全部通过。
- Delta 真机逐页切换验收：本轮未做，标「未验证」。

### 实施结果（2026-12-21）

- 根因与改动：页面与分组 Frame 去掉 `AutomaticSize = Enum.AutomaticSize.Y`，菜单 ScrollingFrame 去掉 `AutomaticCanvasSize = Enum.AutomaticSize.Y`；建页时用 `measure` 把每行高度累加到当前分组与页面，`closeGroup`/`closePage` 写死高度到 `Frame.Size` 并记入 `pageHeights`；`show()` 按 `pageHeights` 写页面 `Size` 与 `scroll.CanvasSize`，去掉依赖下一帧重设滚动位置的 `task.spawn` 片段。改前 `src/startup/finalize.luau` 225 行、`src/core.luau` 824 行、`selfblox.lua` 328,388 B；改后 242 行、824 行、`selfblox.lua` 329,001 B（`wc -c`）。
- 验证：本地编译 luau 0.751 得到 `luau` 与 `luau-compile`；`python3 tools/build.py --check` 输出 `BUILD_OK sha256=a91afc96613931b1d16660e5c9c97b66b2a7e651167875077fa94d7000498b99 bytes=329001 sources=11`；`tools/compilecheck.py` 的 -O0/-O1/-O2 三档均 `ok`；`tools/run_layout_test.py` 输出 `layout: rows/order/width OK`；`tools/run_moc_test.py` 输出 `MOC_OK`；`tools/deadscan.py` 输出 `问题 0`；`python3 -m unittest discover -s tools/tests` 47 项中 2 项失败（`test_apiscan` 的循环变量/具名函数遮蔽用例），在 `50f5183` 同样的 2 项也失败。其余 Luau runner（steer / weap / weapon_event / flight / log / fold_gesture）在改前改后均失败，本轮未改它们。
- 未验证：Delta 真机逐页切换与滚动显示；本环境无设备。


## 2026-12-21：core 源码结构重构（七文件拆分）

状态：四问在实施前登记；实施后补充实际结果，验证范围以实际运行的命令为准。

### 问题边界与事实

1. `src/core.luau` 为 824 行单文件，同时承载服务、配置、作用域与属性补丁、namecall HookManager、UI 控件、功能注册表与上下文组装，定位和审阅不便。
2. 所有源文件由 `tools/build.py` 按 `src/manifest.json` 顺序字节拼接为单个 chunk。顶层 `local` 数量限制按整个 chunk 计算，因此直接拆文件不会改变变量作用域，也不会改变 bundle 字节；真正改变语义需要函数级重构与更强的执行验证。
3. `tools/run_fold_gesture_test.py` 直接读取 `src/core.luau` 并提取 `tap` 到 `hum` 之间的手势 helper；`tools/blindspots.json` 有三条 `path` 指向 `src/core.luau`，`deadscan.py` 会校验路径存在。

### 四问

**一、顶尖实践还会补什么？**

- 按职责拆分，一个文件只负责一个关注点，清单顺序即依赖顺序，文件内不再嵌套无关章节。
- 拆分保持字节一致，用构建校验证明运行时零变化；测试和盲区清单同步指向新路径，不留死引用。

**二、应从哪份原始材料入手？**

- `src/core.luau` 的六个现有分节注释；`src/manifest.json`、`tools/build.py`、`tools/run_fold_gesture_test.py`、`tools/blindspots.json`、`docs/architecture-refactor.md`。

**三、用什么方法和工具？**

- 按现有分节边界切分为七个文件，逐个核对与旧文件拼接后逐字节相等；
- 更新 manifest、手势测试提取路径、盲区路径与架构文档；
- 运行 `tools/build.py --check`、`tools/compilecheck.py`、`tools/deadscan.py`、Python 单元测试与可用 Luau 测试，与重构前基线对比。

**四、用什么外部指标证明结果正确？**

- 七个 core 文件按清单顺序拼接与旧 `src/core.luau` 字节相同；`BUILD_OK` 的 sha256 与重构前相同（`a91afc96…`，329001 B）。
- `compilecheck.py` 三档编译通过；`deadscan.py` 问题 0；未使用工具链的旧失败与基线一致，不新增失败。

### 实施结果

- 已删除 `src/core.luau`，新增 `src/core/base.luau`、`config.luau`、`runtime.luau`、`hooks.luau`、`ui.luau`、`registry.luau`、`context.luau`，manifest 顺序与旧分节一致。
- `tools/run_fold_gesture_test.py` 与 `tools/fold_gesture_test.lua` 注释改指 `src/core/runtime.luau`；盲区三条路径分别改指 `registry.luau`、`hooks.luau`、`ui.luau`。
- `docs/architecture-refactor.md` 更新 core 文件职责清单。
- 追加拆分武器子系统：`src/features/plane_weapons.luau` 定义 `installPlaneWeapons(P)`，`P` 显式传入武器段用到的 18 个外层依赖（F/W/Http/RS/clock/delay/feature/fmt/logFns/me/ncAdd/ncDel/on/ownTbl/planes/say/spawn/toast）；函数返回 `weapStatus`，由 `plane.luau` 在飞机页注册完成后赋值，注册顺序不变。武器段函数体原样保留，仅去掉 17 个不再使用的飞机页解包别名。飞行增强、燃油与 Damage 保护仍留在 `plane.luau`。
- 工具同步：`tools/run_weap_test.py`、`tools/weapon_event_test.py` 改读 `plane_weapons.luau` 并把结构断言改为检查飞机页调用与 manifest 顺序。
- 最终产物 `selfblox.lua` 329362 B，sha256 `6f576314…`；`compilecheck.py` 三档通过，`deadscan.py` 问题 0；`run_moc_test.py`、`run_layout_test.py` 通过，其余 Luau 测试输出与重构前基线一致（旧失败未修）。

## 2026-12-22：日志界面清单去重与 README 规范结构

状态：四问在改代码前登记；实施与验证结果在本节末尾补写，以实际命令输出为准。

### 问题边界与事实

1. 本轮上传 `Selfblox_log.txt.gz.zip` 实为 gzip（首字节 `1f 8b`），解压后 `Selfblox_log.txt` 13,475,629 B、269,279 行，版本 `26.12.20.3.179`；状态行 01:20:39–01:21:13（34 秒），设计参数段续到 01:54:00，全文 269,279 行。
2. 其中 `-- ui dump` 段 15 份，合计 12,996,652 B，占全文 96.45%。每份是约 1.77 万行、约 0.8 MB 的全量界面清单。
3. 相邻两份清单的结构差异只有几条到一百多条（击杀条 `KillFeed/Line`、`Line/Word`、`Flow/Word`、`Output/Content` 等增删），但旧实现每轮重写全量清单。原因是 `uiSig` 把整份清单拼成约 0.4 MB 字符串（17,714 个结构键共 385,988 B），任何瞬时 UI 增删都会让签名变化；`DUMP.ui` 只在签名变化时整份输出。
4. 全文非 UI 部分共 478,977 B，说明问题集中在界面清单，不是状态行或武器往来。
5. README 当前 116 行，含模块表、参数表、必要限制等设计说明，不符合规范 §8 的固定结构、30 行上限和「功能表、参数表、设计说明不进 README」。

### 四问

**一、顶尖实践还会补什么？**

- 自动日志记「结构变化」而不是整棵 UI 树：保留首次摘要与逐轮增删，全量清单继续由「写报告」按需输出，证据不丢、体积可控。
- 结构签名要便宜且稳定：只对排序后的「父/名:类」与重复次数做两个 31 位多项式哈希，避免每秒拼 1 MB 字符串。
- 变化行数设上限并明写截断数量，不能静默丢证据。
- README 只留定位与安装/卸载入口，详细模块与参数移到 `docs/usage.md`，保持用户可查。

**二、应从哪份原始材料入手？**

- 本轮上传的 `Selfblox_log.txt`（13,475,629 B）第 9、17788、36203 等 15 处 `-- ui dump` 段。
- `src/features/movement.luau` 的 `uiProbe`、`uiTxt`、`DUMP.ui`；`src/features/recorder.luau` 的 `logTick` 去重分支。
- `README.md` 与规范 §8；现有 `docs/architecture-refactor.md`、`tools/moc_test.lua`。

**三、用什么方法和工具？**

- `uiProbe` 扫描后按结构键计数并计算 62 位哈希；`DUMP.ui(true)` 与上次已输出计数比较，只写新增/删除键，最多 120 行，超出写「还有 N 项未列」；`DUMP.ui(false)` 保持全量。
- 在 `tools/moc_test.lua` 的假游戏里增加可选 PlayerGui 树，覆盖首次摘要、结构不变返回空、增项、减项、写报告全量五条行为。
- 用 `tools/build.py` 重建 `selfblox.lua`，跑 `tools/compilecheck.py`、`tools/run_moc_test.py`、`tools/deadscan.py`、Python 单元测试，并与改前基线对比。
- 用同一份日志的 15 份清单按新算法复算输出行数与字节数，作为体积对照；不把复算当 Delta 真机结果。

**四、用什么外部指标证明结果正确？**

- `tools/build.py --check` 输出 `BUILD_OK`；`tools/compilecheck.py` 三档通过；`tools/run_moc_test.py` 输出 `MOC_OK` 且新增 U1–U6 全过；`tools/deadscan.py` 问题 0。
- 复算 15 份清单：新算法输出约 71 行、约 3.3 KB，旧实现 12,996,652 B；同一 34 秒日志的 UI 段体积下降到千分之一量级。
- README 行数 ≤30、只有 `# Selfblox` 与四个固定二级标题、末行是规范地址。
- Delta 真机 34 秒日志体积与新去重行为：本轮无设备，标「未验证」。

### 实施结果（2026-12-22）

- `src/features/movement.luau`：`uiProbe` 扫描后按结构键计数并算 62 位哈希，不再拼整份清单字符串；`DUMP.ui(true)` 输出「摘要 + 相对上次的增删」，上限 120 行，超出明写剩余项数；`DUMP.ui(false)` 保留全量。文件 373 → 423 行。
- `tools/moc_test.lua`：假游戏增加可选 PlayerGui 树与 `game.PlaceId`，新增 U1–U6；`tools/run_moc_test.py` 输出 `MOC_OK`（41 ok, 0 FAIL）。
- README：116 → 29 行，固定四个二级标题；原模块表、覆盖参数、必要限制移到 `docs/usage.md`。
- 验证输出：`BUILD_OK sha256=c2048de7c4e9e12400f89b363b3c9cbce497c6b3b041d917e09ae2c609665f2b bytes=331407 sources=18`；`compilecheck` 的 `-O0/-O1/-O2` 均 `ok`；`run_layout_test.py` 输出 `layout: rows/order/width OK`；`deadscan.py` 输出 `问题 0`；Python unittest 47 项中 2 项旧失败与改前一致。
- 体积复算：用同一份日志的 15 份清单按新算法（结构键计数差、每轮上限 120 行）复算，输出 71 行、约 3,277 B；旧 UI 段 12,996,652 B。非 UI 部分 478,977 B 不变，同一份日志预计从 13,475,629 B 降到约 0.48 MB。该数字是离线复算，不是真机新日志。
- 未验证：Delta 真机日志体积、瞬时 UI 变化下的增删准确性、README 在手机上的渲染。


## 2026-12-25：自动日志第二轮去重（方向标志、界面读数、武器往来与状态行清单）

状态：四问在本轮改代码前登记；实施与验证结果在本节末尾按实际命令补写。

### 问题边界与观测事实

1. 本轮上传 `Selfblox_log.zip`，解包后 `Selfblox_log.txt` 为 5,390,354 B、40,752 行，版本 `26.12.20.3.179`，首末时间为 `05:43:06`–`05:48:19`（313 秒，236 个轮次标记）。复核命令：`python3 -c "import zipfile;zipfile.ZipFile('Selfblox_log.zip').extractall('/tmp/sblog')"` 后 `wc -lc /tmp/sblog/Selfblox_log.txt`。
2. 按行分类统计（分类脚本见本节末尾复算命令）：`[AIM]` 候选 18,450 行、3,000,022 B，占全文 55.7%；`[GAME]` 界面读数 4,050 行、381,788 B，占 7.1%；武器 dump 里的逐条 `往来` 4,644 行、480,111 B 与逐条 `开火#` 1,261 行、199,670 B，合计 679,781 B，占 12.6%；`-- ui dump` 段已按 2026-12-22 的结构去重，合计 121,831 B，占 2.3%。
3. `[AIM]` 每轮固定 82 行（225 轮次有输出），但相邻两轮 82 项里只有 111 项位置发生过变化；即同一批候选被整份重写。`[GAME]` 每轮 150 行（27 次输出），26 次相邻比较共 1,632 行内容变化，其余 2,418 行重复。
4. `moc` 状态行仍有 6 次把最多 16KB 的界面全清单内嵌在状态行里（`moc` 块共 241,255 B，最大单块 17,057 B）。清单里的游戏物件名含换行与控制字节，落盘后把状态行拆成多行，破坏按行解析。
5. 武器 dump 的逐条 `往来` 与 `开火#` 已经由 `wFlush` 以 `── 武器往来 ──` 事件流逐条写入日志；dump 只是最近 30 条往来、最近 40 次开火的重复副本。

### 四问

**一、顶尖实践还会补什么？**

- 自动日志记录「相对上次变化」，不重复整份不变结构；全量清单仍由「写报告」和 `DUMP[k](false)` 提供，证据不丢。
- 变化行必须有上限并明写剩余项数，不静默截断。
- 状态行只放摘要，不内嵌可离线重新生成的清单；物件名必须转义控制字符，保证一行一个物件、日志可按行解析。
- 武器逐条事件只在事件流出现一次；dump 保留汇总、钉子与形状表，够复算即可。

**二、应从哪份原始材料入手？**

- 本轮 `Selfblox_log.zip` 解包出的 `Selfblox_log.txt`（5,390,354 B），重点为 225 段 `[AIM]`、27 段 `[GAME]`、154 段 `-- weap dump` 与 6 个内嵌清单的 `moc` 块。
- `src/features/plane.luau` 的 `uiSummary`、`uiAimSummary`、`planeLines`；`src/features/movement.luau` 的 `uiProbe`、`uiTxt`、`DUMP.ui`；`src/features/plane_weapons.luau` 的 weap dump；`src/features/recorder.luau` 的 `forLog` 签名去重。
- 生效规范：`Sumicya/selfs` main 提交 `3ce75cb9ed20899662384d3d999b77cc3b36340b` 的 `GLOBAL.md`，19,517 B，本轮全文读取。

**三、用什么方法和工具？**

- `planeLines` 对界面读数与方向标志候选维护上次输出表，按「路径:类」为键，只输出新增、内容变化与删除行，单块上限分别为 60 行与 40 行；`[AIM-CAM]` 每轮仍输出（相机姿态是逐帧证据）。
- `uiTxt` 去掉内嵌 `uiInv`，只留件数、结构签名与「全量用写报告」；界面清单与方向标志路径在拼接日志前把控制字符转成 `\xNN`。
- weap dump 的自动日志分支不输出逐条 `往来`/`开火#`，改由既有事件流承担；写报告分支保持全量。
- 用同一份日志离线复算新算法的输出行数与字节数；用 Luau 0.751 运行项目测试与三档编译。

**四、用什么外部指标证明结果正确？**

- `tools/build.py --check` 输出 `BUILD_OK`；`tools/compilecheck.py` 三档通过；`tools/deadscan.py` 问题 0；`tools/run_moc_test.py` 输出 `MOC_OK`，新增用例覆盖状态行不再内嵌清单、控制字符转义、结构 diff 上限；新飞机日志测试覆盖首次全量、结构不变为空、增/改/删与写报告全量。
- 离线复算：`[AIM]` 段从 3,000,022 B 降到约 127 KB；`[GAME]` 段从 381,788 B 降到约 98 KB；武器 dump 去掉逐条副本 679,781 B；状态行内嵌清单约 98 KB 消失。同一份日志预计从 5,390,354 B 降到约 1.46 MB。该数字是离线复算，不是 Delta 新日志。
- Delta 真机复验：下一份日志的 `[AIM]`/`[GAME]` 段只列变化、物件名不含裸控制字符、武器逐条仍能在事件流找到。本轮无设备，标「未验证」。

### 实施边界

只改自动日志的记录粒度与状态行内容：不改变方向标志候选的采集范围、不改变界面读数的采样频率与 150 行截断规则、不改变武器事件队列与事件流格式、不改变 `DUMP[k](false)` 和「写报告」的全量输出。不新增运行时依赖、不新增工作流、不升级版本号。

### 实施结果（2026-12-25）

- `src/features/plane.luau`（1,924 行）：新增 `logFmt`：键取「路径:类」（去掉 ` @x,y` 起的坐标），首次给全量，之后只给 `+` 新增 / `~` 变化 / `-` 删除；`[AIM]`/`[GAME]` 单块上限 40/60 行，超出写「还有 N 项变化未列」。`lastUI`、`lastAim` 保存上次输出表；`uiSummary` 与 `uiAimSummary` 的路径、读数值先做控制字符转义；`[AIM-CAM]` 仍每轮输出。
- `src/features/movement.luau`（423 → 414 行）：`uiTxt` 不再内嵌 `uiInv`，只给件数、结构签名和「全量清单用写报告」；删除 16KB 截断与 `uiSent` 去重；物件名里的换行/控制字节转成 `\xNN`。
- `src/features/plane_weapons.luau`（1,359 行）：`dump` 接收 `forLog`；自动日志分支省略逐条 `往来` 与 `开火#`（已有「武器往来」事件流承担），保留汇总、钩子、钉子、形状表，并写一行「见事件流」提示；写报告分支保持全量。
- 测试：`tools/moc_test.lua` 新增 U7（状态行不含全量清单）与 U8（控制字符转义）；`tools/weap_test.lua` 的内容断言改用 `dump(false)`，并新增 E0b（自动日志无逐条开火、写报告仍有）；新增 `tools/run_plane_log_test.py` 与 `tools/plane_log_test.lua`，覆盖首次全量、不变为空、增/改/删、单块上限与转义。

验证输出（本机 Luau 0.751）：

- `python3 tools/build.py --check` → `BUILD_OK sha256=d018fbe0d5c2d9525561b4c7b9f80044d92b26a6c763312e3ab5b544e807a796 bytes=333217 sources=18`。
- `python3 tools/compilecheck.py` → `-O0/-O1/-O2` 均 `ok`；`python3 tools/deadscan.py` → `问题 0`；`python3 tools/run_layout_test.py` → `layout: rows/order/width OK`。
- `python3 tools/run_moc_test.py` → `moc self-test: 43 ok, 0 FAIL` / `MOC_OK`；`python3 tools/run_plane_log_test.py` → `plane log self-test: 10 ok, 0 FAIL` / `PLANE_LOG_OK`。
- 基线对比（干净 worktree `fcbc4d6` 跑同一批脚本）：`run_log_test` 同一条 `武器诊断: []` 失败；`run_flight_test` 仍报 `Malformed string`（生成文件行号 1979 → 1990，随源码行偏移）；`run_steer_test` 仍报 `GothamBold` nil；`run_fold_gesture_test` 仍 `3 ok, 9 FAIL`；`run_weapon_event_test` 仍在生成文件第 78 行调用 nil（测试里裸写 `wRec`）；`run_weap_test` 仍为 B5/B7/B9/B10/B12/B14/B16/E0 共 8 项失败。改后失败集合与基线相同，新增 E0b 通过，无新增回归。

离线复算（`Selfblox_log.zip` 解包后的同一份 5,390,354 B 日志）：

| 段 | 旧字节 | 新字节 | 说明 |
| --- | ---: | ---: | --- |
| `[AIM]` 18,450 行 | 3,000,022 | 127,010 | 225 轮，按 40 行上限差分（含 2 字节缩进） |
| `[GAME]` 4,050 行 | 381,788 | 97,994 | 27 轮，按 60 行上限差分（含 2 字节缩进） |
| 武器逐条 `往来`+`开火#` | 679,781 | 0 | 改由事件流承担；补 151 行提示约 13,288 B |
| `moc` 内嵌界面清单 | 98,718 | 0 | 6 条状态行不再内嵌；改为结构签名 + 写报告提示（约数百字节） |

按上述四段估算，同一份日志从 5,390,354 B 降到约 1.47 MB（差分头与「还有 N 项」提示另计，未逐字累加）。这是离线复算，不是 Delta 新日志。

复算命令（解包 + 按同一差分规则计数）：

```bash
python3 - <<'PY'
import re, zipfile
zipfile.ZipFile('Selfblox_log.zip').extractall('/tmp/sblog')
raw = open('/tmp/sblog/Selfblox_log.txt', 'rb').read().decode('utf-8', 'surrogateescape')
L = raw.split('\n')
def strip(s): return s.lstrip(' \t')
def key(s):
    m = re.match(r'^(.*?) @-?\d', strip(s))
    return m.group(1) if m else strip(s)
def diff(prev, items, cap):
    cur, add, gone = {}, [], []
    for s in items:
        s = strip(s); k = key(s); cur[k] = s
        if k not in prev: add.append('+ ' + s)
        elif prev[k] != s: add.append('~ ' + s)
    gone = sorted('- ' + k for k in prev if k not in cur)
    out, hidden = [], 0
    for x in add + gone:
        if len(out) < cap: out.append(x)
        else: hidden += 1
    if hidden: out.append('…还有 %d 项变化未列 (上限 %d 行, 全量用「写报告」)' % (hidden, cap))
    return out, cur
for name, pref, cap in [('AIM', ('[AIM]', '[AIM-CAM]'), 40), ('GAME', ('[GAME]',), 60)]:
    groups, cur, old, new = [], [], 0, 0
    for ln in L:
        if strip(ln).startswith(pref): cur.append(ln)
        elif cur: groups.append(cur); cur = []
    if cur: groups.append(cur)
    prev = {}
    for g in groups:
        old += sum(len(x.encode('utf-8', 'surrogateescape')) + 1 for x in g)
        d, prev = diff(prev, g, cap)
        new += sum(2 + len(x.encode('utf-8', 'surrogateescape')) + 1 for x in d)
    print(name, len(groups), old, new)
weap = sum(len(ln.encode('utf-8', 'surrogateescape')) + 1 for ln in L
           if ln.lstrip().startswith(('往来 ', '开火#')))
print('weap', weap)
inv = 0
i = 0
while i < len(L):
    if L[i].startswith('moc '):
        j = i + 1
        while j < len(L) and not (L[j].startswith('moc ') or re.match(r'^\[\d\d:', L[j])
                                  or re.match(r'^(gun|sibs|drift|log|plane) ', L[j])
                                  or L[j].startswith('-- ') or L[j].startswith('配置 ')):
            j += 1
        p = L[i].find('全清单:')
        if p >= 0:
            inv += len(L[i][p:].encode('utf-8', 'surrogateescape'))
            inv += sum(len(x.encode('utf-8', 'surrogateescape')) + 1 for x in L[i + 1:j])
        i = j
    else: i += 1
print('moc_inventory', inv)
PY
```

未验证：Delta 真机下一份日志的段体积、瞬时变化下的差分准确性、物件名转义在真机 UI 上的可读性。

## 2026-12-25：飞机功能第三轮（无限油写入、保护可见性、武器证据）

状态：四问在改代码前登记；实施与验证结果在本节末尾按实际命令补写。

### 问题边界与观测事实

1. 同一份 `Selfblox_log.zip`（5,390,354 B、313 秒）中 `plane` 状态为 `oil=fill`、`飞机不损坏=true`、三个武器开关全关、`武器探针=false`。`-- 飞行增强` 行记录 `油154199`、`油箱表 241张 认1368 托0 回填0 不可写0 写失败0`；313 秒内约 493 次油量写入/秒（4 个油箱 × liquid/oxidiser 两个字段 × 约 60 帧），说明补满模式在逐帧写回满值。
2. 同一日志 `-- 飞机不损坏` 行有两种状态：未飞行时 `钩子 0 拦 16 放 149418 零件 0 弹药模型 38`，飞行时 `钩子 44 拦 16/17 放 149418→161445 零件 54`。第一次飞行 `零件 54`，第二次飞行 `零件 0`；`放` 计数持续增长说明钩子在飞行中确实放行/拦截 Damage 调用。状态行没有写“当前是否在飞行”，读者无法从单行判断保护是否生效。
3. 武器开关全关、探针关闭：`-- 武器` 行为 `设计=已认 表4 写0 扫388 补0 学表0 事件开火0 钉0 拉回0 形0 ... 往来0发0收`。这份日志不能证明无限武器有效或无效；只能证明设计表已认、没有开火事件。
4. 既有设计证据（2026-12-22 节第 132–133 条）：本机发出的 Design JSON 只有 `radials` 挂点（kind/size/uid/symmetry），没有弹药数；机身 `fuselage.sections` 只有 `missile/missiles` 等挂载字段；AIM-120 设计数量 40 与界面 Count 26 不一致，现有数据不足以证明服务器按设计数校验。改动存档设计不能替代运行时补弹/回填。

### 四问

**一、顶尖实践还会补什么？**

- 无限油不应每帧写满值：油量在容量附近时留一个小死区，低于死区才回填；既保持“看起来满”，又把逐帧写入降下来。死区必须有上限，不能让油量掉到可见的少一截。
- 不损坏的输出要能回答“现在到底有没有在保护”：状态行同时给当前飞行条件、钩子数、当前已关查询的零件数，以及已记录的最后一次安装/卸载原因。
- 无限武器只记录能判定的结果：设计是否已认、钉住几张弹药表、拉回几次、界面 Count、补弹返回；没有开火事件就不宣称有效。
- 不改存档里的飞机设计：设计是服务器/建造流程的输入，持久改动会串到下一局、影响敌我识别；仍然只在运行时恢复自机设计掩码与弹药。

**二、应从哪份原始材料入手？**

- 本轮 `Selfblox_log.zip` 的 `-- 飞行增强`、`-- 飞机不损坏`、`-- 武器` 段。
- `src/features/plane.luau` 的 `fuelTick`、`fuelWrite`、`installGuard`、`guardLines`；`src/features/plane_weapons.luau` 的 `status`、`pinStores`、`rearmNow`。
- `tools/flight_test.lua` 的 A/J 油量断言与 T 保护断言。

**三、用什么方法和工具？**

- `fuelTick` 增加死区：`band = max(0.05, 目标容量 × 0.005)`；只有 `当前 < 目标 - band` 才写；死区内的差值计入 `fuelNear`，状态行显示 `油{写入}/省{死区跳过}`。不扣油接管路径保持原样，回填路径同样用死区。
- `guardLines` 增加 `状态=飞行/未飞` 与 `已关`（当前已是 CanQuery=false 的零件数）；离开飞行时清零 `gStoreN/gOff`，不再显示上一次飞行的旧计数。
- 修改 `tools/flight_test.lua`：油量断言改为“容量 - 死区 - 最后一帧燃烧”范围内；A15 改为验证死区（连续两帧不写、跨过死区后恢复写）；J1b 改为验证有写入且 wing:2 在死区内。保护测试仍断言现有前缀与 `零件 N 弹药模型 M`，新增状态字段不破坏。
- 用 `tools/build.py` 重建、`compilecheck`、`run_flight_test.py`、`run_layout_test.py`、`deadscan.py` 与 Python unittest 验证；不改存档设计。

**四、用什么外部指标证明结果正确？**

- `tools/build.py --check` 输出 `BUILD_OK`；`compilecheck` 三档通过；`run_flight_test.py` 全部旧断言与新增死区断言通过；`run_layout_test.py` 通过；`deadscan` 问题 0。
- 同一份日志离线估算：死区 0.5% 下，大油箱（容量 2399 / 216）从每帧写改为约每 6 秒 / 每 0.5 秒写一次，小油箱（10 / 14.29）仍约每 1–2 帧写一次；油量最多低于容量 0.5% + 0.05。该数字是模型估算，不是 Delta 新日志。
- 下一份真机日志应出现 `状态=飞行`、`钩子 > 0`、`零件 > 0`（或解释为游戏已自关查询），且 `油` 写入计数明显低于 493/秒；武器证据需要打开三个开关与探针并实际开火。无设备，标「未验证」。

### 实施边界

只改油量回填节奏与保护状态输出、同步测试；不改存档里的飞机设计，不改油箱认领/容量规则，不改 Damage 钩子的所有权判定，不改武器开关默认值、事件流格式或服务器补弹策略；不新增运行时依赖、不新增工作流、不升级版本号。


### 实施结果（2026-12-25）

- `src/features/plane.luau`：`fuelTick` 增加 `band = min(目标 × 0.5, max(0.05, 目标 × 0.005))`，只有当前值 `< 目标 - band` 才写；死区内计数 `fuelNear`，状态行由 `油{wrF}` 改为 `油{wrF} 省{fuelNear}`。不扣油接管路径不写，接管失败的回填也走同一死区。`guardLines` 增加 `已关 {gOff}` 与 `状态=飞行/未飞`；离开飞行时清零 `gStoreN/gOff`，不再把上一次飞行的零件数带到地面。
- `tools/flight_test.lua`：新增 `fuelBand` / `inFuelBand` 辅助；A9–A12、J1b 改为死区范围内断言；A15 改为「连续一帧不写、两帧后恢复写」；修正测试自身两处与基线不一致的旧期望：P1 的 `optional` 是测试后写入的普通字段，应保持 `"temporary"`；A1/A16 的夹具实际是 13 颗钉（4 个飞行油箱 + 目录默认油箱的部分字段），不是 15。
- 验证：`tools/build.py --check` → `BUILD_OK sha256=92e6bcd62d7f675cd5868fafed408871c1d55d545988046956a5f3c85343807c bytes=333874 sources=18`；`compilecheck` 三档通过；`deadscan` 问题 0；`layout` OK；`moc` 43 ok；`plane_log` 10 ok；`python3 -m unittest discover -s tools/tests` 47 项中仍只有 2 项旧 `test_apiscan` 失败。
- `tools/run_flight_test.py` 在 A–D 段 44 项全过（P1/A1/A16 旧期望修正后也不再有 FAIL）。同一夹具 58 帧内油量写入由基线 `720` 降到 `110`；A15 为 `12 → 12 → 16`，证明死区内不逐帧写、跨过死区后恢复。测试在 E 段仍停在与干净 `HEAD` 相同的 `planeLines` nil 调用（基线同样停在这里），因此 T 段保护断言本轮未执行；保护状态字段仅通过编译与静态检查，未用飞行测试覆盖。
- 离线估算：按测试夹具 720 → 110（约 6.5 倍）外推，本轮日志的 154,199 次油写大约会降到 2.4 万次量级；这是夹具比例外推，不是 Delta 新日志。油量最多低于容量 `0.5% + 0.05`。
- 未验证：Delta 真机下油表读数是否可见下降、`状态=飞行` 是否与游戏实际飞行一致、第二次飞行 `零件 0` 是游戏已自关查询还是补丁未覆盖、无限武器开关打开后的 `钉/拉回/界面` 证据。

## 2026-12-25：日志写入模式（追加 / 覆盖）

### 证据与问题边界

- 新 `Selfblox_log.zip` 只有一份 `Selfblox_log.txt`：3,631,780 B、40,338 行，头部只有一条 `---- Selfblox 26.12.20.3.179 2026-12-25 07:26:54 ----`，末尾 `07:36:19`，共 413 轮；`旧日志清理: 候选 0 / 删除确认 0 / 失败 0 / 残留 0`。
- 当前 `recorder.luau` 的 `initLog()` 每次都 `writeLog(header, true)`，即新会话覆盖主日志，然后清理旧的 `Selfblox_log_数字.txt` / `Selfblox_log.prev.txt`；运行中的 `logTick()` 才用 `appendfile` 续写。用户没有选择写入模式的控件。
- 该日志约 3.6 MB / 9 分 24 秒；若多次测试都要保留，覆盖会丢掉上一轮。日志仍受 `25MB切片` 控制，追加模式需要保留旧切片，不能在新会话一开始就清理。

### 四问

**一、哪些用户可见行为变了？**

- 「志」页新增循环钮「日志写入」：`覆盖` / `追加`，默认 `覆盖`。
- `覆盖`：保持当前行为，新会话重置 `Selfblox_log.txt`，清理本模块命名空间里的旧切片 / 失败备份。
- `追加`：新会话不重置主日志，在旧文件末尾追加新的会话头；保留旧切片 / 备份，不执行旧日志清理；`25MB切片` 仍按总文件大小工作。
- 切换该钮会让下一轮录制按新模式重新开始；`写报告` 仍是覆盖 `selfblox_dump.txt`（报告是一次快照，不跟随此钮，避免解析器读到多份报告拼接）。
- 不改变日志内容格式、切片命名、报告格式、录制间隔、录明细、武器诊断或任何飞机/武器行为。

**二、改哪些文件？**

- `src/features/recorder.luau`：`initLog()` 根据 `F.logwrite` 选择 reset/append；追加模式保留旧文件并跳过 `cleanupOldLogs()`；新增 `logwrite` 循环钮与 `set` 重启会话。
- `selfblox.lua`：由 `tools/build.py` 重新生成。
- `tools/log_test.lua`：新增控件存在性、默认值、追加保留旧主日志/旧切片、覆盖仍清理的回归。
- `docs/usage.md`、`CHANGELOG.md`、`tools/blindspots.json`、本文件：说明默认值、行为边界与未验证项。

**三、怎么验证？**

- `tools/run_log_test.py`：现有覆盖路径 C1–C14 不变；新增追加模式测试必须看到旧 `Selfblox_log.txt` 前缀保留、旧切片仍在、状态行含「追加」；切回覆盖后旧内容消失、旧切片被清理。
- `tools/build.py --check`、`tools/compilecheck.py`、`tools/deadscan.py`、`tools/run_layout_test.py`、`tools/run_moc_test.py`、Python unittest。
- 真机需要看「志」页钮是否可点、追加后文件是否真的保留上一轮、`25MB切片` 在追加模式下是否仍能切卷；本地假文件系统不能证明 Delta 的 `appendfile` 行为。

**四、不改变什么？**

- 不改报告写入（`dumpNow` 仍 `writefile` 覆盖）；不改日志事件流、切片上限、旧日志命名、清理白名单；不新增运行时依赖、不新增工作流、不升级版本号。
- 默认仍是覆盖，旧用户的启动行为不变。

### 实施边界

只改主日志的会话写入模式与对应控件、测试和文档；`appendfile` 缺失时退回「读旧内容 + writefile」的现有降级路径；不触碰 `selfblox_dump.txt` 的报告写入。

### 实施结果（2026-12-25）

- `src/features/recorder.luau`：新增 `appendMode()`；「日志写入」控件保持现有 1/3 格循环钮样式，文字为「写入 覆盖 / 写入 追加」，不新增整行/方括号样式；`log_status` 保持原格式。`initLog()` 在 `F.logwrite == "append"` 时把 `written` 初始化为当前主日志字节数，追加会话头与「追加模式: 保留旧日志」，不调用 `cleanupOldLogs()`；覆盖模式保持原重置、读回核验与清理。新增「日志写入」循环钮 `logwrite`（`overwrite` / `append`，默认 `overwrite`，`save = "logwrite"`）；切换时重置 `inited/count/written/sliceIdx`，下一轮按新模式重开会话。
- 追加模式仍走原有 `writeLog(txt, false)`：有 `appendfile` 就追加；没有则 `readLog() .. txt` 后 `writefile`。`25MB切片` 的 `written` 按总文件大小计，旧切片/`Selfblox_log.prev.txt` 不删除。`写报告` 仍由 `runtimeHooks.dumpNow` 覆盖 `selfblox_dump.txt`，不跟随此钮。
- 测试：`tools/log_test.lua` 新增 A2、D1、D2；修正旧 C4 的日期期望与「武器诊断」→「武器探针」的旧标签（`tools/run_log_test.py` 同步）。`python3 tools/run_log_test.py --luau /tmp/luau-bin/luau` → `35 ok, 0 FAIL` / `LOG_OK`。
- 构建与检查：`python3 tools/build.py --check` → `BUILD_OK sha256=6423c53b6c6cab3d175e2932e52045a3cd40f39d4367bca0113a60cca4467791 bytes=334748 sources=18`；`compilecheck` `-O0/-O1/-O2` 三档通过；`deadscan` 1 个 Luau 文件、问题 0；`layout` OK；`moc` 43 ok；`plane_log` 10 ok；Python unittest 47 项仍只有 2 项旧 `test_apiscan` 失败。
- 新日志证据：`Selfblox_log.txt` 3,631,780 B、40,338 行、413 轮、单条会话头，当前覆盖行为确实只留一轮；该日志来自旧 bundle（无 `省` / `状态` 字段），不能用来验证本轮追加模式或上一轮死区。追加模式在 Delta 真机的 `appendfile` 保留行为、切片总大小与旧文件清理边界仍未验证。

## 2026-12-25：纠正「看不到按钮」与样式回退

### 观测事实

- 用户执行的入口是 `https://raw.githubusercontent.com/Sumicya/Selfblox/main/selfblox.lua`。本轮读取该 URL：333,217 B，sha256 `d018fbe0d5c2d9525561b4c7b9f80044d92b26a6c763312e3ab5b544e807a796`，内容没有 `logwrite`；对应远端 `main` 仍为 `3db524cc2b6d644d11677b7a47102d7a67f264a8`。
- 本地最终构建为 334,748 B，sha256 `6423c53b6c6cab3d175e2932e52045a3cd40f39d4367bca0113a60cca4467791`，包含 `logwrite`。因此「执行很多次看不到」首先是远端未推送，而不是面板控件回调失败。
- 上一轮把控件改成整行、方括号文字并加状态行，用户要求样式退回；本轮恢复为标准 1/3 格循环钮，文字只用 `写入 覆盖` / `写入 追加`，状态行恢复原格式。
- 规范读证：`Sumicya/selfs` main `3ce75cb9ed20899662384d3d999b77cc3b36340b` 的 `GLOBAL.md`，19,517 B，已读全文。

### 四问

**一、顶尖实践还会补什么？**

- 交付判据必须包含「用户入口实际拿到的字节」与「界面可操作性」，不能只验证本地源码和清单。远端 raw 的哈希与本地产物不一致时，功能视为未交付。

**二、应从哪份原始材料入手？**

- 用户给出的 raw URL、`git ls-remote` 的 main SHA、本地 `selfblox.lua` 的 `wc -c`/`sha256sum`、`src/features/recorder.luau` 的 `logwrite` 注册、`tools/log_test.lua` 与 `tools/run_layout_test.py`。

**三、用什么方法和工具？**

- 用 `curl` 读 raw 文件并对比哈希；用 `git push origin main` 非强制推送本地提交；用 `git ls-remote` 和再次 `curl` 复验远端字节；用 `run_log_test`、`run_layout_test`、`build --check`、`compilecheck`、`deadscan` 验证本地产物。

**四、用什么外部指标证明结果正确？**

- 推送后 raw `main/selfblox.lua` 的字节数与 sha256 等于本地最终构建；raw 文本包含 `logwrite` 和 `写入 覆盖`；`git ls-remote` 的 main SHA 等于本地 HEAD；日志测试 35 ok，布局测试断言 `logwrite:cycle` 为标准 1/3 行。

### 实施边界

- 只回退样式和推送交付，不改变追加/覆盖的实际写入语义、默认覆盖、报告始终覆盖、日志内容格式、切片上限或清理规则；不新增依赖、工作流、版本号或部署。

## 2026-12-25：优化无限油认领与不损坏开销

### 观测事实

- 本轮 `Selfblox_log.txt`：2,554,726 B、22,906 行、3 个会话头（第 1、2,888、22,610 行）；第 2、3 个会话头后是「追加模式: 保留旧日志」，配置为 `logwrite=append`。
- 第三会话 09:21:38 的 `飞行增强` 行：`活表=0张 (候选 0 / 钉 0 / 扫描 0 / 未果 0 / ... 油8055 省121720 / 油箱表 188张 认1051 / 托0 回填0 不可写0 写失败0)`；同一时刻 `airborne=true`，`tanks.wing:1={48580.55,127766.85}`，但钉数是 0。相邻备注连续出现「拒绝 27/28/31 个名称/登记相符但油量不符的候选」。
- 这说明存档里的油量与当前油箱表可能出现大于 0.005 的漂移；旧逻辑只按存档数值严格相等认领，漂移时会把仍属于当前飞机的满油油箱判为不匹配，释放钉子，补满随之停止。日志中的 0 钉不是显示问题，而是实际停止补油的状态。
- `飞机不损坏` 行为：`钩子 44 拦 13 放 175861 零件 342 弹药模型 0 已关 713 状态=飞行`。钩子在跑，但每 0.5 秒对自机零件做一次 `GetDescendants`/`CanQuery` 扫描；Damage 的归属判定每个损伤调用都会对 `planes` 逐个做 `IsDescendantOf`。这两处是可持续降低的固定开销。

### 四问

**一、顶尖实践还会补什么？**

- 油量认领要把「存档值漂移」当成正常现象处理，同时不能放宽到把敌机同名油箱一起补满。用已有钉子做连续性证明，比单纯放宽数值容差安全。
- 不损坏要缓存扫描期内的实例归属，减少每个损伤调用的重复 `IsDescendantOf`；进入飞行存档时立即让保护 tick 提前运行，而不是最多等 0.5 秒。

**二、应从哪份原始材料入手？**

- 本轮 `Selfblox_log.txt` 的 `飞行增强`、`飞机不损坏`、`油箱候选`、`存档认领` 行；`src/features/plane.luau` 的 `pin`、`claimTanks`、`fuelTick`、`installGuard`、`which`；`tools/flight_test.lua` 的 A/V/T 用例。

**三、用什么方法和工具？**

- 在 `claimTanks` 中保存当前钉子的前一份目标容量：只有同一个存档油箱名、同一容量、当前和存档液量都落在满油死区内，且候选唯一时，才接受漂移的旧钉子。
- `fuelTick` 在没有钉子时直接返回，不扣模式关闭时跳过接管/元表检查；死区计算抽成一个函数。
- `which` 复用现有 `gSeenK` 缓存实例归属（不新增局部变量，避免顶到 Luau 200 局部上限），并在 `scanVer` 变化时清空；进入 `airborne=true` 的存档时把保护 tick 的节流时间清零。
- 用 `tools/run_flight_test.py` 增加漂移认领回归；运行 build/compile/deadscan/layout/moc/plane_log，并与改前基线对比。

**四、用什么外部指标证明结果正确？**

- 新增回归：已有 13 颗钉子、存档油箱液量比当前低一个死区内的量时，仍保留 13 颗钉子并继续写油；不是满油或没有旧钉子的情况不宽松接受。
- `flight` 测试中 A–D 与新增 A17/A18 用例通过（E 段与干净基线一样停在 `planeLines` 的 nil 调用，T 段未执行）；`moc` 43、`plane_log` 10、`layout` OK、`deadscan` 0、compile 三档通过。
- 新日志中同一架飞机 `airborne=true` 时 `钉` 不应因存档漂移归零；`飞机不损坏` 的 `钩子/拦/放/零件/状态` 仍可见。

### 实施边界

- 只优化当前飞机的满油漂移认领、无钉子快路径和不损坏归属缓存/唤醒；不改变油箱容量、存档数值精度、敌机隔离、Damage 放行规则、坠毁流程、CanQuery 语义、武器逻辑、日志格式、版本号、依赖和工作流。

## 2026-12-25：RCS/mono 油箱与满油绿色

### 观测事实

- 新 `Selfblox_log.zip`：3,442,663 B、33,437 行，4 个「追加模式: 保留旧日志」会话头；`logwrite=append` 正常。
- 第一段飞行存档 `tanks.wing:3={1=210.89,2=0}`，同时 `tanks.wing:1={1=48432.58,2=127377.69}`；第 3 段变成 `tanks.wing:4={1=0,2=0}`。两架的设计都把 `wings[*].tank.fuel` 标成 `mono`，但 `钉` 行只有 `wing:1` / `section:4`，没有 `wing:3` / `wing:4`。
- `活表=0张`、`写 姿0 角0`、`位移速率 0`，说明当前飞行增强没有在写姿态；HUD 同时显示 `RCS off`，并出现 `RIPPED OFF` / `Wreck` / `kill ... how=crash`。
- 最新一段 `airborne=true` 的存档里，坡度从 -78° 摆到 111°、-118°、166°、114°，角速度 y 轴到 -28 rad/s，随后自机变成残骸。这是高空 RCS/气动控制失能的形态，不是 `fuelTick` 的油量写入。

### 四问

**一、顶尖实践还会补什么？**

- 非满和空油箱不能只靠精确油量匹配；在 key/登记关系唯一时可按名字认领，否则 RCS/mono 推进剂永远不补。
- “补满”不能停在 0.5% 死区，必须贴近容量，才能让游戏 HUD 的满油/绿色状态成立。
- 日志要能直接验证：下一份日志的 `钉` 行应出现 `wing:3`/`wing:4`，且 `RCS off` 必须由玩家开启后才谈控制。

**二、应从哪份原始材料入手？**

- 新 `Selfblox_log.txt` 的 `tanks.wing:3`、`tanks.wing:4`、`钉[...]`、`存档`、`RCS off`、`RIPPED OFF`、`Wreck`、`kill ... crash`；设计 JSON 的 `wings[*].tank.fuel=mono`、`radials[*].kind=rcs`、`parts.fin=false`、`parts.tailplane=false`。

**三、用什么方法和工具？**

- `claimTanks` 增加 `keyClaim`：只按 key/登记关系，要求候选唯一、容量大于 0、存档量不超过容量、当前量不超过存档量 + 2% 容量；登记优先于纯 key，重复候选不猜。
- `fuelTick` 的 fill 分支用 `fullEps = max(0.02, 容量×0.0002)`，低于它才写回容量；hold 分支仍用原死区。
- 新增 flight A19/A20（非满 mono、空 mono）；运行 `run_flight_test`、build/compile/deadscan/layout/moc/plane_log 并复验 raw。

**四、用什么外部指标证明结果正确？**

- A19：`wing:5` 当前 208、存档 210.89、容量 216.8564，仍认领并补到 216.79；A20：空 `wing:6` 补到 99.97。
- 下一份真机日志的 `钉` 行出现 RCS/mono 油箱，且 `活表=0` 时不再因存档漂移归零。
- 控制问题只写观测：RCS off + 高空稀薄空气 + mono 空；不把 `fuelTick` 当姿态写入源。

### 实施边界

- 只改油箱认领/补满和对应测试；不改飞机模型、尾翼、RCS 开关、飞行姿态写入、Damage 放行、日志格式、版本号、依赖或工作流。RCS 开启仍由玩家在游戏内操作。

## 2026-12-25：异常翻转排查、短页空白与功能完善度

### 问题边界与事实

1. 用户对比实验怀疑脚本可能导致飞机异常翻转。当前常开路径只有无限油 `fuelTick`；姿态写入只由 `proll*`、`presp` 或 `pmaneuver` 的显式开关触发，上一份日志这些开关均为 false，`写 姿0 角0`。但日志也显示 `质量:inf`，而 `liquidCapacity`/当前 `liquid` 一旦出现 NaN/inf 或超过容量的异常值，旧补满逻辑会把它当成目标，存在把物理表写坏的可能。此因果尚未由同一场开关对比日志证明，不能宣称翻转已根除。
2. 「多余高度空白复发」：页面/分组高度虽已按行高写死（`pageHeights`），但 `body` 仍固定 420px；短页（如 `drift` 内容 26px、`gun` 104px）会留下大量空白。此为本轮确认的布局问题，需在菜单视口按当前页内容收起，同时保留长页滚动。
3. 各功能完善度不能只用源码存在证明：无限油主油箱有真机日志、RCS/mono 只有合成行为测试；不损坏在日志仍有 `RIPPED OFF`/`Wreck`；无限武器运行时开火计数为 0；飞行响应的真机开关未开。以下表按证据分级，未验证项不写成已完成。

### 四问

**一、顶尖实践还会补什么？**

- 物理相关写入必须先做有限数/容量边界校验，异常候选一律跳过；不能让「补满」把目标追到 inf 或让目标随异常当前值不断上涨。
- 短页菜单按内容收起，长页仍受最大高度和滚动约束；布局测试要同时断言页面高度与短页视口，不把隐藏占位当成内容。
- 功能完成度按「代码、合成行为测试、真机日志、用户操作验收」四级记录，无法区分时明确标未验证。

**二、应从哪份原始材料入手？**

- 已上传的 `Selfblox_log.txt`（33,437 行、3,442,663 B）及本轮对比实验描述；`src/features/plane.luau` 的 `claimTanks`/`fuelTick`/`assist`；`src/core/ui.luau` 的 `fitActivePage`；`tools/flight_test.lua`、`tools/run_layout_test.py`。
- 历史行为基准不是「看起来对」，而是现有 `pageHeights` 断言、flight A 段和真机 HUD/日志字段。

**三、用什么方法和工具？**

- 对 `claimTanks` 所有容量、当前液量、目标值加 `finite` 检查；对补满模式的「当前值大于目标」增加 5% 容量漂移上限，异常大值只报告不追随。
- `fitActivePage` 从当前页 `scroll.CanvasSize.Y.Offset` 计算短页高度：`ROW + 内容高 + 4`，再夹到视口上限；短页不留 420px 空区，长页仍滚动。
- 新增 flight A21（容量 inf 不钉）和 A22（超过容量的异常值不把目标/油量越抬越高），并扩展布局静态检查；运行现有 Luau/Python 测试、编译、死代码扫描、构建和 raw 字节核对。

**四、用什么外部指标证明结果正确？**

- A21：inf 容量候选不产生钉子、油量不变；A22：已有钉子下写入超容量值后，`fuelTick` 不追高、油量保持游戏值。
- 布局：短页 body 高度等于页内容加页签和 4px，长页不超过 `BODY_MAX_H`；页面高仍等于直接子控件高度之和。
- 真机下一份日志：主油箱/RCS 的 `钉` 行目标必须有限；开启同一场对比飞行时记录 `写 姿/角/坡/移`、RCS 状态和坡度/角速度，才能判断翻转是否由脚本写入造成。

### 功能完善度（按现有证据）

| 功能 | 完善度 | 证据与缺口 |
|---|---|---|
| 无限油（主 liquid/oxidiser） | 较高 | 真机日志有主油箱钉与补油；flight A1–A18 |
| RCS/mono 无限油 | 中 | `keyClaim` + A19/A20；旧真机日志只有主油箱钉，新日志待验 |
| 补满 HUD 绿色 | 中 | `fullEps` + A15；未取得绿色 HUD 截图/像素证据 |
| 飞机不损坏 | 部分 | Damage 钩子与过滤有测试；日志仍有 `RIPPED OFF`、`Wreck`、`kill crash`，不宣称完全免伤 |
| 无限武器/弹药 | 低 | 运行时事件开火 0、武器开关 false；无真机生效证据 |
| 加速/减速/左右移/响应/翻滚 | 中（合成） | C/D 段与 hold 行为过；真机日志对应开关 false，实际效果未验 |
| 高机动 | 低 | 只有开关与方向探针，`needLive` 不包含它；不宣称会改姿态 |
| 菜单布局/短页空白 | 中 | 布局结构测试 + 本轮动态 body；真机视觉/转屏待验 |
| 日志录制/切片/清理 | 较高 | log/plane_log 测试与真机日志；清理依赖执行器文件 API |
| 其他页（moc/gun/sibs/drift/log） | 中 | 布局和部分行为测试；逐页真机操作未全验 |

### 本轮实施状态

- `src/features/plane.luau`：新增 `finite`；候选容量/液量/目标/当前值全部拒绝 NaN/inf；`pin` 拒绝非有限目标；补满模式只有在当前值不超过容量 5% 时才更新目标，防止异常值把质量越推越高。
- `src/core/ui.luau`：`fitActivePage` 从 `scroll.CanvasSize.Y.Offset` 计算短页高度，短页收起空白，长页仍受 `BODY_MAX_H` 与视口约束。
- `tools/flight_test.lua`：新增 A21/A22；`tools/run_layout_test.py`：新增短页高度公式断言。
- 尚未证明：异常翻转的真实根因、RCS 新真机补油、HUD 绿色、短页在 Delta 的实际视觉。上述只能在下一份开关对比日志/截图中验收。


## 2026-12-25：无限油 `wing:4` 漏钉与不损坏 `holes` 放行（新真机日志第二轮）

### 观测事实

- `Selfblox_log.zip` 解出 `Selfblox_log.txt`：8,664,818 B、86,130 行，末尾仍有每次追加的会话头。
- 第一段无限油状态：`油=fill(补满=true 不扣=false) 活表=0张 钉 4 / 油箱表 190张 认387 托0 回填0 不可写0 写失败0 写 油13991 省19238`；钉只覆盖 `wing:1`、`section:4` 等，存档里的 `tanks.wing:4={112.83,0}` 没有对应钉子。
- 同一会话反复出现 `存档认领: 拒绝 NN 个名称/登记相符但油量不符的候选`（27/49/47/43/45/45/49…）、`4 个油箱未匹配, 将重扫 GC`、`油箱候选 第1遍 176张 / 第2遍 167张 / 释放旧钉子`；这是反复全量重扫和大量候选被拒的直接证据，不是单纯显示问题。
- 另一段 `飞机不损坏: true 钩子 44 拦 6 放 42182 零件 106 弹药模型 87 已关 349 状态=飞行`；随后仍有 `DamageCallout/... Nose cone HIT 4000`、`Nose cone BROKEN OFF`，说明 44 个钩子里只有少数入口被拦截，其余 Damage 入口仍在改零件状态。
- 钩子备注同时出现 `认不出首参(表): controls,finArea,finSize,...(扫描到上限)`；`拦下 lose(table,table,table)` 生效，但 `holes(table,table)` 和 `onClient(table,table,string)` 仍被放行。真机 Damage 模块函数表里两者都实际被调用，旧 `HIT` 词表漏掉了它们，这是 `SHOT OFF`/`BROKEN OFF` 继续出现的可解释入口之一。

### 四问

**一、顶尖实践还会补什么？**

- 油箱候选不能只从「同时有 `liquid`/`liquidCapacity` 的表」收集。真机有些油箱表只能从登记项 `n/t` 的 `t` 字段到达；不把登记项指向的油箱表加入候选，存档里有 `wing:4` 也永远没有可认领对象。
- 不损坏不能只按函数名里的 `hit/damage/lose/...` 拦；必须用真机日志里实际出现的 Damage 函数表补齐词表。`holes` 是已证实的漏项，先补这个入口，其他未证实入口不冒充已覆盖。
- 认领失败时不能无限重扫：同一份日志反复 `拒绝… / 将重扫 GC`，应把「候选缺失」和「候选存在但油量不符」分开记录，下一轮日志用 `认387 / 托0 / 回填0 / 写失败0` 和 `wing:4` 钉子判断是否减少。

**二、应从哪份原始材料入手？**

- 本轮 `Selfblox_log.txt`（8,664,818 B、86,130 行）的 `油=fill` 状态行、`钉[...]`、`tanks.wing:4={112.83,0}`、`存档认领: 拒绝`、`4 个油箱未匹配`、`油箱候选 第1/2遍`、`飞机不损坏` 状态行、`DamageCallout`、`Nose cone HIT/BROKEN OFF`、`holes` 钩子备注。
- `src/features/plane.luau` 的 `tankStep`/`claimTanks`/`keyClaim` 与 `installGuard` 的 `HIT`/`wrap`/`mine`；`tools/flight_test.lua` 的 T31–T39 与 Q10/Q11。

**三、用什么方法和工具？**

- `tankStep` 在登记项命中 `g/n/t` 后，除登记到 `tankR` 外，把 `t` 也加入 `tankC`（仍要求 `liquid`/`liquidCapacity` 都是数字）；`claimTanks` 的数值、容量、氧化剂、唯一性校验保持不变。
- `HIT` 增加 `"holes"` 与 `"onClient"`；用 T38/T40 验证自机零件表被调用时拦截，T39/T41 验证明确指向外机时仍放行。
- `planeLines` 调用 `guardLines` 时加 nil 检查与 `pcall`，保护状态异常不能把飞机段 dump 一起打崩；不改变 Damage 放行规则。
- 运行 build/compile 三档/deadscan/layout/flight/moc/log/plane_log，记录 T38–T41 是否实际执行；未执行的不写成通过。

**四、用什么外部指标证明结果正确？**

- 下一份真机日志：`tanks.wing:4` 或同类只有登记项可达的油箱出现 `钉` 行，`油箱候选` 不再因该油箱反复 `未匹配`；`认/托/回填/写失败` 数值可对照。
- 同一场开关日志：`飞机不损坏` 的 `拦` 增长且 `Nose cone HIT/BROKEN OFF` 不再出现；`holes` 出现在钩子名单或至少不再作为放行入口。若仍有 `BROKEN OFF`，继续按实际函数名补词表，不能宣称完全免伤。
- 合成测试：T38–T41 必须执行并通过；若 flight runner 仍停在既有 `planeLines` nil 基线，则明确写「已登记、未执行」，不冒充运行证据。

### 实施边界

- 只改油箱候选收集、`holes` 拦截入口和 dump 容错；不改油箱容量/存档精度/敌机隔离、Damage 放行规则、坠毁流程、CanQuery 语义、飞行姿态写入、武器、日志格式、版本号、依赖或工作流。
- 已按真机实际调用补 `onClient`；其他未证实入口不直接加入拦截，不把 `holes`/`onClient` 的拦截范围扩大到明确外机的调用。


## 2026-12-25：无限油扫描效率与不损坏首参覆盖率

### 观测事实

- 新日志同一会话反复出现 `油箱候选 第 1 遍 / 第 2 遍`、`存档认领: N 个油箱未匹配, 将重扫 GC`、`拒绝 27/49/47/43/45/45/49`；首轮候选已经是 176/167 张，继续按 15 秒全量重扫并没有得到新油箱表，说明无新候选时缺少退避。
- 同一日志的 Damage 备注出现 `认不出首参(表): controls,finArea,finSize,...(扫描到上限)`。当前 `mine` 按 `next` 的随机键序扫描，`parts`/`geometry` 等关键键可能排在 256 项预算之后，导致本机损坏入口识别变慢或只能保守拦截。
- 现有 `fuelTick` 每帧回填是刻意的（避免 HUD 短暂掉油），本轮不改补油频率；只优化 GC 重扫和 Damage 归属扫描。

### 四问

**一、顶尖实践还会补什么？**

- 无新候选时不要继续每 15 秒全量扫；按连续无进展次数退避（15 → 30 → 60 → 120 秒），一旦候选表数量增加立即恢复 15 秒；既减少空闲 GC 开销，也保留换机后的快速恢复。
- Damage 首参扫描先看 `parts`、`design`、`geometry`、`wings`、`fuselage`、`owner` 等归属键，再走通用键扫描；减少大表把预算耗在无关字段上的情况，提高 `holes`/`onClient` 等真实损坏入口的识别覆盖率。
- 仍保留保守规则：没有完整扫描、且没有明确外机证据时不放行；不能为了覆盖率误拦已知外机或放过未知归属。

**二、应从哪份原始材料入手？**

- 本轮 `Selfblox_log.txt`：`油箱候选 第 1/2 遍`、`未匹配, 将重扫 GC`、`拒绝`；`认不出首参(表) … (扫描到上限)`；`拦下 lose`、`放行 holes`、`放行 onClient`。
- `src/features/plane.luau` 的 `tankStep`/`claimTanks` 和 `mine`；`tools/flight_test.lua` 的 Q16/T29/T38–T41。

**三、用什么方法和工具？**

- `tankStep` 记录本次全量扫描的候选数；连续没有新增时 `claimTanks` 把下一次重扫时间按指数退避，候选数增长时清零。Q16 的首次 15 秒补齐行为保持不变。
- `mine` 增加归属优先键列表，先把 `parts/design/geometry/wings/fuselage/owner...` 入栈或检查，再走通用扫描；预算仍为 256，深度仍为 4。
- 新增 A24（无新候选时退避）和 T42（大表里关键 `parts` 键不因键序被预算漏掉）；运行现有 flight/compile/deadscan/layout/build。

**四、用什么外部指标证明结果正确？**

- A24：固定缺失油箱持续 30–60 秒时，`第 N 遍走完` 的增速下降；新增候选后恢复 15 秒内重扫。
- T42：大表首参包含自机 `parts` 时拦截，包含明确外机 `parts` 时放行；T38–T41 仍保持 holes/onClient 的拦截/放行。
- 下一份真机日志：无新候选时 GC 扫描次数/备注减少，`认不出首参` 备注减少；不把合成测试当成真机免伤证明。

### 实施边界

- 只改 GC 重扫退避和 `mine` 的键扫描顺序；不改补油频率、油箱容量/数值精度、敌机隔离、Damage 放行规则、姿态、武器、日志格式、版本号、依赖或工作流。


## 2026-12-26：菜单底部剩余空白

### 观测事实

- 新日志里各页 `页诊断` 的内容高与页高一致（如 `log` 104/104、`drift` 26/26、`plane` 368/368），说明页面内部没有缺控件或高度算错；剩余空白来自菜单视口底部。
- `src/core/ui.luau` 的 `fitActivePage` 把菜单高度算成 `ROW + 内容高 + 4`，同时 `SB_MenuScroll` 还有 `UIPadding` 的 `PaddingBottom = 4`。短页即使按内容收起，也会保留这条 4px 底部空白。
- 这不是切页失败，也不是页面高度诊断异常；数据只支持“底部间距未收掉”，不能据此声称其他未知空白也已修复。

### 四问

**一、顶尖实践还会补什么？**

- 短页高度应与页面实际内容严格相等：菜单总高 = 页签行 + 内容高，不再额外加 4px。
- 滚动内容底部不保留独立 `UIPadding`；需要底部呼吸感时由页内真实控件/间距承担，而不是不可见的空白。
- 长页仍受 `BODY_MAX_H` 与视口上限约束，滚动条和切页行为不变。

**二、应从哪份原始材料入手？**

- `Selfblox_log.txt`/`Selfblox_log.zip` 的 `页诊断`：内容高与页高相等；`src/core/ui.luau` 的 `fitActivePage`、`SB_MenuScroll` 的 `UIPadding`；`tools/run_layout_test.py` 的短页公式断言。

**三、用什么方法和工具？**

- 删除 `SB_MenuScroll` 的 `PaddingBottom = 4`，`fitActivePage` 改为 `ROW + 内容高`。
- 布局测试从断言 `+4` 改为断言短页公式不含额外 4px，并确认长页仍有 `BODY_MAX_H` 限制。
- 运行 build、compile 三档、layout、flight A 段；不新增依赖或版本号。

**四、用什么外部指标证明结果正确？**

- 下一份日志的 `页诊断` 仍为内容高=页高；真机短页（drift/gun/log）菜单底部不再有独立空白。
- 长页仍可滚动且不被裁切；切页后内容从顶部开始。合成布局测试不能替代真机视觉。

### 实施边界

- 只改菜单底部空白与对应布局断言；不改页面控件、字体、滚动条宽度、页签行为、功能逻辑、版本号、依赖或工作流。

## 2026-12-27：飞机探针 bug 与 GUI 卡顿

### 观测事实

- 真机日志实锤：飞机是 `Workspace.PlaneBuilderPlane`（Folder，407 件），没有 `PrimaryPart` → 旧飞行探针 `m.PrimaryPart` 恒 nil。
- crash 探针只记到 `Destroy ×554 首参()`，没区分是否砸到自机。
- 日志「已加载模块(754)」含 `PlaneBuilder.Fuel/Weapons/Damage/Wreck` 等具名模块；武器 `设计=已认 表0`、往来 0 发 0 收。
- 用户真机反馈：装带探针版本后 GUI 卡死/暂停。

### 四问

**一、顶尖实践还会补什么？** 探针要低开销、能区分自机/外机、能定位游戏真实模块与字段，不能每帧跑重活。

**二、应从哪份原始材料入手？** 日志 `-- probe/weap/crash` 段与「已加载模块」行；`src/features/plane.luau` 探针、`src/features/recorder.luau` logTick 探针接线。

**三、用什么方法和工具？** 飞行探针改 `FindFirstChildWhichIsA("BasePart", true)`；crash 统计自机 Destroy；新增 `mods`（列 PlaneBuilder 模块函数名）；卡顿修复：crash 不再监听全游戏 `Destroy`、`mods` require 只跑一次并缓存。跑 build/compile 三档/deadscan/unittest/模块测试。

**四、用什么外部指标证明结果正确？** 新日志 `-- probe` 给真零件油量/位置、`-- mods` 给模块函数名、`-- crash` 区分自机；真机 GUI 不再卡。

### 实施边界

- 只改探针与 logTick 接线；不改补油/武器/损坏逻辑、版本号、依赖或工作流。

## 2026-12-27：撤销 hidden 假删（§5）

### 观测事实

- 上一版把 加速/减速/左移/右移/响应/飞测8s/武器探针/静态描述条 设 `hidden=true`，并改 `run_layout_test.py` 去掉 presp 断言让其通过。

### 四问

**一、顶尖实践还会补什么？** 删除控件要么真删（控件+逻辑+对应测试），要么按 §5「无法证明安全先保留并说明盲区」；不得 hidden 假删、不得改测试蒙混。

**二、应从哪份原始材料入手？** GLOBAL.md §5；`tools/blindspots.json`；`tools/flight_test.lua`（`paccel` 是开飞行总开关）。

**三、用什么方法和工具？** 恢复到 `681451c` 干净实现（控件保留、无 hidden、未改测试）；把「删这些控件需先解耦 flight_test 的开飞行开关」记入 `tools/blindspots.json`；CHANGELOG 记更正。

**四、用什么外部指标证明结果正确？** flight 151/27 等全绿；`blindspots.json` 三类非空且路径存在；待办显式列出「解耦开飞行」任务。

### 实施边界

- 只撤销 hidden 与改测试、并记盲区；不硬删（会炸 flight_test）。

## 2026-12-27：cycle 按钮默认不绿 + 油量探针 fuelp

### 观测事实

- 油按钮（cycle：关/补满/不扣）默认白/灰，点一下才绿；`registry.luau` 的 `KIND.cycle` 只在点击后 `apply` 调 `lit`，初建时没调。
- 补油写的是 GC 里的 `liquid/liquidCapacity`，与游戏真实油量（`PlaneBuilder.Fuel`/零件）对不上。

### 四问

**一、顶尖实践还会补什么？** cycle 按钮初建即按当前值点亮；用探针定位真实油量字段再补。

**二、应从哪份原始材料入手？** `src/core/registry.luau` 的 `KIND.cycle`；`src/features/plane.luau` 补油与探针；`src/core/ui.luau` 的 `lit`。

**三、用什么方法和工具？** `inst` 建好后补 `if e.lit then lit(inst, F[e.key] ~= list[1]) end`；新增 `fuelp` 探针（零件属性 / Fuel 模块字段 / 油箱表 liquid-oxidiser），只读一次缓存。

**四、用什么外部指标证明结果正确？** 真机打开飞机页「油」按钮默认绿；日志 `-- fuelp` 给出真实油量位置。

### 实施边界

- 只改 cycle 点亮与新增只读 fuelp；补油逻辑待 fuelp 数据再改，不动版本号/依赖。

## 2026-12-30：真机日志实锤（活表0 / 油2916写 / 模块函数名）

### 观测事实

- 飞机状态 `活表0 钉0`；飞行增强 `写 速0 气0 姿0 坡0 角0 移0` → 加速/减速/左移/右移/翻滚/响应/高机动在真机**全部 0 写入**，不生效。
- 油：`油箱表 174张 认40 写 油2916 写失败0`，但同时「拒绝 N 个名称/登记相符但油量不符的候选」频繁、`3 个油箱未匹配` → 补油在写但认领不稳，可能没补到当前这架。
- `-- fuelp`：飞机零件无 fuel/liquid/oxid 属性；`PlaneBuilder.Fuel` 模块函数 `capacity/contents/holds/litres/mixtureOf/mixtureText/systems/usable`。
- `-- mods`：拿到全模块函数名（`FlightControl.SetMass/StallAlpha/TrimInput/WantedLoad`、`Damage.hit/lose/holes/breaks`、`Weapons.gun/missile/bomb`、`Manoeuvre`、`Wreck`、`FlightTouch` 114 项）。
- `-- probe`：真零件 `Workspace.PlaneBuilderPlane.Fuselage` 位置可读；`状态表镜像 暂无(没认到活表)`。

### 四问

**一、顶尖实践还会补什么？** 用证据判定死代码：加速/减速/左移/右移/翻滚/响应/高机动在真机 0 写入=死；油改按真实油箱表或 `Fuel` 模块；武器/损坏/高机动改 hook 具名模块。

**二、应从哪份原始材料入手？** 本日志 `Selfblox_log.txt`（462305 B）的 plane/probe/fuelp/mods 段；`src/features/plane.luau` 飞行增强与补油。

**三、用什么方法和工具？** 删除移动写入逻辑+控件（证据=活表0/0写入）并删对应 flight_test 段；补油改进认领；用 `hookfunction` 挂 `Fuel/Weapons/Damage` 模块函数。

**四、用什么外部指标证明结果正确？** 新日志：加速等删除后无对应段；油真机变绿（`Fuel`/油箱值满）；武器/不损坏生效；`-- mods` 已给出可 hook 的函数名。

### 实施边界

- 只删有证据的死移动控件、改进补油、挂具名模块；不动版本号/依赖/工作流。

## 2026-12-30（四）：Fuel 探针补充标量值与一层嵌套结构

### 问题边界与四问
- 观测：当前对话上传的真机日志 `Selfblox_log.txt` 为 617616 B、5192 行，版本 `26.12.20.3.179`。日志中 `capacity`、`holds` 的参数包含字符串与数字并返回两个数字；`contents` 无参返回含 `detail/key/label` 的表；`systems` 接收两张表并返回按 `fuselage`、`wing:N` 命名的表；`litres` 返回数字；`mixtureOf` 返回 nil。旧探针只记录字符串/数字类型和数字值，未记录字符串标量值及嵌套表内容。
- 顶尖实践：黑盒接口探针只记录有界、可复核的原始值摘要；排序稳定、深度有限、不保留游戏对象引用、不主动调用未知函数。
- 原始材料：当前上传日志的 `-- fuelp dump` 与 `-- mods dump`；`src/features/plane.luau` 的 `fuelp` 探针 `brief/summary`。
- 方法与工具：`brief` 增加布尔值、字符串标量值及一层嵌套表摘要；每层最多 8 个键，字符串最多 48 字符，数字按 `%.4g` 格式化并排序；不改变 hook 参数、返回值或调用时机。
- 外部判据：下一份真机日志能直接看到 `contents/systems` 的键和值，以及 `capacity/holds` 的实际参数与双返回值；探针仍不写入游戏状态，原函数异常与多返回值语义保持不变。

### 实施边界
- 只扩展 `fuelp` 摘要深度与标量输出；不改油箱认领、补油目标、功能开关、版本号、依赖或工作流。
- 本次上传样本 617616 B 与此前需求记录中的 462305 B 作为不同采样读数保留；未证明两者为同一文件版本，不覆盖历史数字。

## 2026-12-30（五）：补油认领失败时记录具体存档油箱

### 问题边界与四问
- 观测：617616 B 真机样本多次出现 1 个存档油箱未匹配，候选拒绝约 22–34 张；同时已有 4 个油箱字段被钉住。原日志只给未匹配数量，不显示缺失的是哪个存档 key，也不同时显示 liquid/oxidiser 两个值。
- 顶尖实践：先让失败诊断具备可定位的对象身份和原始输入，再改匹配阈值；不得因一个未匹配项放宽全局认领条件。
- 原始材料：`Selfblox_log.txt` 的 `存档认领: 1 个油箱未匹配`、`拒绝 N 个名称/登记相符但油量不符的候选`，以及 `tanks.wing:2` 等存档快照。
- 方法与工具：未匹配时按存档 key 排序，最多记录 6 项 `key=liquid/oxidiser`；只读 `s.tanks` 已有快照，不额外扫描或调用游戏 API。
- 外部判据：下一份真机日志直接显示未匹配 key 和双通道数值；匹配策略、pin 数、写入目标和油量行为保持不变。

### 实施边界
- 仅扩展未匹配诊断，不放宽 keyClaim/登记匹配，不改补油写入、功能开关、版本号、依赖或工作流。

## 2026-12-30（六）：校正移动控件删除的真机证据

- 当前上传及 Library 可访问的唯一 `Selfblox_log.txt` 为 617616 B、版本 `26.12.20.3.179`；它不是此前待办中记录的 462305 B 样本，后者目前未找到。
- 当前样本中加速/减速/左右移/响应/高机动全部关闭，状态表扫描为 0，移动写入计数为 0。关闭状态下的零写入不能证明功能在开启后仍无效。
- 因此本轮不删除移动控件或移动逻辑；原待办保留。取得 462305 B 原样本，或录制一份明确开启对应控件且实际触发扫描的样本后，再先解耦测试入口、再删控件和对应测试。
- 同一日志另有飞机保护 44 个 Damage 钩子、1 次拦截 `holes(table,table)`、4791 次放行；离开飞行后钩子数归零并记录恢复原函数。该部分已有真机行为证据，不重复改写。
