#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""用实际功能清单与 finalize 建页循环验证父行、宽度和排序；不执行功能回调。"""
import argparse
import os
import re
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
verify_runtime_version(ROOT)
src = (ROOT / "selfblox.lua").read_text(encoding="utf-8")
if 'Name = "SB_MenuScroll"' not in src or "ScrollingDirection = Enum.ScrollingDirection.Y" not in src or "Active = true" not in src:
    raise SystemExit("菜单必须使用可交互的纵向 ScrollingFrame")
if "AutomaticCanvasSize" in src:
    raise SystemExit("ScrollingFrame 不应依赖 AutomaticCanvasSize 重算隐藏页高度")
if "scroll.CanvasSize = UDim2.new(0, 0, 0, height)" not in src or "pageHeights[name]" not in src:
    raise SystemExit("切页必须按构建时算好的页面高度显式写 CanvasSize")
if "local contentH = scroll.CanvasSize.Y.Offset" not in src or "ROW + contentH)" not in src:
    raise SystemExit("短页必须按内容高度收起菜单, 长页仍受视口上限约束")
if "AutomaticSize = Enum.AutomaticSize.Y" in src:
    raise SystemExit("页面与分组 Frame 不应依赖 AutomaticSize 重算隐藏容器高度")
if "foldHooks" in src or "groupFrame.Visible" in src:
    raise SystemExit("旧分组折叠逻辑未清除")
if 'local title = mk("TextButton", { Name = "SB_Title"' not in src or "on(title.InputBegan, gesture.begin)" not in src or "on(UIS.InputEnded, gesture.finish)" not in src or "on(drag.DragStart, gesture.drag)" not in src or 'save("fold", folded)' not in src or "Visible = not folded" not in src:
    raise SystemExit("顶栏整条短按折叠/展开、拖动互斥或状态保存缺失")
if 'Text = VERSION, TextXAlignment = Enum.TextXAlignment.Center' not in src:
    raise SystemExit("顶栏标题必须居中")
if 'Name = "SB_Fold"' in src or 'Text = if folded then "+" else "−"' in src:
    raise SystemExit("顶栏不应保留加减折叠标识")
if "if e.group ~= curGName then" not in src or "curGName, cur, used, curH, curGroup = e.group, nil, 0, nil, nil" not in src:
    raise SystemExit("控件离开分组时必须清空旧分组容器")
if "VerticalScrollBarInset = Enum.ScrollBarInset.None" not in src or "ScrollBarThickness = 4" not in src:
    raise SystemExit("滚动条必须保留可见且不得额外预留内容宽度")
if "on(UIS.InputChanged, gesture.move)" not in src:
    raise SystemExit("顶栏拖动必须按输入位移阈值取消点击")
if "PaddingRight = UDim.new(0, 9)" in src:
    raise SystemExit("滚动条右侧不应保留避让区")
if 'PaddingBottom = UDim.new(0, 4)' in src:
    raise SystemExit("短页底部不应再保留独立 4px 空白")

# 只保留每条 feature 声明的布局字段；函数体和运行逻辑由测试替身隔离。
decls = []
for line in src.splitlines():
    if not line.lstrip().startswith("feature{"):
        continue
    header = re.split(r"\b(?:init|info|fn|tick|text|set|off|dump|loop|onerr)\s*=", line, maxsplit=1)[0]
    fields = re.findall(r'\b(?:key|id|group|kind|tab|w|h|newRow|hidden|layout) = (?:"[^"\n]*"|1/3|[.\d]+|true)', header)
    paired = re.search(r'num = \{ "[^"\n]+", [\d.]+ \}', header)
    if paired:
        fields.append(paired[0])
    decls.append("feature{cycle={1}, " + ", ".join(fields) + "}")

# Use the current copied-definition registry and the real finalize renderer.
register_start = "local function feature(definition)"
register_end = "local function inFeatureScope"
if register_start not in src or register_end not in src:
    raise SystemExit("找不到当前 feature(definition) 注册器边界")
register = src[src.index(register_start):src.index(register_end)]
builder_start = "do\n\tlocal page, pid, cur"
builder_end = "if #ACTIVE > 0 then show"
if builder_start not in src or builder_end not in src:
    raise SystemExit("找不到 finalize 建页循环边界")
builder = src[src.index(builder_start):src.index(builder_end)]

test = r'''
local FEATURES,F,S,W={},{},{},{}
local FEATURE_RUNTIME=setmetatable({}, {__mode="k"})
local CONFIG_SCHEMA={}
local function opt(k,d) return d end
local function save() end
local function wanted() return true end
local ROW,ACTIVE,BUILT,FAILED,pages,pageHeights,tabBtns,DUMP=26,{},{},{},{},{},{},{}
local n=0
local function ord() n+=1 return n end
local Enum={AutomaticSize={Y="Y"},SortOrder={LayoutOrder="LayoutOrder"},TextXAlignment={Left="Left"}}
local Vector2={zero={X=0,Y=0}}
local Color3={fromRGB=function() return {} end}
local UDim={new=function(scale,offset) return {Scale=scale,Offset=offset} end}
local UDim2={
 new=function(xs,xo,ys,yo)
  return {X={Scale=xs,Offset=xo},Y={Scale=ys,Offset=yo}}
 end,
 fromOffset=function(x,y) return {X={Scale=0,Offset=x},Y={Scale=0,Offset=y}} end,
}
local function add(parent,child)
 if parent then child.Parent=parent; parent._children=parent._children or {}; table.insert(parent._children,child) end
 return child
end
local function instance(class,props,parent)
 local o={ClassName=class,_children={}}
 for k,v in pairs(props or {}) do o[k]=v end
 function o:GetChildren() return self._children end
 return add(parent,o)
end
local function mk(class,props,parent) return instance(class,props,parent) end
local function ui(class,parent,w,props)
 props=props or {}
 props.Size=props.Size or UDim2.new(w or 1,0,1,0)
 return instance(class,props,parent)
end
local function row(parent,h) return instance("Frame",{Size=UDim2.new(1,0,0,h or ROW),Visible=true},parent) end
local function text(parent,s,w) return ui("TextLabel",parent,w,{Text=s}) end
local function btn(parent,s,fn,w) return ui("TextButton",parent,w,{Text=s}) end
local function on() end
local function lit() end
local function show() end
local function fitActivePage() end
local rootScope={}
function rootScope:child()
 local scope={closed=false}
 function scope:close() self.closed=true end
 return scope
end
local function withScope(scope,fn,...) return fn(...) end
local function spawn() end
local alive={value=true}
local RunService={PreRender={},PreSimulation={}}
local cam0={ViewportSize={X=800,Y=600}}
local vp=cam0.ViewportSize
local title={Position=UDim2.fromOffset(10,10)}
local body=instance("Frame",{},nil)
local scroll=instance("ScrollingFrame",{CanvasSize=UDim2.new(0,0,0,0),CanvasPosition=Vector2.zero},body)
local tabs=instance("Frame",{},body)
local ownTbl=setmetatable({}, {__mode="k"})
local NOUI={tick=true,dump=true}
local found={}
local KIND=setmetatable({}, {__index=function(_,k)
 return function(e,p,w)
  if e.key and not NOUI[k] then
   local ctl=instance("TextButton",{Size=UDim2.new(w or 1,0,1,0)},p)
   found[e.key..":"..(e.kind or "toggle")]={p,w,e._order,e.layout}
   return ctl
  end
  return nil
 end
end})
''' + register + '\n' + '\n'.join(decls) + r'''
for i,e in ipairs(FEATURES) do
 e._order=i
 e.init=nil; e.tick=nil; e.loop=nil; e.dump=nil; e.off=nil
end
for _,e in ipairs(FEATURES) do
 if e.kind=="page" and wanted(e.id) then ACTIVE[#ACTIVE+1]=e end
end
''' + builder + r'''
local function same(width,...)
 local previous=nil
 for _,key in ipairs({...}) do
  local item=assert(found[key],key)
  assert(item[2]==width,key.." width")
  assert(not previous or (previous[1]==item[1] and previous[3]<item[3]),key.." row/order")
  previous=item
 end
end
same(1/3,"speed:toggle","spd:num","spdmode:cycle")
same(1/2,"up:hold","down:hold")
same(1/2,"acc:num","carfly:num")
assert(found["up:hold"][4]=="pair" and found["down:hold"][4]=="pair")
assert(found["acc:num"][4]=="pair" and found["carfly:num"][4]=="pair")
same(1/2,"grip:num","turn:num")
same(1/3,"drift:toggle","dacc:num","ddec:num")
same(1/3,"clip:toggle","promptdist:num","nocd:cycle")
same(1/3,"presp:toggle","presp:num")
same(1/3,"wmissile:toggle","wammo:toggle","wbomb:toggle")
assert(found["speed:toggle"][4]=="triple" and found["spdmode:cycle"][4]=="triple")
assert(found["wmissile:toggle"][4]=="triple" and found["wbomb:toggle"][4]=="triple")
for _,key in ipairs({"pmaneuver:toggle","oil:cycle","pguard:toggle"}) do
 local item=assert(found[key],key)
 assert(item[2]==1/2,key.." 双列 1/2")
end
assert(found["pmYawL:hold"]==nil and found["pmPitchUp:hold"]==nil and found["pmanrate:num"]==nil)
assert(found["carmode:cycle"] and found["oil:cycle"])
assert(not found["logint:num"] and not found["logdetail:toggle"] and not found["logslice:toggle"] and not found["wdiag:toggle"], "志页调试控件隐藏")
assert(found["log_status:text"], "志页只留 KB 状态行")
local rb = assert(found["rec:toggle"], "录制按钮还在")
assert(rb[2] == 1/3, "录制按钮标准 1/3 行")
local lw = assert(found["logwrite:cycle"], "写入 覆盖/追加 按钮还在 (藏了就没法追加)")
assert(lw[2] == 1/3, "写入按钮标准 1/3 行")
assert(not found["clipmode:cycle"] and not found["carclip:toggle"])
assert(pages.gun and not pages.aim and not pages.grab and not pages.hud and #FAILED==0)
assert(pages.gun.Parent==scroll)
local pageCount=0
for _ in pairs(pages) do pageCount+=1 end
assert(pageCount>=5 and pageHeights.moc and pageHeights.gun and pageHeights.sibs and pageHeights.drift and pageHeights.log and pageHeights.plane)
-- 每页高度写死为直接子控件高度之和, 分组高度写死为组内行高之和
for id,pg in pairs(pages) do
 local sum=0
 for _,child in ipairs(pg:GetChildren()) do
  if child.ClassName~="UIListLayout" then
   assert(child.Size and child.Size.Y, id.." child size")
   sum += child.Size.Y.Offset
   if child.ClassName=="Frame" then
    local isGroup=false
    for _,gc in ipairs(child:GetChildren()) do if gc.ClassName=="UIListLayout" then isGroup=true end end
    if isGroup then
     assert(child.AutomaticSize==nil, id.." group AutomaticSize")
     local gsum=0
     for _,gc in ipairs(child:GetChildren()) do
      if gc.ClassName~="UIListLayout" then gsum += gc.Size.Y.Offset end
     end
     assert(child.Size.Y.Offset==gsum, id.." group height")
    end
   end
  end
 end
 assert(pg.AutomaticSize==nil, id.." page AutomaticSize")
 assert(pg.Size.Y.Offset==sum, id.." page height "..tostring(pg.Size.Y.Offset).." vs "..tostring(sum))
 assert(pageHeights[id]==sum, id.." pageHeights "..tostring(pageHeights[id]).." vs "..tostring(sum))
end
local sawGroup, sawFold=false,false
for _,pg in pairs(pages) do
 for _,child in ipairs(pg:GetChildren()) do
  if child.ClassName=="TextLabel" then sawGroup=true end
  if child.ClassName=="TextButton" and type(child.Text)=="string" and child.Text:sub(1,1)=="▾" then sawFold=true end
 end
end
assert(not sawFold,"group fold buttons are absent")
assert(not sawGroup,"group title labels are absent")
assert(not found["pierce:num"] and not found["logmax:num"] and not found["dbrake:hold"])
print("layout: rows/order/width OK")
'''

ap = argparse.ArgumentParser()
ap.add_argument("--luau", default=os.environ.get("LUAU"))
ap.add_argument("--timeout", type=float, default=180.0)
args = ap.parse_args()
executable = resolve_executable(args.luau)
if not executable:
    raise SystemExit("找不到 luau: 用 --luau 指定、设 LUAU 或加入 PATH")
if args.timeout <= 0:
    ap.error("--timeout 必须大于 0")

raise SystemExit(run_luau_test(
    test, executable=executable, cwd=ROOT, timeout=args.timeout,
    prefix="layout_test_", label="布局测试", success_marker="layout: rows/order/width OK",
))
