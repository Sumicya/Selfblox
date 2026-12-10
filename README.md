# Selfblox

单文件、单面板、九个模块的 Roblox 执行器脚本，面向安卓 Delta 纯触屏操作。

## 是什么

独立运行的单文件脚本提供九个模块页签，全部配置支持执行前通过 `_G.SB` 覆盖（优先级：`_G.SB` > `Selfblox.json` > 默认值）。

### 模块

| 页签 | 模块 | 内容 |
|---|---|---|
| 动 | `moc` | 速度（`root` / `walk` / `cframe`）、飞行、高跳、旋转、无限跳、穿墙、夜视、秒互动（普通 / 强制）与秒互动距离 |
| 枪 | `gun` | 无限子弹（自动回填手持与背包 Tool 及 `leaderstats` 弹药，支持 `getgc` 深改配置表并在关闭时还原）、子弹穿墙（共享 `__namecall` 钩子拦 `workspace.Raycast` 续射至角色，不改白名单射线）；「探针报告」在志页 |
| 车 | `sibs` | 上车即控，未上车对准载具按「换车」准星锁定（拒绝地图与超大装配体），进游戏或下车自动绑最近空座位，提供加速、抓地、转向、定速、穿墙（保留轮胎碰撞）、全穿、飞车、翻转、常亮灯、按住闪灯、喇叭与底部滑条转向 |
| 漂 | `drift` | 人物 `VectorForce` 持续前推，自动读取当前朝向 |
| 显 | `hud` | 顶部数据条（延迟、帧率、内存、时间、人数、坐标）、速度箭头与玩家 ESP（原生 `Highlight` 与名牌距离） |
| 志 | `log` | 配置与全部模块状态持续追加 `Selfblox_log.txt`（默认开启 `25MB切片` 按 `24000KB` 自动切分为 `Selfblox_log_001.txt`、`Selfblox_log_002.txt` 等），提供「录明细」开关将全部检测细节增量记入日志，「写报告」先重扫再把统一快照写入 `selfblox_dump.txt` 并复制剪贴板（145 起报告按钮只剩这一个，原来「诊断打包」「探针报告」也是同一件事）；录制相关的控件全在这一页：机页的「重扫」「发侦听」「收侦听」「全录」「抓GC表」「自动 5s」「清空记录」，武器段的「武器诊断」「探针」 |
| 机 | `plane` | 针对 Wing It 的全量侦察与录制（录制相关的控件都在志页）：默认开启全量 Remote 收发侦听（按 Remote+目标折叠，动态新增自动挂载）、识别 `RemotePlanes` 与机库/飞行机体（质量/零件直方图/属性）、提取 `PlaneBuilderEdge` 等界面实时读数与只读 `getgc` 气动/配置表，接入 `Selfblox_log.txt` 与 `selfblox_dump.txt`；另提供飞行增强（推力 / 按住加速 / 左滚 / 右滚 / 响应 / 按住改平）与无限油，直接改模拟器正在用的飞行状态表、气动表与油箱表，不发包；页内最后一段是武器：无限导弹 / 无限子弹 / 无限炸弹三个分开关与「无限武器」总开关（都不存盘，默认关），认出自己发出去的设计表后每帧把对应武器的 `lostMask` 清回「没丢」（带 `missile` 的机身段拉回起飞时的 `missiles`），另有「补弹」（`PlaneNet.Rearm`）按钮；「探针」（把 GC 里带弹药键的表打进日志）和「武器诊断」开关（开一炮前后各拍一张快照，把变了的表写进探针输出）在志页。135 起：三个开关任意一个开着、且游戏存档没说在地面时，每 3 秒调一次游戏自己的 `PlaneNet.Rearm`（0 个参数；134 真机日志里游戏自己就是这么调的），不靠本地表。133 / 134 真机上三个开关全开、丢了 2 颗炸弹 14 发火箭，脚本一次都没写（`写 0`）；自动补弹服务器认不认未验证；「飞机不损坏」开关（钩住 `Damage` 模块里往零件上记损坏的函数 + 我的飞机零件不参与命中查询） |
| 抓 | `grab` | 按范围三档（散件 / 带属性 / 全部）与推法三档（自动 / 只写速度 / 只搬位）拉近周边部件，批量触发启用中的 `ProximityPrompt` 并按关键字点击界面按钮 |
| 弹 | `aim` | 对刚生成的实体弹丸做方向偏转追踪，支持转向速率、视角锥、射程、同时追踪数量、寿命、最低速度、生成半径、提前量、目标部位与队友过滤 |

### 覆盖参数

```lua
_G.SB = { spd = 60, flyspd = 120, hornkey = "H", only = { "moc", "gun", "sibs" } }
```

| 键 | 默认 | 说明 |
|---|---|---|
| `only` | 全部 | 只装指定模块：`moc` `gun` `sibs` `drift` `hud` `log` `plane` `grab` `aim` |
| `spd` / `spdmode` | 16 / `root` | 速度值 / 模式 `root` `walk` `cframe` |
| `joyside` | `left` | 速度页「松手即停」按屏幕哪一侧的手指判松手：`left` 左半屏 / `right` 右半屏 / `off` 关（退回等游戏自己的输入归零） |
| `flyspd` `jump` `spin` `promptdist` | 50 50 50 1000 | 飞行速度 / 跳力 / 转速（负数反向）/ 秒互动距离 |
| `ammo` `pierce` | 999 16 | 弹药回填值 / 单发最多穿透次数 |
| `acc` `grip` `turn` `carfly` | 500 5 2.2 60 | 车：加速度 / 抓地 / 转向速率 / 飞车速度 |
| `turncap` `carmaxstuds` | 1 150 | 转向随速度放大上限（0–5）/ 准星锁车最大装配体尺寸（格） |
| `carauto` `carswap` | true true | 自动绑最近空载具座位 / 锁到锚定件时改绑附近最重自由件 |
| `carclip` `carclipall` `hornkey` | false false `H` | 车穿墙 / 车全穿 / 喇叭键 |
| `dacc` `drift` | 5 true | 漂移推进加速度 / 开关 |
| `stats` `arrow` `esp` | true | 数据条 / 速度箭头 / 玩家 ESP |
| `clock` | `12` | 时钟制式（填 `24` 切 24 小时制） |
| `logint` `logmax` | 2 0 | 日志间隔秒 / 自定义切片上限 KB（`0` 时按 `logslice` 自动按 `24000KB` 切片） |
| `rec` `logdetail` `logslice` | false false true | 持续录制开关 / 录明细开关 / 25MB 自动切片开关 |
| `pall` `pspy` `pwatch` `pgc` | true true true true | 志页（Wing It Remote 录制）：全录 Remote / 发侦听 / 收侦听 / 抓 GC 气动表 |
| `pthrust` `presp` `proll` | 200 1.5 90 | 飞机页：力度（格/秒，上限 3000，不看油门：按住加速每秒多走 / 减速每秒少走 / 左右移每秒横着走多少格）/ 响应倍率（1–1.9）/ 滚速（°/秒，5–720） |
| `gradius` `gspeed` `gscan` | 40 60 300 | 抓取半径 / 拉力 / 诊断扫描半径 |
| `grange` `gmode` `gkey` | `loose` `auto` 空 | 抓取范围 `loose` `attr` `all` / 推法 `auto` `vel` `frame` / 点按钮关键字 |
| `bhome` `bteam` `bpart` | false true `core` | 弹丸追踪开关 / 忽略队友 / 瞄 `core` 身体或 `head` 头 |
| `bturn` `bfov` `brange` `bmax` | 90 60 500 3 | 每秒转向角 / 视角锥 / 最远距 / 同时追几颗 |
| `blife` `bspdmin` `bradius` `blead` | 2 10 300 0.5 | 最长追几秒 / 最低弹速 / 认弹半径 / 提前量（0–1） |

### 必要限制

- 目标环境为安卓 Delta 最新版，依赖 `hookmetamethod`、`newcclosure`、`getnamecallmethod`、`UIDragDetector` 与原生 `Highlight`。缺失 `gethui`、`isfile`、`writefile` 时自动退回 `CoreGui` 并跳过存盘。
- 仅提供触屏界面，不含键盘或手柄路径。
- `gun` 子弹穿墙与 `plane` 发侦听共用单一 `__namecall` 钩子，最后一个模块关闭后才还原原元方法。`gun` 的 `getgc` 深改依赖执行器提供 `getgc`，缺失时只回填 Value 与属性。
- 服务端权威弹药或服务端判定命中的游戏中，本地弹药回填、射线穿墙与弹丸速度改写不会改变服务端裁决。射线武器没有实体弹丸，需开启「录明细」长时录制或打包 `selfblox_dump.txt` 定向分析。
- 速度页的「松手即停」数的是屏幕上的手指（`UserInputService` 的 `TouchStarted` / `TouchMoved` / `TouchEnded` 三个信号，摇杆那一侧没有手指就算松手），不依赖游戏的输入会不会归零 —— 这个游戏里 `Humanoid.MoveDirection` 永不归零、`ControlModule:GetMoveVector()` 恒为 0（两份真机日志），旧版只能等游戏自己的位移门。松手后最多钉 1.5 秒：每帧在物理步之前把 `Humanoid:Move` 清零，并停止推位置 / 速度；最近一次输入是键盘或手柄时改回旧路。`joyside` 选哪一侧（默认左；游戏的摇杆在右半屏就选「右摇杆」；选「关」完全走旧路）。没有上真机。
- 飞机页最后一段「武器」的「无限」是照设计表里的 `lostMask` 写的：Wing It 的挂载武器记在设计表 `radials[]` 上（`kind` = `missile` / `gun` / `gunpod` / `bomb`，`symmetry` 是装了几个，`lostMask` 是哪几个已经没了的位掩码；机身段里还能带 `missile` + `missiles` 计数）。脚本用 `__namecall` 钩子记下自己发出去的 `Design`（起飞那一刻），在 `getgc(true)` 里按挂点的 `kind` / `size` / `uid` 找同一份表（8 秒最多扫一遍），开关开着时每帧把对应武器的 `lostMask` 清掉、带 `missile` 的机身段拉回起飞时的 `missiles`。133 真机（`26.12.4.6.133`，`selfblox_dump.txt` + `Selfblox_log-7.txt`）第一次给出了反证：三个开关全开，`设计=已认`，钉住 1 张表；10:02 丢了 2 颗炸弹、14 发火箭，界面上的弹药数从 2 变 1、14 变 4，脚本的写入计数始终是 `写 0` —— 钉住的那张设计表上根本没出现 `lostMask`。同一份日志里别人的设计表 `radials[].lostMask` 照旧有（GigaSigma 的导弹全是 3），所以「自己这份」的弹药状态要么不在这张表上，要么不是 `lostMask` 这个字段。134 因此加了「武器诊断」：打开时给 GC 里每张表拍一条指纹，自己开一炮（`Weapons:FireServer` 的首参是 `bomb` / `rockets` / `launch` / `trigger` 等）0.4 秒后再拍一遍，把变了的表按可疑程度列出来（新增 / 消失 / 布尔 / 字符串 / 整数；带武器字样的表连小数也列），同时记下 `PlaneNet.Rearm` 的调用参数；结果写进探针输出（`weap` dump），用「诊断打包」或开着「录明细」的日志取回。火箭巢（`kind=rocketpod`）从 134 起算在「无限子弹」里。开关不存盘，每次启动默认关。「武器诊断」和「探针」是录制件，139 起控件在志页。134 真机（`26.12.4.7.134`，`Selfblox_log-8.txt` 07:20:09–07:22:31，110 轮，0 条报错）能加载、能跑，但「武器诊断」两次都没拍到可用的东西：第一次快照拍到 39218 张表（带武器字样 33 张、飞机属性 655 条），2 分钟内没开火，过期；第二次 `getgc` 返回 0 张表，之后那一炮的 B 报告「变了 0 张表」是拿空快照比的，没有意义。135 因此加了两件事：① 自动补弹 —— 三个开关任意一个开着、且游戏存档没说在地面（`CargoRemote:InvokeServer("flight","save",…)` 里的 `airborne` 不是 `false`；没见过存档当作在天上）时，每 3 秒调一次 `PlaneNet.Rearm:InvokeServer()`，状态行末尾的 `补N` 是调过的次数，`weap` dump 头里带上次返回；诊断开着时不补，免得两张快照之间混进一次补弹。真机 dump 里飞机的座位没有乘员，所以不拿座位判断在不在飞机上。② 诊断不再因为 `getgc` 给空表就作废：一次拍不到就换参数再试（`true` / `true` / `false`），三次都是空表则开关留着、每 2 秒重拍；`getgc` 给的原始条数、指纹失败数和原因都写进探针输出。136 把诊断改成分帧（135 真机上一开就卡死）：开关只登记，下一帧才调一次 `getgc`，指纹每帧最多 256 张表、每张表最多走 3000 条（子表 80 条），一帧不到 5 毫秒就收工；两次 `getgc` 至少隔 2 秒，给空表就每 2 秒换参数（`true` / `false`）重试，4 次都空则 A 报警并弹回关、B 丢掉 A 等 2 秒重拍；快照 A 拍完提示开一炮，开火后 0.4 秒拍 B（这期间开关被关过 / 重开过就作废，排队迟到也一样），B 报告出来开关自己灭，2 分钟没开火快照丢掉；快照同时记下飞机零件的属性（`GetAttributes`），B 报告里列出开火前后变了的属性；状态行带进度（`诊断A 等 getgc` / `诊断A 120/39218` / `诊断: 等开炮`）。
- 140 起「无限武器」不再只靠设计表的 `lostMask`（139 真机日志里 B 快照扫到 60,945/150,000 就卡住没出报告，日志 2–9 里也搜不到弹药表字段）：对应开关开着时，每次 `Weapons:FireServer` 顺着调用栈翻游戏函数的上值，找「两炮之间掉过的整数」当弹药计数 —— 叶子自己的名字像弹药数（`count` / `ammo` / `left` / `rounds` / `missiles` / `bombs` / `rockets` … 或自己飞机的武器名；`bombCount` / `ammo_left` 拆成词再认）掉一次就认，说不上来的要掉两次且最大值跟界面上同类武器见过的最大数一样，没开火却自己变了的永不录用；认准的每帧拉回最大值（最多 64 个）。界面上的 `Item_<kind>:<size>.Count` 当裁判：数字低于见过的最大数、连着 2 秒没回来，就把游戏自己的 `PlaneNet.Weapons.OnClientEvent` 连接按 `("rearmed", me.UserId, true)` 重放一遍（`getconnections`；4 次没反应就停）；走不通才每 5 秒调一次 `PlaneNet.Rearm:InvokeServer()`。「武器诊断」的 B 快照只查便宜指纹变了 / 新出现 / 指纹说不清又带武器字样的表（指纹带 3 层、分帧过）。没有上真机。
- 142 起再加一条「按形状找弹药表」（141 真机 `selfblox_dump-4.txt`：三个开关全开、开了 2 发导弹 + 2 次机炮，140 那套「顺着调用栈翻上值」一个都没认出来，`钉0 拉回0`；武器诊断 B 拍到了游戏自己的弹药表 —— 导弹 `{ left, most, name, next }`、机炮 `{ firing, most, name, left }`、炸弹 `{ bay, level, position, shown, kind, stack, slot }`，都是开火之后才出现的表，不在开火函数的上值里）：跟着 8 秒一次的那份 `getgc` 名单分帧过一遍（一帧最多 6000 张 / 4 毫秒），形状对的表收成候选、平时记着值；只有「自己刚开了一炮的 0.4 秒里掉下来」的候选才钉 —— `left` 拉回 `most`（掉一次就钉），`stack` 拉回见过的最大值（要掉两次才钉）；钉住的每帧拉回。钉住之后还在窗口外自己往下掉的（冷却条 / 计时器）记一次过，两次就永不录用。形状那边钉住了就不再调服务器的 `PlaneNet.Rearm`；服务器连着 3 次没给补（返回 nil 或 `wanted = 0`）改成 60 秒一次。状态行 / dump / 武器诊断 A、B 报告里都带 `形N 形钉N 形拉N` 和每张候选的当前值。没有上真机。
- 143 起针对「开了无限，数量还是掉」再改三处：① 形状表上的名字是自己这架飞机挂的武器（设计表 `radials[]` 里的 `size` / `kind`，如 `lau68` / `mk84`）时掉一次就钉，不用等第二次；② 自己刚开过炮之后最多每 4 秒补拍一份新的 `getgc` 名单 —— 141 真机里那三张弹药表都是开火那一刻才建出来的，原来 8 秒一轮的扫描赶不上 0.4 秒的窗口；③ `PlaneFlightHud/Weapons` 那一行文字里的数字当第二个裁判（141 真机 dump 里整个界面只有这一行写着弹药数，没有 `PlaneFlightFan` / `Item_*.Count`）：按自己设计表里的挂点种类归到对应开关，数字低于见过的最大值、连着 2 秒没回来就重放游戏自己的 `rearmed` 处理。dump 里多两行 `界面行` / `界面行数字`。143 已上真机（2026-12-10）：四个武器开关全关，这三处都没验证到；143 加的「重放补弹」按钮已在 144 并进「补弹」（见下一条）。
- 144 起飞机页只剩一个「补弹」按钮（143 时「补弹」和「重放补弹」并排，两个都是「把弹药补回来」）：按一下先重放游戏自己的 `rearmed` 处理（客户端，立刻），再问一次服务器 `PlaneNet.Rearm`；执行器没有 `getconnections` 或 `PlaneNet.Weapons` 不在时只走服务器那一步。「调游戏自己的 Rearm」这段代码原来有两份（按钮的 `rearm` 和自动补弹的 `autoRearm`），现在合成 `rearmNow(manual)` 一份。手动按的不动自动那条路的计数：不会因为连按几下调出「重放补弹没反应，不再重放」或「服务器补弹没反应，改成 60 秒一次」。
- 车、漂移与飞机侦察依赖目标游戏的座位、`Root` 命名与 Remote 结构。车「穿墙」仅按零件名识别轮子，全车未匹配到轮名时退回保留最低处碰撞块。
- 飞机页的飞行增强与无限油改的是模拟器正在用的表，不发包。存档那一刻按值在 `getgc` 里找（`getgc(false)` 与 `getgc(true)` 两份都扫、按身份去重，结论行分开写两份列表各自的表数），分三类认：位置表（位置或时钟对得上存档，线速度 / 角速度 / 姿态再逐项对）、运动表（位置对不上但速度 + 姿态对得上）、气动表（`p q r alpha beta bank heading speed` 八个键至少五个，且时钟、还有高度 / 速度 / xz 之一对得上存档，才算本机的）；带 `aim` / `eye` / `targets` 的相机表认了也不写；找到的表要等它的值自己动起来才认领（拷贝不会），换飞机后跟存档对不上的活表在下次存档时丢掉重找。「力度 格/秒」（默认 200，上限 3000，不看油门）配四个按住钮：「▲ 加速」沿当前速度方向每秒多走这么多格，「▼ 减速」按同一力度往回挪（每帧最多减掉九成的路程，不倒着飞；两个一起按等于不动），「◀ 左移 / ▶ 右移」沿机体的右方向横着走。136 起这四个钮直接挪位置表里的位置（位置键和姿态 CFrame 一起挪，两边对得上），同时照旧写速度（先读后写，减速减到 0 为止）和气动表的 `speed` —— 135 真机上只写速度飞机不动：速度是模拟器算出来的输出，位置没变飞机就没动。只有位置、没有速度键的表也能挪（方向取不到速度时用机头方向）。「↺ 左滚 / ↻ 右滚」按住绕机头轴转（滚速 5–720°/秒，默认 90），同时写姿态和气动表的 `bank`（`bank` 的符号和单位按存档姿态实测校准）；响应放大模拟器每步加的角速度（`omega`、`p q r`，或值等于存档 `w` 相反数的那个 Vector3）；无限油按结构认油箱：GC 里一张表同时有 `liquid` 和 `liquidCapacity` 就是油箱表，`liquid` 对得上存档里某个油箱的余量（存档舍到两位小数）、或表的 `key` 是存档里的油箱名（空油箱只能靠名字），才算本机的，认上的各自钉到自己的 `liquidCapacity`（氧化剂钉到 `oxidiserCapacity`）；登记项 `{g 余量, k 比例, n 名字, t 油箱表}` 指向已认领的油箱表时 `g` 钉到容量、`k` 钉到 1。存档里油箱的第二个数是氧化剂存量，不是容量，不再拿来认油箱。真机 `26.12.4.1.128` 的结论：无限油有效（油箱一直满着，质量不降）；推力、响应、改平写的位置 / 速度 / 姿态表是模拟器的输出，每帧被游戏覆盖，所以当时没有效果 —— 这一版加写了气动表，但气动表是不是输入要等真机验证；135 真机上只写速度飞机不动，136 改成直接挪位置，挪了位置飞机会不会跟着走、会不会被服务端判异常，同样要等真机验证。真机 `26.12.4.2.129`（换了一架 `Trainer copy`）的结论：无限油没生效 —— 那架飞机的油箱在存档里是 `section:4={14716.93, 0}`、`wing:2={170.44, 0}`，第二个数是 0，上一版拿它当容量，整架飞机没有一个油箱算数，连扫描都没触发，油照烧；这一版改成按结构认。另外那次是在起飞前按的按钮，那时还没有第一次存档，所以一次都没扫；现在按过任何飞行按钮（哪怕已经松开），下一次存档（最多 5 秒）也会把活表找好，没认领时按下会提示要等。地面（`airborne=false`）不推不滚不挪。138 起：只开无限油时不再每帧跑飞行那一段（不读活表、不做坡度校准），油每 6 帧补一次；开着飞行钮时照旧每帧补。开关和按住钮不存盘，每次启动默认关（「无限油」默认开）。游戏换了表结构、活表不在 `getgc` 里、或服务端校验油量与速度时，这些不生效或被服务端拒绝。
- 143 起无限油改成分帧认领、不再退避：GC 名单分帧过（一帧最多 24000 个对象 / 3 毫秒），同时有 `liquid` + `liquidCapacity` 的表和登记项 `{g, k, n, t}` 收成候选（弱键，游戏把表换掉就自己没了）；每次存档在候选里按数值认一次（几百张表，不卡），走完一遍也立刻认一次。原来「有油箱没认上就退避（5 → 185 秒）」没了：认不上下次存档再来。油每帧都补（原来只开无限油时 6 帧一次）。另加一个默认关着的实验开关「真·不扣油」：把钉住的油箱表的油量字段接管过来（给表挂元表，往小里写就丢掉，往大里写照收），关掉或清档时还原；表自己带元表或被冻结的不碰。dump 的飞行增强那行多 `真不扣=`、`油箱表 N张 认N 托N`。143 已上真机（2026-12-10）：飞机停在机库里没起飞，`活表=0张`、`油箱表 40张 认302 托31` —— 起飞后认得对不对还没验证。
- 飞机页的「飞机不损坏」是两层，都只在开关开着时生效：① 把 RS 里 `Damage` 模块中名字带「让零件坏掉」意思的函数（`hit` / `damage` / `burn` / `blast` / `explode` …）跳过不调 —— 有 `hookfunction` 就连函数本体一起换（别的模块先存下来的引用也算数），否则只换模块表里的字段，子表、工厂函数返回的对象、对象元表 `__index` 里的方法都算；查询 / 初始化 / 每帧维护 / 给界面看的名字照常放行，第一个参数是别人飞机零件的调用也放行（别人的飞机照样冒烟掉件）。② 存档说在天上时把我的飞机零件 `CanQuery` 关掉，射线和范围查询打不到它，落地或进机库还原。故意不拦名字带 `crash` / `wreck` / `touch` 的函数（游戏自己的坠毁流程，拦了会卡在「已判坠毁但没变残骸」），所以撞地还是会坠毁。装了哪些函数、拦下 / 放行了哪些调用都记在 dump 的「飞机不损坏」几行里。136 的真机 dump 只有界面上的损坏提示和 Remote 流量，模块里的函数名是按意思猜的，没上真机。
- 143 起「飞机不损坏」只拦自己这架飞机：第一个参数是表（141 真机 `hit` 传的就是游戏的「机架」表，原来任何不是 Instance 的首参都当成自己的）时，看表里指着的零件是谁的、`owner` / `userId` / `ownerId` / `player` 是不是我 —— 认得出是别人飞机的就放行；挂架上的弹药模型（名字带 `bomb` / `missile` / `rocket` / `torpedo` / `warhead` 的零件和它们的子件）不再关 `CanQuery`，游戏要靠查询找它们。dump 的「飞机不损坏」那行多 `零件 N 弹药模型 N`。143 已上真机（2026-12-10）：`钩子 20 拦 154 放 19707 零件 0 弹药模型 6` —— 拦下的 154 发是不是全是自己的、关 `CanQuery` 那层有没有生效，dump 答不了。
- 取不存在的属性本身就会抛错，加载期取一次整份脚本就不加载。提交前用 `python3 tools/apiscan.py --api <API-Dump.json>` 把脚本里用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务跟官方 API dump 对一遍（dump 不进仓库，取法见脚本开头）。
- Luau 一个函数里同时在作用域内的局部变量最多 200 个，超了整份脚本编译失败、`loadstring` 返回 nil（真机上就是「直连能访问但没菜单」，140 就是这么死的）。九页各自包在 `(function() ... end)();` 里，主块只占一百出头；新加代码别往主块顶格塞 `local`，提交前跑 `python3 tools/compilecheck.py`（-O0 / -O1 / -O2 三档都要编得过）。
- 仓库不带假引擎替身，功能行为以 Delta 真机实测为准。使用执行器违反 Roblox 服务条款，脚本按原样提供，风险由使用者自行承担。

### 许可证

Copyright (C) 2026 Sumicya

本程序按 GNU 通用公共许可证第 3 版（GPL-3.0-or-later）分发，不含任何担保，全文见 [LICENSE](LICENSE)。

## 从哪下

当前最新代码位于分支 `arena/af7b2e01-selfblox`（尚未合入 `main`），拉取并保存到手机目录 `/storage/emulated/0/Download`：

```bash
curl -fL "https://raw.githubusercontent.com/Sumicya/Selfblox/arena/af7b2e01-selfblox/selfblox.lua" -o "/storage/emulated/0/Download/selfblox.lua" && ls -l "/storage/emulated/0/Download/selfblox.lua"
```

## 怎么装

### 在线加载

在 Delta 执行器内直接运行当前分支最新脚本：

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/arena/af7b2e01-selfblox/selfblox.lua"))()
```

没菜单时用下面这段代替：编译不过会把原因和实际拿到的字节数打到 Roblox 控制台。

```lua
local s = game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/arena/af7b2e01-selfblox/selfblox.lua")
local f, e = loadstring(s)
if not f then warn(("[Selfblox] 编译失败: %s（拿到 %d 字节）"):format(tostring(e), #s)) return end
f()
```

### 离线副本加载

在 Termux（需先执行 `termux-setup-storage` 授权存储）将文件复制到 Delta 工作目录：

```bash
cp "/storage/emulated/0/Download/selfblox.lua" "/storage/emulated/0/Delta/workspace/selfblox.lua"
```

随后在 Delta 执行器内运行：

```lua
loadstring(readfile("selfblox.lua"))()
```

重复执行会自动先卸载旧实例。面板内修改的数值、位置与当前页签自动存入工作目录下的 `Selfblox.json`。

## 怎么删

游戏内立即卸载（停止循环、断开连接、还原穿墙/弹药/钩子并销毁界面）：

```lua
_G.SB_UNLOAD()
```

删除手机本地副本与执行器工作目录中的运行时文件：

```bash
rm -f "/storage/emulated/0/Download/selfblox.lua"
rm -f "/storage/emulated/0/Delta/workspace/selfblox.lua" "/storage/emulated/0/Delta/workspace/Selfblox.json" "/storage/emulated/0/Delta/workspace/Selfblox_log.txt" "/storage/emulated/0/Delta/workspace/Selfblox_log.prev.txt" "/storage/emulated/0/Delta/workspace/Selfblox_log_"*.txt "/storage/emulated/0/Delta/workspace/selfblox_dump.txt"
```

规范指针：[Sumicya/selfs GLOBAL.md](https://github.com/Sumicya/selfs/blob/6824a3f2961954d006ffb5b004cef46adb59691e/GLOBAL.md)（生效提交 `main` head `6824a3f2961954d006ffb5b004cef46adb59691e`）
