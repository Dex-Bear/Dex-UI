local Core = {}
local BugReportManager = {}

BugReportManager.Folder = "DexUI"
BugReportManager.AppName = "Dex UI"
BugReportManager.Library = nil
BugReportManager.WebhookUrl = ""
BugReportManager.ErrorLog = {}
BugReportManager.LogLines = {}
BugReportManager.LoadedAt = tick()
BugReportManager._ConsoleConn = nil
BugReportManager._SigMap = {}
BugReportManager._BoundErrorLog = nil
BugReportManager._BoundSigMap = {}
BugReportManager._LastWebhookAt = 0
BugReportManager.Categories = {
	"UI / Layout",
	"Controls / Inputs",
	"Notifications",
	"Config / Save",
	"Theme / VFX",
	"Keybind / Window",
	"Performance",
	"Compatibility",
	"Other",
}
BugReportManager.Severities = { "Minor", "Major", "Crash / Freeze" }
BugReportManager.Capabilities = {
	"identifyexecutor",
	"request",
	"getgenv",
	"gethui",
	"hookmetamethod",
	"hookfunction",
	"getrawmetatable",
	"newcclosure",
	"checkcaller",
	"cloneref",
	"setclipboard",
	"readfile",
	"writefile",
	"isfile",
	"isfolder",
	"makefolder",
	"listfiles",
	"delfile",
	"getcustomasset",
	"sethiddenproperty",
}

local SkipLogPhrases = {
	"Failed to load sound",
	"Font family",
	"Cloud instance must exist",
	"Infinite yield possible",
	"unknown index from name",
	"tried to set the parent of",
}

local StageMap = {
	["1"] = "[1] Load",
	load = "[1] Load",
	["[1] load"] = "[1] Load",
	["2"] = "[2] UI",
	ui = "[2] UI",
	["[2] ui"] = "[2] UI",
	["3"] = "[3] Task",
	task = "[3] Task",
	["[3] task"] = "[3] Task",
	["4"] = "[4] Remote",
	remote = "[4] Remote",
	["[4] remote"] = "[4] Remote",
	e = "[E] Console",
	error = "[E] Console",
	["[e] console"] = "[E] Console",
	w = "[W] Warning",
	warn = "[W] Warning",
	warning = "[W] Warning",
	["[w] warning"] = "[W] Warning",
}

function Core.NormalizeStage(stageTag)
	if type(stageTag) == "number" then
		return StageMap[tostring(stageTag)] or "[3] Task"
	end
	local raw = tostring(stageTag or "")
	local clean = string.lower((raw:gsub("^%s+", ""):gsub("%s+$", "")))
	if clean == "" then
		return "[3] Task"
	end
	if StageMap[clean] then
		return StageMap[clean]
	end
	if string.sub(raw, 1, 1) == "[" then
		return raw
	end
	return "[3] Task"
end

function Core.TrimText(text, maxLen)
	local s = tostring(text or ""):gsub("\r\n", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
	if maxLen and #s > maxLen then
		return string.sub(s, 1, maxLen) .. "..."
	end
	return s
end

function Core.FormatEntryText(stage, feature, baseErr, count)
	local head = (feature and feature ~= "") and (feature .. ": " .. baseErr) or baseErr
	local prefix = (stage and stage ~= "" and string.sub(head, 1, #stage) ~= stage) and (stage .. " | ") or ""
	local suffix = (count and count > 1) and (" (x" .. tostring(count) .. ")") or ""
	return prefix .. head .. suffix
end

function Core.PushDiagnostic(logList, sigMap, stage, feature, errMsg, tracebackStr, timeStr, hitCount)
	if type(logList) ~= "table" then
		return nil
	end
	sigMap = type(sigMap) == "table" and sigMap or {}
	local cleanStage = Core.NormalizeStage(stage)
	local cleanFeature = Core.TrimText(feature or "", 80)
	local baseErr = Core.TrimText(errMsg or "Unknown error", 280)
	local cleanTb = tracebackStr and tracebackStr ~= "" and Core.TrimText(tracebackStr, 480) or nil
	local addHits = math.max(1, tonumber(hitCount) or 1)
	local signature = cleanStage .. "|" .. cleanFeature .. "|" .. string.sub(baseErr, 1, 180)
	local existing = sigMap[signature]
	if existing and type(existing) == "table" then
		local nextCount = (tonumber(existing.count) or 1) + addHits
		existing.count = nextCount
		existing.time = timeStr
		existing.stage = cleanStage
		existing.feature = cleanFeature
		existing.baseText = baseErr
		existing.text = Core.FormatEntryText(cleanStage, cleanFeature, baseErr, nextCount)
		if cleanTb then
			existing.traceback = cleanTb
		end
		return existing
	end
	local entry = {
		time = timeStr,
		stage = cleanStage,
		feature = cleanFeature,
		baseText = baseErr,
		text = Core.FormatEntryText(cleanStage, cleanFeature, baseErr, addHits),
		traceback = cleanTb,
		signature = signature,
		count = addHits,
	}
	sigMap[signature] = entry
	table.insert(logList, entry)
	while #logList > 100 do
		local removed = table.remove(logList, 1)
		if type(removed) == "table" and removed.signature and sigMap[removed.signature] == removed then
			sigMap[removed.signature] = nil
		end
	end
	return entry
end

function Core.GetEnvTable()
	if type(getgenv) == "function" then
		local ok, env = pcall(getgenv)
		if ok and type(env) == "table" then
			return env
		end
	end
	return _G
end

function Core.CopyToClipboard(text)
	local env = Core.GetEnvTable()
	local fn = (type(env) == "table" and (rawget(env, "setclipboard") or rawget(env, "toclipboard") or rawget(env, "set_clipboard")))
		or (type(setclipboard) == "function" and setclipboard)
		or (type(toclipboard) == "function" and toclipboard)
		or (type(set_clipboard) == "function" and set_clipboard)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, tostring(text))
end

function Core.ResolveRequestFn()
	local env = Core.GetEnvTable()
	local fn = (type(env) == "table" and (rawget(env, "ExploitReq") or rawget(env, "request") or rawget(env, "http_request") or rawget(env, "httprequest")))
		or (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (type(httprequest) == "function" and httprequest)
		or (type(http) == "table" and type(http.request) == "function" and http.request)
	return type(fn) == "function" and fn or nil
end

function BugReportManager:SetLibrary(library)
	self.Library = library
	if type(library) == "table" and type(library.GetFolder) == "function" then
		self.Folder = library:GetFolder() or self.Folder
	end
	return self
end

function BugReportManager:SetFolder(folder)
	self.Folder = tostring(folder or "DexUI")
	return self
end

function BugReportManager:SetAppName(name)
	self.AppName = tostring(name or "Dex UI")
	return self
end

function BugReportManager:SetWebhookUrl(url)
	self.WebhookUrl = tostring(url or ""):gsub("^%s+", ""):gsub("%s+$", "")
	return self
end

function BugReportManager:RecordDiagnostic(stageTag, featureName, err, traceback)
	local timeStr = os.date("!%H:%M:%S")
	local entry = Core.PushDiagnostic(self.ErrorLog, self._SigMap, stageTag, featureName, err, traceback, timeStr)
	if self._BoundErrorLog and self._BoundErrorLog ~= self.ErrorLog then
		Core.PushDiagnostic(self._BoundErrorLog, self._BoundSigMap, stageTag, featureName, err, traceback, timeStr)
	end
	return entry
end

function BugReportManager:CaptureTaskError(stageTag, featureName, err, traceback)
	if self ~= BugReportManager then
		traceback = err
		err = featureName
		featureName = stageTag
		stageTag = self
		self = BugReportManager
	end
	return self:RecordDiagnostic(stageTag or "[3] Task", featureName, err, traceback)
end

function BugReportManager:AttachConsoleHook(attachOpts)
	if self._ConsoleConn then
		return self._ConsoleConn
	end
	local captureWarn = not (type(attachOpts) == "table" and attachOpts.CaptureWarnings == false)
	local logService = game:GetService("LogService")
	self._ConsoleConn = logService.MessageOut:Connect(function(msg, msgType)
		local isError = msgType == Enum.MessageType.MessageError
		local isWarn = captureWarn and msgType == Enum.MessageType.MessageWarning
		if not isError and not isWarn then
			return
		end
		local text = tostring(msg or "")
		for _, phrase in SkipLogPhrases do
			if string.find(text, phrase, 1, true) then
				return
			end
		end
		if isError then
			self:RecordDiagnostic("[E] Console", "", text, nil)
		else
			self:RecordDiagnostic("[W] Warning", "", text, nil)
		end
	end)
	return self._ConsoleConn
end

function BugReportManager:SetCategories(list)
	if type(list) == "table" and #list > 0 then
		self.Categories = list
	end
	return self
end

function BugReportManager:AddError(msg, stageTag)
	return self:RecordDiagnostic(stageTag or "[E] Console", "", msg, nil)
end

function BugReportManager:Log(msg)
	local line = os.date("!%H:%M:%S") .. " " .. tostring(msg)
	table.insert(self.LogLines, line)
	if #self.LogLines > 200 then
		table.remove(self.LogLines, 1)
	end
end

function Core.DetectExecutorName()
	local env = Core.GetEnvTable()
	local fn = (type(env) == "table" and (rawget(env, "identifyexecutor") or rawget(env, "getexecutorname")))
		or (type(identifyexecutor) == "function" and identifyexecutor)
		or (type(getexecutorname) == "function" and getexecutorname)
	if type(fn) == "function" then
		local ok, name = pcall(fn)
		if ok and name and name ~= "" then
			return tostring(name)
		end
	end
	return "Unknown"
end

function Core.ScanCapabilities(list, custom)
	if type(custom) == "table" and type(custom.list) == "table" and type(custom.missing) == "table" then
		return custom.list, custom.missing
	end
	local env = Core.GetEnvTable()
	local missing = {}
	for _, fnName in list do
		local val = type(env) == "table" and rawget(env, fnName) or nil
		if type(val) ~= "function" then
			if fnName == "request" and Core.ResolveRequestFn() ~= nil then
				val = true
			elseif fnName == "setclipboard" and type(env) == "table" and (type(rawget(env, "toclipboard")) == "function" or type(rawget(env, "set_clipboard")) == "function") then
				val = true
			elseif type(_G[fnName]) == "function" then
				val = true
			end
		end
		if not val then
			table.insert(missing, fnName)
		end
	end
	return list, missing
end

function BugReportManager:BuildBugReportSection(tab, opts)
	local Fn = {}
	opts = type(opts) == "table" and opts or {}
	local lib = opts.Library or self.Library or DexUI
	local folder = opts.Folder or self.Folder or "DexUI"
	local executorName = opts.ExecutorName or Core.DetectExecutorName()
	local errorLog = type(opts.ErrorLog) == "table" and opts.ErrorLog or self.ErrorLog
	local logLines = type(opts.LogLines) == "table" and opts.LogLines or self.LogLines
	local settings = type(opts.Settings) == "table" and opts.Settings or {}
	local loadedAt = tonumber(opts.LoadedAt) or self.LoadedAt
	local capList, capMissing = Core.ScanCapabilities(self.Capabilities, opts.Caps)
	local localPlayer = opts.LocalPlayer or game:GetService("Players").LocalPlayer
	local webhookCooldown = math.max(5, tonumber(opts.WebhookCooldown) or 15)

	self._BoundErrorLog = errorLog
	self._BoundSigMap = {}
	for _, entry in errorLog do
		if type(entry) == "table" and entry.signature then
			self._BoundSigMap[entry.signature] = entry
		end
	end
	if errorLog ~= self.ErrorLog then
		for _, entry in self.ErrorLog do
			if type(entry) == "table" and not (entry.signature and self._BoundSigMap[entry.signature]) then
				Core.PushDiagnostic(
					errorLog,
					self._BoundSigMap,
					entry.stage or "[E] Console",
					entry.feature or "",
					entry.baseText or entry.text or "",
					entry.traceback,
					entry.time or os.date("!%H:%M:%S"),
					entry.count
				)
			end
		end
	end

	if not (lib and tab) then
		return
	end

	function Fn.Notify(title, content, kind)
		if type(opts.Notify) == "function" then
			pcall(opts.Notify, title, content, kind or "info", { Key = "dex_bugreport" })
			return
		end
		if type(lib.Notify) == "function" then
			pcall(function()
				lib:Notify({
					Title = title,
					Content = content,
					Type = kind or "info",
					Key = "dex_bugreport",
					Duration = 4,
				})
			end)
		end
	end

	local state = {
		category = self.Categories[1] or "UI / Layout",
		severity = "Minor",
		log = true,
		features = true,
		webhookUrl = tostring(opts.WebhookUrl or self.WebhookUrl or ""),
	}

	function Fn.ReadGameLog()
		local SubFn = {}
		local ok, history = pcall(function()
			return game:GetService("LogService"):GetLogHistory()
		end)
		if not ok or type(history) ~= "table" then
			return "Game log is unavailable in this environment"
		end
		local lines, last, count = {}, nil, 0
		function SubFn.flush()
			if last then
				table.insert(lines, count > 1 and (last .. " (x" .. count .. ")") or last)
			end
		end
		for _, entry in history do
			local message = tostring(entry.message)
			local skip = false
			for _, phrase in SkipLogPhrases do
				if string.find(message, phrase, 1, true) then
					skip = true
					break
				end
			end
			if not skip then
				local prefix = entry.messageType == Enum.MessageType.MessageError and "[E] "
					or (entry.messageType == Enum.MessageType.MessageWarning and "[W] " or "")
				message = prefix .. message
				if message == last then
					count += 1
				else
					SubFn.flush()
					last, count = message, 1
				end
			end
		end
		SubFn.flush()
		local text = table.concat(lines, "\n", math.max(1, #lines - 299))
		if #text > 60000 then
			text = string.sub(text, -60000)
		end
		return text
	end

	function Fn.DeviceKind()
		local uis = game:GetService("UserInputService")
		return (uis.TouchEnabled and not uis.KeyboardEnabled) and "Mobile" or "PC"
	end

	function Fn.ActiveFeatureList()
		local out, seen = {}, {}
		if type(lib.Flags) == "table" then
			for flag, api in lib.Flags do
				if type(api) == "table" and type(api.Get) == "function" then
					local ok, v = pcall(api.Get, api)
					if ok and v == true then
						local key = tostring(flag)
						if not seen[key] then
							seen[key] = true
							table.insert(out, key)
						end
					end
				end
			end
		end
		for k, v in settings do
			if v == true and type(k) == "string" and not seen[k] and #out < 80 then
				seen[k] = true
				table.insert(out, k)
			end
		end
		table.sort(out)
		return out
	end

	function Fn.ReadPingMs()
		local ping
		pcall(function()
			ping = game:GetService("Stats").PerformanceStats.Ping:GetValue()
		end)
		return math.floor((ping or (localPlayer and localPlayer:GetNetworkPing() * 1000) or 0) + 0.5)
	end

	function Fn.ReadExtraLine()
		if type(opts.ExtraLine) == "function" then
			local ok, val = pcall(opts.ExtraLine)
			if ok and val ~= nil then
				return tostring(val)
			end
		elseif type(opts.ExtraLine) == "string" then
			return opts.ExtraLine
		end
		return nil
	end

	function Fn.BuildReport(withLog)
		local features = state.features and Fn.ActiveFeatureList() or {}
		local errors = {}
		for _, entry in errorLog do
			if type(entry) == "table" then
				local line = tostring(entry.time or "") .. " " .. tostring(entry.text or "")
				if entry.traceback and entry.traceback ~= "" then
					line = line .. "\n  Trace: " .. tostring(entry.traceback)
				end
				table.insert(errors, line)
			else
				table.insert(errors, tostring(entry))
			end
		end
		local appName = tostring(opts.AppName or self.AppName or "Dex UI")
		local ver = tostring(type(lib) == "table" and lib.Version or "1.0.0")
		local themeName = tostring(type(lib) == "table" and (lib.ThemeName or "Dark") or "Dark")
		local parts = {
			"[" .. appName .. " Bug Report] " .. os.date("!%Y-%m-%d %H:%M") .. " UTC",
			"Library: Dex UI v" .. ver .. " | Theme: " .. themeName,
			"Category: " .. state.category .. " | Severity: " .. state.severity,
			"Executor: " .. executorName .. " | " .. Fn.DeviceKind() .. " | Ping: " .. tostring(Fn.ReadPingMs()) .. " ms",
			"Place: " .. tostring(game.PlaceId) .. " | Job: " .. tostring(game.JobId),
			"Uptime: " .. tostring(math.floor(tick() - loadedAt)) .. "s",
			"Missing functions: " .. (#capMissing > 0 and table.concat(capMissing, ", ") or "none"),
			"Recorded errors: " .. (#errors > 0 and ("\n" .. table.concat(errors, "\n")) or "-"),
		}
		local extraLine = Fn.ReadExtraLine()
		if extraLine then
			table.insert(parts, 4, extraLine)
		end
		if state.features then
			table.insert(parts, "Enabled options: " .. (#features > 0 and table.concat(features, ", ") or "-"))
		end
		if #logLines > 0 then
			table.insert(parts, "Session log:\n" .. table.concat(logLines, "\n", math.max(1, #logLines - 29)))
		end
		if withLog then
			table.insert(parts, "Game log ([E] error, [W] warning):\n" .. Fn.ReadGameLog())
		end
		return table.concat(parts, "\n")
	end

	function Fn.BuildMarkdownReport(withLog)
		local features = state.features and Fn.ActiveFeatureList() or {}
		local appName = tostring(opts.AppName or self.AppName or "Dex UI")
		local ver = tostring(type(lib) == "table" and lib.Version or "1.0.0")
		local themeName = tostring(type(lib) == "table" and (lib.ThemeName or "Dark") or "Dark")
		local extraLine = Fn.ReadExtraLine()
		local out = {
			"# " .. appName .. " Diagnostic Report",
			"",
			"- **Timestamp (UTC):** `" .. os.date("!%Y-%m-%d %H:%M:%S") .. "`",
			"- **Library:** Dex UI v" .. ver .. " | **Theme:** `" .. themeName .. "`",
			"- **Category:** `" .. state.category .. "` | **Severity:** `" .. state.severity .. "`",
			"- **Executor / Device:** `" .. executorName .. "` (" .. Fn.DeviceKind() .. ")",
			"- **PlaceId / JobId:** `" .. tostring(game.PlaceId) .. "` / `" .. tostring(game.JobId) .. "`",
			"- **Uptime / Ping:** `" .. tostring(math.floor(tick() - loadedAt)) .. "s` | `" .. tostring(Fn.ReadPingMs()) .. " ms`",
			"- **Missing Capabilities:** `" .. (#capMissing > 0 and table.concat(capMissing, ", ") or "none") .. "`",
		}
		if extraLine then
			table.insert(out, "")
			table.insert(out, "## Live State")
			table.insert(out, "```text")
			table.insert(out, extraLine)
			table.insert(out, "```")
		end
		table.insert(out, "")
		table.insert(out, "## Captured Diagnostics (" .. tostring(#errorLog) .. ")")
		if #errorLog == 0 then
			table.insert(out, "- None recorded")
		else
			for i = #errorLog, 1, -1 do
				local entry = errorLog[i]
				if type(entry) == "table" then
					local hits = tonumber(entry.count) or 1
					table.insert(
						out,
						string.format(
							"- `[%s]` (`%dx`) **%s**: `%s`",
							tostring(entry.time or "--:--:--"),
							hits,
							tostring(entry.stage or "[E] Console"),
							tostring(entry.text or "")
						)
					)
					if entry.traceback and entry.traceback ~= "" then
						table.insert(out, "  ```text\n  " .. tostring(entry.traceback):gsub("\n", "\n  ") .. "\n  ```")
					end
				else
					table.insert(out, "- `" .. tostring(entry) .. "`")
				end
			end
		end
		if state.features then
			table.insert(out, "")
			table.insert(out, "## Enabled Features (" .. tostring(#features) .. ")")
			table.insert(out, #features > 0 and ("`" .. table.concat(features, "`, `") .. "`") or "- None")
		end
		if #logLines > 0 then
			table.insert(out, "")
			table.insert(out, "## Session Log")
			table.insert(out, "```text")
			table.insert(out, table.concat(logLines, "\n", math.max(1, #logLines - 39)))
			table.insert(out, "```")
		end
		if withLog then
			table.insert(out, "")
			table.insert(out, "## Game Console Log ([E] / [W])")
			table.insert(out, "```text")
			table.insert(out, Fn.ReadGameLog())
			table.insert(out, "```")
		end
		return table.concat(out, "\n")
	end

	function Fn.SaveReportToFile(text, fileName)
		local targetFile = tostring(fileName or "BugReport.txt")
		return pcall(function()
			if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder(folder) then
				makefolder(folder)
			end
			writefile(folder .. "/" .. targetFile, text)
		end)
	end

	function Fn.CopyText(text, label, fileName)
		if Core.CopyToClipboard(text) then
			Fn.Notify("Bug Report", label .. " copied to clipboard.", "success")
			return true
		end
		local targetFile = tostring(fileName or "BugReport.txt")
		if Fn.SaveReportToFile(text, targetFile) then
			Fn.Notify("Bug Report", "Clipboard unavailable; saved to " .. folder .. "/" .. targetFile .. ".", "warning")
			return true
		end
		print(text)
		Fn.Notify("Bug Report", "Report printed to the F9 Developer Console.", "warning")
		return false
	end

	function Fn.CopyReport(withLog, label)
		return Fn.CopyText(Fn.BuildReport(withLog), label, "BugReport.txt")
	end

	function Fn.SendDiscordWebhook()
		local url = tostring(state.webhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if url == "" or not string.match(url, "^https?://") then
			Fn.Notify("Bug Report", "Enter a valid Discord Webhook URL first (or use Copy Full Diagnostic Report).", "warning")
			return
		end
		local now = tick()
		local elapsed = now - (self._LastWebhookAt or 0)
		if elapsed < webhookCooldown then
			Fn.Notify("Bug Report", string.format("Webhook cooldown active (wait %ds).", math.ceil(webhookCooldown - elapsed)), "warning")
			return
		end
		local reqFn = Core.ResolveRequestFn()
		if not reqFn then
			Fn.Notify("Bug Report", "HTTP request unavailable in this executor; report copied instead.", "warning")
			Fn.CopyText(Fn.BuildMarkdownReport(state.log), "Full diagnostic report", "DiagnosticReport.md")
			return
		end
		self._LastWebhookAt = now
		local appName = tostring(opts.AppName or self.AppName or "Dex UI")
		local extraLine = Fn.ReadExtraLine() or "N/A"
		local features = state.features and Fn.ActiveFeatureList() or {}
		local errPreview = {}
		for i = #errorLog, math.max(1, #errorLog - 9), -1 do
			local entry = errorLog[i]
			table.insert(errPreview, type(entry) == "table" and tostring(entry.text or "") or tostring(entry))
		end
		local httpService = game:GetService("HttpService")
		local payloadTable = {
			username = appName .. " Diagnostics",
			embeds = {
				{
					title = appName .. " • " .. state.category .. " (" .. state.severity .. ")",
					color = state.severity == "Crash / Freeze" and 15158332 or (state.severity == "Major" and 15105570 or 5793266),
					fields = {
						{
							name = "Environment",
							value = string.sub(
								string.format("Executor: %s (%s)\nPlace: %s | Ping: %d ms | Uptime: %ds", executorName, Fn.DeviceKind(), tostring(game.PlaceId), Fn.ReadPingMs(), math.floor(tick() - loadedAt)),
								1,
								1000
							),
							inline = false,
						},
						{
							name = "Live State",
							value = string.sub("```text\n" .. extraLine .. "\n```", 1, 1000),
							inline = false,
						},
						{
							name = "Top Captured Diagnostics (" .. tostring(#errorLog) .. ")",
							value = string.sub(#errPreview > 0 and ("```text\n" .. table.concat(errPreview, "\n") .. "\n```") or "None", 1, 1000),
							inline = false,
						},
						{
							name = "Enabled Features (" .. tostring(#features) .. ")",
							value = string.sub(#features > 0 and table.concat(features, ", ") or "None", 1, 1000),
							inline = false,
						},
					},
					footer = { text = "Job: " .. tostring(game.JobId) },
				},
			},
		}
		local okEnc, body = pcall(httpService.JSONEncode, httpService, payloadTable)
		if not okEnc or type(body) ~= "string" then
			Fn.Notify("Bug Report", "Failed to encode Discord payload.", "error")
			return
		end
		task.spawn(function()
			local okReq, res = pcall(reqFn, {
				Url = url,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = body,
			})
			local code = type(res) == "table" and (tonumber(res.StatusCode) or tonumber(res.Status)) or nil
			if okReq and (code == nil or (code >= 200 and code < 300)) then
				Fn.Notify("Bug Report", "Diagnostic report sent to Discord webhook.", "success")
			else
				Fn.Notify("Bug Report", "Webhook request failed (" .. tostring(code or res or "error") .. ").", "warning")
			end
		end)
	end

	tab:AddSection({ Text = "Bug Report", Icon = "bug" })

	local infoParagraph = tab:AddParagraph({
		Title = "Report Diagnostics",
		Text = "Collecting diagnostics...",
	})

	function Fn.RefreshInfo()
		local extra = Fn.ReadExtraLine()
		local extraStr = extra and ("\n" .. extra) or ""
		infoParagraph:Set(
			"Executor: "
				.. executorName
				.. " | Device: "
				.. Fn.DeviceKind()
				.. "\nPing: "
				.. tostring(Fn.ReadPingMs())
				.. " ms | Missing Functions: "
				.. tostring(#capMissing)
				.. " | Captured Diagnostics: "
				.. tostring(#errorLog)
				.. extraStr
		)
	end
	pcall(Fn.RefreshInfo)

	task.spawn(function()
		while task.wait(3) do
			if not infoParagraph.Instance.Parent or lib.Unloaded then
				break
			end
			local win = tab and tab._window
			if (not win or win._state == "open") and infoParagraph.Instance.Visible then
				local isVis = true
				local p = infoParagraph.Instance.Parent
				while p and p ~= lib._Root do
					if p:IsA("GuiObject") and not p.Visible then
						isVis = false
						break
					end
					p = p.Parent
				end
				if isVis then
					pcall(Fn.RefreshInfo)
				end
			end
		end
	end)

	tab:AddDropdown({
		Flag = "BugReportCategory",
		Text = "Category",
		Description = "Module or system where the issue happened",
		Icon = "tag",
		Options = self.Categories,
		Default = state.category,
		Callback = function(value)
			state.category = tostring(value)
		end,
	})

	tab:AddDropdown({
		Flag = "BugReportSeverity",
		Text = "Severity",
		Description = "Minor glitch, broken feature, or crash/freeze",
		Icon = "alert-circle",
		Options = self.Severities,
		Default = state.severity,
		Callback = function(value)
			state.severity = tostring(value)
		end,
	})

	tab:AddToggle({
		Flag = "BugReportLog",
		Text = "Attach Game Log",
		Description = "Includes cleaned Developer Console warnings and errors",
		Icon = "file-text",
		Default = true,
		Callback = function(enabled)
			state.log = enabled == true
		end,
	})

	tab:AddToggle({
		Flag = "BugReportFeatures",
		Text = "Attach Enabled Flags",
		Description = "Lists toggles currently turned on in the interface",
		Icon = "list-checks",
		Default = true,
		Callback = function(enabled)
			state.features = enabled == true
		end,
	})

	tab:AddTextbox({
		Flag = "BugReportWebhookUrl",
		Text = "Discord Webhook URL",
		Description = "Optional webhook endpoint for direct report submission",
		Icon = "webhook",
		Placeholder = "https://discord.com/api/webhooks/...",
		Default = state.webhookUrl,
		Callback = function(value)
			state.webhookUrl = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
			self.WebhookUrl = state.webhookUrl
		end,
	})

	tab:AddButton({
		Text = "Copy Full Diagnostic Report",
		Description = "Copies structured Markdown telemetry, [E]/[W]/Task errors, and logs",
		Icon = "clipboard-check",
		Callback = function()
			Fn.CopyText(Fn.BuildMarkdownReport(state.log), "Full diagnostic report", "DiagnosticReport.md")
		end,
	})

	tab:AddButton({
		Text = "Send Report to Discord",
		Description = "Submits a diagnostic summary embed to the Discord webhook",
		Icon = "send",
		Callback = function()
			Fn.SendDiscordWebhook()
		end,
	})

	tab:AddButton({
		Text = "Copy Bug Report",
		Description = "Copies plain-text diagnostics and logs to clipboard",
		Icon = "clipboard",
		Callback = function()
			Fn.CopyReport(state.log, "Bug report")
		end,
	})

	tab:AddButton({
		Text = "Save Report to File",
		Description = "Writes " .. folder .. "/DiagnosticReport.md into your workspace",
		Icon = "save",
		Callback = function()
			if Fn.SaveReportToFile(Fn.BuildMarkdownReport(state.log), "DiagnosticReport.md") then
				Fn.Notify("Bug Report", "Saved to " .. folder .. "/DiagnosticReport.md.", "success")
			else
				Fn.Notify("Bug Report", "Your executor cannot write files.", "warning")
			end
		end,
	})

	tab:AddButton({
		Text = "Copy Game Log Only",
		Description = "Copies filtered console entries without config state",
		Icon = "terminal",
		Callback = function()
			if Core.CopyToClipboard(Fn.ReadGameLog()) then
				Fn.Notify("Bug Report", "Game log copied to clipboard.", "success")
			else
				Fn.Notify("Bug Report", "Clipboard unsupported; use Save Report to File.", "warning")
			end
		end,
	})

	tab:AddButton({
		Text = "Open Developer Console",
		Description = "Opens the built-in F9 console overlay",
		Icon = "square-terminal",
		Callback = function()
			pcall(function()
				game:GetService("StarterGui"):SetCore("DevConsoleVisible", true)
			end)
		end,
	})

	tab:AddSection({ Text = "Error History", Icon = "triangle-alert", Collapsed = true })

	local errTable = tab:AddTable({
		Title = "Recent Diagnostics",
		Description = "Deduplicated [E], [W], and stage-tagged task errors sorted newest first",
		Height = 170,
		Columns = {
			{ Key = "stage", Title = "Stage", Weight = 0.85 },
			{ Key = "time", Title = "Time", Weight = 0.65 },
			{ Key = "hits", Title = "Hits", Weight = 0.45 },
			{ Key = "text", Title = "Error", Weight = 2.6 },
		},
	})

	function Fn.RefreshErrors()
		local rows = {}
		for i = #errorLog, 1, -1 do
			local entry = errorLog[i]
			if type(entry) == "table" then
				table.insert(rows, {
					stage = tostring(entry.stage or "[E] Console"),
					time = tostring(entry.time or ""),
					hits = tostring(entry.count or 1) .. "x",
					text = tostring(entry.text or ""),
				})
			else
				table.insert(rows, {
					stage = "[E] Console",
					time = "",
					hits = "1x",
					text = tostring(entry),
				})
			end
		end
		errTable:SetRows(rows)
	end
	Fn.RefreshErrors()

	tab:AddButton({
		Text = "Refresh Error List",
		Description = "Reloads captured error entries above",
		Icon = "refresh-cw",
		Callback = Fn.RefreshErrors,
	})

	tab:AddButton({
		Text = "Clear Error List",
		Description = "Empties captured session errors",
		Icon = "eraser",
		Callback = function()
			table.clear(errorLog)
			table.clear(self.ErrorLog)
			table.clear(self._SigMap)
			table.clear(self._BoundSigMap)
			Fn.RefreshErrors()
			pcall(Fn.RefreshInfo)
		end,
	})

	tab:AddSection({ Text = "Executor Check", Icon = "cpu", Collapsed = true })

	local capTable = tab:AddTable({
		Title = "Executor Capabilities",
		Description = "Environment functions checked at startup",
		Height = 200,
		Columns = {
			{ Key = "name", Title = "Function", Weight = 2 },
			{ Key = "state", Title = "State", Weight = 1 },
		},
	})

	local missingMap, capRows = {}, {}
	for _, fnName in capMissing do
		missingMap[fnName] = true
	end
	for _, fnName in capList do
		table.insert(capRows, {
			name = fnName,
			state = missingMap[fnName] and "Missing" or "OK",
		})
	end
	capTable:SetRows(capRows)
end

function BugReportManager.Build(E)
	E = type(E) == "table" and E or {}
	local lib = E.Library or BugReportManager.Library or DexUI
	local tab = E.Tab
	if not (lib and tab) then
		return
	end
	BugReportManager:SetLibrary(lib)
	if E.HookConsole ~= false then
		BugReportManager:AttachConsoleHook(E)
	end
	if type(lib.OnUnload) == "table" and type(lib.OnUnload.Connect) == "function" then
		lib.OnUnload.Connect(function()
			if BugReportManager._ConsoleConn then
				pcall(function()
					BugReportManager._ConsoleConn:Disconnect()
				end)
				BugReportManager._ConsoleConn = nil
			end
		end)
	end
	BugReportManager:BuildBugReportSection(tab, {
		Library = lib,
		Folder = E.FolderName or E.Folder or BugReportManager.Folder,
		AppName = E.AppName or BugReportManager.AppName,
		ExecutorName = E.ExecutorName,
		LoadedAt = E.LoadedAt,
		Settings = E.Settings,
		LogLines = E.LogLines,
		ErrorLog = E.ErrorLog,
		Caps = E.Caps,
		LocalPlayer = E.LocalPlayer,
		Notify = E.Notify,
		ExtraLine = E.ExtraLine,
		WebhookUrl = E.WebhookUrl,
		WebhookCooldown = E.WebhookCooldown,
	})
end

return BugReportManager
