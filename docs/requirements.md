# 需求记录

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
