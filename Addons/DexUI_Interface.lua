local Core = {}
local InterfaceManager = {}

InterfaceManager.Folder = "DexUI"
InterfaceManager.SaveFolder = nil
InterfaceManager.Library = nil
InterfaceManager.Window = nil
InterfaceManager.FloatingButton = nil
InterfaceManager.Settings = {}
InterfaceManager._SubTabGroups = setmetatable({}, { __mode = "k" })

function InterfaceManager:SetLibrary(library)
	self.Library = library
	if type(library) == "table" and type(library.SetFolder) == "function" and self.Folder then
		library:SetFolder(self.Folder)
	end
	if type(library) == "table" and type(library.SetSaveFolder) == "function" and self.SaveFolder then
		library:SetSaveFolder(self.SaveFolder)
	end
	return self
end

function InterfaceManager:SetFolder(folder)
	self.Folder = tostring(folder or "DexUI")
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.SetFolder) == "function" then
		lib:SetFolder(self.Folder)
	end
	return self
end

function InterfaceManager:SetSaveFolder(folder)
	self.SaveFolder = tostring(folder or "")
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.SetSaveFolder) == "function" then
		lib:SetSaveFolder(self.SaveFolder)
	end
	return self
end

function InterfaceManager:IgnoreThemeSettings()
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.IgnoreThemeSettings) == "function" then
		lib:IgnoreThemeSettings()
	end
	return self
end

function InterfaceManager:SetIgnoreIndexes(indexes)
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.SetIgnoreIndexes) == "function" then
		lib:SetIgnoreIndexes(indexes)
	end
	return self
end

function InterfaceManager:LoadAutoloadConfig()
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.LoadAutoloadConfig) == "function" then
		return lib:LoadAutoloadConfig()
	end
	return false
end

function InterfaceManager:PreloadIconPacks(packs)
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.PreloadIcons) == "function" then
		lib:PreloadIcons(packs or { "Lucide" })
	end
	return self
end

function InterfaceManager:RegisterIconPack(name, urlOrTable)
	local lib = self.Library or DexUI
	if type(lib) == "table" and type(lib.RegisterIconPack) == "function" then
		lib:RegisterIconPack(name, urlOrTable)
	end
	return self
end

function InterfaceManager:GetSubTab(tab, name)
	local group = tab and self._SubTabGroups[tab]
	if type(group) == "table" then
		return group[name]
	end
	return nil
end

function Core.Trim(s)
	return tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

function Core.GetConfigNames(lib)
	local names = {}
	if type(lib.ListConfigs) == "function" then
		local list = lib:ListConfigs()
		if type(list) == "table" then
			for _, item in list do
				local n = type(item) == "table" and (item.Name or item.FileName) or tostring(item)
				if n and n ~= "" then
					table.insert(names, n)
				end
			end
		end
	end
	return names
end

function Core.CurrentUiVfxList(lib)
	if type(lib.GetUiVfxOptions) ~= "function" then
		return {}
	end
	local opts = lib:GetUiVfxOptions()
	local cfg = lib.Config or {}
	local selected = {}
	local flags = {
		["Border Glow Sweep"] = cfg.VfxBorderSweep,
		["Light Sheen Sweep"] = cfg.VfxSheen,
		["Floating Particles"] = cfg.VfxParticles,
		["Ambient Bokeh Orbs"] = cfg.VfxBokeh,
		["Top Edge Bevel"] = cfg.VfxGlow,
		["Title Shimmer"] = cfg.VfxTitleShimmer,
		["Click Ripples"] = cfg.VfxRipples,
	}
	for _, name in opts do
		if flags[name] ~= false then
			table.insert(selected, name)
		end
	end
	return selected
end

function Core.CurrentFloatingVfxList(lib)
	if type(lib.GetFloatingVfxOptions) ~= "function" then
		return {}
	end
	local opts = lib:GetFloatingVfxOptions()
	local cfg = lib.Config or {}
	local selected = {}
	local flags = {
		["Rotating Gradient Ring"] = cfg.FloatingVfxRingSpin ~= false,
		["Glow Halo"] = cfg.FloatingVfxHalo ~= false,
		["Breathing Pulse"] = cfg.FloatingVfxPulse ~= false,
		["Click Ripple"] = cfg.FloatingVfxRipple ~= false,
		["Hover Bounce"] = cfg.FloatingVfxBounce ~= false,
		["Idle Float"] = cfg.FloatingVfxFloat == true,
	}
	for _, name in opts do
		if flags[name] then
			table.insert(selected, name)
		end
	end
	return selected
end

function InterfaceManager:BuildInterfaceSection(tab, opts)
	local Fn = {}
	opts = type(opts) == "table" and opts or {}
	local lib = opts.Library or self.Library or DexUI
	local window = opts.Window or self.Window or (lib and lib._Windows and lib._Windows[1])
	local settings = type(opts.Settings) == "table" and opts.Settings or self.Settings
	local saveSettings = type(opts.SaveSettings) == "function" and opts.SaveSettings or function() end
	local floatingRef = opts.FloatingButton or self.FloatingButton
	if not (lib and tab) then
		return
	end

	function Fn.Notify(title, content, kind, key, duration)
		if type(opts.Notify) == "function" then
			pcall(opts.Notify, title, content, kind or "info", { Key = key, Duration = duration })
			return
		end
		if type(lib.Notify) == "function" then
			pcall(function()
				lib:Notify({
					Title = title,
					Content = content,
					Type = kind or "info",
					Key = key,
					Duration = duration or 3.5,
				})
			end)
		end
	end

	function Fn.SetFloatingVisible(visible)
		local targetVis = visible == true
		local btn = opts.FloatingButton or floatingRef
		if type(btn) == "table" and type(btn.SetVisible) == "function" then
			btn:SetVisible(targetVis)
		elseif type(btn) == "table" and btn.Gui then
			btn.Gui.Visible = targetVis
		end
		if type(lib._FloatingButtons) == "table" then
			for fBtn in lib._FloatingButtons do
				if type(fBtn) == "table" and type(fBtn.SetVisible) == "function" then
					fBtn:SetVisible(targetVis)
				end
			end
		end
	end

	function Fn.SetFloatingSize(px)
		if type(lib.SetFloatingButtonSize) == "function" then
			lib:SetFloatingButtonSize(px)
		end
	end

	function Fn.SetFloatingIcon(iconSpec)
		if type(lib.SetFloatingButtonIcon) == "function" then
			lib:SetFloatingButtonIcon(iconSpec)
		end
		local btn = opts.FloatingButton or floatingRef
		if type(btn) == "table" and type(btn.SetIcon) == "function" then
			btn:SetIcon(iconSpec)
		end
	end

	local useSubTabs = (opts.UseSubTabs ~= false) and (type(tab.AddSubTab) == "function")
	local appearanceTab = tab
	local buttonHubTab = tab
	local miniUiTab = tab
	local effectsTab = tab
	local layoutTab = tab
	if useSubTabs then
		appearanceTab = tab:AddSubTab({ Name = "Appearance", Icon = "palette" })
		buttonHubTab = tab:AddSubTab({ Name = "Button Hub", Icon = "circle-dot" })
		miniUiTab = tab:AddSubTab({ Name = "Mini UI", Icon = "layout-dashboard" })
		effectsTab = tab:AddSubTab({ Name = "Effects", Icon = "sparkles" })
		layoutTab = tab:AddSubTab({ Name = "Layout", Icon = "sliders-horizontal" })
		self._SubTabGroups[tab] = {
			Appearance = appearanceTab,
			ButtonHub = buttonHubTab,
			MiniUI = miniUiTab,
			Effects = effectsTab,
			Layout = layoutTab,
		}
	end

	local syncingVfx = false
	local syncingTheme = false
	local syncingBg = false
	local syncingBtn = false
	local syncingNotify = false

	local themeNames = type(lib.GetThemeNames) == "function" and lib:GetThemeNames() or { "Dark" }
	local defaultTheme = tostring(settings["Interface Theme"] or lib.ThemeName or "Dark")
	local bgThemes = type(lib.GetBackgroundThemes) == "function" and lib:GetBackgroundThemes() or { "None" }
	local defaultBg = tostring(
		settings["Interface Background Theme"]
			or (type(lib.GetBackgroundTheme) == "function" and lib:GetBackgroundTheme())
			or "None"
	)
	local cornerStyles = type(lib.GetCornerStyles) == "function" and lib:GetCornerStyles() or { "Rounded" }
	local cardStyles = type(lib.GetCardStyles) == "function" and lib:GetCardStyles() or { "Elevated Glass" }
	local tabIndicatorStyles = type(lib.GetTabIndicatorStyles) == "function" and lib:GetTabIndicatorStyles() or { "Dual Pill" }
	local uiVfxPresets = type(lib.GetUiVfxPresets) == "function" and lib:GetUiVfxPresets() or { "Ultra (Full)", "Balanced", "Minimal", "Performance (Off)" }
	local uiVfxOptions = type(lib.GetUiVfxOptions) == "function" and lib:GetUiVfxOptions() or {}
	local motionSpeeds = type(lib.GetMotionSpeeds) == "function" and lib:GetMotionSpeeds() or { "Smooth" }
	local shaderPresets = type(lib.GetShaderPresets) == "function" and lib:GetShaderPresets() or { "Default (Off)" }
	local worldVfxOptions = type(lib.GetWorldVfxOptions) == "function" and lib:GetWorldVfxOptions() or { "Bloom Glow" }
	local iconPacks = type(lib.GetIconPacks) == "function" and lib:GetIconPacks() or { "Lucide", "Phosphor" }
	local fontNames = type(lib.GetFontNames) == "function" and lib:GetFontNames() or { "Figtree" }
	local sizePresets = type(lib.GetWindowSizePresets) == "function" and lib:GetWindowSizePresets() or { "Standard" }
	local notifyStyles = type(lib.GetNotifyStyles) == "function" and lib:GetNotifyStyles() or { "Glass Gradient" }
	local floatingShapes = type(lib.GetFloatingShapes) == "function" and lib:GetFloatingShapes() or { "Circle" }
	local floatingStyles = type(lib.GetFloatingStyles) == "function" and lib:GetFloatingStyles() or { "Glass Gradient" }
	local floatingPositions = type(lib.GetFloatingPositions) == "function" and lib:GetFloatingPositions() or { "Top Left" }
	local floatingVfxOptions = type(lib.GetFloatingVfxOptions) == "function" and lib:GetFloatingVfxOptions() or {}
	local floatingIconOptions = {
		"Lucide:layers",
		"Lucide:sparkles",
		"Lucide:command",
		"Lucide:shield",
		"Lucide:zap",
		"Lucide:layout-grid",
		"Lucide:compass",
		"Lucide:flame",
		"Lucide:crown",
		"Lucide:star",
		"Lucide:rocket",
		"Lucide:gem",
		"Lucide:aperture",
		"Lucide:hexagon",
		"Phosphor:sparkle-fill",
		"Phosphor:cube",
	}

	local defaultMinKey = Enum.KeyCode.LeftControl
	local savedKeyName = settings["Interface Minimize Key"]
	if type(savedKeyName) == "string" and Enum.KeyCode[savedKeyName] then
		defaultMinKey = Enum.KeyCode[savedKeyName]
	end

	appearanceTab:AddSection({ Text = "Color & Palette", Icon = "paintbrush" })

	local accentPicker
	local secondaryPicker

	local themeDrop = appearanceTab:AddDropdown({
		Flag = "InterfaceTheme",
		Text = "Theme",
		Description = "Curated multi-color palette with matched primary and secondary tones",
		Icon = "palette",
		Options = themeNames,
		Default = defaultTheme,
		Callback = function(val)
			if syncingTheme or not val then
				return
			end
			if type(lib.SetTheme) == "function" then
				lib:SetTheme(val, false, false)
			end
			saveSettings("Interface Theme", val)
			syncingTheme = true
			if accentPicker and type(lib.GetThemeAccent) == "function" then
				local pA = lib:GetThemeAccent(val)
				if pA then
					accentPicker:Set(pA, true)
				end
			end
			if secondaryPicker and type(lib.GetThemeSecondary) == "function" then
				local pB = lib:GetThemeSecondary(val)
				if pB then
					secondaryPicker:Set(pB, true)
				end
			end
			syncingTheme = false
		end,
	})

	local colorAt, pendingColor = {}, {}
	function Fn.ApplyColorSoon(setter, col)
		local waiting = pendingColor[setter] ~= nil
		if not waiting and os.clock() - (colorAt[setter] or -1) >= 0.1 then
			colorAt[setter] = os.clock()
			setter(lib, col)
			return
		end
		pendingColor[setter] = col
		if waiting then
			return
		end
		task.delay(0.1, function()
			local last = pendingColor[setter]
			pendingColor[setter] = nil
			colorAt[setter] = os.clock()
			if last and not lib.Unloaded then
				setter(lib, last, true)
			end
		end)
	end

	accentPicker = appearanceTab:AddColorPicker({
		Flag = "InterfaceAccent",
		Text = "Primary Accent",
		Description = "Primary highlight color used across borders, tabs, and fills",
		Icon = "droplet",
		Default = (lib.Theme and lib.Theme.Accent) or Color3.fromRGB(162, 164, 172),
		Callback = function(col)
			if syncingTheme then
				return
			end
			if type(lib.SetAccent) == "function" then
				Fn.ApplyColorSoon(lib.SetAccent, col)
			end
		end,
	})

	secondaryPicker = appearanceTab:AddColorPicker({
		Flag = "InterfaceSecondaryAccent",
		Text = "Secondary Accent",
		Description = "Companion gradient tone paired with the primary accent",
		Icon = "sparkles",
		Default = (lib.Theme and lib.Theme.Glow) or Color3.fromRGB(204, 206, 214),
		Callback = function(col)
			if syncingTheme then
				return
			end
			if type(lib.SetSecondaryAccent) == "function" then
				Fn.ApplyColorSoon(lib.SetSecondaryAccent, col)
			end
		end,
	})

	local dualToneToggle = appearanceTab:AddToggle({
		Flag = "InterfaceDualTone",
		Text = "Dual-Tone Gradients",
		Description = "Blends Primary and Secondary tones across sliders, toggles, borders, and patterns",
		Icon = "contrast",
		Default = not (lib.Config and lib.Config.DualToneEnabled == false),
		Callback = function(val)
			if type(lib.SetDualToneMode) == "function" then
				lib:SetDualToneMode(val == true)
			end
		end,
	})

	appearanceTab:AddButton({
		Text = "Reset Theme Colors",
		Description = "Restores the current theme's default primary and secondary colors",
		Icon = "rotate-ccw",
		Callback = function()
			if type(lib.ResetAccent) == "function" then
				lib:ResetAccent(false)
			end
			syncingTheme = true
			if accentPicker and type(lib.GetThemeAccent) == "function" then
				accentPicker:Set(lib:GetThemeAccent(), true)
			end
			if secondaryPicker and type(lib.GetThemeSecondary) == "function" then
				secondaryPicker:Set(lib:GetThemeSecondary(), true)
			end
			syncingTheme = false
			Fn.Notify("Theme Colors", "Restored active theme dual-tone colors", "info", "dex_theme_reset", 2.5)
		end,
	})

	appearanceTab:AddSection({ Text = "Backdrop & Surface", Icon = "image" })

	local bgDrop = appearanceTab:AddDropdown({
		Flag = "InterfaceBackgroundTheme",
		Text = "Background Theme",
		Description = "Seamless Roblox texture overlays and ambient gradients",
		Icon = "image",
		Options = bgThemes,
		Default = defaultBg,
		Callback = function(val)
			if syncingBg or not val then
				return
			end
			if type(lib.SetBackgroundTheme) == "function" then
				lib:SetBackgroundTheme(val)
			end
			saveSettings("Interface Background Theme", val)
		end,
	})

	local patternSlider = appearanceTab:AddSlider({
		Flag = "InterfacePatternOpacity",
		Text = "Pattern Opacity",
		Description = "Visibility of the background pattern texture layer",
		Icon = "layers",
		Min = 0,
		Max = 100,
		Increment = 5,
		Default = math.round(((lib.Config and lib.Config.PatternOpacity) or 0.65) * 100),
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetPatternOpacity) == "function" then
				lib:SetPatternOpacity(val)
			end
		end,
	})

	local patternScaleSlider = appearanceTab:AddSlider({
		Flag = "InterfacePatternScale",
		Text = "Pattern Tile Scale",
		Description = "Adjusts repeat density for tiled Creator Store textures",
		Icon = "maximize-2",
		Min = 0.5,
		Max = 2,
		Increment = 0.1,
		Default = (lib.Config and lib.Config.PatternScale) or 1,
		Suffix = "x",
		Callback = function(val)
			if type(lib.SetPatternScale) == "function" then
				lib:SetPatternScale(val)
			end
		end,
	})

	local bgImgBox = appearanceTab:AddTextbox({
		Flag = "InterfaceBgImage",
		Text = "Custom Background Image",
		Description = "Custom rbxassetid:// image or blank to use preset pattern",
		Icon = "link",
		Placeholder = "rbxassetid:// or blank",
		Default = type(lib.GetBackgroundImage) == "function" and lib:GetBackgroundImage() or "",
		Callback = function(val)
			local clean = Core.Trim(val)
			if type(lib.SetBackgroundImage) == "function" then
				lib:SetBackgroundImage(clean)
			end
			saveSettings("Interface Background Image", clean)
			if clean ~= "" and type(lib.SetBackgroundTheme) == "function" then
				syncingBg = true
				bgDrop:Set("Custom Image", true)
				syncingBg = false
				lib:SetBackgroundTheme("Custom Image")
			elseif clean == "" and type(lib.GetBackgroundTheme) == "function" and lib:GetBackgroundTheme() == "Custom Image" then
				syncingBg = true
				bgDrop:Set("None", true)
				syncingBg = false
				lib:SetBackgroundTheme("None")
			end
		end,
	})

	local customBgOpacitySlider = appearanceTab:AddSlider({
		Flag = "InterfaceCustomBgOpacity",
		Text = "Custom Image Opacity",
		Description = "Opacity level when using a custom background image",
		Icon = "eye",
		Min = 5,
		Max = 95,
		Increment = 5,
		Default = math.round(((lib.Config and lib.Config.CustomBgOpacity) or 0.38) * 100),
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetBackgroundImageOpacity) == "function" then
				lib:SetBackgroundImageOpacity(val)
			end
		end,
	})

	local winOpacitySlider = appearanceTab:AddSlider({
		Flag = "InterfaceWindowOpacity",
		Text = "Window Transparency",
		Description = "Controls canvas depth and card translucency",
		Icon = "contrast",
		Min = 2,
		Max = 65,
		Increment = 1,
		Default = math.round(((lib.Config and lib.Config.WindowOpacity) or 0.08) * 100),
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetWindowOpacity) == "function" then
				lib:SetWindowOpacity(val)
			end
		end,
	})

	local cornerDrop = appearanceTab:AddDropdown({
		Flag = "InterfaceCornerStyle",
		Text = "Corner Style",
		Description = "Window border roundness preset",
		Icon = "square",
		Options = cornerStyles,
		Default = (lib.Config and lib.Config.CornerStyle) or "Rounded",
		Callback = function(val)
			if val and type(lib.SetCornerStyle) == "function" then
				lib:SetCornerStyle(val)
			end
		end,
	})

	local acrylicToggle = appearanceTab:AddToggle({
		Flag = "InterfaceAcrylic",
		Text = "Acrylic Blur",
		Description = "Applies semi-transparent backdrop depth behind the window",
		Icon = "sparkles",
		Default = settings["Interface Acrylic"] == true,
		Callback = function(val)
			if type(lib.SetBlurEnabled) == "function" then
				lib:SetBlurEnabled(val == true)
			end
			saveSettings("Interface Acrylic", val == true)
		end,
	})

	local liquidToggle = appearanceTab:AddToggle({
		Flag = "InterfaceLiquidGlass",
		Text = "Liquid Glass",
		Description = "Enables frosted glass specular highlights on surfaces",
		Icon = "droplets",
		Default = not (lib.Config and lib.Config.LiquidGlass == false),
		Callback = function(val)
			if type(lib.SetLiquidGlass) == "function" then
				lib:SetLiquidGlass(val == true)
			end
		end,
	})

	local cardStyleDrop = appearanceTab:AddDropdown({
		Flag = "InterfaceCardStyle",
		Text = "Card Style",
		Description = "Surface finish for cards, sections, and containers",
		Icon = "credit-card",
		Options = cardStyles,
		Default = (lib.Config and lib.Config.CardStyle) or "Elevated Glass",
		Callback = function(val)
			if val and type(lib.SetCardStyle) == "function" then
				lib:SetCardStyle(val)
			end
		end,
	})

	local tabIndStyleDrop = appearanceTab:AddDropdown({
		Flag = "InterfaceTabIndicator",
		Text = "Tab Indicator Style",
		Description = "Visual highlight style for the active navigation tab",
		Icon = "bookmark",
		Options = tabIndicatorStyles,
		Default = (lib.Config and lib.Config.TabIndicatorStyle) or "Dual Pill",
		Callback = function(val)
			if val and type(lib.SetTabIndicatorStyle) == "function" then
				lib:SetTabIndicatorStyle(val)
			end
		end,
	})

	buttonHubTab:AddSection({ Text = "Shape & Appearance", Icon = "shapes" })

	local floatingToggle = buttonHubTab:AddToggle({
		Flag = "InterfaceFloatingButton",
		Text = "Show Button Hub",
		Description = "Displays the draggable quick-toggle launcher button",
		Icon = "circle-dot",
		Default = settings["Interface Floating Button"] ~= false,
		Callback = function(val)
			Fn.SetFloatingVisible(val == true)
			saveSettings("Interface Floating Button", val == true)
		end,
	})

	local floatingShapeDrop = buttonHubTab:AddDropdown({
		Flag = "InterfaceFloatingShape",
		Text = "Button Shape",
		Description = "Changes launcher geometry between circle, squircle, square, diamond, and capsule",
		Icon = "shapes",
		Options = floatingShapes,
		Default = (lib.Config and lib.Config.FloatingShape) or "Circle",
		Callback = function(val)
			if val and type(lib.SetFloatingButtonShape) == "function" then
				lib:SetFloatingButtonShape(val)
			end
		end,
	})

	local floatingStyleDrop = buttonHubTab:AddDropdown({
		Flag = "InterfaceFloatingStyle",
		Text = "Button Style",
		Description = "Surface finish using glass, dual neon gradient, solid fill, or outline",
		Icon = "paintbrush",
		Options = floatingStyles,
		Default = (lib.Config and lib.Config.FloatingStyle) or "Glass Gradient",
		Callback = function(val)
			if val and type(lib.SetFloatingButtonStyle) == "function" then
				lib:SetFloatingButtonStyle(val)
			end
		end,
	})

	local floatingLabelBox = buttonHubTab:AddTextbox({
		Flag = "InterfaceFloatingLabel",
		Text = "Button Badge Text",
		Description = "Optional short label displayed beside the launcher icon",
		Icon = "type",
		Placeholder = "Optional label (e.g. Dex)",
		Default = (lib.Config and lib.Config.FloatingLabel) or "",
		Callback = function(val)
			if type(lib.SetFloatingButtonLabel) == "function" then
				lib:SetFloatingButtonLabel(val)
			end
		end,
	})

	local floatingCustomIconBox
	local floatingIconDrop = buttonHubTab:AddDropdown({
		Flag = "InterfaceFloatingIcon",
		Text = "Button Icon Preset",
		Description = "Select a built-in Lucide or Phosphor vector symbol",
		Icon = "layers",
		Options = floatingIconOptions,
		Default = floatingIconOptions[1],
		Callback = function(val)
			if syncingBtn or not val then
				return
			end
			if floatingCustomIconBox and Core.Trim(floatingCustomIconBox:Get()) ~= "" then
				syncingBtn = true
				floatingCustomIconBox:Set("")
				syncingBtn = false
			end
			Fn.SetFloatingIcon(val)
		end,
	})

	floatingCustomIconBox = buttonHubTab:AddTextbox({
		Flag = "InterfaceFloatingCustomIcon",
		Text = "Custom Button Icon ID",
		Description = "Optional rbxassetid:// image or icon name (overrides preset)",
		Icon = "image",
		Placeholder = "rbxassetid:// or blank",
		Default = "",
		Callback = function(val)
			if syncingBtn then
				return
			end
			local clean = Core.Trim(val)
			if clean ~= "" then
				Fn.SetFloatingIcon(clean)
			else
				Fn.SetFloatingIcon(floatingIconDrop:Get() or floatingIconOptions[1])
			end
		end,
	})

	local floatingSizeSlider = buttonHubTab:AddSlider({
		Flag = "InterfaceFloatingSize",
		Text = "Button Size",
		Description = "Base diameter or height of the floating launcher",
		Icon = "scaling",
		Min = 34,
		Max = 78,
		Increment = 2,
		Default = (lib.Config and lib.Config.FloatingButtonSize) or 46,
		Suffix = "px",
		Callback = function(val)
			Fn.SetFloatingSize(val)
		end,
	})

	local floatingOpacitySlider = buttonHubTab:AddSlider({
		Flag = "InterfaceFloatingOpacity",
		Text = "Background Opacity",
		Description = "Translucency of the button body inside the ring",
		Icon = "contrast",
		Min = 0,
		Max = 90,
		Increment = 5,
		Default = math.round(((lib.Config and lib.Config.FloatingOpacity) or 0.08) * 100),
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetFloatingButtonOpacity) == "function" then
				lib:SetFloatingButtonOpacity(val)
			end
		end,
	})

	local floatingStrokeSlider = buttonHubTab:AddSlider({
		Flag = "InterfaceFloatingStroke",
		Text = "Border Thickness",
		Description = "Stroke width around the floating launcher edge",
		Icon = "minus",
		Min = 0,
		Max = 4.5,
		Increment = 0.25,
		Default = (lib.Config and lib.Config.FloatingStrokeThickness) or 2.2,
		Suffix = "px",
		Callback = function(val)
			if type(lib.SetFloatingButtonStroke) == "function" then
				lib:SetFloatingButtonStroke(val)
			end
		end,
	})

	buttonHubTab:AddSection({ Text = "Motion & Placement", Icon = "move" })

	local floatingVfxDrop = buttonHubTab:AddDropdown({
		Flag = "InterfaceFloatingVfx",
		Text = "Button VFX Layers",
		Description = "Ring spin, halo pulse, idle float, click ripple, and hover bounce",
		Icon = "sparkles",
		MultiSelect = true,
		Options = floatingVfxOptions,
		Default = Core.CurrentFloatingVfxList(lib),
		Callback = function(list)
			if type(lib.SetFloatingVfxList) == "function" then
				lib:SetFloatingVfxList(list)
			end
		end,
	})

	local floatingRingSpeedSlider = buttonHubTab:AddSlider({
		Flag = "InterfaceFloatingRingSpeed",
		Text = "Ring Spin Speed",
		Description = "Rotation speed of the animated gradient border around Button Hub",
		Icon = "gauge",
		Min = 0,
		Max = 220,
		Increment = 4,
		Default = (lib.Config and lib.Config.FloatingRingSpeed) or 92,
		Suffix = "°/s",
		Callback = function(val)
			if type(lib.SetFloatingButtonRingSpeed) == "function" then
				lib:SetFloatingButtonRingSpeed(val)
			end
		end,
	})

	local floatingPosDrop = buttonHubTab:AddDropdown({
		Flag = "InterfaceFloatingPos",
		Text = "Quick Anchor Position",
		Description = "Snaps the launcher smoothly to a screen corner or edge",
		Icon = "compass",
		Options = floatingPositions,
		Default = "Top Left",
		Callback = function(val)
			if syncingBtn or not val then
				return
			end
			if type(lib.SetFloatingButtonPosition) == "function" then
				lib:SetFloatingButtonPosition(val)
			end
		end,
	})

	local floatingLockToggle = buttonHubTab:AddToggle({
		Flag = "InterfaceFloatingLock",
		Text = "Lock Drag Position",
		Description = "Prevents accidental dragging while clicking in gameplay",
		Icon = "lock",
		Default = (lib.Config and lib.Config.FloatingLocked) == true,
		Callback = function(val)
			if type(lib.SetFloatingButtonLocked) == "function" then
				lib:SetFloatingButtonLocked(val == true)
			end
		end,
	})

	buttonHubTab:AddButton({
		Text = "Reset Button Position",
		Description = "Returns the floating button back to its default left slot",
		Icon = "rotate-ccw",
		Callback = function()
			syncingBtn = true
			floatingPosDrop:Set("Top Left", true)
			syncingBtn = false
			if type(lib.SetFloatingButtonPosition) == "function" then
				lib:SetFloatingButtonPosition("Reset Default")
			end
		end,
	})

	miniUiTab:AddSection({ Text = "Mini UI / Script Status", Icon = "layout-dashboard" })

	local miniVisToggle = nil
	if type(opts.SetMiniOverviewVisible) == "function" then
		miniVisToggle = miniUiTab:AddToggle({
			Flag = "InterfaceMiniVisible",
			Text = "Show Mini Overview",
			Description = "Shows the window-docked Script Status bar above Dex UI",
			Icon = "layout-dashboard",
			Default = type(opts.IsMiniOverviewVisible) == "function" and opts.IsMiniOverviewVisible() == true or false,
			Callback = function(val)
				opts.SetMiniOverviewVisible(val == true)
			end,
		})
	end

	local miniExpandToggle = miniUiTab:AddToggle({
		Flag = "InterfaceMiniExpanded",
		Text = "Expand Mini Overview",
		Description = "Opens the 3x2 Script Status grid card by default",
		Icon = "maximize-2",
		Default = (lib.Config and lib.Config.MiniUiStartExpanded) == true,
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ StartExpanded = val == true })
			end
			if type(lib._DynamicIslands) == "table" then
				for isl in lib._DynamicIslands do
					if type(isl) == "table" and type(isl.SetExpanded) == "function" then
						pcall(isl.SetExpanded, isl, val == true)
					end
				end
			end
		end,
	})

	local miniAlignDrop = miniUiTab:AddDropdown({
		Flag = "InterfaceMiniTextAlign",
		Text = "Mini UI Text Alignment",
		Description = "Aligns label and value text inside all 6 status cells",
		Icon = "align-center",
		Options = { "Center", "Left" },
		Default = (lib.Config and lib.Config.MiniUiTextAlign) or "Center",
		Callback = function(val)
			if val and type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ TextAlign = val })
			end
		end,
	})

	local miniScaleSlider = miniUiTab:AddSlider({
		Flag = "InterfaceMiniScale",
		Text = "Mini UI Scale",
		Description = "Adjusts the size multiplier of the Script Status bar and card",
		Icon = "scaling",
		Min = 0.85,
		Max = 1.25,
		Increment = 0.05,
		Default = (lib.Config and lib.Config.MiniUiScale) or 1,
		Suffix = "x",
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ Scale = val })
			end
		end,
	})

	local miniOpacitySlider = miniUiTab:AddSlider({
		Flag = "InterfaceMiniOpacity",
		Text = "Mini UI Transparency",
		Description = "Adjusts dark glass translucency behind the Mini Overview",
		Icon = "contrast",
		Min = 0,
		Max = 45,
		Increment = 2,
		Default = math.round(((lib.Config and lib.Config.MiniUiOpacity) or 0.04) * 100),
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ Opacity = val })
			end
		end,
	})

	local miniCornerSlider = miniUiTab:AddSlider({
		Flag = "InterfaceMiniCorner",
		Text = "Mini UI Corner Radius",
		Description = "Adjusts outer roundness of the expanded Script Status card",
		Icon = "square",
		Min = 8,
		Max = 22,
		Increment = 1,
		Default = (lib.Config and lib.Config.MiniUiCornerRadius) or 14,
		Suffix = "px",
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ CornerRadius = val })
			end
		end,
	})

	local miniBorderFlowToggle = miniUiTab:AddToggle({
		Flag = "InterfaceMiniBorderFlow",
		Text = "Mini UI Animated Border",
		Description = "Rotates the glowing dual-accent rim around the Mini Overview",
		Icon = "sparkles",
		Default = not (lib.Config and lib.Config.MiniUiBorderFlow == false),
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ BorderFlow = val == true })
			end
		end,
	})

	local miniSheenToggle = miniUiTab:AddToggle({
		Flag = "InterfaceMiniSheen",
		Text = "Mini UI Light Sheen",
		Description = "Sweeps a soft specular highlight across the Script Status bar",
		Icon = "sun",
		Default = not (lib.Config and lib.Config.MiniUiSheen == false),
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ Sheen = val == true })
			end
		end,
	})

	local miniPulseToggle = miniUiTab:AddToggle({
		Flag = "InterfaceMiniPulse",
		Text = "Mini UI Status Pulse",
		Description = "Animates the glowing health dot beside FPS / Ping",
		Icon = "activity",
		Default = not (lib.Config and lib.Config.MiniUiPulse == false),
		Callback = function(val)
			if type(lib.SetMiniUiConfig) == "function" then
				lib:SetMiniUiConfig({ Pulse = val == true })
			end
		end,
	})

	effectsTab:AddSection({ Text = "Interface Motion & VFX", Icon = "wand-sparkles" })

	local watermarkToggle = effectsTab:AddToggle({
		Flag = "InterfaceWatermark",
		Text = "Dynamic Tab Watermark",
		Description = "Displays a subtle oversized active-tab watermark behind content",
		Icon = "type",
		Default = not (lib.Config and lib.Config.WatermarkEnabled == false),
		Callback = function(val)
			if type(lib.SetWatermarkEnabled) == "function" then
				lib:SetWatermarkEnabled(val == true)
			end
		end,
	})

	local vfxLayersDrop

	local vfxPresetDrop = effectsTab:AddDropdown({
		Flag = "InterfaceVfxPreset",
		Text = "UI VFX Preset",
		Description = "Switch visual fidelity vs performance across all window layers",
		Icon = "wand-sparkles",
		Options = uiVfxPresets,
		Default = "Studio Crisp",
		Callback = function(val)
			if syncingVfx or not val then
				return
			end
			if type(lib.ApplyVfxPreset) == "function" then
				lib:ApplyVfxPreset(val)
			end
			if vfxLayersDrop then
				syncingVfx = true
				vfxLayersDrop:Set(Core.CurrentUiVfxList(lib), true)
				syncingVfx = false
			end
		end,
	})

	vfxLayersDrop = effectsTab:AddDropdown({
		Flag = "InterfaceUiVfx",
		Text = "UI VFX Layers",
		Description = "Choose which animated effects render inside the window",
		Icon = "sparkles",
		MultiSelect = true,
		Options = uiVfxOptions,
		Default = Core.CurrentUiVfxList(lib),
		Callback = function(list)
			if syncingVfx then
				return
			end
			if type(lib.SetUiVfxList) == "function" then
				lib:SetUiVfxList(list)
			end
		end,
	})

	local motionSpeedDrop = effectsTab:AddDropdown({
		Flag = "InterfaceMotionSpeed",
		Text = "Animation Speed",
		Description = "Controls transition pacing across tabs, dropdowns, and cards",
		Icon = "zap",
		Options = motionSpeeds,
		Default = (lib.Config and lib.Config.MotionSpeed) or "Smooth",
		Callback = function(val)
			if val and type(lib.SetMotionSpeed) == "function" then
				lib:SetMotionSpeed(val)
			end
		end,
	})

	local shadowToggle = effectsTab:AddToggle({
		Flag = "InterfaceWindowShadow",
		Text = "Window Drop Shadow",
		Description = "Soft ambient elevation shadow around the main frame",
		Icon = "moon",
		Default = not (lib.Config and lib.Config.WindowShadowVisible == false),
		Callback = function(val)
			if type(lib.SetWindowShadowVisible) == "function" then
				lib:SetWindowShadowVisible(val == true)
			end
		end,
	})

	effectsTab:AddSection({ Text = "Roblox Lighting & Shaders", Icon = "sun" })

	local shaderMoodDrop = effectsTab:AddDropdown({
		Flag = "InterfaceShaderMood",
		Text = "Shader Mood",
		Description = "Roblox Lighting color grading, tint, and bloom atmosphere presets",
		Icon = "sunset",
		Options = shaderPresets,
		Default = (lib.Config and lib.Config.WorldShaderPreset) or "Default (Off)",
		Callback = function(val)
			if val and type(lib.SetShaderPreset) == "function" then
				lib:SetShaderPreset(val)
			end
		end,
	})

	local worldVfxDrop = effectsTab:AddDropdown({
		Flag = "InterfaceWorldVfx",
		Text = "World Lighting Layers",
		Description = "Combine Bloom, Blur, SunRays, ColorCorrection, DOF, and Atmosphere",
		Icon = "sun",
		MultiSelect = true,
		Options = worldVfxOptions,
		Default = { "Bloom Glow" },
		Callback = function(list)
			if type(lib.SetWorldVfxList) == "function" then
				lib:SetWorldVfxList(list)
			end
		end,
	})

	local worldStrengthSlider = effectsTab:AddSlider({
		Flag = "InterfaceWorldStrength",
		Text = "World Effect Strength",
		Description = "Master blend strength for active Roblox Lighting passes",
		Icon = "gauge",
		Min = 0,
		Max = 100,
		Increment = 5,
		Default = 0,
		Suffix = "%",
		Callback = function(val)
			if type(lib.SetWorldVfxStrength) == "function" then
				lib:SetWorldVfxStrength(val)
			end
		end,
	})

	layoutTab:AddSection({ Text = "Icons & Typography", Icon = "type" })

	local defaultLang = tostring(
		settings["Interface Language"]
			or (type(lib.GetLanguageMode) == "function" and lib:GetLanguageMode())
			or "Auto"
	)
	if settings["Interface Language"] and type(lib.SetLanguage) == "function" then
		pcall(lib.SetLanguage, lib, defaultLang)
	end

	local langDrop = layoutTab:AddDropdown({
		Flag = "InterfaceLanguage",
		Text = "Language",
		Description = "Auto follows your Roblox Account / Game Language setting, or choose manually",
		Icon = "globe",
		Options = type(lib.GetLanguages) == "function" and lib:GetLanguages() or { "Auto", "English", "Tiếng Việt" },
		Default = type(lib.GetLanguageMode) == "function" and lib:GetLanguageMode() or defaultLang,
		Callback = function(val)
			if val and type(lib.SetLanguage) == "function" then
				lib:SetLanguage(val)
				saveSettings("Interface Language", type(lib.GetLanguageMode) == "function" and lib:GetLanguageMode() or val)
			end
		end,
	})

	local iconPackDrop = layoutTab:AddDropdown({
		Flag = "InterfaceIconPack",
		Text = "Icon Pack",
		Description = "Default vector icon source for unprefixed icon names",
		Icon = "shapes",
		Options = iconPacks,
		Default = type(lib.GetDefaultIconPack) == "function" and lib:GetDefaultIconPack() or "Lucide",
		Callback = function(val)
			if val and type(lib.SetDefaultIconPack) == "function" then
				lib:SetDefaultIconPack(val)
			end
		end,
	})

	local fontDrop = layoutTab:AddDropdown({
		Flag = "InterfaceFont",
		Text = "Font Family",
		Description = "Typography applied across titles and interactive controls",
		Icon = "type",
		Options = fontNames,
		Default = type(lib.GetFontName) == "function" and lib:GetFontName() or "FredokaOne",
		Callback = function(val)
			if val and type(lib.SetFont) == "function" then
				lib:SetFont(val)
			end
		end,
	})

	local textBoostSlider = layoutTab:AddSlider({
		Flag = "InterfaceTextBoost",
		Text = "Text Size Boost",
		Description = "Adjust global label font size offset",
		Icon = "a-large-small",
		Min = -2,
		Max = 4,
		Increment = 1,
		Default = tonumber(settings["Interface Text Boost"])
			or (type(lib.GetTextSizeOffset) == "function" and lib:GetTextSizeOffset())
			or 0,
		Suffix = "px",
		Callback = function(val)
			if type(lib.SetTextSizeOffset) == "function" then
				lib:SetTextSizeOffset(val)
			end
			saveSettings("Interface Text Boost", val)
			if type(opts.OnTextBoost) == "function" then
				pcall(opts.OnTextBoost, val)
			end
		end,
	})

	layoutTab:AddSection({ Text = "Window Layout & Chrome", Icon = "monitor" })

	local winSizeDrop = layoutTab:AddDropdown({
		Flag = "InterfaceWindowSize",
		Text = "Window Size",
		Description = "Snap the main window to a layout dimension preset",
		Icon = "maximize-2",
		Options = sizePresets,
		Default = type(lib.GetWindowSizePreset) == "function" and lib:GetWindowSizePreset() or "Standard",
		Callback = function(val)
			if val and type(lib.SetWindowSizePreset) == "function" then
				lib:SetWindowSizePreset(val)
			end
		end,
	})

	local autoScaleToggle = layoutTab:AddToggle({
		Flag = "InterfaceAutoScale",
		Text = "Auto Scale",
		Description = "Automatically fit window scaling to screen resolution",
		Icon = "monitor",
		Default = type(lib.GetAutoScale) == "function" and lib:GetAutoScale() or true,
		Callback = function(val)
			if type(lib.SetAutoScale) == "function" then
				lib:SetAutoScale(val == true)
			end
		end,
	})

	local scaleSlider = layoutTab:AddSlider({
		Flag = "InterfaceScale",
		Text = "Interface Scale",
		Description = "Manual multiplier for overall UI scale",
		Icon = "zoom-in",
		Min = 0.5,
		Max = 1.6,
		Increment = 0.05,
		Default = type(lib.GetUIScaleMultiplier) == "function" and lib:GetUIScaleMultiplier() or 1,
		Suffix = "x",
		Callback = function(val)
			if type(lib.SetUIScale) == "function" then
				lib:SetUIScale(val)
			end
		end,
	})

	local scrollbarToggle = layoutTab:AddToggle({
		Flag = "InterfaceScrollbars",
		Text = "Show Scrollbars",
		Description = "Keep disabled for a clean edge while wheel/touch scrolling stays active",
		Icon = "move-vertical",
		Default = (lib.Config and lib.Config.ShowScrollbars) == true,
		Callback = function(val)
			if type(lib.SetScrollbarsVisible) == "function" then
				lib:SetScrollbarsVisible(val == true)
			end
		end,
	})

	local gameBadgeToggle = layoutTab:AddToggle({
		Flag = "InterfaceShowGameBadge",
		Text = "Header Place Badge",
		Description = "Shows current Roblox experience pill in the window top bar",
		Icon = "gamepad-2",
		Default = not (lib.Config and lib.Config.ShowGameBadge == false),
		Callback = function(val)
			if type(lib.SetTopbarGameVisible) == "function" then
				lib:SetTopbarGameVisible(val == true)
			end
		end,
	})

	local searchBtnToggle = layoutTab:AddToggle({
		Flag = "InterfaceShowSearch",
		Text = "Header Search Button",
		Description = "Shows quick element search trigger in window controls",
		Icon = "search",
		Default = not (lib.Config and lib.Config.ShowSearchButton == false),
		Callback = function(val)
			if type(lib.SetSearchButtonVisible) == "function" then
				lib:SetSearchButtonVisible(val == true)
			end
		end,
	})

	layoutTab:AddSection({ Text = "Notifications & Hotkey", Icon = "bell" })

	local notifyStyleDrop = layoutTab:AddDropdown({
		Flag = "InterfaceNotifyStyle",
		Text = "Notification Style",
		Description = "Toast visual styling across glass, dual gradient, pill, and neon border",
		Icon = "sparkles",
		Options = notifyStyles,
		Default = (lib.Config and lib.Config.NotifyStyle) or "Glass Gradient",
		Callback = function(val)
			if not val then
				return
			end
			if type(lib.SetNotifyStyle) == "function" then
				lib:SetNotifyStyle(val)
			end
			if not syncingNotify then
				Fn.Notify("Notification Style", "Switched style to " .. val, "info", "dex_notify_style", 2.5)
			end
		end,
	})

	local notifyPosDrop = layoutTab:AddDropdown({
		Flag = "InterfaceNotifyPos",
		Text = "Notification Position",
		Description = "Screen corner where alerts stack and animate",
		Icon = "bell-ring",
		Options = { "Bottom Right", "Top Right", "Bottom Left", "Top Left", "Top Center" },
		Default = (lib.Config and lib.Config.NotifyPosition) or "Bottom Right",
		Callback = function(val)
			if not val then
				return
			end
			if type(lib.SetNotifyPosition) == "function" then
				lib:SetNotifyPosition(val)
			end
			if not syncingNotify then
				Fn.Notify("Notification Position", "Notifications anchored to " .. val, "info", "dex_notify_pos", 2.5)
			end
		end,
	})

	local notifyDurationSlider = layoutTab:AddSlider({
		Flag = "InterfaceNotifyDuration",
		Text = "Notification Duration",
		Description = "Default display timeout when alerts omit a custom duration",
		Icon = "clock",
		Min = 2,
		Max = 15,
		Increment = 0.5,
		Default = (lib.Config and lib.Config.NotifyDuration) or 5,
		Suffix = "s",
		Callback = function(val)
			if type(lib.SetNotifyDuration) == "function" then
				lib:SetNotifyDuration(val)
			end
		end,
	})

	local notifyWidthSlider = layoutTab:AddSlider({
		Flag = "InterfaceNotifyWidth",
		Text = "Notification Width",
		Description = "Horizontal width of active notification cards",
		Icon = "move-horizontal",
		Min = 250,
		Max = 440,
		Increment = 10,
		Default = (lib.Config and lib.Config.NotifyWidth) or 320,
		Suffix = "px",
		Callback = function(val)
			if type(lib.SetNotifyWidth) == "function" then
				lib:SetNotifyWidth(val)
			end
		end,
	})

	local notifyMaxSlider = layoutTab:AddSlider({
		Flag = "InterfaceNotifyMax",
		Text = "Max Notifications",
		Description = "Maximum simultaneous stacked alerts visible on screen",
		Icon = "list",
		Min = 1,
		Max = 10,
		Increment = 1,
		Default = (lib.Config and lib.Config.MaxNotifications) or 5,
		Callback = function(val)
			if type(lib.SetMaxNotifications) == "function" then
				lib:SetMaxNotifications(val)
			end
		end,
	})

	local notifyProgressToggle = layoutTab:AddToggle({
		Flag = "InterfaceNotifyProgress",
		Text = "Show Progress Bar",
		Description = "Displays the animated countdown bar inside toast alerts",
		Icon = "activity",
		Default = not (lib.Config and lib.Config.NotifyShowProgress == false),
		Callback = function(val)
			if type(lib.SetNotifyProgressVisible) == "function" then
				lib:SetNotifyProgressVisible(val == true)
			end
		end,
	})

	local notifyHoverPauseToggle = layoutTab:AddToggle({
		Flag = "InterfaceNotifyPauseHover",
		Text = "Pause On Hover",
		Description = "Freezes countdown progress while your cursor hovers over a toast",
		Icon = "pause",
		Default = not (lib.Config and lib.Config.NotifyPauseOnHover == false),
		Callback = function(val)
			if type(lib.SetNotifyPauseOnHover) == "function" then
				lib:SetNotifyPauseOnHover(val == true)
			end
		end,
	})

	layoutTab:AddButton({
		Text = "Test Notification",
		Description = "Sends a sample notification using the current anchor position",
		Icon = "bell",
		Callback = function()
			Fn.Notify("Notification Preview", "Anchored at " .. tostring((lib.Config and lib.Config.NotifyPosition) or "Bottom Right"), "success", "dex_notify_preview", 3)
		end,
	})

	layoutTab:AddKeybind({
		Flag = "InterfaceMinimizeKey",
		Text = "Minimize Bind",
		Description = "Hotkey to hide or restore the main window",
		Icon = "keyboard",
		Default = defaultMinKey,
		Callback = function(key)
			if typeof(key) == "EnumItem" then
				saveSettings("Interface Minimize Key", key.Name)
				if type(opts.OnMinimizeKey) == "function" then
					pcall(opts.OnMinimizeKey, key)
				elseif window and type(window.SetToggleKey) == "function" then
					window:SetToggleKey(key)
				end
			end
		end,
	})

	function Fn.ResetDefaults()
		syncingTheme = true
		themeDrop:Set("Dark")
		if type(lib.SetTheme) == "function" then
			lib:SetTheme("Dark", false, false)
		end
		if accentPicker and type(lib.GetThemeAccent) == "function" then
			accentPicker:Set(lib:GetThemeAccent("Dark"), true)
		end
		if secondaryPicker and type(lib.GetThemeSecondary) == "function" then
			secondaryPicker:Set(lib:GetThemeSecondary("Dark"), true)
		end
		syncingTheme = false
		saveSettings("Interface Theme", "Dark")

		dualToneToggle:Set(true)
		if type(lib.SetDualToneMode) == "function" then
			lib:SetDualToneMode(true)
		end
		bgImgBox:Set("")
		if type(lib.SetBackgroundImage) == "function" then
			lib:SetBackgroundImage("")
		end
		syncingBg = true
		bgDrop:Set("None")
		syncingBg = false
		if type(lib.SetBackgroundTheme) == "function" then
			lib:SetBackgroundTheme("None")
		end
		patternSlider:Set(65)
		patternScaleSlider:Set(1)
		customBgOpacitySlider:Set(38)
		winOpacitySlider:Set(8)
		cornerDrop:Set("Rounded")
		acrylicToggle:Set(true)
		liquidToggle:Set(true)
		cardStyleDrop:Set("Elevated Glass")
		if type(lib.SetCardStyle) == "function" then
			lib:SetCardStyle("Elevated Glass")
		end
		tabIndStyleDrop:Set("Dual Pill")
		if type(lib.SetTabIndicatorStyle) == "function" then
			lib:SetTabIndicatorStyle("Dual Pill")
		end

		syncingBtn = true
		floatingToggle:Set(true)
		floatingShapeDrop:Set("Circle")
		floatingStyleDrop:Set("Glass Gradient")
		floatingLabelBox:Set("")
		floatingIconDrop:Set(floatingIconOptions[1])
		floatingCustomIconBox:Set("")
		floatingPosDrop:Set("Top Left")
		syncingBtn = false
		if type(lib.SetFloatingButtonLabel) == "function" then
			lib:SetFloatingButtonLabel("")
		end
		if type(lib.SetFloatingButtonShape) == "function" then
			lib:SetFloatingButtonShape("Circle")
		end
		if type(lib.SetFloatingButtonStyle) == "function" then
			lib:SetFloatingButtonStyle("Glass Gradient")
		end
		Fn.SetFloatingIcon(floatingIconOptions[1])
		floatingSizeSlider:Set(40)
		floatingOpacitySlider:Set(8)
		floatingStrokeSlider:Set(2.4)
		floatingLockToggle:Set(true)
		floatingVfxDrop:Set({ "Rotating Gradient Ring", "Glow Halo", "Breathing Pulse", "Click Ripple", "Hover Bounce" })
		if type(lib.SetFloatingButtonPosition) == "function" then
			lib:SetFloatingButtonPosition("Reset Default")
		end

		floatingRingSpeedSlider:Set(92)
		if miniVisToggle then miniVisToggle:Set(false) end
		miniExpandToggle:Set(false)
		miniAlignDrop:Set("Center")
		miniScaleSlider:Set(1)
		miniOpacitySlider:Set(4)
		miniCornerSlider:Set(14)
		miniBorderFlowToggle:Set(true)
		miniSheenToggle:Set(true)
		miniPulseToggle:Set(true)
		if type(lib.SetMiniUiConfig) == "function" then
			lib:SetMiniUiConfig({ Opacity = 4, Scale = 1, CornerRadius = 14, BorderFlow = true, Sheen = true, Pulse = true, TextAlign = "Center", StartExpanded = false })
		end
		watermarkToggle:Set(true)
		if type(lib.SetWatermarkEnabled) == "function" then
			lib:SetWatermarkEnabled(true)
		end
		syncingVfx = true
		vfxPresetDrop:Set("Studio Crisp", true)
		if type(lib.ApplyVfxPreset) == "function" then
			lib:ApplyVfxPreset("Studio Crisp")
		end
		vfxLayersDrop:Set(Core.CurrentUiVfxList(lib), true)
		syncingVfx = false
		motionSpeedDrop:Set("Smooth")
		shadowToggle:Set(true)
		shaderMoodDrop:Set("Default (Off)")
		if type(lib.SetShaderPreset) == "function" then
			lib:SetShaderPreset("Default (Off)")
		end
		worldVfxDrop:Set({ "Bloom Glow" })
		worldStrengthSlider:Set(0)

		langDrop:Set("Auto")
		if type(lib.SetLanguage) == "function" then
			lib:SetLanguage("Auto")
		end
		saveSettings("Interface Language", "Auto")
		iconPackDrop:Set("Lucide")
		if type(lib.SetDefaultIconPack) == "function" then
			lib:SetDefaultIconPack("Lucide")
		end
		fontDrop:Set("FredokaOne")
		textBoostSlider:Set(0)
		winSizeDrop:Set("Standard")
		autoScaleToggle:Set(true)
		scaleSlider:Set(1)
		scrollbarToggle:Set(false)
		if type(lib.SetScrollbarsVisible) == "function" then
			lib:SetScrollbarsVisible(false)
		end
		gameBadgeToggle:Set(true)
		searchBtnToggle:Set(true)
		syncingNotify = true
		notifyStyleDrop:Set("Glass Gradient")
		notifyPosDrop:Set("Bottom Right")
		syncingNotify = false
		if type(lib.SetNotifyStyle) == "function" then
			lib:SetNotifyStyle("Glass Gradient")
		end
		if type(lib.SetNotifyPosition) == "function" then
			lib:SetNotifyPosition("Bottom Right")
		end
		notifyDurationSlider:Set(5)
		notifyWidthSlider:Set(320)
		notifyMaxSlider:Set(5)
		notifyProgressToggle:Set(true)
		notifyHoverPauseToggle:Set(true)
		if type(lib.SetNotifyDuration) == "function" then
			lib:SetNotifyDuration(5)
		end
		if type(lib.SetNotifyWidth) == "function" then
			lib:SetNotifyWidth(320)
		end
		if type(lib.SetMaxNotifications) == "function" then
			lib:SetMaxNotifications(5)
		end
		if type(lib.SetNotifyProgressVisible) == "function" then
			lib:SetNotifyProgressVisible(true)
		end
		if type(lib.SetNotifyPauseOnHover) == "function" then
			lib:SetNotifyPauseOnHover(true)
		end
	end

	return {
		AppearanceTab = appearanceTab,
		ButtonHubTab = buttonHubTab,
		MiniUiTab = miniUiTab,
		EffectsTab = effectsTab,
		LayoutTab = layoutTab,
		ResetDefaults = Fn.ResetDefaults,
	}
end

function InterfaceManager:BuildConfigSection(tab, opts)
	local Fn = {}
	opts = type(opts) == "table" and opts or {}
	local lib = opts.Library or self.Library or DexUI
	local window = opts.Window or self.Window or (lib and lib._Windows and lib._Windows[1])
	if not (lib and tab) then
		return
	end

	local targetTab = tab
	local group = self._SubTabGroups[tab]
	if opts.UseSubTabs ~= false and type(tab.AddSubTab) == "function" and (group or tab._subTabs) then
		if group and group.Configs then
			targetTab = group.Configs
		else
			targetTab = tab:AddSubTab({ Name = "Configs", Icon = "folder-cog" })
			self._SubTabGroups[tab] = group or {}
			self._SubTabGroups[tab].Configs = targetTab
		end
	end

	function Fn.Notify(title, content, kind, key, duration)
		if type(opts.Notify) == "function" then
			pcall(opts.Notify, title, content, kind or "info", { Key = key, Duration = duration })
			return
		end
		if type(lib.Notify) == "function" then
			pcall(function()
				lib:Notify({
					Title = title,
					Content = content,
					Type = kind or "info",
					Key = key,
					Duration = duration or 3.5,
				})
			end)
		end
	end

	targetTab:AddSection({ Text = "Configuration", Icon = "folder-cog" })

	local cfgNameBox = targetTab:AddTextbox({
		Flag = "InterfaceConfigName",
		Text = "Config Name",
		Description = "Profile name to save, overwrite, or delete",
		Icon = "file-text",
		Placeholder = "default",
		Default = "default",
	})

	local initialConfigs = Core.GetConfigNames(lib)
	local cfgListDrop = targetTab:AddDropdown({
		Flag = "InterfaceSavedConfigs",
		Text = "Saved Configs",
		Description = "Select an existing profile on disk",
		Icon = "folder-open",
		Options = initialConfigs,
		Default = initialConfigs[1],
		Callback = function(val)
			if val and val ~= "" then
				cfgNameBox:Set(val)
			end
		end,
	})

	function Fn.ResolveTargetConfigName()
		local typed = Core.Trim(cfgNameBox:Get())
		if typed ~= "" then
			return typed
		end
		local picked = Core.Trim(cfgListDrop:Get())
		if picked ~= "" then
			return picked
		end
		return "default"
	end

	targetTab:AddButton({
		Text = "Save Config",
		Description = "Writes all flags and settings to file",
		Icon = "save",
		Callback = function()
			local name = Fn.ResolveTargetConfigName()
			local ok, err = lib:SaveConfig(name)
			if ok then
				cfgListDrop:SetOptions(Core.GetConfigNames(lib))
				cfgListDrop:Set(name, true)
				Fn.Notify("Configuration", 'Saved profile "' .. name .. '"', "success", "dex_cfg")
			else
				Fn.Notify("Configuration", tostring(err or "Failed to save config"), "error", "dex_cfg")
			end
		end,
	})

	targetTab:AddButton({
		Text = "Load Config",
		Description = "Applies values from the selected profile",
		Icon = "download",
		Callback = function()
			local picked = Core.Trim(cfgListDrop:Get())
			local name = picked ~= "" and picked or Fn.ResolveTargetConfigName()
			local ok, err = lib:LoadConfig(name)
			if ok then
				cfgNameBox:Set(name)
				Fn.Notify("Configuration", 'Loaded profile "' .. name .. '"', "success", "dex_cfg")
			else
				Fn.Notify("Configuration", tostring(err or "Config not found"), "warning", "dex_cfg")
			end
		end,
	})

	targetTab:AddButton({
		Text = "Set as Autoload",
		Description = "Automatically loads the selected profile next launch",
		Icon = "bookmark-check",
		Callback = function()
			local picked = Core.Trim(cfgListDrop:Get())
			local name = picked ~= "" and picked or Fn.ResolveTargetConfigName()
			if type(lib.SetAutoloadConfig) == "function" and lib:SetAutoloadConfig(name) then
				Fn.Notify("Configuration", 'Set "' .. name .. '" as autoload config', "success", "dex_cfg")
			else
				Fn.Notify("Configuration", "Autoload file write unavailable", "warning", "dex_cfg")
			end
		end,
	})

	targetTab:AddButton({
		Text = "Delete Config",
		Description = "Removes the selected profile from disk",
		Icon = "trash-2",
		Callback = function()
			local picked = Core.Trim(cfgListDrop:Get())
			local name = picked ~= "" and picked or Fn.ResolveTargetConfigName()
			lib:Confirm({
				Title = "Delete Config",
				Text = 'Delete saved profile "' .. name .. '"? This cannot be undone.',
				ConfirmText = "Delete",
				CancelText = "Cancel",
				Danger = true,
				Window = window,
				Callback = function(confirmed)
					if not confirmed then
						return
					end
					local ok, err = lib:DeleteConfig(name)
					if ok then
						local nextList = Core.GetConfigNames(lib)
						cfgListDrop:SetOptions(nextList)
						cfgListDrop:Set(nextList[1], true)
						Fn.Notify("Configuration", 'Deleted profile "' .. name .. '"', "info", "dex_cfg")
					else
						Fn.Notify("Configuration", tostring(err or "Could not delete config"), "warning", "dex_cfg")
					end
				end,
			})
		end,
	})

	if type(opts.OnResetDefaults) == "function" then
		targetTab:AddButton({
			Text = "Reset Defaults",
			Description = "Restores theme, button hub, effects, and layout to defaults",
			Icon = "rotate-ccw",
			Callback = function()
				lib:Confirm({
					Title = "Reset Interface Defaults",
					Text = "Restore Ice theme, Topographic background, Balanced VFX, and default Button Hub layout?",
					ConfirmText = "Reset",
					CancelText = "Cancel",
					Danger = true,
					Window = window,
					Callback = function(confirmed)
						if not confirmed then
							return
						end
						opts.OnResetDefaults()
						Fn.Notify("Interface", "Restored default visual settings", "success", "dex_cfg_reset")
					end,
				})
			end,
		})
	end

	if opts.IncludeLog ~= false then
		targetTab:AddSection({ Text = "Activity Log", Icon = "terminal", Collapsed = true })

		local logConsole = targetTab:AddConsole({
			Title = "Session Log",
			Height = 148,
			AutoCapture = true,
		})

		if type(opts.LogLines) == "table" then
			for _, line in opts.LogLines do
				logConsole:Log(tostring(line))
			end
		end

		targetTab:AddButton({
			Text = "Copy Log",
			Description = "Copy recent session log lines to clipboard",
			Icon = "copy",
			Callback = function()
				local text = type(opts.LogLines) == "table" and table.concat(opts.LogLines, "\n") or ""
				if text == "" and logConsole.Instance then
					local out = {}
					for _, d in logConsole.Instance:GetDescendants() do
						if d:IsA("TextLabel") and d.Name == "LogLine" then
							table.insert(out, d.Text)
						end
					end
					text = table.concat(out, "\n")
				end
				local env = type(getgenv) == "function" and select(2, pcall(getgenv)) or _G
				local copyFn = (type(env) == "table" and (rawget(env, "setclipboard") or rawget(env, "toclipboard") or rawget(env, "set_clipboard")))
					or (type(setclipboard) == "function" and setclipboard)
					or (type(toclipboard) == "function" and toclipboard)
					or (type(set_clipboard) == "function" and set_clipboard)
				if type(copyFn) == "function" and text ~= "" and pcall(copyFn, text) then
					Fn.Notify("Activity Log", "Copied log output to clipboard", "success", "dex_log")
				else
					Fn.Notify("Activity Log", "No extra log buffer to copy", "info", "dex_log")
				end
			end,
		})

		targetTab:AddButton({
			Text = "Clear Log",
			Description = "Clear entries shown in the activity console",
			Icon = "eraser",
			Callback = function()
				logConsole:Clear()
				Fn.Notify("Activity Log", "Cleared console buffer", "info", "dex_log")
			end,
		})
	end

	return targetTab
end

function InterfaceManager.Build(E)
	E = type(E) == "table" and E or {}
	local lib = E.Library or InterfaceManager.Library or DexUI
	local window = E.Window or InterfaceManager.Window
	local tab = E.Tab or E.SettingPage
	if not (lib and tab) then
		return
	end
	InterfaceManager:SetLibrary(lib)
	local built = InterfaceManager:BuildInterfaceSection(tab, {
		Library = lib,
		Window = window,
		FloatingButton = E.FloatingButton,
		MiniOverview = E.MiniOverview,
		IsMiniOverviewVisible = E.IsMiniOverviewVisible,
		SetMiniOverviewVisible = E.SetMiniOverviewVisible,
		Settings = E.Settings,
		SaveSettings = E.SaveSettings,
		Notify = E.Notify,
		OnTextBoost = E.OnTextBoost,
		OnMinimizeKey = E.OnMinimizeKey,
		UseSubTabs = E.UseSubTabs,
	})
	InterfaceManager:BuildConfigSection(tab, {
		Library = lib,
		Window = window,
		IncludeLog = E.IncludeLog,
		LogLines = E.LogLines,
		Notify = E.Notify,
		OnResetDefaults = built and built.ResetDefaults,
		UseSubTabs = E.UseSubTabs,
	})
	return built
end

return InterfaceManager
