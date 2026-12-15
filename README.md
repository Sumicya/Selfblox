# Selfblox

单文件、单面板、六个模块的 Roblox 执行器脚本，面向安卓 Delta 纯触屏操作。

## 是什么

独立运行的单文件脚本提供六个模块页签，全部配置支持执行前通过 `_G.SB` 覆盖（优先级：`_G.SB` > `Selfblox.json` > 默认值）。

数据条、速度箭头、玩家高亮是独立的画面叠层，不占页签。三项默认开，仍读 `stats`、`arrow`、`esp`。若使用 `only` 白名单，要保留显示请包含 `hud`。

### 模块

| 页签 | 模块 | 内容 |
|---|---|---|
| 动 | `moc` | 速度（`root` / `walk` / `cframe`）、飞行、高跳、旋转、无限跳、穿墙、夜视、秒互动（普通 / 强制）与秒互动距离 |
| 武 | `gun` | 子弹设置与当前装备的投掷工具信息。穿透次数不是弹药数，不再是输入项；投掷区只读装备，不做制导。 |
| 车 | `sibs` | 上车即控，未上车对准载具按「换车」准星锁定（拒绝地图与超大装配体），进游戏或下车自动绑最近空座位，提供加速、抓地、转向、定速、飞车、翻转、常亮灯、按住闪灯、喇叭与底部滑条转向；穿墙是一个三档钮（关 / 车身 / 全穿，车身档保留轮胎碰撞） |
| 漂 | `drift` | 开关、加速度、减速度一行。跟随原车踏板，不另设油门或刹车按钮。 |
| 志 | `log` | 写报告独占一行；录制、间隔、录明细、自动切片和武器诊断。不再提供机收发组、探针或手填切片上限。 |
| 机 | `plane` | 飞行控制（力度 / 通道 / 按住加速·减速·左右移·翻滚 / 响应 / 飞测）、保护（油一个三档钮：关 / 补满 / 不扣；飞机不损坏）、武器（导弹 / 机炮 / 炸弹三个开关 + 补弹）。武器往来（自己发出去的开火、服务器推回来的广播）逐条记进日志。开关状态不是生效证明。 |

### 覆盖参数

```lua
_G.SB = { spd = 60, flyspd = 120, hornkey = "H", only = { "moc", "gun", "sibs" } }
```

| 键 | 默认 | 说明 |
|---|---|---|
| `only` | 全部 | 只装指定模块：`moc` `gun` `sibs` `drift` `log` `plane`（另可选无页签的 `hud`） |
| `spd` / `spdmode` | 16 / `root` | 速度值 / 模式 `root` `walk` `cframe` |
| `joyside` | `left` | 速度页「松手即停」按屏幕哪一侧的手指判松手：`left` 左半屏 / `right` 右半屏 / `off` 关（退回等游戏自己的输入归零） |
| `flyspd` `jump` `spin` `promptdist` | 50 50 50 1000 | 飞行速度 / 跳力 / 转速（负数反向）/ 秒互动距离 |
| `ammo` | 999 | 弹药回填值 |
| `acc` `grip` `turn` `carfly` | 500 5 2.2 60 | 车：加速度 / 抓地 / 转向速率 / 飞车速度 |
| `turncap` `carmaxstuds` | 1 150 | 转向随速度放大上限（0–5）/ 准星锁车最大装配体尺寸（格） |
| `carauto` `carswap` | true true | 自动绑最近空载具座位 / 锁到锚定件时改绑附近最重自由件 |
| `carmode` `hornkey` | `off` `H` | 车穿墙三档 `off` / `body` / `all`（旧的 `carclip` + `clipmode` 两个键并成一个）；喇叭键 |
| `drift` / `dacc` / `ddec` | false / 5 / 5 | 踏板增强开关 / 加速度 / 减速度 |
| `clock` | `12` | 时钟制式（填 `24` 切 24 小时制） |
| `logint` | 2 | 记录间隔（秒），开启切片时使用自动上限 |
| `rec` `logdetail` `logslice` | false false true | 持续录制开关 / 录明细开关 / 25MB 自动切片开关 |
| `oil` | `fill` | 油三档 `off` / `fill`（补满）/ `hold`（补满 + 接管写入）；旧的 `pfuel` + `pfuelHold` 两个开关并成一个 |
| `pthrust` `presp` `proll` | 200 1.5 90 | 飞机页：力度（格/秒，上限 3000，不看油门：按住加速每秒多走 / 减速每秒少走 / 左右移每秒横着走多少格）/ 响应倍率（1–1.9）/ 滚速（°/秒，5–720） |

### 必要限制

- 目标环境为安卓 Delta 最新版，依赖 `hookmetamethod`、`newcclosure`、`getnamecallmethod`、`UIDragDetector` 与原生 `Highlight`。缺失 `gethui`、`isfile`、`writefile` 时自动退回 `CoreGui` 并跳过存盘。
- 仅提供触屏界面，不含键盘或手柄路径。
- 面板排版按「开关 / 数值 / 功能」一行三格走：一个功能自带数字框时，开关和数字框不会被拆到两行；凑不满三格就两格，只剩一格就整行铺满。字号统一（控件 10 / 小字 9 / 标题 11）。
- 车页保留顶部两行设置。面板展开时按轨道任意位置即转向；折叠后拖动整条可改位置。松手或失焦回中。
- 漂页优先使用车辆座位的油门输入，也识别原生油门、刹车按钮的常用名称。未识别的输入不施加额外推力。
- 第三方游戏的伤害、命中、弹药和飞行结果不由本面板保证。旧版行为及历次检查见 CHANGELOG。
- 取不存在的属性本身就会抛错，加载期取一次整份脚本就不加载。提交前用 `python3 tools/apiscan.py --api <API-Dump.json>` 把脚本里用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务跟官方 API dump 对一遍（dump 不进仓库，取法见脚本开头）。
- Luau 一个函数里同时在作用域内的局部变量最多 200 个，超了整份脚本编译失败、`loadstring` 返回 nil（真机上就是「直连能访问但没菜单」，140 就是这么死的）。各页分别包在 `(function() ... end)();` 里，主块只占一百出头；新加代码别往主块顶格塞 `local`，提交前跑 `python3 tools/compilecheck.py`（-O0 / -O1 / -O2 三档都要编得过）。
- 仓库不带假引擎替身，功能行为以 Delta 真机实测为准。使用执行器违反 Roblox 服务条款，脚本按原样提供，风险由使用者自行承担。

### 许可证

Copyright (C) 2026 Sumicya

本程序按 GNU 通用公共许可证第 3 版（GPL-3.0-or-later）分发，不含任何担保，全文见 [LICENSE](LICENSE)。

## 从哪下

当前最新代码位于分支 `arena/77dffe84-selfblox`（尚未合入 `main`），拉取并保存到手机目录 `/storage/emulated/0/Download`：

```bash
curl -fL "https://raw.githubusercontent.com/Sumicya/Selfblox/arena/77dffe84-selfblox/selfblox.lua" -o "/storage/emulated/0/Download/selfblox.lua" && ls -l "/storage/emulated/0/Download/selfblox.lua"
```

## 怎么装

### 在线加载

在 Delta 执行器内直接运行当前分支最新脚本：

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/arena/77dffe84-selfblox/selfblox.lua"))()
```

没菜单时用下面这段代替：编译不过会把原因和实际拿到的字节数打到 Roblox 控制台。

```lua
local s = game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/arena/77dffe84-selfblox/selfblox.lua")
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

规范指针：[Sumicya/selfs GLOBAL.md](https://github.com/Sumicya/selfs/blob/c84adc066ef86c99d40cca1b00300b1b865c3b49/GLOBAL.md)（生效提交 `main` head `c84adc066ef86c99d40cca1b00300b1b865c3b49`）
