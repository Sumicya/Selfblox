# 功能状态板（每轮更新，不许只记新功能）

最后更新：2027-01-01，依据真机日志 `26.12.20.3.179` 第二份（49,937 行 / 6.84 MB，08:32:36–08:59:18，1241 条 dump，间隔 1 秒）。
上一份：2026-12-30，13,334 行 / 1.61 MB。

| 功能 | 开关字段 | 本轮日志证据 | 状态 | 已知缺口 |
| --- | --- | --- | --- | --- |
| 绑活表 | `pbind` / 按住类飞行钮 | `活表=0张 (候选 0 / 扫描 0)`，`状态表镜像: 暂无` | 未验 | 全程没认出活表；`后台绑活表=false`，用户没开 |
| 高机动 | `pmaneuver` | `高机动=关` 全程 | 未验 | 没开过 |
| 无限油 | `pfuel`(补满) / `pfuelHold`(不扣) | `油=fill`；`存档表加油` 292→863 处；钉数 1/2/3/4 出现 681/681/462/189 次；RCS 已录：`RCS 液位: holds(RCS)=810 holds(rcsFuel)=810` 698 条，`RCS 探针` 7 组（`capacity(rcs)=688.5`、`holds(rcs)=810`、`usable(rcs)=true`），新日志里游戏自己的调用 `contents("RCS")` 返回 `key="liquid"` → RCS 就是 liquid，钉 liquid 等于钉 RCS | 通（补满在跑） | ①`systems()`/`litres()` 两个 Fuel 接口报 `Fuel:144`/`Fuel:123` 错，探针里这两项是 err，不是没录 ②`wing:2` 未匹配 |
| 不损坏 | `pguard` | **没通**。游戏自己的损坏卡片（`PlaneFlightHud.DamageCard`）在 `飞机不损坏=true` 时明确写着 `DESTROYED` / `ON FIRE` / `56 more parts`：08:34:48（未飞）`Nose cone/Cargo bay/Left RCS thruster` DESTROYED + 33 more；08:39:08（未飞）ON FIRE×2 + 31 more；08:40:52（飞行）DESTROYED + 31 more；08:47:17（未飞）+ 53 more；08:59:08（飞行）+ 56 more。钩子 48 全程不掉，但只拦下 `holes×108 lose×29`，放行 404,854 | 没通 | ①拦的是名字里带 hit/damage/lose/holes 的函数，`tearOf`/`successor`/`wentWith` 这类真拆件的名字不在名单里（日志原句 `放行 tearOf(table)`）②零件补丁（CanQuery=false）在 `airborne` 变 false 那一刻就还原，四次 DESTROYED 全发生在「未飞」时刻 |
| 飞行增强位移 | `paccel` 等按住钮 | `按住加速=false` 全程 | 未验 | 没按过 |
| 志页（KB / 录制 / 写入） | `logint` / `rec` / `logwrite` | 第二份日志 `可见true 内容高52.0` × 822 = 两行（KB + 录制）；`写入 覆盖/追加` 被藏掉后新会话只能覆盖，旧 49,937 行日志被冲成 395 行 → 已放回，现在三行 | 通 | 无 |

## 志页控件清单（2026-01-01）

可见：`log_status`(KB 行) / `rec`(录制) / `logwrite`(写入 覆盖·追加)。
隐藏：`logint`(间隔) / `logdetail`(录明细) / `logslice`(25MB切片) / `wdiag`(武器探针)。

判据：`hidden` 只允许用于「设了就基本不用再动」的参数；凡是决定「这份日志会不会丢」的开关（录制、覆盖/追加）必须可见。
检查命令：`grep -c 'hidden = true' src/features/recorder.luau` → 期望 4；`grep -c 'key = "logwrite", save = "logwrite"' src/features/recorder.luau` → 期望 1（该行不带 hidden）。

## 判定口径

- 「证据」只写真机状态行里能读到的数字，不写推断。
- 「状态」只有三档：通（有真机数字支撑）、在写但效果未量、未验。
- 任何功能从「未验」变成「通」，必须附一次真机对照（开/关两组数字）。

## 下一步（按依赖顺序）

1. 不损坏补「落地件数差」：`Wreck.Adrift` 触发那一刻记下 `件/翼` 数和丢失零件名，下一份日志才能分清掉件 vs 机库重建。
2. `Wreck.Adrift` 在 `flying()` 已经 false 时没拦：确认它是否会把飞机变残骸；若会，把拦截条件从 `flying()` 放宽到「存档 airborne 刚变 false 后的 N 秒内」。
3. `wing:2` 容量 0 的处理：按「记住最大值再防止下降」接管，而不是按容量补满。
4. 高机动量化：同一架飞机开/关各飞一段，比 `角速` 峰值。
