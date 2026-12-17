#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the real steering input callbacks, not a snapshot of GUI labels."""
from pathlib import Path
import os
import subprocess
import tempfile

src = Path(__file__).resolve().parents[1].joinpath('selfblox.lua').read_text()
steer = src[src.index('\tlocal REACH ='):src.index('\tlocal function moveVec()')]
a = src.index('\t\tlocal finger, moving, offset')
handlers = src[a:src.index('\n\tend\n', a)]
test = '''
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
with tempfile.NamedTemporaryFile(mode='w',suffix='.luau') as f:
    f.write(test); f.flush()
    subprocess.run([os.environ.get('LUAU','luau'),f.name],check=True)
