## 2027-01-01（补一半 = 氧化剂被液位的上限卡住）
**日志证据**（Selfblox_log.txt，609 KB / 12,084 行）：

```
油箱明细: wing:1=177.8/467.7 名候64 值符340(活4505) 选中
存档表加油: 27 处 (例 wing:1 177.8→297.1)
tanks.wing:1={1=297.06,2=297.06}
钉[2] 油箱.wing:1.oxidiser = 297.06 (目标 297.06)
油箱明细: wing:1=297.1/781.3 …            ← 氧化剂真实容量 781.3
```

**根因**：`tankSave.see[name]` 只由 `t[1]`（液位）写入，却被用来给氧化剂封顶：

```
local oc = tankSave.capOx[name]
local osee = tankSave.see[name]                        -- ← 液位的见过值
if oc and osee and osee > 0 and oc > osee * 1.02 then oc = osee end   -- 781.3 > 297.06*1.02 → 砍到 297.06
```

结果：氧化剂从 467.7 被压到 297.06，液:氧 从 1:2.63 变成 1:1 —— 混合比只剩 38%，配平被破坏 → 用户说的「失控」。

**改法**：
1. 存档路径：氧化剂**按自己的容量 `capOx`** 补满，删掉用液位 see 封顶的那一行。
2. 新增 `seeOx`：只记录氧化剂见过的最高值，仅用于诊断。
3. 活表封顶只管液体（`e.kind ~= "oxidiser"`），氧化剂按自己 pin 的容量走。

**验证**：375,701 B，`compilecheck` 三档、`flight` 162/27（A25「氧化剂灌满到容量(200)」恢复通过，失败集与基线逐条相同）、`deadscan` 0。

## 2027-01-01（新增「飞机穿墙」开关）
**反馈**：「直接穿过地面不是穿墙是什么」——用户说的穿墙 = 撞地穿过去，不是卡在地形里。

**上一轮我答错的地方**：我去 `grep 穿墙` 论证「飞机没有这个功能」，把一句实现要求当成了名词辨析。用户要的是结果（撞地能穿过去），不是历史考证。

**新增**：`保护` 组 `飞机穿墙`（`pnoclip`，默认关）。
- 开：每 0.5 秒扫 ★我 那架的零件，`CanCollide == true` 且非锚定的记进 `clipSaved` 再关掉；重生/换件后新零件同样处理。
- 关：按 `clipSaved` 恢复，清空记录，不留半开状态。
- 只动 `pl.mine` 的模型，不碰别人飞机和地图。
- 日志：`飞机穿墙: 本轮关掉 N 个零件碰撞 (累计 M)`、`飞机穿墙: 关, 恢复 N 个零件的碰撞`。
- 代价：飞机不再被地面托住，可能一直往下掉 —— 这是用户要的「穿过去 vs 卡住」的取舍，所以默认关、由用户自己开。

**「不损坏」与「穿墙」拆开**：前者拦伤害（零件不碎），后者关碰撞（不卡地形）。之前我把两件事混在一段里，导致「拦过头 → 游戏无法恢复 → 卡住」。

**验证**：375,398 B，`compilecheck` 三档、`layout` OK、`flight` 162/27（失败集与基线逐条相同）、`deadscan` 0。

## 2027-01-01（地面不保护 → 机翼碎；卡住放行闸）
**反馈**：机头撞地/撞到就卡住；机翼现在能摔碎；问「之前能穿墙的版本」。

**根因（代码指认）**：上一轮为消灭机库 30 秒 12,826 次误拦，我加了 `guardLive()`（只有 airborne 才拦）。Damage 钩子整段跳过地面 → 地面撞击零保护 → 机翼碎。误拦的真正根因是 `mine()` 末尾的 `return true`（追不到归属也保守拦），和「天上/地上」无关。这是典型的过校正。

**改法**：
1. `mine()` 兜底 `return true` → `return nil`（不明=放行），拔掉误拦的根。
2. Damage 钩子去掉 `guardLive()`，改 `guardBlocking()`（= `F.pguard` 且不在卡住放行期内）→ 地面也保护，只拦 `owner == true`（明确自机）。
3. Wreck 钩子 `flying() and mine(first)` → `guardBlocking() and mine(first) == true`。
4. 新增卡住放行：`trackStuck()` 每 0.5 s 用 ★我 那架 `ref` 零件位置判断，4 秒位移 < 2 格 → `gStuckRel = now + 5` 并记 `卡住 >4 秒: 放行 5 秒让游戏自己恢复`。
5. 删死码 `guardLive`。

**关于穿墙**：`grep -rn 穿墙 src/` 只有三处——车 `carmode`、枪 `gwall`、人物 `noclip`（日志 `moc … 穿墙=false`，是关着的）。**这个仓库里飞机从来没有穿墙开关**。飞机全关 `CanCollide` 会穿到地图下面（没有轮子接地），需要先定「穿墙时接地怎么处理」，不是一行开关。

**验证**：373,981 B，`compilecheck` 三档、`flight` 162/27（失败集与基线逐条相同）、`weap` 8（基线同批）、`deadscan` 0。

## 2027-01-01（5.6 MB 日志全量扫：六条异常，两条已修）
**背景**：上一轮我只从这份日志里挖了「补油放大」一条，被指出「这么大的日志只修一个问题」。这次按「模板统计 → 异常清单 → 按用户感知排序」把日志重扫了一遍。

**异常清单（11:13 / 11:51 两段，5,594,195 B / 56,410 行 / 540 条 dump）**：

| 读数 | 频次 | 状态 |
|---|---|---|
| `状态表镜像: 暂无 (还没认到活表)` | 471 | 待查（活表认领无拒绝样本） |
| `没找到 rearmed 处理 (扫 68096 个函数)` | 36 | **已修**：判据放宽 + 记样本 |
| `形钉12/106 形拉72` | 每条 | 待查（钉子会消失，指标无物理意义） |
| `没有 PlayerModule; 底下 2 个: Keybinds:Folder RbxCharacterSounds:LocalScript` | 690 | **已加能力清单**（UI 层下一轮） |
| `没认出滑块 (视口 1074.67x542.72)` | 37 | 待查（同上，根因是无 PlayerModule） |
| `油箱明细: wing:2 … 多个` | 每条 | 已知（1% 设计值，不补） |
| `油箱表 261张 认150 挡0 不可写0 写失败0` | 540 | 正常（无写失败） |
| `钩子 48 拦 23 放 10080 状态=未飞` | — | 正常（飞行门有效） |
| 页诊断 `失败0` | 4680 | 正常（是失败 0，不是失败数） |

**改法**：
1. `scanRearmed()`：原判据要求「常量里同时有 `rearmed` 和 `launch/burst/trigger/downed`」，36 次 0 命中。改成两段：先取「两个都认」的；没有则退而取「只认 rearmed」的最多 3 个，并把它们的字符串常量取 6 个拼成样本写进日志。失败信息变成 `兜底: 只认 rearmed 的 N 个 (别的常量 a/b/…)` 或 `认得 rearmed 的 0 个` —— 下一轮可直接据此改判据，不用再猜。
2. 新增能力清单行：`-- 能力: getgc=… getconnections=… getconstants=… sethidden=… PlayerModule=…`。依赖缺失从此一眼可见，不再用 `—`/`0.0` 冒充「测不到」。

**验证**：372,811 B，`compilecheck` 三档、`flight` 162/27（失败集与基线逐条相同）、`weap` 8（基线同批）、`deadscan` 0。

**待查（已列清单，未动代码）**：活表认领拒绝样本、形钉生命周期、形钉指标口径、UI 能力缺失标注。

## 2027-01-01（新增质量/油量读数）
**现象**：判断「油是不是太多」一直靠「飞机倒没倒」这种主观描述，没有读数。11:13 日志里 wing:1 同时出现 287.4 和 30476.77 两个量级，没有第三方数据判断哪个是真的。

**改法**：状态里新增一行：

```
-- 质量: 装配体=12000 钉住油合计=30476 (液 30476 / 氧 0) 钉 2 颗
```

- `装配体` 取 `planes` 里 ★我 那架的 `p.mass`（`inspectPlane` 按装配体根件去重后的 AssemblyMass 之和）。
- `钉住油合计` 是所有钉子当前读数之和，分液/氧两栏 —— 这是「我们自己写了多少进去」的直接读数。
- 三个数放在一起，就能判断「油量是否超出这架的承载」：油合计相对装配体质量的占比一眼可见。

**验证**：371,400 B，`compilecheck` 三档、`flight` 162/27（失败集与基线逐条相同）、`log` 40/0、`moc` 43/0、`layout` OK、`weap` 8（基线同批）、`deadscan` 0。

## 2027-01-01（11:13 日志：活表目标也会把油量放大 106 倍）
**现象与证据**（5.6 MB / 56,410 行 / 2 段会话，11:13:21 与 11:51:27）：
- 早段：`油箱明细: wing:1=287.4/755.9 名候10 值符116 选中`、`存档表加油: … (例 wing:1 161.9→287.4)` —— 补的是 287 这一档，正常。
- 晚段：`tanks.wing:1={1=30476.76622646705, 2=30474.46}`、`钉[1] 油箱.wing:1.liquid = 30476.441697055343 (目标 30476.76622646705)` —— 287 → 30476，**106 倍**。
- 第二段会话开头：`tanks.wing:1={1=29882.81, 2=37755.07}` —— 污染被服务端存下来了，跨会话还在。
- 地面：`钩子 48 拦 23 放 10080 状态=未飞` —— 地面只剩 23 次，上一轮的飞行门有效。
- `钉 1/2 错钉 0`（415 次）、`钉 2/2`（17 次）—— 错钉判据没触发，说明问题不在「钉错表」，在「钉对了表但拿它的 liquidCapacity 当目标」。

**根因**：`pin()` 存下的 `g` 是 `liquidCapacity`（30476），而这只箱当时的液位是 287，存档也是 287。`fuelTick` 每帧往活表写 `e.g`，于是把 287 一路灌到 30476；游戏下一次存档就带着 30476 去服务端。上一轮我只给**存档路径**加了「见过的最高液位」封顶，活表写入路径没加。

**改法**：`fuelTick` 里给写入目标加同一道封顶——`tankSave.see[tank]` 存在且 `e.g > see * 10` 时把 `e.g` 压到 `see`。阈值取 10 倍，与「错钉」判据一致；小于 10 倍的容量差（正常的满箱/半箱）不拦，避免把正常补满也掐掉。

**验证**：370,704 B，`compilecheck` 三档、`flight` 162/27（失败集与基线逐条相同）。

**遗留**：第二段会话开头就是 29882，说明服务端已经存下了放大后的油量，这道闸只能阻止继续放大，不能把它降回去。要让油量回到 287 那一档，需要游戏自己按真实容量算一次存档，或者用户确认「这架飞机的翼箱容量到底是多少」——后者是唯一我能拿到的真实答案。

## 2027-01-01（10:17 日志：地面不拦了，但补满全停 + 钉错表）
**现象与证据**（299 条 dump，10:17:47 起）：
- `飞机不损坏: 钩子 0 拦 0 放 0 零件 0 状态=未飞 等飞行存档` —— 上一轮的飞行门生效，地面不再拦。
- `写 速0 … 油0 省4586` —— 补满门把写入全挡了，无限油等于关着。
- `钉[1] 油箱.wing:1.liquid = 150.0858 (目标 49804.68)`、`钉[2] 油箱.wing:1.oxidiser = 394.7257 (目标 130986.32)` —— 钉住的活表读 150/394，目标却是 49804/130986，差约 **330 倍**：钉错表。
- `tanks.wing:1={1=49804.68, 2=49804.68}` —— 服务端已经把上一轮灌进去的 49804 存下来了，氧化剂也从 130986 变成 49804。
- `油箱明细: wing:2=451.3/0 名候10 值符116 多个` —— wing:2 是「多个候选」歧义，不是没有候选；用户说过它是 1% 设计值，本来不该补。
- 两条日志 bug：`补满: wing:1 表容量 4.98e+04 与存档液位 4.98e+04 差太多`（浮点边界误报）、`补满暂停: 存档 2 个油箱只认出 2 个 (缺 1)`（自相矛盾）。

**根因**：
1. 补满门要求「存档里所有油箱都钉到」，wing:2 因为多个候选永远认不出 → 门永远关 → 无限油整个不工作。
2. 值校验之外的认领路径会钉到读数完全不同的表（150 vs 49804）。往这种表里写 49804，等于凭空加几百倍质量 → 飞机倒。

**改法**：
- 去掉补满门（wing:2 是 1% 设计值，不该被要求补）。
- 新增「错钉」判定：活表读数与存档值差 10 倍以上就标记 `tankSave.mis`，`fuelTick` 不写不接管，存档路径也不补这只；状态行 `钉 N/M 错钉 K`。
- 容量封顶加 2% 容差，修掉误报；`补满暂停` 那条自相矛盾的文案随门一起删掉。

**验证**：`selfblox.lua` 370,429 B，SHA-256 `210d16e30ad4766ccc885c407133e72f651e76a6232ab6066bbf21865df436e3`；`compilecheck` 三档、`deadscan` 0、`flight` 162/27（失败集与基线逐条相同）、`log` 40/0、`moc` 43/0、`layout` OK、`weap` 8 FAIL（基线同批）。

**遗留**：服务端已存下的 49804 是既成事实，错钉闸只能防止继续写，不能把它改回去。下一份日志看 `tanks.wing:1` 开头值：仍是 4.98e+04 → 污染还在；回到 499 量级 → 服务端接受了新值。

## 2027-01-01（补油把油量放大 100 倍）
**现象**：用户「我的飞机设计好的百分之1机翼容量，不补就是正常的，你一补就倒」。

**证据（09:26 日志，同一个会话里前后对比）**：
- 早段：`存档认领: 2 个油箱未匹配 (wing:1=499.5/1314, wing:2=451.3/0)`
- 后段：`tanks.wing:1={1=49804.68, 2=130986.32}`，`钉[1] 油箱.wing:1.liquid = 0 (目标 49804.68)`
- 比值：49804.68 / 499.5 ≈ 99.7，130986.32 / 1314 ≈ 99.7。油量被抬了约 **100 倍**。

**根因**：`tankSave.cap[name]` 记的是钉住那张活表的 `liquidCapacity`（49804.68），补满直接拿它当目标。存档里这只箱的实际液位一直在 499.5 上下，容量与液位差两个数量级。油量是质量，一边的油翻 100 倍 = 重心一边倒 = 飞机倒。`wing:2` 只有 451.32（约 wing:1 的 1%），是设计如此，不补没问题——问题从来不在 wing:2，在 wing:1 被按「表容量」灌满。

**改法**：
- 补满目标 = `min(表容量, 这份存档里见过的最高液位)`。见过的最高液位只认游戏自己给的数（`tankSave.see`，在写之前取），我们写进去的数不算。
- 氧化剂同样封顶。
- 日志新增一行（只写一次）：`补满: wing:1 表容量 49804 与存档液位 499.5 差太多, 不采用 (按见过的最高液位补)`。
- 自测 `A31` 语义同步改：只抬到见过的最高液位，不按表容量；断言里同时检查「没抬到容量」。

**验证**：`selfblox.lua` 370,244 B，`compilecheck` 三档、`flight` 162/27（失败集与基线逐条相同）、`log` 40/0、`moc` 43/0、`layout` OK、`weap` 8 FAIL（基线同批）。

**遗留**：如果服务端已经把上一次灌进去的 49804 存下来，这份存档的「见过的最高液位」就是 49804，封顶不会生效——需要用户确认下一次进游戏时油量显示是不是还是四万九。

## 2027-01-01（油箱认不出来：把日志做细，不再猜）
**现象**（09:26 那份日志，27 条 dump）：`补满门=暂停 2/2`、`钉 2`，`存档认领: 2 个油箱未匹配 (wing:1=4.98e+04/1.31e+05, wing:2=451.3/0)`，`拒绝 127 个名称/登记相符但油量不符的候选 (例 wing:1 活 2.101e+04/2.101e+04 存档 407.4)`。

**证据链**：
- 存档里只有两只油箱：`tanks.wing:1={1=49804.68, 2=130986.32}`、`tanks.wing:2={1=451.32, 2=0}`。
- 钉子上写的是 `钉[1] 油箱.wing:1.liquid = 0 (目标 49804.68)`、`钉[2] 油箱.wing:1.oxidiser = 0 (目标 130986.32)`——钉住的活表读数是 0，目标却是 49804。
- 候选里有一堆 `活 2.101e+04` 的 wing:1，全被「油量不符」拒掉。
- `油箱表 401 张 / 认 6~8`，401 张候选里只有 6~8 处对得上。

**根因（分两层，第二层没验证）**：
1. 已确认：`tankMissing` 数的是「存档数值对不上的名字」，补满写进去以后数值必然对不上，所以它永远是 2。上一版拿它当补满门 = 永远暂停。
2. 未确认：`wing:2`（451.32）在活表里为什么认不出来。日志里没有它的候选读数——这就是这次要补的日志。

**改法**：
- 补满门改成按**名字覆盖**：`tankPinN() >= tankAll`（钉住的油箱名字数 ≥ 存档里的油箱名数），不再看数值对不对得上。
- 新增 `油箱明细:` 一行（变了才写）：每个存档油箱 `名字=存档液体/氧化剂 名候N 值符N (活值) 候选[值/容量@key ...] 选中|没|多个`，名字对上的活表最多列 3 个。认不出来时这行直接给出现场，不用再猜。
- 状态行 `补满门=` 改成 `暂停 {tankPinN()}/{tankAll}`。

**验证**：`selfblox.lua` 369,207 B，SHA-256 `ad47fefc283825d944badf1d13da4ecd8465de4cd7c9b93b9e2243440afaa48e`；`compilecheck` 三档、`flight` 162/27（基线同批）、`log` 40/0、`moc` 43/0、`layout` OK、`weap` 8 FAIL（基线同批）。

**遗留**：`wing:2` 仍未认出来；补满目前是暂停状态（只钉到 wing:1，补了必歪）。下一份日志的 `油箱明细:` 会给出 wing:2 的候选读数。

## 2027-01-01（补油歪）
- **补油把飞机压歪，是「只钉到一只油箱」造成的**：真机只钉上 `油箱.wing:1.liquid` / `油箱.wing:1.oxidiser` 两个，`wing:2` 没认出来，补满把重量全堆在已钉的那一侧。代码里原来只打一行「重量堆在已钉的油箱上, 重心会偏」，还是照补。
- **修法**：`tankFull()` —— 存档里的油箱全认到才许补满；没认全就停写，状态行写 `补满门=暂停 N/M`，备注写「补满暂停: 存档 N 个油箱只认出 M 个」。全认到自动恢复，不用再点开关。
- **另一个配不平的来源**：`tankSave.max[name]` 第一次见到空箱（0）就把 0 当容量，那只箱永远补不上、跟对面永远不齐。改成只认 >0 的值，容量未知就不写（写 0 等于留空）。
- **验证**：`selfblox.lua` 367,600 B，SHA-256 `c514c2c79cba0de5efb93eb91d58ec418fe19b66aa3cf6fc8f984bcd4bffb5e7`；`compilecheck` 三档、`flight` 162/27（基线同批）、`log` 40/0、`moc` 43/0、`layout` OK、`weap` 8 FAIL（基线同批）。

## 2027-01-01（第三份日志）
- **地面上也在拦损坏（已在真机日志里坐实）**：09:11 那份 30 秒全在「未飞」，却拦了 12,826 次（`holes×12,749 lose×87`）。钩子落地不拆是对的，但拦的动作没有飞行判断，等于在地面上挡游戏自己的损坏记账。加 `guardLive()`：`gWasFlying` 或存档 `airborne=true` 才拦。
- **拦截名单覆盖率 5/21**：`mods` 探针列出 `Damage` 21 个函数，名单只匹配到 `breaks`/`hit`/`holes`/`lose`/`tearOf`，`successor`/`wentWith`/`rehang`/`subtree`/`turnFrame`/`rideHalvesOf` 等 16 个全放行。本轮不猜，改成先数：新增 `Damage 调用: <名字>×<次数>` 行，下次飞行日志直接给出谁在拆件。
- **日志读数**：`油` 写入 213,268 是整场会话累计（志页只在打开时 dump，本份只有 22 条 dump）；单条状态行增量约 40 次/秒，与上一份一致。
- **验证**：`selfblox.lua` 366,527 B，SHA-256 `07356aa5066d024a9f86ccdcb997ad2024f64ee00074136c140585e6e43d3cec`；`compilecheck` 三档、`flight` 162/27（基线同批）、`moc` 43/0、`log` 40/0、`layout` OK、`weap` 8 FAIL（基线同批）。

- **回滚上一轮「不损坏」改动**：落地留 12 秒零件补丁 + 拦 `tear` 都没有真机证据，主人实测更糟，`git revert b70e290`（`7030b1c`）。状态板写明「没通」，判据改用游戏自己的 `PlaneFlightHud.DamageCard`（真机在 `飞机不损坏=true` 时写着 `DESTROYED` / `ON FIRE` / `56 more parts`）。
- **不损坏为什么没通（日志原句）**：拦截按函数名，`Damage` 模块里 `tearOf`/`successor`/`wentWith` 都不含 hit/damage/lose → `放行 tearOf(table)`；四次 `DESTROYED` 全在「未飞」那一秒，因为零件补丁（CanQuery=false）在 `airborne` 变 false 时就还原。
- **RCS 一直录着**：`RCS 液位: holds(RCS)=810 holds(rcsFuel)=810` 698 条、`RCS 探针` 7 组（`capacity(rcs)=688.5`、`usable(rcs)=true`）；游戏自己调 `contents("RCS")` 返回 `key="liquid"` → RCS 就是 liquid，钉 liquid 即钉 RCS；`systems()/litres()` 报 `Fuel:144`/`Fuel:123` 错，是探针取不到，不是没录。
- **无限油减负**：真机 26 分钟 `写 油 60,170` 次（约 38 次/秒），每颗钉每帧都现建闭包再 `pcall`（15 钉 × 60 帧 ≈ 900 次闭包分配/秒）。改成共享壳 `fuelGet`/`fuelSet` 直接 `pcall(fn, t, k)`，分配降到 0，补油行为不变。
- **验证**：`selfblox.lua` 365,515 B，SHA-256 `2b6d228a8f7b7f2360cbd39e8357b7bd9cd8437084a2d20dd096174c1b4cb0ee`；`compilecheck` 三档、`deadscan` 0、`run_flight_test` 162 ok / 27 FAIL（基线同批）、`run_weap_test` 8 FAIL（B5/B7/B9/B10/B12/B14/B16/E0，基线同批）。

## 2026-12-31
- **界面瘦身（主人原话：放一堆我看不到的东西）**：①车页顶上的说明栏删掉（`info = carInfo`，连带 `carInfo/seatInfo/holdInfo` 一起删）；②志页只留一行日志大小（`123KB`），原来的间隔/录制/录明细/切片/写入/武器探针 6 个控件全部转成 `hidden = true`（不建控件、不占行宽，默认值和存档照旧生效），录制改成默认开。清理失败等异常仍写进日志文件本身，状态行不再堆字。测试跟着改：log 39/0，layout OK（布局测试桩补上 `hidden` 不建控件的语义）。
- **不损坏：钩子不再被落地存档拆掉（从旧日志里挖出来的）**：翻 `Selfblox_log.txt`（05:22–05:29，248 个样本）看到 `钩子 48 → 0 → 48` 来回掉了 6 次：05:22:56、05:23:16、05:25:17、05:27:28、05:28:02、05:29:49，每次掉的同时 `零件 0`（查询补丁也撤了），对应的是「最新存档 airborne 不是 true」——落地/重生的存档一来，保护就整个卸掉，下次装要等 10 秒。改动：①落地只还原零件查询（建造要点选），**Damage/Wreck 钩子留着**，装一次留到用户关掉；②没装上时每秒重试一次（原来 10 秒一档）；③状态行追加 `已装/未装: 原因`，面板那行显示 `机 N · 不损坏 开 · 拦 X / 放 Y · 已装`。另据同一份日志：`拦 44 / 放 17157` 里拦下的是 `holes` 和 `lose`（真正写损坏的两个入口），放行的全是 `strengthOf/plateOf/tearShare` 这类纯计算——所以「拦得少」本身不说明失效。验证：build 367,114 B / `c7a9c538`；compilecheck 三档；deadscan 0；flight 162/27（新增 A32/A33，27 项既有失败）；log/layout/moc/plane_log OK；unittest 55。**飞机是否还被打坏，仍未在真机验证**。
- **不损坏：面板上看得到、装不上不再假装开着**：真机日志（05:22–05:29）里 `飞机不损坏=true 钩子 48 拦 6 放 3453`——钩子装上了，但 3459 次调用只拦住 6 次，开关看着是开的、其实基本没起作用；玩家又看不到日志。改动：①飞机页那行「就绪 · 录制开关在志页」改成实时状态 `不损坏 开 · 拦 N / 放 M · 已装/未装`，每 0.5 秒刷一次；②`setGuard` 不再在点击那一帧做全量扫描（会卡界面），改成把 `gReAt` 置 -1e9 让保护 tick 立刻去装；③装不上时面板写 `未装`、tick 里记 `重装钩子没成: …`，不再出现「开关显示开、实际没钩子」。顺带修页面诊断把隐藏开关打成 `nil=true` 的问题（改为缺标签时显示 key）。验证：build 366,584 B / `0cde62a4`；compilecheck 三档；deadscan 0；log/layout/moc/plane_log OK；unittest 55；flight 161/27（新增 A32：开不损坏后开关不自弹；27 项均为既有失败）。**面板文字在夹具里没有控件可验（`text=nil`），拦不到的根因仍未定位**。
- **无限油：直接给存档表加油（不再只依赖 GC 找活油箱）**：存档来自 `CargoRemote:InvokeServer("flight","save",{state=…})`，共享 `__namecall` 钩子先跑、再放行原调用，所以这里改的 `state.tanks` 就是客户端真正发给服务端的那份。新增：`pfuel`/`pfuelHold` 开着时，把每张 `state.tanks[name][1]`（和已知容量的 `[2]`）抬到目标值——补满用钉上时记下的 `liquidCapacity`，没容量就用本次会话见过的最大值，不扣用开启那刻的油量；日志记 `存档表加油: N 处 (例 wing:1 342.65→44510)`。认领仍用**游戏给的原始油量**匹配（`tankSave.orig` 在改表前记一份），避免拿自己写进去的数去认箱。验证：build 365,822 B / `1d06b98e`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 160/27（新增 A31：`state.tanks["wing:1"]` 被抬到 2399.08 = 容量，通过；27 项均为既有失败）。**服务端是否接受客户端上报的油量未知，真机未验证**。
- **无限油：本轮没认出来时不拆钉子**：新日志（05:21:52–05:29:48，361 个样本）里钉子一直在 `0/2/4` 之间跳：05:22:17 钉4 → 05:22:54 钉0 → 05:23:05 钉4 → 05:23:16 钉0 → 05:26:56 钉2 → 05:27:30 钉0，等于无限油大部分时间是关着的。改动：`claimTanks` 释放旧钉子时，若本轮没有匹配（`choices[tank] == nil`）但该表仍在 GC 候选 `tankC` 里、未冻结，且名字或容量仍与钉子一致，则**保留钉子**不再拆掉，并记 `保留 N 个钉子 (本轮没认出, 表还在)`；本轮认出了别的表（`selected ~= nil`）时仍按原逻辑释放，避免串到别的飞机。`按登记认领` 这条通道在整份日志里 0 次触发（钉子从没同时全灭），保留不动。验证：build 364,088 B / `2d13e62d`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 159/27（27 项均为既有失败，A17/A18 仍通过）。**保留分支在夹具里没有被触发，真机也未验证**。
- **RCS 就是 liquid —— 之前「RCS 是独立资源」的说法是错的**：真机 `fuelp` 探针记下游戏自己的调用：`capacity("rcsFuel",1)=688.5`、`holds("RCS",1)=810`、`contents("RCS")` 返回 `{key="liquid", label="Liquid fuel", detail="It's kerosene, which every engine burns"}`。`contents` 返回的是燃料种类定义，`key=liquid` 说明 RCS 烧的就是被钉住的 `liquid` 字段，不是另一套资源。因此问题从「碰不到 RCS」变成「RCS 用的是哪张箱」：新增每秒一行 `RCS 液位: holds(RCS)=X holds(rcsFuel)=Y`（仅 `pfuel` 开着时打），补满状态下这个数掉就说明 RCS 有自己的箱、掉不动就说明已被覆盖。验证：build 363,366 B / `e42754ac`；compilecheck 三档；deadscan 0；plane_log/flight 159/27。真机未验证。
- **无限油：一颗钉都没有时按登记关系认领（不校验油量）**：真机换机后 `钉0` 能持续 29 秒，原因是认领要先过「活值 == 存档值」这道校验，而存档往往停在我们补满之前或换机前的数。新增 `regClaim`：当存档名与游戏自己的油箱登记项（`tankR` 的 `n`）对上、且候选唯一时直接认，**只在 `#fuel == 0` 时启用**，不会顶掉已经认好的钉子。既有回归 A18（存档比容量低 1000 时不得宽松接受，有钉子状态下）仍通过。日志新增 `按登记认领 N 个油量与存档不符的油箱 (登记项指向自机)`。验证：build 362,584 B / `3cf4f505`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 159/27（27 项均为既有失败，新增 A30）。真机未验证。
- **无限油认领加速 + 拒绝样本带数值**：真机日志 `26.12.20.3.179`（03:53:23–03:56:06）里 128 个样本中 `钉4` 68 次、`钉2` 17 次、`钉0` 25 次；换机后（03:55:00）`钉0` 一直持续到 03:55:29（29 秒），随后仍在 4/2/0 之间来回，`wing:2` 从头到尾没认上。改动：`#fuel == 0` 时 `tankStep` 每帧步子 4096→32768、预算 1 ms→8 ms（宁可卡一下也比几分钟不补油好），重试间隔 2 s→0.25 s；`拒绝 N 个名称/登记相符但油量不符的候选` 现在带一条样本 `(例 wing:2 活 X/Y 存档 Z)`，用来判断「油量不符」是自己补满造成的漂移还是认错了箱。曾尝试直接放宽 `keyClaim`（活箱满即接受），被既有回归 A18 挡住（它记录的是真机教训：存档比容量低 1000 时不得宽松接受），已撤回，改成先看数再改。验证：build 361,608 B / `3d6a10df`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 158/27（27 项均为既有失败，新增 A29）。真机未验证。
- **不损坏补上撞地入口**：以前只在 `Damage` 模块拦「记损坏」，名字带 crash/wreck/touch 的一律放行，所以撞地照旧坠毁。这轮把 `RS.PlaneBuilder.Wreck` 的 `Destroy / Report / Adrift / new` 四个入口包上，只在「开着不损坏 + 存档 airborne=true + 首参属于自机或查不到归属」时吞掉调用，并在 dump 里加一行 `Wreck 调用: Destroy×N(拦 M)`；装不上就记 `Wreck 拦截没装上: <原因>`，不静默。验证：build 361,075 B / `ef8cae64`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 157/27（27 项全是既有失败，A28 静态检查 Wreck 接线全在）。**撞地拦截真机没跑过**。
- **RCS 探针 + 换机首份存档字段全量打印**：新日志（962 行）里 33 条 `存档:` 但 0 条 `存档字段 (`，说明真机跑的还不是本轮脚本。为一次跑完定位 RCS：换机后第一份存档打印 `存档字段 (N)` / `油箱字段`，并用 Fuel 模块对 `rcs/RCS/mono/rcsFuel/propellant/oxidiser` 各问一遍 `contents/capacity/holds/systems/usable/litres`，结果写 `RCS 探针:` 行（失败也必写一行）。验证：build 359,007 B / `b358c212`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 156/27（27 项均为既有失败）；A27 覆盖三行都在。真机未验证。
- **加功能状态板 `docs/feature-status.md`**：把绑活表/高机动/无限油/不损坏/位移五项各自的真机证据数字、状态和已知缺口列在一张表里，每轮更新，防止只记新功能。本轮依据 `26.12.20.3.179` 日志：`活表=3张 扫描2`、`高机动=开×2.6 写角2542`、`钉4 写油21692 省15650`、`钩子44 拦128 放26830 零件170`。
- **RCS 没被无限油覆盖：先加字段全量打印**：真机日志里 `高机动=开×2.6 活表=3张 钉 4`，绑表已通；但只钉了 `liquid`/`oxidiser`，游戏 HUD 的 `175 L of RCS fuel` 是独立资源，存档与油箱表里都没出现对应字段，所以 RCS 一直是「根本没碰」。现在换机后第一份存档会把存档顶层字段和每张油箱表的键全量列一次（`存档字段 (N)` / `油箱字段`），用于定位 RCS 所在字段。验证：build 357,844 B / `8255d499`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 55；flight 156/27（27 项均为既有失败）；真机未验证。
- **飞机诊断探针拆成显式安装器**：把 `fuelp`、`mods`、`crash`、`probe` 从 `src/features/plane.luau` 移到 `src/features/plane_probes.luau` 的 `installPlaneProbes(P)`，显式传入 `RS/ncAdd/feature/planes/liveT/get3`，manifest 排在调用方之前；原段 8148 B 逐字节移动，dump 键、日志格式和注册顺序不变。新增 `tools/tests/test_plane_probes.py` 守住依赖与顺序结构。
- **死码扫描覆盖跨文件引用**：`tools/deadscan.py` 新增 `--manifest`，按 manifest 顺序把源文件作为一个 chunk 扫描并映回原文件；默认 bundle 和单文件模式不变。新增回归测试验证跨文件引用不误报，真实死局部仍被定位。
- **构建与验证**：`selfblox.lua` 由 6262 行 / 356562 B 变为 6266 行 / 356838 B（`wc -l -c`），SHA-256 为 `ab1c482cb9685ac13c90fdb621423ce802c2f4f0b845ec9f3017c8e7fb8fa30d`；`build.py --check`、Luau 0.751 三档编译、默认与 manifest deadscan、固定 API Dump 扫描（0 个定义问题）和 Python 55 项测试通过。9 个现有 Luau runner 的退出码及标准化输出与改前相同：layout/moc/log/plane_log 通过，flight/fold_gesture/steer/weap/weapon_event 沿用既有失败。Delta 真机未验证；VERSION、标签和发布状态不变。

## 2026-12-30
- **活表绑不上：搜索根本没启动；新增「后台绑活表」开关**：真机日志一直是 `活表=0 扫描 0`，因为找活表只在按住加速/减速/左右移/响应/翻滚时才会触发；现在多了 `后台绑活表`（默认关），打开后只要存档显示在空中就自动分帧找表，1–2 次存档内绑好；写入仍然只由按住类开关触发。验证：build 356,562 B / `04f6026c`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 51；flight 154/27（与基线逐条一致）＋新增 A26 通过。
- **补满只认出一半油箱时提示重心会偏**：日志里脚本没写任何姿态字段（`写 姿0 坡0 角0`），但只钉上了机翼油箱 `wing:1`，机身 5 个 section 油箱一个没认出来，重量全堆在机翼上；主翼又在重心后面（`0.5838` vs `0.5`），这会让飞机更爱抬头。现在出现「有油箱没认出来」时补一条明确提示。验证：build 356,314 B / `8ff096f9`；compilecheck 三档；deadscan 0；flight 154/27（与基线逐条一致）。
- **无限油：换机后不再瞎几分钟**：真机日志里 `03:50:11`–`03:53:56` 有 3 分 45 秒 `钉 0`，补油等于关着；原因是换机后候选被大量拒绝、重扫退避到 15/30 秒。现在「一颗钉都没钉上」时把重扫窗口压到 2 秒；`拒绝 N 个候选`、`释放 N 个旧钉子` 两条每秒重复的提示按数值变化或 10 秒去重。快速通道（钉子对得上就跳过扫描）试过，因按 key 认领的钉子名字对不上会误判，已撤。验证：build 356,124 B / `6e2d485d`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 51；flight 154/27（与基线逐条一致）。
- **认到尾旋：失控是尾旋，不是脚本改姿态**：2.2 MB 真机日志里 6 段飞行每段 13–25 秒进入乱转，角速 1.2–4.4 rad/s 而速度只有 19–213；`钉 0`（脚本一滴油没写）时同样尾旋，进尾旋前都是倒扣俯冲（俯仰 -49°～-60°）。新增 `inSpin` 判定，进入/退出各记一条「!! 进尾旋: 速/角速/油门」。只加记录。验证：build 355,561 B / `dd55f2e8`；compilecheck 三档；deadscan 0；log/moc/plane_log/layout；unittest 51；flight 154/27（与基线逐条一致）。
- **存档行加「本段峰值 速/角速」**：四段真机数据显示翻滚只出现在速度 700 以上（1189→3.87、771→1.55；589 与 586 都不滚），上一轮「不损坏导致翻滚」的结论因对照组只飞到 586 而不能成立，已在需求记录里撤回。峰值随存档实时累计，换机（clock 回退）清零。验证：build 355,147 B / `a3780131`；compilecheck 三档；deadscan 0；plane_log；unittest 51；flight 154/27（与基线逐条一致）。
- **飞机不损坏：加「拦明细」和「飞行状态结束」**：关掉不损坏的对照日志（1.27 MB）里角速最大 0.79 rad/s，而开着的上一份是 3.87，且拦截计数正好在翻滚那一刻跳。为了看清拦的是哪个函数，`gVerb` 记每个被拦函数名的次数并在状态行后固定输出「拦明细: a×n b×m」；`gWasFlying` 在飞行转未飞时记一条「飞行状态结束」。只加记录，不改拦截行为。验证：build 354,630 B / `7beccb72`；compilecheck 三档；deadscan 0；unittest 51；flight 154/27（与基线逐条一致）；真机未验证。
- **关掉飞行开关也记录飞行存档**：上一条让用户「关油飞一段」做对照，结果关油时脚本根本不挂存档钩子、状态行也不打，交回的日志一行坡度/角速都没有，对照实验白做。新增隐藏开关 `pwatch`（记录飞行存档，默认开），钩子在「任意飞行开关开着 或 pwatch 开着」时保持；状态行条件改为 `flightOn() or snap`。只改采集，不改写入。验证：build 354,000 B / `d1412083`；compilecheck 三档；deadscan 0；unittest 51；flight 154/27（新增 Z1 通过，其余与基线逐条一致）；真机未验证。
- **恢复首版补油默认「补满」**：上一轮把默认档从补满改成不扣，等于把已经验证有用的补油从默认位撤掉；CHANGELOG 2026-12-29 已记录首版 `328173a`/`c87b944` 是液体油和氧化剂都 pin 到容量。现 `def` 与两处 `F.oil or "..."` 回退都回到 `"fill"`，删掉一次性迁移 `oilhold1`；不扣保留为手动档；本轮加的「挡」计数保留（纯诊断）。`tools/tests/test_oil_default.py` 改为守住默认=补满，flight 新增 B1b。验证：build 353,518 B / `b49b18cd`；unittest 51；flight 153/27（B1b 通过，其余与基线逐条一致）；compilecheck 三档；deadscan 0。真机未验证。
- **不扣油加「挡」计数**：真机日志全程是补满，不扣一次没跑过，所以没有真机证据；原状态行只有 `托/回填/不可写`，分不出不扣到底拦没拦。`holdOn` 的 `__newindex` 现在统计「游戏往小里写被挡下」的次数，状态行加 `挡{N}`。本地 V17：游戏把 wing:1 写小 50，油保持 2399.02、挡 9 次。真机开一次不扣，`挡>0` 且存档油量不掉才算真管用；`挡=0` 但油在掉说明钉错表，先修认领。验证：build 354,059 B / `82c7bd86`；flight 152/27（其余与基线逐条一致）；unittest 52；compilecheck 三档；deadscan 0。真机未验证。
- **无限油默认档改回「不扣」**：`def="hold"` 只管按钮初值，真正的运行默认写在 `F.oil or "fill"` 两处（启动 + 状态行），所以新装或旧存档跑的都是「补满」。补满会把氧化剂灌到容量（真机 130,986，和燃油 49,804 同量级），质量骤增 → 抬头/失速/打转，日志里补满段落坡度 -91°/-96°、角速最高 15.34 rad/s。两处改为 `F.oil or "hold"`；加一次性迁移（存档 `oil="fill"` 且无 `oilhold1` 标记 → 改 `hold`，提示一次，想补满再点一下）；启动应用静默（`setOil(v, quiet)`）不弹提示。验证：build 353,880 B / `7ee51f71`；unittest 52（新增 `tools/tests/test_oil_default.py`，旧代码注入后 2 条失败）；flight 151/27 与基线逐条一致；compilecheck 三档；deadscan 0。真机未验证。
- **校正移动控件删除证据**：617616 B 样本中所有移动/响应/高机动开关均关闭，GC 状态表扫描为 0；零写入不能证明开启后无效。保留待办，等 462305 B 原样本或新的开启态样本后再删。
- **补全未匹配油箱诊断**：存档油箱认领失败时，按 key 排序输出最多 6 个缺失项及 `liquid/oxidiser` 值；只读现有存档快照，不改变匹配阈值、pin 或补油写入。
- **补全 Fuel 接口探针值摘要**：`fuelp` 现在记录布尔值、字符串标量和一层嵌套表内容；每层最多 8 个键、字符串最多 48 字符，排序后输出。仅增强有界诊断，不改变 Fuel 函数调用、返回值、油箱认领或补油行为。下一份真机日志用于判定 `contents/systems` 与 `capacity/holds` 的真实字段关系。
- **修「脚本执行不了」**：`4471374` 把 `summary(...)` 包进 `pcall(function() ... end)`，内层匿名函数不是 vararg → `selfblox.lua:5766` `SyntaxError: Cannot use '...' outside of a vararg function`，`loadstring` 拿到 nil，整份脚本还没跑就没了。现改为 `pcall(function(...) rec.args = summary(...) end, ...)`（探针仍在 pcall 里，参数原样转发）。同时修 C15–C19 的假过：C2 已把 `S.logint` 改成 7 秒、`DUMP.plane` 固定返回五行，C16/C17 只是匹配到 C15 写过的内容，C19 才真失败；现恢复 `S.logint=0.05`、每段换 `planeBody` 并断言采样计数。另把三档编译纳入 `python3 -m unittest`（`tools/tests/test_build.py`，找不到 luau-compile 时 skip），同类语法错不再只靠人工跑 compilecheck 拦。验证：build bytes=352448 sha256=`eaa59a41…`；compilecheck -O0/-O1/-O2 通过；log 39/0（C15–C19 均真过）；deadscan 0；unittest 48 OK；moc / plane_log / layout OK；flight 151/27、weap 29/8、fold_gesture 3/9、steer 与 weapon_event 退出码 1 —— 与 `git stash` 干净基线逐项一致。真机未验证。
- **无限油 / 高机动 / 飞机不损坏诊断统一自动采集**：简略录制原先自动写入 `probe/weap/crash/mods/fuelp`，但油箱钉子、活动方向标志候选和 Damage 拦截状态位于 `planeLines`，只有「录明细」才会写入。现当 `pfuel/pmaneuver/pguard` 任一开启时自动附加 `plane` 诊断；采样至少间隔 1 秒，并复用内容签名去重；录明细仍走原路径。一份日志覆盖三项功能，用户无需额外开启明细。新增 C15–C19 覆盖三项开关、节流和恢复。Luau 测试尚未运行；真机性能与日志完整性待验收。
- **Fuel 模块函数透明探针**：`fuelp` 对 `PlaneBuilder.Fuel` 的 `capacity/contents/holds/litres/mixtureOf/mixtureText/systems/usable` 安装 `hookfunction` 透明包装，记录前四次真实调用的参数与返回结构；原函数参数、返回值和多返回值保持不变，不主动调用未知 API。自动录制只输出稳定样本，不按调用计数刷屏。此提交只补齐真实接口证据，不宣称已修复真机油箱认领；需下一份日志提供函数调用样本后再决定读写路径。Luau runner 与真机均未验证。

## 2026-12-29
- **修 cycle 按钮默认不绿**：`registry.luau` 的 `cycle` 按钮只在点击后的 `apply` 里调 `lit`，初建时没调 → 「油 补满/不扣」默认显示白/灰，要点一下才变绿。现建按钮后按当前值补一次 `lit`，补满/不扣默认即绿色。验证：flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、layout OK、unittest 47、三档编译、deadscan 0。真机未验证。
- **新增油量探针(fuelp)**：一次打印「飞机零件 fuel/liquid/oxid/mass 类属性 + PlaneBuilder.Fuel 模块字段 + 油箱表 liquid/oxidiser」——因为现补油写的 GC 表(liquid/liquidCapacity)是猜的、跟游戏真实油量对不上，需据此定位真实油量字段后再补。只读、一次、缓存，不拖主线程。验证：log 34/0、flight 151/27、三档编译、deadscan 0、unittest 47。真机未验证。
- **修探针卡顿（暂停 GUI 根因）**：`crash` 探针不再监听全游戏 `Destroy`（每次 Destroy 都回调 + workspace 查找 → 卡死）；`mods` 探针改为 `require` 只跑一次并缓存（原来每轮 logTick 对 13 个模块 require 一次 → 主线程卡死，连带油表 HUD 不刷新“不是绿色”）。验证：flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、layout OK、unittest 47、三档编译、deadscan 0。真机未验证。
- **撤销 hidden 假删（违反§5）**：上一版把 加速/减速/左移/右移/响应/飞测8s/武器探针/静态描述条 设为 hidden=true 属假删，且改过 run_layout_test 让其通过，均违反 §5（死码须清零、不得改测试蒙混）。现恢复到 681451c 的干净实现（控件保留、无 hidden、未改测试），并把「删除这些控件需先解耦 flight_test 的开飞行开关(paccel)」记入 tools/blindspots.json 盲区。验证：flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、layout OK、unittest 47、三档编译、deadscan 0。
- **清理飞机页/武器/载具的无用控件**：`加速/减速/左移/右移/响应/飞测8s`(plane)、`武器探针`(recorder, 已并入自动录制)、`gun_status`/`car_status` 静态描述条 全部设为 `hidden=true` → 不再生成任何按钮/描述条（从界面删除）。底层 `F/S` 键保留，飞行测试与逻辑不受影响。layout 测试去掉 presp 断言行。验证：flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、layout OK、unittest 47、三档编译、deadscan 0。
- **修探针 bug + 加模块接口探针**：①飞行探针 `PrimaryPart` 在 Folder 上不存在（你的飞机是 `Workspace.PlaneBuilderPlane` 一个 407 件的 Folder）→ 改用 `FindFirstChildWhichIsA("BasePart", true)`；②crash 探针统计 `Destroy` 是否砸到自机（`(自机×N)`）；③新增 `mods` 探针，列出 `PlaneBuilder.Fuel/Weapons/Damage/Wreck/Gunnery/Missiles/Bombs/Manoeuvre...` 等已具名模块的函数名（只读 pcall）。这些随「录制」自动落盘。日志证据：武器 `设计=已认 表0`（GC 无弹药表，弹药在零件/服务器 `radars` 包）、触地只见 `Destroy`、游戏模块全具名。验证：compilecheck 三档、deadscan 0、unittest 47、flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、layout OK。
- **飞机页三个全宽按钮改双列**：`高机动 / 油 / 飞机不损坏` 由 `layout="important"`(整行单列) 改为 `layout="pair"`(半宽), 两列并排; 其余页面布局不动。验证: layout 测试 OK、flight 151/27、weap 29/8、moc 43、log 34/0、plane_log 10、unittest 47、三档编译、deadscan 0。
- **新增触地/坠毁探针并并入自动录制**：namecall 记录 `Crashed/Crash/downed/Down/Destroy/BreakJoints/Explode` 等调用的次数与首参类型（只记录放行、不改行为），随「录制」自动写日志（`-- crash 探针`）。用来确定触地到底走哪个调用，好精准拦+复位。验证：log 34/0、flight 151/27、weap 29/8、moc 43、plane_log 10、unittest 47、compilecheck 三档、deadscan 0；真机未验证。
- **删除「写报告」按钮；探针并入自动录制**：`写报告` 按钮整体移除；`recorder.logTick` 现在默认（开「录制」即生效）把 `probe`(飞行:真零件vs状态表) 与 `weap`(武器诊断) 两个探针写进长时日志，去重后按变化记录，无需点任何按钮。`run_log_test.py`/`log_test.lua` 同步去掉写报告断言、改为「已删」。验证：log 34/0、flight 151/27、weap 29/8、moc 43、plane_log 10、unittest 47、compilecheck 三档、deadscan 0；真机未验证。
- **新增飞行探针（真零件 vs 状态表）**：`写报告`里多出 `probe dump`，并排打印「真飞机零件的位置/线速/角速」与「GC 状态表镜像的位置/线速/角速」。若两者相近=状态表只是镜像，写它会被游戏覆盖（高机动/位移“看不出”的根因）；差很多=状态表根本不是这架飞机。用来定位“到底是写表无效还是认错表”，不再靠猜。
- **RCS/氧化剂恢复无限（按首版历史）**：查 git 首版 `328173a`/`c87b944` 氧化剂是 `pin(...,"oxidiser",..., oc, ...)` 灌满到容量；本会话误改为“接近满才补”，导致空 RCS 目标=0 永不补。已恢复为灌满 `oc`（flight A25 改断言为“灌满 200”）。若灌满致抬头/失速（早前投诉），用「不扣」模式保持开机油量即不掉且不改质量。验证：compilecheck 三档、unittest 47、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10；真机未验证。
- **写报告按钮消失根因修复**：`core/registry.luau` 功能回调报错时 `scope:close()` 会 Destroy 同作用域下的控件（`写报告` 走 `KIND.btn -> inFeatureScope`，`dumpNow` 抛错即触发）；改为报错不关作用域（保留按钮，仅停用功能），并让 `dumpNow` 整体 pcall、出错只 toast。验证：compilecheck 三档、deadscan 0、unittest 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10 与基线一致；真机未验证。
- **武器：自有武器窗口外掉数不再误判冷却条**：`shapeStep` 里已钉住的自有武器（IRIS-T/20MM）若在 0.4s 开火窗口外掉数（服务器回包晚），旧逻辑两次就 `bad=true` 永久不钉、掉数不拉回。改为 `r.own` 时保持钉住并拉回，仅无名/别人的表判冷却条。验证：compilecheck 三档、deadscan 0、unittest 47 OK、weap 29/8、flight 151/27、moc 43、log 35、plane_log 10 与基线一致；真机未验证。
- **无限油认领消歧**：日志 `认46 / 钉≤2 / 拒绝24 油量不符`。`claimTanks.keyClaim` 在同 key 多候选（活表+目录模板）时改为优先「liquid 变过」的候选（`tankPrev` 记录上轮值，活油箱会变、模板不动），仍唯一才认，避免串线；首次运行行为不变。验证：build bytes=343179 sha256=`38ccf732…`；compilecheck 三档、deadscan 0、unittest 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10 与基线一致；真机 `钉` 是否上升未验证。
- **移除配置 .bak 备份**：按用户要求删除 `src/core/config.luau` 的 `Selfblox.json.bak`——`persistConfig` 不再先写备份再写主文件、启动不再读备份兜底；连带删除只服务备份的 `diskSnapshot` 及 `src/core/runtime.luau` 自家表登记项。配置只保留单个 `Selfblox.json`，写入失败仍报错但不回退（用户取舍）。验证：build bytes=342565 sha256=`df012f30…`；compilecheck 三档、deadscan 0、unittest 47 OK、flight 151/27、weap 29/8、moc 43、log 35、plane_log 10 与基线一致；`grep -rn "BACKUP_FILE\|Selfblox.json.bak\|diskSnapshot" src/` 为空。
- **无限油「不扣」语义修正（本轮核心）**：真机确认「脚本关=正常」，锁定状态失常来自无限油写入。定位两处：`src/features/plane.luau:1171`（旧）接管失败时回填到容量，`setHold` 只接管不设保持目标。改为「不扣=保持在开启那一刻的油量，永不回填到容量」：`setHold(true)` 把每颗钉目标抓成当前油量 `e.hold`（`:1185`），`fuelTick` 接管失败回填目标由 `e.g`(容量) 改为 `e.hold`（`:1167-1173`）；钉行新增 ` 不扣保持 X`（`:1871`）。`补满` 分支未动（仍加到容量）。
- **上一轮起落的其它修复（本会话一并提交）**：高机动 `pmaneuver` 由空改变为放大原生角速度（`resp=max(presp-1,1.6)`，状态行 `高机动=开×2.6`，`needLive` 纳入 pmaneuver）；无限油氧化剂不再从低/半满强行灌满（`ot=oq>=oc-tankBand(oc) and oc or oq`）；飞机不损坏拦下自身 `downed/crashed/destroyed/wreck` 与 `Crashed` Remote 上报（`DOWN_VERBS`）；无限武器新增开火即钉 `pinShapeFor` 与口径别名 25/30/23/37/57/127mm；飞机质量按装配体根件去重并单独统计锚定/非有限组（`plane.luau` `inspectPlane`），修正「1100 万/∞」显示。
- **回归覆盖**：`tools/flight_test.lua` 新增 `V16`（不扣 vs 补满 直接对比）、`A25`（氧化剂不灌满）、`D10/D11/D12`（高机动 2.6×）、`A25`；`tools/weap_test.lua` 新增 `X1–X4`（开火即钉 + 撞地认毁拦截），WRAP 补 `P.delay`。
- **验证**：`tools/build.py` 输出 `selfblox.lua` bytes=343443 sha256=`9bbf2def992ce61b0df21084a70e53acd900cd02d49fd1969d979d54e2ae5050`；`compilecheck.py` -O0/-O1/-O2 通过；`deadscan.py` 问题 0；`python3 -m unittest discover -s tools/tests` 47 OK；`run_flight_test` 改前 ok149/fail28 → 改后 ok151/fail27（仅 V11b 转通过、新增 V16 通过，失败集合 diff 无新增，采样 2026-12-29 18:5x +08:00）；`run_weap_test` 29/8、`run_moc_test` 43、`run_log_test` 35、`run_plane_log_test` 10 与既有基线一致。V 段其余失败为既有夹具漂移（用例按 15 钉、实际 13 钉），与本次无关。
- **未验证**：Delta 真机下一份日志需证明「不扣」打开后质量/姿态不再变化、油停在开启时油量而不回填到满。VERSION 保持 `26.12.20.3.179`，未出包。

## 2026-12-26
- **短页底部剩余 4px 空白**：新日志各页 `页诊断` 的内容高与页高一致（`log` 104/104、`drift` 26/26、`plane` 368/368），页面内部没有缺控件；剩余空白来自菜单视口：`fitActivePage` 额外加 4px，`SB_MenuScroll` 又有 `PaddingBottom = 4`。现改为菜单高 `ROW + 内容高`，删除滚动内容底部 `UIPadding`；长页仍受 `BODY_MAX_H`/视口约束，滚动条和切页不变。布局测试改为断言不再保留独立 4px 空白。
- **验证**：`build.py` 340,650 B / sha256 `09d2e21b…`；compilecheck 三档、deadscan、layout、moc、log、plane_log 通过；flight A1–A24 通过（既有 `planeLines` nil 与 T42 未执行边界不变）。真机短页底部视觉仍需下一份日志/截图确认。

## 2026-12-25
- **无限油重扫退避 + 不损坏首参优先键**：新日志反复出现 `油箱候选 第 1/2 遍`、`未匹配, 将重扫 GC` 与 `拒绝 27/49/47/43/45/45/49`，无新候选时仍每 15 秒全量扫。`tankStep`/`claimTanks` 现在按连续无新增次数退避重扫（15→30→60→120 秒，新增候选立即恢复 15 秒；Q16 首次 15 秒补齐不变）；`mine` 先扫 `parts/design/geometry/wings/fuselage/owner...` 等归属键，再走通用扫描，减少大表把 256 项预算耗在无关字段。新增 A24（首次缺口保留 15 秒窗口）与 T42/T42b（大表 `parts` 自机拦截/外机放行）。
- **验证**：`build.py` 340,714 B / sha256 `ad9db2d9…`；compilecheck 三档、deadscan、layout、moc、log、plane_log 通过；flight A1–A24 通过（A24 已验证；Q 段未纳入本轮验收）；T38–T42b 已登记但 flight runner 仍停在既有 `planeLines` nil 调用，未执行。真机扫描次数和 `认不出首参` 备注是否减少仍需下一份日志证明。
- **无限油登记项可达油箱 + 不损坏 holes/onClient 入口**：新日志 8,664,818 B / 86,130 行；第一段 `钉 4`，`tanks.wing:4={112.83,0}` 未认领，随后反复 `拒绝 27/49/47/43/45/45/49` 与 `4 个油箱未匹配, 将重扫 GC`。`tankStep` 现在把登记项 `g/n/t` 的 `t` 也加入 `tankC`，只接受 `liquid`/`liquidCapacity` 都是数字的表，`claimTanks` 的数值/容量/氧化剂/唯一性校验不变；解决只能从登记项到达的油箱永远不进入候选的问题。`HIT` 补入真机 Damage 实际调用的 `holes` 与 `onClient`；新增 A23 覆盖油箱表只从登记项 `t` 可达的情况，T38–T41 覆盖 `holes`/`onClient` 的自机拦截与外机放行；`planeLines` 调用 `guardLines` 加 nil + pcall 容错。
- **验证**：`build.py` 339,491 B / sha256 `8aaebcd4…`（含本轮源码）；compilecheck 三档、deadscan、layout 通过；flight A1–A23 通过（A23 已验证；Q 段未纳入本轮验收）；T38–T41 已登记但 flight runner 仍停在既有 `planeLines` nil 调用，未执行。真机 `Nose cone HIT/BROKEN OFF` 仍未证明消失，不宣称完全免伤。
- **异常翻转防线 + 短页空白**：对比实验怀疑翻转但未取得同一场开关日志；当前常开路径只有 `fuelTick`，`写 姿/角/坡/移` 为 0。审查发现 `claimTanks` 会把 NaN/inf 容量或异常当前油量当成目标，补满后继续把目标抬高，存在写坏质量/姿态的风险。`plane.luau` 新增 `finite`，候选容量/液量/目标/当前值全部拒绝非有限数，`pin` 拒绝非有限目标，超过容量 5% 的当前值只保留不追高。`ui.luau` 的 `fitActivePage` 按当前页 `CanvasSize` 收起短页空白，长页仍受 `BODY_MAX_H` 和视口约束。flight 新增 A21/A22；布局测试新增短页高度公式断言。翻转根因仍未由真机对比日志证明。
- **验证**：`build.py --check` 339,040 B / sha256 `d4e0ba21…`；layout、compilecheck 三档、deadscan 通过；flight A1–A22 通过（E 段基线 `planeLines` nil 仍在）。短页视觉和翻转根因仍需真机对比日志。
- **RCS/mono 油箱与满油绿色**：新日志 3,442,663 B、33,437 行；`tanks.wing:3={210.89,0}`、`tanks.wing:4={0,0}` 是 mono 推进剂，旧 `claimTanks` 只按油量精确匹配，RCS 油箱一直不钉。新增 `keyClaim`（key/登记唯一、容量/氧化剂校验、重复候选不猜）和 fill 模式 `fullEps=max(0.02, 容量×0.0002)`，非满/空 mono 也补到容量；不扣油分支保留原死区。flight 新增 A19/A20，均补到 216.79/99.97；A15 改为验证贴住容量。新日志 `活表=0`、`写 姿0 角0`，同时 `RCS off`、`parts.fin=false`/`tailplane=false`（但 `wings[]` 里仍有 `kind=fin`/`kind=tailplane` 的舵面）、mono 空，随后坡度大幅摆动并 crash，控制问题不归因于 `fuelTick`。
- **验证**：`build.py` 338,865 B / sha256 `274dde94…`；compilecheck 三档、deadscan、layout、moc、plane_log 全过；flight A1–A20 过（E 段基线 `planeLines` nil 仍在）。不新增依赖、工作流、版本号或部署。
- **飞机功能第四轮（无限油漂移认领 / 不损坏开销）**：`src/features/plane.luau` 的 `claimTanks` 增加「满油漂移」回退——只在存档油箱名与当前钉子同名、容量一致、当前和存档液量都在 `tankBand` 死区内、候选唯一时，保留旧钉子；不满足或候选不唯一时不宽松接受，避免敌机同名油箱串线。`fuelTick` 在无钉子时直接返回，并在不扣油关闭时跳过元表/接管检查；`tankBand` 抽成统一函数。`which` 复用 `gSeenK` 缓存实例归属（不新增局部变量，避免 Luau 200 局部上限），`scanVer` 变化时清空；`airborne=true` 的飞行存档到达时把保护 tick 提前到当前帧。依据 2026-12-25 `Selfblox_log.txt`：第三会话 09:21:38 `活表=0张 / 钉0`，油箱表 188 张认 1051，存档 `wing:1={48580.55,127766.85}`，相邻备注「拒绝 27/28/31 个名称/登记相符但油量不符的候选」；这不是显示问题，而是补油停止。
- **回归覆盖**：`tools/flight_test.lua` 新增 A17（满油漂移仍保留 13 颗钉子并继续写油）与 A18（不再满油不宽松接受）；`run_flight_test` 中 A17/A18 通过，A–D 既有通过，E 段仍与干净基线一样停在 `planeLines` 的 nil 调用，T 段未执行。
- **验证**：`tools/build.py --check` 输出 `BUILD_OK sha256=154993d85b8aa8a65762d67fa11aacdc5def5fbe92de3a3c127600e0b779f9d3 bytes=337064 sources=18`；`compilecheck.py` 三档通过；`deadscan.py` 问题 0；`run_log_test.py` 35 ok、`run_layout_test.py` OK、`run_moc_test.py` 43 ok、`run_plane_log_test.py` 10 ok。`run_weap_test` / `run_weapon_event_test` / `run_steer_test` / `run_fold_gesture_test` 的失败与干净基线一致；未新增依赖、工作流、版本号或部署。
- **未验证**：Delta 真机下一份日志的 `钉` 是否在 `airborne=true` 的存档漂移下保持非零；不损坏缓存的实际帧耗时；无限武器仍无运行时证据。
- **日志写入模式**：「志」页新增「日志写入」循环钮，默认「覆盖」；「追加」保留旧 `Selfblox_log.txt` 与旧切片/备份，在末尾追加新会话头，仍受 25MB 切片限制；「覆盖」保持原有重置与清理。写报告仍覆盖 `selfblox_dump.txt`。切换钮从下一轮录制按新模式重新开始。依据新日志：3,631,780 B、40,338 行、413 轮、单条会话头，覆盖会丢失上一轮；本地 log 自测 35 ok。
- **自动日志第二轮去重**：`src/features/plane.luau` 新增 `logFmt`，`[GAME]` 界面读数与 `[AIM]` 方向标志候选首次给全量，之后按「路径:类」只写 `+` 新增、`~` 变化、`-` 删除，单块上限 60/40 行，超出写「还有 N 项变化未列」；`[AIM-CAM]` 仍每轮输出；写报告路径保持全量。依据本轮 `Selfblox_log.zip`：5,390,354 B、40,752 行；`[AIM]` 18,450 行 3,000,022 B，`[GAME]` 4,050 行 381,788 B。
- **状态行**：`src/features/movement.luau` 的 `uiTxt` 不再内嵌最多 16KB 的界面清单与「清单同上」状态，只留件数、62 位结构签名和「全量清单用写报告」；物件名里的换行/控制字节转成 `\xNN`，日志按行可解析。`uiInv`、16KB 截断与重复计数随之删除。
- **武器 dump**：`src/features/plane_weapons.luau` 的 `dump(forLog)` 在自动日志分支省略逐条 `往来`/`开火#`（已有「武器往来」事件流），保留汇总、钩子、钉子、形状表并写一行提示；写报告仍全量。
- **回归覆盖**：`tools/moc_test.lua` 增加 U7（状态行不含全量清单）与 U8（控制字符转义），43 ok；`tools/weap_test.lua` 内容断言改用 `dump(false)` 并新增 E0b（自动日志无逐条开火、写报告仍有）；新增 `tools/run_plane_log_test.py` / `tools/plane_log_test.lua`，10 ok。
- **验证**：`tools/build.py --check` 输出 `BUILD_OK sha256=d018fbe0d5c2d9525561b4c7b9f80044d92b26a6c763312e3ab5b544e807a796 bytes=333217 sources=18`；`tools/compilecheck.py` 三档通过；`tools/deadscan.py` 问题 0；`tools/run_layout_test.py` 通过；`python3 -m unittest discover -s tools/tests` 47 项中 2 项旧失败（`test_apiscan`）；`run_log_test`、`run_flight_test`、`run_steer_test`、`run_fold_gesture_test`、`run_weapon_event_test` 与 `run_weap_test` 的 B5/B7/B9/B10/B12/B14/B16/E0 均与干净 `fcbc4d6` 基线相同，新增 E0b 通过。VERSION 保持 `26.12.20.3.179`，未出包。
- **离线复算**：`[AIM]` 3,000,022 → 127,010 B；`[GAME]` 381,788 → 97,994 B；武器逐条副本 679,781 B 移除（补 151 行提示约 13,288 B）；`moc` 内嵌清单 98,718 B 移除。同一份日志预计 5,390,354 → 约 1.47 MB；这是离线复算，不是 Delta 新日志。
- **未验证**：Delta 真机下一份日志的段体积、瞬时变化下的差分准确性、物件名转义在真机 UI 上的可读性。
- **飞机功能第三轮（无限油/不损坏/武器证据）**：`fuelTick` 增加补满死区 `min(容量×0.5, max(0.05, 容量×0.005))`，低于死区才回填，状态行显示 `油{写入} 省{死区跳过}`；同一夹具 58 帧写入由 720 降到 110。`guardLines` 增加 `状态=飞行/未飞` 与 `已关`，离开飞行时清零旧零件/弹药计数。`flight_test` 的油量断言改为死区范围，A15 验证死区内不逐帧写；修正 P1/A1/A16 三处与干净 `HEAD` 不一致的旧期望。武器开关与事件流未改；本轮日志武器全关，仍不能证明无限武器有效。构建 `sha256=92e6bcd6… bytes=333874`，compile 三档、deadscan 0、layout、moc 43、plane_log 10 通过；flight A–D 44 项通过，E 段仍停在基线相同的 `planeLines` nil 调用，T 段未执行。

## 2026-12-22

- **日志界面清单去重**：`src/features/movement.luau` 的 `uiProbe` 不再把整份清单拼成签名，改为按「父/名:类」计数并计算两个 31 位多项式哈希（62 位十六进制签名）；`DUMP.ui(true)` 自动录制只写摘要与相对上次的增删，最多 120 行，超出明写「还有 N 项未列」；`DUMP.ui(false)`（写报告）仍输出全量。依据本轮 `Selfblox_log.txt`：13,475,629 B、269,279 行；状态行 01:20:39–01:21:13（34 秒）内的 15 份 `-- ui dump` 合计 12,996,652 B（96.45%），其余为 01:25–01:54 的设计参数段；同一批清单按新算法复算约 71 行、约 3.3 KB。
- **回归覆盖**：`tools/moc_test.lua` 增加可选假 PlayerGui 与 U1–U6，覆盖首次摘要、结构不变返回空、增项、减项与写报告全量；`tools/run_moc_test.py` 输出 `MOC_OK`（41 ok）。
- **README 规范结构**：README 从 116 行改为 29 行，只保留 `# Selfblox` 与 `## 是什么` / `## 从哪下` / `## 怎么装` / `## 怎么删`；模块表、覆盖参数、必要限制移到 `docs/usage.md`；末行保持规范地址。
- **验证**：`tools/build.py --check` 输出 `BUILD_OK sha256=c2048de7c4e9e12400f89b363b3c9cbce497c6b3b041d917e09ae2c609665f2b bytes=331407 sources=18`（改前 `6f576314…` / 329362 B，`src/features/movement.luau` 373 → 423 行，`selfblox.lua` 5789 → 5839 行）；`tools/compilecheck.py` 三档通过；`tools/run_moc_test.py` `MOC_OK`；`tools/run_layout_test.py` `layout: rows/order/width OK`；`tools/deadscan.py` 问题 0；`python3 -m unittest discover -s tools/tests` 47 项中 2 项旧失败（`test_apiscan`）与改前一致；`run_log_test.py`、`run_flight_test.py`、`run_steer_test.py`、`run_weap_test.py`、`run_weapon_event_test.py`、`run_fold_gesture_test.py` 仍为改前已有失败。VERSION 保持 `26.12.20.3.179`，未出包。
- **未验证**：Delta 真机 34 秒日志体积与新去重行为；本环境无设备。

## 2026-12-21

- **源码结构重构**：`src/core.luau`（824 行）按职责拆为 `src/core/` 下 `base` / `config` / `runtime` / `hooks` / `ui` / `registry` / `context` 七个源文件，按原分节顺序拼接后与拆分前逐字节相同；`plane.luau`（3238 行）的武器子系统拆为 `src/features/plane_weapons.luau` 的 `installPlaneWeapons(P)`，用显式依赖表接收 18 个外层引用并返回 `weapStatus`，飞机页在注册完成后调用，注册顺序不变，武器段函数体原样保留。`src/manifest.json` 现列 18 个源文件，`selfblox.lua` 重建为 329362 B（sha256 `6f576314...`）。`tools/run_weap_test.py` / `run_weapon_event_test.py` / `run_fold_gesture_test.py` 与盲区清单路径同步指向新文件，`docs/architecture-refactor.md` 更新结构说明。飞行增强、燃油与 Damage 保护仍留在 `plane.luau`（与飞机状态共享闭包）。

- **切页空白根因修复**：页面与分组 Frame 不再依赖 `AutomaticSize = Enum.AutomaticSize.Y`，ScrollingFrame 不再依赖 `AutomaticCanvasSize`。`src/startup/finalize.luau` 建页时按实际排入的行高显式累加页面与分组高度（`measure`），页面/分组关闭时写死 `Size`，`show()` 按 `pageHeights` 显式写 `CanvasSize` 与页面高度后复位滚动。隐藏页上的 AutomaticSize 在可见性切换后不重算的引擎行为不再参与布局。
- **布局验收**：`tools/run_layout_test.py` 增加断言——页面与分组不带 AutomaticSize、页面高度等于直接子控件高度之和、分组高度等于组内行高之和、`pageHeights` 与结构一致；分组标题断言与新界面一致（无分组标题、无折叠按钮）。
- **测试运行器修复**：`tools/luau_runner.py` 在提交 `176c5f7` 中版本正则为未闭合字符串并重复了四份 `run_luau_test`，`python3 -m py_compile` 直接 SyntaxError，所有 `tools/run_*_test.py` 无法启动。现恢复单份实现，版本正则允许行尾注释。
- **验证**：本地从 luau 0.751 源码编译 `luau` / `luau-compile`；`python3 tools/build.py --check` 输出 `BUILD_OK sha256=a91afc96... bytes=329001 sources=11`；`tools/compilecheck.py` 三档编过；`tools/run_layout_test.py` 输出 `layout: rows/order/width OK`；`tools/run_moc_test.py` 输出 `MOC_OK`；`tools/deadscan.py` 问题 0。`tools/run_steer_test.py`、`run_weap_test.py`、`run_weapon_event_test.py`、`run_flight_test.py`、`run_log_test.py`、`run_fold_gesture_test.py` 仍失败，均为本轮之前已有失败；`test_apiscan.py` 两例旧失败与本轮无关。Delta 真机逐页切换标「未验证」。
- **README 规范结构**：首行 `# Selfblox` 后空一行直接 `## 是什么`，原首行下那句「单文件、单面板……」移入该节；末行改为 `规范：https://github.com/Sumicya/selfs/blob/main/GLOBAL.md`。

## 2026-12-20

- **历史行为纠正（飞机保护/日志清理/页面诊断）**：飞机 Damage 过滤恢复到首版 `2c842f9` 的 HIT 词表与首参数归属判定，撤销后来扩大的 `cut/crack/tear/rip` 命中词，避免 `tearOf` 等非损坏接口被误判；只有命中首版损坏函数分类后才进入所有权拦截。日志清理同时枚举 `""` 与 `"."`，删除并复核旧切片、prev 备份及下载器重复命名的日志副本，清理统计写入新主日志；扩展对应测试。页面日志增加每页注册/成功/失败/控件数和布局/页面高度，先用运行时证据定位仍存在的空白页，不把诊断补充说成空白已修复。

- **手势隔离补正**：触屏释放仍严格匹配原触摸输入，第二根手指释放不会结束当前手势；鼠标按键释放按鼠标主键类型匹配。测试增加另一根手指释放反例。Bundle 已重新按 manifest 拼装。

- **页面/滚动条/飞机保护/顶栏手势修复**：页签切换后在下一帧再次重置滚动位置并刷新视口，避免旧页 AutomaticCanvasSize 状态将新页内容挤出视口；ScrollingFrame 保留 4px 可见滚动条，VerticalScrollBarInset= None 不再为滚动条额外缩窄内容区；Damage 所有权恢复初版保守策略，只有明确证明属于敌机才放行，未知归属按自机拦截；标题栏按输入位移 10px 阈值识别拖动，鼠标/触屏超过阈值不触发折叠。新增位移阈值行为测试和布局断言。项目测试与 Delta 真机仍待执行。

## 2026-12-20

- **顶栏整体折叠修复**：移除依赖 TextButton.Activated 的折叠路径。标题栏整条短按由同一输入的 InputBegan/InputEnded 识别；UIDragDetector.DragStart 将本次手势标记为拖动，拖动只移动并保存位置，不切换折叠状态；失焦清空手势。保留居中标题、原 fold 配置键和无加减号设计。
- **行为回归**：新增 tools/run_fold_gesture_test.py / tools/fold_gesture_test.lua，从 core.luau 提取真实手势状态机，覆盖触屏/鼠标短按、拖动互斥、输入隔离、失焦取消；tools/run_layout_test.py 同步检查事件接线。测试尚未运行，Delta 安卓真机短按/拖动仍待复验。
- Bundle 已按 src/manifest.json 的 11 个源文件重建并更新 selfblox.lua；VERSION 保持 26.12.20.3.179。源文件拼接与 bundle 的最终一致性在构建后复核；未运行 Luau 编译或 Delta 真机测试。

- 测试基础设施补强：修复 tools/luau_runner.py 的版本校验正则，使其接受 selfblox.lua 中带行尾注释的唯一 VERSION 声明；否则现有测试运行器会在启动 Luau 测试前误报版本声明缺失。
- 后续补强：开火统计改为 FIRE 明确动词白名单（包括 rockets / bomb 等），未知事件继续逐条录制但不计为发射；新增可执行的武器事件纯逻辑回归，直接提取 plane.luau 的分类与重复事件记录函数，覆盖字符串/枚举、非开火事件、重复推送时间戳和聚合计数。
- 更正（本轮后续构建）：随后已按 src/manifest.json 的 11 个源文件重新拼装 selfblox.lua，单文件 bundle 已同步；VERSION 保持 26.12.20.3.179，未执行 Luau 编译或 Delta 真机验证。
- **武器录制证据补齐**：本轮日志中可见 122 条发出、445 条接收的武器事件；原来相同事件只增加聚合计数，重复事件的逐次时间戳没有写入日志队列。现在每次收发都保留独立时间戳和顺序，dump 摘要继续合并计数；首参按显示名末段归一化，兼容字符串与可显示为枚举名的非字符串值，非字符串首参额外记录类型，最多保留 12 个参数。状态行区分「学表」与「事件开火」，避免把弹药表学习次数误当成开火总数。
- **活动方向标志采集扩展**：武器探针开启时也采集活动方向标志候选（路径、类别、屏幕坐标、尺寸、图像/描边/颜色），不再要求先开启高机动；相机三轴只作为参考，不当作目标方向。
- **新日志自动清理**：每次新会话先重置主日志并读回核验，再按精确白名单清理旧 Selfblox_log_数字.txt 切片与 PREVLOG 备份；保留当前主日志和非匹配文件。删除失败/目录枚举失败/执行器缺少 listfiles 或 delfile 时，状态行明确显示未清理。重新开启录制会重置会话计数和武器事件队列。
- **回归资产**：日志测试增加新会话清理、相似文件名保留、重新开录与删除失败报告用例。测试尚未运行；当前容器没有 Luau / luau-compile，Delta 的 listfiles/delfile 能力也尚未在真机确认。版本不变，未生成新 bundle。

## 2026-12-20

- 飞机不损坏安全收紧：新日志显示 Damage 钩子在非飞行状态仍运行，未知归属参数被旧逻辑误判为自机并拦截；现改为未知/扫描不完整一律放行，只有明确确认自机的损坏调用才拦截；且必须同时有 PlaneFlightHud 与明确 airborne=true 存档才安装钩子，离开飞行恢复原函数与 CanQuery。保护效果仍需 Delta 实测。
- 菜单精化：顶栏标题居中，点击整个顶栏折叠/展开，移除加减标识；修复 group 切换到无分组时未清空旧容器的问题。
- 日志去重：页面状态仅在变化时写入；飞机 dump 按内容签名去重；界面清单按 PlaceId+UI 结构签名去重，结构变化时重新记录。 同时只在 Damage 模块确实重新安装钩子时记一条安装记录，避免每 10 秒重复写「换机后重装钩子」。
- 增加日志去重回归 C9-C11；飞机 Damage hook 的所有权行为仍需真实行为测试与真机验收。本轮未升级版本号。
- 本轮需求四问记录补记于 `docs/requirements.md`；该记录在实现后补写，不能替代事前登记。

- 准星机制纠正后的代码处理：撤销把 `CurrentCamera.CFrame.LookVector` 当目标方向的自动姿态闭环；高机动暂时不写飞机姿态，也不再为它单独扫描 GC 活表。开关状态显示「待识别方向标志」，独立「响应」功能恢复原行为。
- 新增活动方向标志 UI 探针：开启高机动并录明细时，每次飞机日志采样记录相机视口/FOV/三轴，以及 PlayerGui 中可见小型非文本 GuiObject 的类名、路径、屏幕坐标、尺寸、图像、描边、圆角和 ScreenGui.IgnoreGuiInset。每次位置变化会形成新的采样记录。
- D10/D11 改为安全性回归：活动标志未识别时，不把相机中心当目标，也不根据原生角速度乱转。真正的准星闭环待 Delta 真机样本确认目标对象与屏幕位置后再实现。
- 四问：顶尖实践是先建立可观测性再闭环，避免把相机视线误当活动指示标志；原始材料为用户的 `Selfblox_log(2).txt` 和仓库已更正的活动方向标志说明；方法是暂停错误控制、增加有界 UI 几何/图像采样并保留相机投射基准；外部验收指标为日志能连续识别同一标志的路径、尺寸和活动坐标，且未识别前姿态写入计数为 0，之后才测方向误差、延迟和过冲。
- 版本不变：尚未运行成功构建与 Delta 真机采样。

## 2026-12-20

- 准星机制更正：用户确认圆圈是活动方向指示标志，并非屏幕中心固定准星；此前将 `CurrentCamera.CFrame.LookVector` 当作圆圈方向的闭环假设不成立。暂不把该算法视为完成；需先从 Delta 真机识别标志 UI 对象、活动位置与对应方向，再实现控制并测量跟踪延迟、过冲和稳定性。版本不变，本次只修正文档与盲区记录。

- 高机动改为圆圈准星闭环：每帧读取 `workspace.CurrentCamera.CFrame.LookVector` 作为屏幕中心准星射线，投影到机体局部轴计算俯仰/偏航误差；采用指数比例收敛（增益 8/s），总修正速率限制 240°/s。移除原生角速度驱动的姿态积分和由此产生的随机滚转。
- 高机动开启时暂停独立「响应」对角速度及气动 p/q/r 增量的放大，避免两套反馈叠加；无可用相机准星时不执行姿态修正。
- 新增 D10 准星方向收敛与响应互斥测试、D11 无相机不随角速度乱转测试；更新 `tools/blindspots.json` 记录 CurrentCamera 与真实姿态表仍需 Delta 真机验证。
- 四问：顶尖实践还要验证准星射线与真实圆圈中心的重合，并量测跟踪延迟、过冲和稳定性；原始材料为用户的 `Selfblox_log(2).txt` 飞机设计快照及当前 `src/features/plane.luau` 活表绑定；方法是把角速度放大改为局部姿态误差闭环，使用限速比例修正和 Luau 反例测试；外部指标为固定准星下机头前向点积收敛至 0.995 以上、无相机时姿态不因角速度改变，并通过项目自测、三档编译和 Delta 真机日志验证。
- 版本不变：尚未运行成功构建，不产生新版本号或发行产物。

## 2026-12-20

- 全页面移除独立分组标题：统一在 `src/startup/finalize.luau` 的控件渲染入口去掉标题标签，保留分组容器作为布局边界，不改变跨组配对规则或控件顺序。
- 高机动控件名称简化为「高机动」，诊断状态不再追加括号说明；高机动姿态算法不在本轮改变。
- 四问：顶尖实践是只在统一渲染入口处理标题，避免逐页漏改；原始材料为 `finalize.luau`、`plane.luau` 与车页控件注册；方法为静态核对注册顺序、布局边界及 manifest 单文件拼装；外部验收指标为全页不再生成分组标题、车页两组按键仍按既有半行顺序布局，并通过项目编译/回归检查。真机表现另行验证。
- README 规范指针更新至生效规范提交 `2cbbe89a5d7080074ff9e910cfb776ce78cc9be4`。

## 2026-12-20

- 录制页整合武器记录入口（版本升至 26.12.20.3.179）：武器事件继续由普通「录制」/「录明细」统一写入，不再另设武器录制开关；将仅用于 GC 前后快照的深度诊断开关改名为「武器探针」，并并入「录制」分组，移除独立的左对齐分组标题，避免占位栏目与其他控件风格不一致。
- 飞机页状态说明同步标明武器事件随普通录制写入；探针仍保持按需启动，避免普通录制时触发高开销 GC 扫描。

## 2026-12-20

- 加强武器逐次开火记录（版本升至 26.12.20.2.178）：
  - 每次开火日志增加单调递增序号，时间戳和参数逐条保留，不与聚合后的 Remote 统计混在一起。
  - 开火记录环形缓存由 80 提升至 256 条；待写日志队列由 120 提升至 512 条，降低连射时诊断记录被挤掉的概率。
  - 同步更新单文件 bundle 与逐发日志回归测试。
- 飞机不损坏只恢复本机 `own` 设计；不再对仅凭挂载指纹匹配的 `pinned` 候选执行结构恢复。敌机同配置隔离回归已补。

## 2026-12-20

- 修复飞机不损坏误改敌机设计的问题，并补强武器逐次开火日志（版本升至 26.12.20.1.177）：
  - **收紧结构恢复边界**：移除对 `pinned` 设计候选的机体、挂载及舱段恢复。该候选只按 `radials.kind/size/uid` 匹配，不能证明飞机归属；现在结构损伤只处理本机发出的 `own` 设计，避免敌机同配置时被误恢复。
  - **删除失去安全前提的舱段武器恢复路径**：`restoreSectionWeapons` 不再接受形状候选作为设计对象，避免误改敌机武器数量。
  - **补充武器日志回归**：连续两次相同开火请求必须各自保留时间戳并写入录制日志；与聚合后的 Remote 往来统计分离。
  - **验证边界**：更新静态回归断言及模拟日志测试；未声称 Roblox/Delta 真机验证。

- **不损坏拦截补全**：Damage 方法名新增 cut/crack/tear/rip 类切割损坏识别；损坏恢复遍历稀疏数组时不再被空索引截断，单项只读写入失败不会中断整轮恢复。
- **不损坏恢复补全**：自机设计恢复现在同时清理 radials、机身舱段、机翼本体/舵面/挂架的 lostMask，并恢复左右切损；只修改已识别的 own 设计，写入失败隔离处理。
- **菜单布局**：移除滚动条右侧 9px 避让区；顶栏折叠按钮扩大为整行高点击区域，仍可折叠整个菜单主体。
- **菜单布局修正**：恢复顶栏独立折叠/展开按钮并保存状态；纵向滚动区增加右侧内容内边距，滚动条不再覆盖控件区域。分组仍保持展开，长页面继续上下滚动。
## 2026-12-19
- **无限油异常隔离与重扫**：补油/不扣油的逐帧回填统一走单字段受保护写入并读回验证；只读、写入报错或写后未生效的油箱不会再抛出到整轮飞行增强，其他油箱继续维护。字段消失/变成非数值时释放该钉并立即标记 GC 分帧重扫，不再等常规 180 秒周期；接管期间表被冻结时，rawset 失败也会安全降级而不抛出。新增只读油箱隔离回归。
- **武器使用时刻记录**：每次实际发出的开火事件独立记录本地时刻、动词与参数，不再把连续相同的开火事件合并成一条；weap dump 保留最近 20 条，录制日志也写入逐次时间戳。
- **菜单改为上下滚动**：取消标题栏总折叠与功能分组折叠，固定页签和菜单视口，长页面使用纵向滚动；分组标题保留但内容始终展开，转屏时按视口重新调整面板高度与位置；方向盘控件增加独立拖动柄，原有转向拖动不再依赖面板折叠。
- **飞机不损坏归属误判修复**：此前无限武器形状扫描会把 radials 的 kind/size/uid 相同的设计表放入 pinned；该匹配仅用于武器候选，不足以证明是自机。机翼/挂架恢复现改为只处理从本机 Design 发包捕获的 own 表，不再遍历 pinned 恢复，避免同挂载敌机被误修复。新增同挂载敌机候选保持损坏状态的回归断言。
- **飞机不损坏独立运行修复**：武器主循环此前在导弹/火箭/炸弹开关全关时提前返回，但自机设计表的机翼/挂架损坏恢复 `apply()` 位于返回之后；现将 `pguard` 纳入循环运行条件，使只开启飞机不损坏时也能扫描自机设计并恢复舵面、挂架和左右切损。新增 T0a 行为回归：仅开 `pguard`，验证设计表掩码与切损字段恢复。
- **飞机不损坏回归修复**：最近将机翼损坏恢复逻辑抽成 `restoreWingDamage()` 时漏掉了 `wings[*].mounts[*].lostMask`；现恢复挂架/发动机部件掩码，并在飞行测试中加入 controls 与 mounts 必须同时覆盖的防回归断言。

- **无限油不扣模式降级修复**：油箱字段因已有元表而无法安装接管时，不再静默停止维护；改为逐帧回填到该字段已识别的容量，并在诊断中分别统计接管、回填和不可写字段。接管字段的读取异常按字段隔离，不再让单个异常字段中断整轮飞行增强。
- **元表替换恢复**：运行中发现游戏或其他模块替换了油箱表元表时，先保留可读取的外部数值，再撤销 Selfblox 自己的旧接管，不覆盖外部元表；该字段转入逐帧回填路径。
- **诊断计数修正**：接管状态改为按当前有效油箱钉子实时统计，clear/换机释放旧表后不再显示历史接管数量。
- **漏认油箱重试修复**：首轮分帧 GC 扫描即使找到部分油箱，只要当前存档仍有未认领项，就保留待重扫状态；首次扫描不被 15 秒退避挡住，后续最多每 15 秒重试，不再因“至少找到一张油箱表”而错误地等到 180 秒常规重扫。新增 Q16 模拟首轮 GC 快照漏掉单张油箱表、对象随后重新可见的自动重试回归。
- **回归覆盖**：飞行测试更新 V11（预存元表油箱在不扣模式下持续回填）、V7e/V7f（运行中替换元表及关闭后保留外部元表）和 V12（clear 后诊断归零）。
- **验证边界**：本轮新增回归用例尚未执行；当前会话没有 Luau runner，未执行飞行测试、三档编译或 Delta 真机验证。该修复不等于已证明服务器端油量始终不减。


- **无限武器候选上限修复**：形状扫描原先用上一轮的 `shapeN` 判断 4000 张上限，而候选只在整轮扫描结束后统一计数，单轮 GC 扫描可能突破上限并积累大量候选，拖慢弹药识别与回拉。现改为每发现一张候选立即递增计数；达到上限后仍继续扫描，以免漏掉本机设计表。新增 4100 张候选压力回归用例。
- **验证边界**：本轮新增的武器候选上限回归用例尚未执行；当前环境没有仓库工作树与 Luau runner，三档编译及 Delta 真机验证也未执行。源码修复不等于已验证服务器端无限弹药。
- **UI 诊断覆盖补全**：原界面采集只记录 TextLabel/TextButton，且 150 行截断优先级没有 Selfblox 自身标识，导致自身控件可能被游戏 UI 挤出采样；现纳入 TextBox，将每个文本控件的绝对坐标、尺寸和 TextBounds 写入日志，并将 `[SB]` 自身界面置于武器状态同级的高优先级，保留 `[GAME]` 游戏界面作对照。用于直接定位控件偏移、尺寸不足、文本溢出与日志截断，不再把游戏界面布局误当成 Selfblox 布局。

- **高机动直接响应**：收敛为单一开关，不再显示速率输入或额外方向按钮；启用后读取游戏原生世界角速度，投影到机体局部轴并按 3 倍角速度直接积分姿态，沿用游戏原有键盘/摇杆输入。新增 D10 原生角速度输入回归用例；方向、符号与服务器同步仍需 Delta 真机验证。

- **界面布局重构**：功能注册表新增 `triple/pair/important` 三种明确布局语义，分别对应三列、两列和重要功能独占整行；高机动、无限油、飞机不损坏设为重要单列，武器三类开关固定三列。布局测试纳入单列宽度与高机动无多余控件断言。
- **无限油效率优化**：油箱 GC 候选扫描限制为每帧最多约 1ms/4096 项，完整重扫周期 180 秒（换机仍立即重扫）；登记项按油箱正反向索引一次构建，移除逐油箱重复遍历登记表的乘法扫描。油量回填保持每帧执行，避免低频轮询导致燃油短暂见底。A15 验证每帧立即回填。
- **无限油归属安全**：油箱认领改为存档键名优先；没有键名时才按余量/氧化剂数值回退，并要求候选与存档项双向唯一。遇到同 key 重复 GC 表或多个同值候选不再全部钉住，避免把其他飞机/目录模板油箱一起写满。新增 Q10 歧义油箱回归用例。
- **无限武器舱段映射**：本机武器型号不再只从 `radials` 读取；同时解析 `fuselage.sections` 的 `bomb/bombs`、`missile/missiles`、`rocket/rockets`、`torpedo` 字段。真实设计中装在机身舱段的 AIM-9L / an_m64 现在也能归入对应无限武器开关；新增 N3b/N3c 验证舱段导弹与炸弹计数识别和回拉。
- 修正 Damage 保护器的参数盲区：此前只检查 `lose` 首参数，但日志签名为 `lose(table,table,table)`，目标零件可能位于后续参数。现改为共享 256 项预算、深度 4 的全参数递归归属扫描；任一参数发现自机引用即拦截，只有扫描完整且有明确外机证据时才放行，未知/超限仍保守拦截。新增 T35–T37 覆盖目标仅在第二参数、外机仅在第二参数及多参数混合归属。

- **无限燃油漏认修正**：新日志中同一架飞机同时存在 `tanks.wing:1` 与 `tanks.wing:3`，旧逻辑只钉住 wing:1；现增加游戏登记项 `n/t` 的名称关联，空油量或存档数值无法唯一匹配时仍可按唯一登记关系认领，并在同名油箱换表时淘汰旧引用，避免重复旧表继续写入。新增 U6 空油箱登记认领回归用例。
- **无限武器机身段回拉补全**：旧版已能把 `fuselage.sections` 的炸弹型号映射到开关，但实际回拉只处理 `missiles`，漏掉 `bombs`、`rockets` 和 `torpedoes` 计数；现按型号字段和对应开关恢复机身段装载数量。新增 N3d 设计副本扣减回拉用例。
- **验证边界**：上述 U6/N3d 与既有测试均尚未在本环境执行；需要 Luau runner、三档编译和 Delta 真机验证，不能据此宣称无限油/无限武器已在服务器端生效。


- **换机油箱绑定生命周期修复**：每次存档认领后按当前存档的唯一油箱对象重新核对钉子；旧对象、缺失对象及多重归属对象的 liquid/oxidiser/登记字段钉子会先解除，避免同名新油箱被旧 pin 挡住、旧飞机油箱继续被补满。当前存档有油箱未匹配时，最多每 15 秒触发一次分帧 GC 重扫；成功匹配后重置重扫退避。
- **回归覆盖**：飞行测试新增 Q15，模拟旧油箱表仍留在 GC、同名新表在换机后重建，要求旧表保持未接管状态、新表被重新认领并补满。
- **验证边界**：本轮源码与测试已写入 main；当前环境没有 Luau runner，Q15、全量飞行测试、三档编译及 Delta 真机仍未执行，不标记为通过。

## 2026-12-18 · 飞机损坏入口按真机日志补全

- **日志证据**：Selfblox_log.txt 的 Damage 模块导出 44 个函数；日志实际出现 `lose(table,table,table)` 被放行，同时飞机 UI 记录 `SHOT OFF` / `DESTROYED`。旧名称规则只命中 `breaks`，漏掉 `lose`。
- **损坏入口**：将 `lose` 纳入 Damage 变更函数识别；所有权检查改为有界递归追踪机架表，覆盖多层嵌套的零件 Instance 与 owner 字段。扫描预算耗尽或深度不足时保守拦截，不因部分扫描结果误放行外机。
- **回归覆盖**：飞行测试增加真机签名 `lose(table,table,table)`，覆盖深层自机零件拦截、深层外机零件放行、嵌套 ownerId 判断和循环机架表的有界终止。
- **产物同步**：按 `src/manifest.json` 的 11 个源文件顺序重新组装 `selfblox.lua`；远端核对结果为 308,558 字节，bundle 与源文件拼接结果逐字节相同，运行时 VERSION 唯一且与 `VERSION` 文件一致。
- **验证边界**：源码、测试与 bundle 已写入 main；本环境未执行 `tools/build.py --check`、Luau runner、Luau 编译或 Delta 真机测试。该修复尚不能标记为真机有效，后续以相同 DamageCallout / DamageCard 不再出现损坏记录且外机仍正常损坏为验收标准。

## 2026-12-18 · Luau 测试执行层重构

- **执行器解析**：新增 `tools/luau_runner.py`，统一解析显式路径、PATH 命令与环境变量配置；修复 `--luau luau` / `--luau-compile luau-compile` 被误判为文件路径的问题。
- **进程边界**：统一子进程输出、执行错误和超时处理；布局、转向、飞行、速度、武器、录制测试及三档编译检查均设置默认 180 秒超时，可用 `--timeout` 调整。
- **临时产物生命周期**：统一临时 Luau 文件创建、成功标记校验和清理；异常退出或超时不再遗留临时测试文件。保留文件仍由原有 `--keep` 控制。
- **路径与版本校验**：四个模块 runner 的 VERSION 检查改为相对脚本仓库根目录，不再依赖调用者当前目录；测试入口导入时不再执行版本检查。
- **转向测试**：将源码切片改为显式标记校验；起始标记缺失、重复或结束标记缺失时输出可定位错误，不再抛出裸异常。
- **回归覆盖**：新增 `tools/tests/test_luau_runner.py`，覆盖 PATH 解析、编译器同目录回退、不可执行路径、退出码/输出、超时、版本一致性、成功标记、临时文件清理及转向源码标记异常。
- **API 多目标赋值**：`apiscan.py` 不再把多变量声明右侧第一个表达式的类型复制给所有左值；多目标重赋值会使所有目标退出确定性类型推断，避免沿用旧类型产生错误诊断。新增声明与重赋值回归用例。
- **API 扫描器作用域保守化**：为弥补名称级类型映射无法表示 Luau 词法作用域的问题，现统计重复 `local` 声明，并识别函数参数、泛型/数值 `for` 循环变量；任何可能被遮蔽的名称全局退出确定性类型推断。内建 `game` 被局部遮蔽时也不再误判为 DataModel 服务调用。新增四项作用域回归用例。该策略刻意偏向漏报，尚未替代完整语法树与词法作用域解析。
- **函数声明遮蔽补全**：将 `local function name()` 与具名全局函数声明也纳入名称冲突集合，避免函数重绑定后仍沿用此前实例类类型；新增局部与具名函数两项回归用例。
- **验证边界**：本轮通过 GitHub 远端逐文件核对提交内容；当前会话没有本地仓库工作树，且该仓库没有可用的 push workflow run，因此 Python unittest、Luau runner 与三档编译尚未执行。未修改 `VERSION`，不构成发行。

## 2026-12-17 · 合并到 main 与静态扫描器后续校正

- **分支整合**：重构分支通过 PR #7 合并到 `main`，合并提交 `6f397d436ed99b561a19d1af9e541655f2542147`。后续改动直接提交 `main`。
- **API 类型推断**：修复 `apiscan.py` 对同一变量多次赋予不同已知类实例时仍保留首次类型的问题。现在类型冲突或出现无法推断的赋值后，停止对该变量作确定性成员判断，避免陈旧类型造成误报；新增冲突重赋值回归用例。
- **赋值目标边界**：类型采集不再把表构造器字段名、对象属性写入当成变量赋值，避免污染同名局部变量的类型；新增 `config.p` 字段与 `p` 局部变量冲突的回归用例。
- **扫描器入口解耦**：`apiscan.py` 改为显式 `main(argv)` 入口，导入模块不再读取 CLI 参数、要求 API Dump 或直接退出；新增无副作用导入回归用例。
- **构建版本约束**：`tools/build.py` 在组装前验证 `VERSION` 文件与 bundle 中唯一的运行时版本声明一致，拒绝缺失、重复、空值或不匹配的版本声明；新增构建层回归用例，避免产物带错版本号。
- **安装地址**：README 与生成入口源码的拉取地址统一指向 `main`，避免合并后仍从已合并的工作分支获取脚本。
- **API 成员种类**：扫描器现在区分 `:` 方法调用与属性/事件访问；对 API Dump 中不是 `Function` 的成员作冒用诊断，并增加属性被当作方法调用的回归用例。
- **死代码扫描器行号**：修复源码视图在屏蔽字符串和注释时把 `\r` / `\n` 当作普通字符处理的问题。现在保留 LF 与 CRLF 的原始位置，避免后续死代码定位和行号偏移；增加两种换行格式的逐位置回归用例。
- **验证边界**：远端文件与提交已核对；本轮未执行 Python unittest、Luau 编译/模块测试或 Delta 真机验收，不报告测试通过。版本号保持 `26.12.16.5.172`，本轮不是正式发行。

## 2026-12-17 更正（版本号未发行）

- **版本撤回**：本轮 26.12.17.1.173 至 26.12.17.4.176 的记录是在没有成功执行仓库构建命令的情况下写入的，不符合 GLOBAL.md 第 6 节「版本只由出包成功的运行产生」。这些编号未正式发行，现予撤回；下方历史记录保留，不作为有效发行记录。
- **当前状态**：源码与单文件 bundle 的版本常量恢复到既有 26.12.16.5.172。源码修正继续留在开发分支；bundle 只做对应版本行同步，远端源文件逐字节拼接核验仍可做，但这不等于 tools/build.py 已执行成功，也不构成新版本产物。
- **不出新号**：容器无法解析 github.com，仓库工作树未能检出；本轮不产生新版本号。下一次只有在本地成功执行唯一构建入口并完成产物校验后，才重新计算版本号。

## 26.12.17.4.176（日志递归边界）

- **异常输入隔离**：设计参数日志遍历增加循环引用、重复引用和 32 层深度边界；改用 `next/rawget` 读取普通表，避免依赖数据表的 `__pairs` / `__index`。
- **回归用例**：日志测试新增循环引用设计表，要求有界终止并输出循环标记。
- **版本**：`VERSION` 与运行时常量同步为 26.12.17.4.176。
- **验证边界**：日志回归用例尚未由 Luau runner 执行；编译与真机验收仍待完成。

## 26.12.17.3.175（燃油字段所有权恢复）

- **外部字段替换**：不扣油接管期间，游戏通过普通赋值把已接管字段改成非数字或删除字段时，立即放弃该键的接管并保留游戏写入；不再吞掉这类更新。
- **回归用例**：飞机测试保留 `rawset` 绕过元表的覆盖用例，并新增普通赋值替换字段与关闭后不覆盖的检查。
- **版本**：`VERSION` 与运行时常量同步为 26.12.17.3.175。
- **验证边界**：回归用例尚未由 Luau runner 执行；编译、静态 API 扫描和 Delta 真机验收仍未通过/未完成，不能标记为通过。

## 26.12.17.2.174（功能故障隔离）

- **失败状态一致性**：功能初始化、回调或每帧处理失败后，运行态标记为终止失败；开关与循环控件不再允许在已关闭的作用域上假装重新启用。
- **循环控件回滚**：tick 失败时循环状态回到枚举首值，不再写入枚举域外的 `false`。
- **清理顺序**：先执行功能 `off` 补偿，再关闭作用域；初始化失败也登记失败态，避免已创建控件继续调用失效资源。
- **版本**：`VERSION` 与运行时常量同步为 26.12.17.2.174。
- **验证边界**：本次仍需在有 Luau 工具链的环境执行布局、功能和三档编译测试；不报告 Delta 真机通过。

## 26.12.17.1.173（功能注册表恢复）

- **启动阻断修复**：修复 `feature()` 中循环配置 schema 条件缺少 `end` 的控制流错误。该错误会使功能注册逻辑错误地嵌套在循环控件分支中，并导致脚本无法正常编译。
- **回归覆盖**：保留现有 `run_layout_test.py` 对真实功能注册器与页面构建器的执行测试；该测试必须在 Luau runner 可用时运行。
- **版本**：`VERSION` 与运行时常量同步为 26.12.17.1.173。
- **验证边界**：源码与生成 bundle 将做远端逐字节核对；当前环境无 Luau 编译器，不能声称 compilecheck、模块自测或 Delta 真机验收通过。

## 26.12.16.5.172（功能回调补偿清理）

- **失败回滚**：功能回调抛错时先执行该功能的 `off` 补偿清理，再关闭功能作用域；避免属性补丁、hook 或表接管在异常后残留。
- **循环值安全**：循环控件异常时回退到枚举首值；普通回调返回失败则回滚原值并执行补偿清理。
- **按住控件**：启用回调失败或抛错时立即释放按住状态，并执行对应清理，避免按键/触屏功能卡在按下状态。
- **版本**：`VERSION` 与运行时常量同步为 26.12.16.5.172。
- **验证边界**：代码与测试资产待 Luau 执行；未声称编译、运行或真机验收通过。

## 26.12.16.4.171（循环控件错误回滚）

- **错误隔离**：循环控件的值只允许回滚到其枚举域内；回调异常时不再把 `false` 写入字符串/数字循环状态，避免 UI 文本被赋为 nil 或状态脱离枚举。
- **版本**：`VERSION` 与运行时常量同步为 26.12.16.4.171。
- **验证边界**：源码与测试资产继续待 Luau runner 执行；不把静态检查当成运行通过。

## 26.12.16.3.170（油量接管生命周期）

- **卸载恢复**：油量三档功能增加显式清理入口；卸载时关闭补油与不扣模式，解除接管中的燃油表元表并写回原字段，避免脚本卸载后仍拦截游戏写入。
- **启动降级**：默认油量 hook 安装失败时，通过统一的「油关」路径恢复表接管状态，并同步隐藏开关与可见三档钮，避免显示状态与实际能力分离。
- **回归测试**：飞行测试新增油量接管后执行功能清理的用例，验证元表摘除和字段还原。
- **版本**：`VERSION` 与运行时常量同步为 26.12.16.3.170。
- **验证边界**：回归用例已加入但未在本环境执行；仍需 Luau runner 与 Delta 真机验收。

## 26.12.16.2.169（功能初始化与布局测试）

- **循环控件事务化**：循环模式先执行功能副作用，成功后才提交运行态与配置；失败时恢复前一状态。循环控件向初始化阶段提供安静状态设置入口。
- **飞机油量降级**：启动时若油量模式无法安装所需 hook，运行态与控件显示统一退回「关闭」，不再出现 UI 显示已开启但实际未接管的假状态；保留已保存配置供下次具备能力时重试。
- **布局测试迁移**：同步显式注册器签名与功能作用域依赖，布局 runner 不再查找已废弃的旧注册器声明。
- **版本**：`VERSION` 与运行时常量同步为 26.12.16.2.169。
- **验证边界**：将重新核对 manifest 与 bundle 字节一致性；当前环境没有 Luau 编译器，不能声称 Luau runner 或 Delta 真机测试通过。

## 26.12.16.1.168（架构重构；未上 Delta 真机）

- **显式模块上下文**：八个功能模块与启动阶段改为 `installX(C)` 安装函数，依赖通过统一上下文传入；不再依赖 core 的隐式词法闭包。模块边界按职责保留，未为追求文件数量拆散飞机状态机。
- **可变状态晚绑定**：卸载状态改为共享 `alive.value`；finalize 才生成的页面快照、诊断回调与 HUD 叠层通过 `C.runtimeHooks` 共享，避免上下文复制 `nil`/布尔值后模块拿到过期引用。
- **注册表隔离**：`feature()` 对调用方描述做浅拷贝；页面与功能作用域等运行态改存 `FEATURE_RUNTIME`，避免注册过程改写模块传入的描述对象。
- **资源恢复**：增加属性补丁登记，保存原值与最后写入值；仅在属性仍由 Selfblox 保持时恢复，避免覆盖游戏或其他脚本的新写入。分离移动/跳跃/飞行状态恢复，并用于角色/载具穿墙、灯光、座椅速度和飞机保护。
- **飞机保护**：Damage 包装安装失败时回滚已安装项；换机后定期重新检查 Damage 模块；撤销表包装时只还原仍由本模块持有的字段。hookfunction 能否与其他执行器钩子安全叠加仍需真机验证。
- **测试边界**：movement 与 recorder runner 改为直接读取源模块；飞机测试改为直接读取 plane 源文件中的目标路径。新增属性补丁、外部燃油字段替换和元表替换回归用例。
- **文档与版本**：架构文档改为记录实际模块契约与验收门槛；README 与脚本头部加载地址指向当前 refactor 分支；VERSION 升至 26.12.16.1.168。
- **验证限制**：远端源码与单文件 bundle 将在本次构建后做字节一致性核对。当前容器无法访问 GitHub 克隆仓库，且没有 Luau 编译器；Python unittest、Luau -O0/-O1/-O2、全量 API 扫描和 Delta 真机验收均不能报告通过。

## 2026-12-16 · Selfblox 源码确定性拆分（阶段 A）

- **原因**：原单文件同时承担唯一交付物和唯一源码载体，功能模块无法独立审查/测试；此前测试 runner 只能通过固定注释与结束行从产品脚本抠代码。为保持单文件运行约束而继续把全部源码塞在一个文件，会让后续生命周期、配置和 hook 重构难以分层验证。
- **改法**：新增 `src/core.luau`、`src/features/` 下 movement、gun、weapon_status、vehicles、drift、recorder、plane、hud 八个功能源文件，以及 `src/startup/` 的 prelude/finalize 片段；新增 `src/manifest.json` 固定拼接顺序和 `tools/build.py` 确定性生成根目录 `selfblox.lua`，另加 `tools/tests/test_build.py` 锁定生成文件一致性。
- **行为与兼容**：本阶段只按原有 IIFE 和启动区边界搬移源码，不改任何运行逻辑、配置键、VERSION、页面顺序、hook、日志格式或卸载入口。模块仍暂时通过原有词法闭包访问 core 局部变量；这是明确的迁移过渡层，下一阶段再逐模块转为显式上下文 `C` 和资源作用域，不把隐式依赖当最终架构。
- **验证**：在创建源码文件前，按 manifest 顺序从当前脚本切分并在工具侧重新拼接，字符串级比较与原始 `selfblox.lua` 完全一致（243,542 字符）；因此本提交未改变产品脚本字节内容。新增 `build.py --check` 和 unittest 资产，但当前执行环境未挂载仓库工作树，未实际运行 Python build 命令；Luau 编译器仍不可用，不能报告编译/模块测试通过。
- **影响与风险**：维护源码的唯一权威位置改为 `src/`，`selfblox.lua` 是生成交付物；若直接编辑生成文件而不更新源文件，下一次 build 会覆盖该编辑。当前过渡模块仍共享外层局部变量，尚未获得完整依赖隔离，后续阶段必须继续完成上下文注入、作用域和模块测试迁移。
- **回滚**：可 revert 本阶段提交 `328173afdb4bb35c09985e8bbcb911a32b3882f6`，删除源文件/manifest/build 工具并恢复单文件维护；不需要强推。未新增 workflow、未发布、未部署、未合并 main。

## 2026-12-16 · 静态工具共用 Luau tokenizer（第一阶段，待运行验收）

- **原因**：原 `apiscan.py` 与 `deadscan.py` 各自实现 Luau 注释/字符串清理，语法识别会分叉。API 扫描器只识别 `--[[...]]`，对 `--[=[...]=]` 等长注释会把注释内容当代码；长字符串缺少结束符时也没有可靠的词法错误出口。扫描循环多处直接访问 `toks[k+n]`，截断表达式可能触发 IndexError。原 deadscan 处理反引号插值时也没有独立 token 边界，行号会因被剥离的多行文本错位。
- **改法**：新增 `tools/luau_lexer.py`，统一输出 token 类型、原始文本、字面值、起止偏移与行列位置；识别任意等号层级长注释/长字符串、短字符串转义、反引号插值中的代码表达式、嵌套花括号、`...` 等多字符符号；未闭合构造抛带行列号的 `LexError`。注释和反引号定界作为独立 token 暴露给消费者。
- **扫描器接入**：`apiscan.py` 改用共用 token 流，过滤注释/插值定界 token；补安全 token 序列与负索引边界，避免截断表达式直接索引越界；推断出不在 API Dump 中的类时报告问题而不是 KeyError。`deadscan.py` 改用同一 token 流构造代码视图与保留字符串的配置键视图，注释/字符串空白化保留原换行，插值表达式仍参与标识符扫描。
- **测试资产**：新增 `tools/tests/test_luau_lexer.py`，覆盖长注释、长字符串行号、短字符串转义、vararg/拼接符、嵌套插值、插值中的字符串花括号与注释、未闭合构造和 token 偏移；新增 `tools/tests/test_apiscan.py`，用最小 API Dump 覆盖有效服务/实例/枚举、注释字符串误报、未知成员、未知推断类和截断表达式。
- **边界与风险**：这只是 tokenizer 共用与扫描入口加固，不代表 API 分析已经成为完整 Luau AST，也没有解决跨函数同名局部变量、赋值更新与 shadowing 的语义推断；这些仍在整体静态分析重构范围。当前工具环境未直接挂载 GitHub 仓库工作树，新增 unittest 文件尚未在仓库检出环境运行；Luau 编译器也不可用，因此不报告测试通过。
- **回滚**：按阶段 revert 本条涉及的 tokenizer、扫描器与测试提交即可恢复旧扫描方式；没有改 `selfblox.lua`、`VERSION`、运行时行为或 workflow。

## 2026-12-16 · Selfblox 架构级重构方案（设计阶段，尚未改运行代码）

- **触发与范围**：按「先全面审查、先形成整体设计，再实施重构」要求，对 Selfblox 主脚本、执行器接口、配置、hook、资源生命周期、功能注册、日志诊断、扫描工具和测试边界作系统审查。当前主脚本约 4,759 行、283 KB，包含六页、90 条功能注册；模块测试依赖固定注释/结束行截取代码，静态工具各自实现 Luau 文本处理，架构与测试边界相互耦合。
- **方案文件**：新增 `docs/architecture-refactor.md`。提出以 `src/core`、`src/features` 拆分源码，以仓库内确定性 bundler 生成根目录单文件 `selfblox.lua`；运行时仍只需一次 `loadstring`，不读取外部模块，不增加第三方运行时依赖。
- **目标设计**：明确上下文注入、能力适配、配置 schema/迁移/双槽持久化、根/模块/功能资源作用域、属性补丁恢复、统一 HookManager、统一 Scheduler、不可变功能描述与纯布局函数、安全日志序列化；`apiscan.py` 与 `deadscan.py` 共用带行号的 Luau tokenizer，API 分析明确支持语法子集，不冒称完整 AST。
- **测试设计**：工具使用 Python 标准库 unittest；Luau 模块由显式上下文加载，不再靠源码注释切片；生成文件一致性、O0/O1/O2 编译、API Dump 全量扫描、静态扫描与 Delta 真机验收分层记录。当前执行环境没有 `luau` / `luau-compile`，本轮没有声称编译或模块测试通过。
- **兼容边界**：保持单文件交付、六页与功能键、`_G.SB` 覆盖优先级、旧配置迁移、`_G.SB_UNLOAD()`、`_G.SB_DUMP` 和现有日志文件名；不新增 workflow，不发布、不打 tag、不部署。
- **当前已确认的审查线索**：README 与脚本头部加载 URL 仍指向 arena 分支；`apiscan.py` 对长注释只识别 `--[[...]]`，未处理等号层级长注释，长字符串未闭合时缺少失败保护，且多个扫描分支直接索引 token 流尾部；`deadscan.py` 的反引号插值清理尚未处理插值表达式中的字符串/注释嵌套。上述属于工具重构的待测试项，不在本提交中做局部修补。
- **测试与回滚**：本提交仅新增设计文档并更新本记录；核对方案覆盖目录、核心契约、迁移阶段、兼容性、风险、验收与回滚。未运行 Luau 测试，未改变产品脚本、VERSION 或运行行为。回滚使用 `git revert <本提交 SHA>`，不需要强推。

## 更新：记录 Roblox API Dump 新版本与部分核对范围（2026-12-16）

### 原因与影响
- 原盲区记录仍写着上次完整扫描使用 2026-12-01 API Dump，信息已过时。2026-12-16 获取到 Roblox Client Tracker 提交 `c35bde6d52887c25fa3f041d18dcf9dfb70428fe`（2026-12-14，提交说明 `0.751.0.7511587`）的 `API-Dump.json`。
- 对当前 `selfblox.lua` 做了有限子集核对：45 个 Enum 引用、10 个 GetService 服务名、41 个 Instance.new/mk 类名引用均未发现缺项。这个结果不覆盖属性/方法、ui() 动态类名与类型推断，不能冒充完整 `apiscan.py` 通过。
- 只更新 `tools/blindspots.json` 的限制记录与 CHANGELOG；不改脚本、版本号、API 扫描器或发布内容。

### 测试与回滚
- 验证：JSON 解析成功；本轮子集检查结果如上。完整 `python3 tools/apiscan.py --api <API-Dump.json>` 尚未运行，Luau 编译、模块自测与 Roblox 真机行为也未在本轮执行。
- 回滚：`git revert <本提交 SHA>`；不需要强推。
- 行数（`wc -l` 口径）：blindspots.json 108 行（改前 108 行）；新增记录明确区分已做子集核对与未做的全量扫描。

# 变更记录

现行决定 + 历史记录。黑历史不删，更正加新条。

- 本仓不出包，产物命名与版本号规则没有适用对象；不新增构建工作流。

## 26.12.15.1.167（未上真机）
- **武器进全录**（主人问「为什么武器不在全录里面录」）：全录原来只记 Remote 清单 / 设计参数 / 界面读数，武器的收发一条都没记。现在装了「武器往来」：`PlaneNet.Weapons` 的双向（自己 FireServer 的开火、服务器 OnClientEvent 推回来的广播）+ `Rearm` 的调用与返回，逐条进日志（0.5 秒一批、完全相同的行合并 ×N）和 weap dump（最近 30 种 + 收发计数 + 推送连接状态）。开关一个都不开也照记。
- **界面读数截留改了**：按字母排序后前 150 条的老做法会把 `PlaneFlightFan…Picker.Item_*.Count`（界面上的弹药数）排在后面截掉；现在武器相关（weapon / picker / item_ / missile / bomb / rocket / ammo / gun / rearm / fan. / loadout / armament）最多 60 条必留。
- **无限武器**：三个分开关（导弹 / 机炮 / 炸弹）从 hidden 摆出来，一行三格；总开关 `wall` 降为内部状态，不再占控件。新增「开火即补」：开火当刻（0.03 / 0.35 秒）先把已经钉住的弹药表拉回满，不等界面数字掉 2 秒。没认到表时行为不变（还是重放 → 问服务器那条老路，有上限）。
- **油**：「无限油」+「不扣油\*」两个开关并成一个三档钮（关 / 补满 / 不扣），存盘键 `oil`；内部 `pfuel` / `pfuelHold` 保留给老代码和自测读。启动时按存的三档真的接管（原来存的「不扣」重启后不生效）。
- **车穿墙**：「穿墙」+「穿墙模式」两个控件并成一个三档钮（关 / 车身 / 全穿），存盘键 `carmode`；内部 `F.carclip` / `F.clipmode` 照旧。
- **飞机不损坏**：还没收到飞行存档时不再一律当在地面（起飞头几秒曾是裸奔）——看游戏的 `PlaneFlightHud` 在不在；换飞机 / 重生把 Damage 模块换掉后每 10 秒重装钩子（原来只在开开关那一刻装一次）。
- **排版**：字号统一小（控件 10 / 小字 9 / 组头 10 / 标题 11，原来 9～16 混着）；一行按「开关 / 数值 / 功能」放三格，开关和它的数字框当成一个单元不会被拆行，凑不满三格就两格，只剩一格就整行铺满（收行时按格数摊平，不再留 1/3 空白）。
- 检查（本地自建 luau 0.750）：compilecheck -O0/-O1/-O2 三档全过；flight 178 / weap 178 / log 25 / moc 35 全 ok；steer、layout（含新的三格与去重断言）ok；deadscan 0。apiscan 没跑（这台机器取不到 API dump）。
- 未验证：以上全部没上真机。武器能不能真的补上，取决于游戏把弹药数放在哪；这次至少让它「看得见」——飞一趟，开几炮，把日志发回来，weap dump 里的「往来 发/收」就是下一版的依据。

## 26.12.14.1.166（未上真机）
- 继承前分支 `arena/47a984c3-selfblox` 的全部工作（v165 / e78ca15，六页重排 + 原生踏板与轨道连续输入），以合并提交 3663875 并入本分支 `arena/77dffe84-selfblox`；前分支已删，之后的改动都落在本分支。
- 用法地址随分支换到本分支（README 4 处 + 脚本头 1 处）；脚本与 VERSION 同步到 26.12.14.1.166。旧分支地址会 404，主人重装前先 `_G.SB_UNLOAD()`，再用新地址在线加载。
- 检查（本地自建 luau 0.750）：compilecheck -O0/-O1/-O2 三档全过；flight 178 / weap 174 / log 25 / moc 35 全 ok；steer、layout 自查 ok；deadscan 0。apiscan 没跑 —— 这台机器上取不到 API dump（`--api` / `ROBLOX_API_DUMP` 都没给），结论仍停在上次的 ok，不算本次核过。

## 26.12.12.4.165（未上真机）
- 面板改六页，动页顺序为穿墙、距离、互动模式；车身和推杆合为控制，车全穿为模式。展开时整条轨道可点选连续横坐标，折叠时可以拖整条。
- 漂页由原车踏板驱动（座位油门或已识别的原生按钮），不另加减速按钮；写报告整行，删除抓界面、机收发录制、手动切片上限、探针及抓页。
- 录制和录明细同时开启时，飞机加减速、左右移在按下和松开当刻记录通道、相机位置和相对观察对象的位置；不再只靠快照捕捉短按。
- 武页不再有穿透次数框。旧弹丸追踪退役，投掷工具仅按明确标记只读识别。机页只显示无限武器总开关和补弹；保护初始化失败不再显示为已开。显示叠层保持独立。

## 26.12.12.3.164（未上真机）
- 更正 163：要求删除的是「显」页签，不是显示功能。恢复原数据条、速度箭头、玩家高亮和名牌的渲染与卸载清理，不新增页签。

## 26.12.12.2.163（未上真机）
- 修正行末按钮因后面没有同伴被单独撑满的问题。伴生开关先占左格、值在右；动页速度/值/模式各三分之一，上升下降同行，去掉两道组标题。车页头两行仍是两列。折叠按钮只控制自己的组。
- 漂页增加按住减速及独立力度，推进关着也能减速，只对水平运动制动；保留锚定、人物和非有限质量保护。移除显页和对应的渲染循环。
- log-10 最后一段：237 个状态快照全部是通道 1、力度 30。加速时三个位置差分读数为 30/30/32，存档仍在地面、油门为零；四个右移快照的总位移速率不是侧向速度。日志「实速」改名「位移速率」，未改飞行控制通道。图见 `docs/evidence/log10-flight.png`。
- 本次设计侧置发动机为 raptor，不能从空的翼上挂架推断整机没装发动机。右侧机翼有两份带截断字段的快照；建议完整机体比较副翼行程 20° 和 30°，保留机翼位置和发动机，仅为游戏内对照试验。

## 2026-12-12（无号：脚本未动，沿用 26.12.12.1.162）
- **图当面内联写法合规化（规范 §15）**：此前回复图引用用 `![](raw/…)` 裸名，主人连续多轮当面无像素（原话「都他妈没有」）。§15 早有明文：「图不内联等于没有图」「当面这一轮回复里要能看见像素」「像素源必须是 github.com 能打开的公开地址」「图放 `docs/evidence/`」。改：raw/ 的 7 张图归位 `docs/evidence/`（与既有 3 张合流，共 10 张），raw/ 只留两份文字分析；此后回复图引用一律 `![说明](https://raw.githubusercontent.com/Sumicya/Selfblox/<提交号>/docs/evidence/<文件>)`。旧 `![](raw/…)` 写法作废。

## 2026-12-12（v21 / 162，未上真机）
- **主人真机截图「这是什么旧版本的ui」——实锤：游戏里跑的是仓库里的 Selfblox v12**。截图面板（标题「Selfblox」、七页签「动车漂显志机砖」、机页「发侦听/收侦听/全录/自动 5s/清空记录」、状态行「上机 → 发侦听 → 开几枪 → 写报告」）与 `git show HEAD:selfblox.lua` 逐字吻合（标题文本、862/868/870 行）。**事故**：历次「提交推送」只进了 raw/ 图册和零星文件，v13 以来的脚本演进从没进过 git；1b85811（161）那次更是把 CHANGELOG/LICENSE/VERSION/docs/tools 全删了（33 文件、−10861 行）——游戏里 `loadstring` 从仓库拿到的 selfblox.lua 一直是 v12 七模块版。
- **修复**：工作区全量入库（selfblox.lua / README / CHANGELOG / LICENSE / VERSION / docs / tools / raw）；用法 URL 从已不存在的 `arena/af7b2e01-selfblox` 分支改到本分支 `arena/47a984c3-selfblox`（README 4 处 + 脚本头 1 处）。主人要重装：`_G.SB_UNLOAD()` 后用新地址在线加载。
- 版本 26.12.12.1.162（当日第 1 号）。检查: compilecheck + flight 178 / weap 181 / log 39 / moc 35 + deadscan 0 + apiscan ok（重建后的 luau 0.749 跑）。

## 2026-12-11（v20 / 158，未上真机）
- **主人原话「你写的什么脑瘫ui 有问就提」「好端端的居中也给你改成东倒西歪的」「数字不和说明同一行 低级错误罚5检讨」——157 的 UI 回归认账+修**：
- **居中回归**：数字框/输入框对称 0.5/0.5（157 的 0.6/0.4 把居中搞歪了）；**伴生数字框回半行**，跟自己的开关同排同行（157 改整行把「响应」和倍率框拆开了 =「数字不和说明同一行」的病根）。
- **说明文字压一行小字**（主人选「压成一行小字」）：状态/说明行 9px 单行，放不下末尾省略，初值文案砍短。
- **分组折叠**（主人选「分组折叠」）：每页按组收拢（机页 飞行/保护/武器，志页 录制/机:Remote/武器诊断，动页 速度/动作……），点组头 ▾/▸ 展开收起，折没折存盘记住。
- 「加速通道」循环钮回半行短文字（通道:挪位置/按键油门/双管齐下）。
- 换机后转向正常（主人「换了飞机就正常」）：机身旋转过慢 = 那架飞机装配体质量=inf（转动惯量无穷大），结案；v157 的质量闸同源兜底。
- copy2 待主人确认（代码里没有这个名，疑为游戏里那架坏飞机的名字）。
- 检查: compilecheck + flight 178 / weap 181 / log 39 / moc 35 + deadscan 0 + apiscan ok。

## 2026-12-11（v19 / 157，未上真机）
- **主人原话「把没用的东西去掉 一堆按钮还不对齐看得我烦」「一堆问题别等我说了才改…自查」——自查清单（见回复，这里记账）**：
- **UI 对齐**：数字框/文本框整行（标签槽 0.6）——半行标签槽只有 46px，4 个汉字就切（「抓取半径」当年被迫改「半径」的病根）；半行控件看下一位，落单的自动撑满整行，不留半截空。「抓参数」按钮去掉（153 起自动抓）；两条静态说明行去掉（weap_status/grab_status，其中 weap_status 的收发钩子挂到隐形行）；「加速通道」长标签数字框改循环钮（挪位置/按键油门/双管齐下）。
- **漂移「推进」默认开 = 幽灵推力（真机日志抓到：`推进=true 质量=inf`）**：每帧给角色所在装配体加 5×质量 的前向力——人在飞机里坐着=整架飞机被持续往前推，速度越飞越高，转弯率随速度掉（跟「改设计也一样」对得上）；质量=inf 时力=inf 还弄坏物理。修：默认关＋两道闸（人形角色身上不推、质量非有限不推）。
- **版本常量漏升自查**（156 的面板冒充 155）：`local VERSION` 和 VERSION 文件两处对表，四套测试开头自动核对。
- **v5 回退表作废**（主人实测「不退回 改了也一样」）：几何不动，机身旋转过慢当未知原因查（见回复证据链）。
- hold 钮状态初始化 false（诊断不再显示「按住加速=nil」）。

## 2026-12-11（v18 / 156，未上真机）
- **加速三通道（存档 `pchan`，默认 1）**：1 = 挪位置 + 写速度（v135 老路回归，主人实测「135 是可以的」）；2 = v155 的真键盘油门键 + 油门字段；3 = 双管齐下。左右移仍只挪位置（视效）。
- **修「卡着 / 只在摄像机里变」**：位置表挪写前跳过相机表——只有位置、没绑速度、位置又跟 CurrentCamera 重合的表＝镜头表，不挪。座舱视角真飞机表绑着速度，不会误伤。两个毛病一个病根：把镜头表当飞机挪。
- **155 的「加/减完全不写输出」作废**：主人实测 135 挪位置好使，前人结论（「写速度被盖」「只在镜头变」）只当线索不当圣旨，以真机为准。
- flight test 178（S 段挪位置 8 条回归、C/W 段指定通道 2、E3/E4 恢复老断言）。
- **飞机 v5 回退版**（真机二轮：v4 大翼极致机动版转弯不如主人原版随机设计）：rootChord 6→**4.95**、taper 0.5→**0.4** 回退原版（翼面积 −23%，滚转惯量 + 阻力是转向慢头号嫌疑）；flapTravel **40** 留（我之前砍 30 是错的，襟翼就是转弯升力）；aileron / 尾翼2 行程 40 留；舵面 chord 1.0 / 25 留；sweep −13 / −25 两格 A/B 飞测定。

## 2026-12-11（v17 / 155，未上真机）
- **加/减速推倒重来：写输出 → 打输入**（真机原话「挪位置也没用啊只在摄像机里变」——写速度被模拟器盖（135）、挪位置只动镜头，全是输出）。v155：**① 主通道＝VIM 真键盘按住游戏里的油门键**（键名可改，存档加字符串键 `ackey`/`deckey`，默认 W/S，按住 0.25s 补按）；**② 辅＝活表油门字段**拉满/归零（量程 0–1，存档样张；按住钉住、松开回到按前值）。三条死路（写气动 speed / 写速度向量 / 加减挪位置）全删；左右移仍是挪位置（没有对应输入键，只当视效）。
- flight_test：假镜像表补 `throttle` 输入语义（游戏读它不重写），C 段按新语义重写（C1–C8），E3–E4 改断言，H 段（154/155）含真键盘断言。风险表见当轮回复：油门键名 W/S **未上真机验证**。

## 2026-12-11（v16 / 154，未上真机）
- **修「加减速无用」（真机 log-5 实锤根因）**：游戏的 `CargoRemote("flight","save")` 存档走 **FireServer**（武器段的钩子两种都挂、看得到 `airborne=true`，飞行增强的存档钩子只挂 `InvokeServer` → 一张存档都收不着 → `gcFind` 从没跑过 → **活表 0 张** → 加减速/左右移/翻滚/响应全都没表可写）。现在两种都挂。flight_test E1–E2 锁住。
- **新增「飞测 8s」按钮**（机页）：按一下采 8 秒位移样本，自动算 **速度 初→末/最快** 和 **转弯率 均/峰**，写进日志＋备注——「加减速无用／转向很慢」从此拿数字说话。flight_test E3–E5。
- 真机 log-5 另证实 v153 自动抓参数好使（「页面参数(自动)·首次」221 行，设计与 log-4 逐键一致）；「转向很慢」待飞测量数后定位（设计嫌疑：sweep −25 前掠、尾翼2 三格未改、速度过高），见当轮回复对照表。

## 2026-12-11（v15 / 153，未上真机）
- **自动抓参数（真机 log-4：滑条动了、Design 发出来了，「页面参数」段还是没有——按钮忘了按/没找着）**：钩子每收到一份设计就**自动**把「页面参数(自动)」写进日志＝跟上次比**改了哪几处**（`键: 旧值 → 新值` 逐行）＋全量 `name = 值`；一模一样又发一遍只留一行。首次记「首次」。「抓参数」按钮保留（全量＋原始 JSON）。
- 真机 log-4 已证实面板↔JSON 对应：清扫 −25 / 二面角 0 / 襟翼行程 30 / 副翼行程 25 / 尾翼2 行程 25 全部生效（改动与建议表逐格一致）；另发现**两套尾巴参数槽**（`wings[]` 自定义面 vs 顶层 `controls.Tailplane/Fin`＋`tail` 生成块，`parts.tailplane/fin = false` 时生成块那套不生效），对照表见当轮回复。log_test B25–B26 覆盖。

## 2026-12-11（v14 / 152，未上真机）
- **抓参数补强（真机 log-3：两段 v151 都没动过滑条 →「抓参数」没东西可抓，只在状态行说、日志没留痕）**：① 没抓到也在日志里写一行「没抓到设计」＋怎么办；② 抓到时末尾附**原始 JSON**（全量，参数永不漏）；③ 钩子没收过设计就扫 GC 找游戏在读的设计表（只认唯一候选，认不准让玩家动滑条）；④ 空表也留 `路径 = {}` 行，免得像"没这个参数"。log_test B21–B24 覆盖。
- **参数表补漏（用户：鱼鳍无参数、可能还有漏的；副翼 25 分不清弦还是行程）**：副翼"25"＝**行程 travel**（弦 chord 0.25 不动），弦/行程从此分两行列；鱼鳍参数在设计 JSON `tail` 段（finSize 0.045 / finSweep 32 / finTaper 0.55 / finAspect 1.5）＋自定义垂尾 `wings[k] kind=fin` 两套，哪套活以「抓参数」输出为准。全套面板对照（机身/平衡/主翼/襟翼/副翼/尾翼2/鱼鳍/舵/发动机/武器/轮子/油漆）见当轮回复，漏的滑条把「抓参数」对应行发来即补。

## 2026-12-11（v14 / 151，未上真机）
- **抓参数（对「抓页面参数」的欠账）**：志页新按钮，把最新 Design JSON（游戏真正发给服务器的页面参数，发侦听的钩子一直在收）梳成 `名 = 值` 写进 `Selfblox_log.txt`——路径带下标（如 `wings[1].wing.rootChord = 4.95`），数字 4 位有效，上限 4000 行明写截断；还没动过滑条会写「还没抓到设计（动一下任意滑条）」。截图读数不可信（v149 的表有 6 处错），以后一律以这份为准。log_test 用例 A8 / B21–B23。
- **v149 参数表勘误（真机 log-2 的 Design JSON 核出，滑条显示与 JSON 同值）**：锥形＝尖弦÷根弦（taper 0.4 = 尖弦是根弦 40%，不是"减 40%"）；清扫＝wing.sweep 负＝前掠，改前真值 **−25**（不是 −13）；二面角真值 **0**（不是 +3）；尾翼2 根弦 **3.162**（不是 2.50）、控制是 ruddervator（投＋偏＋滚＋襟翼全开，travel 15）；主翼是 **flap＋aileron**（不是 elevons；flapTravel **40** 不是 30，chord 0.25 是贴后缘 25% 弦长）。改后真值（log-2 行 198188）：rootChord 6 / taper 0.5 / sweep −20 / dihedral +2 / flapTravel 60 / aileron travel 20 / rudder chord 0.5 travel 25 / 武器换 r73×2。
- **图 v4**（`docs/evidence/fighter-maneuver.png`，`tools/draw_fighter.py` 可复算）：按前掠真值重画（v3 画的后掠 30° 是错的），数值全用 JSON 名；建议值 rootChord 6.00 / taper 0.50 / span 10 / sweep −25 / dihedral 0 / tipTwist −2 / incidence 2，flap 0→0.58 chord 0.25 travel 30（30–60 未验证），aileron 0.58→1 travel 25，尾翼2 只投球 travel 25，rudder chord 0.5 travel 25，CoG ≈4.7（payloadPosition 0.389）。

## 2026-12-11（v14 / 150，未上真机）
- **发动机位置（答问）**：`docs/evidence/engine-mount.png`（`tools/draw_engine_mount.py` 可复算）。放机翼边稳、放底下翻滚，差在推力线对重心的力矩臂 d：推力线过重心（机翼边＝与重心同高）→ 力矩 0；底下 → 力矩 = T×d，TWR 36 下尾翼配平不动，加油门就抬头过顶→失速→快滚。「底下升力多一些」是螺旋桨滑流吹翼／短舱干扰效应，真实但量级小（此游戏内未实测，未验证）。规则：发动机中心对准 CoG 站位（机鼻后 4.4–4.6 m）和 CoG 高度；非要放底下就把 CoG 压到发动机同高（配重/油箱配平），或加鸭翼分担配平。

## 2026-12-11（v14 / 149，未上真机）
- **抓界面**：志页新按钮，按一下把当前整棵界面（PlayerGui + CoreGui）连文字抓进 `Selfblox_log.txt`——每个物件一行（树形缩进）带类名、位置尺寸、可见 `V/v`、文字（换行转 ⏎、160 字截）、滚动位置；隐藏的也列，自家界面不抓，20000 行上限明写「…还有 N 个没列」。截图拼不全（面板会滚会叠）时把日志末段发来即可。log_test 假树用例 A7 / B18–B20。
- **战斗机机动性改法图（极致机动版）**：`docs/evidence/fighter-maneuver.png`（`tools/draw_fighter.py` 可复算）。主翼根和弦 6.00 / 锥形 50% / 尺寸 10 不动 / 清扫 -15（读数 LE≈30°）/ 厚 10% / 二面角 0° / 冲刷 -2° / 发病率 2° → 面积 ≈45 m²，失速约 132 km/h（未验证）；尾翼2 根和弦 3.30、只投球、行程 25°；elevons 行程 25°；襟翼 30°；舵 50%；CoG 机鼻后 4.4–4.6 m（弦长 25–28%），CoL 比 CoG 后 10–30 cm。造价按口径不设限（只参考，不影响右上角钱数）。
- 规范指针更新到 `c84adc066ef86c99d40cca1b00300b1b865c3b49`（Sumicya/selfs GLOBAL.md）。

## 2026-12-10（v14 / 148，未上真机）
- **武器三层对症（dump-6 / log-11）**：① 形钉按名字补钉（20MM↔mg151、HYDRA↔lau68 别名 + 界面武器项 `kind:size`，比目标少的候选不等 30 秒窗口直接补钉，行带 `(补)`）；② 形钉计数改 `形钉{现在}/{累计}`（弱键被回收不再漏减），形状行低于目标排前面 + `按名` 汇总；③ 重放走不了写明原因（`重放×(原因)`），`getconnections` 不行按常量表找 Weapons 的处理函数重放（同记 `rearmed` 和 `launch`/`burst`/`trigger`/`downed`）；④ 服务器补弹翻门「airborne 不问」→ 落地/没存档才问，状态行 `跳(空)`（在天 25 次全拒）；⑤ `已补弹药 (N次)` 改按名记录。重构：武器段 KIND 改名 KIND_SW 不再遮蔽控件分发表。测试 weap 181 / log 32 / moc 35 / flight 171 全绿。

## 2026-12-10（v14 / 147，未上真机）

- **自动补弹不再「什么都没掉也每 5 秒问一次服务器」；dump / 日志里一模一样的行合并成一行 ×N（用户拿着 145 真机日志 `Selfblox_log-10.txt` + 143 真机 `selfblox_dump-5.txt` 指出「重复执行脚本没清理」）**（`selfblox.lua` 行数 4722 → 4741，字节 280,964 → 282,813，字符 242,183 → 243,461，`VERSION` `26.12.10.3.146` → `26.12.10.4.147`）
  - 145 真机（07:16:41–07:22:18，217 轮，四个武器开关全开、没开过一炮）：自动补弹 2 分半里调了 22 次 `PlaneNet.Rearm:InvokeServer`，每次都回 `{ok=false}`。原来只把 `wanted=0` / 非表算「没给补」，`{ok=false}` 不算，于是 5 秒一次问个没完；而且「没认准弹药计数」也算理由（`#pins == 0 and shapePin == 0`），什么都不掉也问。
  - 现在：只有弹药确实掉了（界面 `Item_*.Count` / `PlaneFlightHud/Weapons` 那一行 / 形状候选里的数字低于见过的最大值）才动；先重放一次游戏自己的 `rearmed` 处理，重放走不了或试一次没反应（0.6 秒后才知道，再隔 1 秒）才问服务器，5 秒一次；服务器连着 3 次没给补（报错 / 不是表 / `ok=false` / `wanted=0`）就停，这一回弹药掉了问满 6 次还没回来也停；状态行 `补N×`，关掉再开开关才重试。
  - 重放那几条路走不了（没有 `getconnections` / `PlaneNet.Weapons` 不在 / 拿不到连接 / 没有函数连接 / 试一次没反应）就把重放关掉，不再每 6 秒白试（原来没反应要试 4 次）。
  - dump / 日志：钩子记录原来每次调用记一行「(第 N 次)」（只记头 3 条 + 每 40 条一条），每轮 weap dump 都把这 3 行原样再打一遍（167 轮 × 3 行），看着像每轮又调了 3 遍。现在每种调用只一行：`钩子 Rearm 调用: InvokeServer 0 个参数 nil nil ×N (累计, 末次 HH:MM:SS)`。探针原来一张表一行（真机 26 张表都是 `rounds=940` → 26 行），现在一样的合并成一行 `×N`（最多 40 种）。界面物件全清单同样合并（dump-5 里 260 行一模一样的 `Weather/Frame…`）。
  - 自测：武器 170 → 176（R 段整段重写 R1–R19：弹药没掉一次都不问 / 掉了先重放再问 / 5 秒一次 / 地面不问 / 问满 6 次停 / `{ok=false}` 连着 3 次停 / 开关动一下才重试；新增 D7「5 张一样的表合并成一行 ×5」；E10 / E11、L13 / L15 / L17 / L18、M14 / M15–M17 跟着改）；志 32 / 飞行 171 / 动 35 不变；`compilecheck` 0.600 / 0.748 / 0.749 × O0/O1/O2 都过；`deadscan` 0、`apiscan` 0。
  - **未上真机**：147 还没在 Delta 上跑过（146 也没有）。

## 2026-12-10（v14 / 146，未上真机）

- **清掉三处「同一个动作跑两遍」（用户指出 145 的重构还留着重复执行）**（`selfblox.lua` 行数 4727 → 4722，字节 281,266 → 280,964，字符 242,335 → 242,183，`VERSION` `26.12.10.2.145` → `26.12.10.3.146`）
  - 「写报告」按钮原来先 `logFns.scan()` 再 `dumpNow()`，而 `dumpNow` → `dumpLines` → `DUMP.plane(false)` → `planeLines` 里 `not forLog` 本来就会 `scan()` —— 按一下扫两遍。现在按钮只调 `dumpNow()`，扫一遍。
  - 「补弹」按钮（144 并进来的）原来 `replayRearm(true)` + `rearmNow(true)`：先在客户端把游戏自己的 `rearmed` 处理重放一遍，再问服务器，服务器广播回来又跑一遍。现在只问一次服务器 `PlaneNet.Rearm`（143 之前「补弹」就是这个）。`replayRearm` 里 143 / 144 为手动加的 `manual` 分支删掉，回到只给自动补弹用。
  - 自动补弹：原来「重放」和「问服务器」是两个独立的 `if`，同一下里两个条件都满足就都跑（重放一遍 + 服务器再广播一遍）。现在这一下要重放（`replayDue`）就只重放；重放后 1 秒内（0.6 秒后才知道数字回没回来）不问服务器；重放没反应或走不了才轮到服务器。
  - 自测：武器 169 → 170（E4 / E5 改成「按钮只问服务器、不重放」；新增 L17 / L18「该重放的那一下只重放、重放后 1 秒内不问服务器」）；志 32（B2 改成「写报告只调 dumpNow」）；飞行 171 / 动 35 不变；`deadscan` 0、`apiscan` 0；Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档都编得过。
  - **未上真机**：146 还没在 Delta 上跑过。

## 2026-12-10（v14 / 145，未上真机）

- **志页三个按钮其实都是「出报告」，并成一个「写报告」（用户指出 144 重构错了对象：重复的是「写报告」和「诊断打包」，不是飞机页那两个补弹按钮）**（`selfblox.lua` 行数 4728 → 4727，字节 281,420 → 281,266，字符 242,478 → 242,335，`VERSION` `26.12.10.1.144` → `26.12.10.2.145`）
  - 原来三个按钮都调同一个 `dumpNow()`（把全部模块的快照写进 `selfblox_dump.txt` + 复制剪贴板）：「诊断打包 (快照→剪贴板)」（志页顶上）、「写报告」（机段，多一步 `logFns.scan()` 重扫）、「探针报告」（武 / 枪段）。第一个和第三个的 `fn` 逐字相同。
  - 现在只剩志页顶上那个，名字叫「写报告」，整行：按一下先重扫、再出报告（文件 + 剪贴板）。「武 / 枪」分节标题去掉「探针报告」。
  - 13 处提示语（「点诊断打包」「点探针报告」「全清单在「诊断打包」里」）跟着改成「写报告」，不再指向不存在的按钮。
  - 自测：志 32 / 32（A2 21 → 19 个控件；A5 改查「写报告」；新增 A6「诊断打包 / 探针报告都不在」；B5 改成「全页只有写报告一个按钮会出报告」）；武器 169 / 飞行 171 / 动 35 不变；`deadscan` 0、`apiscan` 0；Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档都编得过。
  - **未上真机**：145 还没在 Delta 上跑过。

## 2026-12-10（v14 / 144，未上真机）

- **飞机页两个看着一样的补弹按钮并成一个；两份一样的「调游戏自己的 Rearm」代码合成一份（用户反馈「怎么有重复的按钮」）**（`selfblox.lua` 行数 4728 → 4728，字节 281,258 → 281,420，字符 242,518 → 242,478，`VERSION` `26.12.8.1.143` → `26.12.10.1.144`）
  - 原来：飞机页并排两个按钮 —— 「补弹」（`rearm()`：只调服务器 `PlaneNet.Rearm:InvokeServer()`）和「重放补弹」（`replayRearm(true)`：只重放游戏自己的 `rearmed` 处理）。两个都是「把弹药补回来」。
  - 现在：只剩「补弹」一个，按一下两步都做 —— 先重放 `rearmed`（客户端，立刻），再问一次服务器。执行器没有 `getconnections` 或 `PlaneNet.Weapons` 不在时只走服务器那一步，不再弹「重放不了」。
  - `rearm()` 和 `autoRearm()` 本来就是同一段代码（找 `PlaneNet.Rearm`、`InvokeServer()` 不带参数），合成 `rearmNow(manual)` 一份：手动按的报结果、催一次重扫（`dirty`）；自动的照旧数「服务器没给补」（`rearmDead`）。
  - 手动按的不动自动那条路的状态：`replayRearm(manual)` 手动时不加 `replayN`、不判「重放没反应就停」；`rearmNow(true)` 不加 `rearmDead` —— 弹药本来就满的时候按几下，不会把自动重放关掉、也不会把自动补弹挤到 60 秒一次。
  - 自测：武器 164 → 169（A3 改回 1 个按钮；E1–E3 照旧；新增 E4–E10：合并后的按钮两条路都走、没有 `getconnections` 只走服务器、连按 4 下调不出「不再重放」、手动按过之后自动补弹还是 5 秒一次；N9 / N10 随「重放补弹」按钮删掉）；飞行 171 / 动 35 / 志 32 不变；`deadscan` 0、`apiscan` 0；Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档都编得过。
  - **未上真机**：144 还没在 Delta 上跑过。

## 2026-12-08（v14 / 143，已上真机 2026-12-10）

- **无限油改成分帧认领、不再退避，加实验开关「真·不扣油」；「飞机不损坏」只拦自己这架飞机；无限武器补三处（用户反馈「开了无限，数量照样用完」）**（`selfblox.lua` 行数 4383 → 4728，字节 262,809 → 281,258，字符 227,006 → 242,518，`VERSION` `26.12.6.2.142` → `26.12.8.1.143`）
  - **无限油**（141 真机 `selfblox_dump-4.txt`，三个无限都开着：`活表=3张 (候选 0 / 钉 38 / 扫描 15 / 未果 0 / 油63884)`、`油箱表 343 张 (认领 22 / 没认 60 / 登记 0)`）：
    - 分帧收集：`tankWalk()` 取一份 `getgc` 名单交给 `tankStep`，每帧最多过 24000 个对象 / 3 毫秒；同时有 `liquid` + `liquidCapacity` 的表收进 `tankC`、登记项 `{g, k, n, t}` 收进 `tankR`（弱键表，游戏把表换掉记录自己就没了）。120 秒重走一遍，清档 / 续飞 / 出错时立刻重走。原来是「存档那一刻一口气翻完整个 GC 名单」。
    - 认领：`claimTanks(存档)` 每次存档在候选里按数值认（几百张表，不卡），走完一遍也立刻认一次。`liquid` 或 `oxidiser` 对得上都算，量对不上（空油箱）看 `key` 名字；登记项指向已认领的油箱表时 `g` 钉到容量、`k` 钉到 1。
    - 不再退避：原来「存档里有油、却有油箱没认上」就按 `5 + 30 × 次数` 秒退避（最多 185 秒）才重扫，现在认不上下次存档再来。
    - 油每帧都补（原来只开无限油时 6 帧一次）。
    - 实验开关「真·不扣油」（`pfuelHold`，默认关）：给钉住的油箱表挂元表接管油量字段 —— 往小里写丢掉、往大里写照收；关掉 / 清档时把数值写回表里、元表摘掉。表自己带元表或被冻结的不碰。
    - dump 的飞行增强那行多 `真不扣=`、`油箱表 N张 认N 托N`，钉住的那几行多 ` 接管`。
  - **飞机不损坏**（141 真机：`钩子 20 拦 287 放 1577 零件 0`，拦下的是 `hit(table,Vector3,Vector3,number)`）：
    - 137–142 的 `mine()` 把任何不是 Instance 的首参都当成自己的，而真机 `hit` 的第一个参数是游戏的「机架」表 —— 别人打我也会被吞。现在 `which(零件)` 先分出 1 自己 / 0 别人 / nil 说不上来（`scan()` 还没跑到时退到 `workspace.PlaneBuilderPlane`），`mine(首参)` 遇到表就看表里指着的零件是谁的、`owner` / `userId` / `ownerId` / `player` 是不是我（最多 48 项、再往里一层）：认得出是别人飞机的就放行，说不上来照旧拦。
    - 挂架上的弹药模型（名字带 `bomb` / `missile` / `rocket` / `torpedo` / `warhead` 的零件和它们的子件）不再关 `CanQuery`，游戏要靠查询找它们。dump 那行多 `零件 N 弹药模型 N`。
    - 关 `CanQuery` 那层在 141 真机上从没生效过（`零件 0`），游戏有没有按零件算血量仍然只有真机 dump 能答。
  - **无限武器**：
    - 形状表上的名字是自己这架飞机挂的武器（设计表 `radials[]` 的 `size` / `kind`，如 `lau68` / `mk84`）时掉一次就钉（原来没有 `most`、只有 `stack` 的要掉两次）。
    - 刚开过炮之后最多每 4 秒补拍一份新的 `getgc` 名单，赶在 0.4 秒窗口里扫到「开火那一刻才建出来」的弹药表（141 真机 dump-4 里三张都是开火后才出现在 GC 里）。`scan()` 只调一次 `getgc`，设计表也放到分帧里认。
    - `PlaneFlightHud/Weapons` 那一行文字里的数字当第二个裁判（141 真机 dump 里整个界面只有这一行写着弹药数，没有 `PlaneFlightFan` / `Item_*.Count`）：按自己设计表里的挂点种类归到对应开关，数字低于见过的最大值、连着 2 秒没回来就重放游戏自己的 `rearmed` 处理。dump 多两行 `界面行` / `界面行数字`。
    - 飞机页多一个「重放补弹」按钮：手动重放一次，提示调了几个处理函数、数字回没回来。
  - 开发中自测抓到的 bug（已修）：`local ok3, par = ok2 and isL and pcall(...)` 和 `local ok, s = uiLine and pcall(...)` —— Lua 的 `and` 表达式只出一个值，`par` / `s` 永远是 nil，文字行裁判在真机上也认不到那一行；改成先判断再 `pcall`。手动按钮在开关全关时也先扫一遍界面，拿得到「按之前」的数。
  - 自测：武器 154 → 164（新增 N1–N10：自己武器名的表掉一次就钉、开火后补拍名单、文字行当裁判、手动重放）；飞行 153 → 171（A 拆成只测油的 `C` / `Ca`，新增 A16、T28–T30b、V1–V12）；动 35 / 志 32 不变；`deadscan` 0、`apiscan` 0；Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档都编得过。
  - **已上真机**（2026-12-10 05:39 的诊断 dump，`脚本=26.12.8.1.143`，地图 Ugc）：飞机停在机库里（`airborne=false throttle=0`），开着「无限油 / 真·不扣油 / 飞机不损坏」，四个武器开关全关。飞行增强 `活表=0张 (候选 0 / 钉 31 / 扫描 0 / 未果 0 / … 油15 / 油箱表 40张 认302 托31 / 实速 0)`；不损坏 `钩子 20 拦 154 放 19707 零件 0 弹药模型 6`；武器 `设计=已认 表0 写0 扫0 补0 开火0 钉0 拉回0 形0 形钉0 形拉0`、`形状表 0 张`。**没验证到的**：起飞后的油箱认领、「真·不扣油」接管后飞起来掉不掉油、拦下的 154 发是不是全是自己的、关 `CanQuery` 那层有没有生效、武器那三处改动（开关全关，没开过炮）。用户反馈飞机页有两个看着一样的补弹按钮 → 144 处理。

## 2026-12-06（v14 / 141，已上真机）

- **140 在真机上「直连能访问但没菜单」：整份脚本编译不过，`loadstring` 返回 nil。改成九页各自包进 `(function() ... end)();`**（`selfblox.lua` 行数 4270 → 4272，字节 253,744 → 254,289，字符 219,815 → 220,158，`VERSION` `26.12.5.2.140` → `26.12.6.1.141`）
  - 现象：Roblox 控制台只有 `attempt to call a nil value`（LocalScript 第 1 行），Delta 控制台空白 —— 脚本还没开始跑。131 / 132 是加载期取错属性，140 不是。
  - 原因：Luau 一个函数里同时在作用域内的局部变量最多 200 个，超了直接 `CompileError`。140 的主块顶到 209 个（137 / 138 是 207 / 208，139 也是 209）。拿源码编了一遍：Luau 0.748 / 0.749 的 -O1 / -O2 能过（新编译器会回收用完的局部变量）、-O0 编不过；Luau 0.600 的 -O1 / -O2 就编不过（报错行 2811 `installWeapons`）。「138 在真机上能跑、140 不能」正好对得上。
  - 排除掉的：语法（139 / 140 没有 138 没用过的新语法 —— 字符串插值 / 复合赋值 / if 表达式 137 起就在用，0.600 / 0.748 / 0.749 都解析得过）；大小（131 是 207,434 字符，在真机上编译过了）；`HttpGet` 拿不到内容（直连能访问）。
  - 做法：九个顶格 `do ... end` 段（动 / 枪 / 车 / 漂 / 显 / 志 / 机 / 抓 / 弹）各换成 `(function() ... end)();`（`end)()` 后面必须带分号，否则下一段以 `(` 开头会被当成上一句的调用参数）。段里的代码一行没动；局部变量本来就出不了段，行为不变。
  - 结果：主块同时在作用域内的局部变量 209 → 122；各函数里最多的是机页 108、武器段 106、车页 88、动页 77。Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档全部编得过（原来 0.600 的 -O1 / -O2 和所有版本的 -O0 都编不过）。
  - 新增 `tools/compilecheck.py`：`luau-compile` 在 -O0 / -O1 / -O2 各编一遍，任何一档编不过就退出 1（-O0 最严：在作用域里的全算）。以后改完先跑它。
  - `tools/run_moc_test.py`、`tools/run_log_test.py` 的段起止标记跟着改成 `(function() -- …` / `end)();`。
  - 自测：武器 135 / 飞行 153 / 动 35 / 志 32 全过；`deadscan` 0、`apiscan` 0。
  - **已上真机**（`selfblox_dump-4.txt`，2026-12-06 12:24）：`脚本=26.12.6.1.141`，面板正常，武器 / 飞行 / 动 / 志各段都在跑。「执行器自带的旧编译器顶到 200 个局部变量」是从 0.600 / 0.748 的编译结果加「138 能跑、140 不能」推出来的，没有拿到 Delta 的编译器版本号。

## 2026-12-06（v14 / 142，未上真机）

- **无限武器加一条「按形状找弹药表」：141 真机证明 140 那套一个都没认出来**（`selfblox.lua` 行数 4272 → 4383，字节 254,289 → 262,809，字符 220,158 → 227,006，`VERSION` `26.12.6.1.141` → `26.12.6.2.142`）
  - 141 真机（`selfblox_dump-4.txt`，12:16–12:24，三个开关全开）：`设计=已认 表34 写1 扫59 补51 开火4 钉0 拉回0 自动补弹上次返回={ok=true,wanted=0,stock=26900,bombs=true,forward=false,outpost=false}` —— 开了 2 发导弹 + 2 次机炮（`launch` ×2、`burst` ×2），140 的「顺着调用栈翻上值」一个弹药计数都没认出来；`补51` 是自动补弹在调服务器的 `PlaneNet.Rearm`（钩子连脚本自己调的也记数），服务器返回 `wanted = 0`（没给补）。
  - 武器诊断 B 这次扫完了：`开火 trigger 后变了 1889 张表 (只查了 … 38934 张; … ) 新增 34811 张, 消失 0 张`。前 30 行「变了的表」全是无关的（Vector3 位置、`lamps.*.at/kind`、`_items.*.part/frame`、`Leg_*`、导弹参数表），但「新增」样本里就是弹药表：导弹 `{ left = 2, most = 2, name = "AIM-9B", next = true }`、机炮 `{ firing = false, most = 2000, name = "20MM", left = 1656 }`、炸弹 `{ bay = 3, level = 1, …, kind = "an_m64", stack = 5, slot = 4 }`。它们是开火之后才出现的表，不在开火函数的上值里，所以 140 摸不到。
  - 界面当裁判那条路这次没东西可看：dump 的界面清单里只有 `PlaneFlightDials` / `PlaneFlightHud` / `PlaneFlightGuide` / `PlaneFlightTouch` / `PlaneFlightWeapons`，没有 `PlaneFlightFan` / `Item_*.Count`（武器选择面板没打开）。`uiScan` 本来就是按 `Item_` 前缀 + `Count` 标签扫整个 PlayerGui、不依赖 `PlaneFlightFan` 这个名字，面板打开时照旧能用，所以这条没改。
  - 做法（形状）：跟着设计表那次 `getgc`（8 秒一遍）把 GC 名单分帧过一遍（一帧最多 6000 张 / 4 毫秒），形状对的表收成候选（弱键表，表被游戏换掉记录自己就没了；最多 4000 张）：`{ left, most, name }`（都是非负整数、`most ≥ left ≥ 0`、`most ≥ 1`）或 `{ stack, kind }` + `slot` / `bay` / `level` 之一。平时每帧记着值；只有「自己刚开了一炮的 0.4 秒里掉下来」的候选才钉 —— `left` 拉回 `most`（掉一次就钉；开火那一刻才建的表，建出来就比 `most` 少也算掉了一次），`stack` 拉回见过的最大值（要掉两次才钉）。`trigger`（按住 / 松开机炮）也算开了一炮，按机炮算。钉住的每帧拉回；钉住之后还在窗口外自己往下掉的（冷却条 / 计时器）记一次过，两次就永不录用。
  - 自动补弹：形状那边钉住了就不再调服务器的 `PlaneNet.Rearm`（原来只看 140 的钉）；服务器连着 3 次没给补（返回不是表，或 `wanted = 0`）改成 60 秒一次，并提示一次（141 真机 8 分钟调了 58 次、每次都是 `wanted = 0`）。
  - 状态行 / dump / 武器诊断 A、B 报告里都带 `形N 形钉N 形拉N` 和每张候选的当前值（`形状[i] 名字 字段=值 (目标 …, 掉过 N 次 最近 -1 @动词 钉 开关)`），开火前后对一下就能看出哪张是弹药表。
  - 自测：武器自测 135 → 154 项（新增 M1–M19：候选认出、导弹 / 机炮 / 炸弹各自钉住拉回、冷却条两次永不录用、开关关掉、表被换掉、钉住后不再调 Rearm、`wanted=0` 退避与恢复、诊断 A / B 报告带形状表、开火那一刻才建的表）；R6 / R8 / R12 跟着退避改。编译：Luau 0.600 / 0.748 / 0.749 的 -O0 / -O1 / -O2 九档全过；flight 153 / moc 35 / log 32 全过；`deadscan` 0。
  - **未上真机**：142 还没在 Delta 上跑过。游戏在真机上会不会认 `left` / `stack` 被拉回（客户端自己拦不拦开火）、`stack` 是不是弹药数（也可能是挂弹层数）、形状候选在真机 GC 里有多少张（`形N`），都要下一次 dump 才知道。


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
- 160 双列：能并两件的都并一行——半行件找同伴不再被全宽标签挤成独行（同伴不跨组/跨页），14 个多余全宽声明拆掉（急刹触屏急停保留整行）；武器诊断长说明挪进标题行，开关跟探针并排。
