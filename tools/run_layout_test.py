#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""用实际清单和建页循环测试控件的父行、宽度与排序；不运行功能回调。"""
import os
import re
import subprocess
import tempfile
from pathlib import Path

src = (Path(__file__).resolve().parents[1] / 'selfblox.lua').read_text()
# Extract only declarative layout fields; use the script's actual registration and renderer.
decls = []
for line in src.splitlines():
    if not line.lstrip().startswith('feature{'):
        continue
    header = re.split(r'\b(?:init|info|fn|tick|text|set|off|dump|loop|onerr)\s*=', line, maxsplit=1)[0]
    fields = re.findall(r'\b(?:key|id|group|kind|tab|w|h|newRow|hidden) = (?:"[^"\n]*"|1/3|[.\d]+|true)', header)
    paired = re.search(r'num = \{ "[^"\n]+", [\d.]+ \}', header)
    if paired:
        fields.append(paired[0])
    decls.append('feature{cycle={1}, ' + ', '.join(fields) + '}')
register = src[src.index('local function feature(e)'):src.index('local KIND =')]
builder = src[src.index('do\n\tlocal page, pid, cur'):src.index('if #ACTIVE > 0 then show')]
test = '''
local FEATURES,F,S={},{},{}
local function opt(k,d) return d end
local function wanted() return true end
local ROW, ACTIVE, BUILT, FAILED, pages, tabBtns, DUMP = 26,{},{},{},{},{},{}
local n=0
local function ord() n+=1 return n end
local function mk(cls,props,parent) props.Parent=parent return props end
local Enum={AutomaticSize={Y=1},SortOrder={LayoutOrder=1}}
local UDim2, UDim={new=function() end},{new=function() end}
local function on() end
local function row(p,h) return {parent=p,h=h or ROW} end
local function ui() return {} end
local function btn() return {} end
local NOUI={tick=true,dump=true}
local found={}
local KIND=setmetatable({}, {__index=function() return function(e,p,w)
 if e.key then found[e.key..":"..(e.kind or "toggle")]={p,w,e._order} end
end end})
''' + register + '\n' + '\n'.join(decls) + '''
for i,e in ipairs(FEATURES) do e._order=i e.init=nil e.tick=nil e.loop=nil end
''' + builder + '''
local function same(w,...)
 local prev=nil
 for _,key in ipairs({...}) do
  local v=assert(found[key],key)
  assert(v[2]==w,key.." width")
  assert(not prev or (prev[1]==v[1] and prev[3]<v[3]),key.." row/order")
  prev=v
 end
end
same(1/3,"speed:toggle","spd:num","spdmode:cycle")
same(1/2,"up:hold","down:hold")
same(1/2,"acc:num","carfly:num")
same(1/2,"grip:num","turn:num")
same(1/3,"drift:toggle","dacc:num","ddec:num")
same(1/3,"clip:toggle","promptdist:num","nocd:cycle")
same(1/3,"presp:toggle","presp:num")
-- 167: 武器三个分开关摆成一行三格 (总开关收进内部, 不再占控件)
same(1/3,"wmissile:toggle","wammo:toggle","wbomb:toggle")
-- 167: 去重 —— 车穿墙一个三档钮, 油一个三档钮; 旧的两个开关 / 两个钮都不该再有控件
assert(found["carmode:cycle"] and found["oil:cycle"])
assert(not found["clipmode:cycle"] and not found["carclip:toggle"])
assert(pages.gun and not pages.aim and not pages.grab and not pages.hud and #FAILED==0)
assert(not found["pierce:num"] and not found["logmax:num"] and not found["dbrake:hold"])
print("layout: rows/order/width OK")
'''
with tempfile.NamedTemporaryFile(suffix='.luau', mode='w') as f:
    f.write(test)
    f.flush()
    subprocess.run([os.environ.get('LUAU', 'luau'), f.name], check=True)
