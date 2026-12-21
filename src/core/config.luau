-- ───────── 配置: _G.SB 覆盖 > JSON > 默认 ─────────
local O = type(rawget(_G, "SB")) == "table" and _G.SB or {}
local FILE, BACKUP_FILE, saved = "Selfblox.json", "Selfblox.json.bak", {}
local function readConfig(path)
	if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
	local okExists, exists = pcall(isfile, path)
	if not okExists or not exists then return nil end
	local okRead, raw = pcall(readfile, path)
	if not okRead or type(raw) ~= "string" then return nil end
	local okDecode, decoded = pcall(Http.JSONDecode, Http, raw)
	if not okDecode or type(decoded) ~= "table" then return nil end
	local schema = rawget(decoded, "_selfblox_schema")
	if schema ~= nil then
		if type(schema) ~= "number" then return nil end
		if schema > 1 then return nil, nil, false, true end -- 新版本配置不被旧脚本覆盖
		if schema ~= 1 then return nil end
		local revision = rawget(decoded, "_selfblox_revision")
		if type(revision) ~= "number" or revision < 0 or revision % 1 ~= 0 or revision == math.huge then return nil end
		local data = {}
		for key, value in pairs(decoded) do
			if key ~= "_selfblox_schema" and key ~= "_selfblox_revision" then data[key] = value end
		end
		return data, revision, false
	end
	return decoded, 0, true -- 旧版直接保存配置对象
end
local mainData, mainRevision, mainLegacy, mainFuture = readConfig(FILE)
local backupData, backupRevision, backupLegacy, backupFuture = readConfig(BACKUP_FILE)
local configRevision, needsConfigMigration = 0, false
local configReadOnly = mainFuture == true or backupFuture == true -- 任一文件来自未来 schema 都不覆盖, 避免写盘时抹掉较新的备份
if mainData and not mainLegacy then
	saved, configRevision = mainData, mainRevision
elseif backupData and not backupLegacy then
	saved, configRevision, needsConfigMigration = backupData, backupRevision, true
elseif mainData then
	saved, configRevision, needsConfigMigration = mainData, mainRevision, true
elseif backupData then
	saved, configRevision, needsConfigMigration = backupData, backupRevision, true
end
local function cloneConfig(data)
	local copy = {}
	for k, v in pairs(data) do copy[k] = v end
	return copy
end
local diskSnapshot = cloneConfig(saved)
local CONFIG_SCHEMA = {
	clock = { kind = "enum", values = { "12", "24" } },
	pos = { kind = "pair" },
	steerpos = { kind = "pair", optional = true },
	only = { kind = "string_list", optional = true, max = 16 },
	tab = { kind = "string", max = 32 },
	turncap = { kind = "number", min = 0.2, max = 2.5 },
	carmaxstuds = { kind = "number", min = 1, max = 10000 },
	hornkey = { kind = "keycode" },
	ackey = { kind = "keycode" },
	deckey = { kind = "keycode" },
}
local CONFIG_WARNED, KNOWN = {}, {}
local function registerConfig(k, default)
	if CONFIG_SCHEMA[k] or default == nil then return end
	local kind = type(default)
	if kind == "boolean" or kind == "number" or kind == "string" or kind == "table" then
		CONFIG_SCHEMA[k] = { kind = kind, max = 128 }
	end
end
local function validConfig(k, value)
	if value == nil then return true, nil end
	local schema = CONFIG_SCHEMA[k]
	if not schema then return false end
	local kind = schema.kind
	if kind == "boolean" then return type(value) == "boolean", value end
	if kind == "number" then
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
		if schema.min then value = math.max(schema.min, value) end
		if schema.max then value = math.min(schema.max, value) end
		return true, value
	end
	if kind == "string" then
		return type(value) == "string" and #value <= (schema.max or 128), value
	end
	if kind == "enum" then
		return table.find(schema.values, value) ~= nil, value
	end
	if kind == "keycode" then
		if type(value) ~= "string" or #value > 32 then return false end
		local ok, key = pcall(function() return Enum.KeyCode[value] end)
		return ok and key ~= nil, value
	end
	if kind == "pair" then
		if type(value) ~= "table" then return false end
		local x, y = rawget(value, 1), rawget(value, 2)
		if type(x) ~= "number" or type(y) ~= "number" then return false end
		if x ~= x or y ~= y or x == math.huge or x == -math.huge or y == math.huge or y == -math.huge then return false end
		for key in pairs(value) do if key ~= 1 and key ~= 2 then return false end end
		return true, { x, y }
	end
	if kind == "string_list" then
		if type(value) ~= "table" then return false end
		local out, n = {}, 0
		for key, item in pairs(value) do
			if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > (schema.max or 16) then return false end
			if type(item) ~= "string" or #item > 32 then return false end
			n += 1
			out[key] = item
		end
		if n ~= #value then return false end
		for i = 1, n do if rawget(value, i) == nil then return false end end
		return true, out
	end
	if kind == "table" then return type(value) == "table", value end
	return false
end
local function configWarning(k)
	if not CONFIG_WARNED[k] then
		CONFIG_WARNED[k] = true
		warn(`[Selfblox] 配置 {k} 类型或取值无效，已回退`)
	end
end
local function opt(k, default)
	KNOWN[k] = true
	registerConfig(k, default)
	local override = rawget(O, k)
	if override ~= nil then
		local ok, value = validConfig(k, override)
		if ok then return value end
		configWarning(k)
	end
	local stored = rawget(saved, k)
	if stored ~= nil then
		local ok, value = validConfig(k, stored)
		if ok then return value end
		configWarning(k)
	end
	local ok, value = validConfig(k, default)
	return if ok then value else default
end
local function encodeConfig(data, revision)
	local payload = cloneConfig(data)
	payload._selfblox_schema, payload._selfblox_revision = 1, revision
	return Http:JSONEncode(payload)
end
local function persistConfig()
	if configReadOnly then warn("[Selfblox] 配置来自更新版本，只读运行，不覆盖配置文件"); return false end
	if type(writefile) ~= "function" then return false end
	local nextRevision = configRevision + 1
	local okBackupEncode, backupText = pcall(encodeConfig, diskSnapshot, configRevision)
	local okMainEncode, mainText = pcall(encodeConfig, saved, nextRevision)
	if not okBackupEncode or not okMainEncode then
		warn("[Selfblox] 配置编码失败，保留上次有效文件")
		return false
	end
	-- 先写入上次确认有效的数据作为备份；备份失败时不覆盖主文件。
	local okBackup, backupError = pcall(writefile, BACKUP_FILE, backupText)
	if not okBackup then warn(`[Selfblox] 配置备份失败: {tostring(backupError)}`); return false end
	local okMain, mainError = pcall(writefile, FILE, mainText)
	if not okMain then warn(`[Selfblox] 配置保存失败: {tostring(mainError)}`); return false end
	diskSnapshot = cloneConfig(saved)
	configRevision, needsConfigMigration = nextRevision, false
	return true
end
local function save(k, value)
	KNOWN[k] = true
	registerConfig(k, value)
	local ok, normalized = validConfig(k, value)
	if not ok then configWarning(k); return false end
	saved[k] = normalized
	persistConfig()
	return true
end
local CLOCK12 = opt("clock", "12") ~= "24" -- 12 小时制默认; _G.SB = { clock = "24" } 切 24
local function clock(sec) return os.date(((if CLOCK12 then "%I" else "%H")) .. ((if sec then ":%M:%S" else ":%M"))) end

