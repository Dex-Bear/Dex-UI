local FetchUrl
FetchUrl = function(Url)
	local Ok, Body = pcall(function()
		return game:HttpGetAsync(Url)
	end)
	if Ok and type(Body) == "string" and #Body > 0 then
		return Body
	end
	Ok, Body = pcall(function()
		return game:HttpGet(Url)
	end)
	if Ok and type(Body) == "string" and #Body > 0 then
		return Body
	end
	local Env = type(getgenv) == "function" and getgenv() or _G
	local ReqFn = (type(Env) == "table" and (rawget(Env, "request") or rawget(Env, "http_request") or rawget(Env, "httprequest")))
		or (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (type(httprequest) == "function" and httprequest)
		or (type(http) == "table" and type(http.request) == "function" and http.request)
	if type(ReqFn) == "function" then
		local OkReq, Res = pcall(ReqFn, { Url = Url, Method = "GET" })
		if OkReq and type(Res) == "table" and type(Res.Body) == "string" then
			return Res.Body
		elseif OkReq and type(Res) == "string" then
			return Res
		end
	end
	error("DexUI FetchUrl failed: " .. tostring(Url))
end

local LoadRemoteModule
LoadRemoteModule = function(Url)
	local Loader = (type(loadstring) == "function" and loadstring) or (type(load) == "function" and load)
	local Chunk, Err = Loader(FetchUrl(Url))
	if type(Chunk) ~= "function" then
		error(tostring(Err))
	end
	return Chunk()
end

local Library = LoadRemoteModule("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/DexUI_Library.lua")
local BugReportManager = LoadRemoteModule("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/Addons/DexUI_BugReport.lua")
local InterfaceManager = LoadRemoteModule("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/Addons/DexUI_Interface.lua")

local Window = Library:CreateWindow{
	Title = "Dex UI",
	SubTitle = `Version {Library.Version}`,
	TabWidth = 152,
	Size = UDim2.fromOffset(640, 470),
	Resize = true,
	MinSize = Vector2.new(470, 360),
	Acrylic = false,
	Theme = "Dark",
	MinimizeKey = Enum.KeyCode.LeftControl
}

local FloatingButton = Window:AddFloatingButton{
	Name = "DexUIFloatingLauncher",
	Icon = "Lucide:layers",
	Size = 40,
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 15, 0.22, 0),
	Locked = true
}

Window:AddDefaultCreditsPanel{
	Title = "Credits",
	Credits = {
		{
			Name = "Dex UI",
			Role = "Core Library",
			Text = "Standalone Fluent-inspired Luau UI framework",
			Image = "Lucide:sparkles"
		},
		{
			Name = "Vector Icon Packs",
			Role = "Assets",
			Text = "Supports Lucide, Phosphor, Material, SF, and custom tables",
			Image = "Lucide:shapes"
		}
	}
}

local Tabs = {
	Overview = Window:CreateTab{
		Title = "Overview",
		Icon = "home"
	},
	Main = Window:CreateTab{
		Title = "Main",
		Icon = "phosphor-users-bold"
	},
	Components = Window:CreateTab{
		Title = "Components",
		Icon = "layout-grid"
	},
	BugReport = Window:CreateTab{
		Title = "Bug Report",
		Icon = "bug"
	},
	Settings = Window:CreateTab{
		Title = "Settings",
		Icon = "settings"
	}
}

local Options = Library.Options

Library:Notify{
	Title = "Notification",
	Content = "This is a notification",
	SubContent = "SubContent",
	Duration = 5
}

do
	Tabs.Overview:AddSection{ Text = "Experience & Library", Icon = "sparkles" }

	Tabs.Overview:AddGameCard{
		PlaceId = game.PlaceId,
		Badge = "Live"
	}

	local OverviewGrid = Tabs.Overview:AddInfoGrid{
		Title = "Library Overview",
		Description = "Real-time runtime metrics, active theme, and UI capabilities",
		Columns = 2,
		Items = {
			{ Label = "Version", Value = "v" .. tostring(Library.Version), Icon = "Lucide:package" },
			{ Label = "Theme", Value = tostring(Library.ThemeName or "Dark"), Icon = "Lucide:palette" },
			{ Label = "Icon Packs", Value = "Lucide + Phosphor", Icon = "Lucide:shapes" },
			{ Label = "Scrollbars", Value = "Hidden", Icon = "Lucide:move-vertical" },
			{ Label = "Live Ticks", Value = "0", Icon = "Lucide:cpu" },
			{ Label = "State", Value = "Ready", Icon = "Lucide:shield-check" }
		}
	}

	Tabs.Overview:AddSystemInfoGrid{
		Title = "System Telemetry",
		Description = "Real-time FPS, network ping, executor, and server clock",
		Columns = 2
	}

	Tabs.Overview:AddSection{ Text = "Session Monitor", Icon = "activity" }

	local LiveStatus = Tabs.Overview:AddStatus{
		Title = "Runtime Status",
		Text = "Idle â€” ready for input",
		Icon = "radio"
	}

	local LiveProgress = Tabs.Overview:AddProgress{
		Text = "Cycle Progress",
		Description = "Live simulated task completion bar",
		Icon = "loader",
		Value = 68,
		Max = 100
	}

	local TickCounter = 0
	local Pulsing = false
	Tabs.Overview:AddToggle("OverviewLiveFeed", {
		Title = "Simulate Live Telemetry",
		Description = "Periodically updates live counter, status text, and progress bar",
		Icon = "refresh-cw",
		Default = false,
		Callback = function(Enabled)
			Pulsing = Enabled == true
			LiveStatus:Set(Pulsing and "Streaming live telemetry..." or "Idle â€” ready for input")
			OverviewGrid:SetValue("State", Pulsing and "Streaming" or "Ready")
			if Pulsing then
				task.spawn(function()
					local pct = 20
					while Pulsing and not Library.Unloaded and Window:IsOpen() do
						pct = (pct + 15) % 105
						TickCounter += 1
						OverviewGrid:SetValue("Live Ticks", tostring(TickCounter))
						LiveProgress:Set(pct)
						task.wait(0.75)
					end
				end)
			end
		end
	})

	local MiniOverview = Library:CreateDynamicIsland{
		Name = "DexUIMiniOverview",
		Title = "Script Status",
		Uptime = "Demo",
		AnchorGui = Window._gui,
		Visible = false,
		Expanded = false
	}

	local MiniStartAt = os.clock()
	local MiniOpen = false
	local MiniConn = nil
	local MiniFps = 60
	local RunSvc = game:GetService("RunService")
	local StatsSvc = game:GetService("Stats")
	local PlayersSvc = game:GetService("Players")
	local ExecRaw = (type(identifyexecutor) == "function" and select(2, pcall(identifyexecutor)))
		or (type(getexecutorname) == "function" and select(2, pcall(getexecutorname)))
		or "Executor"
	local ExecShort = string.match(tostring(ExecRaw), "^([^%s]+)") or "Executor"
	local UpdateMiniOverview
	UpdateMiniOverview = function()
		if not MiniOpen or Library.Unloaded then return end
		local OkPing, PingVal = pcall(function()
			return math.floor(StatsSvc.Network.ServerStatsItem["Data Ping"]:GetValue())
		end)
		local PingMs = OkPing and (tonumber(PingVal) or 0) or 0
		local Elapsed = math.max(0, math.floor(os.clock() - MiniStartAt))
		local UpTxt = string.format("%dh %dm %ds", math.floor(Elapsed / 3600), math.floor((Elapsed % 3600) / 60), Elapsed % 60)
		local PlrCount = #PlayersSvc:GetPlayers() .. " / " .. tostring(PlayersSvc.MaxPlayers)
		local St = Library.Status or {}
		local GoodCol = St.success or Color3.fromRGB(87, 211, 160)
		local WarnCol = St.warning or Color3.fromRGB(240, 194, 100)
		local BadCol = St.error or Color3.fromRGB(240, 120, 143)
		local FpsCol = MiniFps >= 50 and GoodCol or (MiniFps >= 30 and WarnCol or BadCol)
		local PingCol = PingMs < 100 and GoodCol or (PingMs < 200 and WarnCol or BadCol)
		local StatusKind = (MiniFps < 30 or PingMs >= 200) and "error" or ((MiniFps < 50 or PingMs >= 100) and "warning" or "success")
		MiniOverview:SetStatus(StatusKind)
		MiniOverview:SetSegments{
			{ Text = tostring(MiniFps) .. " FPS", Color = FpsCol },
			{ Text = tostring(PingMs) .. " ms", Color = PingCol },
			{ Text = ExecShort },
			{ Text = UpTxt, Dim = true }
		}
		MiniOverview:SetItems{
			{ Label = "FPS", Value = tostring(MiniFps) .. " FPS", Color = FpsCol },
			{ Label = "Ping", Value = tostring(PingMs) .. " ms", Color = PingCol },
			{ Label = "Executor", Value = ExecShort },
			{ Label = "Players", Value = PlrCount },
			{ Label = "Uptime", Value = UpTxt },
			{ Label = "Place Id", Value = tostring(game.PlaceId) }
		}
	end

	Tabs.Overview:AddToggle("ShowMiniOverview", {
		Title = "Show / Hide Mini Overview",
		Description = "Docked Script Status bar that follows the main window (click to expand)",
		Icon = "layout-dashboard",
		Default = false,
		Callback = function(Enabled)
			MiniOpen = Enabled == true
			if MiniConn then
				MiniConn:Disconnect()
				MiniConn = nil
			end
			if MiniOpen then
				UpdateMiniOverview()
				MiniOverview:SetVisible(true)
				local Frames = 0
				local Stamp = os.clock()
				MiniConn = RunSvc.Heartbeat:Connect(function()
					if not MiniOpen or Library.Unloaded then
						if MiniConn then
							MiniConn:Disconnect()
							MiniConn = nil
						end
						return
					end
					if Window._state == "closed" then
						Frames = 0
						Stamp = os.clock()
						return
					end
					Frames += 1
					local Dt = os.clock() - Stamp
					if Dt >= 1 then
						MiniFps = math.floor(Frames / Dt + 0.5)
						Frames = 0
						Stamp = os.clock()
						UpdateMiniOverview()
					end
				end)
			else
				MiniOverview:SetVisible(false)
			end
		end
	})

	Tabs.Overview:AddSection{ Text = "Changelog", Icon = "history", Collapsed = true }

	Tabs.Overview:AddChangelogEntry{
		Version = "Dex UI v1.0.0",
		Date = "Latest",
		Changes = {
			{ Type = "Added", Text = "Window-docked CreateDynamicIsland Script Status bar with SetSegments, SetItems, and staggered wave reveal" },
			{ Type = "Added", Text = "40px Floating Button with color-blending RingOverlay, AnchorPoint support, and Locked = true default" },
			{ Type = "Improved", Text = "Identity capability guard (Core.RestoreIdentity + SafeSignalFn) fixing fitRule/signal Plugin access errors" },
			{ Type = "Added", Text = "Standalone DexUI_Library, DexUI_Interface, and DexUI_BugReport addons with icon packs & lighting VFX" }
		}
	}
end

local Paragraph = Tabs.Main:CreateParagraph("Paragraph", {
	Title = "Paragraph",
	Content = "This is a paragraph.\nSecond line!"
})

print(Paragraph.Value)

Paragraph:SetValue("This paragraph text is changed!")

print(Paragraph.Value)

Tabs.Main:CreateParagraph("Aligned Paragraph", {
	Title = "Paragraph",
	Content = "This is a paragraph with a center alignment!",
	TitleAlignment = "Middle",
	ContentAlignment = Enum.TextXAlignment.Center
})

Tabs.Main:CreateButton{
	Title = "Button",
	Description = "Very important button",
	Callback = function()
		Window:Dialog{
			Title = "Title",
			Content = "This is a dialog",
			Buttons = {
				{
					Title = "Confirm",
					Callback = function()
						print("Confirmed the dialog.")
					end
				},
				{
					Title = "Cancel",
					Callback = function()
						print("Cancelled the dialog.")
					end
				}
			}
		}
	end
}

local Toggle = Tabs.Main:CreateToggle("MyToggle", { Title = "Toggle", Default = false })

Toggle:OnChanged(function()
	print("Toggle changed:", Options.MyToggle.Value)
end)

Options.MyToggle:SetValue(false)

local Slider = Tabs.Main:CreateSlider("Slider", {
	Title = "Slider",
	Description = "This is a slider",
	Default = 2,
	Min = 0,
	Max = 5,
	Rounding = 1,
	Callback = function(Value)
		print("Slider was changed:", Value)
	end
})

Slider:OnChanged(function(Value)
	print("Slider changed:", Value)
end)

Slider:SetValue(3)

local Dropdown = Tabs.Main:CreateDropdown("Dropdown", {
	Title = "Dropdown",
	Values = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen" },
	Multi = false,
	Default = 1
})

Dropdown:SetValue("four")

Dropdown:OnChanged(function(Value)
	print("Dropdown changed:", Value)
end)

local MultiDropdown = Tabs.Main:CreateDropdown("MultiDropdown", {
	Title = "Multi Dropdown",
	Description = "You can select multiple values.",
	Values = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen" },
	Multi = true,
	Default = { "seven", "twelve" }
})

MultiDropdown:SetValue{
	three = true,
	five = true,
	seven = false
}

MultiDropdown:SetValues{ "fifteen", "sixteen", "seventeen" }

MultiDropdown:OnChanged(function(Value)
	local Values = {}
	for ItemValue, State in next, Value do
		if State then
			Values[#Values + 1] = tostring(ItemValue)
		end
	end
	print("Multidropdown changed:", table.concat(Values, ", "))
end)

local MultiInstanceDropdown = Tabs.Main:CreateDropdown("MultiInstanceDropdown", {
	Title = "Instance Dropdown",
	Description = "You can select multiple values and any instance or enum value!",
	Values = { workspace, 5, Enum.JoinSource, Enum.MarketplaceBulkPurchasePromptStatus.Error },
	Multi = true,
	Default = { workspace }
})

MultiInstanceDropdown:OnChanged(function(Value)
	local Values = {}
	for ItemValue, State in next, Value do
		if State then
			Values[#Values + 1] = typeof(ItemValue)
		end
	end
	print("Multidropdown with instance selection changed:", table.concat(Values, ", "))
end)

local Colorpicker = Tabs.Main:CreateColorpicker("Colorpicker", {
	Title = "Colorpicker",
	Default = Color3.fromRGB(96, 205, 255)
})

Colorpicker:OnChanged(function()
	print("Colorpicker changed:", Colorpicker.Value)
end)

Colorpicker:SetValueRGB(Color3.fromRGB(0, 255, 140))

local TColorpicker = Tabs.Main:CreateColorpicker("TransparencyColorpicker", {
	Title = "Colorpicker",
	Description = "With adjustable alpha transparency slider.",
	Transparency = 0,
	Default = Color3.fromRGB(96, 205, 255)
})

TColorpicker:OnChanged(function()
	print(
		"TColorpicker changed:", TColorpicker.Value,
		"Transparency:", TColorpicker.Transparency
	)
end)

local Keybind = Tabs.Main:CreateKeybind("Keybind", {
	Title = "KeyBind",
	Mode = "Toggle",
	Default = "LeftControl",

	Callback = function(Value)
		print("Keybind clicked!", Value)
	end,

	ChangedCallback = function(New)
		print("Keybind changed!", New)
	end
})

Keybind:OnClick(function()
	print("Keybind clicked:", Keybind:GetState())
end)

Keybind:OnChanged(function()
	print("Keybind changed:", Keybind.Value)
end)

task.spawn(function()
	while true do
		task.wait(1)

		local state = Keybind:GetState()
		if state then
			print("Keybind state active")
		end

		if Library.Unloaded then
			break
		end
	end
end)

Keybind:SetValue("MB2", "Toggle")

local Input = Tabs.Main:CreateInput("Input", {
	Title = "Input",
	Default = "Default",
	Placeholder = "Placeholder",
	Numeric = false,
	Finished = false,
	Callback = function(Value)
		print("Input changed:", Value)
	end
})

Input:OnChanged(function()
	print("Input updated:", Input.Value)
end)

Tabs.Main:CreateButton{
	Title = "Really Really big Dropdown",
	Description = "Dynamically creates a 1,000-item searchable dropdown",
	Callback = function()
		local Values = {}

		for i = 1, 1000 do
			Values[i] = i
		end

		Tabs.Main:AddDropdown("BIGDropdown", {
			Title = "Big Dropdown",
			Values = Values,
			Multi = false,
			Default = 1
		})
	end
}

Tabs.Main:AddRating{
	Title = "Rate Dex UI",
	MaxStars = 5,
	Default = 5,
	Placeholder = "Share feedback about Dex UI...",
	Callback = function(Stars, Note)
		Library:Notify{
			Title = "Feedback",
			Content = string.format("Rated %d / 5 stars", Stars),
			SubContent = Note ~= "" and Note or "Thank you for trying Dex UI.",
			Type = "success",
			Duration = 4
		}
	end
}

Tabs.Main:AddSection{ Text = "Notification Demos", Icon = "bell", Collapsed = true }

Tabs.Main:CreateButton{
	Title = "Persistent Action Notification",
	Description = "Keeps toast pinned with Key deduplication and action buttons",
	Callback = function()
		Library:Notify{
			Key = "dex_action_demo",
			Title = "Update Available",
			Content = "New preset changes ready to apply.",
			SubContent = "Click an action button below or dismiss manually.",
			Type = "info",
			Duration = nil,
			Actions = {
				{
					Text = "Apply",
					Primary = true,
					Callback = function(Toast)
						Toast.Dismiss()
						Library:Notify{
							Title = "Applied",
							Content = "Preset updated.",
							Type = "success",
							Duration = 3
						}
					end
				},
				{
					Text = "Dismiss",
					Callback = function(Toast)
						Toast.Dismiss()
					end
				}
			}
		}
	end
}

Tabs.Main:CreateButton{
	Title = "Burst Queue Test (7 Toasts)",
	Description = "Verifies smooth eviction when firing more than MaxNotifications",
	Callback = function()
		local kinds = { "info", "success", "warning", "error", "info", "success", "info" }
		for i = 1, 7 do
			Library:Notify{
				Title = "Queued Toast #" .. tostring(i),
				Content = "Testing queue slot eviction #" .. tostring(i),
				Type = kinds[i],
				Duration = 4
			}
		end
	end
}

do
	local CardsSub = Tabs.Components:AddSubTab{ Name = "Cards", Icon = "credit-card" }
	local DataSub = Tabs.Components:AddSubTab{ Name = "Data Views", Icon = "table" }
	local LocksSub = Tabs.Components:AddSubTab{ Name = "Locks & Modals", Icon = "lock" }

	CardsSub:AddSection{ Text = "Cards & Loadouts", Icon = "layers" }

	CardsSub:AddCard{
		Title = "Dex UI Components",
		Description = "Modular glass cards, gradient banners, and vector icon tiles.",
		Icon = "Lucide:layers",
		ButtonText = "Open Settings",
		Callback = function()
			Window:SelectTab("Settings")
		end
	}

	CardsSub:AddGradientCard{
		Title = "Ice Accent Banner",
		Description = "Interactive gradient highlight card",
		ColorA = Color3.fromRGB(48, 128, 198),
		ColorB = Color3.fromRGB(22, 42, 74),
		Callback = function()
			Library:Notify{
				Title = "Gradient Card",
				Content = "Gradient card clicked.",
				Type = "info",
				Duration = 2.5
			}
		end
	}

	CardsSub:AddLoadoutGroup{
		Title = "Icon Showcase Slots",
		ButtonText = "Equip Preset",
		Icons = {
			"Lucide:layers",
			"Lucide:sparkles",
			"Lucide:palette",
			"Lucide:shield-check"
		},
		Callback = function()
			Library:Notify{
				Title = "Loadout",
				Content = "Applied showcase preset group.",
				Type = "success",
				Duration = 3
			}
		end
	}

	CardsSub:AddDivider()
	CardsSub:AddLineText("End of Cards")

	DataSub:AddSection{ Text = "Sortable Table", Icon = "table" }

	local SampleTable = DataSub:AddTable{
		Title = "Module Registry",
		Description = "Click column headers to sort ascending or descending",
		Height = 160,
		Columns = {
			{ Key = "Module", Title = "Module", Weight = 2 },
			{ Key = "Pack", Title = "Icon Source", Weight = 1.2 },
			{ Key = "Latency", Title = "Init", Weight = 1, Align = "Right" }
		},
		Rows = {
			{ Module = "Core Window", Pack = "Lucide", Latency = "2 ms" },
			{ Module = "VFX Compositor", Pack = "Built-in", Latency = "1 ms" },
			{ Module = "Config Manager", Pack = "Phosphor", Latency = "3 ms" },
			{ Module = "Diagnostics", Pack = "Lucide", Latency = "1 ms" }
		}
	}

	DataSub:AddButton{
		Title = "Append Table Row",
		Description = "Adds a new row dynamically to the table above",
		Icon = "plus",
		Callback = function()
			local rows = SampleTable:GetRows()
			table.insert(rows, {
				Module = "Custom Addon #" .. tostring(#rows + 1),
				Pack = "Material",
				Latency = tostring(math.random(1, 9)) .. " ms"
			})
			SampleTable:SetRows(rows)
		end
	}

	DataSub:AddSection{ Text = "Preset Directory", Icon = "layout-grid" }

	local PresetsCatalog = {
		{
			Title = "Fluent Clean Default",
			Description = "Monochrome gray Dark theme, clean None backdrop, and minimal ripples",
			Byline = "Built-in preset",
			Icon = "sparkles",
			Stats = { "Dark", "Fluent Clean" },
			Menu = {
				{
					Text = "Apply Preset",
					Icon = "check",
					Callback = function()
						Library:SetTheme("Dark")
						Library:SetBackgroundTheme("None")
						Library:ApplyVfxPreset("Fluent Clean")
					end
				}
			}
		},
		{
			Title = "Performance Low",
			Description = "Minimal VFX and reduced transparency for AFK stability",
			Byline = "Low overhead",
			Icon = "zap",
			Stats = { "Obsidian", "Minimal" },
			Menu = {
				{
					Text = "Apply Preset",
					Icon = "check",
					Callback = function()
						Library:SetTheme("Obsidian")
						Library:ApplyVfxPreset("Minimal")
					end
				}
			}
		}
	}

	DataSub:AddCardGrid{
		Title = "Presets",
		Height = 220,
		Sorts = {
			{ Name = "Featured" },
			{ Name = "Name" }
		},
		Fetch = function(req)
			local q = tostring((req and req.Query) or ""):lower()
			local out = {}
			for _, item in PresetsCatalog do
				if q == "" or item.Title:lower():find(q, 1, true) or item.Description:lower():find(q, 1, true) then
					table.insert(out, item)
				end
			end
			if req and req.Sort == "Name" then
				table.sort(out, function(a, b)
					return a.Title < b.Title
				end)
			end
			return out
		end
	}

	DataSub:AddSection{ Text = "Live Console", Icon = "terminal" }

	local DemoConsole = DataSub:AddConsole{
		Title = "Console Output",
		Height = 135,
		AutoCapture = false
	}
	DemoConsole:Log("[Dex UI] Loaded standalone v" .. tostring(Library.Version))

	LocksSub:AddSection{ Text = "Access Locks & Forms", Icon = "shield-check" }

	local DemoLock = Library:CreateLock{
		Name = "DemoLock",
		Key = "DEX-PRO",
		Unlocked = false,
		Reason = "Enable Unlock Guarded Controls below first.",
		UnlockedReason = "Guarded controls unlocked."
	}

	LocksSub:AddToggle("UnlockDemoLock", {
		Title = "Unlock Guarded Controls",
		Description = "Unlocks the guarded toggle and action button",
		Icon = "key-round",
		Default = false,
		Callback = function(State)
			if State then
				DemoLock:Try("DEX-PRO")
			else
				DemoLock:Lock("Enable Unlock Guarded Controls above first.")
			end
		end
	})

	LocksSub:AddToggle("GuardedFeature", {
		Title = "Guarded Toggle",
		Description = "Blocked with shake alert until unlocked",
		Icon = "lock",
		Default = false,
		Lock = DemoLock
	})

	LocksSub:AddButton{
		Title = "Open Structured Modal Form",
		Description = "Prompts multi-field input values via Library:Modal",
		Icon = "text-cursor-input",
		Callback = function()
			Library:Modal{
				Title = "Create Profile",
				Text = "Enter a profile label and optional note.",
				ConfirmText = "Submit",
				CancelText = "Cancel",
				Window = Window,
				Fields = {
					{ Key = "ProfileName", Label = "Profile Name", Placeholder = "CombatPreset", Default = "Balanced" },
					{ Key = "Notes", Label = "Notes", Type = "textarea", Placeholder = "Optional description..." }
				},
				Callback = function(Confirmed, Values)
					if Confirmed and type(Values) == "table" then
						Library:Notify{
							Title = "Modal Submitted",
							Content = "Profile: " .. tostring(Values.ProfileName or "Unnamed"),
							SubContent = tostring(Values.Notes or ""),
							Type = "success",
							Duration = 4
						}
					end
				end
			}
		end
	}
end


BugReportManager:SetLibrary(Library)
BugReportManager:SetAppName("Dex UI")
InterfaceManager:SetLibrary(Library)

InterfaceManager:PreloadIconPacks({ "Lucide", "Phosphor" })

InterfaceManager:IgnoreThemeSettings()

InterfaceManager:SetIgnoreIndexes{}

BugReportManager:SetFolder("DexUI")
InterfaceManager:SetFolder("DexUI")
InterfaceManager:SetSaveFolder("DexUI/specific-game")

BugReportManager:AttachConsoleHook()
BugReportManager:BuildBugReportSection(Tabs.BugReport)
local InterfaceResult = InterfaceManager:BuildInterfaceSection(Tabs.Settings, {
	FloatingButton = FloatingButton,
	MiniOverview = MiniOverview,
	IsMiniOverviewVisible = function()
		return Options.ShowMiniOverview and Options.ShowMiniOverview.Value == true or false
	end,
	SetMiniOverviewVisible = function(Vis)
		if Options.ShowMiniOverview and Options.ShowMiniOverview.SetValue then
			Options.ShowMiniOverview:SetValue(Vis == true)
		end
	end,
})
local SettingsUtilityTab = InterfaceManager:BuildConfigSection(Tabs.Settings, {
	OnResetDefaults = InterfaceResult and InterfaceResult.ResetDefaults
}) or Tabs.Settings

do
	local Snapshot = nil
	SettingsUtilityTab:AddSection{ Text = "Session Utilities", Icon = "zap", Collapsed = true }

	SettingsUtilityTab:CreateButton{
		Title = "Capture Snapshot",
		Description = "Stores active flag states in memory",
		Icon = "camera",
		Callback = function()
			Snapshot = Library:CreateSnapshot()
			Library:Notify{
				Title = "Snapshot Saved",
				Content = "Captured all active option values.",
				Type = "success",
				Duration = 3
			}
		end
	}

	SettingsUtilityTab:CreateButton{
		Title = "Restore Snapshot",
		Description = "Reverts flags back to the last in-memory snapshot",
		Icon = "history",
		Callback = function()
			if not Snapshot then
				Library:Notify{
					Title = "Snapshot",
					Content = "Capture a snapshot first.",
					Type = "warning",
					Duration = 3
				}
				return
			end
			Library:RestoreSnapshot(Snapshot)
		end
	}

	SettingsUtilityTab:CreateButton{
		Title = "Jump to MyToggle",
		Description = "Scrolls directly to an element across tabs",
		Icon = "navigation",
		Callback = function()
			Window:JumpToElement("MyToggle")
		end
	}

	SettingsUtilityTab:CreateButton{
		Title = "Unload Dex UI",
		Description = "Cleanly destroys all windows, hooks, and background tasks",
		Icon = "power-off",
		Callback = function()
			Library:Confirm{
				Title = "Unload Dex UI",
				Text = "Close and unload the interface completely?",
				ConfirmText = "Unload",
				CancelText = "Cancel",
				Danger = true,
				Window = Window,
				Callback = function(Confirmed)
					if Confirmed then
						Library:Unload()
					end
				end
			}
		end
	}
end

Window:SelectTab(1)

Library:Notify{
	Title = "Dex UI",
	Content = "The script has been loaded.",
	Duration = 8
}

InterfaceManager:LoadAutoloadConfig()
