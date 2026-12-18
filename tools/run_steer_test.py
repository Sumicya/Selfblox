#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the real steering input callbacks, not a snapshot of GUI labels."""
import argparse
import os
from pathlib import Path
import sys
import tempfile

from luau_runner import resolve_executable, run_tool, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "selfblox.lua"
START_STEER = "\tlocal REACH ="
END_STEER = "\tlocal function moveVec()"
START_HANDLERS = "\t\tlocal finger, moving, offset"
END_HANDLERS = "\n\tend\n"


def extract(source, start, end, label):
    if source.count(start) != 1:
        raise ValueError(f"{label} 起始标记必须出现一次")
    a = source.index(start)
    b = source.find(end, a + len(start))
    if b < 0:
        raise ValueError(f"{label} 结束标记缺失或顺序错误")
    return source[a:b]


def build_test(source):
    steer = extract(source, START_STEER, END_STEER, "转向计算")
    handlers = extract(source, START_HANDLERS, END_HANDLERS, "转向回调")
    return '''
local callbacks={}; local function on(key,fn) callbacks[key]=fn end
local track={AbsolutePosition=vector.create(100,10,0), InputBegan='track'}
local knob={InputBegan='knob'}; local CENTER={}; local dragX
local UDim2={new=function(_,x) return x end, fromOffset=function(x,y) return {X={Offset=x},Y={Offset=y}} end}
local Vector2={new=function(x,y) return vector.create(x,y,0) end}; local vp={X=800,Y=400}
local workspace={}; local body={Visible=true}; local foldHooks={}; local saved
local TRACK_W, TRACK_H, KNOB_R=200,36,18
local UIS={InputChanged='move',InputEnded='end',WindowFocusReleased='blur'}
local Enum={UserInputType={MouseButton1='mouse',MouseMovement='motion'}}
local function tap(i) return i.UserInputType=='touch' end
local function save(k,v) saved=v end
''' + steer + handlers + '''
local p={UserInputType='touch', Position=vector.create(241,28,0)}
callbacks.track(p); assert(steer()==0.5 and track.Position==nil)
p.Position=vector.create(0,0,0); callbacks.move(p); assert(steer()==-1)
callbacks.blur(); assert(knob.Position==CENTER and steer()==0)
body.Visible=false; p.Position=vector.create(150,25,0); callbacks.track(p)
p.Position=vector.create(165,40,0); callbacks.move(p); assert(track.Position.X.Offset==115)
callbacks['end'](p); assert(saved[1]==115 and saved[2]==25)
print('steer: track tap, continuous travel, release, folded drag OK')
'''


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--luau", default=os.environ.get("LUAU"))
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args(argv)
    verify_runtime_version(ROOT)
    executable = resolve_executable(args.luau)
    if not executable:
        parser.error("找不到 luau: 用 --luau 指定、设 LUAU 或加入 PATH")
    if args.timeout <= 0:
        parser.error("--timeout 必须大于 0")
    try:
        test = build_test(SOURCE.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"steer test source error: {exc}", file=sys.stderr)
        return 2
    path = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", suffix=".luau", encoding="utf-8", delete=False) as file:
            file.write(test)
            path = file.name
        result = run_tool(executable, [path], cwd=ROOT, timeout=args.timeout)
        print(result.stdout, end="")
        return result.returncode
    finally:
        if path and os.path.exists(path):
            os.unlink(path)


if __name__ == "__main__":
    raise SystemExit(main())
