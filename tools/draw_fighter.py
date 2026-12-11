#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# 战斗机机动性改法图 v4(真机真值): python3 tools/draw_fighter.py → docs/evidence/fighter-maneuver.png
# 数值 = 游戏 Design JSON(真机 log-2 行 146243 改前 / 198188 改后), 滑条显示与 JSON 同值;
# 清扫(wing.sweep)负 = 前掠, 图按前缘前掠 25° 画示意。参数对照见 CHANGELOG v151 条。
import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon

# ---- 主翼 v5 回退版: rootChord 4.95 / taper 0.40 / span 10 / sweep −25(前掠) / thickness 0.10 / dihedral 0 / tipTwist −2 / incidence 2 ----
ROOT_LE, ROOT_C = 2.92, 4.95
TAPER, SPAN_HALF = 0.40, 5.0
ROOT_Y = 2.92
SWEEP_LE = np.deg2rad(25.0)               # wing.sweep = −25 → 前掠 25° (示意按前缘)
TIP_C = ROOT_C * (1 - TAPER)              # 2.97
TIP_LE = ROOT_LE - SPAN_HALF * np.tan(SWEEP_LE)   # 尖前缘在根前缘之前
TIP_TE = TIP_LE + TIP_C
ROOT_TE = ROOT_LE + ROOT_C

def le(x):  return ROOT_LE + (x - ROOT_Y) * (TIP_LE - ROOT_LE) / SPAN_HALF
def te(x):  return ROOT_TE + (x - ROOT_Y) * (TIP_TE - ROOT_TE) / SPAN_HALF
def chord(x): return te(x) - le(x)

# ---- 尾翼2: rootChord 3.162(真机) / span 4.0 / travel 40° (主人实测拧到 40) / 只投球仍建议未验证 ----
STAB_Y, STAB_HALF = 8.6, 1.9
STAB_ROOT_C = 3.1
STAB_TIP_LE, STAB_TIP_C = STAB_Y + 1.45, 0.9

# ---- 襟翼 0→0.58 展向 / chord 0.25(贴后缘) / flapTravel 40° / aileron 0.58→1 travel 40° ----
FLAP_OUT = ROOT_Y + 0.58 * SPAN_HALF
def ctrl_poly(x0, x1, frac0, frac1):
    return [(le(x0) + frac0 * chord(x0), x0), (te(x0), x0), (te(x1), x1), (le(x1) + frac1 * chord(x1), x1)]
flap_pts = ctrl_poly(ROOT_Y, FLAP_OUT, 0.75, 0.75)
ail_pts = ctrl_poly(FLAP_OUT, ROOT_Y + SPAN_HALF, 0.75, 0.75)

COG_X, COL_X = 4.7, 4.95                  # payloadPosition 0.389 × 机身 12.035 ≈ 4.7
GRAY, INK, DIM = "#3b3b42", "#111114", "#8a8a92"

fig = plt.figure(figsize=(12.0, 7.0), dpi=170)

# ================= ① 顶视 =================
ax = fig.add_axes([0.02, 0.04, 0.55, 0.92])
ax.set_xlim(-1.2, 13.0)
ax.set_ylim(-9.8, 13.6)
ax.set_aspect("equal")
ax.axis("off")
ax.text(-1.0, 13.0, "① TOP VIEW   x = m aft of nose, y = m lateral", fontsize=9, color=INK, weight="bold")
ax.add_patch(Polygon([(ROOT_LE, -ROOT_Y), (ROOT_TE, -ROOT_Y), (TIP_TE, -(ROOT_Y + SPAN_HALF)), (TIP_LE, -(ROOT_Y + SPAN_HALF))],
                     closed=True, fc=GRAY, ec=INK, lw=0.8, alpha=0.35, zorder=2))
ax.text(6.6, -5.6, "(mirrored)", fontsize=6.5, color=DIM, ha="center", zorder=5)
fuse = [(0, -0.30), (1.5, -0.52), (7.6, -0.52), (11.2, -0.16), (11.6, 0), (11.2, 0.16), (7.6, 0.52), (1.5, 0.52), (0, 0.30)]
ax.add_patch(Polygon(fuse, closed=True, fc=GRAY, ec=INK, lw=0.9, alpha=0.9, zorder=3))
ax.text(4.6, -0.30, "Fuselage 12.0 m", fontsize=6.8, color="#e8e8ee", ha="center", zorder=5)
# 全动平尾(居中, 只投球)
stab_poly = [(STAB_Y, 0), (STAB_TIP_LE, STAB_HALF), (STAB_TIP_LE + STAB_TIP_C, STAB_HALF),
             (STAB_Y + STAB_ROOT_C, 0), (STAB_TIP_LE + STAB_TIP_C, -STAB_HALF), (STAB_TIP_LE, -STAB_HALF)]
ax.add_patch(Polygon(stab_poly, closed=True, fc="#2f6fb2", ec=INK, lw=1.0, alpha=0.55, zorder=2))
ax.text(9.15, -2.8, "TAILPLANE travel 40°", fontsize=7, color="#2f6fb2", ha="left", zorder=5)
ax.text(9.15, -3.5, "PITCH ONLY still advised (unverified)", fontsize=6.8, color="#2f6fb2", ha="left", zorder=5)
# 右翼 + 襟翼 + aileron
ax.add_patch(Polygon([(ROOT_LE, ROOT_Y), (ROOT_TE, ROOT_Y), (TIP_TE, ROOT_Y + SPAN_HALF), (TIP_LE, ROOT_Y + SPAN_HALF)],
                     closed=True, fc=GRAY, ec=INK, lw=1.0, alpha=0.9, zorder=3))
ax.add_patch(Polygon(flap_pts, closed=True, fc="#2e8b57", ec=INK, lw=0.8, zorder=4))
ax.add_patch(Polygon(ail_pts, closed=True, fc="#d2691e", ec=INK, lw=0.8, zorder=4))
ax.text(3.35, 3.9, "FLAP 40°", fontsize=7, color="white", ha="center", zorder=5)
ax.text(6.05, 6.55, "AILERON 40°", fontsize=7, color="#d2691e", ha="center", zorder=5)
# 垂尾
ax.add_patch(Polygon([(7.35, -0.2), (9.65, -0.2), (10.35, -0.06), (7.6, -0.06)],
                     closed=True, fc="#6b4fa0", ec=INK, lw=0.9, zorder=4))
ax.text(6.35, -2.35, "RUDDER chord 1.0 / 25°", fontsize=7, color="#6b4fa0", ha="center", zorder=5)
# CoG / CoL
ax.add_patch(plt.Rectangle((4.6, -1.7), 0.2, 3.4, fc="#c22", alpha=0.14, ec="none", zorder=2))
ax.plot([COG_X], [0], marker="o", ms=8, color="#c22", mec="white", mew=1.2, zorder=7)
ax.text(COG_X, -1.35, "CoG ≈ 4.7", fontsize=7.2, color="#c22", ha="center", zorder=7)
ax.plot([COL_X], [1.15], marker="X", ms=8, color="#1273b8", mec="white", mew=1.0, zorder=7)
ax.text(COL_X + 0.22, 1.75, "CoL", fontsize=7.2, color="#1273b8", zorder=7)
# 尺寸
ax.annotate("", xy=(12.4, ROOT_Y), xytext=(12.4, ROOT_Y + SPAN_HALF), arrowprops=dict(arrowstyle="<->", color=DIM, lw=0.8))
ax.text(12.55, 5.6, "span 10", fontsize=7, color=DIM, rotation=90, va="center")
ax.annotate("", xy=(ROOT_LE, 12.3), xytext=(ROOT_TE, 12.3), arrowprops=dict(arrowstyle="<->", color=DIM, lw=0.8))
ax.text(5.42, 12.45, "rootChord 4.95", fontsize=7, color=DIM, ha="center")

# ================= ② 正视 =================
af = fig.add_axes([0.585, 0.05, 0.40, 0.30])
af.set_xlim(-8.9, 8.9)
af.set_ylim(-1.75, 2.35)
af.set_aspect("equal")
af.axis("off")
af.text(-8.7, 1.95, "② FRONT VIEW", fontsize=9, color=INK, weight="bold")
af.add_patch(Polygon([(-0.52, -0.52), (0.52, -0.52), (0.52, 0.52), (-0.52, 0.52)], closed=True, fc=GRAY, ec=INK, lw=1.0))
af.plot([ROOT_Y, ROOT_Y + SPAN_HALF], [0, 0], color=INK, lw=2.6, solid_capstyle="round")
af.plot([-ROOT_Y, -(ROOT_Y + SPAN_HALF)], [0, 0], color=INK, lw=2.6, solid_capstyle="round")
af.plot([-STAB_HALF, STAB_HALF], [0.38, 0.38], color="#2f6fb2", lw=2.2, solid_capstyle="round")
af.plot([0, 0], [0.52, 1.62], color="#6b4fa0", lw=2.4, solid_capstyle="round")
af.text(0.35, 1.32, "fin / rudder", fontsize=7.2, color="#6b4fa0")
af.text(5.35, -0.62, "dihedral 0°", fontsize=7.2, color=DIM, ha="center")
af.text(-3.2, 0.62, "tailplane", fontsize=7.2, color="#2f6fb2", ha="center")
af.annotate("", xy=(-6.85, -1.15), xytext=(-8.35, -1.15), arrowprops=dict(arrowstyle="->", color=DIM, lw=1.0))
af.text(-8.75, -1.62, "thrust line through CoG", fontsize=7, color=DIM)

# ================= ③ 前掠示意 =================
al = fig.add_axes([0.585, 0.40, 0.40, 0.24])
al.set_xlim(-2.6, 3.4)
al.set_ylim(-0.55, 2.15)
al.set_aspect("equal")
al.axis("off")
al.text(-2.5, 1.80, "③ SWEEP −25  (game wing.sweep: negative = forward)", fontsize=8.2, color=INK, weight="bold")
th = np.deg2rad(25)
al.plot([-1.7, -1.7 + 3.1 * np.cos(th)], [0, -3.1 * np.sin(th)], color=INK, lw=2.6, solid_capstyle="round")
al.plot([-1.7, -1.7 + 3.1 * np.cos(th)], [0.38, 0.38 - 3.1 * np.sin(th)], color="#2f6fb2", lw=2.2, solid_capstyle="round")
al.plot([-1.7 + 3.1 * np.cos(th)], [-3.1 * np.sin(th)], marker="o", ms=6, color="#c22")
al.plot([-1.7, -1.7 + 1.2], [0, 0], color=DIM, lw=0.9)
al.plot([-1.7, -1.7 + 1.2 * np.cos(th)], [0, -1.2 * np.sin(th)], color=DIM, lw=0.9)
al.text(-0.55, -0.85, "25° fwd", fontsize=8.5, color=DIM)
al.text(-1.6, 1.20, "root chord 4.95 → tip 2.97 (taper 0.4)", fontsize=7, color=DIM)
al.text(-1.6, -1.30, "● = tip (forward of root LE)", fontsize=7, color=DIM)

# ================= 参数块 =================
fig.text(0.585, 0.985,
         "MANEUVER BUILD v5 — GEOMETRY REVERTED (real flight: v4 big wing turned SLOWER than original)\n"
         "  Main wing: rootChord 4.95 / taper 0.40 / span 10 / sweep −25 (LE, forward)  ← back to original\n"
         "             thickness 0.10 / dihedral 0 / tipTwist −2 / incidence 2\n"
         "  Flap: span 0→0.58, chord 0.25, flapTravel 40  (v4 advice 30 was WRONG: flaps = turn lift)\n"
         "  Aileron: span 0.58→1, travel 40° (pilot-tuned)\n"
         "  Tailplane: rootChord 3.162 / travel 40° (pilot-tuned) / PITCH ONLY still advised (unverified)\n"
         "  Fin: rudder chord 1.00 / travel 25°  ·  CoG ≈ 4.7 (payloadPosition 0.389)",
         fontsize=7.6, color=INK, va="top",
         bbox=dict(boxstyle="round,pad=0.5", fc="#f4f4f8", ec=DIM, lw=0.6))
fig.text(0.585, 0.705,
         "Colour: green FLAP · orange AILERON · blue TAILPLANE\npurple RUDDER · ● CoG · X CoL",
         fontsize=7.2, color=INK, va="top",
         bbox=dict(boxstyle="round,pad=0.35", fc="#f4f4f8", ec=DIM, lw=0.5))

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "evidence", "fighter-maneuver.png")
os.makedirs(os.path.dirname(out), exist_ok=True)
fig.savefig(out, dpi=170, facecolor="white")
print("saved:", os.path.normpath(out))
