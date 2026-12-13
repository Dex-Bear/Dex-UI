local Core = {}
local BugReportManager = {}

BugReportManager.Folder = "DexUI"
BugReportManager.AppName = "Dex UI"
BugReportManager.Library = nil
BugReportManager.ErrorLog = {}
BugReportManager.LogLines = {}
BugReportManager.LoadedAt = tick()
BugReportManager._ConsoleConn = nil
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

function BugReportManager:AttachConsoleHook()
	if self._ConsoleConn then
		return self._ConsoleConn
	end
	local logService = game:GetService("LogService")
	self._ConsoleConn = logService.MessageOut:Connect(function(msg, msgType)
		if msgType ~= Enum.MessageType.MessageError then
			return
		end
		local text = tostring(msg or "")
		for _, phrase in ipairs(SkipLogPhrases) do
			if string.find(text, phrase, 1, true) then
				return
			end
		end
		self:AddError(text)
	end)
	return self._ConsoleConn
end

function BugReportManager:SetCategories(list)
	if type(list) == "table" and #list > 0 then
		self.Categories = list
	end
	return self
end

function BugReportManager:AddError(msg)
	table.insert(self.ErrorLog, {
		time = os.date("!%H:%M:%S"),
		text = tostring(msg),
	})
	if #self.ErrorLog > 100 then
		table.remove(self.ErrorLog, 1)
	end
end

function BugReportManager:Log(msg)
	table.insert(self.LogLines, tostring(msg))
	if #self.LogLines > 200 then
		table.remove(self.LogLines, 1)
	end
end

function Core.DetectExecutorName()
	local fn = getgenv and getgenv().identifyexecutor or identifyexecutor or getexecutorname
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
	local env = getgenv and getgenv() or _G
	local missing = {}
	for _, fnName in ipairs(list) do
		local val = rawget(env, fnName)
		if type(val) ~= "function" then
			if fnName == "request" and (type(rawget(env, "http_request")) == "function" or (syn and type(syn.request) == "function")) then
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
		for _, entry in ipairs(history) do
			local message = tostring(entry.message)
			local skip = false
			for _, phrase in ipairs(SkipLogPhrases) do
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
		local out = {}
		if type(lib.Flags) == "table" then
			for flag, api in pairs(lib.Flags) do
				if type(api) == "table" and type(api.Get) == "function" then
					local ok, v = pcall(api.Get)
					if ok and v == true then
						table.insert(out, tostring(flag))
					end
				end
			end
		end
		for k, v in pairs(settings) do
			if v == true and type(k) == "string" and #out < 60 then
				table.insert(out, k)
			end
		end
		table.sort(out)
		return out
	end

	function Fn.BuildReport(withLog)
		local features = state.features and Fn.ActiveFeatureList() or {}
		local errors = {}
		for _, entry in ipairs(errorLog) do
			table.insert(errors, tostring(entry.time or "") .. " " .. tostring(entry.text or entry))
		end
		local appName = tostring(opts.AppName or self.AppName or "Dex UI")
		local ver = tostring(type(lib) == "table" and lib.Version or "1.0.0")
		local themeName = tostring(type(lib) == "table" and (lib.ThemeName or "Dark") or "Dark")
		local parts = {
			"[" .. appName .. " Bug Report] " .. os.date("!%Y-%m-%d %H:%M") .. " UTC",
			"Library: Dex UI v" .. ver .. " | Theme: " .. themeName,
			"Category: " .. state.category .. " | Severity: " .. state.severity,
			"Executor: " .. executorName .. " | " .. Fn.DeviceKind(),
			"Place: " .. tostring(game.PlaceId) .. " | Job: " .. tostring(game.JobId),
			"Uptime: " .. tostring(math.floor(tick() - loadedAt)) .. "s",
			"Missing functions: " .. (#capMissing > 0 and table.concat(capMissing, ", ") or "none"),
			"Recorded errors: " .. (#errors > 0 and ("\n" .. table.concat(errors, "\n")) or "-"),
		}
		if opts.ExtraLine then
			table.insert(parts, 4, tostring(opts.ExtraLine()))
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

	function Fn.SaveReportToFile(text)
		return pcall(function()
			if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder(folder) then
				makefolder(folder)
			end
			writefile(folder .. "/BugReport.txt", text)
		end)
	end

	function Fn.CopyReport(withLog, label)
		local text = Fn.BuildReport(withLog)
		local copyFn = getgenv and getgenv().setclipboard or setclipboard
		if type(copyFn) == "function" and pcall(copyFn, text) then
			Fn.Notify("Bug Report", label .. " copied to clipboard.", "success")
			return
		end
		if Fn.SaveReportToFile(text) then
			Fn.Notify("Bug Report", "Clipboard unavailable; saved to " .. folder .. "/BugReport.txt.", "warning")
			return
		end
		print(text)
		Fn.Notify("Bug Report", "Report printed to the F9 Developer Console.", "warning")
	end

	function Fn.ReadPingMs()
		local ping
		pcall(function()
			ping = game:GetService("Stats").PerformanceStats.Ping:GetValue()
		end)
		return math.floor((ping or (localPlayer and localPlayer:GetNetworkPing() * 1000) or 0) + 0.5)
	end

	tab:AddSection({ Text = "Bug Report", Icon = "bug" })

	local infoParagraph = tab:AddParagraph({
		Title = "Report Diagnostics",
		Text = "Collecting diagnostics...",
	})

	function Fn.RefreshInfo()
		local extra = opts.ExtraLine and ("\n" .. tostring(opts.ExtraLine())) or ""
		infoParagraph:Set(
			"Executor: "
				.. executorName
				.. " | Device: "
				.. Fn.DeviceKind()
				.. "\nPing: "
				.. tostring(Fn.ReadPingMs())
				.. " ms | Missing Functions: "
				.. tostring(#capMissing)
				.. " | Recorded Errors: "
				.. tostring(#errorLog)
				.. extra
		)
	end
	pcall(Fn.RefreshInfo)

	task.spawn(function()
		while task.wait(3) do
			if not infoParagraph.Instance.Parent or lib.Unloaded then
				break
			end
			pcall(Fn.RefreshInfo)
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

	tab:AddButton({
		Text = "Copy Bug Report",
		Description = "Copies formatted diagnostics and logs to clipboard",
		Icon = "clipboard",
		Callback = function()
			Fn.CopyReport(state.log, "Bug report")
		end,
	})

	tab:AddButton({
		Text = "Save Report to File",
		Description = "Writes " .. folder .. "/BugReport.txt into your workspace",
		Icon = "save",
		Callback = function()
			if Fn.SaveReportToFile(Fn.BuildReport(state.log)) then
				Fn.Notify("Bug Report", "Saved to " .. folder .. "/BugReport.txt.", "success")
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
			local copyFn = getgenv and getgenv().setclipboard or setclipboard
			if type(copyFn) == "function" and pcall(copyFn, Fn.ReadGameLog()) then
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
		Title = "Recent Errors",
		Description = "Captured script errors sorted newest first",
		Height = 160,
		Columns = {
			{ Key = "time", Title = "Time", Weight = 0.7 },
			{ Key = "text", Title = "Error", Weight = 3 },
		},
	})

	function Fn.RefreshErrors()
		local rows = {}
		for i = #errorLog, 1, -1 do
			local entry = errorLog[i]
			table.insert(rows, {
				time = type(entry) == "table" and tostring(entry.time or "") or "",
				text = type(entry) == "table" and tostring(entry.text or "") or tostring(entry),
			})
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
			Fn.RefreshErrors()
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
	for _, fnName in ipairs(capMissing) do
		missingMap[fnName] = true
	end
	for _, fnName in ipairs(capList) do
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
		BugReportManager:AttachConsoleHook()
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
	})
end

return BugReportManager
