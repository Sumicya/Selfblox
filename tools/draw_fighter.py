#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# 战斗机机动性改法图 v3(极致机动): python3 tools/draw_fighter.py → docs/evidence/fighter-maneuver.png
# 三个独立子图(顶视/正视/前缘视图)+ 参数块, 互不叠。游戏的「清扫」是 50% 弦线后掠(读数), 换算成前缘后掠画:
#   TIP_LE = 根LE + (半展长)·tan(清扫) + (根弦−尖弦)/2
# 数值口径见 CHANGELOG v149 条; 造价不设限(只参考)。
import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon

# ---- 主翼(极值化): 根弦 6.00 / 锥形 50% / 尺寸 10 不动 / 清扫 -15(前缘≈30°) / 厚 10% / 二面角 0° ----
ROOT_LE, ROOT_C = 2.92, 6.00
TAPER, SPAN_HALF = 0.50, 5.0
ROOT_Y = 2.92
SWEEP_MID = np.deg2rad(15.0)              # 滑条 -15(50% 弦线后掠 15°, 前缘后移方向)
TIP_C = ROOT_C * (1 - TAPER)              # 3.00
TIP_LE = ROOT_LE + SPAN_HALF * np.tan(SWEEP_MID) + (ROOT_C - TIP_C) / 2   # 5.76
TIP_TE = TIP_LE + TIP_C                   # 8.76
ROOT_TE = ROOT_LE + ROOT_C                # 8.92
LE_SWEEP = np.degrees(np.arctan((TIP_LE - ROOT_LE) / SPAN_HALF))          # ≈ 29.6°

def le(x):  return ROOT_LE + (x - ROOT_Y) * (TIP_LE - ROOT_LE) / SPAN_HALF
def te(x):  return ROOT_TE + (x - ROOT_Y) * (TIP_TE - ROOT_TE) / SPAN_HALF
def chord(x): return te(x) - le(x)

# ---- 尾翼2(全动平尾, 居中): 总展长 4.21(半展 2.105) / 根弦 3.30 / 尖弦 2.60 / 清扫 -15 / 只投球 25° ----
STAB_Y, STAB_HALF = 8.13, 2.105
STAB_ROOT_C, STAB_TIP_C = 3.30, 2.60
STAB_TIP_LE = STAB_Y + STAB_HALF * np.tan(SWEEP_MID) + (STAB_ROOT_C - STAB_TIP_C) / 2
STAB_TIP_TE = STAB_TIP_LE + STAB_TIP_C

# ---- 襟翼(内 55% 半展)/ elevons(外 45%, 行程 25°) ----
FLAP_OUT = ROOT_Y + 0.55 * SPAN_HALF      # x = 5.67
def ctrl_poly(x0, x1, frac0, frac1):
    return [(le(x0) + frac0 * chord(x0), x0), (te(x0), x0), (te(x1), x1), (le(x1) + frac1 * chord(x1), x1)]
flap_pts = ctrl_poly(ROOT_Y, FLAP_OUT, 0.5, 0.5)
elev_pts = ctrl_poly(FLAP_OUT, ROOT_Y + SPAN_HALF, 0.6, 0.6)

COG_X, COL_X = 4.5, 4.75                  # CoG 机鼻后 4.4–4.6(取中), CoL 后 10–30 cm(取中)
GRAY, INK, DIM = "#3b3b42", "#111114", "#8a8a92"

fig = plt.figure(figsize=(12.0, 7.0), dpi=170)

# ================= ① 顶视 =================
ax = fig.add_axes([0.02, 0.04, 0.55, 0.92])
ax.set_xlim(-1.4, 13.0)
ax.set_ylim(-9.8, 13.6)
ax.set_aspect("equal")
ax.axis("off")
ax.text(-1.2, 13.0, "① TOP VIEW   x = m aft of nose, y = m lateral", fontsize=9, color=INK, weight="bold")
# 镜像机翼(浅)
for pts in ([(ROOT_LE, -ROOT_Y), (ROOT_TE, -ROOT_Y), (TIP_TE, -(ROOT_Y + SPAN_HALF)), (TIP_LE, -(ROOT_Y + SPAN_HALF))],):
    ax.add_patch(Polygon(pts, closed=True, fc=GRAY, ec=INK, lw=0.8, alpha=0.35, zorder=2))
ax.text(5.9, -5.6, "(mirrored)", fontsize=6.5, color=DIM, ha="center", zorder=5)
# 机身
fuse = [(0, -0.30), (1.5, -0.52), (7.6, -0.52), (11.2, -0.16), (11.6, 0), (11.2, 0.16), (7.6, 0.52), (1.5, 0.52), (0, 0.30)]
ax.add_patch(Polygon(fuse, closed=True, fc=GRAY, ec=INK, lw=0.9, alpha=0.9, zorder=3))
ax.text(4.6, -0.30, "Fuselage", fontsize=6.8, color="#e8e8ee", ha="center", zorder=5)
# 全动平尾(居中, 蓝, 六边形箭形: 根弦在中线, 尖弦在两端)
stab_poly = [(STAB_Y, 0), (STAB_TIP_LE, STAB_HALF), (STAB_TIP_TE, STAB_HALF),
             (STAB_Y + STAB_ROOT_C, 0), (STAB_TIP_TE, -STAB_HALF), (STAB_TIP_LE, -STAB_HALF)]
ax.add_patch(Polygon(stab_poly, closed=True, fc="#2f6fb2", ec=INK, lw=1.0, alpha=0.55, zorder=2))
ax.text(10.25, -3.05, "STABILATOR 25°", fontsize=7, color="#2f6fb2", ha="center", zorder=5)
ax.text(10.25, -3.75, "pitch only (all-moving)", fontsize=6.8, color="#2f6fb2", ha="center", zorder=5)
# 右翼 + 襟翼 + elevon
ax.add_patch(Polygon([(ROOT_LE, ROOT_Y), (ROOT_TE, ROOT_Y), (TIP_TE, ROOT_Y + SPAN_HALF), (TIP_LE, ROOT_Y + SPAN_HALF)],
                     closed=True, fc=GRAY, ec=INK, lw=1.0, alpha=0.9, zorder=3))
ax.add_patch(Polygon(flap_pts, closed=True, fc="#2e8b57", ec=INK, lw=0.8, zorder=4))
ax.add_patch(Polygon(elev_pts, closed=True, fc="#d2691e", ec=INK, lw=0.8, zorder=4))
ax.text(7.55, 4.15, "FLAP 30%", fontsize=7, color="white", ha="center", zorder=5)
ax.text(8.12, 6.55, "ELEVON", fontsize=6.8, color="white", ha="center", zorder=5)
ax.text(8.12, 7.05, "25°", fontsize=6.8, color="white", ha="center", zorder=5)
# 垂尾
ax.add_patch(Polygon([(7.35, -0.2), (9.65, -0.2), (10.35, -0.06), (7.6, -0.06)],
                     closed=True, fc="#6b4fa0", ec=INK, lw=0.9, zorder=4))
ax.text(6.6, -2.35, "RUDDER 50%", fontsize=7, color="#6b4fa0", ha="center", zorder=5)
# CoG / CoL
ax.add_patch(plt.Rectangle((4.4, -1.7), 0.2, 3.4, fc="#c22", alpha=0.14, ec="none", zorder=2))
ax.plot([COG_X], [0], marker="o", ms=8, color="#c22", mec="white", mew=1.2, zorder=7)
ax.text(COG_X, -1.35, "CoG 4.4–4.6", fontsize=7.2, color="#c22", ha="center", zorder=7)
ax.plot([COL_X], [1.15], marker="X", ms=8, color="#1273b8", mec="white", mew=1.0, zorder=7)
ax.text(COL_X + 0.22, 1.75, "CoL", fontsize=7.2, color="#1273b8", zorder=7)
# 尺寸
ax.annotate("", xy=(12.4, ROOT_Y), xytext=(12.4, ROOT_Y + SPAN_HALF), arrowprops=dict(arrowstyle="<->", color=DIM, lw=0.8))
ax.text(12.55, 5.6, "span 10.0", fontsize=7, color=DIM, rotation=90, va="center")
ax.annotate("", xy=(ROOT_LE, 12.3), xytext=(ROOT_TE, 12.3), arrowprops=dict(arrowstyle="<->", color=DIM, lw=0.8))
ax.text(5.92, 12.45, "root chord 6.00", fontsize=7, color=DIM, ha="center")
ax.annotate("", xy=(TIP_LE, 10.35), xytext=(TIP_TE, 10.35), arrowprops=dict(arrowstyle="<->", color=DIM, lw=0.8))
ax.text(7.26, 10.45, "tip 3.00", fontsize=7, color=DIM, ha="center")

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
af.text(0.35, 1.32, "fin / rudder 50%", fontsize=7.2, color="#6b4fa0")
af.text(5.35, -0.62, "dihedral 0°", fontsize=7.2, color=DIM, ha="center")
af.text(-3.2, 0.62, "stabilator", fontsize=7.2, color="#2f6fb2", ha="center")
af.annotate("", xy=(-6.85, -1.15), xytext=(-8.35, -1.15), arrowprops=dict(arrowstyle="->", color=DIM, lw=1.0))
af.text(-8.75, -1.62, "thrust line through CoG", fontsize=7, color=DIM)

# ================= ③ 前缘视图(展向对比用) =================
al = fig.add_axes([0.585, 0.40, 0.40, 0.24])
al.set_xlim(-2.6, 3.4)
al.set_ylim(-0.55, 2.15)
al.set_aspect("equal")
al.axis("off")
al.text(-2.5, 1.80, "③ LE SWEEP 30°  (game slider: sweep −15 at 50% chord)", fontsize=8.2, color=INK, weight="bold")
th = np.deg2rad(LE_SWEEP)
al.plot([-1.7, -1.7 + 3.1 * np.cos(th)], [0, 3.1 * np.sin(th)], color=INK, lw=2.6, solid_capstyle="round")
al.plot([-1.7, -1.7 + 3.1 * np.cos(th)], [0.38, 0.38 + 3.1 * np.sin(th)], color="#2f6fb2", lw=2.2, solid_capstyle="round")
al.plot([-1.7 + 3.1 * np.cos(th)], [3.1 * np.sin(th)], marker="o", ms=6, color="#c22")
al.plot([-1.7, -1.7 + 1.2], [0, 0], color=DIM, lw=0.9)
al.plot([-1.7, -1.7 + 1.2 * np.cos(th)], [0, 1.2 * np.sin(th)], color=DIM, lw=0.9)
al.text(-0.85, 0.10, f"{LE_SWEEP:.0f}°", fontsize=8.5, color=DIM)
al.text(-1.6, -0.50, "wing LE   ● = tip", fontsize=7, color=DIM)

# ================= 参数块 =================
fig.text(0.585, 0.985,
         "EXTREME MANEUVER BUILD v3\n"
         "  Wing: root 6.00 / taper 50% / sweep −15 (mid) / thickness 10%\n"
         "        dihedral 0° / washout −2° / incidence 2°   →   area ≈ 45 m²\n"
         "  Stabilator2: root 3.30 / travel 25° / pitch only (all-moving)\n"
         "  Elevons 25°  ·  Flaps 30%  ·  Rudder 50%\n"
         "  CoG 4.4–4.6 m aft of nose (25–28% chord)  ·  CoL 10–30 cm behind\n"
         "  Stall ≈ 132 km/h (unverified)  ·  fuel 1%  ·  cost not limited (ref only)",
         fontsize=7.6, color=INK, va="top",
         bbox=dict(boxstyle="round,pad=0.5", fc="#f4f4f8", ec=DIM, lw=0.6))
fig.text(0.585, 0.705,
         "Colour: green FLAP · orange ELEVON · blue STABILATOR\npurple RUDDER · ● CoG · X CoL",
         fontsize=7.2, color=INK, va="top",
         bbox=dict(boxstyle="round,pad=0.35", fc="#f4f4f8", ec=DIM, lw=0.5))

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "evidence", "fighter-maneuver.png")
os.makedirs(os.path.dirname(out), exist_ok=True)
fig.savefig(out, dpi=170, facecolor="white")
print("saved:", os.path.normpath(out), f"LE_sweep={LE_SWEEP:.1f}°")
