#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# 发动机位置示意图: python3 tools/draw_engine_mount.py → docs/evidence/engine-mount.png
# 答「放机翼边还是底下」: 推力线过重心才不翻。数值口径见 CHANGELOG v150 条。
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon, FancyArrowPatch, Arc

GRAY, INK, DIM, RED, BLUE = "#3b3b42", "#111114", "#8a8a92", "#c22", "#1273b8"
COG = (4.5, 0.55)          # 机鼻后 4.4–4.6(取中), 机身中线高
ENG_OFF = 0.75             # 底下挂: 比重心低 0.75 m

fig = plt.figure(figsize=(11.0, 4.6), dpi=170)

def panel(rect, title):
    ax = fig.add_axes(rect)
    ax.set_xlim(-1.6, 12.6)
    ax.set_ylim(-2.1, 2.6)
    ax.set_aspect("equal")
    ax.axis("off")
    ax.text(-1.5, 2.25, title, fontsize=9, color=INK, weight="bold")
    fuse = [(0, 0.18), (1.4, 0.10), (8.0, 0.10), (11.2, 0.30), (11.6, 0.48),
            (11.2, 0.66), (8.0, 0.86), (1.4, 0.86), (0, 0.72)]
    ax.add_patch(Polygon(fuse, closed=True, fc=GRAY, ec=INK, lw=0.9, alpha=0.9, zorder=3))
    ax.plot([3.0, 8.8], [0.72, 0.72], color=INK, lw=2.2, solid_capstyle="round", zorder=4)  # 机翼侧影
    ax.text(5.9, 1.02, "wing", fontsize=7, color=DIM, ha="center")
    ax.plot([7.4, 10.2], [0.80, 1.28], color="#6b4fa0", lw=2.0, solid_capstyle="round", zorder=4)  # 平尾
    return ax

def cog_dot(ax, label_dy=0.30):
    ax.plot([COG[0]], [COG[1]], marker="o", ms=9, color=RED, mec="white", mew=1.2, zorder=8)
    ax.text(COG[0] - 1.05, COG[1] + label_dy, "CoG", fontsize=8, color=RED, ha="center", zorder=8,
            bbox=dict(fc="white", ec="none", pad=0.8))

def thrust(ax, y, label, color=BLUE, ls="-"):
    ax.add_patch(FancyArrowPatch((-1.1, y), (2.4, y), arrowstyle="-|>", mutation_scale=12,
                                 color=color, lw=1.8, linestyle=ls, zorder=6))
    ax.text(-1.35, y + 0.14, label, fontsize=7.2, color=color, zorder=6)

# ---- A: 稳: 机翼边, 推力线过重心 ----
a = panel([0.035, 0.06, 0.46, 0.88], "A  STABLE — engine at wing edge (your setup)")
a.add_patch(plt.Circle((COG[0], COG[1]), 0.32, fc="#e8a33d", ec=INK, lw=1.0, zorder=6))
a.text(COG[0], 1.62, "engine @ CoG height → d = 0", fontsize=7.5, color="#8a5a10", ha="center", zorder=7)
cog_dot(a, label_dy=0.0)   # 红点压在发动机圆心上: 同高
a.plot([-1.1, 11.9], [COG[1], COG[1]], color=BLUE, lw=1.4, linestyle=(0, (5, 3)), zorder=5)
thrust(a, COG[1], "thrust")
a.text(6.3, -0.62, "thrust line through CoG → arm d = 0\npower changes make NO pitch/roll moment → stable",
       fontsize=7.6, color=INK, ha="center", va="top")

# ---- B: 翻: 底下, 推力线低于重心 ----
b = panel([0.525, 0.06, 0.46, 0.88], "B  FLIPS — engine under belly (below CoG)")
b.add_patch(plt.Circle((COG[0], COG[1] - ENG_OFF), 0.30, fc="#e8a33d", ec=INK, lw=1.0, zorder=6))
b.text(COG[0], COG[1] - ENG_OFF - 0.42, "engine", fontsize=7.5, color="#8a5a10", ha="center", zorder=7)
cog_dot(b)
b.plot([-1.1, 11.9], [COG[1], COG[1]], color=RED, lw=1.2, linestyle=(0, (5, 3)), zorder=5)
thrust(b, COG[1] - ENG_OFF, "thrust")
b.annotate("", xy=(6.95, COG[1]), xytext=(6.95, COG[1] - ENG_OFF),
           arrowprops=dict(arrowstyle="<->", color=RED, lw=1.0))
b.text(7.12, COG[1] - ENG_OFF / 2 - 0.10, "d ≈ 0.75 m", fontsize=7.2, color=RED,
            bbox=dict(fc="white", ec="none", pad=0.8))
b.add_patch(Arc((1.0, 0.55), 2.6, 1.6, theta1=20, theta2=150, color=RED, lw=1.4))
b.add_patch(FancyArrowPatch((2.18, 1.02), (1.35, 1.28), arrowstyle="-|>", mutation_scale=11, color=RED, lw=1.4))
b.text(0.35, 1.55, "nose-up", fontsize=7.2, color=RED)
b.text(6.3, -0.88, "moment = T × d  →  throttle ↑ = hard nose-up\nTWR 36: nothing trims it → over the top → stall → snap roll",
       fontsize=7.6, color=INK, ha="center", va="top")

fig.text(0.5, 0.012,
         "Rule: put the engine CENTRE at the CoG station (4.4–4.6 m aft of nose) and CoG HEIGHT. "
         "Wing edge = same height → stable. Belly = below CoG → flips.\n"
         "'Belly lifts more' is the prop-wash/blown-wing effect — real but marginal; at your wing area the flip is the only thing that matters.",
         fontsize=7.4, color=INK, ha="center", va="bottom")

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "evidence", "engine-mount.png")
os.makedirs(os.path.dirname(out), exist_ok=True)
fig.savefig(out, dpi=170, facecolor="white")
print("saved:", os.path.normpath(out))
