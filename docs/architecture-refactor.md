# Selfblox 架构与验收基线

状态：core 与飞机诊断探针均已按职责拆分；拼接产物通过字节一致性检查和三档 Luau 编译。目标执行器验收仍在 Delta 环境完成。当前工作分支：`arena/12de5141-selfblox`。产品约束：单文件 `selfblox.lua`、一次 `loadstring`；不新增运行时依赖、workflow、发布或部署。

## 1. 交付与源码结构

`src/manifest.json` 是唯一拼接顺序，`tools/build.py` 只做确定性字节拼接。根目录 `selfblox.lua` 是生成产物，不直接编辑。运行时不读取 `src/`。

- `src/core/`：按职责拆成七个按序拼接的源文件，拼接后仍是同一个顶层 chunk（共享同一批顶层局部变量，与拆分前字节一致）：
  - `base.luau`：许可头、`VERSION`、重入卸载、服务与 `ROOT`；
  - `config.luau`：`_G.SB` / JSON / 默认值的配置读取、校验、迁移与写盘；
  - `runtime.luau`：`alive`、作用域、任务封装、属性补丁与恢复、触摸手势与角色/格式化 helper；
  - `hooks.luau`：共享 `__namecall` HookManager；
  - `ui.luau`：主题、面板、控件与提示；
  - `registry.luau`：功能区表、`feature{}` 注册、运行态与失败回滚、控件种类 `KIND`；
  - `context.luau`：显式上下文 `C` 的组装。
- `src/features/*.luau`：movement、gun、weapon_status、vehicles、drift、recorder、plane、plane_weapons、plane_probes、hud 安装模块。`plane_weapons.luau` 和 `plane_probes.luau` 提供显式依赖安装器，分别由 `plane.luau` 在原注册位置调用；诊断探针按 `fuelp`、`mods`、`crash`、`probe` 顺序注册，dump 键与日志格式不变。飞行增强、燃油与 Damage 保护仍在 `plane.luau`，它们与飞机状态共享闭包。
- `src/startup/prelude.luau` / `finalize.luau`：模块选择、页面构建、调度、诊断、卸载。
- 每个模块以 `installX(C)` 接收显式上下文；模块声明实际使用的依赖别名。上下文在 core 末尾组装，prelude 再写入 `C.wanted` 供 HUD 与 finalize 使用。没有强行把共享状态拆成大量小文件：plane 模块保留其紧密耦合的飞行状态、燃油与 Damage 保护；武器和四类诊断探针由独立安装器接收共享状态引用。

## 2. 核心运行时约定

### 上下文与功能定义

`C` 是模块依赖入口。模块不再依赖 core 的词法闭包来取得服务、状态、UI、配置、作用域或 hook。功能注册时对调用方描述做浅拷贝；注册器不清空调用方的 `num`、不向调用方表写入布局字段。页面与作用域等运行态放在弱键表 `FEATURE_RUNTIME`，不污染描述对象。 生命周期使用共享状态单元 `alive.value`；finalize 后才赋值的 `pageInfos`、`dumpNow` 与 HUD 的 `FX` 通过 `C.runtimeHooks` 晚绑定，避免上下文构造时把 `nil` 或布尔值复制成失效快照。

### 生命周期

根作用域管理整个脚本；每个功能有独立子作用域。连接、实例、任务、延迟任务和清理回调通过作用域登记，关闭时逆序清理且单项失败不阻断后续。功能初始化失败或 tick 抛错时执行补偿清理并关闭对应作用域，同时将该功能标记为终止失败；UI 不再允许在已关闭的作用域上伪装重新启用，循环控件回滚到枚举首值。按住按钮在作用域关闭、全局 InputEnded、窗口失焦与卸载时释放。卸载入口 `_G.SB_UNLOAD()` 保持幂等。

### 属性补丁与恢复

`patchValue` / `restorePatches` 记录对象属性原值与最后写入值。恢复时仅当当前值仍等于本模块最后写入值时才写回原值；游戏或其他脚本在期间改变的值不覆盖。已脱离层级的 Instance 不再写入。移动速度/跳跃/PlatformStand、角色与载具穿墙、载具灯光/座椅速度、飞机保护的 CanQuery 使用此策略。飞机 Damage 模块函数包装与燃油表元表接管各自维护原函数/元表所有权；卸载只移除仍由本模块持有的表字段包装，并保留外部后来替换的元表。

### Hook 与调度

所有 `__namecall` handler 通过共享 HookManager 登记；没有 handler 接管时回落到安装前的原始 namecall 链。最后一个 handler 离开时才尝试恢复。飞机 Damage 模块另用独立 hookfunction/table wrapper；模块更换时先清理旧包装再安装新包装，安装过程失败则回滚已安装项。hookfunction 能否与其他执行器 hook 安全叠加仍是执行器边界，必须在目标环境验证。

tick 连接统一由 finalize 注册到 PreSimulation / PreRender，并归属功能作用域；低频 loop 使用同一作用域启动，可在关闭时取消。Recorder 的 onerr 保留其可重试策略，其余 tick 错误会关闭功能作用域并将功能标记为终止失败，避免残留连接持续报错。设计参数日志递归限制 32 层、4000 个叶项，并识别循环/重复引用。

### 配置

优先级保持 `_G.SB > Selfblox.json > 默认值`。读取时校验 schema 元数据与 revision，逐键通过类型/范围规则；旧版无元数据配置作为迁移输入。保存先写上次有效快照到备份，再写主文件。主配置或备份任一文件识别为更高 schema 时，整个配置进入只读模式，避免旧脚本覆盖新配置文件。

## 3. 静态工具与测试边界

`apiscan.py` 与 `deadscan.py` 共用 `tools/luau_lexer.py`，识别长注释/字符串、转义短字符串、Luau 反引号插值和 token 行列位置。API 扫描器是明确受限的语法分析，不宣称完整 Luau AST；无法可靠推断的动态表达式不得猜测。`deadscan.py` 默认扫描生成 bundle；`--manifest` 按 `src/manifest.json` 顺序把源文件作为一个 chunk 扫描并映回原文件，避免跨文件共享局部被误报为死码。

- `run_moc_test.py` 与 `run_log_test.py` 直接加载 movement / recorder 源模块的显式安装函数，不再从产品 bundle 按注释切片。
- `run_plane_log_test.py` 从 `plane.luau` 提取 `logFmt` 段，验证自动日志差分（首次全量、不变为空、增/改/删、上限、转义），并静态检查 `planeLines`/`uiSummary`/`uiAimSummary` 已接入该段。
- 飞机测试仍针对 plane 模块内的飞行与武器子路径建立假环境；这类测试验证模拟对象与调用路径，不等同 Roblox 引擎或 Delta 执行器。
- `flight_test.lua` 增加属性补丁所有权、游戏替换燃油字段、外部元表替换等回归用例。
- `tools/blindspots.json` 继续记录没有真机证据的功能与 API 风险。不得把假环境测试或静态扫描标记为真机通过。

## 4. 必须保持的兼容约束

保持六页与 HUD 独立、配置键与默认值、`_G.SB` 覆盖入口、`_G.SB_UNLOAD()`、`_G.SB_DUMP`、日志文件名，以及一次 loadstring 加载。执行器缺少可选 API 时必须按功能降级，不因单个可选能力缺失导致整份脚本加载失败。

## 5. 验收与未完成项

完成源码重构不等于完成产品验收。将重构标记为完成前必须在有仓库工作树和工具链的环境执行：

1. `python3 tools/build.py --check`；
2. `python3 -m unittest discover -s tools/tests -v`；
3. `tools/compilecheck.py` 的 Luau `-O0/-O1/-O2` 编译；
4. 全量 API Dump 扫描、deadscan 与现有 movement / flight / weapon / log / steering 测试；
5. Delta 真机检查重复加载、卸载、触屏释放、配置迁移、角色重生、载具切换、hook 链、飞机换机/保护/油量/武器行为。

2026-12-31 在临时 Luau 0.751 工具链下已通过 `build.py --check`、三档编译、默认 bundle 与 `deadscan.py --manifest`（19 个源文件）、API 扫描和 Python 55 项 unittest；9 个现有 Luau runner 的退出码及标准化输出与改前相同（其中 5 个既有失败未解决），Delta 真机验收未执行。

## 6. 回滚与分支策略

本轮工作分支固定为 `arena/12de5141-selfblox`，不切换到其他项目分支。不强推、不删分支、不发布、不打 tag、不部署。出现回归时按提交 revert；静态、编译、假环境和 Delta 真机验收未完成前，不宣称产品验收通过。
