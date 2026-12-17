#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""turn-diagnosis.png — 「加减速无用 / 转向很慢」诊断图 (2026-12-11 v154)。
左: 转弯率 ~ g·tan(坡度)/速度 (示意模型, g=55格/s²) —— 速度越高角转弯越慢。
右: 两张诊断卡: 加减速(v154 已修: 存档钩子补 FireServer) / 转向(飞测8s + 三嫌疑 A/B)。
图内文字用英文 (DejaVu 无中文字形)。"""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

fig = plt.figure(figsize=(16, 8), dpi=120)
ax = fig.add_subplot(1, 2, 1)
ax2 = fig.add_subplot(1, 2, 2)
fig.patch.set_facecolor("white")

# ── 左: 转弯率 vs 速度 ──
v = np.linspace(40, 260, 300)
G = 55.0  # 格/s^2 示意重力
for bank, c, ls in [(30, "#1f77b4", "-"), (45, "#ff7f0e", "-"), (60, "#d62728", "-")]:
    rate = np.degrees(G * np.tan(np.radians(bank)) / v)
    ax.plot(v, rate, ls, color=c, lw=2.2, label=f"bank {bank} deg")
ax.axvspan(150, 240, color="red", alpha=0.08)
ax.annotate("fast cruise zone\nturn rate falls as 1/v\n-> 'turning feels slow'",
            xy=(195, 2.2), fontsize=11, color="red",
            bbox=dict(boxstyle="round,pad=0.35", fc="white", ec="red", lw=1.2))
ax.annotate("sweet spot 80-120\nsame bank, 2x turn rate",
            xy=(95, 13.5), fontsize=11, color="green",
            bbox=dict(boxstyle="round,pad=0.35", fc="white", ec="green", lw=1.2))
ax.set_xlabel("speed (studs/s)", fontsize=12)
ax.set_ylabel("turn rate (deg/s)", fontsize=12)
ax.set_title("Turn rate ~ g*tan(bank)/speed  (illustrative, g=55)", fontsize=13)
ax.legend(fontsize=11, loc="upper right")
ax.grid(alpha=0.3)
ax.set_xlim(40, 260)
ax.set_ylim(0, 30)

# ── 右: 诊断卡 ──
ax2.axis("off")
ax2.set_xlim(0, 10)
ax2.set_ylim(0, 10)

ax2.add_patch(plt.Rectangle((0.2, 6.6), 9.6, 3.1, fc="#fff3f3", ec="red", lw=2))
ax2.text(0.5, 9.35, "Accel/Decel buttons DEAD  (root cause found, v154 FIXED)", fontsize=12.5, color="red", weight="bold")
ax2.text(0.5, 8.72, "game saves flight state via CargoRemote  ->  FireServer", fontsize=11)
ax2.text(0.5, 8.28, "our hook watched InvokeServer ONLY -> 0 saves caught", fontsize=11)
ax2.text(0.5, 7.84, "-> live tables = 0 -> every assist write went nowhere", fontsize=11)
ax2.text(0.5, 7.22, "fix: hook BOTH methods  (flight_test E1/E2 lock it)", fontsize=11, color="darkgreen", weight="bold")

ax2.add_patch(plt.Rectangle((0.2, 0.2), 9.6, 6.0, fc="#f3f8ff", ec="#1f77b4", lw=2))
ax2.text(0.5, 5.85, "Turning slow  (measure first, then A/B)", fontsize=12.5, color="#1f77b4", weight="bold")
ax2.text(0.5, 5.28, "STEP 0: press 'fly test 8s' -> log gets speed + turn rate numbers", fontsize=11, weight="bold")
ax2.text(0.5, 4.72, "suspect 1  speed too high", fontsize=11, weight="bold")
ax2.text(0.9, 4.32, "turn rate falls as 1/v  ->  turn at 80-120 studs/s", fontsize=10.5)
ax2.text(0.5, 3.72, "suspect 2  wing sweep -25 (forward)", fontsize=11, weight="bold")
ax2.text(0.9, 3.32, "A/B back to -13 (your original) and re-run fly test", fontsize=10.5)
ax2.text(0.5, 2.72, "suspect 3  tailplane still ruddervator", fontsize=11, weight="bold")
ax2.text(0.9, 2.32, "3 cells unchanged: mode->elevator / chord 1 / flapTravel->0", fontsize=10.5)
ax2.text(0.5, 1.52, "keep: aileron travel 25, dihedral 0, flapTravel 30", fontsize=10.5, color="darkgreen")
ax2.text(0.5, 0.85, "send back: the 'fly test' log lines after each A/B run", fontsize=11, color="red", weight="bold")
ax2.text(0.5, 0.35, "one number beats ten guesses", fontsize=10.5, style="italic")

plt.tight_layout()
plt.savefig("docs/evidence/turn-diagnosis.png", facecolor="white")
print("saved docs/evidence/turn-diagnosis.png")
