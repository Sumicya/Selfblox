# 变更记录

现行决定 + 历史记录。黑历史不删，更正加新条。

- 本仓不出包，产物命名与版本号规则没有适用对象；不新增构建工作流。

## 2026-12-06（v14 / 141，未上真机）

- **140 在真机上「直连能访问但没菜单」：整份脚本编译不过，`loadstring` 返回 nil。改成九页各自包进 `(function() ... end)();`**（`selfblox.lua` 行数 4270 → 4272，字节 253,744 → 254,289，字符 219,815 → 220,158，`VERSION` `26.12.5.2.140` → `26.12.6.1.141`）
  - 现象：Roblox 控制台只有 `attempt to call a nil value`（LocalScript 第 1 行），Delta 控制台空白 —— 脚本还没开始跑。131 / 132 是加载期取错属性，140 不是。
  - 原因：Luau 一个函数里同时在作用域内的局部变量最多 200 个，超了直接 `CompileError`。140 的主块顶到 209 个（137 / 138 是 207 / 208，139 也是 209）。拿源码编了一遍：Luau 0.748 / 0.749 的 -O1 / -O2 能过（新编译器会回收用完的局部变量）、-O0 编不过；Luau 0.600 的 -O1 / -O2 就编不过（报错行 2811 `installWeapons`）。「138 在真机上能跑、140 不能」正好对得上。
  - 排除掉的：语法（139 / 140 没有 138 没用过的新语法 —— 字符串插值 / 复合赋值 / if 表达式 137 起就在用，0.600 / 0.748 / 0.749 都解析得过）；大小（131 是 207,434 字符，在真机上编译过了）；`HttpGet` 拿不到内容（直连能访问）。
  - 做法：九个顶格 `do ... end` 段（动 / 枪 / 车 / 漂 / 显 / 志 / 机 / 抓 / 弹）各换成 `(function() ... end)();`（`end)()` 后面必须带分号，否则下一段以 `(` 开头会被当成上一句的调用参数）。段里的代码一行没动；局部变量本来就出不了段，行为不变。
  - 结果：主块同时在作用域内的局部变量 209 → 122；各函数里最多的是机页 108、武器段 106、车页 88、动页 77。Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档全部编得过（原来 0.600 的 -O1 / -O2 和所有版本的 -O0 都编不过）。
  - 新增 `tools/compilecheck.py`：`luau-compile` 在 -O0 / -O1 / -O2 各编一遍，任何一档编不过就退出 1（-O0 最严：在作用域里的全算）。以后改完先跑它。
  - `tools/run_moc_test.py`、`tools/run_log_test.py` 的段起止标记跟着改成 `(function() -- …` / `end)();`。
  - 自测：武器 135 / 飞行 153 / 动 35 / 志 32 全过；`deadscan` 0、`apiscan` 0。
  - **未上真机**：141 还没在 Delta 上跑过；「执行器自带的旧编译器顶到 200 个局部变量」是从 0.600 / 0.748 的编译结果加「138 能跑、140 不能」推出来的，没有拿到 Delta 的编译器版本号。

## 2026-12-05（v14 / 140，未上真机）

- **无限武器不再只靠设计表的 `lostMask`：开火那一刻自己找弹药计数，界面数字当裁判**（`selfblox.lua` 行数 3886 → 4270，字节 231,381 → 253,744，`VERSION` `26.12.5.2.139` → `26.12.5.2.140`）
  - 起因：139 真机日志（`Selfblox_log-9.txt`，v138 跑的，三个无限开关都关着、只开了「武器诊断」）：快照 A 拍到 149,958 张表（带武器字样 3,791 张、飞机属性 733 条），B 扫到 60,945/150,000 就再没动过，没出报告；日志 2–9 里都搜不到弹药表字段（`overheat` / `magazine` / `rounds` / `stores` / `armament` / `charges` / `heat=` 全是 0 命中，`ammo` 只出现在脚本自己的状态行里）。全量快照对比这条路在真机上走不完。
  - 做法 ①（学）：对应开关开着时，每次 `Weapons:FireServer(<动词>)` 顺着调用栈（`debug.info` 第 2–14 层，跳过脚本自己）翻游戏函数的上值（表、套着的函数上值，最多 4 层 / 500 个节点 / 40 个函数），把非负整数叶子记下来；两炮之间掉过的叶子算弹药计数 —— 叶子自己的名字像弹药数（`count` / `ammo` / `left` / `remaining` / `rounds` / `shots` / `missiles` / `bombs` / `rockets` …，或自己这架飞机的武器名；`bombCount` / `ammo_left` 这种拆成词再认）掉一次就认；说不上来的（`salvo`、数组下标）要掉两次、且最大值跟界面上同类武器见过的最大数一样才认；名字像别的东西的（`heat` / `frame` / `countdown` / `fuel` …）不记；没开火却自己变了的（计时器、帧数、油量）永久不录用。认准的每帧拉回见过的最大值（最多 64 个）。
  - 做法 ②（裁判 + 补弹）：界面上的 `Item_<kind>:<size>.Count` 是裁判。开关开着的武器界面数字低于见过的最大数、连着 2 秒没回来 → 把游戏自己的 `PlaneNet.Weapons.OnClientEvent` 连接用 `getconnections` 按 `("rearmed", me.UserId, true)` 重放一遍（服务器广播「谁补弹了」时客户端跑的就是它；4 次没反应就不再重放）；重放走不通（执行器没有 `getconnections`，或者界面数字还是没回来）才每 5 秒调一次 `PlaneNet.Rearm:InvokeServer()`（原来是 3 秒；诊断开着不补）。
  - 做法 ③（诊断 B 收窄）：B 不再把 GC 里每张表都算一遍指纹，只查「便宜指纹跟 A 不一样 / A 之后新出现 / 指纹说不清又带武器字样」的表；便宜指纹带 3 层（`radials[4].lostMask` 这种嵌套的改动也查得到），B 的便宜指纹分帧过（一帧最多 4000 张 / 8 毫秒）。
  - 开发中抓到的两个 bug（已修）：① 认名字时把上值表的名字（`stores`）也算成「像弹药数」，同一张表里跟着掉一次的别的计数会被误认 —— 改成只看叶子自己的名字；② 自测里 `o.noConn and nil or f` 永远给 `f`，「没有 getconnections」「没有 debug.info」两条退路以前根本没测到。
  - 自测：武器自测 117 → 135 项（新增 L1–L18：界面读数、第 2 炮认准、挂点表、说不上来的 / 自己会变的 / 名字像别的东西的不认、开关关掉、导弹 / 火箭、重放生效 / 4 次没反应 / 没有 getconnections / 没有 debug.info、表多时 B 只查十几张；R12 的次数按「每半秒查一次」改成 112–124）。`luau-compile` 0 错；flight 153 / weap 135 / moc 35 / log 32 全过；`deadscan.py` 问题 0；`apiscan.py` 0 个问题；`git diff --check` 干净。
  - **未上真机**：游戏自己的 `rearmed` 处理函数被重放时会不会真的把弹药补回来、开火函数的上值里摸不摸得到弹药表、界面标签的路径在真机上是不是 `PlaneFlightFan.Area.Picker.Item_*`，都只有日志推断，没有实测。

## 2026-12-05（v14 / 139，未上真机）

- **不再管脚本大小**：脚本头和 README 里「整份脚本必须小于 199,999 个字符」那条删了，代码和注释不再为字数压缩。
- **录制相关的控件全搬到志页**（默认值、存盘键、回调都原样，只是换了页）：
  - 机页搬来 8 个：「重扫」「写报告」「发侦听」「收侦听」「全录」「抓GC表」「自动 5s」「清空记录」。
  - 武器段搬来 2 个：「武器诊断」「探针」。
  - 枪页搬来 1 个：「探针报告」。
  - 做法：控件的清单行写在志页，函数留在原来的块里，通过前向表 `logFns` 调；机页 / 枪页 / 武器段的状态文字改成指向志页。
  - 自测：编译 0 错；flight 153 / weap 117 / moc 35 / log 32 全过（新增 `tools/log_test.lua` + `tools/run_log_test.py`：把「志」段抠出来跑，核对这 11 个控件只在志页、且都接到了各自的函数上；故意改坏 4 处接线都能报出来）；没上真机。

## 2026-12-05（v14 / 138，未上真机）

- **「顺便优化无限油的性能」：只开无限油时脚本每帧的开销降到约六分之一，认领扫描快约 1.6 倍**（`selfblox.lua` 行数 3875 → 3878，字符 199,718 → 199,995，字节 230,056 → 230,353，`VERSION` `26.12.5.1.137` → `26.12.5.2.138`）
  - 先量再改（本机 Luau 0.748，不是真机）：90 颗钉、只开无限油时，脚本自己每帧约 10.6 µs（开着飞行钮约 14.5 µs）；28.7 万张表的认领扫描约 476 ms。
  - 做法 ①：只开无限油（或还没有活表）时直接返回，不再每帧读活表、分配临时表、做坡度校准；油每 6 帧补一次（真机 95 颗钉：每秒 5700 次读表 → 950 次）。开着飞行钮时照旧每帧补。
  - 做法 ②：扫描里每个数不再调 4 次 `near()`，容差先算好（同一个式子 `1e-6 × (1 + |值|)`）。
  - 改后：只开无限油约 1.7 µs/帧（约 6 倍；60 帧/秒时每秒少约 0.53 ms）；开着飞行钮不变；扫描约 296 ms（1.6 倍）。
  - 没变的：钉的目标、认领规则、容差、飞行钮那几路的写入。
  - 变了的：只开无限油时 dump 里的「实速」不再更新（没有位移可看）；补油最多晚 5 帧；「油写」计数变小。
  - 自测：飞行自测 145 → 153 项。新增：每 6 帧补一次、只开无限油不跑飞行段、开着飞行钮每帧补、容差（差 5e-7 算候选 / 2e-6 不算 / 拿错容差）、时钟为 0、无限油关着不补、比例钉不跟着超过 1 的值走、坏钉子拔掉。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 153 项、`run_weap_test.py` 117 项全过；`apiscan.py` 0 个问题；燃油路径 31 个变异体抓住 29 个 —— 漏网 2 个在自测里测不出来（存档的油量和油箱表是同一个数，「对得上」恒成立；`pin()` 自己也不钉冻结的表）。137 那 54 个变异体的脚本没留下来，这次没重跑（飞机不损坏那段没动）。
  - **未上真机**：真机上油烧得多猛、6 帧不补会不会看到油量掉、扫描在真机上到底省多少，都不知道。
  - 脚本现在 199,995 字符，离 199,999 只剩 4 个字符。

## 2026-12-05（v14 / 137，未上真机）

- **「加飞机不损坏」：飞机页多了「飞机不损坏」开关**（`selfblox.lua` 行数 3713 → 3875，字符 191,869 → 199,718，字节 220,723 → 230,056，`VERSION` `26.12.4.7.136` → `26.12.5.1.137`）
  - 依据（136 的真机 dump 和全部日志）：损坏是客户端按零件温度算的 —— DamageCard 写「零件: 865 °C / 900 °C」，DamageCallout 写 HIT / BROKEN OFF / DESTROYED，dump 里没有任何血量属性；被打坏后是客户端自己发 `Weapons "downed"` 和 `PlaneNet.Crashed`，服务器只转发别人的开火（`burst` / `launch` / `hostileBomb` …）和燃烧状态（`burning` / `sputter`）。RS 的 `PlaneBuilder脚本` 里有 `Damage` / `DamageLamp` / `Wreck` / `Fires` / `EffectBurn` 这些模块。
  - 做法 ①（钩 `Damage` 模块）：开关开着时，模块里名字带「让零件坏掉」意思的函数（`hit` / `damage` / `hurt` / `break` / `destroy` / `burn` / `blast` / `explode` / `impact` …，以及 `addHeat` 这类「加温」前缀）跳过不调。有 `hookfunction` 就连函数本体一起换（别的模块先存下来的引用也算数），否则只换模块表里的字段；子表、工厂函数（`new` / `create` …）返回的对象、对象元表 `__index` 里的方法都算。放行的：查询 / 初始化 / 每帧维护 / 给界面看的名字，工厂函数本身，第一个参数是别人飞机零件的调用。
  - 做法 ②（零件不参与命中查询）：存档说在天上时把我的飞机零件 `CanQuery` 关掉（每 0.5 秒查一次），射线和范围查询打不到它；落地或进机库还原，游戏自己关掉查询的零件不碰，已经不在的零件不写。
  - 故意不拦的：名字带 `crash` / `wreck` / `touch` 的函数（游戏自己的坠毁流程，拦了会卡在「已判坠毁但没变残骸」），所以撞地还是会坠毁。
  - 诊断：dump 的「飞机不损坏」几行写开关、钩子数、拦下 / 放行次数、关掉查询的零件数，以及备注 —— 模块路径、钩子方式、装了哪些函数、每个函数的上值名字、每个被拦下 / 被放行的函数和参数类型。模块当时没加载好就 2 秒后重试，5 次都不行就停。
  - 开发中抓到的两个 bug（已修）：① Lua 模式没有「或」—— 原来把二十多个词拼成一条模式去 `find`，整条永远匹配不上，等于什么都没拦；② 飞机段那个块里的局部变量到了 Luau 的 200 个上限，钩子段得单独放进一个函数。
  - 自测：假 Damage 模块（20 个函数，含子表、工厂、类方法）、假零件（会因写已销毁零件而报错）、假 `require`、假 `hookfunction`（能记账、能只对一个函数不交回原函数）。飞行自测 118 → 145 项。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 145 项、`run_weap_test.py` 117 项全过；`apiscan.py` 0 个问题；变异测试 54 个变异体全部被抓住。
  - **未上真机**：模块里有哪些函数是按意思猜的，钩子装没装对、导弹 / 炸弹 / 机炮的损坏有没有真的被拦住、会不会影响别人的飞机显示、会不会卡在某个状态，都不知道。要一份开着开关挨打时的 dump。
  - 脚本现在 199,718 字符，离 199,999 的上限只剩 281 个字符 —— 下次再加东西得先压缩注释。

## 2026-12-04（v13 / 136，未上真机）

- **135 上真机的两条反馈：武器诊断一开就卡死、按住加速 / 减速飞机不动 → 136 把诊断改成分帧，把加速 / 减速 / 左右移改成直接挪位置**（`selfblox.lua` 行数 3530 → 3713，字符 184,072 → 191,869，字节 211,043 → 220,723，`VERSION` `26.12.4.7.135` → `26.12.4.7.136`）
  - 真机反馈（135）：① 打开「武器诊断」游戏就卡住 —— 135 是一次性给 `getgc` 里每张表算指纹，而且每 2 秒连调 3 次 `getgc`（怀疑是这两处）；② 按住加速 / 减速时飞机不动 —— 速度是模拟器算出来的输出，135 只写速度，位置没变，飞机就没动。
  - 改法（飞行）：
    - 「推力」开关和「按住改平」去掉；改成「力度 格/秒」（默认 200，上限 3000）配四个按住钮「▲ 加速 / ▼ 减速 / ◀ 左移 / ▶ 右移」。「无限油」默认开。
    - 按住这四个钮时直接挪位置表里的位置（位置键和姿态 CFrame 一起挪，两边对得上）：加速沿当前速度方向多走 `力度·dt`，减速往回挪、每帧最多减掉九成的路程（不倒着飞），左右移沿机体的右方向横着走；只有位置、没有速度键的表也能挪（方向取不到速度时用机头方向）。
    - 速度照旧写（先读后写，减速减到 0 为止），气动表的 `speed` / `bank` 照旧写；状态行多了「移」（挪位置次数）和「实速」（按位置差算的平滑速度）。
  - 改法（武器诊断）：
    - 分帧：开关只登记，下一帧才调一次 `getgc`；指纹每帧最多 256 张表、每张表最多走 3000 条（子表 80 条），一帧不到 5 毫秒就收工。
    - 两次 `getgc` 至少隔 2 秒；给空表就每 2 秒换参数（`true` / `false`）重试，4 次都空：A 报警并把开关弹回关，B 丢掉 A、2 秒后重拍。
    - 快照 A 拍完提示开一炮；开火后 0.4 秒拍 B（这期间开关被关过 / 重开过就作废，排队迟到也一样）；B 报告出来开关自己灭；2 分钟没开火快照丢掉。
    - 快照同时记下飞机零件的属性（`GetAttributes`），B 报告里列出开火前后变了的属性。
    - 状态行带进度：`诊断A 等 getgc` / `诊断A 256/39218` / `诊断: 等开炮` / `诊断: 等重拍`。
  - 新自测抓到的两个真 bug（已修）：`finishB` 先清空再读属性快照；B 的比对阶段沿用了扫描游标，差出来永远是 0 张。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 118 项、`run_weap_test.py` 117 项全过；`apiscan.py` 0 个问题；变异测试 34 个变异体全部被抓住。
  - **未上真机**：136 本身。挪了位置飞机会不会跟着走、会不会被服务端判异常、分帧后诊断还卡不卡，都不知道。

## 2026-12-04（v12 / 135，未上真机）

- **134 上了真机：能加载、0 报错，但武器诊断两次都没拍到可用的东西；135 改成不靠本地表的自动补弹**（`selfblox.lua` 行数 3465 → 3530，字符 180,519 → 184,072，字节 206,068 → 211,043，`VERSION` `26.12.4.7.134` → `26.12.4.7.135`）
  - 真机材料：`Selfblox_log-8.txt`（07:20:09–07:22:31，110 轮，0 条报错）+ `selfblox_dump.txt`（07:22:28）。飞行增强在跑（`活表=3张 … 油…45196`），三个武器开关这次全是关的。
  - 诊断第一次（07:20:09）：`诊断 A: GC 表 39218 张, 带武器字样 33 张; 飞机属性 655 条` —— 2 分钟内没开火，快照过期。第二次（07:20:19）：`诊断 A: GC 表 0 张`；07:20:34 打了火箭后的 B 报告是 `变了 0 张表 … 飞机属性变了 0 条` —— A 是空的，这个结论没有意义。`weap` dump 里只有这份空结果。
  - 同一份日志里游戏自己调过 `PlaneNet.Rearm:InvokeServer()`（0 个参数）。
  - 改法：
    - 自动补弹：三个开关任意一个开着、且游戏存档没说在地面（`CargoRemote:InvokeServer("flight","save",…)` 里的 `airborne` 不是 `false`；没见过存档当作在天上）→ 每 3 秒调一次 `PlaneNet.Rearm:InvokeServer()`（0 个参数）；状态行加 `补N`，`weap` dump 头带上次返回；诊断开着时不补。（真机 dump 里飞机的座位没有乘员，所以不拿座位判断在不在飞机上。）
    - 诊断：`getgc` 一次拍不到就换参数再试（`true` / `true` / `false`）；三次都是空表则开关留着、每 2 秒重拍；第二张没拍到则这次不算、同样重拍；`getgc` 原始条数 / 指纹失败数与原因写进探针输出。
    - 遍历 `getgc` 的结果从 `ipairs` 改成 `pairs`（数组 / 带洞 / 集合三种形状都认）—— 133 真机武器扫描的表数 1↔0 交替、134 真机第二次诊断 0 张，多半是返回形状或洞的问题；认表、探针、诊断三处一起改。
    - 指纹的键名一律 `tostring`（布尔 / 表 / userdata 键原来会拼不出，整张表的指纹失败）。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 105 项、`run_weap_test.py` 95 项全过；`apiscan.py` 0 个问题；武器段变异测试 21 个变异体全部被抓住。
  - **未上真机**：135 本身。服务器认不认这个补弹、要不要钱 / 有没有冷却，都不知道。
  - **更正**：下面 v10 / v11 两条末尾的「未上真机」已经过时 —— 133、134 都上过真机，都能加载。

## 2026-12-04（v11 / 134，未上真机）

- **133 上了真机：能加载、有界面；武器三个开关全开但一次都没写**（`selfblox.lua` 行数 3258 → 3465，字符 170,457 → 180,519，字节 194,216 → 206,068，`VERSION` `26.12.4.6.133` → `26.12.4.7.134`）
  - 真机材料：`selfblox_dump.txt`（10:02:04）+ `Selfblox_log-7.txt`（09:58:05–10:04:49，269 轮，0 条报错）。飞机页状态行：`设计=已认 表1 写0 扫115`，最后一行 `表1 写0 扫135`。
  - 10:02:22–10:03:16 丢了 2 颗炸弹（`Weapons:FireServer "bomb", 1, "an_m64", …, "3:1"` ×2）、14 发火箭（`"rockets", 1, 1, "4:1", …`）、机炮扳机 18 次；界面上的弹药数 `Item_bomb:an_m64.Count` 2→1、`Item_rockets:hydra.Count` 14→10→8→4。
  - 写入计数始终是 0：钉住的那张设计表上根本没出现 `lostMask`。同一份日志里别人的设计表 `radials[].lostMask` 照旧有（GigaSigma 的导弹全是 3）。结论：自己这份的弹药状态不在这张表上，或者不是 `lostMask` 这个字段。
  - 这架飞机还挂了火箭巢（`kind=rocketpod`，`lau68`），原来不归任何开关。
  - 改法：
    - 火箭巢算「无限子弹」。
    - 新增「武器诊断」开关：打开时给 GC 里每张表拍一条指纹（最多 3 层、120 条），自己开一炮 0.4 秒后再拍一遍，把变了的表按可疑程度列出来（新增 / 消失 / 布尔 / 字符串 / 整数；带武器字样的表连小数也列），并比对自己飞机每个部件的属性；结果写进探针输出（`weap` dump）。
    - 钩子顺带记下 `PlaneNet.Rearm` 的调用参数（游戏自己调的话能看出该带什么）。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 105 项、`run_weap_test.py` 68 项全过；`apiscan.py` 0 个问题。
  - **未上真机**：134 本身。

## 2026-12-04（v10 / 133，未上真机）

- **131 / 132 没有界面的真因：加载期取了不存在的信号 `UserInputService.KeyboardInputBegan`**（`selfblox.lua` 行数 3259 → 3258，字符 170,564 → 170,457，字节 194,327 → 194,216，`VERSION` `26.12.4.5.132` → `26.12.4.6.133`）
  - 132 的真机截图（Delta 控制台）：`KeyboardInputBegan is not a valid member of UserInputService "UserInputService"`，`Script 'LocalScript', Line 527`。
  - v7（131）加的是 `pcall(on, UIS.KeyboardInputBegan, …)`：取属性发生在 `pcall` 之前，错误没被接住，整份脚本死在建页之前，所以没有界面。132 把它原样带了过来。
  - **上一条的「超过 199,999 字符」是错的**：131 无界面与大小无关。字符上限本身仍然当成约束守着。
  - 改法：加载期接的事件连取值一起 `pcall`（`sig(name, fn)`）；键鼠 / 手柄改用真实存在的 `InputBegan`（`UserInputType` 不是 `Touch` 就算）。
  - 顺手删掉 `UserInputService:GetTouchesInProgress()` 兜底：官方 API dump（2026-12-01）里任何类都没有这个成员，真机上这一路永远走不到。
  - 新增 `tools/apiscan.py`：拿官方 API dump 核对脚本里用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务。它对 131 和 132 各报 4 处（三个信号 + `GetTouchesInProgress`；132 的 `KeyboardInputBegan` 正好在第 527 行），对 133 报 0 处。
  - `tools/moc_test.lua` 的假 `UserInputService` 改成「取不存在的成员直接抛错」（跟真引擎一样），新增 X 组：一个信号都没有时段照样装上。用 132 的代码跑这个自测会崩；加固后 35 项全过。
  - 验证：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 35 项、`run_flight_test.py` 105 项、`run_weap_test.py` 47 项全过；`apiscan.py` 0 个问题。
  - **未上真机**：133 本身。

## 2026-12-04（v9 / 132，未上真机）

- **131 在真机上没有界面，按 ponytail 重写**（`selfblox.lua` 行数 4031 → 3259，字符 207,434 → 170,564，字节 240,714 → 194,327，`VERSION` `26.12.4.4.131` → `26.12.4.5.132`）
  - **131 相对能用的 130 只多了一件新事实：大小**。130 是 167,696 字符 / 195,681 字节；131 是 207,434 字符 / 240,714 字节，是第一个超过 199,999 的版本（Roblox 字符串属性的硬上限）。没有 131 的执行器报错或日志，所以「执行器把脚本塞进 `Script.Source` 时超了上限」是推断，不是结论。
  - 静态上排除掉的：Luau 局部寄存器上限（主块同时活跃的局部变量 187 < 200，`luau-compile --null` 退出码 0）、加载期副作用（界面骨架先建，功能行逐个 `pcall`）、嵌套反引号插值（130 里就有）。
  - **做法**（最小的完整改动，不是从零重写整份 —— 原因没坐实之前，整份重写只会把风险放大）：
    - 注释压成一行：56,038 字节的注释压到 38,262 字节，只留「为什么」；许可证声明（1–10 行）与三个自测 runner 的切段锚点原样保留。
    - 武器段重写：813 行 → 129 行。留下的只有主人要的三件事：三个分开关 + 总开关；每帧清 `lostMask` / 拉回机身段 `missiles`；「补弹」按钮。「探针」按钮留着，因为它答的是下一份日志要问的问题（弹药数字在哪张表）。
    - 删掉的（都是上一版自己加的、主人没要的）：自动探针开关 `wprobe`、「全量探针」（全 GC + 反编译武器模块）、「重发设计」、部件清单 `wparts`、探针报告 `wprobe`、钉弹药数 / 机炮热量（两份真机日志里没有弹药字段，钉的是猜的）、服务器广播兜底、孤儿 radial 表、收发记录。
    - 加载期接的 6 个输入事件（`TouchStarted` / `TouchMoved` / `TouchEnded` / `KeyboardInputBegan` / `GamepadInputBegan` / `GamepadInputChanged`）改成 `pcall`：少一个信号不该让整份脚本死在建页之前。
  - **自测抓到的真 bug**：探针里 `local ok, gc = getgc and pcall(getgc, true)` —— `and` 表达式只出一个值，`gc` 恒为 nil，探针在真机上会永远报「getgc 不可用」。改成先判 `getgc` 再 `pcall`。
  - **验证**：`luau-compile --null` 退出码 0；`python3 tools/deadscan.py` 问题 0；`run_moc_test.py` 33 项、`run_flight_test.py` 105 项、`run_weap_test.py` 47 项全过；武器段变异测试 29 个变异体全部被抓住。
  - **工具修正**：三个 runner 以前只看 luau 的退出码，而自测跑完但有失败项时 luau 仍退出 0（`WEAP_FAIL` 只是打印出来）—— 现在还要求输出里有 `MOC_OK` / `FLIGHT_OK` / `WEAP_OK`。`tools/weap_test.lua` 按新武器段重写（767 → 538 行）。
  - **未上真机**：全部。若 132 仍然没有界面，需要执行器里那条报错。

## 2026-12-04（v7 / v8，未上真机）

- **v8 飞机页最后一段「武器」：无限导弹 / 无限子弹 / 无限炸弹三个分开关 + 「无限武器」总开关 + 武器探针**（`selfblox.lua` 行数 3217 → 4031，字节 195681 → 240714，`VERSION` `26.12.4.3.130` → `26.12.4.4.131`；新增 `tools/weap_test.lua` 766 行、`tools/run_weap_test.py` 86 行；`README.md` 补武器说明）。主人原话：「无限导弹子弹炸弹能不能做 分开各自开关 能合就无限武器」，随后：「你不提交我怎么看到 放在飞机页里」。
  - **放在飞机页里，不单独开页**：武器段搬进飞机段的最后（`local function installWeapons() -- ═════════ 武:` … `end -- ═════════ 武 完`，紧跟着 `installWeapons()`），页签仍是九个（动 枪 车 漂 显 志 机 抓 弹），`only = {"plane"}` 时武器跟着飞机页一起装。包成 `local function` 是因为飞机段的局部量加上武器段的会超过 Luau 每个函数 200 个寄存器的上限（直接嵌套会 `CompileError: Out of local registers`）。飞机页状态行（每轮日志的 `plane` 行）在开了武器开关或扫过之后追加 ` 武器: 导弹=… 子弹=… 炸弹=… 设计=… 表… 钉… 写… 扫描… 探针…`。
  - **依据的真机材料**（两份都是脚本 `26.12.4.3.130`，当时还没有这一段）：
    - `Selfblox_log1.txt`（2026-12-04 04:40:02，289 轮）：主人那架飞机全程 `radials: []`（没挂武器）。
    - `Selfblox_log-6.txt`（2026-12-04 07:24:51，63 轮，24724 行）：主人挂了 `mg151`×8 + `aim9b`×2 + `an_m64`×2（自己发出去的 `Design` JSON 里三条 radial 都不带 `lostMask`），机炮开火是 `PlaneNet.Weapons:FireServer("trigger", true, nil)`（07:24:03→07:24:14）；导弹和炸弹没打过。
    - 两份日志里**都没有任何弹药数字段**，这一版是照 `lostMask` 写的，没有上真机。
  - **日志里查到的结构**：
    - 挂载武器记在设计表的 `radials[]` 上：`kind` / `size` / `uid` / `on` / `wing` / `station` / `symmetry` / `chord` / `angle` / `top` / `side` / `tip` / `host` / `pod` / `lostMask`。
    - 型号全名单（log-6 界面清单里的卡片名 `radial:<kind>:<型号>`）：导弹 `raiju` `r77` `qm7` `aim9b` `aim9x` `aim9l` `aim7m` `aim54` `aim120` `r27r` `r60m` `r73` `irist` `sraam` `asraam` `magic2` `kh29t` `agm65d` `agm88` `agm114k` `agm114l` `asm135`；机炮 `m61` `gau8` `mg151` `mg303` `hispano` `m4` `mk108` `ns37`；吊舱 `gpu5` `yoyota` `upk23` `phm30`；炸弹 `an_m30` `an_m56` `an_m57` `an_m64` `an_m65` `mk82` `mk84` `blu27` `blu109` `gbu10` `gbu12` `gbu24` `gbu31` `gbu38` `fab5000` `grandslam` `napalm`。另有火箭巢 `b13l` `b8m1` `lau10` `lau61` `lau68`（`kind=rocketpod`，主人没要，探针只报不钉）、干扰弹 `dispenser` `launcher`、雷达吊舱 / 瞄准吊舱 / 副油箱 / 脱离器 / 助推器 / 矢量喷口。
    - `lostMask` 是已打掉的挂点的位掩码（导弹对称 2 → 3 = 两枚都没了；log-6 里 `r73` 对称 2 出现过 1 / 2 / 3）。它不只武器有：起落架（2 / 4 / 5）、减速板、干扰弹（3 / 15）、雷达、发动机舱也带，所以只动 `missile` / `gun` / `gunpod` / `bomb` 四种和带 `missile` 的机身段。
    - 机身段也能带导弹：`{"kind":"adapter"|"tank"|"cargo","missile":"aim9l"|"irist","missiles":2|9,"uid":n,"doors":"bottom"}`。
    - 收发：自己发 `PlaneNet.Design:FireServer "<json>", {hostile=false,pvpGuns=false,mode="chill",pvp=false,damage=false}, nil`；服务器广播 `PlaneNet.Design <- <userId>, "<name>", "<json>", nil, nil`；`PlaneNet.Weapons` 收到的有 `"trigger", <id>, true, nil, nil`、`"launch", <id>, n, xyz, vxyz, dxyz, <目标id>, "aim120", "u10:1"`（最后两个参数是型号和 `u<uid>:<第几个>`）、`"rearmed", <id>, true`；`PlaneNet.Rearm`（RemoteFunction）日志里一次都没调用过，参数未知。
    - 玩家属性 `FlightParts = "engine:merlin1d,radial:gun:mg151,radial:missile:aim9b,radial:bomb:an_m64"` 列了本机装了什么（探针头一段会打）。
    - 界面：飞行界面里有 `Bar/armWeapons`、`Bar/ShotsDrawer`、`Bar/sight`、`Board/strike`、`BombPipper/Time`、`Buttons/PickOne`、`Bars/weapons`；`ReplicatedStorage.PlaneBuilder` 下武器相关模块除原先 15 个之外还有 StrikeCard、StrikeHud、HoldButtons、StageStack、SpectatorWeapons、FlareKinds、WeaponHelp（都加进探针名单）。
  - **这一版做了什么**：
    - 飞机页最后：小标题一行 + `wmissile` / `wammo` / `wbomb` 三个分开关（都不存盘、默认关）+ 总开关 `wall`（静默翻三个；三个都开时自己亮）+ 自动探针 `wprobe`（默认开，10 秒一次）。文字状态行 `weap_status`；dump `weap` / `wparts` / `wprobe`；`weapTick` 每帧。
    - 认自己的设计表：自己发出去的 `Design` JSON 解码成参照（没抓到就用服务器广播里带自己 id 的那份）；`scanA` 每 8 秒最多一遍（两次至少隔 2.5 秒）扫 `getgc` 里的表，`radials` 逐条身份全等且 `payload` 不冲突的就是自家表。自家表里武器 radial 的 `lostMask` 和带 `missile` 的机身段的 `lostMask` / 计数钉住；其它表里身份对得上的武器 radial 副本也钉（不管现在有没有 `lostMask`）。每帧把 `lostMask` 清成 nil、计数拉回见过的最大值。服务器广播 `rearmed` 带自己 id 时重扫（开火 `trigger` 不重扫）。
    - 探针：从自家设计表、自家 radial、已加载武器模块的返回表和函数 upvalue 往外走 5 层；点「全量探针」时全 GC 一遍并反编译武器模块（每个模块只反编译一次，源码最多 40000 字节）。自家武器表上的弹药数钉在见过的最大值、机炮热量钉在见过的最小值；`max` / `capacity` 当容量用；`left` / `shots` / `loaded` / `count` 意思太多，不钉；表自己的 `kind` 在 KINDS 里就能定哪一路（型号认不出时）。
    - 手动按钮：「试补弹」`Rearm:InvokeServer()`（不带参数）；「重发设计」要 4 秒内连点两次，把自家设计去掉 `lostMask` 再发一次，后面两个参数照抄。
    - 写不动的钉子（只读表）自动摘掉并记一行；计数字段消失时钉子自己撤掉；没有 `hookmetamethod` 时开关弹回关。
  - **验证**：`luau-compile --null selfblox.lua` 退出码 0；`python3 tools/deadscan.py` 问题 0；`python3 tools/run_weap_test.py` 76 项全过（`WEAP_OK`）；`run_moc_test.py` 33 项、`run_flight_test.py` 105 项仍全过；变异测试 35 个变异体里 34 个被自检抓住（唯一存活的 `flare-kind` 是等价变异：干扰弹部件名不在导弹 / 炸弹 / 机炮的名单里，去掉那道判断结果一样）。runner 还会静态核对武器段在文件里的位置：上一个页是 `plane`、下一个页是 `grab`、飞机段里有 `weapStatus` 的前向声明、段尾有 `installWeapons()`。`luau-analyze` 仍报 `Code is too complex to typecheck` 和一批 `blocked-` 类型错误，不影响编译与运行。
  - **自检抓到的两个真问题**：① 只读设计表里的嵌套 radial：`table.isfrozen` 只对顶层表返回 true，自检的 `getgc` 也返回嵌套表（与真机一致），第一版的通用扫描把只读设计表里的武器 radial 钉住并清掉了 —— 现在只读表整张跳过。② 武器段直接嵌进飞机段会 `CompileError: Out of local registers … exceeded limit 200` —— 包成 `local function` 解决。
  - **未上真机**：全部。

- **v7 速度页「松手即停」**（`selfblox.lua` 行数 3174 → 3217；新增 `tools/moc_test.lua` 422 行、`tools/run_moc_test.py` 69 行；`README.md` 补 `joyside`）。
  - 起因：两份真机日志里 `Humanoid.MoveDirection` 永不归零、`ControlModule:GetMoveVector()` 恒为 0，v6 只能等游戏自己的位移门。
  - 做法：数屏幕上的手指（`UserInputService:GetTouchesInProgress()`），`joyside` 选左半屏（默认）/ 右半屏 / 关；摇杆那一侧没有手指就算松手，松手后最多钉 1.5 秒（`PIN_MAX`）：每帧在物理步之前把 `Humanoid:Move` 清零，并停止推位置 / 速度；最近一次输入是键盘或手柄时改回旧路。
  - 验证：compile 0、deadscan 0、moc 33 项、flight 105 项；变异测试 14 个变异体里 13 个被抓住（存活的是等价变异）。
  - 未上真机。

## 2026-12-04

- 依据 2026-12-04 03:53 的真机日志 `Selfblox_log-5.txt`（脚本 `26.12.4.2.129`，第 183402 行起 80 轮，飞机 `Trainer copy`，扫描 0 次）改飞行增强（`selfblox.lua` 行数 3095 → 3174，字节 188981 → 195681，`VERSION` 升至 `26.12.4.3.130`）：
  - **换一架飞机无限油就没效果，原因查到了**：这架飞机的油箱在存档里是 `section:4={14716.93, 0}`、`wing:2={170.44, 0}` —— 第二个数是 0，上一版拿它当容量，于是整架飞机没有一个油箱算数，连扫描都没触发（扫描 0 / 钉 0 / 写油 0），油照烧（14716.93 → 14284.93）。第二个数不是容量：旧日志里 `wing:4={3.59, 0}` 也一直在烧；活表里是 `liquid` / `liquidCapacity` / `oxidiser` / `oxidiserCapacity` 四个字段，容量只在油箱表自己的 `liquidCapacity` 里。上一版的容量取自存档里油箱的第二个数，在 log-4 那架飞机上它恰好等于容量（216.86/216.86），换一架就全是 0 —— 主人「你在按结果编程吗」问的就是这个。
  - **油箱改成按结构认**：GC 里一张表同时有 `liquid` 和 `liquidCapacity` 就是油箱表；`liquid` 对得上存档里某个油箱的余量（存档舍到两位小数，容差 0.0051）才算本机的，对不上时退一步看表的 `key` 是不是存档里的油箱名（空油箱只能靠名字）；认上的各自钉到自己的 `liquidCapacity`，氧化剂有 `oxidiserCapacity` 就钉到它。登记项 `{g 余量, k 比例, n 名字, t 油箱表}` 指向已认领的油箱表时，`g` 钉到容量、`k` 钉到 1。存档里油箱的第二个数不再当容量，也不再按它找表。
  - **没认上的油箱表要能看见**：按「离存档里的数最近」排序，把 `key` / `liquid` / `oxidiser` / `mixture` / `system` 打进备注最前面（dump 只打前 18 条，会被状态候选的备注挤掉）；结论行改成 `油箱表 N 张 (认领 a / 没认 b / 登记 c)`。dump 里油箱的数值仍然只打前 2 个（这架飞机有 5 个：`section:4`、`wing:1`–`wing:4`），看全貌要看结论行。
  - **扫描的触发条件也改了**：上一版要无限油开着、且「有油箱没钉上」才扫；这一版 `want = needLive() 或 armed`，按过任何飞行按钮（哪怕已经松开）下一次存档都会扫一次，扫完清掉。log-5 里主人是在起飞前按的，那时还没有第一次存档，所以一次都没扫；现在没认领时按下会提示「下一次存档（最多 5 秒）时扫描」。
  - **加速有、减速没有是上一版的漏洞**（主人问「有加速怎么没减速 何意味」）：推力那一路只有正向 —— 气动表 `speed += 力度·dt·单位换算`，位置 / 运动表的速度按 `1 + 力度·dt/速度` 放大。这一版加按住「▼ 减速」：`sgn = (推力开关 或 按住加速) − 按住减速`，两路都按 `sgn` 走，减速夹到 0 为止（不会倒着飞），两个一起按等于不动。dump 行多打 `按住减速=`，飞机页状态行多打 `减=`。
  - 顺手把 `gcFind` 里「油箱备注列表」和「油箱名键那张表」两个都叫 `tn` 的变量拆开（后者是每张候选表自己的局部量，排在前面把前者遮住了）。
  - 验证：deadscan 退出码 0；`luau-compile` 退出码 0；自检 105 项全过（84 → 105，新增 P 按住减速 / Q 油箱按结构认 / R 按下时还没有活表 三组）。
  - 未上真机：气动表是不是输入、`bank` 校准、`Trainer copy` 的真实容量（存档里没有，只能看认领之后钉到的 `liquidCapacity`）都要等下一份日志。

- 依据 2026-12-04 02:18 的真机日志 `Selfblox_log-4.txt`（脚本 `26.12.4.1.128`，第 114958 行起 510 轮，302 个「飞行增强」段，7 次扫描，dump 0 次报错）改飞行增强，并按主人的要求把推力补成按住加速、把翻滚做成按住分顺逆（`selfblox.lua` 行数 2879 → 3095，字节 174552 → 188981；`README.md` 行数 117 → 117，字节 9131 → 10135；`tools/blindspots.json` 行数 68 → 78，字节 8018 → 9871；新增 `tools/flight_test.lua` 709 行、`tools/run_flight_test.py` 70 行；`VERSION` `26.12.4.1.128` → `26.12.4.2.129`）：
  - **无限油在真机上有效，这一项不动**：#195 02:22:32 打开，2 秒后 `tanks.wing:2` 从 87.81 回到 216.86/216.86、`wing:1` 从 971.43 回到 2399.05/2399.08，之后 7 分钟满油门一直满着；质量从 13179.2 跳到 17078.9 后一直平着（打开前每秒掉 2.66），油写入 37326 次。钉住的键是 `wing:2.1`、`wing:2.liquid`、`wing:1.liquid`、`section:3.liquid`、两个 `oxidiser`，以及 `wing:2.k` / `wing:2.g`；钉的个数从 5 个（#197）涨到 21 个（#411）。
  - **推力 / 响应 / 按住改平在真机上无效，原因查到了**：#198 确认的活表一直用到 #509 没被丢掉，绑上的是 `位置=x/y/z 速度=Vector3:velocity 姿态=CFrame:rotation`，`角速` 绑不上（存档的 `w` 是世界系取反，`tri` 没有取反的退路）。推力打开前后存档速度的斜率没变（油门 1.1：开之前 +9.6/秒，开之后 +10.2/秒；油门 0.25–0.476：+0.77/秒），11045 次速度写入每帧被游戏覆盖 —— 活表里的速度只比存档快 5～8（一帧的量）。响应角写入 0 次。按住改平的 8 秒里坡度从 51.55° 走到 76.57°。后来速度涨到 700 是主人开了自动驾驶（`autopilot.speed=375.66`、`power="set"`，高度目标 20700），跟推力无关；#244 到 #310 之间轮次时间戳只走了 92 秒而游戏时钟走了 678 秒，同一份日志里设备时钟在两次会话之间倒退了约 9 小时（横幅 11:11:58 → 02:18:06），所以更可能是设备时钟在会话中途被往回拨了约 586 秒，不是游戏的时间加速。
  - **所以输入在别处**：日志里有一张时钟对得上存档的表 `alpha beta p q r bank pitch heading speed climb load inputRoll inputPitch inputYaw flap altitude x z time` —— 飞行模型自己的状态表（下称气动表），`speed` / `bank` / `p q r` 才是模拟器一步步积分的量。这一版认三类表（位置 / 运动 / 气动）；气动表要时钟对得上、且高度 / 速度 / xz 之一对得上存档才认（别的飞机的气动表时钟也一样，不能写）。
  - **这一版改了什么**：
    - 推力开关保留，另加按住「▲ 加速」（车页那种按住才生效）；两者都不看油门（上一版跟着油门走，油门 0 时等于没开）。同时写位置 / 运动表的速度和气动表的 `speed`（单位按存档速度折算）。
    - 新增按住「↺ 左滚」「↻ 右滚」和「滚速°/秒」（默认 90，夹在 5–720）：按住时绕机头轴转，同时写姿态和气动表的 `bank`；`bank` 的符号和单位按存档姿态实测校准（航空惯例「右翼低为正、弧度」只是初值），接近倒飞时不拿来校准。不写 `inputRoll` / `roll`：符号没法校准，猜错会把校准好的坡度那一路抵消掉。
    - 角速度：先认叫 `omega` 的 Vector3，再找唯一一个分量都等于存档 `w` 相反数的 Vector3；响应放大 `omega` 和 `p q r` 的帧间增量（两边都记写完的值，放大倍数一致）。
    - 相机表（带 `aim` / `eye` / `targets`）认了也不写；拷贝要等 2 秒不动才丢；存档那一刻跟存档对不上的活表当场丢掉并立刻重扫（换飞机不用等 `clear`）；结论行分开写两份 `getgc` 列表各自的表数；活表确认时把整张表的键名和类型打出来（上一版没打，15 个候选里哪个成了活表从日志里看不出来）。
    - `tri` 绑位置时 Vector3 和 CFrame 分开数：姿态 CFrame 的位置如果也是飞机位置，上一版两个都算就「有歧义」绑不上（真机那张活表的位置是 `x` / `y` / `z` 三个数字键，没撞上；v4 日志里的 `姿态=Vector3:rotation` 是 v4 的标签写法，值其实是 CFrame）。
    - 校准 `bank` 用的坡度只从位置表的姿态算：相机表的姿态不是飞机的；运动表的位置换了坐标系，铅垂线按存档的位置算（真机上是不是这样仍然不知道）。
    - 判断活表是不是本机的，位置 / 速度各轴留 `0.5 + 0.1 × 速度` 的余量、时钟留 0.25 秒：存档和表不一定同一帧取样，气动表只靠时钟对上，差一帧就会被当成「换表」丢掉（换飞机时位置差的是几百格、时钟差几秒，照样丢）。
    - 地面（`airborne=false`）不推不滚；气动表那一路原来只挡了翻滚，没挡推力。
  - **更正上一条**：「这个执行器的 `getgc(false)` 不给表」没有证据。log-4 的结论行里表数（155223–234081）是两份列表去重后的合计，没分开数，判不了表在不在 `getgc(false)` 里；log-3 那 8 次扫描全 0 的原因仍然不明（第三版的源码没有进仓库）。这一版两份都扫，并把两份列表各自的表数写进结论行。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：先分清「模拟器的输出」和「模拟器的输入」再写（上一版写的是输出，所以 11045 次写入全被覆盖）；按住类功能要给顺逆两个方向和可调速率；数值框的默认值和夹取范围一起定。
    2. 从哪份原始材料入手：`Selfblox_log-4.txt` 第 114958 行起的 510 轮：7 行 `认领#N` 结论行、299 行 `活表:`、2951 行 `钉[`、99 次存档、推力 / 响应 / 改平开关的时间线、`autopilot` 出现的时刻。
    3. 用什么方法和工具：Python 逐轮对齐（存档速度与活表速度、坡度与俯仰、开关时间线、clock 与真实时间）；`python3 tools/deadscan.py`；官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`（从源码 tarball 手工编出，没有 cmake）；`tools/flight_test.lua` + `tools/run_flight_test.py`：把飞行段从 `selfblox.lua` 原样抠出来，配 userdata 版 Vector3 / CFrame 桩和假游戏（气动表是输入 / 镜像表是输入 / 两张表都是输出 / 镜像表比存档晚一帧四种模型）。
    4. 用什么外部指标证明对：deadscan 退出码 0；`luau-compile` 退出码 0；`luau-analyze` 没有新类别的告警；自检 84 项全部通过并打印 `FLIGHT_OK`；下一份真机日志（横幅应为 `26.12.4.2.129`）里出现「活表[i] [气动]」，推力 / 翻滚开着时存档速度或坡度按预期变化。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。官方 Luau 0.748 `luau-compile --null selfblox.lua` 退出码 0。`luau-analyze` 除 Roblox/执行器全局未定义外 12 条告警（`TableOperations` ×3、`UnknownType` ×7、`ImplicitReturn` ×1、`SameLineStatement` ×1；多出的两条 `UnknownType` 是新加的 `typeof(...) == "Vector3"`，与既有的同类）。`python3 tools/run_flight_test.py` 84 项全部通过，打印 `FLIGHT_OK`。没有上真机：气动表是不是模拟器的输入、按住加速和左右翻滚在设备上的实际效果仍未验证。

- 依据 2026-12-04 11:11 的真机日志 `Selfblox_log-3.txt`（脚本 `26.12.3.1.128`，245 轮，32 行落盘的 `flight save` 参数，121 个「飞行增强」段，8 次扫描）改飞行增强与无限油的取表方式（`selfblox.lua` 行数 2783 → 2879，字节 168545 → 174552；`README.md` 行数 117 → 117，字节 8899 → 9131；`tools/blindspots.json` 行数 63 → 68，字节 6125 → 8018；`VERSION` `26.12.3.1.128` → `26.12.4.1.128`）：
  - **上一版在真机上无效**：8 次扫描的结论行全是「状态候选 0, 油箱命中 0 处 (容量表 0), 钉 0 个」，121 个「飞行增强」段全是 `活表=无 (候选 0 / 钉 0 / 写 速0 角0 油0)`。油照烧：`tanks.wing:2` 余量 91.89 → 75.54（clock 1.6 → 116.3）。响应一次没开、按住改平一次没按，这两项仍无真机样本。
  - **原因：这个执行器的 `getgc(false)` 不给表**（**更正：没有证据**，见本节最上面一条）。8 次扫描在 274183–992803 个 GC 物件里连一张「容量 ±0.005」的油箱表都没找到；同一份 `getgc(false)` 喂给「抓GC表」探针，从 26.12.2.2.126 到这份日志一行都没吐过，而游戏的设计表里明明有 `tailArea` / `sweep` / `span` 这些键。两处用的是同一个调用，推断上一版的搜索全程没看见一张表（日志里没有直接证据，下一份日志的结论行会给出实测组成）。
  - **另外 245 轮里有 123 轮 dump 整段报错**：脚本刚启动还没扫描过、游戏发过 `clear` / `resume` 之后、最后一趟飞行结束之后，`cands` 是 nil，第 2133 行 `#cands` 直接炸，那一轮的机体清单、Remote 增量与飞行增强段全部丢失。
  - **这一版改了什么**：
    - `getgc(false)` 与 `getgc(true)` 两份都扫、按身份去重；列表用 `next` 走，中间有洞也不漏。
    - 位置是 Vector3 / CFrame、或键名跟存档不一样的表也能进门（原来只认 `clock` 键或三个数字键）；数值比较改成相对误差 1e-6（活表里的数可能是 float32 来的）。
    - 结论行写清触发原因（首扫 / 开关 / clear / resume / 换表 / 到点）和 GC 组成（表 / 函数 / userdata / 线程 / buffer 各多少，冻结表、重复、自家或存档）；另记「门面键」「油箱名键」的形状，活表键名不同也能从日志里看出来。
    - 两次全量扫描至少隔 2 秒（反复开关 / 按住改平会把节流清零）；dump 那一行在 `cands` 为 nil 时打 0，结论行先于细节行输出。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：先确认执行器给的 `getgc` 里到底有没有表，再谈按值找；扫描失败时把「扫了什么、扫到多少」写进日志，而不是只报 0。
    2. 从哪份原始材料入手：`Selfblox_log-3.txt` 里 8 行 `认领#N` 结论行、121 个「飞行增强」段、32 行完整 `flight save` 参数行、123 行 `plane dump 报错` 行。
    3. 用什么方法和工具：Python 逐轮对齐（轮次、报错区间、存档 clock 与 dump 里的扫描计数）；`python3 tools/deadscan.py`；官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`；把飞行块从 `selfblox.lua` 原样抽出来配 Vector3 / CFrame 桩和极简积分式模拟器的独立测试（新增 `getgc(false)` 不给表、列表有洞、位置是 Vector3 且时钟对不上的用例）。
    4. 用什么外部指标证明对：deadscan 退出码 0；`luau-compile` 退出码 0；`luau-analyze` 非全局告警仍是 10 条；自检 67 项全部通过并打印 `FLIGHT_OK`；下一份真机日志（横幅应为 `26.12.4.1.128`）里结论行的「表 N」不为 0、`活表=有`、`写 速` 计数增长，且油箱余量不再下降。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。官方 Luau 0.748 `luau-compile --null selfblox.lua` 退出码 0。`luau-analyze` 除 Roblox/执行器全局未定义外 10 条告警（`TableOperations` ×3、`UnknownType` ×5、`ImplicitReturn` ×1、`SameLineStatement` ×1）。自检 67 项全部通过，打印 `FLIGHT_OK`。没有上真机：四项功能在设备上的实际效果仍未验证。

- 依据 2026-12-04 10:17 的真机日志 `Selfblox_log-2.txt`（脚本 `26.12.3.1.128`，178 轮，48 次 `flight save`，145 个「飞行增强」段）重写飞行增强与无限油的取表方式（`selfblox.lua` 行数 2637 → 2783，字节 160849 → 168545；`README.md` 行数 117 → 117，字节 8673 → 8899）：
  - **上一条的四项在真机上全部无效**：存档带出去的 `state` 每次都是新表（同表 0 / 换表 12 → 27 / 存档更旧 0），往里写不影响飞机。推力 30 开着时 dump 里那张拷贝的 `速` 从 358.2 涨到 435.8（clock 106.2 → 110.1），推力 9000 时涨到 7441.3 → 18627.9（clock 114.2）再到 39567.3（clock 319.8）；同一时段存档里的真实速度是 346.0 → 342.2 → 340.0 → 338.6（10:18:28 → 10:18:42），与不开推力时一样。无限油从 10:19:35 起一直开着，质量仍从 9984 降到 9622 后不再变，`levels` 从 1.0806 降到 0.1526 再到 0.0000，之后无动力滑翔，存档速度 515.1 → 129.4（10:19:38 → 10:21:53）。
  - **`levels` 不是油量**：它跟着油门走（油门 1.1 时 1.0999999999999877，油门 0.795 时 0.7955），油烧光后归 0。上一条把它钉在 1 没有意义，这一版不再碰它。油量在各油箱表里：`tanks.<油箱> = {余量, 容量}`，余量每 4 秒少一截（54.5 → 52 → 49.74 → … → 43.75），容量不变（216.86 / 1457.9 / 3720.61，另有一个容量为 0 的油箱）。
  - **改成存档那一刻按值在 `getgc` 里找活表**：状态表要 `clock` 全等（或位置三个分量全等）且位置、线速度、角速度、姿态逐项对得上；数字键、Vector3 键、CFrame 键、九个数字的姿态表都认。油箱表要容量 ±0.005 且余量 ±0.005（存档里的余量被舍到两位小数，不能用全等）。候选要等它的值自己动起来（时钟或位置变了）才认领，拷贝不会动；认领后手里那张的时钟与存档差 1 秒以上就丢掉，下一次存档立刻重找；`clear` / `resume` 全部作废。
  - **认领结果写进日志**：「飞行增强」段现在打 `活表=有/无 (候选 / 钉 / 扫描 / 未果 / 写 速 角 油)`、存档与活表各自的时钟和速度、活表里各量绑到了什么键，以及每次扫描的 `认领#N` 行（命中表的键名与类型）。找不到活表时这些行就是下一轮改的依据。
  - **推力上限 3000 格/秒²**：真机上推力被填到 9000 仍然无效，这一版把生效值夹在 0–3000，dump 里同时打设定值与生效值。
  - **无限油只钉油箱余量**：目标值是容量（比例字段是 1）；钉住的表冻住或字段消失就自动摘掉。扫描间隔 5 秒起，连续找不到时退到最长 185 秒，免得每 4 秒卡一次。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：先证明手里的表是不是活表再改（用存档里的真实速度对照 dump 里那张表的速度）；按值找而不是按形状找（形状扫描分不出拷贝和活表）；油量按「容量 + 余量」成对找而不是见数字就钉。
    2. 从哪份原始材料入手：`Selfblox_log-2.txt` 里 48 次 `flight save` 完整参数行、145 个「飞行增强」段、178 行 `plane` 状态行与 50 行 `[机库自机]` 机体行。
    3. 用什么方法和工具：Python 逐轮对齐存档行与 dump 行（真实速度、质量、`levels`、油箱余量、开关组合）；`python3 tools/deadscan.py`；官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`；把飞行块从 `selfblox.lua` 原样抽出来配 Vector3 / CFrame 桩和极简积分式模拟器的独立测试。
    4. 用什么外部指标证明对：deadscan 退出码 0；`luau-compile` 退出码 0；`luau-analyze` 非全局告警 10 条（多出的一条是 `CFrame` 类型未知，与既有的 `Vector3` / `Instance` 同类）；自检 61 项全部通过并打印 `FLIGHT_OK`；下一份真机日志里 `活表=有`、`写 速` 计数增长，且存档速度在推力开着时上升、质量在无限油开着时不再下降。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。官方 Luau 0.748 `luau-compile --null selfblox.lua` 退出码 0。`luau-analyze` 除 Roblox/Delta 全局未定义外 10 条告警（`TableOperations` ×3、`UnknownType` ×5、`ImplicitReturn` ×1、`SameLineStatement` ×1）。自检 61 项全部通过，打印 `FLIGHT_OK`。

- 飞机页新增飞行增强（推力 / 响应 / 按住改平）与无限油，改的是游戏自己的飞行状态表，不发包（`selfblox.lua` 行数 2487 → 2637，字节 151654 → 160849；`README.md` 行数 115 → 117，字节 7904 → 8673）。本仓没有出包脚本，这一轮不出新号，`VERSION` 仍是 `26.12.3.1.128`。
  - **为什么改装配体速度行不通**：26.12.2.3.127 日志里所有机体行都是「质量:0 速:0.0」，位置却一直在变 —— 机体是锚定件，由客户端模拟器摆位。真正在动的是 `CargoRemote:InvokeServer("flight","save",{state=…})` 带出去的那张状态表（`x y z vx vy vz wx wy wz r levels tanks clock airborne throttle mass …`）。
  - **状态表怎么拿到**：四个开关里第一个打开时挂 `InvokeServer` 钩子，存档时认领 `state`；同时每 5 秒按形状在 `getgc` 里找时钟最大的那张（存档带出去的是拷贝时靠这条换到活表）。`clear` / `resume` / `get` 时丢掉旧表。每次存档比一次身份，`同表 / 换表 / 存档更旧` 三个计数写进日志，下一份日志就能判它是不是活表。
  - **推力**：沿当前速度方向加 `pthrust` 格/秒²（默认 30），乘油门，阻力自己封顶；没离地不加。
  - **响应**：只放大模拟器每步加的角速度（`presp` 1–1.9，默认 1.5），不逐帧连乘；2 以上在直接赋值式模拟里会震荡，所以夹在 1.9。
  - **按住改平**：绕机头轴把坡度压回 0（2.5 /秒，每帧最多 0.2 弧度），直接转姿态矩阵 `r` 的前两列，不碰角速度 —— 角速度的符号与坐标系只有 82% 的样本支持，转错了会把飞机滚翻。
  - **无限油**：把 `levels`（各油种余量比例，顶到 1）和各油箱表里的数字（比例量顶到 1，绝对量顶到见过的最大）每帧钉回去；速率 / 温度 / 压力这类键名不碰。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：找游戏自己存盘用的那张表，而不是猜 GC 里的键名（`抓GC表` 1503 次 0 命中）；改平用几何量而不是带符号约定的量。
    2. 从哪份原始材料入手：`Selfblox_log_001.txt` 里 238 次 `flight save` 的完整参数行（185 次带 `throttle` 的新格式、51 次缺 `vy/wx/wy` 的旧格式、3 次带 `autopilot`）和全部机体行。
    3. 用什么方法和工具：Python 解析存档行（列布局、角速度坐标系、油量与质量的走势）、`python3 tools/deadscan.py`、官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`、把飞行块从 `selfblox.lua` 原样抽出来配极简积分式模拟器的自检。
    4. 用什么外部指标证明对：deadscan 退出码 0；`luau-compile` 退出码 0；`luau-analyze` 非全局告警仍是同一组 9 条；自检打印 `FLIGHT_OK`；下一份真机日志的「飞行增强」段里 `同表` 计数增长且 `levels` 停在 1。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。官方 Luau 0.748 `luau-compile --null selfblox.lua` 退出码 0。`luau-analyze` 除 Roblox/Delta 全局未定义外仍是 9 条告警。自检 41 项全部通过，打印 `FLIGHT_OK`。没有上真机：四项功能在设备上的实际效果未验证。

## 2026-12-03

- 前分支 `arena/e2985d6c-selfblox`（比 `main` 多 121 提交，head `4be8cef85991f2a6638223106de6330176a99721`）快进并入 `arena/af7b2e01-selfblox`。本轮清掉能证明的死代码、重复与过期引用，`selfblox.lua` `VERSION` 由 `26.12.2.3.127` 升至 `26.12.3.1.128`。
  - **拉取地址改指当前分支**：`README.md`「从哪下」「在线加载」与 `selfblox.lua` 头部用法行原指 `arena/e2985d6c-selfblox`。前分支没有合入 `main`，旧地址会拉到 2026-10-15 的 `e4b24fd`。三处改指 `arena/af7b2e01-selfblox`。
  - **删掉没人用的控件种类**：`KIND.custom` 依赖的 `kind = "custom"` 全仓 0 处。删这一行和注册表注释里的 `build(p)`。
  - **合并重复的自家界面判定**：`moc` 的 `sbOwn` 与 `grab` 的 `ownGui` 函数体逐字相同。`ownGui` 提到公共区，`sbOwn` 删掉。
  - **启动时清掉配置里的死键**：真机日志 `Selfblox_log_001.txt` 的 `配置` 行有 35 个键，其中 `oignore` / `steeropen` / `dbrake` 在 `selfblox.lua` 里各 0 次出现，却因 `save()` 整表写盘一直带着走。现在启动末尾按本版认得的键清一次 `saved`，有删才写盘。
  - **盲区清单按真机日志更新**：`tools/blindspots.json` 的 `deferred` 原写九个模块全部未实测，改为 2026-12-02 真机日志已覆盖的范围。`open_questions` 增记 `plane` 全量采集在录明细下的体积。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：先证死再删，证不出的不碰。前分支 121 个提交全部保留，不压成一条。删远端分支等主人指名批准。
    2. 从哪份原始材料入手：commit `4be8cef` 的 `selfblox.lua`，真机日志 `Selfblox_log_001.txt`（`26.12.2.2.126` 与 `26.12.2.3.127`）和 `Selfblox_log.txt`。
    3. 用什么方法和工具：`python3 tools/deadscan.py`、`grep -w` 计数、官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`。
    4. 用什么外部指标证明对：deadscan 退出码 0 且对构造反例报红，`luau-analyze` 没有新增告警，下一份真机日志的 `配置` 行不再有这三个键。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。在 `/tmp` 副本里加死码、只写不读键、死引用、坏盲区路径各一处后退出码 1（问题 4）。官方 Luau 0.748 `luau-compile` 通过。`luau-analyze` 除 Roblox 全局未定义外有 9 条告警，改前改后是同一组。清理块用真机配置行单独跑过，35 个键剩 32 个。行数 2471 → 2477，字节 150592 → 151250（`git show 4be8cef:selfblox.lua | wc -l -c && wc -l -c selfblox.lua`）。行数涨的 6 行是清理块和它的登记，不是功能变多。真机未验证。
- 更正本节上面的三处说法：
  - `sbOwn` 与 `ownGui` 是循环体逐字相同，不是函数体逐字相同。`ownGui` 多一句 `local p = g`。
  - 三个死键在 `4be8cef` 的 `selfblox.lua` 里各 0 次出现。本轮只在清理块的注释里各写了一次名字。
  - `tools/blindspots.json` 里的占比按 `LC_ALL=C awk` 逐行数字节重算，由 64.8% 改为 65.3%（11414831 / 17480101 字节）。
- 读完两份 2026-12-02 真机日志（`Selfblox_log_001.txt` 24566082 字节、`Selfblox_log.txt` 2084611 字节，共 206497 行）后，按日志能证明的两处改了 `plane` 与 `grab` 的诊断输出（`selfblox.lua` 行数 2477 → 2487，字节 151250 → 151654；`VERSION` 不变）：
  - **plane 环境摘要按行去重**：原来 8 行环境摘要里任一行变了就整块重打。`RS.PlaneBuilder脚本(546)` 与 `已加载模块(543)` 两行各约 14 KB，26.12.2.3.127 的 190 次输出里合计 5366724 字节。改成按行首标签（`Workspace` / `RS.PlaneBuilder脚本` / `玩家属性` …）逐行比对，只打变了的行，其余的打一行 `(其余 N 行环境摘要同上)`。按同一份日志重算，环境摘要 6197266 → 1397757 字节，整段 17480101 → 12680592 字节。
  - **grab 两处清单标题不再写「全列」**：`扫描半径内部件` 与 `界面可点按钮` 两段都有 32KB 护栏。115 个 grab dump 里按钮清单每段只列 206–214 行，另有 1029–1427 个被砍掉，标题却写「全列」。两处改成「最多列 32KB」。`workspace … ProximityPrompt` 与 `Remote` 两段没有护栏，标题没动。
  - **盲区清单增记三条**：`tools/blindspots.json` 的 `open_questions` 增记「没认出滑块」104 轮（含 24 轮状态行内嵌 16KB 清单）、「抓GC表=true 但 GC 段 0 次」、日志含非法 UTF-8 字节。`plane` 体积那条改写成按日志重算的数。
  - **四问**：
    1. 顶尖的人会做哪些没点到的动作：只改日志能证明的两处。「没认出滑块」和 GC 段 0 次的原因日志里没有，不猜不改，只记进盲区清单。非法 UTF-8 要不要转义留给主人定。
    2. 从哪份原始材料入手：两份真机日志的逐行归类结果，以及 `selfblox.lua` 的 `planeLines()` 与 `grab` 诊断段。
    3. 用什么方法和工具：`python3 tools/deadscan.py`、官方 Luau 0.748 的 `luau-compile` 与 `luau-analyze`、把去重块从 `selfblox.lua` 原样抽出来的独立 Luau 测试、按日志重算的 Python 模拟。
    4. 用什么外部指标证明对：deadscan 退出码 0；`luau-compile` 通过；`luau-analyze` 非全局告警仍是同一组 9 条；独立测试打印 `DEDUP_OK`；下一份真机日志的 plane 采集段出现 `(其余 N 行环境摘要同上)`。
  - **验证**：`python3 tools/deadscan.py` 退出码 0（问题 0）。官方 Luau 0.748 `luau-compile --null selfblox.lua` 退出码 0。`luau-analyze` 除 Roblox/Delta 全局未定义外仍是 9 条告警（`TableOperations` ×3、`UnknownType` ×4、`ImplicitReturn`、`SameLineStatement`），只有 `ImplicitReturn` 里引用的行号随行数变了。独立测试把 `envKey` 与去重块原样抽出跑了 5 组：首次全列 7 行、只变 1 行时打 1 行加注、变 2 行时打 2 行加注、非日志模式全列 7 行、可选行整行消失时只打注。可选行整行消失时不点名是少了哪一行；1503 个 plane dump 里没发生过。真机未验证。

## 2026-12-02

- 依据 `Selfblox_log.txt`（`26.12.2.2.126` 13 分钟实录仅 6.76 MB）补全 Wing It 起飞后自动重扫、二进制状态解码与完整设计 JSON 采集（`selfblox.lua` `VERSION` 由 `26.12.2.2.126` 升至 `26.12.2.3.127`）：
  - **触发起飞后自动重扫与 `getgc` 增量去重**：修正此前 `LoadingScreen` 尚未消失时在 `#0` 扫过一次后全程不再重扫、导致 `gcProbe()` 与飞行 HUD 漏抓的问题；现 `LoadingScreen` 消失、`PlaneNet.Design`/`CargoRemote` 触发、`Workspace` 子物件数变化或每隔 `15s` 自动重扫 `planes`/`uiSummary()`/`gcProbe()`，并通过 `gcSeen` 仅增量写入新增 GC 气动/引擎/配置表，同时避免前面已见项占满 40 条配额；
  - **解码 `PlaneNet.State` `buffer` 并放开 `Design` JSON 完整长度**：`fmt()` 新增 `buffer` 十六进制前 48 字节解码（不再只印内存地址 `0x...`），`plane` 的 `args()` 长度上限放宽至 `8000` 字符（table 键数放宽至 `32`），完整捕获 `PlaneNet.Design:FireServer` 全量设计 JSON 与 `CargoRemote "flight", "save"`；
  - **补全 `PlaneBuilder` 脚本清单与排除加载遮罩**：`uiSummary()` 跳过 `LoadingScreen` 逐字动画标签，`envSummary()` 增列 `ReplicatedStorage.PlaneBuilder` 下全部 `Script`/`ModuleScript` 与 `getloadedmodules()` 已加载的 `FlowSim`/`WingBuilder`/`PlaneBuilder` 模块路径。
- 依据真机日志 `Selfblox_log_003.txt` 与 `Selfblox_log_004.txt` 修复 Wing It 全录截断与日志暴涨（`selfblox.lua` `VERSION` 由 `26.12.2.1.125` 升至 `26.12.2.2.126`）：
  - **解除 Wing It Remote 负载 120 字符截断**：`fmt()` 新增可选字符上限参数 `lim`（默认仍为 `120`），`plane` 的 `args()` 传入 `2000`，完整保留 `PlaneNet.Design:FireServer` 的机翼/油箱/尾翼 JSON 与 `CargoRemote:InvokeServer "flight", "save"` 嵌套存档表；
  - **补全机库自机与 `getgc` 气动/目录采集**：`scan()` 显式纳入 `Workspace.PlaneBuilderPlane`（`Folder` 形态，原仅扫 `Model` 时被跳过，标记为 `机库自机` 且 `mine = true`），`inspectPlane()` 忽略锚定零件质量（避免 `RemotePlanes` 出现 `质量:inf`）并优先取非锚定移动件作为参考位/速；`envSummary()` 增加 `ReplicatedStorage.FlowSim` / `WingBuilder` 子脚本名清单；`gcProbe()` 扩充 `tailarea`/`tiptwist`/`sweep`/`span`/`taper`/`flaptravel`/`incidence`/`tailplane`/`airbrake`/`altitude`/`tanks`/`controls`/`wings`/`chord`/`dihedral`/`engine`/`throttle`/`balance` 关键字、将键扫描上限从 `128` 放宽至 `512`，并支持数组型表首元素（`arr#N`）扫描；
  - **遏制 `ui dump` 在 `录明细` 下的 48 MB 重复刷盘**：`Selfblox_log_003/004.txt` 实测 `ui dump` 因 builder/HUD 子物件微调而重复吐出 76 次（每次 ~1.35 万行、累计约 103 万行）；现 `forLog` 模式下按 `{game.PlaceId}:{next(uiFound) ~= nil}` 去重，单局仅落盘一次完整 UI 清单，手点「诊断打包」仍输出全量清单。
- 将 `机`（`plane`）模块重写为 **Wing It 全录版**（`selfblox.lua` `VERSION` 由 `26.11.30.2.124` 升至 `26.12.2.1.125`）：
  - **全量网络收发默认开（`pspy`/`pwatch`/`pall` 默认 `true`）**：开面板即挂上 `__namecall`（`FireServer`/`InvokeServer`）与所有 `RemoteEvent`/`UnreliableRemoteEvent`（含 `ReplicatedStorage.PlaneNet.State` 等及动态 `DescendantAdded` 新增接口）监听，改用索引折叠表按 `(Remote, 目标/首参)` 折叠，避免高频多机交错封包冲爆 2000 组上限；
  - **Wing It 专属现场采集**：删除旧通用战机队伍猜测/涂装匹配/`Highlight`/未使用 `Teams` 服务，改为采集 `Workspace.RemotePlanes` 与座舱/机翼机体结构（零件数、总质量、位置、速度、属性、`ValueBase` 与零件直方图）、`Workspace`/`ReplicatedStorage`/`PlayerScripts`/`LocalPlayer` 目录与属性摘要、`PlayerGui.PlaneBuilderEdge` 等非图鉴实时读数，以及只读 `getgc` 气动/引擎/配置表采样（`pgc`，默认 `true`，`ownTbl` 防自扫）；
  - **同步更新 `README.md` 与 `fmt` 格式化**：`fmt` 支持 `Vector2` 与更深/更长 table/string 输出（`next` 遍历防元表陷阱），`README.md` 同步 `机` 行与 `pall`/`pspy`/`pwatch`/`pgc` 覆盖参数说明。

## 2026-11-30

- 修复 `moc` `root` / `cframe` 模式「松手后还有一段走路、不跟手不灵敏」（`selfblox.lua` `VERSION` 升至 `26.11.30.2.124`）：
  - **修复 `stick()` 俯视角掉速与松手拖尾**：将 `ControlModule:GetMoveVector()` 世界方向投影改为仅取水平面（`flat(cf.LookVector)` / `flat(cf.RightVector)`），消除相机俯视时速度被分进 `Y` 轴导致的慢半拍；死区收紧为 `STICK_DEAD = 0.05`，且已确认 `GetMoveVector()` 在当前游戏有效（`ctrlAlive`）时归零即直接返回零向量，不再回退读取 `Humanoid.MoveDirection` 的松手惯性拖尾；
  - **修复 `cframe` 物理滞后与松手放大**：在确认输入源会归零（`ctrlAlive` 或 `mdLive`）的游戏中，`cframe` 改为直接按 `md` 瞬时步进并抵消本帧物理偏移 `d`，起停与急转不再受 `Humanoid` 惯性滞后或松手减速段 `d > dt` 放大影响（仅输入源恒死/恒 1 的特殊游戏保留 `d` 门控兜底）；
  - **新增 `PostSimulation` 双写与 `0.25s` 停滑窗口**：`root` 与 `cframe` 在物理步前（`PreSimulation`）和物理步后（`PostSimulation`）协同钉死水平速度，松手后 `stopT`（`0.25s`）内持续掐掉 `Humanoid` 残留滑行速度，上车/重生亦重置 `lastPos` 基准。
- 更正上一条（`f3dada3`）错用旧记忆日期 `2026-11-22` / `26.11.22.2.122` 的错误，按 `+08:00` 实际日期更新 `selfblox.lua` `VERSION` 至 `26.11.30.1.123`（原 `## 2026-11-22` 黑历史保留不删）：
  - **对齐 `Sumicya/selfs` `6824a3f2961954d006ffb5b004cef46adb59691e`**：更新 `README.md` 末行规范指针至 `6824a3f`，修正 `tools/blindspots.json` 中 `§10` 条目引用，并收敛 `sibs` 与 `log` 状态机及读盘重复逻辑（`selfblox.lua` 行数由 `2314` 减至 `2274`，消除 `syncVehicle` 每帧临时表分配与 `cfly`/`driveStep` 重复 `F.brake` 分支）；
  - **真机日志核验（`Selfblox_log_00.txt` + `Selfblox_log_01-2.txt`）**：`Selfblox_log_01-2.txt` 末尾 `26.11.22.1.121` 会话（`2026-11-29 04:45:47`–`04:46:13`，`13` 轮 `#0..#12`）实证 `uiSig` + `grab` 签名去重与 `plane` 增量输出生效——开着 `录明细` 连续 `#1..#8` 零重复刷屏，全会话仅 `1.37 MB`（注：该样本仍为 `26.11.22.1.121` 录制，尚未包含 `25MB切片` 与 `倒车解除急刹`）。

## 2026-11-22

- 重构 `sibs` 驾驶状态机与 `log` 25MB 自动分片（`selfblox.lua` `VERSION` 升至 `26.11.22.2.122`）：
  - **修复「倒车无法触发解除急刹」并重构 `carTick`**：将 `carTick` 拆分为 `syncVehicle`、`flyStep`、`steerStep`、`driveStep` 与共享 `aimRay`；`driveStep` 改用边沿就绪状态 `brakeArmed`，油门（`acc`）与倒车（`dec` / 负 `Throttle`）均可触发 `W.brake(false)` 并当帧直通驱动（`cfly` 飞车模式同步解除），避免按住踏板点下急刹立刻自消、也解决倒车一直锁死急刹的问题；
  - **新增 25MB 自动切片（`logslice`，默认开）**：`log` 新增持久化开关 `25MB切片`（`logslice`，`def = true`），当 `logmax == 0` 时自动按 `SLICE_KB = 24000`（`24,576,000` B，严格低于 25MB/25MiB 上传上限）将已满日志按序归档为 `Selfblox_log_001.txt`、`Selfblox_log_002.txt`…（启动若检测到存量超限 `Selfblox_log.txt` 亦自动按行切分后再续写，无需删旧 `Selfblox.json`）；
  - **公共判定收敛与静态清理**：将重复的人物判定 `isChar` 提至公共区供 `gun`/`sibs`/`aim` 共用，重命名 `moc` 内部 `body()` 为 `charBody()` 消除对 UI `body` 的遮蔽，并补齐 `flat`/`hint`/`pierceCast`/`setWall`/`part` 的显式返回与 `; break` 语法清理。
- 基于真机 28 MB 分片日志（`Selfblox_log_00.txt` + `Selfblox_log_01.txt`，`26.11.21.2.120` @ `place=3678761576`）修复 4 项实测问题（`selfblox.lua` `VERSION` 升至 `26.11.22.1.121`）：
  - **消除 `ui` 明细 16 MB / 58s 刷屏**：`uiProbe()` 新增去坐标结构签名 `uiSig`（`#inv:#uiFound:Parent/Name:Class`），`uiTxt()` 与 `ui` `DUMP(forLog)` 按 `uiSig` 去重，界面 1px 动画或叠层抖动不再重复写入 10129 行 `ui dump` 与 16 KB `moc` 行内清单（手动「诊断打包」仍完整输出）；
  - **消除 `grab` 明细 5.68 MB 刷屏**：`grabLines(forLog)` 签名移除走动时进出扫描半径的锚定地形总数 `nA`，未启用抓取时仅以 `nL > 0` 判变化，避免飞行弹丸与树丛进出每 0.2s 重刷 900 行；
  - **修复 `gun` `getgc` 自扫与误匹配**：登记自家表 `ownTbl`（`O`/`saved`/`F`/`S`/`W`/`FEATURES`/`ACTIVE`/`DUMP`/`ncHandlers`/`gun` 内部表）跳过 `S.ammo = 999` 自扫假命中；`isAmmoName` 排除 `NoAmmo`（`AK_BAD`）等非弹量字段；`getgc` 扫描改用原始 `next` + `isAmmoName` + `table.isfrozen` 守卫（键数上限放宽至 128），覆盖带元表的武器实例表与 `clip`/`magazine`/`cartridge` 键；
  - **修复 `gun` `fields` 计数单调泄漏**：新增 `countFields()` 在 `scan()` 与 `refill()` 清理失效对象后按存活数重算 `stat.fields`，消除字段数随重生/切枪从 2 虚增到 69 的问题。

## 2026-11-21

- 基于真机样本（`place=78884249003161` `GUN` 报告：`fields=9`、`rays=11896`、`pierced=888`）补强 `gun` 检测口径（`selfblox.lua` `VERSION` 升至 `26.11.21.2.120`）：
  - `gunLines()` 的 `tbl` 记录补充打印当前实时值 `o[k]`（`tbl <k> = <cur> (原 <orig>)`），消除此前只打印初始快照无法判断内存值是否被游戏写回的问题；
  - `pierceCast` 新增 `wallHits`（穿墙后命中角色）、`misses`（穿透耗尽或无命中）与 `inc`（白名单射线直通）三项计数，并输出到 `gunLines()`、`gun_status` 与 `pageInfos()`。
- 统一检测与日志录入口径，新增「录明细」开关并支持全部模块长时录制（`selfblox.lua` `VERSION` 升至 `26.11.21.1.119`）：
  - 全仓检测与报告统一收口到两条产物：`Selfblox_log.txt`（持续追加时间线，设上限时轮转备份 `Selfblox_log.prev.txt`）与 `selfblox_dump.txt`（统一快照），删去分散的 `gun_debug.txt` / `plane_debug.txt` 各自写盘与剪贴板重复实现，移除各模块内层 `==== ... ====` 头；
  - 将 `plane`（`机`）正式接入统一 `DUMP` 注册表（`planeLines(forLog)`），缓冲区上限扩至 `2000` 组，「自动 5s」只重扫不覆写独立文件，「写报告」与 `gun`「探针报告」统一触发 `dumpNow()`；
  - 在 `log`（`志`）新增可持久化开关 `录明细`（`logdetail`，`save = "logdetail"`）与持久化 `录制`（`rec`，`save = "rec"`），`logmax` 默认改为 `0`（不限上限长时追加，重载不清空旧日志），`logTick()` 在开启 `录明细` 时按变化/增量写入全部模块 `DUMP`（`plane` 仅吐增量 Remote 记录，`grab` 数量或配置不变不刷 32KB 重复距离表，配置不变不重复写 JSON）；
  - 同步更新 `README.md`、`tools/blindspots.json` 与 `.gitignore`。
- 修正 `README.md` 与 `selfblox.lua` 注释中的脚本拉取地址（原话「那他妈就是你readme的问题 检讨2篇」）：由于本分支 `arena/e2985d6c-selfblox` 按要求尚未合入 `main`，原 `/HEAD/selfblox.lua` 地址会拉回 `2026-10-15` 的旧版 `e4b24fd`；现已将 `README.md`（整份重写）与 `selfblox.lua` 头部用法行改为直接指向 `arena/e2985d6c-selfblox/selfblox.lua`，并在回复中当面补交 2 篇万字检讨（仅文档与注释口径修正，脚本 `VERSION` 保持 `26.11.16.1.118`）。
- 对齐 `Sumicya/selfs` PR #15 最新生效提交 `ccb9aebad23519b2a0d5ae597d349c7eda822092`：
  - `tools/deadscan.py` 新增仓库根目录（`.`）及越界路径拦截（§12 `path` 可指目录但不许指仓根）与 Markdown 相对链接（死引用）检查，并将 `num`/`key` 注册纳入 `save()` 配对校验；
  - 重整 `README.md` 满足 §19 四大节结构（`是什么`/`从哪下`/`怎么装`/`怎么删`，将必要限制与许可证并入「是什么」下级），清除「志」行中文分号（`ste80` 禁分号），并将末行规范指针更新至 `ccb9aebad23519b2a0d5ae597d349c7eda822092`；
  - 其余文件（`selfblox.lua`、`tools/blindspots.json`、`LICENSE`、`.gitignore`）未动；按 §16 本轮为纯文档与检查工具对齐，脚本 `VERSION` 保持 `26.11.16.1.118`。

## 2026-11-16

- 按主人裁决合并两条分叉工作：以 PR #6（`arena/2a114e80-selfblox` @ `89d6a02`，106 提交）表驱动主线为底，合入 `arena/708dd342-selfblox`（`c63a1bf`）工作，不保留 `brick`（砖页）。
- 在 `selfblox.lua` 表驱动注册表中新增 `gun`（枪页：`ginf` 无限子弹 + `gwall` 子弹穿墙 + 重扫字段 + `gun_debug.txt` 探针报告 + `DUMP` 注册）；提升共享 `__namecall` 钩子（`ncAdd`/`ncDel`）与公共辅助（`hint`/`idx`/`fmt`），让 `gun` 与 `plane` 共用同一元方法钩子不再互相覆盖；将 `sibs` 准星射线改为点调用（`workspace.Raycast`）避免被 `gun` 钩子改写并补充相机为空保护；补齐 `hold` 多指 `InputObject` 配对、`WindowFocusReleased` 释放与按下回调 `pcall`；补齐 `log`/`plane`/`dumpNow` 的文件读写与剪贴板 `pcall` 守卫；清理 `aim` 未使用局部变量与 `BUILT` 赋值警告；脚本内 `VERSION` 更新为 `26.11.16.1.118`。
- 删除 `.github/workflows/pr-check.yml`（冗余 PR 检查工作流，符合 `Sumicya/selfs` §14/§18 要求）。
- 引入 `tools/deadscan.py` 并修复其对 Luau 反引号插值字符串的词法剥离（解决 `--` 在反引号内被误判为注释导致截断后续代码的问题），同时检查 Python 未使用 `import`、只写不读配置键，并校验新增的 `tools/blindspots.json`（按 `Sumicya/selfs` §12 分三类记录 `有意排除`/`延期未审`/`待答问题` 与剩余限制）。
- 按 `Sumicya/selfs` PR #15 `8a68a96` 重整 `README.md`（聚焦是什么/从哪下/怎么装/怎么删 + 必要限制 + GPL-3.0 + `/storage/emulated/0/Download` 完整路径 + 最新规范指针，移除版本号与构建流程段落）。
- 验证：官方 Luau 0.747 `luau-compile` 编译通过、`luau-analyze` 无未使用变量/赋值失衡告警、`python3 tools/deadscan.py` 退出码 0（且在 `/tmp` 构造反例可正确报红退出码 1）；Android Delta 与 Roblox 真机运行时行为未验证。
- 对齐 `Sumicya/selfs` `30ddbc3` 新 §12：将 `tools/blindspots.json` 键名与字段统一为 `excluded`/`deferred`/`open_questions` 及 `path`/`why`/`limit`，更新 `tools/deadscan.py` 校验三类非空、真实存在路径及两栏字段，更新 `README.md` 规范指针至 `30ddbc3`，并按主人指示关闭 PR #6（不合并）与删除前分支 `arena/2a114e80-selfblox`、`arena/708dd342-selfblox`。

## 2026-11-08（来自 `arena/708dd342-selfblox`）

- 新增 `gun` 模块（枪页）：无限子弹（Tool/leaderstats 弹药 Value/属性自动回填 + `getgc` 配置表深改，关闭还原）；子弹穿墙（共享 `__namecall` 钩子拦 `workspace.Raycast`，排除列表续射至角色，白名单射线与 Include 语义不改，`checkcaller` 滤执行器自身调用，内部点调用防递归）；探针报告 `gun_debug.txt` + 剪贴板。新键 `ammo`(999)、`pierce`(16)。
- `plane` 发侦听改用共享 `__namecall` 钩子（`ncAdd`/`ncDel`），修复与 gun 钩子互相覆盖/卸载错还原的问题；`fmt`/`args`/`push`/`hint` 提升为公共函数。
- `hold` 按钮按 InputObject 配对释放，多指不再互相串；窗口失焦兜底释放；按下回调加 pcall。
- 载具滑条转向按实际尺寸计算并钳位，替换写死的 82；无 `UIDragDetector` 的老客户端不显示死滑条。
- sibs 探地/准星射线改点调用，不被 gun 穿墙钩子改写。
- 新增 `tools/deadscan.py`；补 GPL-3.0 LICENSE。

## 2026-10-31（来自 `arena/2a114e80-selfblox`）

- 补充项目变更记录与脚本修改说明，明确版本手动计数和验证边界。
- 统一 GPL-3.0 许可证全文，与 Qself 版本一致。

## 2026-10-26（来自 `arena/2a114e80-selfblox`）

- 新增「弹」页：以可调的转向速率、视角、距离和提前量追踪实体弹丸。
- 继承单文件脚本版本及其 GPL-3.0 许可证。
- 移除假引擎自检、临时驱动与旧图；版本序号改为随功能交付手动计数。

## 历史（自早期 `README.md` 迁入）

- 生命周期修复：卸载时释放长按输入；提示延时回调检查卸载状态；相机初始化允许暂时缺失。
- 任务清理：刷砖循环使用 generation token 防止开关快速切换造成重入，并在异常后执行清理；旧循环不会覆盖新循环状态。
- 状态恢复：速度与跳跃独立恢复；夜视只恢复原先记录的 Atmosphere 实例。
- 侦察与 IO：自动扫描不再每 5 秒自动写报告；Remote 监听按差异更新；配置与报告文件写入增加错误处理。
- 文档：修正 `carclip` 默认值说明。
- v11 → v12 砍掉的：7 个文件 → 1 个；每文件自带的配置/拖拽/输入样板全删，UI 拖拽用原生 `UIDragDetector`；sibs 的自动锁车/所有权嗅探/车辆列表/学习缓存 → 只剩「坐着」和「准星换车」；各种人为上限（换车距离、扫描数量、飞行防穿减速、转向门槛、速度地板）全没了，参数随便填；键盘/手柄输入路径（纯触屏）；日志归档、KITCFG2 配置格式、v10 迁移；引擎音调、边缘计数、Drawing 库 ESP。
