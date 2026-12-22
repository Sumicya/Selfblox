# Selfblox

## 是什么
单文件、单面板、六个模块的 Roblox 执行器脚本，面向安卓 Delta 纯触屏操作。配置支持执行前用 `_G.SB` 覆盖（优先级 `_G.SB` > `Selfblox.json` > 默认值）。模块、参数与限制见 `docs/usage.md`。

## 从哪下
当前最新代码位于 `main` 分支，保存到手机目录 `/storage/emulated/0/Download`：

```bash
curl -fL "https://raw.githubusercontent.com/Sumicya/Selfblox/main/selfblox.lua" -o "/storage/emulated/0/Download/selfblox.lua" && ls -l "/storage/emulated/0/Download/selfblox.lua"
```

## 怎么装
在线加载：在 Delta 执行器内运行 `loadstring(game:HttpGet("https://raw.githubusercontent.com/Sumicya/Selfblox/main/selfblox.lua"))()`。

离线副本：Termux 先执行 `termux-setup-storage`，把文件复制到 Delta 工作目录 `cp "/storage/emulated/0/Download/selfblox.lua" "/storage/emulated/0/Delta/workspace/selfblox.lua"`。

然后在执行器内运行 `loadstring(readfile("selfblox.lua"))()`。重复执行会先卸载旧实例；面板数值、位置与页签自动存到工作目录的 `Selfblox.json`。

## 怎么删
游戏内卸载：`_G.SB_UNLOAD()`。

删除本地副本与运行时文件：

```bash
rm -f "/storage/emulated/0/Download/selfblox.lua" "/storage/emulated/0/Delta/workspace/selfblox.lua" "/storage/emulated/0/Delta/workspace/Selfblox.json" "/storage/emulated/0/Delta/workspace/Selfblox_log.txt" "/storage/emulated/0/Delta/workspace/Selfblox_log.prev.txt" "/storage/emulated/0/Delta/workspace/Selfblox_log_"*.txt "/storage/emulated/0/Delta/workspace/selfblox_dump.txt"
```

规范：https://github.com/Sumicya/selfs/blob/main/GLOBAL.md
