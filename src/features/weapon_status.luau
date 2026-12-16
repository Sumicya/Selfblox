local function installWeaponStatus(C) -- 武页：只读当前装备，未标记的工具不猜作投掷物。
	local feature, me, say, text = C.feature, C.me, C.say, C.text
	local function update()
		local c = me.Character
		local tool = c and c:FindFirstChildOfClass("Tool")
		local yes = tool and (tool:GetAttribute("Throwable") == true or tool:HasTag("Throwable"))
		say("throw_status", if yes then "投掷：" .. tool.Name else "未识别投掷工具")
	end
	feature{ group = "投掷", kind = "text", key = "throw_status", label = "未识别投掷工具", init = update }
	feature{ kind = "tick", loop = update, every = 0.5 }
end
installWeaponStatus(C)

