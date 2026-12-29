local Core = {}
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local ContextActionService = game:GetService("ContextActionService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local IsMobileDevice = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

local DexUI = {}
DexUI.__index = DexUI
DexUI.Version = "1.0.0"
DexUI.Flags = {}
DexUI.Options = DexUI.Flags
DexUI._Windows = {}
DexUI.UseHiddenGui = true

function Core.GetGlobalTable()
	if type(getgenv) == "function" then
		local ok, g = pcall(getgenv)
		if ok and type(g) == "table" then
			return g
		end
	end
	return _G
end

do
	local globalTable = Core.GetGlobalTable()
	local previousUnload = globalTable.__DexUI_Unload
	globalTable.__DexUI_Unload = nil
	if type(previousUnload) == "function" then
		pcall(previousUnload)
	end
end

local Janitor = {}
Janitor.__index = Janitor

function Janitor.new()
	return setmetatable({ _items = {}, _dead = false }, Janitor)
end

function Janitor:Add(item)
	if self._dead then
		if typeof(item) == "RBXScriptConnection" then
			item:Disconnect()
		elseif typeof(item) == "Instance" then
			item:Destroy()
		end
		return item
	end
	table.insert(self._items, item)
	return item
end

function Janitor:Destroy()
	if self._dead then
		return
	end
	self._dead = true
	for i = #self._items, 1, -1 do
		local item = self._items[i]
		self._items[i] = nil
		local t = typeof(item)
		if t == "RBXScriptConnection" then
			pcall(function()
				item:Disconnect()
			end)
		elseif t == "Instance" then
			pcall(function()
				item:Destroy()
			end)
		elseif t == "function" then
			pcall(item)
		elseif t == "table" and type(item.Destroy) == "function" then
			pcall(function()
				item:Destroy()
			end)
		elseif t == "table" and type(item.Disconnect) == "function" then
			pcall(function()
				item:Disconnect()
			end)
		end
	end
end

local IdentityGetter = (function()
	local ok, fn = pcall(function()
		local env = (getgenv and getgenv()) or _G or {}
		return env.getthreadidentity or env.getidentity or env.get_thread_identity or getthreadidentity or getidentity
	end)
	if ok and type(fn) == "function" then
		return fn
	end
	return nil
end)()

local IdentitySetter = (function()
	if type(setthreadidentity) == "function" then
		return setthreadidentity
	end
	local ok, fn = pcall(function()
		local env = (getgenv and getgenv()) or _G or {}
		return env.setthreadidentity or env.set_thread_identity or env.setidentity or set_thread_identity or setidentity
	end)
	if ok and type(fn) == "function" then
		return fn
	end
	return nil
end)()

local ReadInstParent
ReadInstParent = function(Obj)
	return Obj.Parent
end

function Core.RestoreIdentity()
	if not IdentitySetter then
		return
	end
	if IdentityGetter then
		local okId, curId = pcall(IdentityGetter)
		if okId and type(curId) == "number" and curId >= 8 then
			local root = DexUI._Root
			if not root or pcall(ReadInstParent, root) then
				return
			end
			pcall(IdentitySetter, 2)
		end
	end
	pcall(IdentitySetter, 8)
end

Core.SafeSignalFn = function(Fn)
	if type(Fn) ~= "function" then
		return function() end
	end
	return function(...)
		Core.RestoreIdentity()
		return Fn(...)
	end
end

local LayoutQueue = {}
local LayoutQueuedSet = {}
local LayoutFlushScheduled = false

local FlushLayoutQueue
FlushLayoutQueue = function()
	Core.RestoreIdentity()
	local budgetStart = os.clock()
	local idx = 1
	while idx <= #LayoutQueue do
		if DexUI._Unloaded then
			break
		end
		local fn = LayoutQueue[idx]
		LayoutQueue[idx] = false
		if fn then
			LayoutQueuedSet[fn] = nil
			pcall(fn)
		end
		idx += 1
		if idx <= #LayoutQueue and (idx % 16 == 0) and (os.clock() - budgetStart > 0.008) then
			RunService.Heartbeat:Wait()
			if DexUI._Unloaded then
				break
			end
			Core.RestoreIdentity()
			budgetStart = os.clock()
		end
	end
	table.clear(LayoutQueue)
	table.clear(LayoutQueuedSet)
	LayoutFlushScheduled = false
end

function Core.QueueLayout(fn)
	if type(fn) ~= "function" or LayoutQueuedSet[fn] then
		return
	end
	LayoutQueuedSet[fn] = true
	table.insert(LayoutQueue, fn)
	if not LayoutFlushScheduled then
		LayoutFlushScheduled = true
		task.defer(FlushLayoutQueue)
	end
end

function Core.SafeSpawn(fn, ...)
	return task.spawn(function(...)
		Core.RestoreIdentity()
		return fn(...)
	end, ...)
end

function Core.SafeDefer(fn, ...)
	return task.defer(function(...)
		Core.RestoreIdentity()
		return fn(...)
	end, ...)
end

function Core.SafeDelay(seconds, fn, ...)
	return task.delay(seconds, function(...)
		Core.RestoreIdentity()
		return fn(...)
	end, ...)
end

local LibJanitor = Janitor.new()

function Core.MakeSignal()
	local listeners = {}
	return {
		Fire = function(...)
			if #listeners == 0 then
				return
			end
			for _, fn in table.clone(listeners) do
				Core.SafeSpawn(fn, ...)
			end
		end,
		Connect = function(fn)
			table.insert(listeners, fn)
			return {
				Disconnect = function()
					local i = table.find(listeners, fn)
					if i then
						table.remove(listeners, i)
					end
				end,
			}
		end,
		Clear = function()
			table.clear(listeners)
		end,
	}
end

function Core.SafeClamp(value, lo, hi)
	if hi < lo then
		return lo
	end
	return math.clamp(value, lo, hi)
end

function Core.SafeAlpha(value, min, max)
	local range = max - min
	if range == 0 then
		return 0
	end
	return math.clamp((value - min) / range, 0, 1)
end

function Core.SnapToIncrement(raw, min, max, increment)
	if increment <= 0 then
		increment = 1
	end
	local snapped = math.floor((raw - min) / increment + 0.5) * increment + min
	snapped = math.clamp(snapped, min, max)
	local decimals = 0
	local probe = increment
	while decimals < 6 and math.abs(probe - math.floor(probe + 0.5)) > 1e-9 do
		probe = probe * 10
		decimals = decimals + 1
	end
	local factor = 10 ^ decimals
	return math.floor(snapped * factor + (snapped >= 0 and 0.5 or -0.5)) / factor
end

function Core.FormatNumber(v)
	if math.abs(v - math.floor(v + 0.5)) < 1e-9 then
		return tostring(math.floor(v + 0.5))
	end
	return string.format("%.4g", v)
end

local ACRYLIC_DOF_NAME = "DexUI_AcrylicDOF"
local ACRYLIC_DISTANCE = 0.001
local ACRYLIC_TRANSPARENCY = 0.98
local AcrylicDOF = nil
local AcrylicControllers = {}
local CameraConnections = {}
local AcrylicShuttingDown = false

DexUI.Config = {
	Blur = false,
	MaxNotifications = 5,
	LiquidGlass = false,
	DualToneEnabled = false,
	ShowScrollbars = false,
	DefaultIconPack = "Lucide",
	BackgroundTheme = "None",
	PatternOpacity = 0.65,
	PatternScale = 1,
	WindowOpacity = 0.08,
	CustomBgImage = "",
	CustomBgOpacity = 0.38,
	CornerStyle = "Rounded",
	CardStyle = "Elevated Glass",
	TabIndicatorStyle = "Dual Pill",
	MotionSpeed = "Smooth",
	MotionSpeedMultiplier = 1,
	WindowShadowVisible = true,
	ShowGameBadge = true,
	ShowSearchButton = true,
	WatermarkEnabled = true,
	VfxEnabled = true,
	VfxBorderSweep = true,
	VfxSheen = true,
	VfxParticles = false,
	VfxBokeh = false,
	VfxGlow = true,
	VfxTitleShimmer = false,
	VfxRipples = true,
	WorldVfxEnabled = false,
	WorldBloom = 0.35,
	WorldBlur = 0,
	WorldRays = 0,
	WorldColorBoost = 0,
	WorldDOF = 0,
	WorldAtmosphere = 0,
	WorldShaderPreset = "Default (Off)",
	NotifyPosition = "Bottom Right",
	NotifyStyle = "Clean",
	NotifyDuration = 5,
	NotifyWidth = 320,
	NotifyShowProgress = true,
	NotifyPauseOnHover = true,
	FloatingButtonSize = 40,
	FloatingShape = "Circle",
	FloatingStyle = "Glass Gradient",
	FloatingOpacity = 0.08,
	FloatingStrokeThickness = 2.4,
	FloatingLocked = true,
	FloatingVfxFloat = false,
	FloatingVfxRingSpin = true,
	FloatingVfxPulse = true,
	FloatingVfxHalo = true,
	FloatingRingSpeed = 92,
	FloatingLabel = "",
	MiniUiOpacity = 0.04,
	MiniUiScale = 1,
	MiniUiCornerRadius = 14,
	MiniUiBorderFlow = true,
	MiniUiSheen = true,
	MiniUiPulse = true,
	MiniUiTextAlign = "Center",
	MiniUiStartExpanded = false,
	FontName = "FredokaOne",
	TextSizeOffset = 0,
	WindowSizePreset = "Standard",
}

function Core.DisconnectCameraSignals()
	for i = #CameraConnections, 1, -1 do
		CameraConnections[i]:Disconnect()
		CameraConnections[i] = nil
	end
end

function Core.EnsureAcrylicDOF()
	if AcrylicDOF and AcrylicDOF.Parent then
		return AcrylicDOF
	end
	local stale = Lighting:FindFirstChild(ACRYLIC_DOF_NAME)
	if stale then
		stale:Destroy()
	end

	local dof = Instance.new("DepthOfFieldEffect")
	dof.Name = ACRYLIC_DOF_NAME
	dof.FarIntensity = 0
	dof.FocusDistance = 0.05
	dof.InFocusRadius = 0.1
	dof.NearIntensity = 1
	dof.Enabled = false
	dof.Parent = Lighting
	AcrylicDOF = dof
	LibJanitor:Add(dof)
	return dof
end

local BindAcrylicRender
local UnbindAcrylicRender
function Core.RefreshAcrylicEffect()
	if AcrylicShuttingDown then
		return
	end
	local dof = Core.EnsureAcrylicDOF()
	local active = false
	if DexUI.Config.Blur ~= false then
		for index = 1, #AcrylicControllers do
			if AcrylicControllers[index]._vis then
				active = true
				break
			end
		end
	end
	if dof.Enabled ~= active then
		dof.Enabled = active
	end
	if active then
		if BindAcrylicRender then
			BindAcrylicRender()
		end
	elseif UnbindAcrylicRender then
		UnbindAcrylicRender()
	end
end

function Core.HasVisibleAcrylic()
	for index = 1, #AcrylicControllers do
		if AcrylicControllers[index]._vis then
			return true
		end
	end
	return false
end

function Core.UpdateAllAcrylic()
	for index = #AcrylicControllers, 1, -1 do
		local controller = AcrylicControllers[index]
		if controller.Destroyed then
			table.remove(AcrylicControllers, index)
		else
			controller:Update()
		end
	end
end

local ACRYLIC_RENDER_KEY = "DexUI_AcrylicFollow"
local AcrylicBound = false

UnbindAcrylicRender = function()
	if not AcrylicBound then
		return
	end
	AcrylicBound = false
	pcall(function()
		RunService:UnbindFromRenderStep(ACRYLIC_RENDER_KEY)
	end)
end

BindAcrylicRender = function()
	if AcrylicBound or AcrylicShuttingDown then
		return
	end
	AcrylicBound = true

	RunService:BindToRenderStep(ACRYLIC_RENDER_KEY, Enum.RenderPriority.Camera.Value + 1, function()
		if DexUI.Config.Blur == false or not Core.HasVisibleAcrylic() then
			return
		end
		Core.UpdateAllAcrylic()
	end)
end

function Core.BindAcrylicCamera(camera)
	Core.DisconnectCameraSignals()
	if not camera then
		UnbindAcrylicRender()
		return
	end

	table.insert(CameraConnections, camera:GetPropertyChangedSignal("ViewportSize"):Connect(Core.SafeSignalFn(Core.UpdateAllAcrylic)))
	Core.UpdateAllAcrylic()
	Core.RefreshAcrylicEffect()
end

function Core.CreateWindowAcrylic(guiObject)
	local folder = Instance.new("Folder")
	folder.Name = "DexUI_AcrylicWindow"

	local part = Instance.new("Part")
	part.Name = "Glass"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Locked = true
	part.Material = Enum.Material.Glass
	part.Color = Color3.new(0, 0, 0)
	part.Reflectance = 0
	part.Size = Vector3.new(1, 1, 0.001)
	part.Transparency = 1
	part.Parent = folder

	local mesh = Instance.new("SpecialMesh")
	mesh.Name = "AcrylicMesh"
	mesh.MeshType = Enum.MeshType.Brick
	mesh.Offset = Vector3.new(0, 0, -0.000001)
	mesh.Scale = Vector3.new(1, 1, 0.001)
	mesh.Parent = part

	local controller = {
		Gui = guiObject,
		Folder = folder,
		Part = part,
		Mesh = mesh,
		Connections = {},
		Destroyed = false,
	}

	function controller:Update()
		local Fn = {}
		if self.Destroyed then
			return
		end
		local camera = workspace.CurrentCamera
		local gui = self.Gui
		if not camera or not gui or not gui.Parent then
			if self._vis ~= false then
				self._vis = false
				self.Part.Transparency = 1
				Core.RefreshAcrylicEffect()
			end
			return
		end

		if self.Folder.Parent ~= camera then
			self.Folder.Parent = camera
		end

		local size = gui.AbsoluteSize
		local visible = DexUI.Config.Blur ~= false
			and (tonumber(DexUI.Config.WindowOpacity) or 0) >= 0.1
			and gui.Visible
			and size.X > 2
			and size.Y > 2
		visible = visible and true or false
		if self._vis ~= visible then
			self._vis = visible
			self.Part.Transparency = visible and ACRYLIC_TRANSPARENCY or 1
			Core.RefreshAcrylicEffect()
		end
		if not visible then
			return
		end

		local camCF = camera:GetRenderCFrame()
		local pos = gui.AbsolutePosition
		local fov = camera.FieldOfView
		if self._cCF == camCF and self._cFov == fov and self._cPos == pos and self._cSize == size then
			return
		end
		self._cCF, self._cFov, self._cPos, self._cSize = camCF, fov, pos, size

		local edgeInset = math.clamp(camera.ViewportSize.Y * 0.012, 8, 18)
		local position = gui.AbsolutePosition + Vector2.new(edgeInset, edgeInset)
		local panelSize = Vector2.new(math.max(1, size.X - edgeInset * 2), math.max(1, size.Y - edgeInset * 2))

		function Fn.ScreenToWorld(point)
			local ray = camera:ScreenPointToRay(point.X, point.Y)
			return ray.Origin + ray.Direction * ACRYLIC_DISTANCE
		end

		local topLeft3D = Fn.ScreenToWorld(position)
		local topRight3D = Fn.ScreenToWorld(position + Vector2.new(panelSize.X, 0))
		local bottomRight3D = Fn.ScreenToWorld(position + panelSize)
		local width = (topRight3D - topLeft3D).Magnitude
		local height = (bottomRight3D - topRight3D).Magnitude
		local renderCFrame = camCF

		self.Part.CFrame = CFrame.fromMatrix(
			(topLeft3D + bottomRight3D) / 2,
			renderCFrame.XVector,
			renderCFrame.YVector,
			renderCFrame.ZVector
		)
		self.Mesh.Scale = Vector3.new(width, height, 0.001)
	end

	function controller:Destroy()
		if self.Destroyed then
			return
		end
		self.Destroyed = true
		for _, connection in self.Connections do
			connection:Disconnect()
		end
		table.clear(self.Connections)
		local index = table.find(AcrylicControllers, self)
		if index then
			table.remove(AcrylicControllers, index)
		end
		if self.Folder then
			self.Folder:Destroy()
		end
		Core.RefreshAcrylicEffect()
	end

	for _, property in { "AbsolutePosition", "AbsoluteSize", "Visible" } do
		table.insert(
			controller.Connections,
			guiObject:GetPropertyChangedSignal(property):Connect(Core.SafeSignalFn(function()
				controller:Update()
			end))
		)
	end
	table.insert(
		controller.Connections,
		guiObject.AncestryChanged:Connect(Core.SafeSignalFn(function()
			if not guiObject.Parent then
				controller:Destroy()
			end
		end))
	)

	table.insert(AcrylicControllers, controller)
	Core.RefreshAcrylicEffect()
	controller:Update()
	return controller
end

Core.BindAcrylicCamera(workspace.CurrentCamera)
LibJanitor:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(Core.SafeSignalFn(function()
	Core.BindAcrylicCamera(workspace.CurrentCamera)
end)))
LibJanitor:Add(function()
	Core.DisconnectCameraSignals()
end)

function DexUI:SetBlurEnabled(enabled)
	DexUI.Config.Blur = enabled and true or false
	if DexUI.Config.Blur then
		Core.BindAcrylicCamera(workspace.CurrentCamera)
	else
		Core.StopAcrylicRender()
	end
	Core.UpdateAllAcrylic()
	Core.RefreshAcrylicEffect()
end

function Core.StopAcrylicRender()
	UnbindAcrylicRender()
	Core.DisconnectCameraSignals()
end

function Core.DestroyAllAcrylicControllers()
	Core.StopAcrylicRender()
	for index = #AcrylicControllers, 1, -1 do
		AcrylicControllers[index]:Destroy()
	end
	table.clear(AcrylicControllers)
end

local ASSETS_FOLDER = "DexUI/Assets"

function Core.hasFn(name)
	local env = Core.GetGlobalTable()
	if type(env) == "table" then
		local okEnv, v = pcall(function()
			local r = rawget(env, name)
			if r ~= nil then
				return r
			end
			return env[name]
		end)
		if okEnv and type(v) == "function" then
			return v
		end
	end
	local okG, vg = pcall(function()
		return rawget(_G, name) or _G[name]
	end)
	if okG and type(vg) == "function" then
		return vg
	end
	return nil
end

function Core.ResolveRequestFn()
	local env = Core.GetGlobalTable()
	local fn = (type(env) == "table" and (rawget(env, "ExploitReq") or rawget(env, "request") or rawget(env, "http_request") or rawget(env, "httprequest")))
		or (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (type(httprequest) == "function" and httprequest)
		or (type(http) == "table" and type(http.request) == "function" and http.request)
	return type(fn) == "function" and fn or nil
end

function Core.HttpGet(url)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return true, body
	end
	ok, body = pcall(function()
		return game:HttpGetAsync(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return true, body
	end
	local reqFn = Core.ResolveRequestFn()
	if reqFn then
		local okReq, res = pcall(reqFn, { Url = url, Method = "GET" })
		if okReq and type(res) == "table" and type(res.Body) == "string" and res.Success ~= false then
			local st = tonumber(res.StatusCode)
			if not st or (st >= 200 and st < 300) then
				return true, res.Body
			end
		elseif okReq and type(res) == "string" and #res > 0 then
			return true, res
		end
	end
	return false, nil
end

function Core.LoadChunk(code)
	if type(code) ~= "string" then
		return nil
	end
	local loader = Core.hasFn("loadstring")
		or (type(loadstring) == "function" and loadstring)
		or Core.hasFn("load")
		or (type(load) == "function" and load)
	if type(loader) ~= "function" then
		return nil
	end
	local okFn, chunk = pcall(loader, code)
	if okFn and type(chunk) == "function" then
		return chunk
	end
	return nil
end

function Core.CopyClipboard(text)
	local copyFn = Core.hasFn("setclipboard") or Core.hasFn("toclipboard") or Core.hasFn("set_clipboard")
	if type(copyFn) ~= "function" then
		return false
	end
	return pcall(copyFn, tostring(text))
end

local fn_isfolder = Core.hasFn("isfolder")
local fn_makefolder = Core.hasFn("makefolder")
local fn_isfile = Core.hasFn("isfile")
local fn_writefile = Core.hasFn("writefile")
local fn_readfile = Core.hasFn("readfile")
local fn_delfile = Core.hasFn("delfile")
local fn_listfiles = Core.hasFn("listfiles")
local fn_customasset = Core.hasFn("getcustomasset")

function Core.EnsureAssetsFolder()
	if not (fn_isfolder and fn_makefolder) then
		return false
	end
	local ok = pcall(function()
		if not fn_isfolder("DexUI") then
			fn_makefolder("DexUI")
		end
		if not fn_isfolder(ASSETS_FOLDER) then
			fn_makefolder(ASSETS_FOLDER)
		end
	end)
	return ok
end

local RunCountPath = "DexUI/RunCount.txt"

function Core.BumpRunCount()
	local count = 1
	if fn_isfile and fn_readfile and fn_isfile(RunCountPath) then
		local ok, data = pcall(fn_readfile, RunCountPath)
		local n = ok and tonumber(data)
		if n then
			count = math.floor(n) + 1
		end
	end
	if fn_writefile then
		Core.EnsureAssetsFolder()
		pcall(fn_writefile, RunCountPath, tostring(count))
	end
	return count
end

function Core.GetExecutorName()
	local idFn = Core.hasFn("identifyexecutor") or Core.hasFn("getexecutorname")
	if type(idFn) == "function" then
		local ok, name, version = pcall(idFn)
		if ok and name and name ~= "" then
			return version and version ~= "" and (tostring(name) .. " " .. tostring(version)) or tostring(name)
		end
	end
	return "Unknown"
end

function Core.FormatClock(minutesAfterMidnight)
	minutesAfterMidnight = minutesAfterMidnight or 0
	local h = math.floor(minutesAfterMidnight / 60) % 24
	local m = math.floor(minutesAfterMidnight % 60)
	local suffix = h >= 12 and "PM" or "AM"
	local h12 = h % 12
	if h12 == 0 then
		h12 = 12
	end
	return string.format("%02d:%02d %s", h12, m, suffix)
end

function Core.LooksLikeFontFile(data)
	if type(data) ~= "string" or #data < 4096 then
		return false
	end
	local sig = string.sub(data, 1, 4)
	return sig == "\0\1\0\0" or sig == "OTTO" or sig == "true" or sig == "ttcf" or sig == "wOFF" or sig == "wOF2"
end

function Core.DownloadFontFile(path, url)
	if not (fn_isfile and fn_writefile) then
		return false
	end

	local cached = nil
	if fn_isfile(path) and fn_readfile then
		local ok, data = pcall(fn_readfile, path)
		if ok and Core.LooksLikeFontFile(data) then
			return true
		end
		cached = ok and data or nil
	end

	if cached ~= nil and fn_delfile then
		pcall(fn_delfile, path)
	end

	local ok, body = Core.HttpGet(url)
	if not ok or not Core.LooksLikeFontFile(body) then
		return false
	end

	local wrote = pcall(fn_writefile, path, body)
	return wrote
end

function Core.LoadCustomFigtree()
	if not (fn_customasset and fn_writefile) then
		return nil
	end

	local okFolder = Core.EnsureAssetsFolder()
	if not okFolder then
		return nil
	end

	local base = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/fonts/"
	local semiPath = ASSETS_FOLDER .. "/Figtree-SemiBold.ttf"
	local regPath = ASSETS_FOLDER .. "/Figtree-Medium.ttf"
	if not (fn_isfile and fn_isfile(semiPath)) then
		Core.SafeSpawn(function()
			Core.DownloadFontFile(semiPath, base .. "Figtree-SemiBold.ttf")
			Core.DownloadFontFile(regPath, base .. "Figtree-Medium.ttf")
		end)
		return nil
	end
	if not (fn_isfile and fn_isfile(regPath)) then
		regPath = semiPath
	end

	local result = nil
	pcall(function()
		local family = {
			name = "Figtree",
			faces = {
				{ name = "Regular", weight = 400, style = "normal", assetId = fn_customasset(regPath) },
				{ name = "SemiBold", weight = 600, style = "normal", assetId = fn_customasset(semiPath) },
			},
		}
		local familyPath = ASSETS_FOLDER .. "/Figtree.font"
		fn_writefile(familyPath, HttpService:JSONEncode(family))

		local asset = fn_customasset(familyPath)
		result = {
			Regular = Font.new(asset, Enum.FontWeight.Regular, Enum.FontStyle.Normal),
			SemiBold = Font.new(asset, Enum.FontWeight.SemiBold, Enum.FontStyle.Normal),
		}
	end)

	return result
end

function Core.LoadFonts()
	local fredoka = Font.fromEnum(Enum.Font.FredokaOne)
	return {
		Regular = fredoka,
		SemiBold = fredoka,
	}
end

local Fonts = Core.LoadFonts()

DexUI.Theme = {
	Background = Color3.fromRGB(10, 11, 13),
	Surface = Color3.fromRGB(20, 23, 27),
	Text = Color3.fromRGB(236, 236, 238),
	TextDim = Color3.fromRGB(161, 167, 176),
	Accent = Color3.fromRGB(173, 245, 255),
	AccentDeep = Color3.fromRGB(20, 35, 42),
	Glow = Color3.fromRGB(127, 203, 216),
	Danger = Color3.fromRGB(240, 120, 143),

	Font = Fonts.SemiBold,
	FontRegular = Fonts.Regular,

	MeasureFont = Enum.Font.FredokaOne,

	CornerRadius = 10,
	CornerRadiusSm = 8,
	Margin = 14,
	AnimFast = 0.15,
	AnimSlow = 0.32,
}

DexUI.Status = {
	info = Color3.fromRGB(127, 203, 216),
	success = Color3.fromRGB(87, 211, 160),
	warning = Color3.fromRGB(240, 194, 100),
	error = Color3.fromRGB(240, 120, 143),
}

function DexUI.Tone(kind)
	local theme = DexUI.Theme
	if kind == "Well" then
		return theme.Background:Lerp(theme.Surface, 0.5)
	elseif kind == "Line" then
		return theme.Surface:Lerp(theme.Text, 0.052)
	elseif kind == "Line2" then
		return theme.Surface:Lerp(theme.Text, 0.115)
	elseif kind == "Track" then
		return theme.Surface:Lerp(theme.Text, 0.105)
	elseif kind == "Faint" then
		return theme.TextDim:Lerp(theme.Background, 0.25)
	end
	return theme.Surface
end

local THEME_BASES = {
	IceSlate = {
		Background = Color3.fromRGB(9, 13, 21),
		Surface = Color3.fromRGB(15, 22, 34),
		Text = Color3.fromRGB(242, 247, 255),
		TextDim = Color3.fromRGB(143, 168, 200),
	},
	Night = {
		Background = Color3.fromRGB(6, 7, 8),
		Surface = Color3.fromRGB(13, 17, 16),
		Text = Color3.fromRGB(246, 250, 248),
		TextDim = Color3.fromRGB(148, 164, 156),
	},
	Dark = {
		Background = Color3.fromRGB(10, 11, 13),
		Surface = Color3.fromRGB(20, 23, 27),
		Text = Color3.fromRGB(236, 236, 238),
		TextDim = Color3.fromRGB(161, 167, 176),
	},
	Darker = {
		Background = Color3.fromRGB(8, 8, 9),
		Surface = Color3.fromRGB(15, 15, 17),
		Text = Color3.fromRGB(236, 236, 240),
		TextDim = Color3.fromRGB(132, 132, 140),
	},
	Slate = {
		Background = Color3.fromRGB(18, 20, 25),
		Surface = Color3.fromRGB(26, 29, 36),
		Text = Color3.fromRGB(232, 236, 244),
		TextDim = Color3.fromRGB(140, 148, 162),
	},
	Obsidian = {
		Background = Color3.fromRGB(4, 4, 5),
		Surface = Color3.fromRGB(11, 11, 13),
		Text = Color3.fromRGB(240, 240, 244),
		TextDim = Color3.fromRGB(128, 128, 136),
	},
	Mocha = {
		Background = Color3.fromRGB(22, 18, 17),
		Surface = Color3.fromRGB(32, 26, 25),
		Text = Color3.fromRGB(240, 232, 226),
		TextDim = Color3.fromRGB(160, 148, 142),
	},
	Nord = {
		Background = Color3.fromRGB(24, 28, 36),
		Surface = Color3.fromRGB(34, 40, 52),
		Text = Color3.fromRGB(230, 236, 246),
		TextDim = Color3.fromRGB(144, 156, 176),
	},
	Navy = {
		Background = Color3.fromRGB(9, 14, 28),
		Surface = Color3.fromRGB(16, 23, 42),
		Text = Color3.fromRGB(232, 238, 252),
		TextDim = Color3.fromRGB(132, 148, 180),
	},
	Plum = {
		Background = Color3.fromRGB(20, 15, 26),
		Surface = Color3.fromRGB(30, 23, 38),
		Text = Color3.fromRGB(240, 234, 248),
		TextDim = Color3.fromRGB(154, 142, 170),
	},
	Moss = {
		Background = Color3.fromRGB(14, 20, 16),
		Surface = Color3.fromRGB(21, 30, 24),
		Text = Color3.fromRGB(232, 242, 234),
		TextDim = Color3.fromRGB(138, 158, 144),
	},
}

local THEME_ACCENTS = {
	{ "Dark", "Dark", Color3.fromRGB(173, 245, 255), Color3.fromRGB(127, 203, 216) },
	{ "Ice", "IceSlate", Color3.fromRGB(76, 198, 255), Color3.fromRGB(112, 245, 206) },
	{ "Sky", "Darker", Color3.fromRGB(78, 168, 255), Color3.fromRGB(168, 134, 255) },
	{ "Aqua", "Darker", Color3.fromRGB(36, 226, 224), Color3.fromRGB(92, 152, 255) },
	{ "Aquamarine", "Navy", Color3.fromRGB(82, 240, 188), Color3.fromRGB(84, 192, 255) },
	{ "Cyan", "Obsidian", Color3.fromRGB(24, 222, 248), Color3.fromRGB(168, 118, 255) },
	{ "Azure", "Slate", Color3.fromRGB(48, 154, 255), Color3.fromRGB(110, 238, 224) },
	{ "Cerulean", "Navy", Color3.fromRGB(58, 192, 234), Color3.fromRGB(142, 132, 255) },
	{ "Cobalt", "Slate", Color3.fromRGB(76, 122, 255), Color3.fromRGB(242, 112, 186) },
	{ "Sapphire", "Navy", Color3.fromRGB(64, 146, 255), Color3.fromRGB(62, 232, 212) },
	{ "Midnight", "Slate", Color3.fromRGB(98, 142, 255), Color3.fromRGB(206, 140, 255) },
	{ "Indigo", "Darker", Color3.fromRGB(114, 124, 255), Color3.fromRGB(244, 110, 216) },
	{ "Lavender", "Plum", Color3.fromRGB(178, 154, 255), Color3.fromRGB(118, 226, 255) },
	{ "Violet", "Darker", Color3.fromRGB(154, 96, 255), Color3.fromRGB(255, 118, 214) },
	{ "Amethyst", "Darker", Color3.fromRGB(166, 108, 255), Color3.fromRGB(90, 214, 255) },
	{ "Orchid", "Plum", Color3.fromRGB(210, 134, 252), Color3.fromRGB(122, 224, 244) },
	{ "Magenta", "Darker", Color3.fromRGB(255, 68, 184), Color3.fromRGB(66, 224, 255) },
	{ "Fuchsia", "Obsidian", Color3.fromRGB(255, 62, 158), Color3.fromRGB(158, 124, 255) },
	{ "Rose", "Darker", Color3.fromRGB(255, 104, 156), Color3.fromRGB(174, 136, 255) },
	{ "Pink", "Plum", Color3.fromRGB(255, 132, 206), Color3.fromRGB(118, 216, 255) },
	{ "Blossom", "Dark", Color3.fromRGB(255, 156, 192), Color3.fromRGB(182, 158, 255) },
	{ "Crimson", "Darker", Color3.fromRGB(246, 76, 98), Color3.fromRGB(255, 174, 78) },
	{ "Ruby", "Darker", Color3.fromRGB(228, 52, 92), Color3.fromRGB(255, 148, 184) },
	{ "Cherry", "Obsidian", Color3.fromRGB(236, 54, 106), Color3.fromRGB(196, 94, 255) },
	{ "Coral", "Dark", Color3.fromRGB(255, 112, 92), Color3.fromRGB(255, 204, 88) },
	{ "Peach", "Dark", Color3.fromRGB(255, 172, 132), Color3.fromRGB(255, 118, 174) },
	{ "Tangerine", "Darker", Color3.fromRGB(255, 138, 36), Color3.fromRGB(255, 96, 164) },
	{ "Amber", "Darker", Color3.fromRGB(255, 178, 68), Color3.fromRGB(255, 116, 96) },
	{ "Vermilion", "Dark", Color3.fromRGB(255, 112, 68), Color3.fromRGB(255, 204, 112) },
	{ "Gold", "Dark", Color3.fromRGB(248, 196, 76), Color3.fromRGB(255, 114, 132) },
	{ "Lemon", "Dark", Color3.fromRGB(242, 224, 82), Color3.fromRGB(98, 238, 184) },
	{ "Chartreuse", "Obsidian", Color3.fromRGB(128, 245, 72), Color3.fromRGB(64, 226, 242) },
	{ "Lime", "Darker", Color3.fromRGB(166, 232, 86), Color3.fromRGB(82, 236, 214) },
	{ "Sage", "Moss", Color3.fromRGB(154, 212, 126), Color3.fromRGB(112, 224, 218) },
	{ "Emerald", "Night", Color3.fromRGB(44, 222, 136), Color3.fromRGB(62, 214, 248) },
	{ "Jade", "Darker", Color3.fromRGB(30, 202, 146), Color3.fromRGB(86, 178, 255) },
	{ "Mint", "Slate", Color3.fromRGB(72, 240, 188), Color3.fromRGB(76, 188, 255) },
	{ "Teal", "Slate", Color3.fromRGB(56, 214, 198), Color3.fromRGB(124, 152, 255) },
	{ "Turquoise", "Slate", Color3.fromRGB(64, 226, 214), Color3.fromRGB(142, 186, 255) },
	{ "Silver", "Darker", Color3.fromRGB(196, 206, 222), Color3.fromRGB(116, 196, 255) },
	{ "Steel", "Nord", Color3.fromRGB(122, 176, 242), Color3.fromRGB(122, 234, 212) },
	{ "Slate", "Slate", Color3.fromRGB(148, 168, 202), Color3.fromRGB(164, 218, 244) },
	{ "White", "Dark", Color3.fromRGB(238, 244, 255), Color3.fromRGB(118, 208, 255) },
	{ "Mocha", "Mocha", Color3.fromRGB(240, 184, 118), Color3.fromRGB(242, 134, 138) },
	{ "Aurora Neon", "Darker", Color3.fromRGB(46, 224, 255), Color3.fromRGB(82, 248, 168) },
	{ "Cyber Sunset", "Obsidian", Color3.fromRGB(255, 62, 168), Color3.fromRGB(255, 178, 62) },
	{ "Tokyo Night", "Navy", Color3.fromRGB(144, 118, 255), Color3.fromRGB(255, 108, 188) },
	{ "Nordic Ice", "Nord", Color3.fromRGB(114, 186, 246), Color3.fromRGB(148, 242, 220) },
	{ "Royal Velvet", "Plum", Color3.fromRGB(168, 92, 255), Color3.fromRGB(255, 206, 122) },
	{ "Oceanic Teal", "Navy", Color3.fromRGB(34, 206, 214), Color3.fromRGB(74, 146, 255) },
	{ "Sakura Dusk", "Plum", Color3.fromRGB(255, 142, 198), Color3.fromRGB(146, 176, 255) },
	{ "Solar Flare", "Obsidian", Color3.fromRGB(255, 118, 42), Color3.fromRGB(255, 224, 92) },
	{ "Forest Mint", "Moss", Color3.fromRGB(92, 226, 142), Color3.fromRGB(88, 228, 218) },
	{ "Espresso Gold", "Mocha", Color3.fromRGB(244, 198, 112), Color3.fromRGB(236, 140, 112) },
}

DexUI.Themes = {}

for _, entry in THEME_ACCENTS do
	local name, baseName, accent, partner = entry[1], entry[2], entry[3], entry[4]
	local base = THEME_BASES[baseName]
	local glass = Color3.new(accent.R * 0.16 + 0.84, accent.G * 0.16 + 0.84, accent.B * 0.16 + 0.84)
	DexUI.Themes[name] = {
		Background = base.Background,
		Surface = base.Surface,
		Text = base.Text,
		TextDim = base.TextDim,
		Accent = accent,
		AccentDeep = base.Background:Lerp(accent, 0.24),
		Glow = partner or accent:Lerp(Color3.new(1, 1, 1), 0.35),
		Glass = glass,
		Danger = Color3.fromRGB(240, 120, 143),
	}
end

for key, value in DexUI.Themes.Dark do
	DexUI.Theme[key] = value
end
DexUI.ThemeName = "Dark"

local Z = {
	Glass = 0,
	Window = 1,
	Content = 2,
	Backdrop = 390,
	Popup = 400,
	PopupTop = 410,
	Toast = 600,
	Modal = 800,
	ModalTop = 810,
}

local MOTION = {
	Instant = 0.08,
	Fast = 0.12,
	Normal = 0.18,
	Slow = 0.26,
	Surface = 0.32,
	Style = Enum.EasingStyle.Quint,
	Direction = Enum.EasingDirection.Out,
	EnterStyle = Enum.EasingStyle.Back,
	ExitStyle = Enum.EasingStyle.Quad,
}

local ActiveTweens = setmetatable({}, { __mode = "k" })

function Core.Tween(instance, props, duration, style, direction)
	Core.RestoreIdentity()
	local owned = ActiveTweens[instance]
	if not owned then
		owned = {}
		ActiveTweens[instance] = owned
	end

	for property in props do
		local previous = owned[property]
		if previous then
			if previous.PlaybackState == Enum.PlaybackState.Playing then
				pcall(previous.Cancel, previous)
			end
			owned[property] = nil
		end
	end

	local t = TweenService:Create(
		instance,
		TweenInfo.new(
			math.max((duration or 0.25) * (DexUI.Config.MotionSpeedMultiplier or 1), 0),
			style or Enum.EasingStyle.Quint,
			direction or Enum.EasingDirection.Out
		),
		props
	)

	for property in props do
		owned[property] = t
	end

	t.Completed:Once(Core.SafeSignalFn(function()
		for property, tween in owned do
			if tween == t then
				owned[property] = nil
			end
		end
	end))

	t:Play()
	return t
end

local THEME_KEYS = { "Background", "Surface", "Text", "TextDim", "Accent", "AccentDeep", "Glow", "Glass", "Danger" }
local THEME_PROPS = {
	BackgroundColor3 = true,
	TextColor3 = true,
	PlaceholderColor3 = true,
	ImageColor3 = true,
	Color = true,
	TextStrokeColor3 = true,
}

local ROLE_ATTR = "DexUIRole"

local ApplyLiquidGlassRef

local RoleRegistry = setmetatable({}, { __mode = "k" })

local PropRegistry = {}
local TreeDirty = true

function Core.Role(instance, role)
	if instance then
		instance:SetAttribute(ROLE_ATTR, role)
		RoleRegistry[instance] = role

		if role == "Glass" and DexUI.Config.LiquidGlass and ApplyLiquidGlassRef then
			pcall(ApplyLiquidGlassRef, instance, true)
		end
	end
	return instance
end

function Core.PaintRole(instance, role)
	local color = DexUI.Theme[role]
	if not color then
		return
	end
	if instance:IsA("UIStroke") then
		instance.Color = color
	elseif instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		instance.TextColor3 = color
	elseif instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		instance.ImageColor3 = color
	elseif instance:IsA("GuiObject") then
		instance.BackgroundColor3 = color
	end
end

function Core.SameColor(a, b)
	if typeof(a) ~= "Color3" or typeof(b) ~= "Color3" then
		return false
	end
	return math.abs(a.R - b.R) < 0.004 and math.abs(a.G - b.G) < 0.004 and math.abs(a.B - b.B) < 0.004
end

DexUI.ThemeChanged = Core.MakeSignal()
DexUI.OnUnload = Core.MakeSignal()
DexUI.Unloaded = false

function DexUI:GetThemeNames()
	local names = {}
	for name in DexUI.Themes do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

function DexUI:ApplyPalette(palette, instant)
	if type(palette) ~= "table" then
		return false, "palette must be a table"
	end

	local old = {}
	for _, key in THEME_KEYS do
		old[key] = DexUI.Theme[key]
	end

	local resolved = {}
	for key, val in palette do
		resolved[key] = val
	end
	if typeof(resolved.Accent) == "Color3" then
		local baseBg = typeof(resolved.Background) == "Color3" and resolved.Background or DexUI.Theme.Background
		if typeof(resolved.AccentDeep) ~= "Color3" then
			resolved.AccentDeep = baseBg:Lerp(resolved.Accent, 0.24)
		end
		if typeof(resolved.Glow) ~= "Color3" then
			if typeof(DexUI.SecondaryOverride) == "Color3" then
				resolved.Glow = DexUI.SecondaryOverride
			else
				local h, s, v = resolved.Accent:ToHSV()
				resolved.Glow = Color3.fromHSV((h + 0.11) % 1, math.clamp(s * 0.88, 0.32, 1), math.max(v, 0.86))
			end
		end
		if typeof(resolved.Glass) ~= "Color3" then
			local a = resolved.Accent
			resolved.Glass = Color3.new(a.R * 0.16 + 0.84, a.G * 0.16 + 0.84, a.B * 0.16 + 0.84)
		end
	end

	local changed = {}
	for _, key in THEME_KEYS do
		local newColor = resolved[key]
		if typeof(newColor) == "Color3" and not Core.SameColor(newColor, old[key]) then
			table.insert(changed, { key = key, from = old[key], to = newColor })
			DexUI.Theme[key] = newColor
		end
	end

	if #changed == 0 then
		return true
	end

	local root = DexUI._Root
	if root then
		local Fn = {}
		local duration = instant and 0 or 0.22
		local IMAGE_SAFE_KEYS = { Text = true, TextDim = true, Accent = true, Danger = true }

		local changeMap = {}
		function Fn.ColorKey(c)
			return math.round(c.R * 255) * 65536 + math.round(c.G * 255) * 256 + math.round(c.B * 255)
		end
		for _, entry in changed do
			changeMap[Fn.ColorKey(entry.from)] = entry
		end

		function Fn.remap(inst, prop)
			local current = inst[prop]
			if typeof(current) ~= "Color3" then
				return
			end
			local entry = changeMap[Fn.ColorKey(current)]
			if not entry then
				return
			end
			if inst:GetAttribute("DexUINoTheme") then
				return
			end

			if RoleRegistry[inst] then
				return
			end

			local accentTagged = inst:GetAttribute("DexUIAccent") == true
				or (inst.Parent and inst.Parent:GetAttribute("DexUIAccent") == true)
			if entry.key == "Accent" and not accentTagged and prop ~= "ImageColor3" then
				return
			end
			if entry.key == "Glass" and accentTagged then
				return
			end
			if prop == "ImageColor3" then
				if not IMAGE_SAFE_KEYS[entry.key] then
					return
				end
				local image = tostring(inst.Image or "")
				if image == "" or string.find(image, "rbxthumb", 1, true) or string.find(image, "http", 1, true) then
					return
				end
			end

			local props = PropRegistry[inst]
			if not props then
				props = {}
				PropRegistry[inst] = props
			end
			props[prop] = entry.key
			if duration <= 0 then
				inst[prop] = entry.to
			else
				Core.Tween(inst, { [prop] = entry.to }, duration)
			end
		end

		local deadRoles = {}
		for inst, role in RoleRegistry do
			if inst.Parent then
				Core.PaintRole(inst, role)
			else
				table.insert(deadRoles, inst)
			end
		end
		for _, inst in deadRoles do
			RoleRegistry[inst] = nil
		end

		local deadProps = {}
		for inst, props in PropRegistry do
			if inst.Parent then
				for prop, key in props do
					local color = DexUI.Theme[key]
					if color then
						if duration <= 0 then
							inst[prop] = color
						else
							Core.Tween(inst, { [prop] = color }, duration)
						end
					end
				end
			else
				table.insert(deadProps, inst)
			end
		end
		for _, inst in deadProps do
			PropRegistry[inst] = nil
		end

		for _, inst in root:GetDescendants() do
			local role = inst:GetAttribute(ROLE_ATTR)
			if role then
				if RoleRegistry[inst] ~= role then
					RoleRegistry[inst] = role
					Core.PaintRole(inst, role)
				end
			elseif TreeDirty and not PropRegistry[inst] then
				if inst:IsA("TextLabel") or inst:IsA("TextButton") then
					Fn.remap(inst, "BackgroundColor3")
					Fn.remap(inst, "TextColor3")
				elseif inst:IsA("TextBox") then
					Fn.remap(inst, "BackgroundColor3")
					Fn.remap(inst, "TextColor3")
					Fn.remap(inst, "PlaceholderColor3")
				elseif inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
					Fn.remap(inst, "BackgroundColor3")
					Fn.remap(inst, "ImageColor3")
				elseif inst:IsA("UIStroke") then
					Fn.remap(inst, "Color")
				elseif inst:IsA("GuiObject") then
					Fn.remap(inst, "BackgroundColor3")
				end
			end
		end
		TreeDirty = false
	end

	if DexUI._Vfx and DexUI._Vfx.Repaint then
		DexUI._Vfx.Repaint(instant)
	end
	DexUI.ThemeChanged.Fire(DexUI.Theme)
	return true
end

DexUI.AccentOverride = nil
DexUI.SecondaryOverride = nil

function DexUI:SetTheme(nameOrPalette, instant, keepAccent)
	local palette = nameOrPalette
	if type(nameOrPalette) == "string" then
		local aliases = {
			NightEmerald = "Emerald",
			Dracula = "Orchid",
			Nord = "Steel",
			Cyberpunk = "Magenta",
			Electric = "Cyan",
			Aurora = "Aquamarine",
			Galaxy = "Indigo",
			Bubblegum = "Pink",
			Neon = "Chartreuse",
			Mono = "White",
			Sunset = "Coral",
			Matcha = "Sage",
			Graphite = "Slate",
			Ocean = "Cerulean",
			Sakura = "Blossom",
			Ember = "Vermilion",
			Forest = "Sage",
			Fluent = "Dark",
			Gray = "Dark",
			Grey = "Dark",
			Neutral = "Dark",
		}
		local resolvedName = aliases[nameOrPalette] or nameOrPalette
		palette = DexUI.Themes[resolvedName]
		if not palette then
			return false, 'unknown theme "' .. nameOrPalette .. '"'
		end
		DexUI.ThemeName = resolvedName
	else
		DexUI.ThemeName = "Custom"
	end

	if keepAccent == false then
		DexUI.AccentOverride = nil
		DexUI.SecondaryOverride = nil
	end

	DexUI._ThemeBase = palette
	local ok, err = DexUI:ApplyPalette(palette, instant)
	if ok and (DexUI.AccentOverride or DexUI.SecondaryOverride) then
		DexUI:ApplyPalette({
			Accent = DexUI.AccentOverride,
			Glow = DexUI.SecondaryOverride,
		}, instant)
	end
	return ok, err
end

function DexUI:ResetAccent(instant)
	DexUI.AccentOverride = nil
	DexUI.SecondaryOverride = nil
	local palette = DexUI.Themes[DexUI.ThemeName]
	if not palette then
		return false, "current theme has no palette"
	end
	return DexUI:ApplyPalette({ Accent = palette.Accent, Glow = palette.Glow }, instant)
end

function DexUI:GetThemeAccent(name)
	local palette = DexUI.Themes[name or DexUI.ThemeName]
	return palette and palette.Accent or DexUI.Theme.Accent
end

function DexUI:GetThemeSecondary(name)
	local palette = DexUI.Themes[name or DexUI.ThemeName]
	return palette and palette.Glow or DexUI.Theme.Glow or DexUI.Theme.Accent
end

function DexUI:SetSecondaryAccent(color, instant)
	if typeof(color) ~= "Color3" then
		return false, "secondary must be a Color3"
	end
	DexUI.SecondaryOverride = color
	return DexUI:ApplyPalette({ Glow = color }, instant)
end

function DexUI:SetDualToneMode(enabled)
	DexUI.Config.DualToneEnabled = enabled ~= false
	if DexUI._Vfx and DexUI._Vfx.Repaint then
		DexUI._Vfx.Repaint(false)
	end
	return DexUI.Config.DualToneEnabled
end

DexUI._Locks = {}

function DexUI:CreateLock(opts)
	opts = opts or {}
	local lock = {
		Name = opts.Name or "Lock",
		Reason = opts.Reason or "This feature is locked.",
		UnlockedReason = opts.UnlockedReason,
		_unlocked = opts.Unlocked == true,
		_listeners = {},
		_alive = true,
	}

	function lock:IsUnlocked()
		return self._unlocked
	end

	function lock:GetReason()
		return self._unlocked and (self.UnlockedReason or self.Name) or self.Reason
	end

	function lock:Subscribe(fn)
		if type(fn) ~= "function" then
			return { Disconnect = function() end }
		end
		table.insert(self._listeners, fn)
		local connection = {
			Disconnect = function()
				for index, listener in lock._listeners do
					if listener == fn then
						table.remove(lock._listeners, index)
						break
					end
				end
			end,
		}
		return connection
	end

	function lock:Set(unlocked, reason)
		unlocked = unlocked and true or false
		if reason then
			self.Reason = reason
		end
		if self._unlocked == unlocked then
			return self
		end
		self._unlocked = unlocked
		for _, fn in table.clone(self._listeners) do
			Core.SafeSpawn(fn, unlocked, self:GetReason())
		end
		if opts.Notify ~= false then
			DexUI:Notify({
				Title = self.Name,
				Text = unlocked and (self.UnlockedReason or "Unlocked.") or self.Reason,
				Type = unlocked and "success" or "warning",
				Icon = unlocked and "lock-open" or "lock",
				Duration = 3,
			})
		end
		return self
	end

	function lock:Unlock(reason)
		return self:Set(true, reason)
	end

	function lock:Lock(reason)
		return self:Set(false, reason)
	end

	function lock:Try(input)
		if type(opts.Unlocker) == "function" then
			local ok, reason = opts.Unlocker(input)
			if ok then
				self:Unlock()
				return true
			end
			return false, reason or self.Reason
		end
		if opts.Key ~= nil then
			if tostring(input) == tostring(opts.Key) then
				self:Unlock()
				return true
			end
			return false, opts.WrongKeyReason or "Wrong key."
		end
		return false, self.Reason
	end

	function lock:Destroy()
		self._alive = false
		table.clear(self._listeners)
	end

	if type(opts.Check) == "function" then
		local interval = math.max(tonumber(opts.Interval) or 2, 0.25)
		Core.SafeSpawn(function()
			while lock._alive do
				local ok, unlocked, reason = pcall(opts.Check)
				if ok then
					lock:Set(unlocked and true or false, type(reason) == "string" and reason or nil)
				end
				task.wait(interval)
			end
		end)
	end

	DexUI._Locks[lock.Name] = lock
	return lock
end

function DexUI:GetLock(name)
	return DexUI._Locks[name]
end

function DexUI:SetAccent(color, instant)
	if typeof(color) ~= "Color3" then
		return false, "accent must be a Color3"
	end
	DexUI.AccentOverride = color
	return DexUI:ApplyPalette({ Accent = color }, instant)
end

function Core.Corner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or DexUI.Theme.CornerRadius)
	c.Parent = parent
	return c
end

function Core.Stroke(parent, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.new(1, 1, 1)
	s.Thickness = thickness or 1
	s.Transparency = transparency or 0.9
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local LiquidGlassLayers = setmetatable({}, { __mode = "k" })

function Core.ApplyLiquidGlass(surface, enabled)
	local sheen = surface:FindFirstChild("LiquidSheen")
	local rim = surface:FindFirstChild("LiquidRim")
	local streak = surface:FindFirstChild("LiquidStreak")

	local base = surface:GetAttribute("BaseTransparency")
	if base == nil then
		base = surface.BackgroundTransparency
		surface:SetAttribute("BaseTransparency", base)
	end

	if not enabled then
		if sheen then
			sheen.Enabled = false
		end
		if rim then
			rim.Enabled = false
		end
		if streak then
			streak.Visible = false
		end
		surface.BackgroundColor3 = Color3.new(1, 1, 1)
		surface.BackgroundTransparency = base
		return
	end

	local height = surface.AbsoluteSize.Y
	local isLarge = height >= 90 or base <= 0.9

	surface.BackgroundColor3 = Color3.new(1, 1, 1)
	surface.BackgroundTransparency = math.clamp(base - (isLarge and 0.05 or 0.015), 0.78, 0.995)

	if not sheen then
		sheen = Instance.new("UIGradient")
		sheen.Name = "LiquidSheen"
		sheen.Rotation = 90
		sheen.Parent = surface
	end
	sheen.Color = ColorSequence.new(Color3.new(1, 1, 1))
	sheen.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, isLarge and 0.35 or 0.55),
		NumberSequenceKeypoint.new(0.45, 0.88),
		NumberSequenceKeypoint.new(1, 1),
	})
	sheen.Enabled = true

	if streak then
		streak.Visible = false
	end

	if rim then
		rim.Enabled = false
	end
end
function Core.GlassLayer(parent, radius, transparency)
	local glass = Instance.new("Frame")
	glass.Name = "Glass"
	glass.Size = UDim2.fromScale(1, 1)
	glass.BackgroundColor3 = Color3.new(1, 1, 1)
	glass.BackgroundTransparency = transparency or 0.985
	glass.BorderSizePixel = 0
	glass.ZIndex = Z.Glass
	glass.Parent = parent
	Core.Role(glass, "Glass")
	Core.Corner(glass, radius)
	LiquidGlassLayers[glass] = true
	if DexUI.Config.LiquidGlass then
		Core.ApplyLiquidGlass(glass, true)
	end
	return glass
end

ApplyLiquidGlassRef = Core.ApplyLiquidGlass

function DexUI:SetLiquidGlass(enabled)
	enabled = enabled and true or false
	DexUI.Config.LiquidGlass = enabled

	local seen = {}
	for glass in LiquidGlassLayers do
		if glass.Parent then
			seen[glass] = true
			pcall(Core.ApplyLiquidGlass, glass, enabled)
		else
			LiquidGlassLayers[glass] = nil
		end
	end

	local root = DexUI._Root
	if root then
		for _, inst in root:GetDescendants() do
			if not seen[inst] and inst:IsA("GuiObject") and inst:GetAttribute(ROLE_ATTR) == "Glass" then
				pcall(Core.ApplyLiquidGlass, inst, enabled)
			end
		end
	end
	if DexUI._Vfx and DexUI._Vfx.RefreshGlass then
		DexUI._Vfx.RefreshGlass()
	end
	return true
end

do
	local Fn = {}
	local BG_ORDER = {
		"None",
		"Topographic",
		"Topographic Vivid",
		"Circuit Board",
		"Dot Matrix",
		"Hexagon Tech",
		"Hexagon Mosaic",
		"Blueprint Grid",
		"Cyber Mesh",
		"Micro Mesh",
		"Starfield",
		"Diagonal Stripes",
		"Diagonal Tech",
		"Soft Mosaic",
		"Prism Shards",
		"Checkered",
		"Halftone Dots",
		"Halftone Fade",
		"Arctic Wind",
		"Aurora Dual",
		"Horizon Glow",
		"Minimal Frost",
		"Custom Image",
		"Solid Obsidian",
	}

	local BG_PRESETS = {
		["None"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 1,
			DeepCornerAlpha = 1,
			BokehAlpha = 1,
			SheenAlpha = 1,
			DualTone = false,
		},
		["Topographic"] = {
			Pattern = "rbxassetid://131358528667987",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 0.80,
			GlowAlpha = 0.62,
			DeepCornerAlpha = 0.62,
			BokehAlpha = 0.94,
			SheenAlpha = 0.94,
			GradRot = 38,
			DualTone = true,
		},
		["Topographic Vivid"] = {
			Pattern = "rbxassetid://131358528667987",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 0.64,
			GlowAlpha = 0.46,
			DeepCornerAlpha = 0.44,
			BokehAlpha = 0.88,
			SheenAlpha = 0.91,
			GradRot = 25,
			DualTone = true,
		},
		["Circuit Board"] = {
			Pattern = "rbxassetid://91535577800299",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(96, 96),
			PatternAlpha = 0.78,
			GlowAlpha = 0.48,
			DeepCornerAlpha = 0.40,
			BokehAlpha = 0.88,
			SheenAlpha = 0.90,
			GradRot = 28,
			DualTone = true,
		},
		["Dot Matrix"] = {
			Pattern = "rbxassetid://70774804617092",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(96, 96),
			PatternAlpha = 0.78,
			GlowAlpha = 0.50,
			DeepCornerAlpha = 0.44,
			BokehAlpha = 0.88,
			SheenAlpha = 0.92,
			GradRot = 40,
			DualTone = true,
		},
		["Hexagon Tech"] = {
			Pattern = "rbxassetid://126552781882451",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(92, 92),
			PatternAlpha = 0.82,
			GlowAlpha = 0.48,
			DeepCornerAlpha = 0.38,
			BokehAlpha = 0.86,
			SheenAlpha = 0.90,
			GradRot = 32,
			DualTone = true,
		},
		["Hexagon Mosaic"] = {
			Pattern = "rbxassetid://75614148970128",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(104, 104),
			PatternAlpha = 0.84,
			GlowAlpha = 0.46,
			DeepCornerAlpha = 0.38,
			BokehAlpha = 0.86,
			SheenAlpha = 0.90,
			GradRot = 45,
			DualTone = true,
		},
		["Blueprint Grid"] = {
			Pattern = "rbxassetid://6811549468",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(44, 44),
			PatternAlpha = 0.82,
			GlowAlpha = 0.44,
			DeepCornerAlpha = 0.34,
			BokehAlpha = 0.90,
			SheenAlpha = 0.90,
			GradRot = 90,
			DualTone = true,
		},
		["Cyber Mesh"] = {
			Pattern = "rbxassetid://86044272558886",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(124, 124),
			Deco = "rbxassetid://97284315036231",
			PatternAlpha = 0.74,
			GlowAlpha = 0.46,
			DeepCornerAlpha = 0.36,
			BokehAlpha = 0.84,
			SheenAlpha = 0.90,
			GradRot = 18,
			DualTone = true,
		},
		["Micro Mesh"] = {
			Pattern = "rbxassetid://86044272558886",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(56, 56),
			PatternAlpha = 0.82,
			GlowAlpha = 0.54,
			DeepCornerAlpha = 0.48,
			BokehAlpha = 0.92,
			SheenAlpha = 0.92,
			GradRot = 45,
			DualTone = true,
		},
		["Starfield"] = {
			Pattern = "rbxassetid://74992747733051",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(132, 132),
			PatternAlpha = 0.68,
			GlowAlpha = 0.34,
			DeepCornerAlpha = 0.24,
			BokehAlpha = 0.78,
			SheenAlpha = 0.90,
			GradRot = 135,
			DualTone = true,
		},
		["Diagonal Stripes"] = {
			Pattern = "rbxassetid://17150049935",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(64, 64),
			PatternAlpha = 0.86,
			GlowAlpha = 0.52,
			DeepCornerAlpha = 0.46,
			BokehAlpha = 0.90,
			SheenAlpha = 0.92,
			GradRot = 45,
			DualTone = true,
		},
		["Diagonal Tech"] = {
			Pattern = "rbxassetid://87577631610763",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(88, 88),
			PatternAlpha = 0.86,
			GlowAlpha = 0.48,
			DeepCornerAlpha = 0.40,
			BokehAlpha = 0.88,
			SheenAlpha = 0.91,
			GradRot = 60,
			DualTone = true,
		},
		["Soft Mosaic"] = {
			Pattern = "rbxassetid://12750136543",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(72, 72),
			PatternAlpha = 0.84,
			GlowAlpha = 0.46,
			DeepCornerAlpha = 0.42,
			BokehAlpha = 0.88,
			SheenAlpha = 0.91,
			GradRot = 30,
			DualTone = true,
		},
		["Prism Shards"] = {
			Pattern = "rbxassetid://6247940991",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(96, 96),
			PatternAlpha = 0.86,
			GlowAlpha = 0.44,
			DeepCornerAlpha = 0.36,
			BokehAlpha = 0.86,
			SheenAlpha = 0.90,
			GradRot = 115,
			DualTone = true,
		},
		["Checkered"] = {
			Pattern = "rbxassetid://14724834359",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(48, 48),
			PatternAlpha = 0.91,
			GlowAlpha = 0.54,
			DeepCornerAlpha = 0.48,
			BokehAlpha = 0.92,
			SheenAlpha = 0.92,
			GradRot = 45,
			DualTone = true,
		},
		["Halftone Dots"] = {
			Pattern = "rbxassetid://83787990994298",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(96, 96),
			PatternAlpha = 0.80,
			GlowAlpha = 0.48,
			DeepCornerAlpha = 0.42,
			BokehAlpha = 0.88,
			SheenAlpha = 0.91,
			GradRot = 52,
			DualTone = true,
		},
		["Halftone Fade"] = {
			Pattern = "rbxassetid://12253821117",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 0.88,
			GlowAlpha = 0.44,
			DeepCornerAlpha = 0.38,
			BokehAlpha = 0.86,
			SheenAlpha = 0.91,
			GradRot = 90,
			DualTone = true,
		},
		["Arctic Wind"] = {
			Pattern = "rbxassetid://82072668625928",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(148, 96),
			PatternAlpha = 0.84,
			GlowAlpha = 0.42,
			DeepCornerAlpha = 0.36,
			BokehAlpha = 0.84,
			SheenAlpha = 0.89,
			GradRot = 24,
			DualTone = true,
		},
		["Aurora Dual"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 0.24,
			DeepCornerAlpha = 0.18,
			BokehAlpha = 0.72,
			SheenAlpha = 0.88,
			GradRot = 125,
			DualTone = true,
		},
		["Horizon Glow"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 0.20,
			DeepCornerAlpha = 0.28,
			BokehAlpha = 0.78,
			SheenAlpha = 0.90,
			GradRot = 270,
			DualTone = true,
		},
		["Minimal Frost"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 0.56,
			DeepCornerAlpha = 0.50,
			BokehAlpha = 0.92,
			SheenAlpha = 0.92,
			GradRot = 35,
			DualTone = true,
		},
		["Custom Image"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 0.56,
			DeepCornerAlpha = 0.52,
			BokehAlpha = 0.86,
			SheenAlpha = 0.92,
			DualTone = true,
		},
		["Solid Obsidian"] = {
			Pattern = "",
			ScaleType = Enum.ScaleType.Crop,
			PatternAlpha = 1,
			GlowAlpha = 0.86,
			DeepCornerAlpha = 0.78,
			BokehAlpha = 1,
			SheenAlpha = 1,
			DualTone = false,
		},
	}

	DexUI.BackgroundThemes = BG_PRESETS

	local Vfx = {
		Grads = {},
		Sweeps = {},
		Orbs = {},
		Spores = {},
		Waves = {},
		DualGrads = setmetatable({}, { __mode = "k" }),
		Cards = setmetatable({}, { __mode = "k" }),
		Stages = setmetatable({}, { __mode = "k" }),
		Tiles = setmetatable({}, { __mode = "k" }),
		ToggleRenderers = setmetatable({}, { __mode = "k" }),
		Conn = nil,
		Accum = 0,
		Clock = 0,
	}
	DexUI._Vfx = Vfx

	Vfx.Lines = {}

	function Vfx.IsClean()
		return DexUI.Config.CardStyle == "Clean"
	end

	function Vfx.KeepTone(instance, property, kind)
		if not Vfx.Lines[instance] then
			instance.Destroying:Once(Core.SafeSignalFn(function()
				Vfx.Lines[instance] = nil
			end))
		end
		Vfx.Lines[instance] = { Property = property, Kind = kind }
		instance[property] = DexUI.Tone(kind)
		return instance
	end

	function Vfx.DualColorPair()
		local acc = DexUI.Theme.Accent
		local glow = DexUI.Theme.Glow or acc
		if DexUI.Config.DualToneEnabled == false then
			return acc, acc
		end
		return acc, glow
	end

	function Vfx.RegisterDualGrad(grad, rot)
		if not grad then
			return grad
		end
		if rot ~= nil then
			grad.Rotation = rot
		end
		Vfx.DualGrads[grad] = true
		local a, b = Vfx.DualColorPair()
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a),
			ColorSequenceKeypoint.new(1, b),
		})
		return grad
	end

	local ASSET_GLOW = "rbxassetid://127417757716538"
	local ASSET_ORB = "rbxassetid://127994770257821"
	local ASSET_SHADOW = "rbxassetid://6015897843"
	local ASSET_VIGNETTE = "rbxassetid://130155782712929"

	function Vfx.GetPreset(name)
		return BG_PRESETS[name or DexUI.Config.BackgroundTheme] or BG_PRESETS["None"]
	end

	function Vfx.CardRestAlpha()
		if Vfx.IsClean() then
			return 0.5
		end
		return DexUI.Config.LiquidGlass ~= false and 0.12 or 0.04
	end

	function Vfx.CardHoverAlpha()
		if Vfx.IsClean() then
			return 0
		end
		return DexUI.Config.LiquidGlass ~= false and 0.05 or 0.01
	end

	function Vfx.CardPressAlpha()
		if Vfx.IsClean() then
			return 0.25
		end
		return 0.02
	end

	function Vfx.CardStrokeRest()
		if Vfx.IsClean() then
			return 0.4
		end
		return DexUI.Config.LiquidGlass ~= false and 0.56 or 0.48
	end

	function Vfx.CardStrokeHover()
		if Vfx.IsClean() then
			return 0
		end
		return 0.22
	end

	function Vfx.WindowRestAlpha()
		return math.clamp(tonumber(DexUI.Config.WindowOpacity) or 0.04, 0.02, 0.65)
	end

	function Fn.IsActiveVisible(inst)
		if not inst or not inst.Parent then
			return false
		end
		if inst:IsA("GuiObject") and not inst.Visible then
			return false
		end
		local p = inst.Parent
		while p and p ~= DexUI._Root do
			if p:IsA("GuiObject") and not p.Visible then
				return false
			end
			p = p.Parent
		end
		return true
	end

	function Fn.ShouldRunTicker()
		if not (DexUI._Windows and #DexUI._Windows > 0) then
			return false
		end
		local hasOpen = false
		for _, w in DexUI._Windows do
			if not w._destroyed and w._gui and w._gui.Visible and w._state == "open" then
				hasOpen = true
				break
			end
		end
		if not hasOpen then
			return false
		end
		if #Vfx.Waves > 0 then
			return true
		end
		if DexUI.Config.VfxEnabled == false then
			return false
		end
		return DexUI.Config.VfxBorderSweep ~= false
			or DexUI.Config.VfxSheen ~= false
			or DexUI.Config.VfxParticles ~= false
			or DexUI.Config.VfxBokeh ~= false
			or DexUI.Config.VfxTitleShimmer ~= false
	end

	local VfxVisCache = setmetatable({}, { __mode = "k" })
	local VfxVisTicks = 0
	local VfxVisDirty = false
	local VfxInterval = IsMobileDevice and (1 / 14) or (1 / 20)
	local VfxStateCheckAt = 0
	local IsVisCached
	IsVisCached = function(obj)
		local cached = VfxVisCache[obj]
		if cached ~= nil then
			return cached
		end
		local ok = Fn.IsActiveVisible(obj)
		VfxVisCache[obj] = ok
		return ok
	end

	function Vfx.BumpVis()
		VfxVisDirty = true
	end

	function Vfx.StopIfIdle()
		if Vfx.Conn and not Fn.ShouldRunTicker() then
			Vfx.Conn:Disconnect()
			Vfx.Conn = nil
			table.clear(VfxVisCache)
		end
	end

	function Fn.StartTicker()
		if Vfx.Conn or not Fn.ShouldRunTicker() then
			return
		end
		VfxStateCheckAt = os.clock()
		VfxVisTicks = 0
		VfxVisDirty = false
		table.clear(VfxVisCache)
		Vfx.Conn = RunService.Heartbeat:Connect(Core.SafeSignalFn(function(dt)
			local nowClk = os.clock()
			if nowClk - VfxStateCheckAt >= 0.45 then
				VfxStateCheckAt = nowClk
				if not Fn.ShouldRunTicker() then
					Vfx.StopIfIdle()
					return
				end
			end
			Vfx.Accum += dt
			if Vfx.Accum < VfxInterval then
				return
			end
			local stepDt = Vfx.Accum
			Vfx.Accum = 0
			Vfx.Clock += stepDt
			local t = Vfx.Clock
			local vfxOn = DexUI.Config.VfxEnabled ~= false
			VfxVisTicks += 1
			if VfxVisDirty or VfxVisTicks >= 24 then
				VfxVisDirty = false
				VfxVisTicks = 0
				table.clear(VfxVisCache)
			end

			local allowGrad = vfxOn and DexUI.Config.VfxBorderSweep ~= false
			if allowGrad then
				for i = #Vfx.Grads, 1, -1 do
					local item = Vfx.Grads[i]
					local g = item.Grad
					if not g or not g.Parent then
						table.remove(Vfx.Grads, i)
					elseif IsVisCached(g.Parent) then
						local s = math.sin(t * item.Speed + item.Phase)
						local nx, ny = item.AmpX * s, item.AmpY * s
						if math.abs(nx - (item.LastX or -99)) + math.abs(ny - (item.LastY or -99)) >= 0.005 then
							item.LastX, item.LastY = nx, ny
							g.Offset = Vector2.new(nx, ny)
						end
					end
				end
			end

			local allowSheen = vfxOn and DexUI.Config.VfxSheen ~= false
			if allowSheen then
				for i = #Vfx.Sweeps, 1, -1 do
					local item = Vfx.Sweeps[i]
					local b = item.Beam
					if not b or not b.Parent then
						table.remove(Vfx.Sweeps, i)
					elseif IsVisCached(b.Parent) then
						local prog = (t * item.Speed + item.Phase) % 1
						b.Position = UDim2.new(-0.4 + prog * 1.8, 0, 0.5, 0)
					end
				end
			end

			local allowPart = vfxOn and DexUI.Config.VfxParticles ~= false
			if allowPart then
				for i = #Vfx.Orbs, 1, -1 do
					local item = Vfx.Orbs[i]
					local o = item.Orb
					if not o or not o.Parent then
						table.remove(Vfx.Orbs, i)
					elseif IsVisCached(o) then
						local bx = item.BaseX + math.sin(t * item.Speed + item.Phase) * item.RangeX
						local by = item.BaseY + math.cos(t * item.Speed * 0.8 + item.Phase) * item.RangeY
						o.Position = UDim2.fromScale(bx, by)
					end
				end

				for i = #Vfx.Spores, 1, -1 do
					local item = Vfx.Spores[i]
					local sp = item.Obj
					if not sp or not sp.Parent then
						table.remove(Vfx.Spores, i)
					elseif IsVisCached(sp) then
						local prog = ((t * item.SpeedY) + item.Phase) % 1
						local py = 1.06 - prog * 1.12
						local px = item.BaseX + math.sin(t * item.FreqX + item.Phase * 6.28) * item.SwayX
						sp.Position = UDim2.fromScale(px, py)
						local edgeFade = math.sin(math.clamp(prog, 0, 1) * math.pi)
						sp.ImageTransparency = math.clamp(1 - edgeFade * (1 - item.BaseAlpha), 0.25, 0.98)
					end
				end
			end

			if #Vfx.Waves > 0 then
				for i = #Vfx.Waves, 1, -1 do
					local item = Vfx.Waves[i]
					local bar = item.Bar
					if not bar or not bar.Parent then
						table.remove(Vfx.Waves, i)
					elseif IsVisCached(bar) then
						local amp = 0.5 + 0.5 * math.sin(t * item.Speed + item.Phase)
						local h = item.MinH + (item.MaxH - item.MinH) * amp
						bar.Size = UDim2.fromOffset(item.Width, math.floor(h + 0.5))
					end
				end
			end
		end))
	end
	Vfx.StartTicker = Fn.StartTicker

	function Vfx.AddBevel3D(parent, cornerRad, col)
		if not parent then
			return nil
		end
		local inset = math.max(18, (cornerRad or 8) + 6)
		local topRim = Instance.new("Frame")
		topRim.Name = "RimTop"
		topRim.Position = UDim2.new(0, inset, 0, 0)
		topRim.Size = UDim2.new(1, -(inset * 2), 0, 1)
		topRim.BackgroundColor3 = col or DexUI.Theme.Glow or DexUI.Theme.Accent
		topRim.BackgroundTransparency = 0.68
		topRim.BorderSizePixel = 0
		topRim.ZIndex = (parent.ZIndex or 1) + 4
		topRim.Visible = not Vfx.IsClean()
		topRim.Parent = parent

		local tGrad = Instance.new("UIGradient")
		tGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.35),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(0.75, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		})
		tGrad.Parent = topRim
		return topRim, nil
	end

	function Vfx.AddDirectionalStroke(parent, thickness, startAlpha, endAlpha, rot, animate, zSpeed)
		local stroke = Core.Stroke(parent, Color3.new(1, 1, 1), thickness or 1.2, 0)
		local grad = Instance.new("UIGradient")
		grad.Name = "AccentStrokeGrad"
		grad.Rotation = rot or 28
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DexUI.Theme.Glow or DexUI.Theme.Accent),
			ColorSequenceKeypoint.new(0.45, DexUI.Theme.Accent),
			ColorSequenceKeypoint.new(1, DexUI.Theme.AccentDeep or DexUI.Theme.Surface),
		})
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, startAlpha or 0.22),
			NumberSequenceKeypoint.new(0.6, math.min(0.95, (startAlpha or 0.22) + 0.36)),
			NumberSequenceKeypoint.new(1, endAlpha or 0.88),
		})
		grad.Parent = stroke
		if Vfx.IsClean() then
			grad.Enabled = false
			stroke.Thickness = 1
			Vfx.KeepTone(stroke, "Color", "Line2")
			animate = false
		end
		if animate then
			table.insert(Vfx.Grads, {
				Grad = grad,
				AmpX = 0.28,
				AmpY = 0,
				Speed = zSpeed or 0.72,
				Phase = (#Vfx.Grads * 0.52),
			})
			Fn.StartTicker()
		end
		return stroke, grad
	end

	function Vfx.AddSheenSweep(parent, dur, zIdx, midAlpha)
		if not parent then
			return nil
		end
		local clip = Instance.new("Frame")
		clip.Name = "SheenClip"
		clip.Size = UDim2.fromScale(1, 1)
		clip.BackgroundTransparency = 1
		clip.ClipsDescendants = true
		clip.ZIndex = zIdx or (Z.Glass + 2)
		clip.Parent = parent

		local beam = Instance.new("Frame")
		beam.Name = "Beam"
		beam.AnchorPoint = Vector2.new(0.5, 0.5)
		beam.Position = UDim2.new(-0.4, 0, 0.5, 0)
		beam.Size = UDim2.new(0.26, 0, 1.9, 0)
		beam.Rotation = 18
		beam.BackgroundColor3 = DexUI.Theme.Accent
		beam.BackgroundTransparency = midAlpha or 0.91
		beam.BorderSizePixel = 0
		beam.ZIndex = clip.ZIndex
		beam.Parent = clip

		local bGrad = Instance.new("UIGradient")
		bGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.45, 0.25),
			NumberSequenceKeypoint.new(0.55, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		})
		bGrad.Parent = beam

		table.insert(Vfx.Sweeps, {
			Beam = beam,
			Speed = 1 / math.max(1.8, dur or 5.2),
			Phase = (#Vfx.Sweeps * 0.27) % 1,
		})
		Fn.StartTicker()
		return clip, beam
	end

	function Vfx.AnimTextGrad(label, dur, rot)
		if not label then
			return nil
		end
		local existing = label:FindFirstChild("ShimmerGrad")
		if existing then
			existing:Destroy()
		end
		local grad = Instance.new("UIGradient")
		grad.Name = "ShimmerGrad"
		grad.Rotation = rot or 0
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DexUI.Theme.Text),
			ColorSequenceKeypoint.new(0.42, DexUI.Theme.Text),
			ColorSequenceKeypoint.new(0.52, DexUI.Theme.Glow or DexUI.Theme.Accent),
			ColorSequenceKeypoint.new(0.62, DexUI.Theme.Text),
			ColorSequenceKeypoint.new(1, DexUI.Theme.Text),
		})
		grad.Offset = Vector2.new(-0.42, 0)
		grad.Parent = label
		table.insert(Vfx.Grads, {
			Grad = grad,
			AmpX = 0.42,
			AmpY = 0,
			Speed = (2 * math.pi) / math.max(1.4, (dur or 3.6) * 2),
			Phase = (#Vfx.Grads * 0.35),
		})
		Fn.StartTicker()
		return grad
	end

	function Vfx.SpawnRipple(target, col)
		if DexUI.Config.VfxEnabled == false or DexUI.Config.VfxRipples == false or not target or not target.Parent then
			return
		end
		pcall(function()
			local dot = Instance.new("Frame")
			dot.Name = "Ripple"
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.Position = UDim2.fromScale(0.5, 0.5)
			dot.Size = UDim2.fromOffset(6, 6)
			dot.BackgroundColor3 = col or DexUI.Theme.Accent
			dot.BackgroundTransparency = 0.55
			dot.BorderSizePixel = 0
			dot.ZIndex = (target.ZIndex or 1) + 4
			dot.Parent = target
			Core.Corner(dot, 999)
			local maxDim = math.max(target.AbsoluteSize.X, target.AbsoluteSize.Y, 36) * 1.15
			local tw = TweenService:Create(
				dot,
				TweenInfo.new(0.42, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out),
				{ Size = UDim2.fromOffset(maxDim, maxDim), BackgroundTransparency = 1 }
			)
			tw:Play()
			tw.Completed:Once(Core.SafeSignalFn(function()
				if dot and dot.Parent then
					dot:Destroy()
				end
			end))
		end)
	end

	function Vfx.PopScale(target, peak)
		if DexUI.Config.VfxEnabled == false or not target or not target.Parent then
			return
		end
		local sc = target:FindFirstChildOfClass("UIScale") or Instance.new("UIScale", target)
		sc.Scale = 1
		TweenService:Create(
			sc,
			TweenInfo.new(0.13, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, true),
			{ Scale = peak or 1.08 }
		):Play()
	end

	function Vfx.CreateIconTile(parent, asset, tileSize, zIdx, preserveColor)
		local sz = tileSize or 26
		local tile = Instance.new("Frame")
		tile.Name = "LeadingIcon"
		tile.BackgroundColor3 = DexUI.Theme.Accent
		tile.BackgroundTransparency = 0.86
		tile.BorderSizePixel = 0
		tile.Size = UDim2.fromOffset(sz, sz)
		tile.AnchorPoint = Vector2.new(0, 0.5)
		tile.Position = UDim2.new(0, 14, 0.5, 0)
		tile.ZIndex = zIdx or (Z.Content + 1)
		tile.Parent = parent
		Core.Corner(tile, math.max(6, math.floor(sz * 0.28)))

		local tileStroke = Core.Stroke(tile, DexUI.Theme.Accent, 1, 0.6)
		local imgSize = math.max(14, math.floor(sz * (preserveColor and 0.72 or 0.54)))
		local img = Instance.new("ImageLabel")
		img.Name = "Glyph"
		img.BackgroundTransparency = 1
		if type(asset) == "table" and DexUI._ApplyIcon then
			DexUI:_ApplyIcon(img, asset)
			preserveColor = true
		else
			img.Image = asset
		end
		if preserveColor then
			img.ImageColor3 = (type(asset) == "table" and asset.Color) or Color3.new(1, 1, 1)
			img:SetAttribute("DexUINoTheme", true)
		else
			img.ImageColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
		end
		img.ScaleType = Enum.ScaleType.Fit
		img.Size = UDim2.fromOffset(imgSize, imgSize)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.ZIndex = tile.ZIndex + 1
		img.Parent = tile

		Vfx.Tiles[tile] = { Tile = tile, Stroke = tileStroke, Glyph = img, KeepColor = preserveColor == true }
		return tile, img
	end

	function Vfx.RegisterCard(card, cardStroke, cardGrad, strokeGrad, bevelTop)
		Vfx.Cards[card] = {
			Card = card,
			Stroke = cardStroke,
			Grad = cardGrad,
			StrokeGrad = strokeGrad,
			BevelTop = bevelTop,
		}
		if Vfx.IsClean() then
			if cardGrad then
				cardGrad.Enabled = false
			end
			if strokeGrad then
				strokeGrad.Enabled = false
			end
			if bevelTop then
				bevelTop.Visible = false
			end
			if cardStroke then
				cardStroke.Transparency = Vfx.CardStrokeRest()
			end
		end
	end

	function Vfx.PaintCard(info, instant)
		local card = info.Card
		if not card or not card.Parent then
			Vfx.Cards[card] = nil
			return
		end
		local acc = DexUI.Theme.Accent
		local glow = DexUI.Theme.Glow or acc
		local deep = DexUI.Theme.AccentDeep or DexUI.Theme.Surface
		local surf = DexUI.Theme.Surface
		local cStyle = tostring(DexUI.Config.CardStyle or "Elevated Glass")
		local dual = DexUI.Config.DualToneEnabled ~= false
		local a, b = Vfx.DualColorPair()
		local clean = cStyle == "Clean"
		if info.Stroke and info.StrokeGrad then
			info.Stroke.Color = clean and DexUI.Tone("Line2") or Color3.new(1, 1, 1)
		end
		if info.Grad then
			if clean or cStyle == "Flat Matte" or cStyle == "Minimal Flat" then
				info.Grad.Enabled = false
			else
				info.Grad.Enabled = true
				local mixA = (cStyle == "Dual Border" or cStyle == "Neon Rim") and deep:Lerp(a, 0.16) or deep:Lerp(surf, 0.42)
				local mixB = dual and glow:Lerp(surf, (cStyle == "Neon Rim") and 0.78 or 0.86) or DexUI.Theme.Background:Lerp(surf, 0.65)
				info.Grad.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, mixA),
					ColorSequenceKeypoint.new(0.52, surf),
					ColorSequenceKeypoint.new(1, mixB),
				})
			end
		end
		if info.StrokeGrad then
			if clean or cStyle == "Minimal Flat" then
				info.StrokeGrad.Enabled = false
			else
				info.StrokeGrad.Enabled = true
				local edgeStrength = (cStyle == "Dual Border" or cStyle == "Neon Rim") and 0.58 or 0.28
				info.StrokeGrad.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, a:Lerp(Color3.new(1, 1, 1), edgeStrength)),
					ColorSequenceKeypoint.new(0.5, b:Lerp(Color3.new(1, 1, 1), edgeStrength)),
					ColorSequenceKeypoint.new(1, (cStyle == "Dual Border") and a:Lerp(surf, 0.45) or surf:Lerp(deep, 0.35)),
				})
			end
		end
		if info.BevelTop then
			info.BevelTop.BackgroundColor3 = (cStyle == "Neon Rim") and a or glow
			info.BevelTop.Visible = not clean and cStyle ~= "Frosted Matte" and cStyle ~= "Minimal Flat" and cStyle ~= "Flat Matte"
		end
		if not info.Hovered then
			local restBg = Vfx.CardRestAlpha()
			local restSt = Vfx.CardStrokeRest()
			if cStyle == "Compact Dark" then
				restBg = math.min(restBg, 0.08)
				restSt = 0.76
			elseif cStyle == "Minimal Flat" then
				restBg = 0.24
				restSt = 0.96
			elseif cStyle == "Dual Border" or cStyle == "Neon Rim" then
				restSt = 0.38
			end
			if instant then
				card.BackgroundColor3 = surf
				card.BackgroundTransparency = restBg
				if info.Stroke then
					info.Stroke.Transparency = restSt
				end
			else
				Core.Tween(card, { BackgroundColor3 = surf, BackgroundTransparency = restBg }, 0.22)
				if info.Stroke then
					Core.Tween(info.Stroke, { Transparency = restSt }, 0.22)
				end
			end
		end
	end

	function Vfx.PaintStage(info, instant)
		local main = info.Main
		if not main or not main.Parent then
			Vfx.Stages[main] = nil
			return
		end
		local preset = Vfx.GetPreset()
		local acc = DexUI.Theme.Accent
		local glow = DexUI.Theme.Glow or acc
		local deep = DexUI.Theme.AccentDeep or DexUI.Theme.Background
		local bg = DexUI.Theme.Background
		local patPct = math.clamp(tonumber(DexUI.Config.PatternOpacity) or 0.65, 0, 1)
		local vfxOn = DexUI.Config.VfxEnabled ~= false
		local glowOn = vfxOn and DexUI.Config.VfxGlow ~= false
		local sheenOn = vfxOn and DexUI.Config.VfxSheen ~= false
		local partOn = vfxOn and DexUI.Config.VfxParticles ~= false
		local bokehOn = vfxOn and DexUI.Config.VfxBokeh ~= false
		local shimmerOn = vfxOn and DexUI.Config.VfxTitleShimmer ~= false
		local borderOn = vfxOn and DexUI.Config.VfxBorderSweep ~= false
		local customImg = tostring(DexUI.Config.CustomBgImage or "")
		local customPct = math.clamp(tonumber(DexUI.Config.CustomBgOpacity) or 0.38, 0.05, 0.95)
		local winAlpha = Vfx.WindowRestAlpha()

		main.BackgroundColor3 = bg
		if info.Window and info.Window._state == "open" then
			if instant then
				main.BackgroundTransparency = winAlpha
			else
				Core.Tween(main, { BackgroundTransparency = winAlpha }, 0.22)
			end
		end

		if info.BaseGrad then
			info.BaseGrad.Rotation = preset.GradRot or 38
			local dual = preset.DualTone ~= false and DexUI.Config.DualToneEnabled ~= false
			local midCol = dual and glow:Lerp(bg, 0.74) or bg:Lerp(deep, 0.24)
			local endCol = dual and acc:Lerp(bg, 0.84) or bg
			info.BaseGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, deep:Lerp(acc, dual and 0.14 or 0.06)),
				ColorSequenceKeypoint.new(0.48, midCol),
				ColorSequenceKeypoint.new(1, endCol),
			})
			info.BaseGrad.Transparency = NumberSequence.new(preset.DeepCornerAlpha or 0.62)
		end

		if info.CustomBg then
			local hasCustom = customImg ~= ""
			info.CustomBg.Visible = hasCustom
			if hasCustom and info.CustomBg:GetAttribute("DexUILoadedSrc") ~= customImg then
				info.CustomBg:SetAttribute("DexUILoadedSrc", customImg)
				if DexUI.LoadImageAsset then
					DexUI:LoadImageAsset(info.CustomBg, customImg)
				else
					info.CustomBg.Image = customImg
				end
			end
			if hasCustom then
				local targetCustomAlpha = math.clamp(1 - customPct, 0.05, 0.95)
				if instant then
					info.CustomBg.ImageTransparency = targetCustomAlpha
				else
					Core.Tween(info.CustomBg, { ImageTransparency = targetCustomAlpha }, 0.25)
				end
			end
		end

		if info.Topo then
			local hasPat = preset.Pattern ~= nil and preset.Pattern ~= ""
			info.Topo.Visible = hasPat and patPct > 0.01
			if hasPat then
				local tileMult = math.clamp(tonumber(DexUI.Config.PatternScale) or 1, 0.5, 2)
				local baseTile = preset.TileSize or UDim2.fromOffset(128, 128)
				info.Topo.Image = preset.Pattern
				info.Topo.ScaleType = preset.ScaleType or Enum.ScaleType.Crop
				info.Topo.TileSize = UDim2.fromOffset(
					math.max(16, math.round(baseTile.X.Offset * tileMult)),
					math.max(16, math.round(baseTile.Y.Offset * tileMult))
				)
				if info.TopoGrad then
					local dual = DexUI.Config.DualToneEnabled ~= false
					if dual then
						info.Topo.ImageColor3 = Color3.new(1, 1, 1)
						info.TopoGrad.Enabled = true
						info.TopoGrad.Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, acc:Lerp(Color3.new(1, 1, 1), 0.34)),
							ColorSequenceKeypoint.new(1, glow:Lerp(Color3.new(1, 1, 1), 0.34)),
						})
					else
						info.TopoGrad.Enabled = false
						info.Topo.ImageColor3 = acc:Lerp(Color3.new(1, 1, 1), 0.45)
					end
				else
					info.Topo.ImageColor3 = acc:Lerp(Color3.new(1, 1, 1), 0.45)
				end
				local targetPatAlpha = math.clamp(1 - (1 - (preset.PatternAlpha or 0.80)) * (patPct / 0.65), 0.12, 1)
				if instant then
					info.Topo.ImageTransparency = targetPatAlpha
				else
					Core.Tween(info.Topo, { ImageTransparency = targetPatAlpha }, 0.25)
				end
			end
		end

		if info.Deco then
			local hasDeco = preset.Deco ~= nil and preset.Deco ~= ""
			info.Deco.Visible = hasDeco and patPct > 0.05
			if hasDeco then
				info.Deco.Image = preset.Deco
				info.Deco.ImageColor3 = acc
				info.Deco.ImageTransparency = math.clamp(0.84 + (1 - patPct) * 0.14, 0.72, 1)
			end
		end

		if info.Glow then
			info.Glow.Visible = glowOn
			info.Glow.ImageColor3 = deep:Lerp(glow, 0.55)
			local gAlpha = preset.GlowAlpha or 0.44
			if instant then
				info.Glow.ImageTransparency = gAlpha
			else
				Core.Tween(info.Glow, { ImageTransparency = gAlpha }, 0.25)
			end
		end

		if info.Vignette then
			info.Vignette.ImageTransparency = glowOn and 0.56 or (preset.DeepCornerAlpha == 1 and 0.92 or 0.78)
		end

		if info.Bokehs and not info.Bokehs[1] and bokehOn then
			local orbSpecs = {
				{ x = 0.24, y = 0.34, s = 0.48, sp = 0.42, rx = 0.04, ry = 0.03, ph = 0 },
				{ x = 0.78, y = 0.72, s = 0.56, sp = 0.33, rx = 0.05, ry = 0.04, ph = 2.1 },
				{ x = 0.62, y = 0.20, s = 0.36, sp = 0.51, rx = 0.03, ry = 0.05, ph = 4.2 },
			}
			for idx, sp in orbSpecs do
				local orb = Instance.new("ImageLabel")
				orb.Name = "Bokeh" .. idx
				orb.BackgroundTransparency = 1
				orb.AnchorPoint = Vector2.new(0.5, 0.5)
				orb.Position = UDim2.fromScale(sp.x, sp.y)
				orb.Size = UDim2.fromScale(sp.s, sp.s)
				orb.Image = ASSET_ORB
				orb.ZIndex = Z.Glass + 1
				orb.Parent = info.Stage
				table.insert(info.Bokehs, orb)
				table.insert(Vfx.Orbs, {
					Orb = orb,
					BaseX = sp.x,
					BaseY = sp.y,
					Speed = sp.sp,
					RangeX = sp.rx,
					RangeY = sp.ry,
					Phase = sp.ph,
				})
			end
		end

		if info.Spores and not info.Spores[1] and partOn then
			for idx = 1, 10 do
				local sp = Instance.new("ImageLabel")
				sp.Name = "Spore" .. idx
				sp.BackgroundTransparency = 1
				sp.AnchorPoint = Vector2.new(0.5, 0.5)
				local sz = 5 + (idx % 4) * 3
				local bx = 0.07 + ((idx * 0.093) % 0.86)
				sp.Size = UDim2.fromOffset(sz, sz)
				sp.Position = UDim2.fromScale(bx, ((idx * 0.14) % 0.9) + 0.05)
				sp.Image = ASSET_ORB
				sp.ImageColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
				sp.ImageTransparency = 0.55
				sp.ZIndex = Z.Glass + 2
				sp.Parent = info.Stage
				table.insert(info.Spores, sp)
				table.insert(Vfx.Spores, {
					Obj = sp,
					BaseX = bx,
					SpeedY = 0.045 + (idx % 5) * 0.014,
					FreqX = 0.65 + (idx % 3) * 0.25,
					SwayX = 0.018 + (idx % 3) * 0.008,
					Phase = (idx * 0.17) % 1,
					BaseAlpha = 0.42 + (idx % 3) * 0.12,
				})
			end
		end

		if not info.SheenClip and sheenOn and (preset.SheenAlpha or 0.91) < 0.99 then
			local sheenClip, sheenBeam = Vfx.AddSheenSweep(info.Stage, 5.8, Z.Glass + 2, 0.91)
			info.SheenClip = sheenClip
			info.SheenBeam = sheenBeam
		end

		if info.Bokehs then
			local bAlpha = preset.BokehAlpha or 0.87
			local dual = DexUI.Config.DualToneEnabled ~= false
			for idx, orb in info.Bokehs do
				orb.Visible = bokehOn and bAlpha < 0.99
				orb.ImageColor3 = (dual and idx % 2 == 0) and acc or glow
				orb.ImageTransparency = bAlpha
			end
		end

		if info.Spores then
			local dual = DexUI.Config.DualToneEnabled ~= false
			for idx, sp in info.Spores do
				sp.Visible = partOn
				sp.ImageColor3 = (dual and idx % 2 == 0) and acc or glow
			end
		end

		if info.Shadow then
			info.Shadow.Visible = main.Visible and (DexUI.Config.WindowShadowVisible ~= false)
		end

		if info.SheenClip then
			info.SheenClip.Visible = sheenOn and (preset.SheenAlpha or 0.91) < 0.99
		end
		if info.SheenBeam then
			info.SheenBeam.BackgroundColor3 = acc
			info.SheenBeam.BackgroundTransparency = preset.SheenAlpha or 0.91
		end

		if info.BevelTop then
			info.BevelTop.BackgroundColor3 = glow
			info.BevelTop.Visible = glowOn
		end

		if info.MainStroke then
			info.MainStroke.Transparency = (borderOn or Vfx.IsClean()) and 0 or 0.55
		end

		if info.MainStrokeGrad then
			info.MainStrokeGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, glow),
				ColorSequenceKeypoint.new(0.42, acc),
				ColorSequenceKeypoint.new(1, deep:Lerp(acc, 0.3)),
			})
		end

		if info.TitleGrad then
			info.TitleGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, DexUI.Theme.Text),
				ColorSequenceKeypoint.new(0.42, DexUI.Theme.Text),
				ColorSequenceKeypoint.new(0.52, glow),
				ColorSequenceKeypoint.new(0.62, DexUI.Theme.Text),
				ColorSequenceKeypoint.new(1, DexUI.Theme.Text),
			})
			info.TitleGrad.Enabled = shimmerOn
		end

		if info.WindowDot then
			info.WindowDot.BackgroundColor3 = acc
		end

		if info.Shadow then
			info.Shadow.ImageColor3 = Color3.new(0, 0, 0)
		end
	end

	function Vfx.AttachWindowStage(winTable, main, opts)
		local SubFn = {}
		local radius = DexUI.Theme.CornerRadius
		local edge = Instance.new("ImageLabel")
		edge.Name = "WindowShadow"
		edge.BackgroundTransparency = 1
		edge.Image = ASSET_SHADOW
		edge.ImageColor3 = Color3.new(0, 0, 0)
		edge.ImageTransparency = 0.42
		edge.ScaleType = Enum.ScaleType.Slice
		edge.SliceCenter = Rect.new(49, 49, 450, 450)
		edge.AnchorPoint = main.AnchorPoint
		edge.Position = main.Position
		edge.Size = UDim2.new(main.Size.X.Scale, main.Size.X.Offset + 42, main.Size.Y.Scale, main.Size.Y.Offset + 42)
		edge.ZIndex = math.max(0, Z.Window - 1)
		edge.Parent = main.Parent

		function SubFn.syncShadow()
			edge.Position = main.Position
			edge.Size = UDim2.new(main.Size.X.Scale, main.Size.X.Offset + 42, main.Size.Y.Scale, main.Size.Y.Offset + 42)
			edge.Visible = main.Visible
			edge.ImageTransparency = math.clamp(0.42 + math.max(0, main.BackgroundTransparency - 0.1) * 0.72, 0.35, 1)
		end
		winTable._janitor:Add(edge)
		winTable._janitor:Add(main:GetPropertyChangedSignal("Position"):Connect(Core.SafeSignalFn(SubFn.syncShadow)))
		winTable._janitor:Add(main:GetPropertyChangedSignal("Size"):Connect(Core.SafeSignalFn(SubFn.syncShadow)))
		winTable._janitor:Add(main:GetPropertyChangedSignal("Visible"):Connect(Core.SafeSignalFn(SubFn.syncShadow)))
		winTable._janitor:Add(main:GetPropertyChangedSignal("BackgroundTransparency"):Connect(Core.SafeSignalFn(SubFn.syncShadow)))

		local stage = Instance.new("Frame")
		stage.Name = "BgStage"
		stage.BackgroundColor3 = Color3.new(1, 1, 1)
		stage.BackgroundTransparency = 0.35
		stage.BorderSizePixel = 0
		stage.Size = UDim2.fromScale(1, 1)
		stage.ClipsDescendants = true
		stage.ZIndex = Z.Glass
		stage.Parent = main
		Core.Corner(stage, radius)

		local baseGrad = Instance.new("UIGradient")
		baseGrad.Name = "StageGrad"
		baseGrad.Rotation = 38
		baseGrad.Parent = stage

		local topo = Instance.new("ImageLabel")
		topo.Name = "TopoLayer"
		topo.BackgroundTransparency = 1
		topo.AnchorPoint = Vector2.new(0.5, 0.5)
		topo.Position = UDim2.fromScale(0.5, 0.5)
		topo.Size = UDim2.fromScale(1.42, 1.42)
		topo.ScaleType = Enum.ScaleType.Crop
		topo.ZIndex = Z.Glass + 1
		topo.Parent = stage
		Core.Corner(topo, radius)

		local topoGrad = Instance.new("UIGradient")
		topoGrad.Name = "TopoGrad"
		topoGrad.Rotation = 35
		topoGrad.Parent = topo

		local deco = Instance.new("ImageLabel")
		deco.Name = "DecoLayer"
		deco.BackgroundTransparency = 1
		deco.Size = UDim2.new(1, 0, 0, 62)
		deco.ScaleType = Enum.ScaleType.Crop
		deco.ZIndex = Z.Glass + 1
		deco.Visible = false
		deco.Parent = stage

		local glow = Instance.new("ImageLabel")
		glow.Name = "GlowLayer"
		glow.BackgroundTransparency = 1
		glow.AnchorPoint = Vector2.new(0.5, 0.5)
		glow.Position = UDim2.fromScale(0.55, 0.62)
		glow.Size = UDim2.fromScale(1.45, 1.25)
		glow.Image = ASSET_GLOW
		glow.ZIndex = Z.Glass + 1
		glow.Parent = stage

		local vignette = Instance.new("ImageLabel")
		vignette.Name = "Vignette"
		vignette.BackgroundTransparency = 1
		vignette.Size = UDim2.fromScale(1, 1)
		vignette.Image = ASSET_VIGNETTE
		vignette.ImageColor3 = Color3.new(0, 0, 0)
		vignette.ImageTransparency = 0.56
		vignette.ZIndex = Z.Glass + 2
		vignette.Parent = stage
		Core.Corner(vignette, radius)

		local customBg = Instance.new("ImageLabel")
		customBg.Name = "CustomBgLayer"
		customBg.BackgroundTransparency = 1
		customBg.Size = UDim2.fromScale(1, 1)
		customBg.ScaleType = Enum.ScaleType.Crop
		customBg.ImageTransparency = 0.62
		customBg.Visible = false
		customBg.ZIndex = Z.Glass + 1
		customBg.Parent = stage
		Core.Corner(customBg, radius)

		local bokehs = {}
		local spores = {}
		local sheenClip, sheenBeam = nil, nil
		local bevelTop, bevelBot = Vfx.AddBevel3D(main, radius, DexUI.Theme.Glow, 0.4)
		local mainStroke, mainStrokeGrad = Vfx.AddDirectionalStroke(main, 1.35, 0.16, 0.68, 32, true, 0.68)

		local info = {
			Window = winTable,
			Main = main,
			Shadow = edge,
			Stage = stage,
			BaseGrad = baseGrad,
			CustomBg = customBg,
			Topo = topo,
			TopoGrad = topoGrad,
			Deco = deco,
			Glow = glow,
			Vignette = vignette,
			Bokehs = bokehs,
			Spores = spores,
			SheenClip = sheenClip,
			SheenBeam = sheenBeam,
			BevelTop = bevelTop,
			BevelBot = bevelBot,
			MainStroke = mainStroke,
			MainStrokeGrad = mainStrokeGrad,
		}
		Vfx.Stages[main] = info
		Fn.StartTicker()
		return info
	end

	function Vfx.Repaint(instant)
		for instance, spec in Vfx.Lines do
			instance[spec.Property] = DexUI.Tone(spec.Kind)
		end
		for card, info in Vfx.Cards do
			if card.Parent then
				Vfx.PaintCard(info, instant)
			else
				Vfx.Cards[card] = nil
			end
		end
		for main, info in Vfx.Stages do
			if main.Parent then
				Vfx.PaintStage(info, instant)
			else
				Vfx.Stages[main] = nil
			end
		end
		for tile, tInfo in Vfx.Tiles do
			if tile.Parent then
				local acc = DexUI.Theme.Accent
				local glow = DexUI.Theme.Glow or acc
				if instant then
					tInfo.Tile.BackgroundColor3 = acc
					tInfo.Stroke.Color = acc
					if not tInfo.KeepColor then
						tInfo.Glyph.ImageColor3 = glow
					end
				else
					Core.Tween(tInfo.Tile, { BackgroundColor3 = acc }, 0.22)
					Core.Tween(tInfo.Stroke, { Color = acc }, 0.22)
					if not tInfo.KeepColor then
						Core.Tween(tInfo.Glyph, { ImageColor3 = glow }, 0.22)
					end
				end
			else
				Vfx.Tiles[tile] = nil
			end
		end
		for _, sw in Vfx.Sweeps do
			if sw.Beam and sw.Beam.Parent then
				sw.Beam.BackgroundColor3 = DexUI.Theme.Accent
			end
		end
		local dualA, dualB = Vfx.DualColorPair()
		for grad in Vfx.DualGrads do
			if grad and grad.Parent then
				grad.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, dualA),
					ColorSequenceKeypoint.new(1, dualB),
				})
			else
				Vfx.DualGrads[grad] = nil
			end
		end
		for card, renderFn in Vfx.ToggleRenderers do
			if card and card.Parent then
				pcall(renderFn)
			else
				Vfx.ToggleRenderers[card] = nil
			end
		end
		if Fn.ShouldRunTicker() then
			Fn.StartTicker()
		end
	end

	function Vfx.Destroy()
		if Vfx.Conn then
			Vfx.Conn:Disconnect()
			Vfx.Conn = nil
		end
		if Vfx.FontConn then
			Vfx.FontConn:Disconnect()
			Vfx.FontConn = nil
		end
		table.clear(Vfx.Grads)
		table.clear(Vfx.Sweeps)
		table.clear(Vfx.Orbs)
		table.clear(Vfx.Spores)
		table.clear(Vfx.Waves)
	end

	function Vfx.RefreshGlass()
		Vfx.Repaint(false)
	end

	function Fn.CleanupWorldLighting()
		for _, n in {
			"DexUI_VfxBloom",
			"DexUI_VfxBlur",
			"DexUI_VfxRays",
			"DexUI_VfxColor",
			"DexUI_VfxDOF",
			"DexUI_VfxAtmosphere",
		} do
			local eff = Lighting:FindFirstChild(n)
			if eff then
				pcall(function()
					eff:Destroy()
				end)
			end
		end
	end

	local SHADER_PRESETS = {
		["Default (Off)"] = false,
		["Crisp Studio"] = {
			Bloom = 0.25,
			Contrast = 0.12,
			Saturation = 0.10,
			Brightness = 0.02,
			Tint = Color3.fromRGB(246, 250, 255),
		},
		["Cyber Neon"] = {
			Bloom = 0.72,
			Contrast = 0.24,
			Saturation = 0.36,
			Brightness = 0.01,
			Tint = Color3.fromRGB(224, 240, 255),
		},
		["Warm Golden"] = {
			Bloom = 0.38,
			Rays = 0.38,
			Contrast = 0.08,
			Saturation = 0.18,
			Brightness = 0.03,
			Tint = Color3.fromRGB(255, 242, 222),
		},
		["Soft Pastel"] = {
			Bloom = 0.32,
			Contrast = 0.04,
			Saturation = 0.18,
			Brightness = 0.05,
			Tint = Color3.fromRGB(248, 242, 255),
			Atmosphere = 0.18,
		},
		["Cinematic Dark"] = {
			Contrast = 0.26,
			Saturation = -0.10,
			Brightness = -0.05,
			Tint = Color3.fromRGB(224, 234, 248),
			Atmosphere = 0.34,
			DOF = 0.30,
		},
		["Midnight Frost"] = {
			Bloom = 0.42,
			Contrast = 0.18,
			Saturation = 0.08,
			Brightness = -0.02,
			Tint = Color3.fromRGB(212, 236, 255),
			Atmosphere = 0.28,
		},
		["Synthwave Dusk"] = {
			Bloom = 0.68,
			Rays = 0.25,
			Contrast = 0.20,
			Saturation = 0.32,
			Brightness = 0,
			Tint = Color3.fromRGB(250, 224, 255),
		},
		["Emerald Haze"] = {
			Bloom = 0.40,
			Contrast = 0.12,
			Saturation = 0.20,
			Brightness = 0.02,
			Tint = Color3.fromRGB(224, 255, 238),
			Atmosphere = 0.26,
		},
		["Volcanic Ember"] = {
			Bloom = 0.56,
			Rays = 0.42,
			Contrast = 0.24,
			Saturation = 0.26,
			Brightness = -0.02,
			Tint = Color3.fromRGB(255, 222, 210),
		},
		["Arctic Daylight"] = {
			Bloom = 0.22,
			Rays = 0.18,
			Contrast = 0.08,
			Saturation = 0.06,
			Brightness = 0.06,
			Tint = Color3.fromRGB(242, 250, 255),
		},
		["Mono Noir"] = {
			Contrast = 0.34,
			Saturation = -0.92,
			Brightness = -0.03,
			Tint = Color3.fromRGB(240, 242, 246),
		},
		["Violet Dream"] = {
			Bloom = 0.52,
			Contrast = 0.14,
			Saturation = 0.24,
			Brightness = 0.02,
			Tint = Color3.fromRGB(234, 222, 255),
			DOF = 0.24,
		},
		["Sakura Mist"] = {
			Bloom = 0.44,
			Contrast = 0.06,
			Saturation = 0.22,
			Brightness = 0.04,
			Tint = Color3.fromRGB(255, 230, 242),
			Atmosphere = 0.22,
		},
		["Deep Ocean"] = {
			Bloom = 0.30,
			Contrast = 0.16,
			Saturation = 0.14,
			Brightness = -0.03,
			Tint = Color3.fromRGB(208, 242, 250),
			Atmosphere = 0.36,
		},
		["Vintage Film"] = {
			Contrast = 0.14,
			Saturation = -0.24,
			Brightness = 0.01,
			Tint = Color3.fromRGB(255, 242, 218),
			DOF = 0.18,
		},
	}

	function Fn.ApplyWorldLighting()
		local presetName = tostring(DexUI.Config.WorldShaderPreset or "Default (Off)")
		local mood = SHADER_PRESETS[presetName]
		local hasWorldVfx = DexUI.Config.WorldVfxEnabled == true
		if DexUI._Unloaded or (not hasWorldVfx and not mood) then
			Fn.CleanupWorldLighting()
			return
		end
		local bloomVal = math.clamp(math.max(hasWorldVfx and (tonumber(DexUI.Config.WorldBloom) or 0) or 0, mood and mood.Bloom or 0), 0, 2)
		if bloomVal > 0.01 then
			local bl = Lighting:FindFirstChild("DexUI_VfxBloom")
			if not bl then
				bl = Instance.new("BloomEffect")
				bl.Name = "DexUI_VfxBloom"
				bl.Parent = Lighting
			end
			bl.Enabled = true
			bl.Intensity = bloomVal
			bl.Size = 22
			bl.Threshold = 1.05
		else
			local bl = Lighting:FindFirstChild("DexUI_VfxBloom")
			if bl then bl:Destroy() end
		end
		local blurVal = hasWorldVfx and math.clamp(tonumber(DexUI.Config.WorldBlur) or 0, 0, 24) or 0
		if blurVal > 0.25 then
			local bu = Lighting:FindFirstChild("DexUI_VfxBlur")
			if not bu then
				bu = Instance.new("BlurEffect")
				bu.Name = "DexUI_VfxBlur"
				bu.Parent = Lighting
			end
			bu.Enabled = true
			bu.Size = blurVal
		else
			local bu = Lighting:FindFirstChild("DexUI_VfxBlur")
			if bu then bu:Destroy() end
		end
		local rayVal = math.clamp(math.max(hasWorldVfx and (tonumber(DexUI.Config.WorldRays) or 0) or 0, mood and mood.Rays or 0), 0, 1)
		if rayVal > 0.01 then
			local sr = Lighting:FindFirstChild("DexUI_VfxRays")
			if not sr then
				sr = Instance.new("SunRaysEffect")
				sr.Name = "DexUI_VfxRays"
				sr.Parent = Lighting
			end
			sr.Enabled = true
			sr.Intensity = rayVal * 0.25
			sr.Spread = 0.72
		else
			local sr = Lighting:FindFirstChild("DexUI_VfxRays")
			if sr then sr:Destroy() end
		end
		local colorVal = hasWorldVfx and math.clamp(tonumber(DexUI.Config.WorldColorBoost) or 0, 0, 1) or 0
		if colorVal > 0.01 or (mood and (mood.Saturation or mood.Contrast or mood.Brightness or mood.Tint)) then
			local cc = Lighting:FindFirstChild("DexUI_VfxColor")
			if not cc then
				cc = Instance.new("ColorCorrectionEffect")
				cc.Name = "DexUI_VfxColor"
				cc.Parent = Lighting
			end
			cc.Enabled = true
			cc.Saturation = (mood and mood.Saturation or 0) + (colorVal * 0.28)
			cc.Contrast = (mood and mood.Contrast or 0) + (colorVal * 0.14)
			cc.Brightness = (mood and mood.Brightness or 0) + (colorVal * 0.02)
			cc.TintColor = (mood and mood.Tint) or Color3.new(1, 1, 1)
		else
			local cc = Lighting:FindFirstChild("DexUI_VfxColor")
			if cc then cc:Destroy() end
		end
		local dofVal = math.clamp(math.max(hasWorldVfx and (tonumber(DexUI.Config.WorldDOF) or 0) or 0, mood and mood.DOF or 0), 0, 1)
		if dofVal > 0.01 then
			local df = Lighting:FindFirstChild("DexUI_VfxDOF")
			if not df then
				df = Instance.new("DepthOfFieldEffect")
				df.Name = "DexUI_VfxDOF"
				df.Parent = Lighting
			end
			df.Enabled = true
			df.FocusDistance = 26
			df.InFocusRadius = 24
			df.NearIntensity = 0
			df.FarIntensity = math.clamp(dofVal * 0.65, 0, 0.85)
		else
			local df = Lighting:FindFirstChild("DexUI_VfxDOF")
			if df then df:Destroy() end
		end
		local atmoVal = math.clamp(math.max(hasWorldVfx and (tonumber(DexUI.Config.WorldAtmosphere) or 0) or 0, mood and mood.Atmosphere or 0), 0, 1)
		if atmoVal > 0.01 then
			local at = Lighting:FindFirstChild("DexUI_VfxAtmosphere")
			if not at then
				at = Instance.new("Atmosphere")
				at.Name = "DexUI_VfxAtmosphere"
				at.Parent = Lighting
			end
			at.Density = math.clamp(atmoVal * 0.32, 0.05, 0.45)
			at.Offset = 0.2
			at.Haze = atmoVal * 2.2
			at.Glare = atmoVal * 0.22
		else
			local at = Lighting:FindFirstChild("DexUI_VfxAtmosphere")
			if at then at:Destroy() end
		end
	end

	function Vfx.Destroy()
		if Vfx.Conn then
			pcall(function()
				Vfx.Conn:Disconnect()
			end)
			Vfx.Conn = nil
		end
		if Vfx.FontConn then
			pcall(function()
				Vfx.FontConn:Disconnect()
			end)
			Vfx.FontConn = nil
		end
		Fn.CleanupWorldLighting()
		table.clear(Vfx.Grads)
		table.clear(Vfx.Sweeps)
		table.clear(Vfx.Orbs)
		table.clear(Vfx.Spores)
		table.clear(Vfx.Waves)
	end

	function DexUI:GetBackgroundThemes()
		return table.clone(BG_ORDER)
	end

	function DexUI:GetBackgroundTheme()
		return DexUI.Config.BackgroundTheme or "None"
	end

	function DexUI:SetBackgroundTheme(name, instant)
		if type(name) == "string" and BG_PRESETS[name] then
			DexUI.Config.BackgroundTheme = name
			Vfx.Repaint(instant)
			return true
		end
		return false
	end

	function DexUI:SetBackgroundImage(source, instant)
		DexUI.Config.CustomBgImage = tostring(source or ""):gsub("^%s+", ""):gsub("%s+$", "")
		Vfx.Repaint(instant)
		return DexUI.Config.CustomBgImage
	end

	function DexUI:GetBackgroundImage()
		return tostring(DexUI.Config.CustomBgImage or "")
	end

	function DexUI:SetBackgroundImageOpacity(value)
		local n = tonumber(value) or 38
		if n > 1 then n = n / 100 end
		DexUI.Config.CustomBgOpacity = math.clamp(n, 0.05, 0.95)
		Vfx.Repaint(false)
		return DexUI.Config.CustomBgOpacity
	end

	function DexUI:SetPatternOpacity(value)
		local n = tonumber(value) or 65
		if n > 1 then
			n = n / 100
		end
		DexUI.Config.PatternOpacity = math.clamp(n, 0, 1)
		Vfx.Repaint(false)
		return DexUI.Config.PatternOpacity
	end

	function DexUI:SetPatternScale(scale)
		local n = tonumber(scale) or 1
		if n > 10 then
			n = n / 100
		end
		DexUI.Config.PatternScale = math.clamp(n, 0.5, 2)
		Vfx.Repaint(false)
		return DexUI.Config.PatternScale
	end

	function DexUI:GetCornerStyles()
		return { "Sharp", "Technical", "Sleek", "Rounded", "Smooth", "Soft Pill" }
	end

	function DexUI:SetCornerStyle(style)
		local map = { Sharp = 4, Technical = 6, Sleek = 10, Rounded = 14, Smooth = 18, ["Soft Pill"] = 22 }
		local pick = map[style] and style or "Rounded"
		local rad = map[pick]
		DexUI.Config.CornerStyle = pick
		DexUI.Theme.CornerRadius = rad
		for _, w in DexUI._Windows do
			if w._mainCorner then
				w._mainCorner.CornerRadius = UDim.new(0, rad)
			end
			if w._stageInfo then
				for _, child in { w._stageInfo.Stage, w._stageInfo.Topo, w._stageInfo.Vignette, w._stageInfo.CustomBg } do
					if child then
						local c = child:FindFirstChildOfClass("UICorner")
						if c then c.CornerRadius = UDim.new(0, rad) end
					end
				end
			end
		end
		return pick
	end

	function DexUI:GetCardStyles()
		return { "Clean", "Elevated Glass", "Dual Border", "Frosted Matte", "Neon Rim", "Compact Dark", "Minimal Flat" }
	end

	function DexUI:SetCardStyle(style)
		DexUI.Config.CardStyle = tostring(style or "Clean")
		Vfx.Repaint(false)
		return DexUI.Config.CardStyle
	end

	function DexUI:GetTabIndicatorStyles()
		return { "Clean", "Dual Pill", "Glow Bar Only", "Full Gradient", "Soft Ghost", "Neon Frame" }
	end

	function DexUI:SetTabIndicatorStyle(style)
		DexUI.Config.TabIndicatorStyle = tostring(style or "Clean")
		for _, w in DexUI._Windows do
			if w._RefreshTabIndicatorStyle then
				w:_RefreshTabIndicatorStyle()
			end
		end
		return DexUI.Config.TabIndicatorStyle
	end

	function DexUI:GetMotionSpeeds()
		return { "Instant", "Snappy", "Smooth", "Cinematic" }
	end

	function DexUI:SetMotionSpeed(preset)
		local scales = { Instant = 0.08, Snappy = 0.65, Smooth = 1, Cinematic = 1.55 }
		local key = scales[preset] and preset or "Smooth"
		DexUI.Config.MotionSpeed = key
		DexUI.Config.MotionSpeedMultiplier = scales[key]
		return key
	end

	function DexUI:SetWindowShadowVisible(enabled)
		DexUI.Config.WindowShadowVisible = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.WindowShadowVisible
	end

	function DexUI:SetWatermarkEnabled(enabled)
		DexUI.Config.WatermarkEnabled = enabled ~= false
		for _, w in DexUI._Windows do
			if w._watermark then
				w._watermark.Visible = DexUI.Config.WatermarkEnabled
			end
		end
		return DexUI.Config.WatermarkEnabled
	end

	function DexUI:SetFloatingButtonRingSpeed(degPerSec)
		local n = math.clamp(tonumber(degPerSec) or 92, 0, 220)
		DexUI.Config.FloatingRingSpeed = n
		return n
	end

	function DexUI:SetMiniUiConfig(patch)
		if type(patch) == "table" then
			if patch.Opacity ~= nil then
				local v = tonumber(patch.Opacity) or 4
				if v > 1 then v = v / 100 end
				DexUI.Config.MiniUiOpacity = math.clamp(v, 0, 0.5)
			end
			if patch.Scale ~= nil then
				DexUI.Config.MiniUiScale = math.clamp(tonumber(patch.Scale) or 1, 0.85, 1.25)
			end
			if patch.CornerRadius ~= nil then
				DexUI.Config.MiniUiCornerRadius = math.clamp(math.round(tonumber(patch.CornerRadius) or 14), 8, 22)
			end
			if patch.BorderFlow ~= nil then
				DexUI.Config.MiniUiBorderFlow = patch.BorderFlow == true
			end
			if patch.Sheen ~= nil then
				DexUI.Config.MiniUiSheen = patch.Sheen == true
			end
			if patch.Pulse ~= nil then
				DexUI.Config.MiniUiPulse = patch.Pulse == true
			end
			if patch.TextAlign == "Left" or patch.TextAlign == "Center" then
				DexUI.Config.MiniUiTextAlign = patch.TextAlign
			end
			if patch.StartExpanded ~= nil then
				DexUI.Config.MiniUiStartExpanded = patch.StartExpanded == true
			end
		end
		if type(DexUI._DynamicIslands) == "table" then
			for isl in DexUI._DynamicIslands do
				if type(isl) == "table" and type(isl.ApplyConfig) == "function" then
					pcall(isl.ApplyConfig, isl)
				end
			end
		end
		return DexUI.Config
	end

	function DexUI:SetTopbarGameVisible(enabled)
		DexUI.Config.ShowGameBadge = enabled ~= false
		for _, w in DexUI._Windows do
			if w._gamePill then
				w._gamePill.Visible = DexUI.Config.ShowGameBadge
			end
		end
		return DexUI.Config.ShowGameBadge
	end

	function DexUI:SetSearchButtonVisible(enabled)
		DexUI.Config.ShowSearchButton = enabled ~= false
		for _, w in DexUI._Windows do
			if w._searchBtn then
				w._searchBtn.Visible = DexUI.Config.ShowSearchButton
			end
		end
		return DexUI.Config.ShowSearchButton
	end

	function DexUI:SetWindowOpacity(value)
		local n = tonumber(value) or 8
		if n > 1 then
			n = n / 100
		end
		DexUI.Config.WindowOpacity = math.clamp(n, 0.02, 0.65)
		Core.UpdateAllAcrylic()
		Vfx.Repaint(false)
		return DexUI.Config.WindowOpacity
	end

	function DexUI:SetVfxEnabled(enabled)
		DexUI.Config.VfxEnabled = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.VfxEnabled
	end

	function DexUI:SetBorderSweepEnabled(enabled)
		DexUI.Config.VfxBorderSweep = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.VfxBorderSweep
	end

	function DexUI:SetSheenEnabled(enabled)
		DexUI.Config.VfxSheen = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.VfxSheen
	end

	function DexUI:SetParticlesEnabled(enabled)
		DexUI.Config.VfxParticles = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.VfxParticles
	end

	function DexUI:SetGlowEnabled(enabled)
		DexUI.Config.VfxGlow = enabled ~= false
		Vfx.Repaint(false)
		return DexUI.Config.VfxGlow
	end

	function DexUI:SetRipplesEnabled(enabled)
		DexUI.Config.VfxRipples = enabled ~= false
		return DexUI.Config.VfxRipples
	end

	function DexUI:SetWorldVfxEnabled(enabled)
		DexUI.Config.WorldVfxEnabled = enabled == true
		Fn.ApplyWorldLighting()
		return DexUI.Config.WorldVfxEnabled
	end

	function DexUI:SetWorldBloom(value)
		local n = tonumber(value) or 35
		if n > 2 then n = n / 100 end
		DexUI.Config.WorldBloom = math.clamp(n, 0, 2)
		Fn.ApplyWorldLighting()
		return DexUI.Config.WorldBloom
	end

	function DexUI:SetWorldBlur(value)
		DexUI.Config.WorldBlur = math.clamp(tonumber(value) or 0, 0, 24)
		Fn.ApplyWorldLighting()
		return DexUI.Config.WorldBlur
	end

	function DexUI:SetWorldRays(value)
		local n = tonumber(value) or 0
		if n > 1 then n = n / 100 end
		DexUI.Config.WorldRays = math.clamp(n, 0, 1)
		Fn.ApplyWorldLighting()
		return DexUI.Config.WorldRays
	end

	function DexUI:GetUiVfxOptions()
		return {
			"Border Glow Sweep",
			"Light Sheen Sweep",
			"Floating Particles",
			"Ambient Bokeh Orbs",
			"Top Edge Bevel",
			"Title Shimmer",
			"Click Ripples",
		}
	end

	function DexUI:SetUiVfxList(selected)
		local map = {}
		if type(selected) == "table" then
			for _, name in selected do
				map[tostring(name)] = true
			end
		end
		DexUI.Config.VfxBorderSweep = map["Border Glow Sweep"] == true
		DexUI.Config.VfxSheen = map["Light Sheen Sweep"] == true
		DexUI.Config.VfxParticles = map["Floating Particles"] == true
		DexUI.Config.VfxBokeh = map["Ambient Bokeh Orbs"] == true
		DexUI.Config.VfxGlow = map["Top Edge Bevel"] == true
		DexUI.Config.VfxTitleShimmer = map["Title Shimmer"] == true
		DexUI.Config.VfxRipples = map["Click Ripples"] == true
		DexUI.Config.VfxEnabled = (next(map) ~= nil)
		Vfx.Repaint(false)
		return selected
	end

	function DexUI:GetUiVfxPresets()
		return { "Fluent Clean", "Minimal", "Studio Crisp", "Balanced", "Cyber Glow", "Glass Ambient", "Ultra (Full)", "Performance (Off)" }
	end

	function DexUI:ApplyVfxPreset(preset)
		if preset == "Ultra (Full)" then
			return DexUI:SetUiVfxList(DexUI:GetUiVfxOptions())
		elseif preset == "Fluent Clean" then
			return DexUI:SetUiVfxList({ "Click Ripples" })
		elseif preset == "Cyber Glow" then
			return DexUI:SetUiVfxList({
				"Border Glow Sweep",
				"Light Sheen Sweep",
				"Ambient Bokeh Orbs",
				"Top Edge Bevel",
				"Title Shimmer",
				"Click Ripples",
			})
		elseif preset == "Balanced" then
			return DexUI:SetUiVfxList({
				"Border Glow Sweep",
				"Light Sheen Sweep",
				"Floating Particles",
				"Top Edge Bevel",
				"Title Shimmer",
				"Click Ripples",
			})
		elseif preset == "Studio Crisp" then
			return DexUI:SetUiVfxList({ "Border Glow Sweep", "Light Sheen Sweep", "Top Edge Bevel", "Click Ripples" })
		elseif preset == "Glass Ambient" then
			return DexUI:SetUiVfxList({ "Floating Particles", "Ambient Bokeh Orbs", "Top Edge Bevel" })
		elseif preset == "Minimal" then
			return DexUI:SetUiVfxList({ "Top Edge Bevel", "Click Ripples" })
		elseif preset == "Performance (Off)" then
			return DexUI:SetUiVfxList({})
		end
		return nil
	end

	function DexUI:GetWorldVfxOptions()
		return {
			"Bloom Glow",
			"Camera Depth Blur",
			"Sun Rays",
			"Color Vibrant",
			"Depth Of Field",
			"Atmospheric Haze",
		}
	end

	function DexUI:GetShaderPresets()
		return {
			"Default (Off)",
			"Crisp Studio",
			"Cyber Neon",
			"Warm Golden",
			"Soft Pastel",
			"Cinematic Dark",
			"Midnight Frost",
			"Synthwave Dusk",
			"Emerald Haze",
			"Volcanic Ember",
			"Arctic Daylight",
			"Mono Noir",
			"Violet Dream",
			"Sakura Mist",
			"Deep Ocean",
			"Vintage Film",
		}
	end

	function DexUI:SetShaderPreset(name)
		local picked = tostring(name or "Default (Off)")
		if SHADER_PRESETS[picked] == nil then
			picked = "Default (Off)"
		end
		DexUI.Config.WorldShaderPreset = picked
		Fn.ApplyWorldLighting()
		return picked
	end

	local WorldSelectedSet = { ["Bloom Glow"] = true }
	local WorldIntensityLevel = "Off"
	local WorldStrengthPct = 0
	function Fn.SyncWorldFromState()
		local mult = 0
		if WorldStrengthPct > 0 then
			mult = (WorldStrengthPct / 100) * 1.35
		else
			local scales = { Off = 0, Subtle = 0.35, Medium = 0.65, Cinematic = 1.0, Ultra = 1.35 }
			mult = scales[WorldIntensityLevel] or 0
		end
		DexUI.Config.WorldVfxEnabled = mult > 0 and next(WorldSelectedSet) ~= nil
		DexUI.Config.WorldBloom = WorldSelectedSet["Bloom Glow"] and (0.45 * mult) or 0
		DexUI.Config.WorldBlur = WorldSelectedSet["Camera Depth Blur"] and math.round(4 * mult) or 0
		DexUI.Config.WorldRays = WorldSelectedSet["Sun Rays"] and math.clamp(0.45 * mult, 0, 1) or 0
		DexUI.Config.WorldColorBoost = WorldSelectedSet["Color Vibrant"] and math.clamp(0.5 * mult, 0, 1) or 0
		DexUI.Config.WorldDOF = WorldSelectedSet["Depth Of Field"] and math.clamp(0.55 * mult, 0, 1) or 0
		DexUI.Config.WorldAtmosphere = WorldSelectedSet["Atmospheric Haze"] and math.clamp(0.5 * mult, 0, 1) or 0
		Fn.ApplyWorldLighting()
	end

	function DexUI:SetWorldVfxList(selected)
		WorldSelectedSet = {}
		if type(selected) == "table" then
			for _, name in selected do
				WorldSelectedSet[tostring(name)] = true
			end
		end
		if next(WorldSelectedSet) ~= nil and WorldStrengthPct <= 0 and WorldIntensityLevel == "Off" then
			WorldIntensityLevel = "Subtle"
			WorldStrengthPct = 25
		end
		Fn.SyncWorldFromState()
	end

	function DexUI:SetWorldVfxIntensity(level)
		WorldIntensityLevel = tostring(level or "Off")
		local mapPct = { Off = 0, Subtle = 25, Medium = 50, Cinematic = 75, Ultra = 100 }
		WorldStrengthPct = mapPct[WorldIntensityLevel] or 0
		Fn.SyncWorldFromState()
		return WorldIntensityLevel
	end

	function DexUI:SetWorldVfxStrength(pct)
		WorldStrengthPct = math.clamp(math.round(tonumber(pct) or 0), 0, 100)
		if WorldStrengthPct <= 0 then
			WorldIntensityLevel = "Off"
		end
		Fn.SyncWorldFromState()
		return WorldStrengthPct
	end

	function DexUI:SetGhostVisible()
		return false
	end

	function DexUI:SetGhostText()
		return ""
	end
end

local WHEEL_STEP = 56

local isGuiChainVisible; isGuiChainVisible = function(inst, rootBound)
	local cur = inst
	while cur and cur ~= rootBound do
		if cur:IsA("GuiObject") then
			if not cur.Visible then
				return false
			end
		elseif cur:IsA("ScreenGui") then
			if not cur.Enabled then
				return false
			end
		end
		cur = cur.Parent
	end
	return cur ~= nil and inst.AbsoluteSize.X > 2 and inst.AbsoluteSize.Y > 2
end

local pointInsideGui; pointInsideGui = function(inst, mx, my)
	local pos = inst.AbsolutePosition
	local sz = inst.AbsoluteSize
	return mx >= pos.X and mx <= pos.X + sz.X and my >= pos.Y and my <= pos.Y + sz.Y
end

local guiHierarchyScore; guiHierarchyScore = function(inst)
	local score = (inst.ZIndex or 0) * 100
	local depth = 0
	local cur = inst
	while cur and depth < 40 do
		depth += 1
		if cur:IsA("GuiObject") then
			score += (cur.ZIndex or 0)
		end
		cur = cur.Parent
	end
	return score * 64 + depth
end

function Core.EnsureWheelGuard()
	if DexUI._WheelGuardBound or DexUI._Unloaded then
		return
	end
	DexUI._WheelGuardBound = true
	DexUI._ScrollFrames = DexUI._ScrollFrames or setmetatable({}, { __mode = "k" })
	DexUI._WheelSurfaces = DexUI._WheelSurfaces or setmetatable({}, { __mode = "k" })

	local actionName = "DexUI_WheelGuard_" .. HttpService:GenerateGUID(false):sub(1, 8)
	local onWheel; onWheel = function(_, _, input)
		if DexUI._Unloaded or not DexUI._Root then
			return Enum.ContextActionResult.Pass
		end
		local okLoc, mLoc = pcall(UserInputService.GetMouseLocation, UserInputService)
		if not okLoc then
			return Enum.ContextActionResult.Pass
		end
		local inset = GuiService:GetGuiInset()
		local mx, my = mLoc.X - inset.X, mLoc.Y - inset.Y
		local root = DexUI._Root

		local bestSf, bestScore = nil, -1
		local overSurface = false

		for sf in DexUI._ScrollFrames do
			if sf.Parent and isGuiChainVisible(sf, root) and pointInsideGui(sf, mx, my) then
				overSurface = true
				if sf.ScrollingEnabled then
					local sc = guiHierarchyScore(sf)
					if sc > bestScore then
						bestScore = sc
						bestSf = sf
					end
				end
			end
		end

		if not overSurface then
			for _, win in DexUI._Windows do
				local gui = win and win._gui
				if gui and gui.Parent and not win._destroyed and win._state ~= "closed" and isGuiChainVisible(gui, root) and pointInsideGui(gui, mx, my) then
					overSurface = true
					if not bestSf and win._currentTab then
						local tab = win._currentTab
						local subIdx = tab.SelectedSubTab
						local activeSub = subIdx and tab._subTabs and tab._subTabs[subIdx]
						local cand = (activeSub and activeSub._page) or tab._page
						if cand and cand.Parent and cand.ScrollingEnabled and isGuiChainVisible(cand, root) then
							bestSf = cand
						end
					end
					break
				end
			end
		end

		if not overSurface then
			for surf in DexUI._WheelSurfaces do
				if surf.Parent and isGuiChainVisible(surf, root) and pointInsideGui(surf, mx, my) then
					overSurface = true
					break
				end
			end
		end

		if not overSurface then
			return Enum.ContextActionResult.Pass
		end

		local delta = input and input.Position and input.Position.Z or 0
		if bestSf and bestSf.Parent and math.abs(delta) > 1e-4 then
			if bestSf.ScrollingDirection == Enum.ScrollingDirection.X then
				local maxX = math.max(0, bestSf.AbsoluteCanvasSize.X - bestSf.AbsoluteWindowSize.X)
				if maxX > 0 then
					bestSf.CanvasPosition = Vector2.new(math.clamp(bestSf.CanvasPosition.X - delta * WHEEL_STEP, 0, maxX), bestSf.CanvasPosition.Y)
				end
			else
				local maxY = math.max(0, bestSf.AbsoluteCanvasSize.Y - bestSf.AbsoluteWindowSize.Y)
				if maxY > 0 then
					bestSf.CanvasPosition = Vector2.new(bestSf.CanvasPosition.X, math.clamp(bestSf.CanvasPosition.Y - delta * WHEEL_STEP, 0, maxY))
				end
			end
		end

		return Enum.ContextActionResult.Sink
	end

	pcall(function()
		ContextActionService:BindActionAtPriority(
			actionName,
			onWheel,
			false,
			Enum.ContextActionPriority.High.Value + 5000,
			Enum.UserInputType.MouseWheel
		)
	end)

	LibJanitor:Add(function()
		pcall(function()
			ContextActionService:UnbindAction(actionName)
		end)
		DexUI._WheelGuardBound = false
	end)
end

function Core.RegisterWheelSurface(inst)
	if inst then
		DexUI._WheelSurfaces = DexUI._WheelSurfaces or setmetatable({}, { __mode = "k" })
		DexUI._WheelSurfaces[inst] = true
		Core.EnsureWheelGuard()
	end
end

function Core.AddScrollbar(scroll)
	scroll.ScrollBarThickness = 0
	scroll.ScrollBarImageTransparency = 1
	scroll.VerticalScrollBarInset = Enum.ScrollBarInset.None
	scroll.HorizontalScrollBarInset = Enum.ScrollBarInset.None
	scroll.Active = true
	scroll.ElasticBehavior = Enum.ElasticBehavior.Never
	DexUI._ScrollFrames = DexUI._ScrollFrames or setmetatable({}, { __mode = "k" })
	DexUI._ScrollFrames[scroll] = true
	Core.EnsureWheelGuard()
end

function Core.AddContentScrollThumb(scroll, listLayout, thumbParent, janitor)
	local Fn = {}
	local thumb = Instance.new("Frame")
	thumb.Name = "ContentScrollThumb"
	thumb.BackgroundColor3 = DexUI.Theme.TextDim

	thumb.BackgroundTransparency = 1
	thumb.BorderSizePixel = 0
	thumb.AnchorPoint = Vector2.new(1, 0)
	thumb.Size = UDim2.new(0, 3, 0, 40)
	thumb.Visible = false
	thumb.ZIndex = (scroll.ZIndex or 0) + 6
	thumb.Parent = thumbParent
	Core.Corner(thumb, 2)
	Core.Role(thumb, "TextDim")

	local thumbShown = false
	local hideAt = 0
	local fadeLoop = false
	function Fn.flashThumb()
		if not DexUI.Config.ShowScrollbars or not thumb.Visible then
			return
		end
		hideAt = os.clock() + 0.95
		if not thumbShown then
			thumbShown = true
			thumb.BackgroundColor3 = DexUI.Theme.Accent
			Core.Tween(thumb, { BackgroundTransparency = 0.45 }, 0.1)
		end
		if not fadeLoop then
			fadeLoop = true
			Core.SafeSpawn(function()
				while thumb.Parent and os.clock() < hideAt do
					task.wait(math.max(0.1, hideAt - os.clock()))
				end
				fadeLoop = false
				thumbShown = false
				if thumb.Parent then
					Core.Tween(thumb, { BackgroundTransparency = 1 }, 0.28)
				end
			end)
		end
	end

	local MARGIN = 4

	function Fn.refreshThumb()
		if not DexUI.Config.ShowScrollbars then
			thumb.Visible = false
			thumb.BackgroundTransparency = 1
			thumbShown = false
			return
		end
		if not thumbParent.Visible then
			thumb.Visible = false
			thumbShown = false
			return
		end
		local windowH = scroll.AbsoluteWindowSize.Y
		local canvasH = scroll.AbsoluteCanvasSize.Y
		local overflow = canvasH - windowH
		if overflow <= 8 or windowH <= 0 then
			thumb.Visible = false
			thumbShown = false
			return
		end
		local trackH = windowH - MARGIN * 2
		if trackH <= 0 then
			thumb.Visible = false
			thumbShown = false
			return
		end
		local parentPos, parentSize = thumbParent.AbsolutePosition, thumbParent.AbsoluteSize
		if parentSize.X <= 0 or parentSize.Y <= 0 then
			thumb.Visible = false
			thumbShown = false
			return
		end
		local thumbH = math.min(trackH, math.max(30, trackH * (windowH / canvasH)))
		local maxThumbY = trackH - thumbH
		local ratio = math.clamp(scroll.CanvasPosition.Y / overflow, 0, 1)
		local topY = (scroll.AbsolutePosition.Y - parentPos.Y) + MARGIN + maxThumbY * ratio
		local rightX = (scroll.AbsolutePosition.X + scroll.AbsoluteSize.X) - parentPos.X - MARGIN
		thumb.Visible = true
		thumb.Size = UDim2.new(0, 3, thumbH / parentSize.Y, 0)
		thumb.Position = UDim2.new(rightX / parentSize.X, 0, topY / parentSize.Y, 0)
	end

	local queued = false
	function Fn.queueRefresh()
		if queued then
			return
		end
		queued = true
		Core.QueueLayout(function()
			queued = false
			if thumb.Parent then
				Fn.refreshThumb()
			end
		end)
	end

	janitor:Add(scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(Core.SafeSignalFn(function()
		Fn.refreshThumb()
		Fn.flashThumb()
	end)))
	janitor:Add(scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(Core.SafeSignalFn(Fn.queueRefresh)))
	janitor:Add(scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(Core.SafeSignalFn(Fn.queueRefresh)))
	janitor:Add(scroll:GetPropertyChangedSignal("AbsolutePosition"):Connect(Core.SafeSignalFn(Fn.queueRefresh)))
	janitor:Add(thumbParent:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Fn.queueRefresh)))
	janitor:Add(thumbParent:GetPropertyChangedSignal("Visible"):Connect(Core.SafeSignalFn(Fn.queueRefresh)))
	DexUI._ScrollThumbs = DexUI._ScrollThumbs or setmetatable({}, { __mode = "k" })
	DexUI._ScrollThumbs[thumb] = Fn.refreshThumb
	Fn.queueRefresh()

	return thumb
end

function DexUI:SetScrollbarsVisible(enabled)
	DexUI.Config.ShowScrollbars = enabled == true
	if DexUI._PagePaddings then
		local padR = DexUI.Config.ShowScrollbars and 12 or 4
		for pad in DexUI._PagePaddings do
			if pad and pad.Parent then
				pad.PaddingRight = UDim.new(0, padR)
			else
				DexUI._PagePaddings[pad] = nil
			end
		end
	end
	if DexUI._ScrollThumbs then
		for th, refresh in DexUI._ScrollThumbs do
			if th and th.Parent then
				pcall(refresh)
			else
				DexUI._ScrollThumbs[th] = nil
			end
		end
	end
	return DexUI.Config.ShowScrollbars
end

local MEASURE_FUDGE = 1.06
local MeasureCache = {}

function Core.MeasureText(text, size, maxWidth)
	text = tostring(text or "")
	maxWidth = maxWidth or 10000
	local key = text .. "\1" .. size .. "\1" .. math.floor(maxWidth)
	local cached = MeasureCache[key]
	if cached then
		return cached.X, cached.Y
	end

	local ok, bounds = pcall(function()
		return TextService:GetTextSize(text, size, DexUI.Theme.MeasureFont, Vector2.new(maxWidth, 100000))
	end)
	local w, h
	if ok and bounds then
		w = math.ceil(bounds.X * MEASURE_FUDGE)
		h = math.ceil(bounds.Y)
	else
		w = math.ceil(#text * size * 0.55)
		h = size + 2
	end
	MeasureCache[key] = Vector2.new(w, h)
	return w, h
end

local IconSources = {
	Material = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/icons/MaterialIcons.luau",
	Lucide = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/icons/LucideIcons.luau",
	Phosphor = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/icons/Phosphor.luau",
	["Phosphor-Filled"] = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/icons/Phosphor-Filled.luau",
	SF = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/icons/SFSymbols.luau",
}

local IconCache = {}
local IconLoading = {}

local TryLoadCachedIconPack
TryLoadCachedIconPack = function(source)
	if not (fn_isfile and fn_readfile) then
		return nil
	end
	local path = ASSETS_FOLDER .. "/icons/" .. tostring(source) .. ".luau"
	local okEx, exists = pcall(fn_isfile, path)
	if not okEx or not exists then
		return nil
	end
	local okRd, body = pcall(fn_readfile, path)
	if not okRd or type(body) ~= "string" or #body < 16 then
		return nil
	end
	local chunk = Core.LoadChunk(body)
	if not chunk then
		return nil
	end
	local okRun, data = pcall(chunk)
	if okRun and type(data) == "table" and next(data) ~= nil then
		return data
	end
	return nil
end

local SaveCachedIconPack
SaveCachedIconPack = function(source, body)
	if not (fn_writefile and Core.EnsureAssetsFolder()) then
		return
	end
	if fn_isfolder and fn_makefolder then
		local dir = ASSETS_FOLDER .. "/icons"
		if not fn_isfolder(dir) then
			pcall(fn_makefolder, dir)
		end
	end
	pcall(fn_writefile, ASSETS_FOLDER .. "/icons/" .. tostring(source) .. ".luau", body)
end

function Core.LoadIconSource(source)
	if IconCache[source] ~= nil then
		return IconCache[source] or nil
	end

	local diskCached = TryLoadCachedIconPack(source)
	if diskCached then
		IconCache[source] = diskCached
		return diskCached
	end

	if IconLoading[source] then
		local t0 = os.clock()
		while IconLoading[source] and os.clock() - t0 < 10 do
			task.wait(0.05)
		end
		return IconCache[source] or nil
	end

	local url = IconSources[source]
	if not url then
		IconCache[source] = false
		return nil
	end

	IconLoading[source] = true
	local ok, body = Core.HttpGet(url)
	local data = nil
	if ok and type(body) == "string" and #body >= 16 then
		local chunk = Core.LoadChunk(body)
		if chunk then
			local okRun, tbl = pcall(chunk)
			if okRun and type(tbl) == "table" then
				data = tbl
			end
		end
	end
	IconLoading[source] = nil

	if type(data) == "table" then
		IconCache[source] = data
		SaveCachedIconPack(source, body)
		return data
	end

	IconCache[source] = false
	return nil
end

function DexUI:GetIconPacks()
	local list = { "Lucide", "Phosphor", "Phosphor-Filled", "Material", "SF" }
	local seen = {}
	for _, n in list do
		seen[n] = true
	end
	for k in IconSources do
		if not seen[k] then
			seen[k] = true
			table.insert(list, k)
		end
	end
	for k, v in IconCache do
		if v and not seen[k] then
			seen[k] = true
			table.insert(list, k)
		end
	end
	return list
end

function DexUI:GetDefaultIconPack()
	return DexUI.Config.DefaultIconPack or "Lucide"
end

function DexUI:SetDefaultIconPack(pack)
	local p = tostring(pack or "Lucide")
	if IconSources[p] or type(IconCache[p]) == "table" then
		DexUI.Config.DefaultIconPack = p
		if IconSources[p] and IconCache[p] == nil then
			Core.SafeSpawn(Core.LoadIconSource, p)
		end
		return p
	end
	return DexUI.Config.DefaultIconPack or "Lucide"
end

function DexUI:RegisterIconPack(name, urlOrTable)
	if type(name) ~= "string" or name == "" then
		return false
	end
	if type(urlOrTable) == "table" then
		IconCache[name] = urlOrTable
		IconLoading[name] = nil
		return true
	elseif type(urlOrTable) == "string" and urlOrTable ~= "" then
		IconSources[name] = urlOrTable
		IconCache[name] = nil
		return true
	end
	return false
end

function DexUI:GetIcon(name, source)
	source = source or DexUI.Config.DefaultIconPack or "Lucide"
	local set = Core.LoadIconSource(source)
	local iconId = set and set[name]
	if not iconId and source ~= "Lucide" then
		local luc = Core.LoadIconSource("Lucide")
		iconId = luc and luc[name]
	end
	if not iconId then
		return ""
	end
	return "rbxassetid://" .. tostring(iconId)
end

function Core.ResolveIcon(icon)
	if icon == nil or icon == "" then
		return ""
	end
	if type(icon) ~= "string" then
		return icon
	end
	if icon == "game" then
		local targetId = (game.GameId and game.GameId > 0) and game.GameId or game.PlaceId
		return "rbxthumb://type=GameIcon&id=" .. tostring(targetId) .. "&w=150&h=150"
	end
	if icon == "gamethumb" then
		return "rbxthumb://type=GameThumbnail&id=" .. tostring(game.PlaceId) .. "&w=480&h=270"
	end
	local gameId = icon:match("^game:(%d+)$")
	if gameId then
		local targetId = (tonumber(gameId) == game.PlaceId and game.GameId and game.GameId > 0) and game.GameId or gameId
		return "rbxthumb://type=GameIcon&id=" .. tostring(targetId) .. "&w=150&h=150"
	end
	local thumbGameId = icon:match("^gamethumb:(%d+)$")
	if thumbGameId then
		return "rbxthumb://type=GameThumbnail&id=" .. thumbGameId .. "&w=480&h=270"
	end
	local assetThumbId = icon:match("^thumb:(%d+)$")
	if assetThumbId then
		return "rbxthumb://type=Asset&id=" .. assetThumbId .. "&w=150&h=150"
	end
	local headId = icon:match("^headshot:(%d+)$")
	if headId then
		return "rbxthumb://type=AvatarHeadShot&id=" .. headId .. "&w=150&h=150"
	end
	local gameImgKey = icon:match("^gameimg:(.+)$") or icon:match("^item:(.+)$")
	if gameImgKey then
		local rs = game:GetService("ReplicatedStorage")
		local imgs = rs:FindFirstChild("Images")
		local valObj = imgs and imgs:FindFirstChild(gameImgKey)
		if valObj and valObj:IsA("StringValue") and valObj.Value ~= "" then
			return valObj.Value
		end
		local cli = rs:FindFirstChild("Client")
		local assetsMod = cli and cli:FindFirstChild("Assets")
		if assetsMod and assetsMod:IsA("ModuleScript") then
			local okA, A = pcall(require, assetsMod)
			if okA and type(A) == "table" and type(A.Id) == "function" then
				local okId, resId = pcall(A.Id, gameImgKey)
				if okId and type(resId) == "string" and resId ~= "" then
					return resId
				end
			end
		end
		return ""
	end
	if icon:match("^%a[%w%+%-%.]*://") then
		return icon
	end
	if icon:match("^%d+$") then
		return "rbxassetid://" .. icon
	end
	local source, name = icon:match("^(%a[%w%-]*):(.+)$")
	if source and name then
		local hit = DexUI:GetIcon(name, source)
		if hit == "" and source == "Lucide" then
			local aliases = {
				home = "house",
				trash = "trash-2",
				refresh = "refresh-cw",
				["alert-circle"] = "circle-alert",
				["alert-triangle"] = "triangle-alert",
				["check-circle-2"] = "circle-check",
				["key-round"] = "key",
			}
			local alt = aliases[name]
			if alt then
				hit = DexUI:GetIcon(alt, "Lucide")
			end
		end
		return hit
	end
	local phName = icon:match("^phosphor%-(.+)$")
	if phName then
		local preferFill = phName:match("%-fill$") ~= nil
		local base = phName:gsub("%-bold$", ""):gsub("%-fill$", ""):gsub("%-regular$", ""):gsub("%-light$", ""):gsub("%-thin$", "")
		local hit = DexUI:GetIcon(phName, preferFill and "Phosphor-Filled" or "Phosphor")
		if hit == "" then
			hit = DexUI:GetIcon(base, preferFill and "Phosphor-Filled" or "Phosphor")
		end
		if hit == "" then
			hit = DexUI:GetIcon(base, "Lucide")
		end
		return hit
	end
	local lucName = icon:match("^lucide%-(.+)$") or icon
	local defPack = DexUI.Config.DefaultIconPack or "Lucide"
	local hit = DexUI:GetIcon(lucName, defPack)
	if hit == "" then
		local aliases = {
			home = "house",
			trash = "trash-2",
			refresh = "refresh-cw",
			["alert-circle"] = "circle-alert",
			["alert-triangle"] = "triangle-alert",
			["check-circle-2"] = "circle-check",
			["key-round"] = "key",
		}
		local alt = aliases[lucName]
		if alt then
			hit = DexUI:GetIcon(alt, defPack)
		end
	end
	return hit
end

function DexUI:PreloadIcons(sources)
	local list = sources or { DexUI.Config.DefaultIconPack or "Lucide" }
	for _, src in list do
		if IconCache[src] == nil then
			Core.SafeSpawn(Core.LoadIconSource, src)
		end
	end
end

DexUI.RestoreIdentity = Core.RestoreIdentity

function Core.PickGuiParent()
	local parent = PlayerGui
	if DexUI.UseHiddenGui ~= false then
		local hidden = Core.hasFn("gethui")
		if hidden then
			local ok, container = pcall(hidden)
			if ok and typeof(container) == "Instance" then
				parent = container
			end
		end
		if parent == PlayerGui then
			pcall(function()
				local cg = game:GetService("CoreGui")
				if cg then
					parent = cg
				end
			end)
		end
	end
	return parent
end

function Core.GetRoot()
	Core.RestoreIdentity()

	local parent = Core.PickGuiParent()
	local stale = parent:FindFirstChild("DexUI")
	if stale then
		pcall(function()
			stale:Destroy()
		end)
	end

	local staleOv = parent:FindFirstChild("DexUI_Overlay")
	if staleOv then
		pcall(function()
			staleOv:Destroy()
		end)
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "DexUI"
	screenGui.AutoLocalize = false
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.DisplayOrder = 9999
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local ok = pcall(function()
		screenGui.Parent = parent
	end)
	if not ok or not screenGui.Parent then
		screenGui.Parent = PlayerGui
	end

	local protect = Core.hasFn("protect_gui") or Core.hasFn("protectgui")
	if protect and screenGui.Parent ~= PlayerGui then
		pcall(protect, screenGui)
	end

	return screenGui
end

function Core.GetOverlayRoot()
	if DexUI._OverlayRoot and DexUI._OverlayRoot.Parent then
		return DexUI._OverlayRoot
	end
	local parent = Core.PickGuiParent()
	local stale = parent:FindFirstChild("DexUI_Overlay")
	if stale then
		pcall(function()
			stale:Destroy()
		end)
	end
	local ovGui = Instance.new("ScreenGui")
	ovGui.Name = "DexUI_Overlay"
	ovGui.AutoLocalize = false
	ovGui.ResetOnSpawn = false
	ovGui.IgnoreGuiInset = true
	pcall(function()
		ovGui.ScreenInsets = Enum.ScreenInsets.None
	end)
	ovGui.DisplayOrder = 10000
	ovGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local ok = pcall(function()
		ovGui.Parent = parent
	end)
	if not ok or not ovGui.Parent then
		ovGui.Parent = PlayerGui
	end
	local protect = Core.hasFn("protect_gui") or Core.hasFn("protectgui")
	if protect and ovGui.Parent ~= PlayerGui then
		pcall(protect, ovGui)
	end
	DexUI._OverlayRoot = ovGui
	if DexUI._OnOverlayCreated then
		pcall(DexUI._OnOverlayCreated, ovGui)
	end
	return ovGui
end

DexUI._Root = Core.GetRoot()
DexUI._OverlayRoot = Core.GetOverlayRoot()

do
	local Fn = {}
	local FONT_ORDER = {
		"Figtree",
		"BuilderSans",
		"Gotham",
		"Montserrat",
		"Nunito",
		"Roboto",
		"RobotoMono",
		"Code",
		"Ubuntu",
		"Arimo",
		"Jura",
		"Michroma",
		"TitilliumWeb",
		"Sarpanch",
		"Oswald",
		"SourceSans",
		"Merriweather",
		"FredokaOne",
	}

	function Fn.ResolveFontPair(name)
		if name == "Figtree" then
			local custom = Core.LoadCustomFigtree and Core.LoadCustomFigtree() or nil
			if custom and custom.Regular and custom.SemiBold then
				return custom.Regular, custom.SemiBold, Enum.Font.GothamSemibold
			end
			return Font.fromEnum(Enum.Font.Gotham), Font.fromEnum(Enum.Font.GothamSemibold), Enum.Font.GothamSemibold
		end
		if name == "Gotham" then
			return Font.fromEnum(Enum.Font.Gotham), Font.fromEnum(Enum.Font.GothamBold), Enum.Font.GothamBold
		end
		if name == "FredokaOne" then
			return Font.fromEnum(Enum.Font.FredokaOne), Font.fromEnum(Enum.Font.FredokaOne), Enum.Font.FredokaOne
		end
		if name == "SourceSans" then
			return Font.fromEnum(Enum.Font.SourceSans), Font.fromEnum(Enum.Font.SourceSansSemibold), Enum.Font.SourceSansSemibold
		end
		local reg, bold
		pcall(function()
			reg = Font.fromName(name, Enum.FontWeight.Medium, Enum.FontStyle.Normal)
			bold = Font.fromName(name, Enum.FontWeight.Bold, Enum.FontStyle.Normal)
		end)
		local okEnum, enumFont = pcall(function()
			return Enum.Font[name]
		end)
		if reg and bold then
			return reg, bold, (okEnum and enumFont) or Enum.Font.GothamSemibold
		end
		local fallback = (okEnum and enumFont) or Enum.Font.Gotham
		return Font.fromEnum(fallback), Font.fromEnum(fallback), fallback
	end

	function Fn.ApplyTypographyObj(obj)
		if not (obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox")) then
			return
		end
		if obj:GetAttribute("DexUIFixedFont") then
			return
		end
		local isBold = obj:GetAttribute("DexUIBold")
		if isBold == nil then
			local w = obj.FontFace and obj.FontFace.Weight
			isBold = (w == Enum.FontWeight.SemiBold or w == Enum.FontWeight.Bold or w == Enum.FontWeight.Heavy)
			obj:SetAttribute("DexUIBold", isBold and true or false)
		end
		obj.FontFace = isBold and DexUI.Theme.Font or DexUI.Theme.FontRegular

		local baseSize = obj:GetAttribute("DexUIBaseText")
		if baseSize == nil and not obj.TextScaled then
			baseSize = obj.TextSize
			obj:SetAttribute("DexUIBaseText", baseSize)
		end
		if baseSize and not obj.TextScaled then
			local delta = tonumber(DexUI.Config.TextSizeOffset) or 0
			obj.TextSize = math.clamp(baseSize + delta, 9, 30)
		end
	end

	function Fn.EnsureTypographyHook()
		if not DexUI._Vfx or DexUI._Vfx.FontConn or not DexUI._Root then
			return
		end
		if DexUI.Config.FontName == "FredokaOne" and (DexUI.Config.TextSizeOffset or 0) == 0 then
			return
		end
		local onAdd
		onAdd = function(obj)
			if DexUI.Config.FontName ~= "FredokaOne" or (DexUI.Config.TextSizeOffset or 0) ~= 0 then
				Fn.ApplyTypographyObj(obj)
			end
		end
		DexUI._Vfx.FontConn = DexUI._Root.DescendantAdded:Connect(Core.SafeSignalFn(onAdd))
		if DexUI._OverlayRoot then
			LibJanitor:Add(DexUI._OverlayRoot.DescendantAdded:Connect(Core.SafeSignalFn(onAdd)))
		end
	end

	local SIZE_ORDER = { "Mini", "Compact", "Standard", "Balanced", "Wide", "Large", "Cinematic" }
	local SIZE_MAP = {
		Mini = Vector2.new(490, 350),
		Compact = Vector2.new(560, 390),
		Standard = Vector2.new(640, 455),
		Balanced = Vector2.new(700, 480),
		Wide = Vector2.new(760, 510),
		Large = Vector2.new(840, 560),
		Cinematic = Vector2.new(920, 600),
	}

	function DexUI:GetFontNames()
		return table.clone(FONT_ORDER)
	end

	function DexUI:GetFontName()
		return DexUI.Config.FontName or "Figtree"
	end

	function DexUI:SetFont(fontName)
		if type(fontName) ~= "string" then
			return false
		end
		local reg, bold, measure = Fn.ResolveFontPair(fontName)
		DexUI.Config.FontName = fontName
		DexUI.Theme.FontRegular = reg
		DexUI.Theme.Font = bold
		DexUI.Theme.MeasureFont = measure
		table.clear(MeasureCache)
		Fn.EnsureTypographyHook()
		if DexUI._Root then
			for _, obj in DexUI._Root:GetDescendants() do
				Fn.ApplyTypographyObj(obj)
			end
		end
		return true
	end

	function DexUI:GetTextSizeOffset()
		return tonumber(DexUI.Config.TextSizeOffset) or 0
	end

	function DexUI:SetTextSizeOffset(offset)
		DexUI.Config.TextSizeOffset = math.clamp(math.round(tonumber(offset) or 0), -3, 6)
		Fn.EnsureTypographyHook()
		if DexUI._Root then
			for _, obj in DexUI._Root:GetDescendants() do
				Fn.ApplyTypographyObj(obj)
			end
		end
		return DexUI.Config.TextSizeOffset
	end

	function DexUI:GetWindowSizePresets()
		return table.clone(SIZE_ORDER)
	end

	function DexUI:GetWindowSizePreset()
		return DexUI.Config.WindowSizePreset or "Standard"
	end

	function DexUI:SetWindowSizePreset(name)
		local target = SIZE_MAP[name]
		if not target then
			return false
		end
		DexUI.Config.WindowSizePreset = name
		for _, win in DexUI._Windows or {} do
			if win and not win._destroyed and win.SetSize then
				win:SetSize(target.X, target.Y)
			end
		end
		return true
	end

	local ImageFileCache = {}
	function DexUI:GetGameLogo(placeId, size)
		local dim = tonumber(size) or 150
		if (not placeId or tonumber(placeId) == game.PlaceId) and game.GameId and game.GameId > 0 then
			return string.format("rbxthumb://type=GameIcon&id=%s&w=%d&h=%d", tostring(game.GameId), dim, dim)
		end
		return string.format("rbxthumb://type=GameIcon&id=%s&w=%d&h=%d", tostring(placeId or game.PlaceId), dim, dim)
	end

	function DexUI:_ApplyIcon(imgObj, spec, fallbackIcon)
		if not imgObj or typeof(imgObj) ~= "Instance" then
			return false
		end
		imgObj.ImageRectOffset = Vector2.zero
		imgObj.ImageRectSize = Vector2.zero
		imgObj.ResampleMode = Enum.ResamplerMode.Default
		if type(spec) == "table" then
			local imgSrc = spec.Image or spec.Asset or spec.Url or spec[1]
			local offSpec = spec.RectOffset or spec.ImageRectOffset
			local szSpec = spec.RectSize or spec.ImageRectSize
			if offSpec then
				if typeof(offSpec) == "Vector2" then
					imgObj.ImageRectOffset = offSpec
				elseif type(offSpec) == "table" then
					imgObj.ImageRectOffset = Vector2.new(tonumber(offSpec[1] or offSpec.X) or 0, tonumber(offSpec[2] or offSpec.Y) or 0)
				end
			end
			if szSpec then
				if typeof(szSpec) == "Vector2" then
					imgObj.ImageRectSize = szSpec
				elseif type(szSpec) == "table" then
					imgObj.ImageRectSize = Vector2.new(tonumber(szSpec[1] or szSpec.X) or 0, tonumber(szSpec[2] or szSpec.Y) or 0)
				end
			end
			if spec.Pixelated == true or (spec.Pixelated ~= false and imgObj.ImageRectSize.X > 0 and imgObj.ImageRectSize.X <= 64) then
				pcall(function()
					imgObj.ResampleMode = Enum.ResamplerMode.Pixelated
				end)
			end
			if spec.Color then
				imgObj.ImageColor3 = spec.Color
				imgObj:SetAttribute("DexUINoTheme", true)
			elseif spec.PreserveColor ~= false then
				imgObj.ImageColor3 = Color3.new(1, 1, 1)
				imgObj:SetAttribute("DexUINoTheme", true)
			end
			DexUI:LoadImageAsset(imgObj, imgSrc, fallbackIcon)
			return true
		end
		if type(spec) == "string" then
			local gKey = spec:match("^gamesprite:(.+)$")
			if gKey then
				local okS = pcall(function()
					local rs = game:GetService("ReplicatedStorage")
					local A = require(rs.Client.Assets)
					local off, sz, sheet = A.UIIcon(gKey)
					local sheetId = A.Id(sheet)
					if sheetId ~= "" and typeof(off) == "Vector2" and typeof(sz) == "Vector2" then
						imgObj.Image = sheetId
						imgObj.ImageRectOffset = off
						imgObj.ImageRectSize = sz
						imgObj.ResampleMode = Enum.ResamplerMode.Pixelated
						imgObj.ImageColor3 = Color3.new(1, 1, 1)
						imgObj:SetAttribute("DexUINoTheme", true)
						return true
					end
					return false
				end)
				if okS then
					return true
				end
			end
		end
		DexUI:LoadImageAsset(imgObj, spec, fallbackIcon)
		return true
	end

	function DexUI:LoadImageAsset(imgObj, source, fallbackIcon)
		if not imgObj or typeof(imgObj) ~= "Instance" then
			return
		end
		if type(source) == "table" then
			return DexUI:_ApplyIcon(imgObj, source, fallbackIcon)
		end
		if source == nil or source == "" then
			imgObj.Image = fallbackIcon and Core.ResolveIcon(fallbackIcon) or ""
			return
		end
		local src = tostring(source)
		local explicitPlace = src == "game" and game.PlaceId or tonumber(src:match("^game:(%d+)$"))
		local resolved = Core.ResolveIcon(src)
		if explicitPlace and explicitPlace ~= game.PlaceId then
			Core.SafeSpawn(function()
				local ok, info = pcall(function()
					return game:GetService("MarketplaceService"):GetProductInfo(explicitPlace)
				end)
				if ok and type(info) == "table" and info.IconImageAssetId and info.IconImageAssetId > 0 and imgObj.Parent then
					imgObj.Image = "rbxassetid://" .. tostring(info.IconImageAssetId)
				end
			end)
		end
		if resolved and resolved ~= "" and not resolved:match("^https?://") then
			imgObj.Image = resolved
			return
		end
		if resolved and resolved:match("^https?://") then
			if fallbackIcon then
				imgObj.Image = Core.ResolveIcon(fallbackIcon)
			end
			if ImageFileCache[resolved] then
				imgObj.Image = ImageFileCache[resolved]
				return
			end
			Core.SafeSpawn(function()
				if not (fn_customasset and fn_writefile and Core.EnsureAssetsFolder()) then
					return
				end
				local hash = 5381
				for i = 1, #resolved do
					hash = (hash * 33 + string.byte(resolved, i)) % 2147483647
				end
				local filePath = ASSETS_FOLDER .. "/img_" .. tostring(hash) .. ".png"
				if not (fn_isfile and fn_isfile(filePath)) then
					local ok, body = Core.HttpGet(resolved)
					if not ok or type(body) ~= "string" or #body < 32 then
						return
					end
					pcall(fn_writefile, filePath, body)
				end
				local okAsset, assetId = pcall(fn_customasset, filePath)
				if okAsset and assetId and assetId ~= "" then
					ImageFileCache[resolved] = assetId
					if imgObj.Parent then
						imgObj.Image = assetId
					end
				end
			end)
		end
	end
end

function Core.ViewportSize()
	local root = DexUI._Root
	if root and root.AbsoluteSize.X > 0 then
		return root.AbsoluteSize
	end
	local cam = workspace.CurrentCamera
	return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

local UI_SCALE_BASELINE = IsMobileDevice and 380 or 880
local UI_SCALE_MIN = IsMobileDevice and 1.0 or 0.85
local UI_SCALE_MAX = IsMobileDevice and 1.5 or 1.25

local AutoScale = false
local AUTO_SCALE_MIN = IsMobileDevice and 0.9 or 0.65
local AUTO_SCALE_MAX = IsMobileDevice and 1.5 or 1.6

function Core.ComputeUIScale()
	if AutoScale then
		local base = Core.ViewportSize().Y / UI_SCALE_BASELINE

		if not IsMobileDevice then
			for _, window in DexUI._Windows or {} do
				if window._fullscreen and window._state ~= "closed" then

					local view = Core.ViewportSize()
					local fit = math.min(view.X * 0.94 / 640, view.Y * 0.9 / 430)
					base = math.max(base, math.min(fit, 1.7))
					break
				end
			end
		end
		return Core.SafeClamp(base, AUTO_SCALE_MIN, AUTO_SCALE_MAX)
	end
	return Core.SafeClamp(Core.ViewportSize().Y / UI_SCALE_BASELINE, UI_SCALE_MIN, UI_SCALE_MAX)
end

local GlobalScale = Instance.new("UIScale")
GlobalScale.Name = "GlobalScale"
GlobalScale.Scale = Core.ComputeUIScale()
GlobalScale.Parent = DexUI._Root

DexUI._Root.DescendantAdded:Connect(function()
	TreeDirty = true
end)

function Core.GetUIScale()
	return GlobalScale.Scale
end

local UserScaleMultiplier = 1
local ScaleTween

local RefitAllWindows = function() end

function Core.RefreshUIScale(instant)
	local target = Core.SafeClamp(Core.ComputeUIScale() * (AutoScale and 1 or UserScaleMultiplier), 0.4, 3)
	if math.abs(GlobalScale.Scale - target) < 0.001 then
		return
	end
	if ScaleTween then
		pcall(function()
			ScaleTween:Cancel()
		end)
		ScaleTween = nil
	end
	if instant then
		GlobalScale.Scale = target
		return
	end

	ScaleTween = TweenService:Create(
		GlobalScale,
		TweenInfo.new(0.12, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ Scale = target }
	)
	ScaleTween:Play()
end

local ViewportToken = 0
function Core.OnViewportChanged()
	ViewportToken += 1
	local token = ViewportToken
	Core.SafeDelay(0.25, function()
		if token ~= ViewportToken then
			return
		end
		Core.RefreshUIScale()
		Core.SafeDelay(0.16, RefitAllWindows)
	end)
end

function Core.WatchCamera(cam)
	if not cam then
		return
	end
	LibJanitor:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(Core.SafeSignalFn(Core.OnViewportChanged)))
end

Core.WatchCamera(workspace.CurrentCamera)
LibJanitor:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(Core.SafeSignalFn(function()
	Core.WatchCamera(workspace.CurrentCamera)
	Core.OnViewportChanged()
end)))
if DexUI._Root then
	LibJanitor:Add(DexUI._Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Core.OnViewportChanged)))
end

function DexUI:SetScaleRange(minScale, maxScale)
	UI_SCALE_MIN = minScale or UI_SCALE_MIN
	UI_SCALE_MAX = maxScale or UI_SCALE_MAX
	Core.RefreshUIScale()
end

function DexUI:SetUIScale(multiplier, instant)
	local value = tonumber(multiplier)
	if not value then
		return false, "scale must be a number"
	end
	UserScaleMultiplier = Core.SafeClamp(value, 0.5, 2)
	Core.RefreshUIScale(instant)
	return true
end

function DexUI:GetUIScaleMultiplier()
	return UserScaleMultiplier
end

function DexUI:SetAutoScale(enabled)
	AutoScale = enabled ~= false
	Core.RefreshUIScale()
	Core.SafeDelay(0.16, RefitAllWindows)
	return AutoScale
end

function DexUI:GetAutoScale()
	return AutoScale
end

local ActivePopupClose = nil

function Core.RegisterPopupOpen(closeFn)
	if ActivePopupClose and ActivePopupClose ~= closeFn then
		local previous = ActivePopupClose
		ActivePopupClose = nil
		previous()
	end
	ActivePopupClose = closeFn
end

function Core.RegisterPopupClose(closeFn)
	if ActivePopupClose == closeFn then
		ActivePopupClose = nil
	end
end

function Core.CloseAnyOpenPopup()
	if ActivePopupClose then
		local fn = ActivePopupClose
		ActivePopupClose = nil
		fn()
	end
end

function Core.MakePopupBackdrop(onClose)
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "PopupBackdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	backdrop.Position = UDim2.fromScale(0.5, 0.5)
	backdrop.Size = UDim2.fromScale(4, 4)
	backdrop.ZIndex = Z.Backdrop
	backdrop.Parent = DexUI._Root
	backdrop.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			onClose()
		end
	end))
	return backdrop
end

local OVERLAY_SHADOW = "rbxassetid://6015897843"
local OVERLAY_VIGNETTE = "rbxassetid://130155782712929"

function Core.MakeOverlayBackdrop(onClose)
	local ovRoot = Core.GetOverlayRoot()
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "OverlayBackdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.ZIndex = Z.Modal - 5
	backdrop.Parent = ovRoot

	local vig = Instance.new("ImageLabel")
	vig.Name = "BackdropVignette"
	vig.BackgroundTransparency = 1
	vig.Size = UDim2.fromScale(1, 1)
	vig.Image = OVERLAY_VIGNETTE
	vig.ImageColor3 = Color3.new(0, 0, 0)
	vig.ImageTransparency = 1
	vig.ZIndex = Z.Modal - 4
	vig.Parent = backdrop

	backdrop.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			onClose()
		end
	end))
	return backdrop, vig
end

LibJanitor:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape and ActivePopupClose then
		Core.CloseAnyOpenPopup()
	end
end)))

local KeybindCapturing = false

local NotificationQueue = {}

function DexUI._ApplyNotifyLayout(holder, layout, posName)
	local p = posName or DexUI.Config.NotifyPosition or "Bottom Right"
	local hasFloater = DexUI._FloatingButtons and next(DexUI._FloatingButtons) ~= nil
	if p == "Top Right" then
		holder.AnchorPoint = Vector2.new(1, 0)
		holder.Position = UDim2.new(1, -22, 0, 18)
		layout.VerticalAlignment = Enum.VerticalAlignment.Top
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	elseif p == "Top Left" then
		holder.AnchorPoint = Vector2.new(0, 0)
		holder.Position = UDim2.new(0, 20, 0, hasFloater and 74 or 18)
		layout.VerticalAlignment = Enum.VerticalAlignment.Top
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	elseif p == "Top Center" then
		holder.AnchorPoint = Vector2.new(0.5, 0)
		holder.Position = UDim2.new(0.5, 0, 0, 18)
		layout.VerticalAlignment = Enum.VerticalAlignment.Top
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	elseif p == "Bottom Left" then
		holder.AnchorPoint = Vector2.new(0, 1)
		holder.Position = UDim2.new(0, 20, 1, -44)
		layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	else
		holder.AnchorPoint = Vector2.new(1, 1)
		holder.Position = UDim2.new(1, -22, 1, -44)
		layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	end
end

function Core.GetNotifyHolder()
	local root = DexUI._Root
	local holder = root:FindFirstChild("NotificationHolder")
	if holder then
		return holder
	end

	holder = Instance.new("Frame")
	holder.Name = "NotificationHolder"
	holder.Size = UDim2.new(0, 320, 1, -48)
	holder.BackgroundTransparency = 1
	holder.ClipsDescendants = false
	holder.ZIndex = Z.Toast
	holder.Parent = root

	local measureBin = root:FindFirstChild("NotificationMeasureBin")
	if not measureBin then
		measureBin = Instance.new("Frame")
		measureBin.Name = "NotificationMeasureBin"
		measureBin.BackgroundTransparency = 1
		measureBin.BorderSizePixel = 0
		measureBin.ClipsDescendants = true
		measureBin.Position = UDim2.new(1, 200, 0, 0)
		measureBin.Size = UDim2.fromOffset(320, 600)
		measureBin.ZIndex = 1
		measureBin.Parent = root
	end

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 12)
	layout.Parent = holder
	DexUI._ApplyNotifyLayout(holder, layout)

	function DexUI._PumpToasts()
		if not holder.Parent then
			return
		end
		local s = Core.GetUIScale()
		local view = Core.ViewportSize()
		local targetW = math.clamp(tonumber(DexUI.Config.NotifyWidth) or 320, 250, 440)
		local holderW = math.max(1, math.min(targetW, view.X / s - 40))
		local holderH = math.max(1, view.Y / s - 80)
		holder.Size = UDim2.fromOffset(holderW, holderH)
		if measureBin and measureBin.Parent then
			measureBin.Size = UDim2.fromOffset(holderW, math.max(120, holderH))
		end

		DexUI._ActiveToasts = DexUI._ActiveToasts or {}
		for idx = #DexUI._ActiveToasts, 1, -1 do
			local active = DexUI._ActiveToasts[idx]
			if not active or not active.Slot or not active.Slot.Parent or active.IsDismissed and active.IsDismissed() then
				table.remove(DexUI._ActiveToasts, idx)
			end
		end

		local used, count = 0, 0
		for _, child in holder:GetChildren() do
			if child:IsA("GuiObject") and child.Visible and child:GetAttribute("DexToastActive") == true then
				used += child.AbsoluteSize.Y + (count > 0 and 12 * s or 0)
				count += 1
			end
		end

		local maxToasts = math.max(1, DexUI.Config.MaxNotifications or 5)
		while #NotificationQueue > 0 do
			local entry = NotificationQueue[1]
			if not entry.Slot.Parent then
				table.remove(NotificationQueue, 1)
			else
				local h = entry.Card.AbsoluteSize.Y
				if h <= 0 then
					h = entry.Slot.AbsoluteSize.Y
				end
				if h <= 0 then
					if (os.clock() - (entry.CreatedAt or 0)) < 0.03 then
						if DexUI._ScheduleToastPump then
							DexUI._ScheduleToastPump()
						end
						break
					end
					h = 84 * s
				end
				local needed = h + (count > 0 and 12 * s or 0)
				while (count >= maxToasts or (count > 0 and used + needed > holder.AbsoluteSize.Y)) and #DexUI._ActiveToasts > 0 do
					local oldest = table.remove(DexUI._ActiveToasts, 1)
					if oldest then
						local oh = oldest.Height or (oldest.Slot and oldest.Slot.AbsoluteSize.Y or 0)
						used = math.max(0, used - oh - (count > 1 and 12 * s or 0))
						count = math.max(0, count - 1)
						if oldest.Dismiss then
							pcall(oldest.Dismiss, true)
						end
					end
				end
				if count >= maxToasts then
					break
				end
				table.remove(NotificationQueue, 1)
				entry.Slot:SetAttribute("DexToastActive", true)
				entry.Slot.Parent = holder
				table.insert(DexUI._ActiveToasts, {
					Slot = entry.Slot,
					Dismiss = entry.Dismiss,
					Height = h,
					IsDismissed = entry.IsDismissed,
				})
				entry.Start()
				used += h + (count > 0 and 12 * s or 0)
				count += 1
			end
		end
	end

	local toastPumpQueued = false
	function DexUI._ScheduleToastPump()
		if toastPumpQueued or not holder.Parent then
			return
		end
		toastPumpQueued = true
		Core.SafeDelay(0.035, function()
			toastPumpQueued = false
			if holder.Parent and DexUI._PumpToasts then
				DexUI._PumpToasts()
				if #NotificationQueue > 0 then
					DexUI._ScheduleToastPump()
				end
			end
		end)
	end
	LibJanitor:Add(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(Core.SafeSignalFn(DexUI._PumpToasts)))

	return holder
end

DexUI._NotifyCounter = 0

DexUI._NotifyIcons = {
	info = "info",
	success = "check",
	warning = "triangle-alert",
	error = "circle-x",
}

DexUI._NotifyColors = {
	info = DexUI.Status.info,
	success = DexUI.Status.success,
	warning = DexUI.Status.warning,
	error = DexUI.Status.error,
}

function DexUI:SetNotifyPosition(posName)
	DexUI.Config.NotifyPosition = tostring(posName or "Bottom Right")
	local holder = DexUI._Root and DexUI._Root:FindFirstChild("NotificationHolder")
	if holder then
		local lay = holder:FindFirstChildOfClass("UIListLayout")
		if lay then
			DexUI._ApplyNotifyLayout(holder, lay, DexUI.Config.NotifyPosition)
		end
	end
	return DexUI.Config.NotifyPosition
end

function DexUI:GetNotifyStyles()
	return { "Clean", "Glass Gradient", "Modern Dual", "Compact Pill", "Neon Border", "Minimal Solid" }
end

function DexUI:SetNotifyStyle(style)
	DexUI.Config.NotifyStyle = tostring(style or "Clean")
	return DexUI.Config.NotifyStyle
end

function DexUI:SetNotifyDuration(sec)
	DexUI.Config.NotifyDuration = math.clamp(tonumber(sec) or 5, 2, 15)
	return DexUI.Config.NotifyDuration
end

function DexUI:SetNotifyWidth(px)
	DexUI.Config.NotifyWidth = math.clamp(math.round(tonumber(px) or 320), 250, 440)
	if DexUI._PumpToasts then
		DexUI._PumpToasts()
	end
	return DexUI.Config.NotifyWidth
end

function DexUI:SetNotifyProgressVisible(enabled)
	DexUI.Config.NotifyShowProgress = enabled ~= false
	return DexUI.Config.NotifyShowProgress
end

function DexUI:SetNotifyPauseOnHover(enabled)
	DexUI.Config.NotifyPauseOnHover = enabled ~= false
	return DexUI.Config.NotifyPauseOnHover
end

function DexUI:SetMaxNotifications(count)
	DexUI.Config.MaxNotifications = math.clamp(math.round(tonumber(count) or 5), 1, 10)
	if DexUI._PumpToasts then
		DexUI._PumpToasts()
	end
	return DexUI.Config.MaxNotifications
end

DexUI._ActiveNotifyKeys = DexUI._ActiveNotifyKeys or {}
DexUI._ActiveToasts = DexUI._ActiveToasts or {}

function DexUI:Notify(opts)
	local Fn = {}
	opts = opts or {}
	local title = tostring(opts.Title or "Notification")
	local text = tostring(opts.Content or opts.Text or "")
	local subContent = tostring(opts.SubContent or "")
	local isSticky = (opts.Persistent == true) or (opts.Duration == false) or (opts.Duration == math.huge)
	local rawDur = tonumber(opts.Duration)
	local defDur = tonumber(DexUI.Config.NotifyDuration) or 5
	local duration = isSticky and nil or math.max(1, rawDur or defDur)
	local notifyType = opts.Type or "info"
	local color = opts.Color or (notifyType == "info" and DexUI.Theme.Accent or DexUI._NotifyColors[notifyType]) or DexUI.Theme.Accent
	local companion = (notifyType == "info") and ((DexUI.Config.DualToneEnabled ~= false) and (DexUI.Theme.Glow or color) or color:Lerp(Color3.new(1, 1, 1), 0.25)) or color:Lerp(Color3.new(1, 1, 1), 0.28)
	local nStyle = tostring(opts.Style or DexUI.Config.NotifyStyle or "Glass Gradient")
	local showBar = not isSticky and (DexUI.Config.NotifyShowProgress ~= false)
	local iconSpec = opts.Icon or DexUI._NotifyIcons[notifyType] or DexUI._NotifyIcons.info
	local actions = type(opts.Actions) == "table" and opts.Actions or (type(opts.Buttons) == "table" and opts.Buttons or nil)
	local notifyKey = opts.Key

	if notifyKey ~= nil and DexUI._ActiveNotifyKeys[notifyKey] then
		pcall(DexUI._ActiveNotifyKeys[notifyKey])
		DexUI._ActiveNotifyKeys[notifyKey] = nil
	end

	local holder = Core.GetNotifyHolder()
	DexUI._NotifyCounter = DexUI._NotifyCounter + 1

	local dismiss

	local posName = DexUI.Config.NotifyPosition or "Bottom Right"
	local slideStart = UDim2.fromOffset(posName:find("Left") and -84 or (posName == "Top Center" and 0 or 84), posName == "Top Center" and -36 or 0)

	local slot = Instance.new("Frame")
	slot.Name = "NotificationSlot"
	slot.BackgroundTransparency = 1
	slot.BorderSizePixel = 0
	slot.ClipsDescendants = true
	slot.AutomaticSize = Enum.AutomaticSize.Y
	slot.Size = UDim2.new(1, 0, 0, 0)
	slot.LayoutOrder = DexUI._NotifyCounter
	slot.ZIndex = Z.Toast
	slot:SetAttribute("DexToastActive", false)
	slot.Parent = (DexUI._Root and DexUI._Root:FindFirstChild("NotificationMeasureBin")) or holder

	local slotPad = Instance.new("UIPadding")
	slotPad.PaddingTop = UDim.new(0, 1)
	slotPad.PaddingBottom = UDim.new(0, 1)
	slotPad.PaddingLeft = UDim.new(0, 1)
	slotPad.PaddingRight = UDim.new(0, 1)
	slotPad.Parent = slot

	local cleanToast = nStyle == "Clean"
	if cleanToast then
		companion = color
	end
	local cardRadius = (nStyle == "Compact Pill") and 16 or (cleanToast and 10 or 12)
	local card = Instance.new("Frame")
	card.Name = "Notification"
	card.BackgroundColor3 = (cleanToast or nStyle == "Minimal Solid") and DexUI.Theme.Surface or Color3.new(1, 1, 1)
	card.BackgroundTransparency = 1
	card.BorderSizePixel = 0
	card.ClipsDescendants = false
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.Position = slideStart
	card.Size = UDim2.new(1, 0, 0, 0)
	card.ZIndex = Z.Toast
	card.Parent = slot
	Core.Corner(card, cardRadius)

	local cardGrad = Instance.new("UIGradient")
	cardGrad.Rotation = 16
	if nStyle == "Modern Dual" then
		cardGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DexUI.Theme.Background:Lerp(color, 0.24)),
			ColorSequenceKeypoint.new(0.55, DexUI.Theme.Surface:Lerp(DexUI.Theme.Background, 0.2)),
			ColorSequenceKeypoint.new(1, DexUI.Theme.Background:Lerp(companion, 0.22)),
		})
	elseif cleanToast or nStyle == "Minimal Solid" then
		cardGrad.Enabled = false
	else
		cardGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, DexUI.Theme.Background:Lerp(color, 0.14)),
			ColorSequenceKeypoint.new(0.5, DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.4)),
			ColorSequenceKeypoint.new(1, DexUI.Theme.Background:Lerp(companion, 0.12)),
		})
	end
	cardGrad.Parent = card

	local stroke = Core.Stroke(card, color, (nStyle == "Neon Border") and 1.7 or 1.15, 1)
	local strokeGrad = Instance.new("UIGradient")
	strokeGrad.Rotation = 18
	strokeGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, color),
		ColorSequenceKeypoint.new(0.5, companion),
		ColorSequenceKeypoint.new(1, DexUI.Theme.Surface),
	})
	strokeGrad.Parent = stroke
	if cleanToast then
		strokeGrad.Enabled = false
		stroke.Thickness = 1
		stroke.Color = DexUI.Tone("Line2")
	end
	local scale = Instance.new("UIScale")
	scale.Scale = 0.96
	scale.Parent = card

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.Size = UDim2.new(1, 0, 0, 0)
	body.ZIndex = Z.Toast + 1
	body.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, (nStyle == "Compact Pill") and 10 or 12)
	padding.PaddingBottom = UDim.new(0, showBar and 15 or ((nStyle == "Compact Pill") and 10 or 12))
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = body

	local mainRow = Instance.new("Frame")
	mainRow.Name = "Row"
	mainRow.BackgroundTransparency = 1
	mainRow.AutomaticSize = Enum.AutomaticSize.Y
	mainRow.Size = UDim2.new(1, 0, 0, 30)
	mainRow.ZIndex = Z.Toast + 1
	mainRow.Parent = body

	local iconBox = Instance.new("Frame")
	iconBox.Name = "IconTile"
	iconBox.Position = UDim2.fromOffset(0, 1)
	iconBox.Size = UDim2.fromOffset(30, 30)
	iconBox.BackgroundColor3 = color
	iconBox.BackgroundTransparency = 1
	iconBox.BorderSizePixel = 0
	iconBox.ZIndex = Z.Toast + 1
	iconBox.Parent = mainRow
	Core.Corner(iconBox, 8)
	local iconStroke = Core.Stroke(iconBox, color, 1, 1)

	local icon = Instance.new("ImageLabel")
	icon.BackgroundTransparency = 1
	icon.ImageColor3 = color
	icon.ImageTransparency = 1
	icon.ScaleType = Enum.ScaleType.Fit
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromOffset(16, 16)
	icon.ZIndex = Z.Toast + 2
	icon.Parent = iconBox
	if DexUI._ApplyIcon then
		DexUI:_ApplyIcon(icon, iconSpec)
	else
		icon.Image = Core.ResolveIcon(iconSpec)
	end

	local closeHit = Instance.new("TextButton")
	closeHit.Name = "Close"
	closeHit.Text = ""
	closeHit.AutoButtonColor = false
	closeHit.BackgroundTransparency = 1
	closeHit.AnchorPoint = Vector2.new(1, 0)
	closeHit.Position = UDim2.new(1, 0, 0, 0)
	closeHit.Size = UDim2.fromOffset(22, 22)
	closeHit.ZIndex = Z.Toast + 3
	closeHit.Parent = mainRow

	local closeIc = Instance.new("ImageLabel")
	closeIc.BackgroundTransparency = 1
	closeIc.Image = Core.ResolveIcon("x")
	closeIc.ImageColor3 = DexUI.Theme.TextDim
	closeIc.ImageTransparency = 1
	closeIc.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIc.Position = UDim2.fromScale(0.5, 0.5)
	closeIc.Size = UDim2.fromOffset(13, 13)
	closeIc.ZIndex = Z.Toast + 3
	closeIc.Parent = closeHit

	local textCol = Instance.new("Frame")
	textCol.Name = "Content"
	textCol.BackgroundTransparency = 1
	textCol.AutomaticSize = Enum.AutomaticSize.Y
	textCol.Position = UDim2.fromOffset(40, 0)
	textCol.Size = UDim2.new(1, -66, 0, 0)
	textCol.ZIndex = Z.Toast + 1
	textCol.Parent = mainRow

	local colLayout = Instance.new("UIListLayout")
	colLayout.Padding = UDim.new(0, 3)
	colLayout.SortOrder = Enum.SortOrder.LayoutOrder
	colLayout.Parent = textCol

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextTransparency = 1
	titleLabel.TextSize = 14
	titleLabel.TextWrapped = true
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.AutomaticSize = Enum.AutomaticSize.Y
	titleLabel.Size = UDim2.new(1, 0, 0, 16)
	titleLabel.LayoutOrder = 1
	titleLabel.ZIndex = Z.Toast + 2
	titleLabel.Parent = textCol

	local textLabel
	if text ~= "" then
		textLabel = Instance.new("TextLabel")
		textLabel.BackgroundTransparency = 1
		textLabel.FontFace = DexUI.Theme.FontRegular
		textLabel.Text = text
		textLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(textLabel, "TextDim")
		textLabel.TextTransparency = 1
		textLabel.TextSize = 12.5
		textLabel.TextWrapped = true
		textLabel.TextXAlignment = Enum.TextXAlignment.Left
		textLabel.AutomaticSize = Enum.AutomaticSize.Y
		textLabel.LayoutOrder = 2
		textLabel.Size = UDim2.new(1, 0, 0, 14)
		textLabel.ZIndex = Z.Toast + 2
		textLabel.Parent = textCol
	end

	local subLabel
	if subContent ~= "" then
		subLabel = Instance.new("TextLabel")
		subLabel.BackgroundTransparency = 1
		subLabel.FontFace = DexUI.Theme.FontRegular
		subLabel.Text = subContent
		subLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(subLabel, "TextDim")
		subLabel.TextTransparency = 1
		subLabel.TextSize = 11.5
		subLabel.TextWrapped = true
		subLabel.TextXAlignment = Enum.TextXAlignment.Left
		subLabel.AutomaticSize = Enum.AutomaticSize.Y
		subLabel.LayoutOrder = 3
		subLabel.Size = UDim2.new(1, 0, 0, 13)
		subLabel.ZIndex = Z.Toast + 2
		subLabel.Parent = textCol
	end

	local actionButtons = {}
	if actions and #actions > 0 then
		local actionsRow = Instance.new("Frame")
		actionsRow.Name = "Actions"
		actionsRow.BackgroundTransparency = 1
		actionsRow.AutomaticSize = Enum.AutomaticSize.Y
		actionsRow.Size = UDim2.new(1, 0, 0, 0)
		actionsRow.LayoutOrder = 4
		actionsRow.ZIndex = Z.Toast + 2
		actionsRow.Parent = textCol

		local actionsLayout = Instance.new("UIListLayout")
		actionsLayout.FillDirection = Enum.FillDirection.Horizontal
		actionsLayout.Padding = UDim.new(0, 6)
		actionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		actionsLayout.Parent = actionsRow

		for i, action in actions do
			local btn = Instance.new("TextButton")
			btn.AutoButtonColor = false
			btn.BackgroundColor3 = color
			btn.BackgroundTransparency = 1
			btn.BorderSizePixel = 0
			btn.Text = ""
			btn.AutomaticSize = Enum.AutomaticSize.X
			btn.Size = UDim2.fromOffset(0, 22)
			btn.LayoutOrder = i
			btn.ZIndex = Z.Toast + 2
			btn.Parent = actionsRow
			Core.Corner(btn, 6)
			local btnStroke = Core.Stroke(btn, color, 1, 1)

			local btnPad = Instance.new("UIPadding")
			btnPad.PaddingLeft = UDim.new(0, 8)
			btnPad.PaddingRight = UDim.new(0, 8)
			btnPad.Parent = btn

			local lbl = Instance.new("TextLabel")
			lbl.BackgroundTransparency = 1
			lbl.FontFace = DexUI.Theme.Font
			lbl.Text = action.Title or action.Text or "Action"
			lbl.TextColor3 = color
			lbl.TextTransparency = 1
			lbl.TextSize = 12
			lbl.AutomaticSize = Enum.AutomaticSize.X
			lbl.Size = UDim2.fromOffset(0, 22)
			lbl.ZIndex = Z.Toast + 3
			lbl.Parent = btn

			btn.MouseEnter:Connect(Core.SafeSignalFn(function()
				Core.Tween(btn, { BackgroundTransparency = 0.7 }, 0.12)
			end))
			btn.MouseLeave:Connect(Core.SafeSignalFn(function()
				Core.Tween(btn, { BackgroundTransparency = 0.85 }, 0.12)
			end))
			btn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				if action.Callback then
					Core.SafeSpawn(action.Callback)
				end
				if action.DismissOnClick ~= false then
					dismiss()
				end
			end))

			table.insert(actionButtons, { Button = btn, Stroke = btnStroke, Label = lbl })
		end
	end

	local barHolder, bar
	if showBar then
		barHolder = Instance.new("Frame")
		barHolder.BackgroundColor3 = Color3.new(1, 1, 1)
		barHolder.BackgroundTransparency = 1
		barHolder.BorderSizePixel = 0
		barHolder.AnchorPoint = Vector2.new(0, 1)
		barHolder.Position = UDim2.new(0, 12, 1, -5)
		barHolder.Size = UDim2.new(1, -24, 0, 2)
		barHolder.ZIndex = Z.Toast + 2
		barHolder.Parent = card
		Core.Corner(barHolder, 2)

		bar = Instance.new("Frame")
		bar.BackgroundColor3 = Color3.new(1, 1, 1)
		bar.BackgroundTransparency = 1
		bar.BorderSizePixel = 0
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.new(0, 0, 0.5, 0)
		bar.Size = UDim2.fromScale(1, 1)
		bar.ZIndex = Z.Toast + 3
		bar.Parent = barHolder
		Core.Corner(bar, 2)

		local barGradient = Instance.new("UIGradient")
		barGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, color),
			ColorSequenceKeypoint.new(1, companion),
		})
		barGradient.Parent = bar
	end

	local dismissed, started, hovered = false, false, false
	local remainingTime = duration
	local barStartAt = 0
	local barTween = nil
	local timerGen = 0
	local PauseBar, RunBar
	PauseBar = function()
		timerGen += 1
		if barTween then
			pcall(barTween.Cancel, barTween)
			barTween = nil
		end
		if remainingTime and barStartAt > 0 then
			remainingTime = math.max(0.05, remainingTime - (os.clock() - barStartAt))
			barStartAt = 0
		end
	end
	RunBar = function()
		if dismissed or not remainingTime or not card.Parent then
			return
		end
		timerGen += 1
		local myGen = timerGen
		barStartAt = os.clock()
		if bar and bar.Parent then
			barTween = TweenService:Create(
				bar,
				TweenInfo.new(remainingTime, Enum.EasingStyle.Linear),
				{ Size = UDim2.new(0, 0, 1, 0) }
			)
			barTween:Play()
		end
		Core.SafeDelay(remainingTime, function()
			if not dismissed and card.Parent and myGen == timerGen and not (hovered and DexUI.Config.NotifyPauseOnHover ~= false) then
				dismiss()
			end
		end)
	end
	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		hovered = true
		if started and not dismissed then
			Core.Tween(stroke, { Transparency = 0.12 }, 0.14)
			if DexUI.Config.NotifyPauseOnHover ~= false then
				PauseBar()
			end
		end
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		hovered = false
		if started and not dismissed then
			Core.Tween(stroke, { Transparency = cleanToast and 0 or ((nStyle == "Neon Border") and 0.18 or 0.36) }, 0.16)
			if DexUI.Config.NotifyPauseOnHover ~= false and remainingTime and barStartAt == 0 then
				RunBar()
			end
		end
	end))
	function dismiss(fast)
		if dismissed or not slot.Parent then
			return
		end
		dismissed = true
		timerGen += 1
		if barTween then
			pcall(barTween.Cancel, barTween)
			barTween = nil
		end
		slot:SetAttribute("DexToastActive", false)
		if notifyKey ~= nil and DexUI._ActiveNotifyKeys[notifyKey] == dismiss then
			DexUI._ActiveNotifyKeys[notifyKey] = nil
		end
		for idx = #NotificationQueue, 1, -1 do
			if NotificationQueue[idx].Slot == slot then
				table.remove(NotificationQueue, idx)
			end
		end
		if DexUI._ActiveToasts then
			for idx = #DexUI._ActiveToasts, 1, -1 do
				if DexUI._ActiveToasts[idx].Slot == slot then
					table.remove(DexUI._ActiveToasts, idx)
				end
			end
		end
		if not started then
			slot:Destroy()
			return
		end

		local fadeTime = fast and 0.12 or 0.16
		local slideTime = fast and 0.14 or 0.22
		local collapseDelay = fast and 0.04 or 0.12
		local collapseTime = fast and 0.12 or 0.2
		local destroyDelay = fast and 0.18 or 0.34

		local curPos = DexUI.Config.NotifyPosition or "Bottom Right"
		local exitPos = UDim2.fromOffset(curPos:find("Left") and -84 or (curPos == "Top Center" and 0 or 84), curPos == "Top Center" and -36 or 0)
		local currentHeight = slot.AbsoluteSize.Y / Core.GetUIScale()
		slot.AutomaticSize = Enum.AutomaticSize.None
		slot.ClipsDescendants = true
		slot.Size = UDim2.new(1, 0, 0, currentHeight)

		Core.Tween(card, { Position = exitPos, BackgroundTransparency = 1 }, slideTime, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		Core.Tween(stroke, { Transparency = 1 }, fadeTime)
		Core.Tween(iconBox, { BackgroundTransparency = 1 }, fadeTime)
		Core.Tween(iconStroke, { Transparency = 1 }, fadeTime)
		Core.Tween(closeIc, { ImageTransparency = 1 }, fadeTime)
		Core.Tween(scale, { Scale = 0.96 }, slideTime, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		Core.Tween(icon, { ImageTransparency = 1 }, fadeTime)
		Core.Tween(titleLabel, { TextTransparency = 1 }, fadeTime)
		if textLabel then
			Core.Tween(textLabel, { TextTransparency = 1 }, fadeTime)
		end
		if subLabel then
			Core.Tween(subLabel, { TextTransparency = 1 }, fadeTime)
		end
		if barHolder and bar then
			Core.Tween(barHolder, { BackgroundTransparency = 1 }, fadeTime)
			Core.Tween(bar, { BackgroundTransparency = 1 }, fadeTime)
		end
		for _, ab in actionButtons do
			Core.Tween(ab.Button, { BackgroundTransparency = 1 }, fadeTime)
			Core.Tween(ab.Stroke, { Transparency = 1 }, fadeTime)
			Core.Tween(ab.Label, { TextTransparency = 1 }, fadeTime)
		end

		Core.SafeDelay(collapseDelay, function()
			if slot and slot.Parent then
				Core.Tween(slot, { Size = UDim2.new(1, 0, 0, 0) }, collapseTime, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			end
		end)

		Core.SafeDelay(destroyDelay, function()
			if slot and slot.Parent then
				slot:Destroy()
			end
			if DexUI._PumpToasts then
				DexUI._PumpToasts()
			end
		end)
	end

	if notifyKey ~= nil then
		DexUI._ActiveNotifyKeys[notifyKey] = dismiss
	end

	closeHit.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(closeIc, { ImageColor3 = DexUI.Theme.Text, ImageTransparency = 0 }, 0.12)
	end))
	closeHit.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(closeIc, { ImageColor3 = DexUI.Theme.TextDim, ImageTransparency = 0.35 }, 0.12)
	end))
	closeHit.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		dismiss()
	end))

	function Fn.startNotification()
		if dismissed or not slot.Parent then
			return
		end
		started = true
		slot.ClipsDescendants = false
		slot.AutomaticSize = Enum.AutomaticSize.Y
		local targetBgAlpha = cleanToast and 0 or ((nStyle == "Minimal Solid") and 0.04 or 0.06)
		local targetStrokeAlpha = cleanToast and 0 or ((nStyle == "Neon Border") and 0.16 or 0.34)
		Core.Tween(card, { Position = UDim2.fromOffset(0, 0), BackgroundTransparency = targetBgAlpha }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		Core.Tween(stroke, { Transparency = targetStrokeAlpha }, 0.22)
		Core.Tween(iconBox, { BackgroundTransparency = 0.84 }, 0.22)
		Core.Tween(iconStroke, { Transparency = 0.45 }, 0.22)
		Core.Tween(closeIc, { ImageTransparency = 0.35 }, 0.22)
		Core.Tween(scale, { Scale = 1 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		Core.Tween(icon, { ImageTransparency = 0 }, 0.22)
		Core.Tween(titleLabel, { TextTransparency = 0 }, 0.22)
		if textLabel then
			Core.Tween(textLabel, { TextTransparency = 0 }, 0.22)
		end
		if subLabel then
			Core.Tween(subLabel, { TextTransparency = 0.28 }, 0.22)
		end
		for _, ab in actionButtons do
			Core.Tween(ab.Button, { BackgroundTransparency = 0.85 }, 0.22)
			Core.Tween(ab.Stroke, { Transparency = 0.6 }, 0.22)
			Core.Tween(ab.Label, { TextTransparency = 0 }, 0.22)
		end
		if barHolder and bar then
			Core.Tween(barHolder, { BackgroundTransparency = 0.9 }, 0.22)
			Core.Tween(bar, { BackgroundTransparency = 0.05 }, 0.22)
		end
		if duration then
			RunBar()
		end
	end

	card.AutomaticSize = Enum.AutomaticSize.Y
	table.insert(NotificationQueue, {
		Slot = slot,
		Card = card,
		Start = Fn.startNotification,
		Dismiss = dismiss,
		IsDismissed = function()
			return dismissed
		end,
		CreatedAt = os.clock(),
	})
	if DexUI._ScheduleToastPump then
		DexUI._ScheduleToastPump()
	else
		Core.SafeDefer(function()
			if not dismissed and card.Parent and not started and DexUI._PumpToasts then
				DexUI._PumpToasts()
			end
		end)
	end

	return {
		Instance = card,
		Close = dismiss,
		Dismiss = dismiss,
	}
end

function Core.ComputeDialogCenter(anchorFrame)
	local view = Core.ViewportSize()
	if not anchorFrame or anchorFrame.AbsoluteSize.X <= 0 then
		return view.X / 2, view.Y / 2
	end
	local pos, size = anchorFrame.AbsolutePosition, anchorFrame.AbsoluteSize
	local cx = Core.SafeClamp(pos.X + size.X / 2, 190, math.max(190, view.X - 190))
	local cy = Core.SafeClamp(pos.Y + size.Y / 2, 110, math.max(110, view.Y - 110))
	return cx, cy
end

function Core.ComputeOverlayCenter(anchorFrame, halfW, halfH)
	local ov = Core.GetOverlayRoot()
	local ovSize = (ov and ov.AbsoluteSize.X > 0) and ov.AbsoluteSize or Core.ViewportSize()
	local ovOrigin = (ov and ov.AbsolutePosition) or Vector2.zero
	local s = Core.GetUIScale()
	local padW = math.min((halfW or 180) * s + 16, math.max(120, ovSize.X * 0.45))
	local padH = math.min((halfH or 130) * s + 16, math.max(90, ovSize.Y * 0.45))
	if anchorFrame and anchorFrame.Parent and anchorFrame.Visible and anchorFrame.AbsoluteSize.X > 0 then
		local absCenter = anchorFrame.AbsolutePosition + anchorFrame.AbsoluteSize * 0.5 - ovOrigin
		local cx = Core.SafeClamp(absCenter.X, padW, math.max(padW, ovSize.X - padW))
		local cy = Core.SafeClamp(absCenter.Y, padH, math.max(padH, ovSize.Y - padH))
		return math.round(cx), math.round(cy)
	end
	return math.round(ovSize.X * 0.5), math.round(ovSize.Y * 0.5)
end

function Core.BuildDialogShell(anchorFrame, widthPx, danger, iconName, titleText, jan)
	local ovRoot = Core.GetOverlayRoot()
	local baseScale = Core.GetUIScale()
	local maxFit = math.floor(math.max(260, ((ovRoot and ovRoot.AbsoluteSize.X > 0 and ovRoot.AbsoluteSize.X or Core.ViewportSize().X) / baseScale) - 32))
	local cardW = math.min(widthPx or 350, maxFit)
	local tintColor = danger and DexUI.Theme.Danger or DexUI.Theme.Accent

	local wrap = Instance.new("Frame")
	wrap.Name = "DialogWrap"
	wrap.BackgroundTransparency = 1
	wrap.BorderSizePixel = 0
	wrap.AnchorPoint = Vector2.new(0.5, 0.5)
	local cx, cy = Core.ComputeOverlayCenter(anchorFrame, cardW * 0.5, 120)
	wrap.Position = UDim2.fromOffset(cx, cy)
	wrap.AutomaticSize = Enum.AutomaticSize.Y
	wrap.Size = UDim2.new(0, cardW, 0, 0)
	wrap.ZIndex = Z.ModalTop
	wrap.Parent = ovRoot

	local scale = Instance.new("UIScale")
	scale.Scale = baseScale * 0.92
	scale.Parent = wrap

	local shadow = Instance.new("ImageLabel")
	shadow.Name = "DialogShadow"
	shadow.BackgroundTransparency = 1
	shadow.Image = OVERLAY_SHADOW
	shadow.ImageColor3 = Color3.new(0, 0, 0)
	shadow.ImageTransparency = 1
	shadow.ScaleType = Enum.ScaleType.Slice
	shadow.SliceCenter = Rect.new(49, 49, 450, 450)
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.fromScale(0.5, 0.5)
	shadow.Size = UDim2.new(1, 44, 1, 44)
	shadow.ZIndex = Z.ModalTop - 1
	shadow.Parent = wrap

	local dialog = Instance.new("Frame")
	dialog.Name = "DialogCard"
	dialog.BackgroundColor3 = DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.34)
	dialog.BackgroundTransparency = 1
	dialog.BorderSizePixel = 0
	dialog.Active = true
	dialog.ClipsDescendants = true
	dialog.AutomaticSize = Enum.AutomaticSize.Y
	dialog.Size = UDim2.new(1, 0, 0, 0)
	dialog.ZIndex = Z.ModalTop
	dialog.Parent = wrap
	Core.Corner(dialog, 16)
	local cleanDialog = DexUI.Config.CardStyle == "Clean"
	local dialogStroke = Core.Stroke(dialog, cleanDialog and DexUI.Tone("Line2") or tintColor, cleanDialog and 1 or 1.25, 1)

	local topRim = Instance.new("Frame")
	topRim.Name = "AccentRim"
	topRim.BackgroundColor3 = tintColor
	topRim.BackgroundTransparency = 1
	topRim.BorderSizePixel = 0
	topRim.Position = UDim2.new(0, 24, 0, 0)
	topRim.Size = UDim2.new(1, -48, 0, 2)
	topRim.ZIndex = Z.ModalTop + 3
	topRim.Visible = not cleanDialog
	topRim.Parent = dialog
	Core.Corner(topRim, 1)
	local rimGrad = Instance.new("UIGradient")
	rimGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.2),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.75, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	rimGrad.Parent = topRim

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.Size = UDim2.new(1, 0, 0, 0)
	body.ZIndex = Z.ModalTop + 1
	body.Parent = dialog

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 20)
	padding.PaddingBottom = UDim.new(0, 18)
	padding.PaddingLeft = UDim.new(0, 20)
	padding.PaddingRight = UDim.new(0, 20)
	padding.Parent = body

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 11)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = body

	local headerRow = Instance.new("Frame")
	headerRow.BackgroundTransparency = 1
	headerRow.AutomaticSize = Enum.AutomaticSize.Y
	headerRow.Size = UDim2.new(1, 0, 0, 32)
	headerRow.LayoutOrder = 1
	headerRow.ZIndex = Z.ModalTop + 1
	headerRow.Parent = body

	local iconBox = Instance.new("Frame")
	iconBox.BackgroundColor3 = tintColor
	iconBox.BackgroundTransparency = 1
	iconBox.BorderSizePixel = 0
	iconBox.Size = UDim2.fromOffset(32, 32)
	iconBox.AnchorPoint = Vector2.new(0, 0.5)
	iconBox.Position = UDim2.new(0, 0, 0.5, 0)
	iconBox.ZIndex = Z.ModalTop + 2
	iconBox.Parent = headerRow
	Core.Corner(iconBox, 9)
	local iconStroke = Core.Stroke(iconBox, tintColor, 1, 1)

	local iconImg = Instance.new("ImageLabel")
	iconImg.BackgroundTransparency = 1
	iconImg.Image = Core.ResolveIcon(iconName or (danger and "triangle-alert" or "circle-question-mark"))
	iconImg.ImageColor3 = tintColor
	iconImg.ImageTransparency = 1
	iconImg.AnchorPoint = Vector2.new(0.5, 0.5)
	iconImg.Position = UDim2.fromScale(0.5, 0.5)
	iconImg.Size = UDim2.fromOffset(16, 16)
	iconImg.ZIndex = Z.ModalTop + 3
	iconImg.Parent = iconBox

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = titleText
	titleLabel.TextColor3 = danger and DexUI.Theme.Danger or DexUI.Theme.Text
	titleLabel.TextTransparency = 1
	titleLabel.TextSize = 17
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	titleLabel.TextWrapped = true
	titleLabel.AutomaticSize = Enum.AutomaticSize.Y
	titleLabel.Position = UDim2.new(0, 42, 0, 0)
	titleLabel.Size = UDim2.new(1, -42, 0, 32)
	titleLabel.ZIndex = Z.ModalTop + 2
	titleLabel.Parent = headerRow

	return {
		Wrap = wrap,
		Scale = scale,
		BaseScale = baseScale,
		Shadow = shadow,
		Dialog = dialog,
		Stroke = dialogStroke,
		TopRim = topRim,
		Body = body,
		IconBox = iconBox,
		IconStroke = iconStroke,
		IconImg = iconImg,
		TitleLabel = titleLabel,
		TintColor = tintColor,
	}
end

function Core.MakeDialogButton(buttonsRow, jan, text_, order, filled, danger)
	local accentFill = danger and DexUI.Theme.Danger or DexUI.Theme.Accent
	local btnBg = filled and accentFill or DexUI.Theme.Surface
	local baseAlpha = filled and 0.1 or 0.25
	local hoverAlpha = filled and 0 or 0.08
	local strokeTint = filled and accentFill or Color3.new(1, 1, 1)
	local baseStrokeAlpha = filled and 0.4 or 0.78

	local btn = Instance.new("TextButton")
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = btnBg
	btn.BackgroundTransparency = baseAlpha
	btn.BorderSizePixel = 0
	btn.Size = UDim2.new(0.5, -4, 1, 0)
	btn.LayoutOrder = order
	btn.ZIndex = Z.ModalTop + 2
	btn.Parent = buttonsRow
	Core.Corner(btn, 10)
	local btnStroke = Core.Stroke(btn, strokeTint, 1, baseStrokeAlpha)

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.FontFace = DexUI.Theme.Font
	lbl.Text = text_
	lbl.TextColor3 = filled and Color3.new(1, 1, 1) or DexUI.Theme.Text
	lbl.TextSize = 14
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.ZIndex = Z.ModalTop + 3
	lbl.Parent = btn

	jan:Add(btn.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(btn, { BackgroundTransparency = hoverAlpha }, 0.12)
		Core.Tween(btnStroke, { Transparency = math.max(baseStrokeAlpha - 0.22, 0.1) }, 0.12)
	end)))
	jan:Add(btn.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(btn, { BackgroundTransparency = baseAlpha }, 0.12)
		Core.Tween(btnStroke, { Transparency = baseStrokeAlpha }, 0.12)
	end)))

	return btn
end

function DexUI:Confirm(opts)
	local Fn = {}
	opts = opts or {}
	local title = opts.Title or "Confirm"
	local text = opts.Text or ""
	local confirmText = opts.ConfirmText or "Confirm"
	local cancelText = opts.CancelText or "Cancel"
	local danger = opts.Danger == true
	local anchorFrame = opts.Window
	if type(anchorFrame) == "table" then
		anchorFrame = anchorFrame._gui
	end

	local jan = Janitor.new()
	local closed = false
	local backdrop, vig
	local shell = Core.BuildDialogShell(anchorFrame, 356, danger, danger and "triangle-alert" or "circle-question-mark", title, jan)
	backdrop, vig = Core.MakeOverlayBackdrop(function()
		Fn.close(false)
	end)

	local textLabel
	if text ~= "" then
		textLabel = Instance.new("TextLabel")
		textLabel.BackgroundTransparency = 1
		textLabel.FontFace = DexUI.Theme.FontRegular
		textLabel.Text = text
		textLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(textLabel, "TextDim")
		textLabel.TextTransparency = 1
		textLabel.TextSize = 13.5
		textLabel.TextWrapped = true
		textLabel.TextXAlignment = Enum.TextXAlignment.Left
		textLabel.LineHeight = 1.28
		textLabel.AutomaticSize = Enum.AutomaticSize.Y
		textLabel.Size = UDim2.new(1, 0, 0, 14)
		textLabel.LayoutOrder = 2
		textLabel.ZIndex = Z.ModalTop + 1
		textLabel.Parent = shell.Body
	end

	local buttonsRow = Instance.new("Frame")
	buttonsRow.BackgroundTransparency = 1
	buttonsRow.Size = UDim2.new(1, 0, 0, 40)
	buttonsRow.LayoutOrder = 3
	buttonsRow.ZIndex = Z.ModalTop + 1
	buttonsRow.Parent = shell.Body

	local rowPad = Instance.new("UIPadding")
	rowPad.PaddingTop = UDim.new(0, 6)
	rowPad.Parent = buttonsRow

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = buttonsRow

	local cancelBtn = Core.MakeDialogButton(buttonsRow, jan, cancelText, 1, false, danger)
	local confirmBtn = Core.MakeDialogButton(buttonsRow, jan, confirmText, 2, true, danger)

	function Fn.close(confirmed)
		if closed then
			return
		end
		closed = true

		Core.Tween(shell.Scale, { Scale = shell.BaseScale * 0.92 }, 0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		Core.Tween(shell.Shadow, { ImageTransparency = 1 }, 0.16)
		Core.Tween(shell.Dialog, { BackgroundTransparency = 1 }, 0.16)
		Core.Tween(shell.Stroke, { Transparency = 1 }, 0.16)
		Core.Tween(shell.TopRim, { BackgroundTransparency = 1 }, 0.12)
		Core.Tween(shell.IconBox, { BackgroundTransparency = 1 }, 0.12)
		Core.Tween(shell.IconStroke, { Transparency = 1 }, 0.12)
		Core.Tween(shell.IconImg, { ImageTransparency = 1 }, 0.12)
		Core.Tween(shell.TitleLabel, { TextTransparency = 1 }, 0.12)
		if textLabel then
			Core.Tween(textLabel, { TextTransparency = 1 }, 0.12)
		end
		Core.Tween(backdrop, { BackgroundTransparency = 1 }, 0.18)
		Core.Tween(vig, { ImageTransparency = 1 }, 0.18)

		Core.SafeDelay(0.18, function()
			jan:Destroy()
			if backdrop then
				backdrop:Destroy()
			end
			if shell.Wrap then
				shell.Wrap:Destroy()
			end
		end)

		if opts.Callback then
			Core.SafeSpawn(opts.Callback, confirmed)
		end
	end

	jan:Add(cancelBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Fn.close(false)
	end)))
	jan:Add(confirmBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Fn.close(true)
	end)))

	jan:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input, gameProcessed)
		if gameProcessed or closed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
			Fn.close(true)
		elseif input.KeyCode == Enum.KeyCode.Escape then
			Fn.close(false)
		end
	end)))

	Core.Tween(backdrop, { BackgroundTransparency = 0.48 }, 0.2)
	Core.Tween(vig, { ImageTransparency = 0.45 }, 0.2)
	Core.Tween(shell.Shadow, { ImageTransparency = 0.34 }, 0.22)
	Core.Tween(shell.Dialog, { BackgroundTransparency = 0 }, 0.16)
	Core.Tween(shell.Stroke, { Transparency = 0.36 }, 0.18)
	Core.Tween(shell.TopRim, { BackgroundTransparency = 0.25 }, 0.2)
	Core.Tween(shell.IconBox, { BackgroundTransparency = 0.84 }, 0.18)
	Core.Tween(shell.IconStroke, { Transparency = 0.48 }, 0.18)
	Core.Tween(shell.IconImg, { ImageTransparency = 0 }, 0.18)
	Core.Tween(shell.TitleLabel, { TextTransparency = 0 }, 0.18)
	if textLabel then
		Core.Tween(textLabel, { TextTransparency = 0 }, 0.18)
	end
	Core.Tween(shell.Scale, { Scale = shell.BaseScale }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	return { Close = Fn.close }
end

function DexUI:Ask(opts)
	local Fn = {}
	opts = opts or {}
	local thread = coroutine.running()
	local answered = false
	local answer = false
	local handle = nil
	function Fn.finish(value)
		if answered then
			return
		end
		answered = true
		answer = value == true
		if coroutine.status(thread) == "suspended" then
			task.spawn(thread)
		end
	end
	handle = DexUI:Confirm({
		Title = opts.Title or "Are you sure?",
		Text = opts.Text or "",
		ConfirmText = opts.YesText or "Yes",
		CancelText = opts.NoText or "No",
		Danger = opts.Danger == true,
		Window = opts.Window,
		Callback = Fn.finish,
	})
	local timeout = opts.Timeout
	if timeout == nil then
		timeout = 90
	end
	if timeout > 0 then
		Core.SafeDelay(timeout, function()
			if not answered and handle and handle.Close then
				handle.Close(false)
			end
			Fn.finish(false)
		end)
	end
	if not answered then
		coroutine.yield()
	end
	return answer
end

function DexUI:Modal(opts)
	local Fn = {}
	opts = opts or {}
	local title = opts.Title or "Modal"
	local text = opts.Text or ""
	local confirmText = opts.ConfirmText or "Confirm"
	local cancelText = opts.CancelText or "Cancel"
	local danger = opts.Danger == true
	local fields = opts.Fields or {}
	local anchorFrame = opts.Window
	if type(anchorFrame) == "table" then
		anchorFrame = anchorFrame._gui
	end

	local jan = Janitor.new()
	local closed = false
	local backdrop, vig
	local shell = Core.BuildDialogShell(anchorFrame, 372, danger, danger and "triangle-alert" or "sliders-horizontal", title, jan)
	backdrop, vig = Core.MakeOverlayBackdrop(function()
		Fn.close(false)
	end)

	local textLabel
	if text ~= "" then
		textLabel = Instance.new("TextLabel")
		textLabel.BackgroundTransparency = 1
		textLabel.FontFace = DexUI.Theme.FontRegular
		textLabel.Text = text
		textLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(textLabel, "TextDim")
		textLabel.TextTransparency = 1
		textLabel.TextSize = 13
		textLabel.TextWrapped = true
		textLabel.TextXAlignment = Enum.TextXAlignment.Left
		textLabel.LineHeight = 1.25
		textLabel.AutomaticSize = Enum.AutomaticSize.Y
		textLabel.Size = UDim2.new(1, 0, 0, 14)
		textLabel.LayoutOrder = 2
		textLabel.ZIndex = Z.ModalTop + 1
		textLabel.Parent = shell.Body
	end

	local fieldsHolder = Instance.new("Frame")
	fieldsHolder.BackgroundTransparency = 1
	fieldsHolder.AutomaticSize = Enum.AutomaticSize.Y
	fieldsHolder.Size = UDim2.new(1, 0, 0, 0)
	fieldsHolder.LayoutOrder = 3
	fieldsHolder.ZIndex = Z.ModalTop + 1
	fieldsHolder.Parent = shell.Body

	local fieldsLayout = Instance.new("UIListLayout")
	fieldsLayout.Padding = UDim.new(0, 10)
	fieldsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	fieldsLayout.Parent = fieldsHolder

	local fieldBoxes = {}
	local fieldOrder = {}

	for i, field in fields do
		local isTextarea = field.Type == "textarea"
		local labelH = field.Label and field.Label ~= "" and 16 or 0
		local boxH = isTextarea and 60 or 36

		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.AutomaticSize = Enum.AutomaticSize.Y
		holder.Size = UDim2.new(1, 0, 0, 0)
		holder.LayoutOrder = i
		holder.ZIndex = Z.ModalTop + 1
		holder.Parent = fieldsHolder

		local holderLayout = Instance.new("UIListLayout")
		holderLayout.Padding = UDim.new(0, 4)
		holderLayout.SortOrder = Enum.SortOrder.LayoutOrder
		holderLayout.Parent = holder

		if labelH > 0 then
			local lbl = Instance.new("TextLabel")
			lbl.BackgroundTransparency = 1
			lbl.FontFace = DexUI.Theme.FontRegular
			lbl.Text = tostring(field.Label or ""):gsub("^%l", string.upper)
			lbl.TextColor3 = danger and DexUI.Theme.Danger or DexUI.Theme.TextDim
			lbl.TextSize = 11
			lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.Size = UDim2.new(1, 0, 0, labelH)
			lbl.LayoutOrder = 1
			lbl.ZIndex = Z.ModalTop + 2
			lbl.Parent = holder
		end

		local fieldFrame = Instance.new("Frame")
		fieldFrame.BackgroundColor3 = DexUI.Theme.Surface
		fieldFrame.BackgroundTransparency = 0.25
		fieldFrame.BorderSizePixel = 0
		fieldFrame.Size = UDim2.new(1, 0, 0, boxH)
		fieldFrame.LayoutOrder = 2
		fieldFrame.ZIndex = Z.ModalTop + 2
		fieldFrame.Parent = holder
		Core.Corner(fieldFrame, 9)
		local fieldStroke = Core.Stroke(fieldFrame, Color3.new(1, 1, 1), 1, 0.82)

		local fieldPad = Instance.new("UIPadding")
		fieldPad.PaddingLeft = UDim.new(0, 10)
		fieldPad.PaddingRight = UDim.new(0, 10)
		fieldPad.PaddingTop = UDim.new(0, isTextarea and 8 or 0)
		fieldPad.Parent = fieldFrame

		local box = Instance.new("TextBox")
		box.ClearTextOnFocus = false
		box.MultiLine = isTextarea
		box.FontFace = DexUI.Theme.FontRegular
		box.PlaceholderText = field.Placeholder or ""
		box.PlaceholderColor3 = DexUI.Theme.TextDim
		box.Text = tostring(field.Default or "")
		box.TextColor3 = DexUI.Theme.Text
		Core.Role(box, "Text")
		box.TextSize = 13
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.TextYAlignment = isTextarea and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
		box.TextWrapped = isTextarea
		box.ClipsDescendants = true
		box.BackgroundTransparency = 1
		box.Size = UDim2.fromScale(1, 1)
		box.ZIndex = Z.ModalTop + 3
		box.Parent = fieldFrame

		if field.MaxLength then
			jan:Add(box:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
				if utf8.len(box.Text) and utf8.len(box.Text) > field.MaxLength then
					box.Text = string.sub(box.Text, 1, field.MaxLength)
				end
			end)))
		end

		jan:Add(box.Focused:Connect(Core.SafeSignalFn(function()
			Core.Tween(fieldStroke, { Color = DexUI.Theme.Accent, Transparency = 0.22 }, 0.18)
			Core.Tween(fieldFrame, { BackgroundTransparency = 0.08 }, 0.18)
		end)))
		jan:Add(box.FocusLost:Connect(Core.SafeSignalFn(function()
			Core.Tween(fieldStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.82 }, 0.18)
			Core.Tween(fieldFrame, { BackgroundTransparency = 0.25 }, 0.18)
		end)))

		local entry = { Type = field.Type, Box = box, Multiline = isTextarea }
		fieldBoxes[field.Key or i] = entry
		table.insert(fieldOrder, entry)
	end

	local buttonsRow = Instance.new("Frame")
	buttonsRow.BackgroundTransparency = 1
	buttonsRow.Size = UDim2.new(1, 0, 0, 40)
	buttonsRow.LayoutOrder = 4
	buttonsRow.ZIndex = Z.ModalTop + 1
	buttonsRow.Parent = shell.Body

	local rowPad = Instance.new("UIPadding")
	rowPad.PaddingTop = UDim.new(0, 4)
	rowPad.Parent = buttonsRow

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = buttonsRow

	local cancelBtn = Core.MakeDialogButton(buttonsRow, jan, cancelText, 1, false, danger)
	local confirmBtn = Core.MakeDialogButton(buttonsRow, jan, confirmText, 2, true, danger)

	function Fn.collectValues()
		local values = {}
		for key, entry in fieldBoxes do
			if entry.Type == "tags" then
				local list = {}
				for piece in string.gmatch(entry.Box.Text, "[^,]+") do
					local trimmed = piece:gsub("^%s+", ""):gsub("%s+$", "")
					if trimmed ~= "" then
						table.insert(list, trimmed)
					end
				end
				values[key] = list
			else
				values[key] = entry.Box.Text
			end
		end
		return values
	end

	function Fn.close(confirmed)
		if closed then
			return
		end
		closed = true

		Core.Tween(shell.Scale, { Scale = shell.BaseScale * 0.92 }, 0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		Core.Tween(shell.Shadow, { ImageTransparency = 1 }, 0.16)
		Core.Tween(shell.Dialog, { BackgroundTransparency = 1 }, 0.16)
		Core.Tween(shell.Stroke, { Transparency = 1 }, 0.16)
		Core.Tween(shell.TopRim, { BackgroundTransparency = 1 }, 0.12)
		Core.Tween(shell.IconBox, { BackgroundTransparency = 1 }, 0.12)
		Core.Tween(shell.IconStroke, { Transparency = 1 }, 0.12)
		Core.Tween(shell.IconImg, { ImageTransparency = 1 }, 0.12)
		Core.Tween(shell.TitleLabel, { TextTransparency = 1 }, 0.12)
		if textLabel then
			Core.Tween(textLabel, { TextTransparency = 1 }, 0.12)
		end
		Core.Tween(backdrop, { BackgroundTransparency = 1 }, 0.18)
		Core.Tween(vig, { ImageTransparency = 1 }, 0.18)

		Core.SafeDelay(0.18, function()
			jan:Destroy()
			if backdrop then
				backdrop:Destroy()
			end
			if shell.Wrap then
				shell.Wrap:Destroy()
			end
		end)

		if opts.Callback then
			Core.SafeSpawn(opts.Callback, confirmed, confirmed and Fn.collectValues() or nil)
		end
	end

	jan:Add(cancelBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Fn.close(false)
	end)))
	jan:Add(confirmBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Fn.close(true)
	end)))

	jan:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input, gameProcessed)
		if gameProcessed or closed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			Fn.close(false)
		end
	end)))

	Core.Tween(backdrop, { BackgroundTransparency = 0.48 }, 0.2)
	Core.Tween(vig, { ImageTransparency = 0.45 }, 0.2)
	Core.Tween(shell.Shadow, { ImageTransparency = 0.34 }, 0.22)
	Core.Tween(shell.Dialog, { BackgroundTransparency = 0 }, 0.16)
	Core.Tween(shell.Stroke, { Transparency = 0.36 }, 0.18)
	Core.Tween(shell.TopRim, { BackgroundTransparency = 0.25 }, 0.2)
	Core.Tween(shell.IconBox, { BackgroundTransparency = 0.84 }, 0.18)
	Core.Tween(shell.IconStroke, { Transparency = 0.48 }, 0.18)
	Core.Tween(shell.IconImg, { ImageTransparency = 0 }, 0.18)
	Core.Tween(shell.TitleLabel, { TextTransparency = 0 }, 0.18)
	if textLabel then
		Core.Tween(textLabel, { TextTransparency = 0 }, 0.18)
	end
	Core.Tween(shell.Scale, { Scale = shell.BaseScale }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	if fieldOrder[1] and opts.AutoFocus ~= false then
		Core.SafeDefer(function()
			if not closed and fieldOrder[1].Box and fieldOrder[1].Box.Parent then
				fieldOrder[1].Box:CaptureFocus()
			end
		end)
	end

	for index, entry in fieldOrder do
		if entry.Box and not entry.Multiline then
			jan:Add(entry.Box.FocusLost:Connect(Core.SafeSignalFn(function(enterPressed)
				if not enterPressed or closed then
					return
				end
				local nextEntry = fieldOrder[index + 1]
				if nextEntry and nextEntry.Box and nextEntry.Box.Parent then
					nextEntry.Box:CaptureFocus()
				else
					Fn.close(true)
				end
			end)))
		end
	end

	return { Close = Fn.close }
end

local DRAG_SMOOTH_SPEED = 22

function Core.SetupSmoothDrag(frame, handle, janitor, extraHandles)
	local Fn = {}
	handle = handle or frame

	local detector = handle:FindFirstChildWhichIsA("UIDragDetector")
	if detector then
		detector.Enabled = false
	end

	local dragging = false
	local settling = false
	local mouseOffset = Vector2.zero
	local activeInput = nil

	function Fn.frameOffset()
		local pos = frame.Position
		local parentSize = Core.ViewportSize()
		if frame.Parent and frame.Parent:IsA("GuiObject") and frame.Parent.AbsoluteSize.X > 0 then
			parentSize = frame.Parent.AbsoluteSize
		end
		local s = Core.GetUIScale()
		return Vector2.new(pos.X.Scale * parentSize.X + pos.X.Offset * s, pos.Y.Scale * parentSize.Y + pos.Y.Offset * s)
	end

	local currentPosition = Fn.frameOffset()
	local targetPosition = currentPosition

	function Fn.clampToScreen(pos)
		local view = Core.ViewportSize()
		local size = frame.AbsoluteSize
		local anchor = frame.AnchorPoint
		local minVisible = 60
		local left = pos.X - size.X * anchor.X
		local top = pos.Y - size.Y * anchor.Y
		left = Core.SafeClamp(left, -size.X + minVisible, view.X - minVisible)

		top = Core.SafeClamp(top, -GuiService:GetGuiInset().Y, view.Y - minVisible)
		return Vector2.new(left + size.X * anchor.X, top + size.Y * anchor.Y)
	end

	local api = {}

	function api.Sync()
		currentPosition = Fn.frameOffset()
		targetPosition = currentPosition
		settling = false
	end

	local dragConn = nil
	function Fn.stopDragFollow()
		if dragConn then
			dragConn:Disconnect()
			dragConn = nil
		end
	end
	janitor:Add(Fn.stopDragFollow)

	function Fn.ensureDragFollow()
		if dragConn then
			return
		end
		dragConn = RunService.RenderStepped:Connect(Core.SafeSignalFn(function(dt)
			if not frame.Parent or (not dragging and not settling) then
				Fn.stopDragFollow()
				return
			end

			local alpha = 1 - math.exp(-DRAG_SMOOTH_SPEED * dt)
			currentPosition = currentPosition:Lerp(targetPosition, alpha)

			if not dragging and (currentPosition - targetPosition).Magnitude < 0.5 then
				currentPosition = targetPosition
				settling = false
				Fn.stopDragFollow()
			end

			local s = Core.GetUIScale()
			frame.Position = UDim2.fromOffset(math.round(currentPosition.X / s), math.round(currentPosition.Y / s))
		end))
	end

	function Fn.beginDrag(input)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if dragging then
			return
		end
		dragging = true
		settling = true
		activeInput = input
		currentPosition = Fn.frameOffset()
		targetPosition = currentPosition
		mouseOffset = Vector2.new(input.Position.X, input.Position.Y) - currentPosition
		Fn.ensureDragFollow()
	end

	janitor:Add(handle.InputBegan:Connect(Core.SafeSignalFn(Fn.beginDrag)))
	for _, extra in extraHandles or {} do
		janitor:Add(extra.InputBegan:Connect(Core.SafeSignalFn(Fn.beginDrag)))
	end

	janitor:Add(UserInputService.InputChanged:Connect(Core.SafeSignalFn(function(input)
		if not dragging then
			return
		end
		if
			input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch and activeInput and input ~= activeInput then
			return
		end
		targetPosition = Fn.clampToScreen(Vector2.new(input.Position.X, input.Position.Y) - mouseOffset)
	end)))

	janitor:Add(UserInputService.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if
			input == activeInput
			or (
				activeInput
				and activeInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1
			)
		then
			dragging = false
			activeInput = nil
		end
	end)))

	return api
end

function Core.SetupResize(frame, handle, janitor, opts)
	opts = opts or {}
	local minSize = opts.MinSize or Vector2.new(420, 300)
	local onResize = opts.OnResize

	local resizing = false
	local startSize, startTopLeft, startInput, activeInput

	janitor:Add(handle.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if resizing then
			return
		end
		resizing = true
		activeInput = input
		startSize = frame.AbsoluteSize
		startTopLeft = frame.AbsolutePosition
		startInput = Vector2.new(input.Position.X, input.Position.Y)
	end)))

	janitor:Add(UserInputService.InputChanged:Connect(Core.SafeSignalFn(function(input)
		if not resizing then
			return
		end
		if
			input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch and activeInput and input ~= activeInput then
			return
		end

		local view = Core.ViewportSize()
		local delta = Vector2.new(input.Position.X, input.Position.Y) - startInput
		local maxW = math.max(view.X - startTopLeft.X - 8, 100)
		local maxH = math.max(view.Y - startTopLeft.Y - 8, 100)
		local newW = Core.SafeClamp(startSize.X + delta.X, math.min(minSize.X, maxW), maxW)
		local newH = Core.SafeClamp(startSize.Y + delta.Y, math.min(minSize.Y, maxH), maxH)

		local s = Core.GetUIScale()
		frame.Size = UDim2.fromOffset(math.round(newW / s), math.round(newH / s))

		local centerX = startTopLeft.X + newW / 2
		local centerY = startTopLeft.Y + newH / 2
		frame.Position = UDim2.fromOffset(math.round(centerX / s), math.round(centerY / s))

		if onResize then
			onResize(frame.Size, false)
		end
	end)))

	janitor:Add(UserInputService.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if not resizing then
			return
		end
		if
			input == activeInput
			or (
				activeInput
				and activeInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1
			)
		then
			resizing = false
			activeInput = nil
			if onResize then
				onResize(frame.Size, true)
			end
		end
	end)))
end

local DRAG_THRESHOLD = 6

function Core.BaseCard(parent, height)
	local vfx = DexUI._Vfx
	local card = Instance.new("Frame")
	card.BackgroundColor3 = DexUI.Theme.Surface
	card.BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26
	card.BorderSizePixel = 0
	card.Size = UDim2.new(1, 0, 0, height or 44)
	card.ZIndex = Z.Content
	card.Parent = parent
	Core.Role(card, "Surface")
	Core.Corner(card, DexUI.Theme.CornerRadiusSm)

	local cardGrad = Instance.new("UIGradient")
	cardGrad.Name = "CardGrad"
	cardGrad.Rotation = 18
	cardGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, (DexUI.Theme.AccentDeep or DexUI.Theme.Surface):Lerp(DexUI.Theme.Surface, 0.45)),
		ColorSequenceKeypoint.new(0.55, DexUI.Theme.Surface),
		ColorSequenceKeypoint.new(1, DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.65)),
	})
	cardGrad.Parent = card

	local cardStroke, strokeGrad
	if vfx then
		cardStroke, strokeGrad = vfx.AddDirectionalStroke(card, 1.15, vfx.CardStrokeRest(), 0.88, 24, false)
	else
		cardStroke = Core.Stroke(card, Color3.new(1, 1, 1), 1, 0.85)
	end

	if vfx then
		vfx.RegisterCard(card, cardStroke, cardGrad, strokeGrad, nil)
	end

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		local info = vfx and vfx.Cards[card]
		if info then
			info.Hovered = true
		end
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.08 }, 0.14)
		if cardStroke then
			Core.Tween(cardStroke, { Transparency = vfx and vfx.CardStrokeHover() or 0.26 }, 0.14)
		end
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		local info = vfx and vfx.Cards[card]
		if info then
			info.Hovered = false
		end
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.16 }, 0.18)
		if cardStroke then
			Core.Tween(cardStroke, { Transparency = vfx and vfx.CardStrokeRest() or 0.64 }, 0.18)
		end
	end))

	return card
end

function Core.AddLeadingIcon(card, icon, height)
	local asset = icon and Core.ResolveIcon(icon) or ""
	if asset == "" and type(icon) ~= "table" then
		return 14, nil
	end
	local isFullColor = type(icon) == "table"
		or (type(icon) == "string" and (icon:match("^rbxassetid://") or icon:match("^rbxthumb://") or icon:match("^gameimg:") or icon:match("^gamesprite:") or icon:match("^item:") or icon:match("^game")))

	local tileSize = (height and height >= 48) and 28 or 24
	if DexUI._Vfx and DexUI._Vfx.CreateIconTile then
		local tile = DexUI._Vfx.CreateIconTile(card, type(icon) == "table" and icon or asset, tileSize, Z.Content + 1, isFullColor)
		return 14 + tileSize + 12, tile
	end

	local img = Instance.new("ImageLabel")
	img.Name = "LeadingIcon"
	img.BackgroundTransparency = 1
	if isFullColor then
		img.ImageColor3 = Color3.new(1, 1, 1)
		img:SetAttribute("DexUINoTheme", true)
	else
		img.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(img, "TextDim")
	end
	if DexUI._ApplyIcon then
		DexUI:_ApplyIcon(img, icon)
	else
		img.Image = asset
	end
	img.Size = UDim2.fromOffset(16, 16)
	img.AnchorPoint = Vector2.new(0, 0.5)
	img.Position = UDim2.new(0, 14, 0.5, 0)
	img.ZIndex = Z.Content + 1
	img.Parent = card
	return 14 + 16 + 10, img
end

function Core.AddTitleDesc(card, x, rightReserve, title, description, baseHeight, extraBottom)
	local Fn = {}
	extraBottom = extraBottom or 0
	local hasDesc = description ~= nil and description ~= ""
	local delta = math.max(0, tonumber(DexUI.Config.TextSizeOffset) or 0)
	local titleH = math.max(17, 13 + delta + 4)
	local descH = math.max(15, 12 + delta + 3)
	local gap = 3

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 13
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Size =
		UDim2.new(1, -(x + (type(rightReserve) == "function" and rightReserve() or rightReserve)), 0, titleH)
	titleLabel.Position = UDim2.fromOffset(x, 0)
	titleLabel.ZIndex = Z.Content + 1
	titleLabel.Parent = card

	local topInit = math.floor((baseHeight - titleH) / 2)
	titleLabel.Position = UDim2.fromOffset(x, topInit)

	local descLabel
	if hasDesc then
		descLabel = Instance.new("TextLabel")
		descLabel.Name = "Description"
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = description
		descLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLabel, "TextDim")
		descLabel.TextSize = 12
		descLabel.TextWrapped = true
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextYAlignment = Enum.TextYAlignment.Top
		descLabel.Size =
			UDim2.new(1, -(x + (type(rightReserve) == "function" and rightReserve() or rightReserve)), 0, descH)
		descLabel.Position = UDim2.fromOffset(x, topInit + titleH + gap)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = card
	end

	local lastWidth = -1
	local lastReserve = -1
	local lastDelta = -1
	local lastTopPortion = baseHeight

	function Fn.relayout()
		Core.RestoreIdentity()
		local cardW = card.AbsoluteSize.X / Core.GetUIScale()
		if cardW <= 0 then
			return
		end
		local curDelta = math.max(0, tonumber(DexUI.Config.TextSizeOffset) or 0)
		local reserve = type(rightReserve) == "function" and rightReserve() or rightReserve
		if math.abs(cardW - lastWidth) < 1 and reserve == lastReserve and curDelta == lastDelta then
			return
		end
		lastReserve = reserve
		lastDelta = curDelta
		local curTitleH = math.max(17, 13 + curDelta + 4)
		local curDescH = math.max(15, 12 + curDelta + 3)
		titleLabel.Size = UDim2.new(1, -(x + reserve), 0, curTitleH)
		lastWidth = cardW

		local avail = math.max(cardW - x - reserve, 1)
		local realDescH = curDescH
		if hasDesc then
			local _, h = Core.MeasureText(description, 12 + curDelta, avail)
			realDescH = math.max(curDescH, h)
			descLabel.Size =
				UDim2.new(1, -(x + (type(rightReserve) == "function" and rightReserve() or rightReserve)), 0, realDescH)
		end

		local blockH = hasDesc and (curTitleH + gap + realDescH) or curTitleH
		local topPortion = math.max(baseHeight, blockH + 20)
		lastTopPortion = topPortion
		card.Size = UDim2.new(1, 0, 0, topPortion + extraBottom)
		card:SetAttribute("DexUICardH", topPortion + extraBottom)

		local top = math.floor((topPortion - blockH) / 2)
		titleLabel.Position = UDim2.fromOffset(x, top)
		if hasDesc then
			descLabel.Position = UDim2.fromOffset(x, top + curTitleH + gap)
		end
		if extraBottom > 0 then
			local lead = card:FindFirstChild("LeadingIcon")
			if lead then
				lead.AnchorPoint = Vector2.new(0, 0.5)
				lead.Position = UDim2.new(0, 14, 0, math.floor(topPortion / 2))
			end
		end
	end

	if hasDesc or type(rightReserve) == "function" or delta > 2 then
		card:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
			Core.QueueLayout(Fn.relayout)
		end))
		Core.QueueLayout(Fn.relayout)
	end

	return titleLabel, descLabel, Fn.relayout, function()
		return lastTopPortion
	end
end

function Core.AddEmptyState(scroll, overlayParent, janitor)
	local Fn = {}
	local emptyState = Instance.new("Frame")
	emptyState.Name = "EmptyState"
	emptyState.BackgroundTransparency = 1
	emptyState.Size = UDim2.fromScale(1, 1)
	emptyState.ZIndex = (scroll.ZIndex or 0) + 5
	emptyState.Parent = overlayParent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.Parent = emptyState

	local icon = Instance.new("ImageLabel")
	icon.BackgroundTransparency = 1
	icon.Image = Core.ResolveIcon("frown")
	icon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(icon, "TextDim")
	icon.Size = UDim2.fromOffset(26, 26)
	icon.LayoutOrder = 1
	icon.ZIndex = emptyState.ZIndex + 1
	icon.Parent = emptyState

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = DexUI.Theme.FontRegular
	label.Text = "There's nothing here yet"
	label.TextColor3 = DexUI.Theme.TextDim
	Core.Role(label, "TextDim")
	label.TextSize = 13
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.Size = UDim2.fromOffset(0, 16)
	label.LayoutOrder = 2
	label.ZIndex = emptyState.ZIndex + 1
	label.Parent = emptyState

	function Fn.update()
		local hasContent = false
		for _, child in scroll:GetChildren() do
			local cn = child.ClassName
			if cn ~= "UIListLayout" and cn ~= "UIPadding" then
				hasContent = true
				break
			end
		end
		emptyState.Visible = not hasContent
	end

	janitor:Add(scroll.ChildAdded:Connect(Core.SafeSignalFn(Fn.update)))
	janitor:Add(scroll.ChildRemoved:Connect(Core.SafeSignalFn(Fn.update)))
	Fn.update()

	return emptyState
end

local Window = {}
Window.__index = Window

local Tab = {}
Tab.__index = Tab

function Core.FitWindowSize(reqW, reqH)
	local vp = Core.ViewportSize()
	local s = Core.GetUIScale()
	local availW, availH = vp.X / s, vp.Y / s
	local w, h = reqW, reqH

	if IsMobileDevice then
		w = math.floor(availW * (availW < availH and 0.94 or 0.7))
		h = math.floor(availH * (availW < availH and 0.72 or 0.94))
	end

	w = math.floor(math.clamp(w, math.min(320, availW - 16), math.max(280, availW - 16)))
	h = math.floor(math.clamp(h, math.min(240, availH - 16), math.max(220, availH - 16)))
	return w, h
end

function DexUI:CreateWindow(opts)
	local Fn = {}
	opts = opts or {}
	if opts.SubTitle ~= nil and opts.Subtitle == nil then
		opts.Subtitle = opts.SubTitle
	end
	if opts.Acrylic ~= nil and opts.UseBlur == nil then
		opts.UseBlur = opts.Acrylic
	end
	if opts.Resize ~= nil and opts.Resizable == nil then
		opts.Resizable = opts.Resize
	end
	if opts.MinimizeKey ~= nil and opts.ToggleKeybind == nil then
		opts.ToggleKeybind = opts.MinimizeKey
	end
	if type(opts.ToggleKeybind) == "string" then
		opts.ToggleKeybind = Enum.KeyCode[opts.ToggleKeybind]
	end
	if opts.Theme ~= nil then
		DexUI:SetTheme(opts.Theme, true)
	end
	local size = opts.Size or UDim2.fromOffset(605, 405)
	local requestedW, requestedH = size.X.Offset, size.Y.Offset

	do
		local w, h = Core.FitWindowSize(requestedW, requestedH)
		size = UDim2.fromOffset(w, h)
	end
	local margin = DexUI.Theme.Margin

	local root = DexUI._Root
	local jan = Janitor.new()

	local main = Instance.new("Frame")
	main.Name = "Window"
	main.AnchorPoint = Vector2.new(0.5, 0.5)
	main.Position = UDim2.fromScale(0.5, IsMobileDevice and 0.5 or 0.55)
	main.Size = size
	main.BackgroundColor3 = DexUI.Theme.Background
	main.BackgroundTransparency = 1
	main.BorderSizePixel = 0
	main.ClipsDescendants = true
	main.Active = true
	main.ZIndex = Z.Window
	main.Parent = root
	Core.RegisterWheelSurface(main)
	local mainCorner = Core.Corner(main, DexUI.Theme.CornerRadius)
	Core.GlassLayer(main, DexUI.Theme.CornerRadius, 0.99)

	local topbar = Instance.new("Frame")
	topbar.Name = "TopBar"
	topbar.BackgroundTransparency = 1
	topbar.Size = UDim2.new(1, 0, 0, 52)
	topbar.ZIndex = Z.Content
	topbar.Parent = main

	local accentLine = Instance.new("Frame")
	accentLine.Name = "AccentLine"
	accentLine.BackgroundColor3 = Color3.new(1, 1, 1)
	accentLine.BackgroundTransparency = 0.15
	accentLine.BorderSizePixel = 0
	accentLine.AnchorPoint = Vector2.new(0, 1)
	accentLine.Position = UDim2.new(0, 0, 1, 0)
	accentLine.Size = UDim2.new(1, 0, 0, 1)
	accentLine.ZIndex = Z.Content
	accentLine.Parent = topbar

	local accentLineGradient = Instance.new("UIGradient")
	accentLineGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.14, 0.15),
		NumberSequenceKeypoint.new(0.55, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	accentLineGradient.Parent = accentLine
	if DexUI._Vfx and DexUI._Vfx.IsClean() then
		accentLineGradient.Enabled = false
		accentLine.BackgroundTransparency = 0
		DexUI._Vfx.KeepTone(accentLine, "BackgroundColor3", "Line")
	end
	if DexUI._Vfx and DexUI._Vfx.RegisterDualGrad then
		DexUI._Vfx.RegisterDualGrad(accentLineGradient, 0)
	end

	local controlsHolder = Instance.new("Frame")
	controlsHolder.Name = "WindowControls"
	controlsHolder.AnchorPoint = Vector2.new(1, 0.5)
	controlsHolder.Position = UDim2.new(1, -margin, 0.5, 0)
	controlsHolder.Size = UDim2.fromOffset(120, 26)
	controlsHolder.BackgroundTransparency = 1
	controlsHolder.ZIndex = Z.Content + 1
	controlsHolder.Parent = topbar

	local controlsLayout = Instance.new("UIListLayout")
	controlsLayout.FillDirection = Enum.FillDirection.Horizontal
	controlsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	controlsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	controlsLayout.Padding = UDim.new(0, 4)
	controlsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	controlsLayout.Parent = controlsHolder

	function Fn.addControl(icon, name, order, hoverColor)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.BackgroundColor3 = DexUI.Theme.Surface
		btn.BackgroundTransparency = 0.55
		btn.BorderSizePixel = 0
		btn.Size = UDim2.fromOffset(26, 26)
		btn.LayoutOrder = order
		btn.ZIndex = Z.Content + 1
		btn.Parent = controlsHolder
		Core.Role(btn, "Surface")
		Core.Corner(btn, 8)
		local btnStroke = Core.Stroke(btn, DexUI.Theme.Accent, 1, 0.86)

		local ic = Instance.new("ImageLabel")
		ic.BackgroundTransparency = 1
		ic.Image = Core.ResolveIcon(icon)
		ic.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(ic, "TextDim")
		ic.Size = UDim2.fromOffset(14, 14)
		ic.AnchorPoint = Vector2.new(0.5, 0.5)
		ic.Position = UDim2.fromScale(0.5, 0.5)
		ic.ZIndex = Z.Content + 2
		ic.Parent = btn

		jan:Add(btn.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(btn, { BackgroundTransparency = 0.2 }, 0.12)
			Core.Tween(btnStroke, { Color = hoverColor or DexUI.Theme.Accent, Transparency = 0.42 }, 0.12)
			Core.Tween(ic, { ImageColor3 = hoverColor or DexUI.Theme.Text }, 0.12)
		end)))
		jan:Add(btn.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(btn, { BackgroundTransparency = 0.55 }, 0.12)
			Core.Tween(btnStroke, { Color = DexUI.Theme.Accent, Transparency = 0.86 }, 0.12)
			Core.Tween(ic, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
		end)))
		jan:Add(btn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			if DexUI._Vfx and DexUI._Vfx.PopScale then
				DexUI._Vfx.PopScale(btn, 0.9)
			end
		end)))
		return btn
	end

	local searchBtn = Fn.addControl("search", "SearchButton", 1)
	local minBtn = Fn.addControl("minus", "MinimizeButton", 2)
	local fullBtn = Fn.addControl("maximize", "FullscreenButton", 3)
	local closeBtn = Fn.addControl("x", "CloseButton", 4, DexUI.Theme.Danger)

	local titleStartX = margin + 4
	local showGameChip = opts.ShowGameLogo ~= false
	local titleTextPad = showGameChip and 300 or 140
	local titleLabel, subLabel, windowDot, gamePill

	if showGameChip then
		local SubFn = {}
		gamePill = Instance.new("Frame")
		gamePill.Name = "GameLogoBadge"
		gamePill.AnchorPoint = Vector2.new(1, 0.5)
		gamePill.Position = UDim2.new(1, -(margin + 124), 0.5, 0)
		gamePill.Size = UDim2.fromOffset(0, 28)
		gamePill.AutomaticSize = Enum.AutomaticSize.X
		gamePill.BackgroundColor3 = DexUI.Theme.Surface
		gamePill.BackgroundTransparency = 0.28
		gamePill.BorderSizePixel = 0
		gamePill.ZIndex = Z.Content + 1
		gamePill.Parent = topbar
		Core.Role(gamePill, "Surface")
		Core.Corner(gamePill, 9)
		local calmPill = DexUI.Config.CardStyle == "Clean"
		local gpStroke =
			Core.Stroke(gamePill, calmPill and DexUI.Tone("Line2") or DexUI.Theme.Accent, 1, calmPill and 0 or 0.65)
		if calmPill then
			DexUI._Vfx.KeepTone(gpStroke, "Color", "Line2")
		else
			Core.Role(gpStroke, "Accent")
		end

		local gpPad = Instance.new("UIPadding")
		gpPad.PaddingLeft = UDim.new(0, 5)
		gpPad.PaddingRight = UDim.new(0, 9)
		gpPad.Parent = gamePill

		local gpLay = Instance.new("UIListLayout")
		gpLay.FillDirection = Enum.FillDirection.Horizontal
		gpLay.VerticalAlignment = Enum.VerticalAlignment.Center
		gpLay.Padding = UDim.new(0, 7)
		gpLay.SortOrder = Enum.SortOrder.LayoutOrder
		gpLay.Parent = gamePill

		local gpIconWrap = Instance.new("Frame")
		gpIconWrap.Name = "IconWrap"
		gpIconWrap.LayoutOrder = 1
		gpIconWrap.Size = UDim2.fromOffset(20, 20)
		gpIconWrap.BackgroundColor3 = DexUI.Theme.Background
		gpIconWrap.BorderSizePixel = 0
		gpIconWrap.ClipsDescendants = true
		gpIconWrap.ZIndex = Z.Content + 2
		gpIconWrap.Parent = gamePill
		Core.Corner(gpIconWrap, 6)

		local gpIcon = Instance.new("ImageLabel")
		gpIcon.Name = "GameIcon"
		gpIcon.Size = UDim2.fromScale(1, 1)
		gpIcon.BackgroundTransparency = 1
		gpIcon.ScaleType = Enum.ScaleType.Crop
		gpIcon:SetAttribute("DexUINoTheme", true)
		gpIcon.ZIndex = Z.Content + 3
		gpIcon.Parent = gpIconWrap
		Core.Corner(gpIcon, 6)
		DexUI:LoadImageAsset(gpIcon, opts.GameLogo or "game", "Lucide:gamepad-2")

		local gpName = Instance.new("TextLabel")
		gpName.Name = "GameName"
		gpName.LayoutOrder = 2
		gpName.BackgroundTransparency = 1
		gpName.FontFace = DexUI.Theme.Font
		gpName.Text = tostring(opts.GameName or "Loading...")
		gpName.TextColor3 = DexUI.Theme.Text
		gpName.TextSize = 11.5
		gpName:SetAttribute("DexUIFixedFont", true)
		gpName.AutomaticSize = Enum.AutomaticSize.X
		gpName.Size = UDim2.fromOffset(0, 20)
		gpName.TextTruncate = Enum.TextTruncate.AtEnd
		gpName.ZIndex = Z.Content + 2
		gpName.Parent = gamePill
		Core.Role(gpName, "Text")
		local sizeCap = Instance.new("UISizeConstraint")
		sizeCap.MaxSize = Vector2.new(132, 20)
		sizeCap.Parent = gpName

		Core.SafeSpawn(function()
			local ok, info = pcall(function()
				return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
			end)
			if ok and type(info) == "table" then
				if not opts.GameName and info.Name and gpName.Parent then
					gpName.Text = info.Name
				end
				if not opts.GameLogo and info.IconImageAssetId and info.IconImageAssetId > 0 and gpIcon.Parent and not gpIcon.IsLoaded then
					gpIcon.Image = "rbxassetid://" .. tostring(info.IconImageAssetId)
				end
			end
		end)

		function SubFn.syncChipFit()
			if not gamePill.Parent then
				return
			end
			local chipShown = (DexUI.Config.ShowGameBadge ~= false) and ((topbar.AbsoluteSize.X / Core.GetUIScale()) >= 510)
			gamePill.Visible = chipShown
			local padRight = chipShown and 300 or 140
			if titleLabel and titleLabel.Parent then
				titleLabel.Size = UDim2.new(1, -titleStartX - padRight, 0, 20)
			end
			if subLabel and subLabel.Parent then
				subLabel.Size = UDim2.new(1, -(titleStartX + 11) - padRight, 0, 14)
			end
		end
		jan:Add(topbar:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(SubFn.syncChipFit)))
		Core.SafeDefer(SubFn.syncChipFit)
	end

	titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = opts.Title or "Window"
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 16
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Position = UDim2.fromOffset(titleStartX, opts.Subtitle and 8 or 0)
	titleLabel.Size = UDim2.new(1, -titleStartX - titleTextPad, 0, 20)
	titleLabel.ZIndex = Z.Content
	titleLabel.Parent = topbar

	local titleGrad = DexUI._Vfx and DexUI._Vfx.AnimTextGrad and DexUI._Vfx.AnimTextGrad(titleLabel, 3.8, 0) or nil

	if opts.Subtitle then
		windowDot = Instance.new("Frame")
		windowDot.Name = "StatusDot"
		windowDot.BackgroundColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
		windowDot.BorderSizePixel = 0
		windowDot.Position = UDim2.fromOffset(titleStartX, 32)
		windowDot.Size = UDim2.fromOffset(6, 6)
		windowDot.ZIndex = Z.Content + 1
		windowDot.Parent = topbar
		Core.Corner(windowDot, 3)
		Core.Role(windowDot, "Glow")

		subLabel = Instance.new("TextLabel")
		subLabel.Name = "Subtitle"
		subLabel.BackgroundTransparency = 1
		subLabel.FontFace = DexUI.Theme.Font
		subLabel.Text = opts.Subtitle
		subLabel.TextColor3 = DexUI.Theme.Accent
		Core.Role(subLabel, "Accent")
		subLabel.TextSize = 12
		subLabel.TextXAlignment = Enum.TextXAlignment.Left
		subLabel.TextYAlignment = Enum.TextYAlignment.Center
		subLabel.TextTruncate = Enum.TextTruncate.AtEnd
		subLabel.Position = UDim2.fromOffset(titleStartX + 11, 28)
		subLabel.Size = UDim2.new(1, -(titleStartX + 11) - titleTextPad, 0, 14)
		subLabel.ZIndex = Z.Content
		subLabel.Parent = topbar
	end

	local tabWidth = math.clamp(tonumber(opts.TabWidth) or 152, 100, 260)

	local tabBar = Instance.new("ScrollingFrame")
	tabBar.Name = "TabBar"
	tabBar.BackgroundTransparency = 1
	tabBar.BorderSizePixel = 0
	tabBar.Position = UDim2.fromOffset(margin, 58)
	tabBar.Size = UDim2.new(0, tabWidth, 1, -(58 + margin))
	tabBar.ScrollBarThickness = 0
	tabBar.ScrollingDirection = Enum.ScrollingDirection.Y
	tabBar.AutomaticCanvasSize = Enum.AutomaticSize.Y
	tabBar.CanvasSize = UDim2.new(0, 0, 0, 0)
	tabBar.ZIndex = Z.Content
	tabBar.Parent = main

	local tabBarLayout = Instance.new("UIListLayout")
	tabBarLayout.Padding = UDim.new(0, 5)
	tabBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabBarLayout.Parent = tabBar

	Core.AddScrollbar(tabBar)

	tabBar.ScrollingEnabled = true
	tabBar.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
	Core.AddContentScrollThumb(tabBar, tabBarLayout, main, jan)

	local tabIndicatorLayer = Instance.new("Frame")
	tabIndicatorLayer.Name = "TabIndicatorLayer"
	tabIndicatorLayer.BackgroundTransparency = 1
	tabIndicatorLayer.ClipsDescendants = true
	tabIndicatorLayer.ZIndex = Z.Window
	tabIndicatorLayer.Position = UDim2.fromOffset(margin - 3, 55)
	tabIndicatorLayer.Size = UDim2.new(0, tabWidth + 6, 1, -(52 + margin))
	tabIndicatorLayer.Parent = main

	local tabIndicator = Instance.new("Frame")
	tabIndicator.Name = "Indicator"
	tabIndicator.BackgroundColor3 = Color3.new(1, 1, 1)
	tabIndicator.BackgroundTransparency = 1
	tabIndicator.BorderSizePixel = 0
	tabIndicator.ZIndex = Z.Window + 1
	tabIndicator.Size = UDim2.new(1, -6, 0, 34)
	tabIndicator.Position = UDim2.fromOffset(3, 3)
	tabIndicator.Parent = tabIndicatorLayer
	Core.Corner(tabIndicator, 10)
	local tabIndStroke = Core.Stroke(tabIndicator, DexUI.Theme.Accent, 1, 1)
	Core.Role(tabIndStroke, "Accent")

	local indicatorGradient = Instance.new("UIGradient")
	indicatorGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.65, 0.45),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	indicatorGradient.Parent = tabIndicator
	if DexUI._Vfx and DexUI._Vfx.RegisterDualGrad then
		DexUI._Vfx.RegisterDualGrad(indicatorGradient, 0)
	end

	local indicatorBar = Instance.new("Frame")
	indicatorBar.Name = "AccentBar"
	indicatorBar.BackgroundColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
	indicatorBar.BackgroundTransparency = 0
	indicatorBar.BorderSizePixel = 0
	indicatorBar.AnchorPoint = Vector2.new(0, 0.5)
	indicatorBar.Position = UDim2.new(0, 4, 0.5, 0)
	indicatorBar.Size = UDim2.new(0, 3, 0, 16)
	indicatorBar.ZIndex = tabIndicator.ZIndex + 1
	indicatorBar.Parent = tabIndicator
	indicatorBar:SetAttribute("DexUIAccent", true)
	Core.Role(indicatorBar, "Glow")
	Core.Corner(indicatorBar, 2)

	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.BackgroundColor3 = DexUI.Theme.Accent
	divider.BackgroundTransparency = 0.78
	divider.BorderSizePixel = 0
	divider.Position = UDim2.new(0, margin + tabWidth + 14, 0, 58)
	divider.Size = UDim2.new(0, 1, 1, -(58 + margin))
	divider.ZIndex = Z.Content
	divider.Parent = main
	local cleanDivider = DexUI._Vfx and DexUI._Vfx.IsClean()
	if cleanDivider then
		divider.BackgroundTransparency = 0
		DexUI._Vfx.KeepTone(divider, "BackgroundColor3", "Line")
	else
		Core.Role(divider, "Accent")
	end
	local divGrad = Instance.new("UIGradient")
	divGrad.Enabled = not cleanDivider
	divGrad.Rotation = 90
	divGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(0.18, 0.15),
		NumberSequenceKeypoint.new(0.82, 0.15),
		NumberSequenceKeypoint.new(1, 0.9),
	})
	divGrad.Parent = divider

	local contentX = margin + tabWidth + 30
	local watermark = Instance.new("TextLabel")
	watermark.Name = "TabWatermark"
	watermark.BackgroundTransparency = 1
	watermark.AnchorPoint = Vector2.new(1, 1)
	watermark.Position = UDim2.new(1, -(margin + 4), 1, -(margin - 4))
	watermark.Size = UDim2.new(1, -contentX - margin, 0, 88)
	watermark.FontFace = DexUI.Theme.Font
	watermark.Text = ""
	watermark.TextSize = 68
	watermark.TextTransparency = 0.96
	watermark.TextColor3 = DexUI.Theme.Accent
	watermark.TextXAlignment = Enum.TextXAlignment.Right
	watermark.TextYAlignment = Enum.TextYAlignment.Bottom
	watermark.TextTruncate = Enum.TextTruncate.AtEnd
	watermark.ClipsDescendants = false
	watermark.Visible = DexUI.Config.WatermarkEnabled ~= false
	watermark.ZIndex = Z.Window + 1
	watermark.Parent = main
	Core.Role(watermark, "Accent")
	local wmStroke = Instance.new("UIStroke")
	wmStroke.Color = DexUI.Theme.Accent
	wmStroke.Thickness = 1.4
	wmStroke.Transparency = 0.91
	wmStroke.Parent = watermark
	Core.Role(wmStroke, "Accent")

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Position = UDim2.new(0, contentX, 0, 58)
	content.Size = UDim2.new(1, -contentX - margin, 1, -(58 + margin))
	content.ZIndex = Z.Content
	content.Parent = main

	local edge = Instance.new("Frame")
	edge.Name = "WindowEdge"
	edge.BackgroundTransparency = 1
	edge.AnchorPoint = main.AnchorPoint
	edge.Position = main.Position
	edge.Size = main.Size
	edge.Visible = false
	edge.ZIndex = Z.Content + 4
	edge.Parent = root
	jan:Add(edge)
	function Fn.syncEdge()
		edge.Position = main.Position
		edge.Size = main.Size
	end
	jan:Add(main:GetPropertyChangedSignal("Position"):Connect(Core.SafeSignalFn(Fn.syncEdge)))
	jan:Add(main:GetPropertyChangedSignal("Size"):Connect(Core.SafeSignalFn(Fn.syncEdge)))
	jan:Add(main:GetPropertyChangedSignal("Visible"):Connect(Core.SafeSignalFn(function()
		edge.Visible = main.Visible
	end)))

	local gripAlpha = IsMobileDevice and 0.2 or 0.35
	local resizeHandle = Instance.new("ImageButton")
	resizeHandle.Name = "ResizeHandle"
	resizeHandle.BackgroundTransparency = 1
	resizeHandle.AutoButtonColor = false
	resizeHandle.Image = ""
	resizeHandle.AnchorPoint = Vector2.new(0, 0)
	resizeHandle.Position = UDim2.new(1, IsMobileDevice and -26 or -20, 1, IsMobileDevice and -26 or -20)
	resizeHandle.Size = IsMobileDevice and UDim2.fromOffset(52, 52) or UDim2.fromOffset(40, 40)
	resizeHandle.ZIndex = Z.Content + 4
	resizeHandle.Parent = edge

	local arcClip = Instance.new("Frame")
	arcClip.Name = "ArcClip"
	arcClip.BackgroundTransparency = 1
	arcClip.ClipsDescendants = true
	arcClip.Position = UDim2.fromOffset(IsMobileDevice and 10 or 4, IsMobileDevice and 10 or 4)
	arcClip.Size = UDim2.fromOffset(22, 22)
	arcClip.ZIndex = Z.Content + 4
	arcClip.Parent = resizeHandle

	local arc = Instance.new("Frame")
	arc.Name = "Arc"
	arc.BackgroundTransparency = 1
	arc.Position = UDim2.fromOffset(-18, -18)
	arc.Size = UDim2.fromOffset(36, 36)
	arc.ZIndex = Z.Content + 4
	arc.Parent = arcClip
	Core.Corner(arc, 18)
	local arcStroke = Core.Stroke(arc, DexUI.Theme.TextDim, 2.5, 1)
	Core.Role(arcStroke, "TextDim")

	local gripHit = Instance.new("Frame")
	gripHit.Name = "GripHandle"
	gripHit.BackgroundTransparency = 1
	gripHit.Active = true
	gripHit.AnchorPoint = Vector2.new(0.5, 0)
	gripHit.Position = UDim2.new(0.5, 0, 1, 0)
	gripHit.Size = IsMobileDevice and UDim2.fromOffset(160, 30) or UDim2.fromOffset(130, 22)
	gripHit.ZIndex = Z.Content + 4
	gripHit.Parent = edge

	local gripPill = Instance.new("Frame")
	gripPill.Name = "Pill"
	gripPill.BackgroundColor3 = DexUI.Theme.TextDim
	gripPill.BackgroundTransparency = 1
	gripPill.BorderSizePixel = 0
	gripPill.AnchorPoint = Vector2.new(0.5, 0)
	gripPill.Position = UDim2.new(0.5, 0, 0, IsMobileDevice and 6 or 4)
	gripPill.Size = UDim2.fromOffset(IsMobileDevice and 120 or 100, IsMobileDevice and 5 or 4)
	gripPill.ZIndex = Z.Content + 4
	gripPill.Parent = gripHit
	Core.Corner(gripPill, 3)
	Core.Role(gripPill, "TextDim")

	local gripShown = false
	local gripToken = 0
	local gripHeld = 0
	function Fn.paintGrip(alpha)
		Core.Tween(arcStroke, { Transparency = alpha }, 0.18)
		Core.Tween(gripPill, { BackgroundTransparency = alpha }, 0.18)
	end
	function Fn.showGrip(strong)
		gripToken += 1
		gripShown = true
		Fn.paintGrip(strong and 0 or gripAlpha)
	end
	function Fn.hideGripLater(delay)
		gripToken += 1
		local token = gripToken
		Core.SafeDelay(delay or 1.2, function()
			if token == gripToken and gripHeld <= 0 then
				gripShown = false
				Fn.paintGrip(1)
			end
		end)
	end

	for _, handle in { resizeHandle, gripHit } do
		jan:Add(handle.MouseEnter:Connect(Core.SafeSignalFn(function()
			Fn.showGrip(true)
		end)))
		jan:Add(handle.MouseLeave:Connect(Core.SafeSignalFn(function()
			Fn.showGrip(false)
			Fn.hideGripLater(1)
		end)))
		jan:Add(handle.InputBegan:Connect(Core.SafeSignalFn(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				gripHeld += 1
				Fn.showGrip(true)
				local ended
				ended = input.Changed:Connect(Core.SafeSignalFn(function()
					if input.UserInputState == Enum.UserInputState.End then
						ended:Disconnect()
						gripHeld = math.max(gripHeld - 1, 0)
						Fn.hideGripLater(IsMobileDevice and 2 or 1)
					end
				end))
			end
		end)))
	end
	jan:Add(main.MouseEnter:Connect(Core.SafeSignalFn(function()
		if not IsMobileDevice then
			Fn.showGrip(false)
		end
	end)))
	jan:Add(main.MouseLeave:Connect(Core.SafeSignalFn(function()
		Fn.hideGripLater(0.8)
	end)))
	jan:Add(main.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			Fn.showGrip(false)
			Fn.hideGripLater(2.5)
		end
	end)))
	edge.Visible = true
	local restAlpha = DexUI._Vfx and DexUI._Vfx.WindowRestAlpha() or 0.08
	Core.Tween(main, { BackgroundTransparency = restAlpha }, 0.55, Enum.EasingStyle.Exponential)

	local self = setmetatable({
		_gui = main,
		_mainCorner = mainCorner,
		_gamePill = gamePill,
		_searchBtn = searchBtn,
		_indicatorBar = indicatorBar,
		_indicatorGradient = indicatorGradient,
		_content = content,
		_tabBar = tabBar,
		_tabWidth = tabWidth,
		_tabIndicatorLayer = tabIndicatorLayer,
		_tabIndicator = tabIndicator,
		_tabIndStroke = tabIndStroke,
		_divider = divider,
		_resizeHandle = resizeHandle,
		_gripHandle = gripHit,
		_titleLabel = titleLabel,
		_subLabel = subLabel,
		_ghostText = opts.GhostText or DexUI.Config.GhostText or opts.Title or "DEX UI",
		_tabs = {},
		_currentTab = nil,
		_normalSize = size,
		_requestedSize = Vector2.new(requestedW, requestedH),
		_userSized = false,
		_fullscreen = false,
		_janitor = jan,
		_state = "open",
		_busy = false,
		_destroyed = false,
		_onClose = opts.OnClose,
		_autoUnload = opts.AutoUnload,
		Closed = Core.MakeSignal(),
		_searchIndex = {},
		_useBlur = opts.UseBlur ~= false,
		_defaultTabName = opts.DefaultTab,
		_tabChangeListeners = {},
		_watermark = watermark,
		_watermarkStroke = wmStroke,
	}, Window)

	if DexUI._Vfx and DexUI._Vfx.AttachWindowStage then
		local stageInfo = DexUI._Vfx.AttachWindowStage(self, main, opts)
		stageInfo.TitleGrad = titleGrad
		stageInfo.WindowDot = windowDot
		self._stageInfo = stageInfo
		DexUI._Vfx.PaintStage(stageInfo, true)
	end

	function self:_RefreshTabIndicatorStyle()
		local st = tostring(DexUI.Config.TabIndicatorStyle or "Dual Pill")
		if not self._tabIndicator or not self._tabIndicator.Parent then
			return
		end
		local hiddenCur = self._currentTab and self._currentTab.Hidden
		if hiddenCur then
			return
		end
		local fade = self._tabIndicator:FindFirstChildOfClass("UIGradient")
		if fade then
			fade.Transparency = st == "Clean" and NumberSequence.new(0)
				or NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.05),
					NumberSequenceKeypoint.new(0.65, 0.45),
					NumberSequenceKeypoint.new(1, 0.85),
				})
		end
		if st == "Clean" then
			self._tabIndicator.BackgroundTransparency = 0.92
			if self._tabIndStroke then
				self._tabIndStroke.Transparency = 1
			end
			if self._indicatorBar then
				self._indicatorBar.Visible = false
			end
		elseif st == "Glow Bar Only" then
			self._tabIndicator.BackgroundTransparency = 1
			if self._tabIndStroke then self._tabIndStroke.Transparency = 1 end
			if self._indicatorBar then
				self._indicatorBar.Visible = true
				self._indicatorBar.Position = UDim2.new(0, 2, 0.5, 0)
				self._indicatorBar.Size = UDim2.new(0, 3, 0, 20)
			end
		elseif st == "Full Gradient" then
			self._tabIndicator.BackgroundTransparency = 0.62
			if self._tabIndStroke then
				self._tabIndStroke.Transparency = 0.35
				self._tabIndStroke.Thickness = 1
			end
			if self._indicatorBar then
				self._indicatorBar.Visible = true
				self._indicatorBar.Position = UDim2.new(0, 4, 0.5, 0)
				self._indicatorBar.Size = UDim2.new(0, 3, 0, 16)
			end
		elseif st == "Soft Ghost" then
			self._tabIndicator.BackgroundTransparency = 0.90
			if self._tabIndStroke then
				self._tabIndStroke.Transparency = 0.78
				self._tabIndStroke.Thickness = 1
			end
			if self._indicatorBar then
				self._indicatorBar.Visible = true
				self._indicatorBar.Position = UDim2.new(0, 4, 0.5, 0)
				self._indicatorBar.Size = UDim2.new(0, 4, 0, 8)
			end
		elseif st == "Neon Frame" then
			self._tabIndicator.BackgroundTransparency = 0.92
			if self._tabIndStroke then
				self._tabIndStroke.Transparency = 0.14
				self._tabIndStroke.Thickness = 1.5
			end
			if self._indicatorBar then
				self._indicatorBar.Visible = false
			end
		else
			self._tabIndicator.BackgroundTransparency = 0.78
			if self._tabIndStroke then
				self._tabIndStroke.Transparency = 0.48
				self._tabIndStroke.Thickness = 1
			end
			if self._indicatorBar then
				self._indicatorBar.Visible = true
				self._indicatorBar.Position = UDim2.new(0, 4, 0.5, 0)
				self._indicatorBar.Size = UDim2.new(0, 3, 0, 16)
			end
		end
	end

	table.insert(DexUI._Windows, self)

	if opts.Draggable ~= false then
		self._drag = Core.SetupSmoothDrag(main, topbar, jan, { gripHit })
	end

	if opts.Resizable ~= false then
		Core.SetupResize(main, resizeHandle, jan, {

			MinSize = Vector2.new(
				math.min((opts.MinSize or Vector2.new(420, 300)).X, size.X.Offset),
				math.min((opts.MinSize or Vector2.new(420, 300)).Y, size.Y.Offset)
			),
			OnResize = function(newSize, finished)
				if self._fullscreen then
					return
				end
				if finished then
					self._normalSize = newSize
					self._sizeBeforeMinimize = newSize
					self._userSized = true
				end
			end,
		})
	else
		resizeHandle.Visible = false
	end

	if self._useBlur then
		self._acrylic = Core.CreateWindowAcrylic(main)
		jan:Add(self._acrylic)
	end

	jan:Add(closeBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		DexUI:Confirm({
			Title = "Close Window",
			Text = "This unloads the interface completely: every panel, button and background task is removed "
				.. "and you will have to run the script again. To just hide it, use the minimize button.",
			ConfirmText = "Close & Unload",
			CancelText = "Cancel",
			Danger = true,
			Window = self,
			Callback = function(confirmed)
				if confirmed then
					self:Destroy()
				end
			end,
		})
	end)))

	jan:Add(minBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if self._state == "collapsed" then
			self:Expand()
		else
			self:Collapse()
		end
	end)))
	jan:Add(fullBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		self:ToggleFullscreen()
	end)))
	jan:Add(searchBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		self:_OpenSearch()
	end)))

	jan:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input, gameProcessed)
		if gameProcessed or KeybindCapturing then
			return
		end
		if self._state ~= "open" then
			return
		end
		local ctrlDown = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftMeta)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightMeta)
		if ctrlDown and input.KeyCode == Enum.KeyCode.K then
			self:_OpenSearch()
		end
	end)))

	local toggleKey = opts.ToggleKeybind
	if toggleKey == nil then
		toggleKey = Enum.KeyCode.RightShift
	end
	self._toggleKey = toggleKey

	jan:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if KeybindCapturing or not self._toggleKey then
			return
		end
		if UserInputService:GetFocusedTextBox() then
			return
		end
		if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == self._toggleKey then
			self:ToggleVisibility()
		end
	end)))

	if toggleKey and not IsMobileDevice then
		DexUI:Notify({
			Title = "Interface",
			Content = "Press " .. toggleKey.Name .. " to toggle the interface.",
			Key = "minimize_hint",
			Type = "info",
			Duration = 6,
		})
	end

	return self
end

function Window:SetTitle(title, subtitle)
	if self._titleLabel then
		self._titleLabel.Text = title or self._titleLabel.Text
	end
	if subtitle and self._subLabel then
		self._subLabel.Text = subtitle
	end
end

function Window:IsOpen()
	return self._state == "open"
end

function Window:Destroy()
	Core.RestoreIdentity()
	if self._destroyed then
		return
	end
	self._destroyed = true

	local idx = table.find(DexUI._Windows, self)
	if idx then
		table.remove(DexUI._Windows, idx)
	end

	Core.CloseAnyOpenPopup()

	local gui = self._gui

	Core.Tween(gui, {
		Size = UDim2.new(gui.Size.X.Scale, gui.Size.X.Offset, 0, 0),
	}, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	Core.Tween(gui, { BackgroundTransparency = 1 }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.In)

	Core.SafeDelay(0.34, function()
		self._janitor:Destroy()
		if gui then
			gui:Destroy()
		end

		if self.Closed then
			self.Closed.Fire(self)
		end
		if type(self._onClose) == "function" then
			Core.SafeSpawn(self._onClose, self)
		end

		if #DexUI._Windows == 0 and self._autoUnload ~= false then
			Core.SafeDefer(function()
				if #DexUI._Windows == 0 then
					DexUI:Unload()
				end
			end)
		end
	end)
end

local COLLAPSED_HEIGHT = 52

function Window:Toggle()
	if self._destroyed or self._busy then
		return
	end
	if self._state == "open" then
		self:Collapse()
	elseif self._state == "collapsed" then
		self:Close()
	else
		self:Open()
	end
end

function Window:SetToggleKey(key)
	if type(key) == "string" then
		key = Enum.KeyCode[key]
	end
	if typeof(key) == "EnumItem" and key.EnumType == Enum.KeyCode then
		self._toggleKey = key
	elseif key == nil or key == false then
		self._toggleKey = nil
	end
	return self._toggleKey
end

function Window:CreateTab(nameOrOpts)
	return self:AddTab(nameOrOpts)
end

function Window:Dialog(opts)
	opts = opts or {}
	local btns = type(opts.Buttons) == "table" and opts.Buttons or {}
	local first = btns[1]
	local second = btns[2]
	if #btns <= 2 and first then
		return DexUI:Confirm({
			Title = opts.Title or "Dialog",
			Text = opts.Content or opts.Text or "",
			ConfirmText = first.Title or first.Text or "Confirm",
			CancelText = second and (second.Title or second.Text) or "Cancel",
			Danger = first.Danger == true,
			Window = self,
			Callback = function(confirmed)
				if confirmed and type(first.Callback) == "function" then
					first.Callback()
				elseif not confirmed and second and type(second.Callback) == "function" then
					second.Callback()
				end
			end,
		})
	end
	return DexUI:Confirm({
		Title = opts.Title or "Dialog",
		Text = opts.Content or opts.Text or "",
		Window = self,
	})
end

function Window:GetToggleKey()
	return self._toggleKey
end

function Window:ToggleVisibility()
	Core.RestoreIdentity()
	if self._destroyed or self._busy then
		return
	end
	if self._state == "closed" then
		self:Open()
	else
		self:Close()
	end
end

function Window:GetWindowScale()
	Core.RestoreIdentity()
	local existing = self._gui:FindFirstChild("WindowFxScale")
	if existing then
		return existing
	end
	local fx = Instance.new("UIScale")
	fx.Name = "WindowFxScale"
	fx.Scale = 1
	fx.Parent = self._gui
	return fx
end

function Window:SetChromeVisible(visible)
	for _, key in { "_tabBar", "_tabIndicatorLayer", "_divider", "_dock", "_resizeHandle", "_gripHandle" } do
		local obj = self[key]
		if obj then
			obj.Visible = visible
		end
	end
end

function Window:Collapse()
	Core.RestoreIdentity()
	if self._destroyed or self._busy or self._state ~= "open" then
		return
	end
	self._busy = true
	self._state = "collapsed"

	Core.CloseAnyOpenPopup()

	local gui = self._gui
	self._sizeBeforeMinimize = self._fullscreen and UDim2.new(0.94, 0, 0.9, 0) or (self._normalSize or gui.Size)

	self:SetChromeVisible(false)
	if self._content then
		self._content.Visible = false
	end

	Core.Tween(gui, {
		Size = UDim2.new(gui.Size.X.Scale, gui.Size.X.Offset, 0, COLLAPSED_HEIGHT),
	}, MOTION.Slow, MOTION.Style, MOTION.Direction)

	if DexUI._Vfx and DexUI._Vfx.StopIfIdle then
		DexUI._Vfx.StopIfIdle()
	end

	Core.SafeDelay(MOTION.Slow + 0.02, function()
		self._busy = false
	end)
end

function Window:Expand()
	Core.RestoreIdentity()
	if self._destroyed or self._busy or self._state ~= "collapsed" then
		return
	end
	self._busy = true
	self._state = "open"

	local gui = self._gui
	Core.Tween(gui, {
		Size = self._sizeBeforeMinimize or self._normalSize,
	}, MOTION.Surface, MOTION.Style, MOTION.Direction)

	Core.SafeDelay(MOTION.Fast, function()
		if self._destroyed or self._state ~= "open" then
			return
		end
		self:SetChromeVisible(true)
		if self._content then
			self._content.Visible = true
		end
	end)

	Core.SafeDelay(MOTION.Surface + 0.02, function()
		self._busy = false
		if self._drag then
			self._drag.Sync()
		end
		if DexUI._Vfx and DexUI._Vfx.StartTicker then
			DexUI._Vfx.StartTicker()
		end
	end)
end

function Window:Close()
	Core.RestoreIdentity()
	if self._destroyed or self._busy or (self._state ~= "open" and self._state ~= "collapsed") then
		return
	end
	local wasCollapsed = self._state == "collapsed"
	self._busy = true
	self._state = "closed"

	Core.CloseAnyOpenPopup()

	local gui = self._gui
	if not wasCollapsed then
		self._sizeBeforeMinimize = self._fullscreen and UDim2.new(0.94, 0, 0.9, 0) or (self._normalSize or gui.Size)
	end

	local fx = self:GetWindowScale()
	Core.Tween(fx, { Scale = 0.92 }, MOTION.Slow, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	Core.Tween(gui, { BackgroundTransparency = 1 }, MOTION.Slow, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	if DexUI._Vfx and DexUI._Vfx.StopIfIdle then
		DexUI._Vfx.StopIfIdle()
	end
	Core.SafeDelay(MOTION.Slow + 0.02, function()
		if self._destroyed then
			return
		end
		if self._state == "closed" and gui and gui.Parent then
			gui.Visible = false
			gui.Size = self._sizeBeforeMinimize or gui.Size
		end
		self._busy = false
	end)
end

function Window:Open()
	Core.RestoreIdentity()
	if self._destroyed or self._busy or self._state ~= "closed" then
		return
	end
	self._busy = true
	self._state = "open"

	local gui = self._gui
	gui.Visible = true
	self:SetChromeVisible(true)
	if self._content then
		self._content.Visible = true
	end

	local targetSize = self._sizeBeforeMinimize or self._normalSize
	gui.Size = targetSize

	local fx = self:GetWindowScale()
	fx.Scale = 0.92
	local restAlpha = DexUI._Vfx and DexUI._Vfx.WindowRestAlpha() or 0.08
	Core.Tween(fx, { Scale = 1 }, MOTION.Surface, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	Core.Tween(gui, { BackgroundTransparency = restAlpha }, MOTION.Normal, MOTION.Style, MOTION.Direction)

	Core.SafeDelay(MOTION.Surface + 0.02, function()
		self._busy = false
		if self._drag then
			self._drag.Sync()
		end
		if DexUI._Vfx and DexUI._Vfx.StartTicker then
			DexUI._Vfx.StartTicker()
		end
	end)
end

function Window:ToggleFullscreen()
	if self._destroyed or self._state ~= "open" then
		return
	end
	local gui = self._gui
	self._fullscreen = not self._fullscreen

	Core.CloseAnyOpenPopup()
	Core.RefreshUIScale()

	if self._fullscreen then
		self._preFullscreenPosition = gui.Position
		Core.Tween(gui, {
			Size = UDim2.new(0.94, 0, 0.9, 0),
			Position = UDim2.fromScale(0.5, 0.5),
		}, 0.32, Enum.EasingStyle.Quint)
	else
		Core.Tween(gui, {
			Size = self._normalSize,
			Position = self._preFullscreenPosition or UDim2.fromScale(0.5, 0.55),
		}, 0.32, Enum.EasingStyle.Quint)
	end

	Core.SafeDelay(0.36, function()
		if self._drag then
			self._drag.Sync()
		end
	end)
end

function Window:Refit()
	if self._destroyed or not self._gui or not self._gui.Parent then
		return
	end
	local vp = Core.ViewportSize()
	local s = Core.GetUIScale()
	local availW, availH = vp.X / s, vp.Y / s
	local cur = self._normalSize
	local w, h
	if self._userSized then
		w = math.min(cur.X.Offset, availW - 16)
		h = math.min(cur.Y.Offset, availH - 16)
		w = math.max(w, math.min(320, availW - 16))
		h = math.max(h, math.min(240, availH - 16))
	else
		w, h = Core.FitWindowSize(self._requestedSize.X, self._requestedSize.Y)
	end
	local new = UDim2.fromOffset(math.floor(w), math.floor(h))
	if new == cur then
		return
	end
	self._normalSize = new
	if self._fullscreen then
		self._sizeBeforeMinimize = UDim2.new(0.94, 0, 0.9, 0)
		return
	end
	self._sizeBeforeMinimize = new
	if self._state == "open" then
		Core.Tween(self._gui, { Size = new }, MOTION.Surface, MOTION.Style, MOTION.Direction)
	elseif self._state == "collapsed" then
		self._gui.Size = UDim2.new(0, new.X.Offset, 0, COLLAPSED_HEIGHT)
	else
		self._gui.Size = new
	end
	Core.SafeDelay(MOTION.Surface + 0.05, function()
		if not self._destroyed and self._drag then
			self._drag.Sync()
		end
	end)
end

RefitAllWindows = function()
	for _, window in DexUI._Windows do
		pcall(window.Refit, window)
	end
end

function Window:AddTabLine()
	local holder = Instance.new("Frame")
	holder.Name = "TabLine"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(1, 0, 0, 9)
	holder.ZIndex = Z.Content
	holder.Parent = self._tabBar

	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0, 0.5)
	line.Position = UDim2.new(0, 6, 0.5, 0)
	line.Size = UDim2.new(1, -12, 0, 1)
	line.BackgroundColor3 = DexUI.Theme.Accent
	line.BackgroundTransparency = 0.72
	line.BorderSizePixel = 0
	line.ZIndex = Z.Content
	line.Parent = holder
	Core.Role(line, "Accent")

	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 0.9),
	})
	g.Parent = line

	return holder
end

function Window:SetGhostText()
end

function Window:SetSize(reqW, reqH)
	if self._destroyed or not self._gui then
		return
	end
	local w, h = Core.FitWindowSize(tonumber(reqW) or 640, tonumber(reqH) or 455)
	self._requestedSize = Vector2.new(tonumber(reqW) or 640, tonumber(reqH) or 455)
	self._userSized = false
	self._normalSize = UDim2.fromOffset(w, h)
	if not self._fullscreen then
		self._sizeBeforeMinimize = self._normalSize
		if self._state == "open" then
			Core.Tween(self._gui, { Size = self._normalSize }, MOTION.Surface, MOTION.Style, MOTION.Direction)
		elseif self._state == "collapsed" then
			Core.Tween(self._gui, { Size = UDim2.new(0, w, 0, COLLAPSED_HEIGHT) }, MOTION.Surface, MOTION.Style, MOTION.Direction)
		end
	end
end

	DexUI._FloatingButtons = DexUI._FloatingButtons or setmetatable({}, { __mode = "k" })
	function DexUI:GetFloatingVfxOptions()
		return {
			"Rotating Gradient Ring",
			"Glow Halo",
			"Breathing Pulse",
			"Click Ripple",
			"Hover Bounce",
			"Idle Float",
		}
	end

	function DexUI:GetFloatingShapes()
		return { "Circle", "Squircle", "Rounded Square", "Sharp Square", "Diamond", "Capsule", "Pill Wide", "Soft Badge" }
	end

	function DexUI:GetFloatingStyles()
		return { "Glass Gradient", "Dual Neon", "Solid Accent", "Minimal Outline", "Frosted Matte", "Neon Halo", "Dark Emblem" }
	end

	function DexUI:GetFloatingPositions()
		return { "Top Left", "Top Center", "Top Right", "Middle Left", "Middle Right", "Bottom Left", "Bottom Center", "Bottom Right" }
	end

	function DexUI:SetFloatingVfxList(selected)
		local map = {}
		if type(selected) == "table" then
			for _, name in selected do
				map[tostring(name)] = true
			end
		end
		DexUI.Config.FloatingVfxRingSpin = map["Rotating Gradient Ring"] == true
		DexUI.Config.FloatingVfxHalo = map["Glow Halo"] == true
		DexUI.Config.FloatingVfxPulse = map["Breathing Pulse"] == true
		DexUI.Config.FloatingVfxRipple = map["Click Ripple"] == true
		DexUI.Config.FloatingVfxBounce = map["Hover Bounce"] == true
		DexUI.Config.FloatingVfxFloat = map["Idle Float"] == true
		for btn in DexUI._FloatingButtons do
			if btn and btn._RefreshVfx then
				btn:_RefreshVfx()
			end
		end
		return selected
	end

	function DexUI:SetFloatingButtonSize(px)
		local sz = math.clamp(math.round(tonumber(px) or 46), 34, 78)
		DexUI.Config.FloatingButtonSize = sz
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetSize then
				btn:SetSize(sz)
			end
		end
		return sz
	end

	function DexUI:SetFloatingButtonShape(shape)
		DexUI.Config.FloatingShape = tostring(shape or "Circle")
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetShape then
				btn:SetShape(DexUI.Config.FloatingShape)
			end
		end
		return DexUI.Config.FloatingShape
	end

	function DexUI:SetFloatingButtonStyle(style)
		DexUI.Config.FloatingStyle = tostring(style or "Glass Gradient")
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetStyle then
				btn:SetStyle(DexUI.Config.FloatingStyle)
			end
		end
		return DexUI.Config.FloatingStyle
	end

	function DexUI:SetFloatingButtonOpacity(value)
		local n = tonumber(value) or 8
		if n > 1 then
			n = n / 100
		end
		DexUI.Config.FloatingOpacity = math.clamp(n, 0, 0.92)
		for btn in DexUI._FloatingButtons do
			if btn and btn._RefreshVfx then
				btn:_RefreshVfx()
			end
		end
		return DexUI.Config.FloatingOpacity
	end

	function DexUI:SetFloatingButtonStroke(px)
		DexUI.Config.FloatingStrokeThickness = math.clamp(tonumber(px) or 2.2, 0, 4.5)
		for btn in DexUI._FloatingButtons do
			if btn and btn._RefreshVfx then
				btn:_RefreshVfx()
			end
		end
		return DexUI.Config.FloatingStrokeThickness
	end

	function DexUI:SetFloatingButtonLocked(locked)
		DexUI.Config.FloatingLocked = locked == true
		return DexUI.Config.FloatingLocked
	end

	function DexUI:SetFloatingButtonPosition(preset)
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetPositionPreset then
				btn:SetPositionPreset(preset)
			end
		end
		return preset
	end

	function DexUI:SetFloatingButtonIcon(iconSpec)
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetIcon then
				btn:SetIcon(iconSpec)
			end
		end
		return iconSpec
	end

	function DexUI:SetFloatingButtonLabel(text)
		DexUI.Config.FloatingLabel = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
		for btn in DexUI._FloatingButtons do
			if btn and btn.SetLabel then
				btn:SetLabel(DexUI.Config.FloatingLabel)
			end
		end
		return DexUI.Config.FloatingLabel
	end

function Window:AddFloatingButton(opts)
	local Fn = {}
	opts = opts or {}
	local jan = self._janitor
	local btnSize = math.clamp(tonumber(opts.Size) or tonumber(DexUI.Config.FloatingButtonSize) or 40, 34, 78)
	local initialIcon = (opts.Icon ~= nil and opts.Icon ~= "") and opts.Icon or "Lucide:layers"
	local currentShape = tostring(opts.Shape or DexUI.Config.FloatingShape or "Circle")
	local currentStyle = tostring(opts.Style or DexUI.Config.FloatingStyle or "Glass Gradient")

	local holder = Instance.new("Frame")
	holder.Name = opts.Name or "DexUIFloatingLauncher"
	if opts.Locked ~= nil then
		DexUI.Config.FloatingLocked = opts.Locked == true
	end
	holder.AnchorPoint = opts.AnchorPoint or Vector2.new(0, 0.5)
	holder.Position = opts.Position or UDim2.new(0, 15, 0.22, 0)
	holder.Size = UDim2.fromOffset(btnSize, btnSize)
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.ZIndex = Z.Popup + 10
	holder.Parent = DexUI._Root
	jan:Add(holder)

	local bobFrame = Instance.new("Frame")
	bobFrame.Name = "BobFrame"
	bobFrame.BackgroundTransparency = 1
	bobFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	bobFrame.Position = UDim2.fromScale(0.5, 0.5)
	bobFrame.Size = UDim2.fromScale(1, 1)
	bobFrame.ZIndex = holder.ZIndex
	bobFrame.Parent = holder

	local glowBg = Instance.new("ImageLabel")
	glowBg.Name = "Halo"
	glowBg.BackgroundTransparency = 1
	glowBg.AnchorPoint = Vector2.new(0.5, 0.5)
	glowBg.Position = UDim2.fromScale(0.5, 0.5)
	glowBg.Size = UDim2.fromOffset(btnSize + 24, btnSize + 24)
	glowBg.Image = "rbxassetid://127994770257821"
	glowBg.ImageColor3 = DexUI.Theme.Accent
	glowBg.ImageTransparency = 0.48
	glowBg.ZIndex = holder.ZIndex - 1
	glowBg.Parent = bobFrame
	Core.Role(glowBg, "Accent")

	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.AnchorPoint = Vector2.new(0.5, 0.5)
	plate.Position = UDim2.fromScale(0.5, 0.5)
	plate.Size = UDim2.fromScale(1, 1)
	plate.BackgroundColor3 = DexUI.Tone("Well")
	plate.BackgroundTransparency = 0.08
	plate.BorderSizePixel = 0
	plate.ClipsDescendants = true
	plate.ZIndex = holder.ZIndex
	plate.Parent = bobFrame
	local plateCorner = Core.Corner(plate, 999)

	local plateGrad = Instance.new("UIGradient")
	plateGrad.Name = "PlateGrad"
	plateGrad.Rotation = 35
	plateGrad.Enabled = false
	plateGrad.Parent = plate

	local plateInnerStroke = Core.Stroke(plate, Color3.fromRGB(10, 13, 18), 1, 0.35)
	plateInnerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

	local ringOverlay = Instance.new("Frame")
	ringOverlay.Name = "RingOverlay"
	ringOverlay.AnchorPoint = Vector2.new(0.5, 0.5)
	ringOverlay.Position = UDim2.fromScale(0.5, 0.5)
	ringOverlay.Size = UDim2.fromScale(1, 1)
	ringOverlay.BackgroundTransparency = 1
	ringOverlay.BorderSizePixel = 0
	ringOverlay.ZIndex = holder.ZIndex + 4
	ringOverlay.Parent = bobFrame
	local ringCorner = Core.Corner(ringOverlay, 999)

	local ringStroke = Core.Stroke(ringOverlay, Color3.new(1, 1, 1), 2.4, 0.02)
	ringStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	local ringGrad = Instance.new("UIGradient")
	ringGrad.Name = "AccentStrokeGrad"
	ringGrad.Rotation = 35
	ringGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, DexUI.Theme.Accent),
		ColorSequenceKeypoint.new(0.32, DexUI.Theme.Accent:Lerp(Color3.fromRGB(88, 134, 255), 0.62)),
		ColorSequenceKeypoint.new(0.62, DexUI.Theme.Accent:Lerp(Color3.fromRGB(168, 108, 255), 0.52)),
		ColorSequenceKeypoint.new(0.84, Color3.fromRGB(240, 249, 255)),
		ColorSequenceKeypoint.new(1, DexUI.Theme.Accent),
	})
	ringGrad.Parent = ringStroke

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = holder

	local iconImg = Instance.new("ImageLabel")
	iconImg.Name = "Logo"
	iconImg.BackgroundTransparency = 1
	iconImg.AnchorPoint = Vector2.new(0.5, 0.5)
	iconImg.Position = UDim2.fromScale(0.5, 0.5)
	iconImg.Size = UDim2.fromScale(1, 1)
	iconImg.ScaleType = Enum.ScaleType.Crop
	iconImg.ZIndex = holder.ZIndex + 2
	iconImg.Parent = plate
	local iconCorner = Core.Corner(iconImg, 999)
	local currentLabel = tostring(opts.Label or DexUI.Config.FloatingLabel or "")

	local hubLabel = Instance.new("TextLabel")
	hubLabel.Name = "HubLabel"
	hubLabel.BackgroundTransparency = 1
	hubLabel.FontFace = DexUI.Theme.Font
	hubLabel.Text = currentLabel
	hubLabel.TextSize = 13
	hubLabel.TextXAlignment = Enum.TextXAlignment.Left
	hubLabel.TextYAlignment = Enum.TextYAlignment.Center
	hubLabel.AnchorPoint = Vector2.new(0, 0.5)
	hubLabel.Position = UDim2.new(0, math.round(btnSize * 0.62), 0.5, 0)
	hubLabel.Size = UDim2.new(1, -math.round(btnSize * 0.72), 1, 0)
	hubLabel.Visible = currentLabel ~= ""
	hubLabel.ZIndex = holder.ZIndex + 2
	hubLabel:SetAttribute("DexUINoTheme", true)
	hubLabel.Parent = bobFrame

	function Fn.getBoxSize()
		if currentLabel ~= "" then
			local extra = math.clamp(#currentLabel * 8 + 16, 28, 120)
			return btnSize + extra, math.round(btnSize * 0.9)
		end
		if currentShape == "Capsule" then
			return math.round(btnSize * 1.48), math.round(btnSize * 0.88)
		elseif currentShape == "Pill Wide" then
			return math.round(btnSize * 1.85), math.round(btnSize * 0.82)
		end
		return btnSize, btnSize
	end

	function Fn.applyShape()
		local w, h = Fn.getBoxSize()
		holder.Size = UDim2.fromOffset(w, h)
		hubLabel.Text = currentLabel
		hubLabel.Visible = currentLabel ~= "" and currentShape ~= "Diamond"
		if currentLabel ~= "" and currentShape ~= "Diamond" then
			iconImg.Parent = bobFrame
			iconImg.AnchorPoint = Vector2.new(0, 0.5)
			iconImg.Position = UDim2.new(0, math.round(h * 0.2), 0.5, 0)
			iconImg.Size = UDim2.fromOffset(math.round(h * 0.62), math.round(h * 0.62))
			hubLabel.Position = UDim2.new(0, math.round(h * 0.9), 0.5, 0)
			hubLabel.Size = UDim2.new(1, -math.round(h * 1.0), 1, 0)
		else
			iconImg.Parent = plate
			iconImg.AnchorPoint = Vector2.new(0.5, 0.5)
			iconImg.Position = UDim2.fromScale(0.5, 0.5)
		end
		if currentShape == "Diamond" then
			plate.Size = UDim2.fromScale(0.75, 0.75)
			plate.Rotation = 45
			plateCorner.CornerRadius = UDim.new(0, math.max(5, math.floor(btnSize * 0.14)))
			iconCorner.CornerRadius = UDim.new(0, 8)
		elseif currentShape == "Squircle" then
			plate.Size = UDim2.fromScale(1, 1)
			plate.Rotation = 0
			local rad = math.max(10, math.floor(btnSize * 0.28))
			plateCorner.CornerRadius = UDim.new(0, rad)
			iconCorner.CornerRadius = UDim.new(0, rad)
		elseif currentShape == "Rounded Square" then
			plate.Size = UDim2.fromScale(1, 1)
			plate.Rotation = 0
			plateCorner.CornerRadius = UDim.new(0, 8)
			iconCorner.CornerRadius = UDim.new(0, 8)
		elseif currentShape == "Soft Badge" then
			plate.Size = UDim2.fromScale(1, 1)
			plate.Rotation = 0
			plateCorner.CornerRadius = UDim.new(0, 12)
			iconCorner.CornerRadius = UDim.new(0, 12)
		elseif currentShape == "Sharp Square" then
			plate.Size = UDim2.fromScale(1, 1)
			plate.Rotation = 0
			plateCorner.CornerRadius = UDim.new(0, 3)
			iconCorner.CornerRadius = UDim.new(0, 3)
		else
			plate.Size = UDim2.fromScale(1, 1)
			plate.Rotation = 0
			plateCorner.CornerRadius = UDim.new(0, 999)
			iconCorner.CornerRadius = UDim.new(0, 999)
		end
		ringOverlay.Size = plate.Size
		ringOverlay.Rotation = plate.Rotation
		ringCorner.CornerRadius = plateCorner.CornerRadius
	end

	function Fn.applyFloatingIcon(spec)
		local raw = (spec ~= nil and spec ~= "") and spec or "Lucide:layers"
		local isPhoto = type(raw) == "table" or (type(raw) == "string" and (raw:find("^rbxassetid://") ~= nil or raw:find("^rbxthumb://") ~= nil or raw:find("^https?://") ~= nil or raw == "game" or raw:find("^game:") ~= nil or raw:find("^thumb:") ~= nil or raw:find("^headshot:") ~= nil or raw:find("^%d+$") ~= nil))
		local _, h2 = Fn.getBoxSize()
		iconImg.ImageRectOffset = Vector2.zero
		iconImg.ImageRectSize = Vector2.zero
		if isPhoto then
			if currentLabel ~= "" and currentShape ~= "Diamond" then
				local pSz = math.round(h2 * 0.66)
				iconImg.Size = UDim2.fromOffset(pSz, pSz)
			else
				iconImg.Size = currentShape == "Diamond" and UDim2.fromScale(0.68, 0.68) or UDim2.fromScale(1, 1)
			end
			iconImg.ScaleType = Enum.ScaleType.Crop
			iconImg:SetAttribute("DexUINoTheme", true)
			iconImg.ImageColor3 = Color3.new(1, 1, 1)
		else
			local lum = DexUI.Theme.Accent.R * 0.299 + DexUI.Theme.Accent.G * 0.587 + DexUI.Theme.Accent.B * 0.114
			local isFilled = (currentStyle == "Solid Accent" or currentStyle == "Dual Neon")
			if currentLabel ~= "" and currentShape ~= "Diamond" then
				local vSz = math.round(h2 * 0.5)
				iconImg.Size = UDim2.fromOffset(vSz, vSz)
			else
				iconImg.Size = currentShape == "Diamond" and UDim2.fromScale(0.42, 0.42) or UDim2.fromScale(0.5, 0.5)
			end
			iconImg.ScaleType = Enum.ScaleType.Fit
			iconImg:SetAttribute("DexUINoTheme", nil)
			iconImg.ImageColor3 = isFilled and (lum > 0.52 and Color3.fromRGB(14, 18, 26) or Color3.new(1, 1, 1)) or (DexUI.Theme.Glow or DexUI.Theme.Accent)
			Core.Role(iconImg, "Glow")
		end
		DexUI:LoadImageAsset(iconImg, raw, "Lucide:layers")
	end
	Fn.applyShape()
	Fn.applyFloatingIcon(initialIcon)

	local clickBtn = Instance.new("TextButton")
	clickBtn.Name = "Trigger"
	clickBtn.Text = ""
	clickBtn.AutoButtonColor = false
	clickBtn.BackgroundTransparency = 1
	clickBtn.Size = UDim2.fromScale(1, 1)
	clickBtn.ZIndex = holder.ZIndex + 3
	clickBtn.Parent = holder

	local pulseTween, floatTween, ringSpinConn
	local ringAngle = 0
	function Fn.refreshVfx()
		local haloOn = DexUI.Config.FloatingVfxHalo ~= false
		local spinOn = DexUI.Config.FloatingVfxRingSpin ~= false
		local pulseOn = DexUI.Config.FloatingVfxPulse ~= false
		local floatOn = DexUI.Config.FloatingVfxFloat == true
		local dualA = DexUI.Theme.Accent
		local dualB = (DexUI.Config.DualToneEnabled ~= false) and (DexUI.Theme.Glow or dualA) or dualA
		local op = math.clamp(tonumber(DexUI.Config.FloatingOpacity) or 0.08, 0, 0.92)
		local strokeW = math.clamp(tonumber(DexUI.Config.FloatingStrokeThickness) or 2.2, 0, 4.5)

		Fn.applyShape()
		glowBg.Visible = haloOn
		ringStroke.Thickness = strokeW
		if strokeW <= 0.05 then
			ringStroke.Enabled = false
		else
			ringStroke.Enabled = true
		end

		if currentStyle == "Dual Neon" then
			plate.BackgroundColor3 = Color3.new(1, 1, 1)
			plate.BackgroundTransparency = math.clamp(0.18 + op * 0.72, 0.14, 0.94)
			plateGrad.Enabled = true
			plateGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, dualA),
				ColorSequenceKeypoint.new(1, dualB),
			})
		elseif currentStyle == "Solid Accent" then
			plate.BackgroundColor3 = Color3.new(1, 1, 1)
			plate.BackgroundTransparency = math.clamp(op * 0.5, 0, 0.75)
			plateGrad.Enabled = true
			plateGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, dualA),
				ColorSequenceKeypoint.new(1, dualB),
			})
		elseif currentStyle == "Minimal Outline" then
			plate.BackgroundColor3 = DexUI.Tone("Well")
			plate.BackgroundTransparency = math.clamp(math.max(0.68, op), 0.65, 0.96)
			plateGrad.Enabled = false
		elseif currentStyle == "Frosted Matte" then
			plate.BackgroundColor3 = DexUI.Theme.Surface
			plate.BackgroundTransparency = math.clamp(0.14 + op * 0.5, 0.12, 0.85)
			plateGrad.Enabled = true
			plateGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, DexUI.Theme.Surface:Lerp(dualA, 0.18)),
				ColorSequenceKeypoint.new(1, DexUI.Theme.Background:Lerp(dualB, 0.14)),
			})
		elseif currentStyle == "Neon Halo" then
			plate.BackgroundColor3 = Color3.fromRGB(12, 15, 22)
			plate.BackgroundTransparency = op
			plateGrad.Enabled = false
			glowBg.Visible = true
			glowBg.ImageTransparency = 0.28
		elseif currentStyle == "Dark Emblem" then
			plate.BackgroundColor3 = DexUI.Theme.Background
			plate.BackgroundTransparency = math.clamp(op * 0.5, 0.02, 0.65)
			plateGrad.Enabled = false
		else
			plate.BackgroundColor3 = DexUI.Tone("Well")
			plate.BackgroundTransparency = op
			plateGrad.Enabled = false
		end

		if not iconImg:GetAttribute("DexUINoTheme") then
			local w2, h2 = Fn.getBoxSize()
			if currentLabel ~= "" and currentShape ~= "Diamond" then
				iconImg.Size = UDim2.fromOffset(math.round(h2 * 0.5), math.round(h2 * 0.5))
			else
				iconImg.Size = currentShape == "Diamond" and UDim2.fromScale(0.42, 0.42) or UDim2.fromScale(0.5, 0.5)
			end
			local isFilledPlate = (currentStyle == "Solid Accent" or currentStyle == "Dual Neon")
			local midCol = (currentStyle == "Dual Neon") and dualA:Lerp(dualB, 0.5) or dualA
			local lum = midCol.R * 0.299 + midCol.G * 0.587 + midCol.B * 0.114
			local contrastCol = isFilledPlate and (lum > 0.52 and Color3.fromRGB(14, 18, 26) or Color3.new(1, 1, 1)) or dualB
			iconImg.ImageColor3 = contrastCol
			hubLabel.TextColor3 = isFilledPlate and contrastCol or DexUI.Theme.Text
		else
			local _, h2 = Fn.getBoxSize()
			if currentLabel ~= "" and currentShape ~= "Diamond" then
				local pSz = math.round(h2 * 0.66)
				iconImg.Size = UDim2.fromOffset(pSz, pSz)
			else
				iconImg.Size = currentShape == "Diamond" and UDim2.fromScale(0.68, 0.68) or UDim2.fromScale(1, 1)
			end
			hubLabel.TextColor3 = DexUI.Theme.Text
		end

		local mixBlue = dualA:Lerp(Color3.fromRGB(88, 134, 255), 0.62)
		local mixViolet = dualA:Lerp(Color3.fromRGB(168, 108, 255), 0.52)
		if ringGrad then
			ringGrad.Enabled = spinOn
			ringStroke.Thickness = math.max(strokeW, spinOn and 2.2 or strokeW)
			ringStroke.Color = spinOn and Color3.new(1, 1, 1) or dualA
			ringStroke.Transparency = spinOn and 0.02 or 0.16
			ringGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, dualA),
				ColorSequenceKeypoint.new(0.32, mixBlue),
				ColorSequenceKeypoint.new(0.62, mixViolet),
				ColorSequenceKeypoint.new(0.84, Color3.fromRGB(240, 249, 255)),
				ColorSequenceKeypoint.new(1, dualA),
			})
		end
		if spinOn and not ringSpinConn then
			local ringAccum, lastDrawn = 0, -999
			local ringStep = IsMobileDevice and (1 / 14) or (1 / 20)
			ringSpinConn = RunService.Heartbeat:Connect(Core.SafeSignalFn(function(dt)
				if not holder.Parent then
					if ringSpinConn then
						ringSpinConn:Disconnect()
						ringSpinConn = nil
					end
					return
				end
				if not holder.Visible or DexUI.Config.FloatingVfxRingSpin == false then return end
				ringAccum += dt
				if ringAccum < ringStep then return end
				local stepDt = ringAccum
				ringAccum = 0
				local spd = tonumber(DexUI.Config.FloatingRingSpeed) or 92
				if spd <= 0 then return end
				ringAngle = (ringAngle + stepDt * spd) % 360
				if math.abs(ringAngle - lastDrawn) < 0.75 then return end
				lastDrawn = ringAngle
				ringGrad.Rotation = ringAngle
				if glowBg.Visible then
					glowBg.ImageColor3 = dualA:Lerp(mixViolet, (math.sin(math.rad(ringAngle)) + 1) * 0.5)
				end
			end))
		elseif not spinOn and ringSpinConn then
			ringSpinConn:Disconnect()
			ringSpinConn = nil
		end
		if pulseTween then
			pcall(function() pulseTween:Cancel() end)
			pulseTween = nil
		end
		local w, h = Fn.getBoxSize()
		if pulseOn and haloOn and glowBg.Parent then
			glowBg.ImageTransparency = 0.42
			pulseTween = TweenService:Create(
				glowBg,
				TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ ImageTransparency = 0.72, Size = UDim2.fromOffset(w + 30, h + 30) }
			)
			pulseTween:Play()
		else
			glowBg.Size = UDim2.fromOffset(w + 24, h + 24)
			glowBg.ImageTransparency = 0.48
		end

		if floatTween then
			pcall(function() floatTween:Cancel() end)
			floatTween = nil
		end
		if floatOn and bobFrame.Parent then
			bobFrame.Position = UDim2.new(0.5, 0, 0.5, 2)
			floatTween = TweenService:Create(
				bobFrame,
				TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Position = UDim2.new(0.5, 0, 0.5, -3) }
			)
			floatTween:Play()
		else
			bobFrame.Position = UDim2.fromScale(0.5, 0.5)
		end
	end
	Fn.refreshVfx()
	jan:Add(DexUI.ThemeChanged.Connect(Fn.refreshVfx))

	local dragStart, frameStart, dragged = nil, nil, false
	jan:Add(clickBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
		if DexUI.Config.FloatingVfxBounce ~= false then
			Core.Tween(scale, { Scale = 1.09 }, 0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end
		Core.Tween(ringStroke, { Transparency = 0.04 }, 0.14)
	end)))
	jan:Add(clickBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
		if not dragStart then
			Core.Tween(scale, { Scale = 1 }, 0.18)
		end
		Core.Tween(ringStroke, { Transparency = 0.15 }, 0.18)
	end)))
	jan:Add(clickBtn.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragStart = input.Position
			frameStart = holder.Position
			dragged = false
			if DexUI.Config.FloatingVfxBounce ~= false then
				Core.Tween(scale, { Scale = 0.92 }, 0.1)
			end
		end
	end)))
	jan:Add(UserInputService.InputChanged:Connect(Core.SafeSignalFn(function(input)
		if not dragStart or DexUI.Config.FloatingLocked == true then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local delta = input.Position - dragStart
			if delta.Magnitude > 5 then
				dragged = true
				local s = Core.GetUIScale()
				holder.Position = UDim2.new(
					frameStart.X.Scale,
					frameStart.X.Offset + delta.X / s,
					frameStart.Y.Scale,
					frameStart.Y.Offset + delta.Y / s
				)
			end
		end
	end)))
	jan:Add(UserInputService.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if not dragStart then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragStart = nil
			Core.Tween(scale, { Scale = 1 }, 0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			if not dragged then
				if DexUI.Config.FloatingVfxRipple ~= false and DexUI._Vfx and DexUI._Vfx.SpawnRipple then
					DexUI._Vfx.SpawnRipple(plate, DexUI.Theme.Glow or DexUI.Theme.Accent)
				end
				if opts.Callback then
					Core.SafeSpawn(opts.Callback)
				else
					self:ToggleVisibility()
				end
			end
		end
	end)))

	local handle
	handle = {
		Gui = holder,
		Instance = holder,
		_RefreshVfx = Fn.refreshVfx,
		SetVisible = function(_, vis)
			holder.Visible = vis ~= false
		end,
		SetSize = function(_, px)
			btnSize = math.clamp(math.round(tonumber(px) or 46), 34, 78)
			local w, h = Fn.getBoxSize()
			Core.Tween(holder, { Size = UDim2.fromOffset(w, h) }, 0.18)
			Fn.refreshVfx()
		end,
		SetShape = function(_, shape)
			currentShape = tostring(shape or "Circle")
			Fn.refreshVfx()
		end,
		SetStyle = function(_, style)
			currentStyle = tostring(style or "Glass Gradient")
			Fn.refreshVfx()
		end,
		SetPositionPreset = function(_, preset)
			local w, h = Fn.getBoxSize()
			local targets = {
				["Top Left"] = UDim2.new(0, 108, 0, 14),
				["Top Center"] = UDim2.new(0.5, -math.floor(w / 2), 0, 14),
				["Center Top"] = UDim2.new(0.5, -math.floor(w / 2), 0, 14),
				["Top Right"] = UDim2.new(1, -(w + 18), 0, 14),
				["Middle Left"] = UDim2.new(0, 18, 0.5, -math.floor(h / 2)),
				["Middle Right"] = UDim2.new(1, -(w + 18), 0.5, -math.floor(h / 2)),
				["Bottom Left"] = UDim2.new(0, 22, 1, -(h + 22)),
				["Bottom Center"] = UDim2.new(0.5, -math.floor(w / 2), 1, -(h + 22)),
				["Bottom Right"] = UDim2.new(1, -(w + 22), 1, -(h + 22)),
				["Reset Default"] = opts.Position or UDim2.new(0, 15, 0.22, 0),
			}
			local pos = targets[preset] or targets["Reset Default"]
			Core.Tween(holder, { Position = pos }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		end,
		SetLabel = function(_, text)
			currentLabel = tostring(text or "")
			Fn.refreshVfx()
		end,
		SetIcon = function(_, newIcon)
			Fn.applyFloatingIcon(newIcon)
			Fn.refreshVfx()
		end,
		Destroy = function()
			DexUI._FloatingButtons[handle] = nil
			if ringSpinConn then
				ringSpinConn:Disconnect()
				ringSpinConn = nil
			end
			if pulseTween then
				pcall(function() pulseTween:Cancel() end)
				pulseTween = nil
			end
			if floatTween then
				pcall(function() floatTween:Cancel() end)
				floatTween = nil
			end
			holder:Destroy()
		end,
	}
	DexUI._FloatingButtons[handle] = true
	return handle
end

DexUI._DynamicIslands = DexUI._DynamicIslands or {}

function DexUI:SetDynamicIslandVisible(Visible)
	local Any = false
	for Handle in DexUI._DynamicIslands do
		if type(Handle) == "table" and type(Handle.SetVisible) == "function" then
			Handle:SetVisible(Visible == true)
			Any = true
		end
	end
	return Any
end

function DexUI:CreateDynamicIsland(Opts)
	Opts = Opts or {}
	Core.RestoreIdentity()
	local Parent = DexUI._OverlayRoot or DexUI._Root
	if not Parent then
		Parent = Core.GetOverlayRoot and Core.GetOverlayRoot() or Core.GetRoot()
	end
	if not Parent then
		return {
			Instance = Instance.new("Frame"),
			SetText = function() end,
			SetCompact = function() end,
			SetSegments = function() end,
			SetTitle = function() end,
			SetBadge = function() end,
			SetStatus = function() end,
			SetUptime = function() end,
			SetFooter = function() end,
			SetItems = function() end,
			SetExpanded = function() end,
			SetGameIcon = function() end,
			SetVisible = function() end,
			SetAnchorGui = function() end,
			IsExpanded = function() return false end,
			IsVisible = function() return false end,
			IsDockedToWindow = function() return false end,
			GetBottomOffset = function() return 0 end,
			Destroy = function() end,
		}
	end

	local Jan = Janitor.new()
	local IsVisible = Opts.Visible == true
	local IsExpanded = Opts.Expanded == true
	local IsDestroyed = false
	local AnimToken = 0
	local AnchorGui = (typeof(Opts.AnchorGui) == "Instance" and Opts.AnchorGui:IsA("GuiObject")) and Opts.AnchorGui or nil
	local AnchorConns = {}
	local OnVisChanged = type(Opts.OnVisibilityChanged) == "function" and Opts.OnVisibilityChanged or nil
	local StatusKind = tostring(Opts.Status or "success")
	local TierText = tostring(Opts.Uptime or Opts.Badge or "")
	local SegmentData = {}

	local IsAnchoredOpen
	IsAnchoredOpen = function()
		if not AnchorGui or not AnchorGui.Parent then return false end
		local OkV, Vis = pcall(function() return AnchorGui.Visible end)
		if not OkV or not Vis then return false end
		local OkS, Sz = pcall(function() return AnchorGui.AbsoluteSize end)
		return OkS and Sz.X > 120 and Sz.Y > 80
	end

	local GetDims
	GetDims = function()
		local Cam = workspace.CurrentCamera
		local Vp = Cam and Cam.ViewportSize or Vector2.new(1280, 720)
		local Compact = IsMobileDevice or math.min(Vp.X, Vp.Y) < 620
		local ParPos = Parent.AbsolutePosition
		local ParSize = Parent.AbsoluteSize
		if ParSize.X < 100 then ParSize = Vp end

		local UserScale = math.clamp(tonumber(DexUI.Config.MiniUiScale) or 1, 0.85, 1.25)
		if IsAnchoredOpen() then
			local WinPos = AnchorGui.AbsolutePosition
			local WinSize = AnchorGui.AbsoluteSize
			local Ratio = math.clamp((WinSize.X / 740) * UserScale, 0.78, 1.42)
			local PillW = math.clamp(math.round(356 * Ratio), 296, math.min(WinSize.X - 14, 520))
			local PillH = math.round(38 * math.clamp(Ratio, 0.92, 1.2))
			local CardW = math.clamp(math.round(414 * Ratio), 330, math.min(WinSize.X, 580))
			local CardH = math.round(156 * math.clamp(Ratio, 0.92, 1.2))
			local RelCx = (WinPos.X + WinSize.X * 0.5) - ParPos.X
			local RelTopY = (WinPos.Y - ParPos.Y) - 8
			return PillW, PillH, CardW, CardH, RelCx, RelTopY, ParSize, true, Ratio
		end

		local Ratio = (Compact and 0.92 or 1) * UserScale
		local PillW = Compact and math.min(320, math.max(250, Vp.X - 24)) or math.round(356 * UserScale)
		local PillH = math.round((Compact and 35 or 38) * math.clamp(UserScale, 0.9, 1.2))
		local CardW = Compact and math.min(352, math.max(276, Vp.X - 24)) or math.round(414 * UserScale)
		local CardH = math.round((Compact and 146 or 154) * math.clamp(UserScale, 0.9, 1.2))
		local TopY = Compact and 8 or 10
		return PillW, PillH, CardW, CardH, ParSize.X * 0.5, TopY, ParSize, false, Ratio
	end

	local ComputeGoal
	ComputeGoal = function(Expanded)
		local PW, PH, CW, CH, Cx, BaseY, ParSize, Docked, Ratio = GetDims()
		local W = Expanded and CW or PW
		local H = Expanded and CH or PH
		local BaseRad = math.clamp(tonumber(DexUI.Config.MiniUiCornerRadius) or 14, 8, 22)
		local Radius = Expanded and math.round(BaseRad * math.clamp(Ratio, 0.92, 1.14)) or math.floor(H / 2)
		if Docked then
			local ClampedCx = math.clamp(Cx, W * 0.5 + 8, math.max(W * 0.5 + 8, ParSize.X - W * 0.5 - 8))
			local ClampedBot = math.clamp(BaseY, H + 8, math.max(H + 8, ParSize.Y - 8))
			return W, H, Radius, Vector2.new(0.5, 1), UDim2.fromOffset(math.round(ClampedCx), math.round(ClampedBot)), true, Ratio
		end
		return W, H, Radius, Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, math.round(BaseY)), false, Ratio
	end

	local GetStatusColor
	GetStatusColor = function(Kind)
		local St = DexUI.Status
		if Kind and St and St[Kind] then return St[Kind] end
		return DexUI.Theme.Accent
	end

	local GetBaseBg
	GetBaseBg = function()
		local Th = DexUI.Theme
		return Th.Background:Lerp(Th.Surface, 0.24)
	end

	local VfxActive
	VfxActive = function()
		return DexUI.Config.VfxEnabled ~= false
	end

	local InitW, InitH, InitRad, InitAp, InitPos, _, InitRatio = ComputeGoal(IsExpanded)

	local Wrap = Instance.new("Frame")
	Wrap.Name = Opts.Name or "DexUIDynamicIsland"
	Wrap.AnchorPoint = InitAp
	Wrap.Position = InitPos
	Wrap.Size = UDim2.fromOffset(InitW, InitH)
	Wrap.BackgroundTransparency = 1
	Wrap.BorderSizePixel = 0
	Wrap.Visible = IsVisible
	Wrap.ZIndex = Z.Popup + 12
	Wrap.Parent = Parent
	Jan:Add(Wrap)

	local WrapScale = Instance.new("UIScale")
	WrapScale.Scale = IsVisible and 1 or 0.92
	WrapScale.Parent = Wrap

	local Shadow = Instance.new("ImageLabel")
	Shadow.Name = "Shadow"
	Shadow.BackgroundTransparency = 1
	Shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	Shadow.Position = UDim2.new(0.5, 0, 0.5, 4)
	Shadow.Size = UDim2.new(1, 28, 1, 22)
	Shadow.Image = "rbxassetid://127994770257821"
	Shadow.ImageColor3 = Color3.new(0, 0, 0)
	Shadow.ImageTransparency = 0.62
	Shadow.ScaleType = Enum.ScaleType.Slice
	Shadow.SliceCenter = Rect.new(24, 24, 232, 232)
	Shadow.ZIndex = Wrap.ZIndex
	Shadow.Parent = Wrap

	local Shell = Instance.new("TextButton")
	Shell.Name = "IslandShell"
	Shell.AutoButtonColor = false
	Shell.Text = ""
	Shell.Size = UDim2.fromScale(1, 1)
	Shell.BackgroundColor3 = GetBaseBg()
	Shell.BackgroundTransparency = 0.04
	Shell.BorderSizePixel = 0
	Shell.ClipsDescendants = true
	Shell.ZIndex = Wrap.ZIndex + 1
	Shell.Parent = Wrap

	local ShellCorner = Core.Corner(Shell, InitRad)

	local RimStroke = Core.Stroke(Shell, Color3.new(1, 1, 1), 1.35, 0.1)
	RimStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	local RimGrad = Instance.new("UIGradient")
	RimGrad.Name = "BorderFlow"
	RimGrad.Rotation = 0
	RimGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, DexUI.Theme.Glow or DexUI.Theme.Accent),
		ColorSequenceKeypoint.new(0.3, DexUI.Theme.Accent:Lerp(Color3.fromRGB(92, 138, 255), 0.52)),
		ColorSequenceKeypoint.new(0.58, DexUI.Tone("Line2")),
		ColorSequenceKeypoint.new(0.84, DexUI.Tone("Line2")),
		ColorSequenceKeypoint.new(1, DexUI.Theme.Glow or DexUI.Theme.Accent),
	})
	RimGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.06),
		NumberSequenceKeypoint.new(0.35, 0.45),
		NumberSequenceKeypoint.new(0.75, 0.66),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	RimGrad.Parent = RimStroke

	local TopHighlight = Instance.new("Frame")
	TopHighlight.Name = "TopHairline"
	TopHighlight.BackgroundColor3 = Color3.new(1, 1, 1)
	TopHighlight.BackgroundTransparency = 0.88
	TopHighlight.BorderSizePixel = 0
	TopHighlight.Position = UDim2.new(0, 18, 0, 0)
	TopHighlight.Size = UDim2.new(1, -36, 0, 1)
	TopHighlight.ZIndex = Shell.ZIndex + 1
	TopHighlight.Parent = Shell
	local TopGrad = Instance.new("UIGradient")
	TopGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	TopGrad.Parent = TopHighlight

	local SheenClip, SheenBeam
	if DexUI._Vfx and type(DexUI._Vfx.AddSheenSweep) == "function" then
		SheenClip, SheenBeam = DexUI._Vfx.AddSheenSweep(Shell, 5.4, Shell.ZIndex + 1, 0.93)
	end

	-- Flash sheen beam used on expand choreography
	local RevealFlash = Instance.new("Frame")
	RevealFlash.Name = "RevealFlash"
	RevealFlash.AnchorPoint = Vector2.new(0.5, 0.5)
	RevealFlash.Position = UDim2.new(-0.35, 0, 0.5, 0)
	RevealFlash.Size = UDim2.new(0.34, 0, 2.0, 0)
	RevealFlash.Rotation = 18
	RevealFlash.BackgroundColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
	RevealFlash.BackgroundTransparency = 0.9
	RevealFlash.BorderSizePixel = 0
	RevealFlash.Visible = false
	RevealFlash.ZIndex = Shell.ZIndex + 4
	RevealFlash.Parent = Shell
	local FlashGrad = Instance.new("UIGradient")
	FlashGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.12),
		NumberSequenceKeypoint.new(1, 1),
	})
	FlashGrad.Parent = RevealFlash

	-- Collapsed Pill
	local PillLayer = Instance.new("Frame")
	PillLayer.Name = "Pill"
	PillLayer.BackgroundTransparency = 1
	PillLayer.Size = UDim2.fromScale(1, 1)
	PillLayer.ZIndex = Shell.ZIndex + 2
	PillLayer.Parent = Shell

	local PillList = Instance.new("UIListLayout")
	PillList.FillDirection = Enum.FillDirection.Horizontal
	PillList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	PillList.VerticalAlignment = Enum.VerticalAlignment.Center
	PillList.SortOrder = Enum.SortOrder.LayoutOrder
	PillList.Padding = UDim.new(0, 10)
	PillList.Parent = PillLayer

	local PillPad = Instance.new("UIPadding")
	PillPad.PaddingLeft = UDim.new(0, 16)
	PillPad.PaddingRight = UDim.new(0, 16)
	PillPad.Parent = PillLayer

	local DotWrap = Instance.new("Frame")
	DotWrap.Name = "DotWrap"
	DotWrap.LayoutOrder = 1
	DotWrap.BackgroundTransparency = 1
	DotWrap.Size = UDim2.fromOffset(10, 10)
	DotWrap.ZIndex = PillLayer.ZIndex + 1
	DotWrap.Parent = PillLayer

	local DotHalo = Instance.new("Frame")
	DotHalo.AnchorPoint = Vector2.new(0.5, 0.5)
	DotHalo.Position = UDim2.fromScale(0.5, 0.5)
	DotHalo.Size = UDim2.fromOffset(12, 12)
	DotHalo.BackgroundColor3 = GetStatusColor(StatusKind)
	DotHalo.BackgroundTransparency = 0.72
	DotHalo.BorderSizePixel = 0
	DotHalo.ZIndex = DotWrap.ZIndex
	DotHalo.Parent = DotWrap
	Core.Corner(DotHalo, 999)

	local StatusDot = Instance.new("Frame")
	StatusDot.AnchorPoint = Vector2.new(0.5, 0.5)
	StatusDot.Position = UDim2.fromScale(0.5, 0.5)
	StatusDot.Size = UDim2.fromOffset(7, 7)
	StatusDot.BackgroundColor3 = GetStatusColor(StatusKind)
	StatusDot.BorderSizePixel = 0
	StatusDot.ZIndex = DotWrap.ZIndex + 1
	StatusDot.Parent = DotWrap
	Core.Corner(StatusDot, 999)

	local SegLabels = {}
	local SegDivs = {}
	for Idx = 1, 4 do
		if Idx > 1 then
			local Div = Instance.new("Frame")
			Div.Name = "Sep" .. tostring(Idx)
			Div.LayoutOrder = Idx * 2 - 1
			Div.Size = UDim2.fromOffset(1, 13)
			Div.BackgroundColor3 = DexUI.Tone("Line2")
			Div.BackgroundTransparency = 0.25
			Div.BorderSizePixel = 0
			Div.ZIndex = PillLayer.ZIndex + 1
			Div.Parent = PillLayer
			SegDivs[Idx] = Div
		end
		local Seg = Instance.new("TextLabel")
		Seg.Name = "Seg" .. tostring(Idx)
		Seg.LayoutOrder = Idx * 2
		Seg.BackgroundTransparency = 1
		Seg.AutomaticSize = Enum.AutomaticSize.X
		Seg.Size = UDim2.fromOffset(0, 20)
		Seg.FontFace = (Idx == 4) and DexUI.Theme.FontRegular or DexUI.Theme.Font
		Seg.Text = ""
		Seg.TextColor3 = (Idx == 4) and DexUI.Theme.TextDim or DexUI.Theme.Text
		Seg.TextSize = (Idx == 4) and 12 or 13
		Seg.TextYAlignment = Enum.TextYAlignment.Center
		Seg.ZIndex = PillLayer.ZIndex + 1
		Seg.Parent = PillLayer
		SegLabels[Idx] = Seg
	end

	local FallbackCompact = Instance.new("TextLabel")
	FallbackCompact.Name = "CompactText"
	FallbackCompact.LayoutOrder = 2
	FallbackCompact.BackgroundTransparency = 1
	FallbackCompact.AutomaticSize = Enum.AutomaticSize.X
	FallbackCompact.Size = UDim2.fromOffset(0, 20)
	FallbackCompact.FontFace = DexUI.Theme.Font
	FallbackCompact.Text = tostring(Opts.CompactText or "Script Status")
	FallbackCompact.TextColor3 = DexUI.Theme.Text
	FallbackCompact.TextSize = 13
	FallbackCompact.Visible = false
	FallbackCompact.ZIndex = PillLayer.ZIndex + 1
	FallbackCompact.Parent = PillLayer

	-- Expanded Card with staggered wave reveal
	local CardLayer = Instance.new("Frame")
	CardLayer.Name = "Expanded"
	CardLayer.BackgroundTransparency = 1
	CardLayer.Size = UDim2.fromScale(1, 1)
	CardLayer.Visible = IsExpanded
	CardLayer.ZIndex = Shell.ZIndex + 2
	CardLayer.Parent = Shell

	local CardPad = Instance.new("UIPadding")
	CardPad.PaddingTop = UDim.new(0, 12)
	CardPad.PaddingBottom = UDim.new(0, 12)
	CardPad.PaddingLeft = UDim.new(0, 14)
	CardPad.PaddingRight = UDim.new(0, 14)
	CardPad.Parent = CardLayer

	local Header = Instance.new("Frame")
	Header.Name = "Header"
	Header.BackgroundTransparency = 1
	Header.Size = UDim2.new(1, 0, 0, 24)
	Header.ZIndex = CardLayer.ZIndex + 1
	Header.Parent = CardLayer

	local HeaderDot = Instance.new("Frame")
	HeaderDot.AnchorPoint = Vector2.new(0, 0.5)
	HeaderDot.Position = UDim2.new(0, 0, 0.5, 0)
	HeaderDot.Size = UDim2.fromOffset(7, 7)
	HeaderDot.BackgroundColor3 = GetStatusColor(StatusKind)
	HeaderDot.BorderSizePixel = 0
	HeaderDot.ZIndex = Header.ZIndex + 1
	HeaderDot.Parent = Header
	Core.Corner(HeaderDot, 999)

	local TitleLbl = Instance.new("TextLabel")
	TitleLbl.Name = "Title"
	TitleLbl.BackgroundTransparency = 1
	TitleLbl.AnchorPoint = Vector2.new(0, 0.5)
	TitleLbl.Position = UDim2.new(0, 15, 0.5, 0)
	TitleLbl.AutomaticSize = Enum.AutomaticSize.X
	TitleLbl.Size = UDim2.fromOffset(0, 22)
	TitleLbl.FontFace = DexUI.Theme.Font
	TitleLbl.Text = tostring(Opts.Title or "Script Status")
	TitleLbl.TextColor3 = DexUI.Theme.Text
	Core.Role(TitleLbl, "Text")
	TitleLbl.TextSize = 14
	TitleLbl.TextXAlignment = Enum.TextXAlignment.Left
	TitleLbl.ZIndex = Header.ZIndex + 1
	TitleLbl.Parent = Header

	local RightWrap = Instance.new("Frame")
	RightWrap.Name = "Right"
	RightWrap.BackgroundTransparency = 1
	RightWrap.AnchorPoint = Vector2.new(1, 0.5)
	RightWrap.Position = UDim2.new(1, 0, 0.5, 0)
	RightWrap.AutomaticSize = Enum.AutomaticSize.X
	RightWrap.Size = UDim2.fromOffset(0, 22)
	RightWrap.ZIndex = Header.ZIndex + 1
	RightWrap.Parent = Header
	local RightList = Instance.new("UIListLayout")
	RightList.FillDirection = Enum.FillDirection.Horizontal
	RightList.HorizontalAlignment = Enum.HorizontalAlignment.Right
	RightList.VerticalAlignment = Enum.VerticalAlignment.Center
	RightList.SortOrder = Enum.SortOrder.LayoutOrder
	RightList.Padding = UDim.new(0, 8)
	RightList.Parent = RightWrap

	local TierLbl = Instance.new("TextLabel")
	TierLbl.Name = "Tier"
	TierLbl.LayoutOrder = 1
	TierLbl.BackgroundTransparency = 1
	TierLbl.AutomaticSize = Enum.AutomaticSize.X
	TierLbl.Size = UDim2.fromOffset(0, 20)
	TierLbl.FontFace = DexUI.Theme.FontRegular
	TierLbl.Text = TierText
	TierLbl.TextColor3 = DexUI.Theme.TextDim
	Core.Role(TierLbl, "TextDim")
	TierLbl.TextSize = 12
	TierLbl.ZIndex = RightWrap.ZIndex + 1
	TierLbl.Parent = RightWrap

	local ChevronImg = Instance.new("ImageLabel")
	ChevronImg.Name = "Chevron"
	ChevronImg.LayoutOrder = 2
	ChevronImg.BackgroundTransparency = 1
	ChevronImg.Size = UDim2.fromOffset(14, 14)
	ChevronImg.Image = Core.ResolveIcon("chevron-up")
	ChevronImg.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(ChevronImg, "TextDim")
	ChevronImg.ZIndex = RightWrap.ZIndex + 1
	ChevronImg.Parent = RightWrap

	local Divider = Instance.new("Frame")
	Divider.Name = "Divider"
	Divider.AnchorPoint = Vector2.new(0.5, 0)
	Divider.BackgroundColor3 = DexUI.Tone("Line")
	Divider.BackgroundTransparency = 0
	Divider.BorderSizePixel = 0
	Divider.Position = UDim2.new(0.5, 0, 0, 31)
	Divider.Size = UDim2.new(1, 0, 0, 1)
	Divider.ZIndex = CardLayer.ZIndex + 1
	Divider.Parent = CardLayer

	local Grid = Instance.new("Frame")
	Grid.Name = "StatsGrid"
	Grid.BackgroundTransparency = 1
	Grid.Position = UDim2.fromOffset(0, 40)
	Grid.Size = UDim2.new(1, 0, 1, -40)
	Grid.ZIndex = CardLayer.ZIndex + 1
	Grid.Parent = CardLayer

	local GridLayout = Instance.new("UIGridLayout")
	GridLayout.CellPadding = UDim2.fromOffset(8, 8)
	GridLayout.CellSize = UDim2.new(1 / 3, -6, 0.5, -4)
	GridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	GridLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	GridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	GridLayout.FillDirection = Enum.FillDirection.Horizontal
	GridLayout.Parent = Grid

	local InitAlign = (DexUI.Config.MiniUiTextAlign == "Left") and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
	local Tiles = {}
	for Idx = 1, 6 do
		local Slot = Instance.new("Frame")
		Slot.Name = "Slot" .. tostring(Idx)
		Slot.LayoutOrder = Idx
		Slot.BackgroundTransparency = 1
		Slot.BorderSizePixel = 0
		Slot.ZIndex = Grid.ZIndex + 1
		Slot.Parent = Grid

		local Tile = Instance.new("Frame")
		Tile.Name = "Tile" .. tostring(Idx)
		Tile.Position = UDim2.fromOffset(0, 0)
		Tile.Size = UDim2.fromScale(1, 1)
		Tile.BackgroundColor3 = DexUI.Tone("Well")
		Tile.BackgroundTransparency = 0.25
		Tile.BorderSizePixel = 0
		Tile.ZIndex = Slot.ZIndex + 1
		Tile.Parent = Slot
		Core.Corner(Tile, 10)
		local TileStroke = Core.Stroke(Tile, DexUI.Tone("Line2"), 1, 0.48)
		local TilePad = Instance.new("UIPadding")
		TilePad.PaddingTop = UDim.new(0, 5)
		TilePad.PaddingBottom = UDim.new(0, 5)
		TilePad.PaddingLeft = UDim.new(0, 8)
		TilePad.PaddingRight = UDim.new(0, 8)
		TilePad.Parent = Tile
		local TileList = Instance.new("UIListLayout")
		TileList.FillDirection = Enum.FillDirection.Vertical
		TileList.HorizontalAlignment = Enum.HorizontalAlignment.Center
		TileList.VerticalAlignment = Enum.VerticalAlignment.Center
		TileList.SortOrder = Enum.SortOrder.LayoutOrder
		TileList.Padding = UDim.new(0, 2)
		TileList.Parent = Tile
		local Lbl = Instance.new("TextLabel")
		Lbl.Name = "Label"
		Lbl.LayoutOrder = 1
		Lbl.BackgroundTransparency = 1
		Lbl.Size = UDim2.new(1, 0, 0, 14)
		Lbl.FontFace = DexUI.Theme.FontRegular
		Lbl.Text = "-"
		Lbl.TextColor3 = DexUI.Theme.TextDim
		Core.Role(Lbl, "TextDim")
		Lbl.TextSize = 11
		Lbl.TextTruncate = Enum.TextTruncate.AtEnd
		Lbl.TextXAlignment = InitAlign
		Lbl.TextYAlignment = Enum.TextYAlignment.Center
		Lbl.ZIndex = Tile.ZIndex + 1
		Lbl.Parent = Tile
		local Val = Instance.new("TextLabel")
		Val.Name = "Value"
		Val.LayoutOrder = 2
		Val.BackgroundTransparency = 1
		Val.Size = UDim2.new(1, 0, 0, 19)
		Val.FontFace = DexUI.Theme.Font
		Val.Text = "-"
		Val.TextColor3 = DexUI.Theme.Text
		Core.Role(Val, "Text")
		Val.TextSize = 13
		Val.TextTruncate = Enum.TextTruncate.AtEnd
		Val.TextXAlignment = InitAlign
		Val.TextYAlignment = Enum.TextYAlignment.Center
		Val.ZIndex = Tile.ZIndex + 1
		Val.Parent = Tile
		Tiles[Idx] = { Slot = Slot, Frame = Tile, Stroke = TileStroke, Label = Lbl, Value = Val, CustomColor = nil }
	end

	local ApplyTextScale
	ApplyTextScale = function(Ratio)
		local Sc = math.clamp(Ratio or 1, 0.88, 1.18)
		local SegMain = math.round(13 * Sc)
		local SegSub = math.round(12 * Sc)
		for Idx = 1, 4 do
			local Data = SegmentData[Idx]
			SegLabels[Idx].TextSize = (Data and Data.Dim) and SegSub or SegMain
		end
		FallbackCompact.TextSize = SegMain
		TitleLbl.TextSize = math.round(14 * Sc)
		TierLbl.TextSize = math.round(12 * Sc)
		local LblSz = math.round(10 * Sc)
		local ValSz = math.round(13 * Sc)
		for Idx = 1, #Tiles do
			Tiles[Idx].Label.TextSize = LblSz
			Tiles[Idx].Value.TextSize = ValSz
		end
	end

	local ApplyTheme
	ApplyTheme = function()
		if IsDestroyed or not Wrap.Parent then return end
		local Th = DexUI.Theme
		local GlowCol = Th.Glow or Th.Accent
		local MixBlue = Th.Accent:Lerp(Color3.fromRGB(92, 138, 255), 0.52)
		Shell.BackgroundColor3 = GetBaseBg()
		Shell.BackgroundTransparency = math.clamp(tonumber(DexUI.Config.MiniUiOpacity) or 0.04, 0, 0.5)
		Divider.BackgroundColor3 = DexUI.Tone("Line")
		TitleLbl.FontFace = Th.Font
		TitleLbl.TextColor3 = Th.Text
		TierLbl.FontFace = Th.FontRegular
		TierLbl.TextColor3 = Th.TextDim
		ChevronImg.ImageColor3 = Th.TextDim
		FallbackCompact.FontFace = Th.Font
		FallbackCompact.TextColor3 = Th.Text
		RevealFlash.BackgroundColor3 = GlowCol
		if SheenClip then SheenClip.Visible = VfxActive() and DexUI.Config.MiniUiSheen ~= false end
		if SheenBeam then SheenBeam.BackgroundColor3 = GlowCol end
		local StCol = GetStatusColor(StatusKind)
		StatusDot.BackgroundColor3 = StCol
		DotHalo.BackgroundColor3 = StCol
		DotHalo.Visible = DexUI.Config.MiniUiPulse ~= false
		HeaderDot.BackgroundColor3 = StCol
		local TileAlign = (DexUI.Config.MiniUiTextAlign == "Left") and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
		for Idx = 1, #Tiles do
			Tiles[Idx].Label.TextXAlignment = TileAlign
			Tiles[Idx].Value.TextXAlignment = TileAlign
		end
		if VfxActive() and DexUI.Config.MiniUiBorderFlow ~= false then
			RimStroke.Color = Color3.new(1, 1, 1)
			RimStroke.Thickness = 1.35
			RimStroke.Transparency = 0.1
			RimGrad.Enabled = true
			RimGrad.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, GlowCol),
				ColorSequenceKeypoint.new(0.3, MixBlue),
				ColorSequenceKeypoint.new(0.58, DexUI.Tone("Line2")),
				ColorSequenceKeypoint.new(0.84, DexUI.Tone("Line2")),
				ColorSequenceKeypoint.new(1, GlowCol),
			})
		else
			RimGrad.Enabled = false
			RimStroke.Color = DexUI.Tone("Line2")
			RimStroke.Thickness = 1
			RimStroke.Transparency = 0.25
		end
		for Idx = 2, 4 do
			if SegDivs[Idx] then SegDivs[Idx].BackgroundColor3 = DexUI.Tone("Line2") end
		end
		for Idx = 1, 4 do
			local Seg = SegLabels[Idx]
			local Data = SegmentData[Idx]
			Seg.FontFace = (Data and Data.Dim) and Th.FontRegular or Th.Font
			Seg.TextColor3 = (Data and Data.Color) or ((Data and Data.Dim) and Th.TextDim or Th.Text)
		end
		for Idx = 1, #Tiles do
			local Tile = Tiles[Idx]
			Tile.Frame.BackgroundColor3 = DexUI.Tone("Well")
			Tile.Stroke.Color = DexUI.Tone("Line2")
			Tile.Label.FontFace = Th.FontRegular
			Tile.Label.TextColor3 = Th.TextDim
			Tile.Value.FontFace = Th.Font
			Tile.Value.TextColor3 = Tile.CustomColor or Th.Text
		end
	end

	local NotifyVis
	NotifyVis = function()
		if OnVisChanged then pcall(OnVisChanged, IsVisible, IsExpanded) end
	end

	local SnapPillVisuals
	SnapPillVisuals = function(ShowAlpha)
		StatusDot.BackgroundTransparency = ShowAlpha
		DotHalo.BackgroundTransparency = (ShowAlpha >= 0.99) and 1 or 0.72
		for Idx = 1, 4 do
			SegLabels[Idx].TextTransparency = ShowAlpha
			if SegDivs[Idx] then SegDivs[Idx].BackgroundTransparency = (ShowAlpha >= 0.99) and 1 or 0.25 end
		end
		FallbackCompact.TextTransparency = ShowAlpha
	end

	local SnapCardVisuals
	SnapCardVisuals = function(Hidden)
		local BgT = Hidden and 1 or 0.25
		local StT = Hidden and 1 or 0.5
		local TxtT = Hidden and 1 or 0
		HeaderDot.BackgroundTransparency = TxtT
		TitleLbl.TextTransparency = TxtT
		TierLbl.TextTransparency = TxtT
		ChevronImg.ImageTransparency = TxtT
		Divider.Size = Hidden and UDim2.new(0, 0, 0, 1) or UDim2.new(1, 0, 0, 1)
		for Idx = 1, #Tiles do
			local Tile = Tiles[Idx]
			Tile.Frame.Position = Hidden and UDim2.fromOffset(0, 10) or UDim2.fromOffset(0, 0)
			Tile.Frame.BackgroundTransparency = BgT
			Tile.Stroke.Transparency = StT
			Tile.Label.TextTransparency = TxtT
			Tile.Value.TextTransparency = TxtT
		end
	end

	local ApplyLayout
	ApplyLayout = function(Animate)
		if IsDestroyed or not Wrap.Parent then return end
		local W, H, Radius, Ap, Pos, _, Ratio = ComputeGoal(IsExpanded)
		ApplyTextScale(Ratio)
		Wrap.AnchorPoint = Ap
		Wrap.Position = Pos

		if not Animate or not VfxActive() then
			AnimToken += 1
			Wrap.Size = UDim2.fromOffset(W, H)
			ShellCorner.CornerRadius = UDim.new(0, Radius)
			PillLayer.Visible = not IsExpanded
			CardLayer.Visible = IsExpanded
			SnapPillVisuals(IsExpanded and 1 or 0)
			SnapCardVisuals(not IsExpanded)
			NotifyVis()
			return
		end

		AnimToken += 1
		local MyToken = AnimToken

		if IsExpanded then
			-- Modern morph upward + sheen flash + divider wipe + staggered tile wave
			SnapPillVisuals(1)
			PillLayer.Visible = false
			CardLayer.Visible = true
			SnapCardVisuals(true)
			Core.Tween(Wrap, { Size = UDim2.fromOffset(W, H) }, 0.3, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)
			Core.Tween(ShellCorner, { CornerRadius = UDim.new(0, Radius) }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

			RevealFlash.Position = UDim2.new(-0.38, 0, 0.5, 0)
			RevealFlash.Visible = true
			Core.Tween(RevealFlash, { Position = UDim2.new(1.38, 0, 0.5, 0) }, 0.44, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			Core.SafeDelay(0.46, function()
				if AnimToken == MyToken and RevealFlash.Parent then RevealFlash.Visible = false end
			end)

			Core.SafeDelay(0.05, function()
				if AnimToken ~= MyToken or IsDestroyed or not Wrap.Parent then return end
				Core.Tween(HeaderDot, { BackgroundTransparency = 0 }, 0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				Core.Tween(TitleLbl, { TextTransparency = 0 }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				Core.Tween(TierLbl, { TextTransparency = 0 }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				Core.Tween(ChevronImg, { ImageTransparency = 0 }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				Core.Tween(Divider, { Size = UDim2.new(1, 0, 0, 1) }, 0.28, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)
			end)

			for Idx = 1, #Tiles do
				local Tile = Tiles[Idx]
				local DelaySec = 0.06 + (Idx - 1) * 0.028
				Core.SafeDelay(DelaySec, function()
					if AnimToken ~= MyToken or IsDestroyed or not Wrap.Parent then return end
					Core.Tween(Tile.Frame, { Position = UDim2.fromOffset(0, 0), BackgroundTransparency = 0.25 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					Core.Tween(Tile.Stroke, { Transparency = 0.5 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					Core.Tween(Tile.Label, { TextTransparency = 0 }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					Core.Tween(Tile.Value, { TextTransparency = 0 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				end)
			end
		else
			-- Crisp collapse: quick content fade -> morph smoothly into pill -> fade segments in
			for Idx = 1, #Tiles do
				local Tile = Tiles[Idx]
				Core.Tween(Tile.Frame, { Position = UDim2.fromOffset(0, 6), BackgroundTransparency = 1 }, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				Core.Tween(Tile.Stroke, { Transparency = 1 }, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				Core.Tween(Tile.Label, { TextTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				Core.Tween(Tile.Value, { TextTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
			Core.Tween(HeaderDot, { BackgroundTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Core.Tween(TitleLbl, { TextTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Core.Tween(TierLbl, { TextTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Core.Tween(ChevronImg, { ImageTransparency = 1 }, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Core.Tween(Divider, { Size = UDim2.new(0, 0, 0, 1) }, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Core.Tween(Wrap, { Size = UDim2.fromOffset(W, H) }, 0.24, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out)
			Core.Tween(ShellCorner, { CornerRadius = UDim.new(0, Radius) }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			Core.SafeDelay(0.11, function()
				if AnimToken ~= MyToken or IsDestroyed or not Wrap.Parent then return end
				CardLayer.Visible = false
				PillLayer.Visible = true
				SnapPillVisuals(1)
				Core.Tween(StatusDot, { BackgroundTransparency = 0 }, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				Core.Tween(DotHalo, { BackgroundTransparency = 0.72 }, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				for Idx = 1, 4 do
					Core.Tween(SegLabels[Idx], { TextTransparency = 0 }, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					if SegDivs[Idx] then
						Core.Tween(SegDivs[Idx], { BackgroundTransparency = 0.25 }, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					end
				end
				Core.Tween(FallbackCompact, { TextTransparency = 0 }, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			end)
		end
		NotifyVis()
	end

	local FollowAnchorNow
	FollowAnchorNow = function()
		if IsDestroyed or not Wrap.Parent then return end
		local W, H, Radius, Ap, Pos, _, Ratio = ComputeGoal(IsExpanded)
		ApplyTextScale(Ratio)
		Wrap.AnchorPoint = Ap
		Wrap.Position = Pos
		Wrap.Size = UDim2.fromOffset(W, H)
		ShellCorner.CornerRadius = UDim.new(0, Radius)
		NotifyVis()
	end

	local BindAnchorGui
	BindAnchorGui = function(Target)
		for Idx = #AnchorConns, 1, -1 do
			pcall(function() AnchorConns[Idx]:Disconnect() end)
			AnchorConns[Idx] = nil
		end
		AnchorGui = (typeof(Target) == "Instance" and Target:IsA("GuiObject")) and Target or nil
		if not AnchorGui then return end
		AnchorConns[#AnchorConns + 1] = AnchorGui:GetPropertyChangedSignal("AbsolutePosition"):Connect(Core.SafeSignalFn(FollowAnchorNow))
		AnchorConns[#AnchorConns + 1] = AnchorGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(FollowAnchorNow))
		AnchorConns[#AnchorConns + 1] = AnchorGui:GetPropertyChangedSignal("Visible"):Connect(Core.SafeSignalFn(FollowAnchorNow))
	end
	if AnchorGui then BindAnchorGui(AnchorGui) end

	local AnimConn = nil
	local AnimClock = 0
	local SyncAnimLoop
	SyncAnimLoop = function()
		local ShouldRun = IsVisible and not IsDestroyed and Wrap.Parent ~= nil
		if ShouldRun and not AnimConn then
			local AnimAccum, LastRot, LastAlpha = 0, -999, -1
			local AnimStep = IsMobileDevice and (1 / 14) or (1 / 20)
			local LastHaloSz = -1
			AnimConn = RunService.Heartbeat:Connect(Core.SafeSignalFn(function(Dt)
				if IsDestroyed or not Wrap.Parent or not IsVisible then
					if AnimConn then
						AnimConn:Disconnect()
						AnimConn = nil
					end
					return
				end
				if not VfxActive() then return end
				local DoFlow = DexUI.Config.MiniUiBorderFlow ~= false and (PillLayer.Visible or CardLayer.Visible)
				local DoPulse = DexUI.Config.MiniUiPulse ~= false and PillLayer.Visible
				if not DoFlow and not DoPulse then return end
				AnimAccum += Dt
				if AnimAccum < AnimStep then return end
				local StepDt = AnimAccum
				AnimAccum = 0
				AnimClock += StepDt
				if DoFlow then
					local Rot = math.floor(((AnimClock * 48) % 360) * 2) * 0.5
					if Rot ~= LastRot then
						LastRot = Rot
						RimGrad.Rotation = Rot
					end
				end
				if DoPulse then
					local Pulse = (math.sin(AnimClock * 2.6) + 1) * 0.5
					local Sz = math.floor(10 + Pulse * 5 + 0.5)
					if Sz ~= LastHaloSz then
						LastHaloSz = Sz
						DotHalo.Size = UDim2.fromOffset(Sz, Sz)
					end
					local Alpha = 0.65 + Pulse * 0.28
					if math.abs(Alpha - LastAlpha) >= 0.015 then
						LastAlpha = Alpha
						DotHalo.BackgroundTransparency = Alpha
					end
				end
			end))
		elseif not ShouldRun and AnimConn then
			AnimConn:Disconnect()
			AnimConn = nil
		end
	end

	Jan:Add(Shell.Activated:Connect(Core.SafeSignalFn(function()
		IsExpanded = not IsExpanded
		ApplyLayout(true)
	end)))

	if DexUI.ThemeChanged and type(DexUI.ThemeChanged.Connect) == "function" then
		Jan:Add(DexUI.ThemeChanged:Connect(Core.SafeSignalFn(ApplyTheme)))
	end
	if workspace.CurrentCamera then
		Jan:Add(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(Core.SafeSignalFn(function()
			if not IsDestroyed and Wrap.Parent then FollowAnchorNow() end
		end)))
	end

	local Handle
	Handle = {
		Instance = Wrap,
		Gui = Wrap,
		SetAnchorGui = function(_, Target)
			BindAnchorGui(Target)
			FollowAnchorNow()
		end,
		SetVisible = function(_, Vis)
			if IsDestroyed or not Wrap.Parent then return end
			IsVisible = Vis == true
			if IsVisible then
				ApplyTheme()
				ApplyLayout(false)
				Wrap.Visible = true
				WrapScale.Scale = 0.9
				Core.Tween(WrapScale, { Scale = 1 }, 0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				SyncAnimLoop()
			else
				SyncAnimLoop()
				Core.Tween(WrapScale, { Scale = 0.9 }, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				Core.SafeDelay(0.15, function()
					if not IsVisible and not IsDestroyed and Wrap.Parent then
						Wrap.Visible = false
					end
				end)
				NotifyVis()
			end
		end,
		SetExpanded = function(_, Exp)
			if IsDestroyed or not Wrap.Parent then return end
			local NextExp = Exp == true
			if NextExp ~= IsExpanded then
				IsExpanded = NextExp
				ApplyLayout(true)
			end
		end,
		SetTitle = function(_, Txt)
			local S = tostring(Txt or "")
			if TitleLbl.Text ~= S then TitleLbl.Text = S end
		end,
		SetSegments = function(_, List)
			if type(List) ~= "table" then return end
			FallbackCompact.Visible = false
			local Th = DexUI.Theme
			for Idx = 1, 4 do
				local Seg = SegLabels[Idx]
				local Div = SegDivs[Idx]
				local Row = List[Idx]
				if type(Row) == "table" and tostring(Row.Text or "") ~= "" then
					SegmentData[Idx] = Row
					local S = tostring(Row.Text)
					if Seg.Text ~= S then Seg.Text = S end
					Seg.FontFace = Row.Dim and Th.FontRegular or Th.Font
					Seg.TextColor3 = Row.Color or (Row.Dim and Th.TextDim or Th.Text)
					Seg.Visible = true
					if Div then Div.Visible = true end
				else
					SegmentData[Idx] = nil
					Seg.Visible = false
					if Div then Div.Visible = false end
				end
			end
		end,
		SetCompact = function(_, Txt)
			local S = tostring(Txt or "")
			FallbackCompact.Text = S
			FallbackCompact.Visible = true
			for Idx = 1, 4 do
				SegLabels[Idx].Visible = false
				if SegDivs[Idx] then SegDivs[Idx].Visible = false end
			end
		end,
		SetText = function(_, Txt)
			Handle:SetCompact(Txt)
		end,
		SetBadge = function(_, Txt)
			local S = tostring(Txt or "")
			if TierLbl.Text ~= S then TierLbl.Text = S end
		end,
		SetUptime = function(_, Txt)
			local S = tostring(Txt or "")
			if TierLbl.Text ~= S then TierLbl.Text = S end
		end,
		SetStatus = function(_, Kind)
			StatusKind = tostring(Kind or "info")
			local StCol = GetStatusColor(StatusKind)
			StatusDot.BackgroundColor3 = StCol
			DotHalo.BackgroundColor3 = StCol
			HeaderDot.BackgroundColor3 = StCol
		end,
		SetFooter = function() end,
		SetGameIcon = function() end,
		SetItems = function(_, List)
			if type(List) ~= "table" then return end
			for Idx = 1, #Tiles do
				local Tile = Tiles[Idx]
				local Row = List[Idx]
				if type(Row) == "table" then
					local L = tostring(Row.Label or "-")
					local V = tostring(Row.Value or "-")
					if Tile.Label.Text ~= L then Tile.Label.Text = L end
					if Tile.Value.Text ~= V then Tile.Value.Text = V end
					Tile.CustomColor = Row.Color
					Tile.Value.TextColor3 = Row.Color or DexUI.Theme.Text
					Tile.Slot.Visible = true
				else
					Tile.Slot.Visible = false
				end
			end
		end,
		IsExpanded = function()
			return IsExpanded
		end,
		IsVisible = function()
			return IsVisible
		end,
		ApplyConfig = function()
			if IsDestroyed or not Wrap.Parent then return end
			ApplyTheme()
			FollowAnchorNow()
		end,
		IsDockedToWindow = function()
			return IsAnchoredOpen()
		end,
		GetBottomOffset = function()
			if not IsVisible or IsAnchoredOpen() then return 0 end
			local _, H, _, _, Pos = ComputeGoal(IsExpanded)
			return Pos.Y.Offset + H
		end,
		Destroy = function()
			if IsDestroyed then return end
			IsDestroyed = true
			AnimToken += 1
			for Idx = #AnchorConns, 1, -1 do
				pcall(function() AnchorConns[Idx]:Disconnect() end)
				AnchorConns[Idx] = nil
			end
			if AnimConn then
				AnimConn:Disconnect()
				AnimConn = nil
			end
			DexUI._DynamicIslands[Handle] = nil
			Jan:Destroy()
			if OnVisChanged then pcall(OnVisChanged, false, false) end
		end,
	}

	DexUI._DynamicIslands[Handle] = true
	if type(Opts.Items) == "table" then Handle:SetItems(Opts.Items) end
	ApplyTheme()
	ApplyTextScale(InitRatio)
	if IsVisible then SyncAnimLoop() end
	return Handle
end
DexUI.CreateStatusBar = DexUI.CreateDynamicIsland

local DOCK_ICON_SIZE = 28
local DOCK_HEIGHT = 34

function Window:AddDockButton(opts)
	opts = opts or {}
	local jan = self._janitor
	local margin = DexUI.Theme.Margin

	if not self._dock then
		local shrunkSize = UDim2.new(0, self._tabWidth or 130, 1, -(58 + margin + DOCK_HEIGHT + 10))
		self._tabBar.Size = shrunkSize
		self._tabIndicatorLayer.Size = UDim2.new(0, (self._tabWidth or 130) + 6, 1, -(52 + margin + DOCK_HEIGHT + 10))

		local dock = Instance.new("Frame")
		dock.Name = "Dock"
		dock.BackgroundTransparency = 1
		dock.AnchorPoint = Vector2.new(0, 1)
		dock.Position = UDim2.new(0, margin, 1, -margin)
		dock.Size = UDim2.new(0, self._tabWidth or 130, 0, DOCK_HEIGHT)
		dock.ZIndex = Z.Content
		dock.Parent = self._gui

		local dockLayout = Instance.new("UIListLayout")
		dockLayout.FillDirection = Enum.FillDirection.Horizontal
		dockLayout.Padding = UDim.new(0, 6)
		dockLayout.SortOrder = Enum.SortOrder.LayoutOrder
		dockLayout.Parent = dock

		self._dock = dock
	end

	local btn = Instance.new("TextButton")
	btn.Name = opts.Name or "DockButton"
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.BackgroundTransparency = 0.95
	btn.BorderSizePixel = 0
	btn.Size = UDim2.fromOffset(DOCK_ICON_SIZE, DOCK_ICON_SIZE)
	btn.LayoutOrder = #self._dock:GetChildren()
	btn.ZIndex = Z.Content + 1
	btn.Parent = self._dock
	Core.Corner(btn, 8)

	local icon = Instance.new("ImageLabel")
	icon.BackgroundTransparency = 1
	icon.Image = opts.Icon and Core.ResolveIcon(opts.Icon) or ""
	icon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(icon, "TextDim")
	icon.Size = UDim2.fromOffset(15, 15)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.ZIndex = Z.Content + 2
	icon.Parent = btn

	local active = false

	jan:Add(btn.MouseEnter:Connect(Core.SafeSignalFn(function()
		if active then
			return
		end
		Core.Tween(btn, { BackgroundTransparency = 0.85 }, 0.12)
		Core.Tween(icon, { ImageColor3 = DexUI.Theme.Text }, 0.12)
	end)))
	jan:Add(btn.MouseLeave:Connect(Core.SafeSignalFn(function()
		if active then
			return
		end
		Core.Tween(btn, { BackgroundTransparency = 0.95 }, 0.12)
		Core.Tween(icon, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
	end)))
	jan:Add(btn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if opts.Callback then
			Core.SafeSpawn(opts.Callback)
		end
	end)))

	return {
		Instance = btn,
		Icon = icon,
		SetActive = function(_, isActive)
			active = isActive and true or false
			Core.Tween(btn, { BackgroundTransparency = active and 0.8 or 0.95 }, 0.12)
			Core.Tween(icon, { ImageColor3 = active and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.12)
		end,
	}
end

function Window:AddPanelTab(opts)
	local Fn = {}
	opts = opts or {}
	local self_ = self
	local tabObj = self:AddTab({
		Name = opts.Name,
		Icon = opts.Icon,
		Hidden = opts.Hidden ~= false,
	})

	tabObj._page.Visible = opts.UseElements == true
	local staleEmptyState = tabObj._group:FindFirstChild("EmptyState")
	if staleEmptyState then
		staleEmptyState.Visible = false
	end

	if opts.OnToggle then
		table.insert(self._tabChangeListeners, function(selected)
			Core.SafeSpawn(opts.OnToggle, selected == tabObj)
		end)
	end

	local lastRealTab = nil
	function Fn.openPanel()
		if self_._currentTab == tabObj then
			return
		end
		if self_._currentTab and not self_._currentTab.Hidden then
			lastRealTab = self_._currentTab
		end
		tabObj._select()
	end
	function Fn.closePanel()
		if self_._currentTab ~= tabObj then
			return
		end
		if lastRealTab and not lastRealTab.Hidden then
			lastRealTab._select()
		else
			self_:SelectTab(1)
		end
	end

	return {
		Instance = tabObj._group,
		Tab = tabObj,
		Open = Fn.openPanel,
		Close = Fn.closePanel,
		Toggle = function()
			if self_._currentTab == tabObj then
				Fn.closePanel()
			else
				Fn.openPanel()
			end
		end,
		IsOpen = function()
			return self_._currentTab == tabObj
		end,
	}
end

do
	local Fn = {}

	function Fn.Label(parent, text, size, role, order, bold)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.FontFace = bold and DexUI.Theme.Font or DexUI.Theme.FontRegular
		label.Text = text
		label.TextColor3 = DexUI.Theme[role]
		Core.Role(label, role)
		label.TextSize = size
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.AutomaticSize = Enum.AutomaticSize.Y
		label.Size = UDim2.new(1, 0, 0, size + 3)
		label.LayoutOrder = order
		label.ZIndex = Z.Content + 4
		label:SetAttribute("DexUINoTranslate", true)
		label.Parent = parent
		return label
	end

	function Fn.Icon(parent, icon, size, role)
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Image = Core.ResolveIcon(icon)
		img.ImageColor3 = DexUI.Theme[role]
		Core.Role(img, role)
		img.Size = UDim2.fromOffset(size, size)
		img.ZIndex = Z.Content + 4
		img.Parent = parent
		return img
	end

	function Fn.Row(parent, order)
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.AutomaticSize = Enum.AutomaticSize.Y
		row.Size = UDim2.new(1, 0, 0, 20)
		row.LayoutOrder = order
		row.ZIndex = Z.Content + 3
		row.Parent = parent
		return row
	end

	function Fn.Indent(row, left, right)
		local hold = Instance.new("Frame")
		hold.BackgroundTransparency = 1
		hold.AutomaticSize = Enum.AutomaticSize.Y
		hold.Position = UDim2.fromOffset(left, 0)
		hold.Size = UDim2.new(1, -left - (right or 0), 0, 20)
		hold.ZIndex = Z.Content + 3
		hold.Parent = row
		return hold
	end

	function Fn.Steps(value)
		if type(value) == "table" then
			return value
		end
		local list = {}
		for part in string.gmatch(tostring(value or "") .. " ", "(.-[%.!?])%s+") do
			table.insert(list, part)
		end
		if #list == 0 and tostring(value or "") ~= "" then
			table.insert(list, tostring(value))
		end
		return list
	end

	function Fn.Fill(body, data)
		for _, child in body:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local order = 1
		local head = Fn.Row(body, order)
		local left = 0
		if data.Icon then
			Fn.Icon(head, data.Icon, 18, "Accent").Position = UDim2.fromOffset(0, 1)
			left = 28
		end
		Fn.Label(Fn.Indent(head, left), tostring(data.Title or "Guide"), 17, "Text", 1, true)
		if data.Subtitle and data.Subtitle ~= "" then
			order += 1
			Fn.Label(body, tostring(data.Subtitle), 13, "TextDim", order)
		end
		for _, group in data.Groups or {} do
			local steps = Fn.Steps(group.Steps or group.Text)
			if #steps > 0 then
				order += 1
				local gap = Fn.Row(body, order)
				gap.AutomaticSize = Enum.AutomaticSize.None
				gap.Size = UDim2.new(1, 0, 0, 4)
				order += 1
				local titleRow = Fn.Row(body, order)
				Fn.Icon(titleRow, group.Icon or "user", 15, "TextDim").Position = UDim2.fromOffset(2, 1)
				Fn.Label(Fn.Indent(titleRow, 28), tostring(group.Title or ""), 14, "Text", 1, true)
				for index, step in steps do
					order += 1
					local row = Fn.Row(body, order)
					if #steps > 1 then
						local dot = Instance.new("TextLabel")
						dot.BackgroundColor3 = DexUI.Theme.Accent
						dot.BackgroundTransparency = 0.82
						dot.BorderSizePixel = 0
						dot.FontFace = DexUI.Theme.Font
						dot.Text = tostring(index)
						dot.TextColor3 = DexUI.Theme.Text
						dot.TextSize = 11
						dot.Size = UDim2.fromOffset(18, 18)
						dot.ZIndex = Z.Content + 4
						dot.Parent = row
						Core.Corner(dot, 999)
					end
					Fn.Label(Fn.Indent(row, 28), tostring(step), 13, "TextDim", 1)
				end
			end
		end
		local tips = Fn.Steps(data.Tips)
		if #tips > 0 then
			order += 1
			local line = Instance.new("Frame")
			line.BackgroundColor3 = DexUI.Theme.TextDim
			line.BackgroundTransparency = 0.82
			line.BorderSizePixel = 0
			line.Size = UDim2.new(1, 0, 0, 1)
			line.LayoutOrder = order
			line.ZIndex = Z.Content + 3
			line.Parent = body
			for index, tip in tips do
				order += 1
				local row = Fn.Row(body, order)
				if index == 1 then
					Fn.Icon(row, "lightbulb", 15, "Accent").Position = UDim2.fromOffset(2, 1)
				end
				Fn.Label(Fn.Indent(row, 28), tostring(tip), 13, "TextDim", 1)
			end
		end
	end

	function Fn.Scroll(parent, padX)
		local scroll = Instance.new("ScrollingFrame")
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.ScrollingDirection = Enum.ScrollingDirection.Y
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		scroll.ZIndex = Z.Content + 1
		scroll.Parent = parent
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 18)
		pad.PaddingLeft = UDim.new(0, padX)
		pad.PaddingRight = UDim.new(0, padX)
		pad.Parent = scroll
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 8)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = scroll
		Core.AddScrollbar(scroll)
		return scroll, layout
	end

	function Fn.IconButton(parent, icon, onClick)
		local btn = Instance.new("TextButton")
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.BackgroundTransparency = 1
		btn.Size = UDim2.fromOffset(28, 28)
		btn.ZIndex = Z.Content + 3
		btn.Parent = parent
		local img = Fn.Icon(btn, icon, 14, "TextDim")
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		btn.MouseEnter:Connect(Core.SafeSignalFn(function()
			img.ImageColor3 = DexUI.Theme.Text
			Core.Role(img, "Text")
		end))
		btn.MouseLeave:Connect(Core.SafeSignalFn(function()
			img.ImageColor3 = DexUI.Theme.TextDim
			Core.Role(img, "TextDim")
		end))
		btn.MouseButton1Click:Connect(Core.SafeSignalFn(onClick))
		return btn
	end

	function Fn.Hay(guide)
		local parts = { guide.Title, guide.Accounts }
		for _, key in { "Main", "Help", "Tips" } do
			table.insert(parts, table.concat(Fn.Steps(guide[key]), " "))
		end
		return string.lower(table.concat(parts, " "))
	end

	function Window:AddGuidePanel(opts)
		opts = type(opts) == "table" and opts or {}
		local HEADER_H, SIDE_W, NARROW = 44, 178, 430
		local guides = type(opts.Guides) == "table" and opts.Guides or {}
		local labels = {}
		local picked, reading, rows, query = nil, false, {}, ""
		local base = {
			Search = "Search guides",
			Main = "Main account",
			Help = "Helper accounts",
			Multi = "Multi",
			Solo = "Solo",
			Empty = "No guide matches",
			Pick = "Pick a guide to read its steps",
		}
		local panel = self:AddPanelTab({ Name = opts.Name or "Guides", Icon = opts.Icon or "book-open" })
		local root = panel.Instance
		local Ui = {}

		local header = Instance.new("Frame")
		header.BackgroundTransparency = 1
		header.Size = UDim2.new(1, 0, 0, HEADER_H)
		header.ZIndex = Z.Content + 2
		header.Parent = root

		local back = Fn.IconButton(header, "arrow-left", function()
			reading = false
			Ui.Relayout()
		end)
		back.Position = UDim2.fromOffset(6, 8)

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.FontFace = DexUI.Theme.Font
		title.TextColor3 = DexUI.Theme.Text
		Core.Role(title, "Text")
		title.TextSize = 15
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.ZIndex = Z.Content + 3
		title:SetAttribute("DexUINoTranslate", true)
		title.Parent = header

		local close = Fn.IconButton(header, "x", function()
			panel.Close()
		end)
		close.AnchorPoint = Vector2.new(1, 0)
		close.Position = UDim2.new(1, -8, 0, 8)

		local side = Instance.new("Frame")
		side.BackgroundTransparency = 1
		side.Position = UDim2.fromOffset(0, HEADER_H)
		side.ZIndex = Z.Content + 1
		side.Parent = root

		local field = Instance.new("Frame")
		field.BackgroundColor3 = DexUI.Theme.Background
		Core.Role(field, "Background")
		field.BackgroundTransparency = 0.35
		field.BorderSizePixel = 0
		field.Position = UDim2.fromOffset(12, 0)
		field.Size = UDim2.new(1, -20, 0, 32)
		field.ZIndex = Z.Content + 2
		field.Parent = side
		Core.Corner(field, 8)
		Core.Stroke(field, Color3.new(1, 1, 1), 1, 0.88)
		Fn.Icon(field, "search", 13, "TextDim").Position = UDim2.fromOffset(9, 9)

		local box = Instance.new("TextBox")
		box.BackgroundTransparency = 1
		box.ClearTextOnFocus = false
		box.FontFace = DexUI.Theme.FontRegular
		box.Text = ""
		box.TextColor3 = DexUI.Theme.Text
		Core.Role(box, "Text")
		box.PlaceholderColor3 = DexUI.Theme.TextDim
		box.TextSize = 13
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.ClipsDescendants = true
		box.Position = UDim2.fromOffset(29, 0)
		box.Size = UDim2.new(1, -36, 1, 0)
		box.ZIndex = Z.Content + 3
		box:SetAttribute("DexUINoTranslate", true)
		box.Parent = field

		local list, listLayout = Fn.Scroll(side, 8)
		list.Position = UDim2.fromOffset(4, 40)
		list.Size = UDim2.new(1, -4, 1, -40)
		listLayout.Padding = UDim.new(0, 2)

		local line = Instance.new("Frame")
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.BackgroundTransparency = 0.92
		line.BorderSizePixel = 0
		line.Position = UDim2.fromOffset(SIDE_W, HEADER_H)
		line.Size = UDim2.new(0, 1, 1, -HEADER_H - 12)
		line.ZIndex = Z.Content + 1
		line.Parent = root

		local pane = Fn.Scroll(root, 18)
		local body = Instance.new("Frame")
		body.BackgroundTransparency = 1
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.Size = UDim2.new(1, 0, 0, 20)
		body.ZIndex = Z.Content + 2
		body.Parent = pane
		local bodyLayout = Instance.new("UIListLayout")
		bodyLayout.Padding = UDim.new(0, 9)
		bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
		bodyLayout.Parent = body
		Core.RegisterWheelSurface(root)

		function Ui.Find(key)
			for _, guide in guides do
				if guide.Key == key then
					return guide
				end
			end
			return nil
		end

		function Ui.Relayout()
			local wide = root.AbsoluteSize.X / math.max(Core.GetUIScale() or 1, 0.1) >= NARROW
			local showSide, showPane = wide or not reading, wide or reading
			side.Visible, pane.Visible, line.Visible, back.Visible = showSide, showPane, wide, showPane and not wide
			side.Size = UDim2.new(wide and 0 or 1, wide and SIDE_W or 0, 1, -HEADER_H)
			pane.Position = UDim2.fromOffset(wide and SIDE_W + 1 or 0, HEADER_H)
			pane.Size = UDim2.new(1, wide and -SIDE_W - 1 or 0, 1, -HEADER_H)
			title.Position = UDim2.fromOffset(back.Visible and 40 or 16, 0)
			title.Size = UDim2.new(1, -90, 1, 0)
		end

		function Ui.Paint()
			for key, row in rows do
				local on = key == picked
				row.BackgroundTransparency = on and 0.86 or 1
				row.Title.TextColor3 = on and DexUI.Theme.Text or DexUI.Theme.TextDim
				Core.Role(row.Title, on and "Text" or "TextDim")
			end
		end

		function Ui.Read(resetScroll)
			local guide = Ui.Find(picked)
			if guide then
				Fn.Fill(body, {
					Title = guide.Title,
					Subtitle = guide.Accounts,
					Icon = guide.Icon,
					Groups = {
						{ Title = labels.Main, Icon = "crown", Steps = guide.Main },
						{ Title = labels.Help, Icon = "users", Steps = guide.Help },
					},
					Tips = guide.Tips,
				})
			else
				Fn.Fill(body, { Title = opts.Name or "Guides", Subtitle = labels.Pick })
			end
			if resetScroll then
				pane.CanvasPosition = Vector2.zero
			end
			Ui.Paint()
		end

		function Ui.Choose(key)
			picked, reading = key, true
			Ui.Read(true)
			Ui.Relayout()
			if opts.OnTopic then
				Core.SafeSpawn(opts.OnTopic, key)
			end
		end

		function Ui.Row(guide, order)
			local row = Instance.new("TextButton")
			row.Name = tostring(guide.Key)
			row.Text = ""
			row.AutoButtonColor = false
			row.AutomaticSize = Enum.AutomaticSize.Y
			row.BackgroundColor3 = DexUI.Theme.Accent
			Core.Role(row, "Accent")
			row.BackgroundTransparency = 1
			row.BorderSizePixel = 0
			row.LayoutOrder = order
			row.Size = UDim2.new(1, 0, 0, 34)
			row.ZIndex = Z.Content + 2
			row.Parent = list
			Core.Corner(row, 8)
			local pad = Instance.new("UIPadding")
			pad.PaddingTop = UDim.new(0, 7)
			pad.PaddingBottom = UDim.new(0, 7)
			pad.PaddingLeft = UDim.new(0, 8)
			pad.PaddingRight = UDim.new(0, 8)
			pad.Parent = row
			local layout = Instance.new("UIListLayout")
			layout.Padding = UDim.new(0, 2)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			layout.Parent = row
			Fn.Label(row, tostring(guide.Title or guide.Key), 13, "TextDim", 1, true).Name = "Title"
			if guide.Accounts and guide.Accounts ~= "" then
				Fn.Label(row, tostring(guide.Accounts), 12, "TextDim", 2).TextTransparency = 0.25
			end
			row.MouseEnter:Connect(Core.SafeSignalFn(function()
				if picked ~= guide.Key then
					row.BackgroundTransparency = 0.94
				end
			end))
			row.MouseLeave:Connect(Core.SafeSignalFn(Ui.Paint))
			row.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				Ui.Choose(guide.Key)
			end))
			rows[guide.Key] = row
		end

		function Ui.List()
			table.clear(rows)
			for _, child in list:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			local order = 0
			for _, solo in { false, true } do
				local shown = false
				for _, guide in guides do
					if (guide.Solo == true) == solo and (query == "" or string.find(Fn.Hay(guide), query, 1, true)) then
						if not shown then
							shown = true
							order += 1
							local hold = Fn.Row(list, order)
							hold.AutomaticSize = Enum.AutomaticSize.None
							hold.Size = UDim2.new(1, 0, 0, order == 1 and 22 or 30)
							local text = Fn.Label(hold, solo and labels.Solo or labels.Multi, 12, "Accent", 1, true)
							text.AnchorPoint = Vector2.new(0, 1)
							text.Position = UDim2.new(0, 8, 1, -3)
						end
						order += 1
						Ui.Row(guide, order)
					end
				end
			end
			if order == 0 then
				local text = Fn.Label(list, labels.Empty, 13, "TextDim", 1)
				text.TextXAlignment = Enum.TextXAlignment.Center
			end
			Ui.Paint()
		end

		function Ui.Set(newGuides, newLabels)
			guides = type(newGuides) == "table" and newGuides or guides
			for key, text in base do
				labels[key] = type(newLabels) == "table" and newLabels[key] or labels[key] or text
			end
			title.Text = type(newLabels) == "table" and newLabels.Name or opts.Name or "Guides"
			box.PlaceholderText = labels.Search
			Ui.List()
			Ui.Read(false)
		end

		box:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
			local now = string.lower(string.match(box.Text, "^%s*(.-)%s*$") or "")
			if now ~= query then
				query = now
				Ui.List()
			end
		end))
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
			Ui.Relayout()
		end))
		Ui.Set(guides, opts.Labels)
		Ui.Relayout()

		return {
			Instance = root,
			Tab = panel.Tab,
			Close = panel.Close,
			IsOpen = panel.IsOpen,
			SetGuides = Ui.Set,
			Open = function(key)
				if key ~= nil and Ui.Find(key) then
					box.Text = ""
					Ui.Choose(key)
				end
				panel.Open()
				Ui.Relayout()
			end,
		}
	end
end

local DEFAULT_CREDIT_IMAGE = "Lucide:sparkles"
local AVATAR_SIZE = 44

function Window:AddDefaultCreditsPanel(opts)
	opts = opts or {}
	local jan = self._janitor
	local dockBtn
	local panelTitle = opts.Title or "Credits"
	local panel = self:AddPanelTab({
		Name = opts.Name or panelTitle,
		Icon = opts.Icon or "Lucide:heart-handshake",
		OnToggle = function(isOpen)
			if dockBtn then
				dockBtn:SetActive(isOpen)
			end
		end,
	})

	local CREDITS = opts.Credits
	if type(CREDITS) ~= "table" or #CREDITS == 0 then
		CREDITS = {
			{
				Name = "Dex UI",
				Role = "Author",
				Text = "Modern Fluent-inspired Luau UI Library",
				Image = DEFAULT_CREDIT_IMAGE,
			},
		}
	end

	local HEADER_H = 44

	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, HEADER_H)
	header.ZIndex = Z.Content + 1
	header.Parent = panel.Instance

	local headerPad = Instance.new("UIPadding")
	headerPad.PaddingLeft = UDim.new(0, 14)
	headerPad.PaddingRight = UDim.new(0, 8)
	headerPad.Parent = header

	local titleRow = Instance.new("Frame")
	titleRow.BackgroundTransparency = 1
	titleRow.Size = UDim2.new(1, -40, 1, 0)
	titleRow.ZIndex = Z.Content + 2
	titleRow.Parent = header

	local titleLayout = Instance.new("UIListLayout")
	titleLayout.FillDirection = Enum.FillDirection.Horizontal
	titleLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	titleLayout.Padding = UDim.new(0, 7)
	titleLayout.Parent = titleRow

	local titleIcon = Instance.new("ImageLabel")
	titleIcon.BackgroundTransparency = 1
	titleIcon.Image = Core.ResolveIcon(opts.Icon or "heart-handshake")
	titleIcon.ImageColor3 = DexUI.Theme.Text
	Core.Role(titleIcon, "Text")
	titleIcon.Size = UDim2.fromOffset(14, 14)
	titleIcon.LayoutOrder = 1
	titleIcon.ZIndex = Z.Content + 3
	titleIcon.Parent = titleRow

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = panelTitle
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.AutomaticSize = Enum.AutomaticSize.X
	titleLabel.Size = UDim2.fromOffset(0, 14)
	titleLabel.LayoutOrder = 2
	titleLabel.ZIndex = Z.Content + 3
	titleLabel.Parent = titleRow

	local closeBtn = Instance.new("TextButton")
	closeBtn.Text = ""
	closeBtn.AutoButtonColor = false
	closeBtn.BackgroundColor3 = Color3.new(1, 1, 1)
	closeBtn.BackgroundTransparency = 1
	closeBtn.BorderSizePixel = 0
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, 0, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(26, 26)
	closeBtn.ZIndex = Z.Content + 2
	closeBtn.Parent = header

	local closeIcon = Instance.new("ImageLabel")
	closeIcon.BackgroundTransparency = 1
	closeIcon.Image = Core.ResolveIcon("x")
	closeIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(closeIcon, "TextDim")
	closeIcon.Size = UDim2.fromOffset(13, 13)
	closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIcon.Position = UDim2.fromScale(0.5, 0.5)
	closeIcon.ZIndex = Z.Content + 3
	closeIcon.Parent = closeBtn

	closeBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
		closeIcon.ImageColor3 = DexUI.Theme.Text
		Core.Role(closeIcon, "Text")
	end))
	closeBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
		closeIcon.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(closeIcon, "TextDim")
	end))
	closeBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		panel.Close()
	end))

	local divider = Instance.new("Frame")
	divider.BackgroundColor3 = Color3.new(1, 1, 1)
	divider.BackgroundTransparency = 0.94
	divider.BorderSizePixel = 0
	divider.Position = UDim2.fromOffset(0, HEADER_H)
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.ZIndex = Z.Content + 1
	divider.Parent = panel.Instance

	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, HEADER_H + 1)
	scroll.Size = UDim2.new(1, 0, 1, -(HEADER_H + 1))
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.ZIndex = Z.Content + 1
	scroll.Parent = panel.Instance

	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingTop = UDim.new(0, 12)
	scrollPad.PaddingBottom = UDim.new(0, 12)
	scrollPad.PaddingLeft = UDim.new(0, 14)
	scrollPad.PaddingRight = UDim.new(0, 14)
	scrollPad.Parent = scroll

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = scroll

	Core.RegisterWheelSurface(panel.Instance)
	Core.AddScrollbar(scroll)
	Core.AddContentScrollThumb(scroll, listLayout, panel.Instance, jan)

	for i, credit in CREDITS do
		local row = Instance.new("Frame")
		row.Name = credit.Name or ("Credit" .. i)
		row.BackgroundColor3 = DexUI.Theme.Surface
		row.BackgroundTransparency = 0.24
		row.BorderSizePixel = 0
		row.ClipsDescendants = true
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 74)
		row.ZIndex = Z.Content + 2
		row.Parent = scroll
		Core.Role(row, "Surface")

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 12)
		rowCorner.Parent = row

		local rowStroke
		if DexUI._Vfx and DexUI._Vfx.AddDirectionalStroke then
			rowStroke = DexUI._Vfx.AddDirectionalStroke(row, 1.2, 0.28, 0.78, 22, false)
		else
			rowStroke = Core.Stroke(row, DexUI.Theme.Accent, 1, 0.68)
		end

		local leftBar = Instance.new("Frame")
		leftBar.Name = "AccentStrip"
		leftBar.BackgroundColor3 = DexUI.Theme.Accent
		leftBar.BorderSizePixel = 0
		leftBar.AnchorPoint = Vector2.new(0, 0.5)
		leftBar.Position = UDim2.new(0, 0, 0.5, 0)
		leftBar.Size = UDim2.new(0, 3, 0.58, 0)
		leftBar.ZIndex = Z.Content + 3
		leftBar.Parent = row
		Core.Corner(leftBar, 2)
		Core.Role(leftBar, "Accent")

		row.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(row, { BackgroundTransparency = 0.12 }, 0.16)
			if rowStroke then Core.Tween(rowStroke, { Transparency = 0.28 }, 0.16) end
		end))
		row.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(row, { BackgroundTransparency = 0.24 }, 0.18)
			if rowStroke then Core.Tween(rowStroke, { Transparency = 0.52 }, 0.18) end
		end))

		local avHalo = Instance.new("ImageLabel")
		avHalo.Name = "Halo"
		avHalo.BackgroundTransparency = 1
		avHalo.AnchorPoint = Vector2.new(0, 0.5)
		avHalo.Position = UDim2.new(0, 6, 0.5, 0)
		avHalo.Size = UDim2.fromOffset(AVATAR_SIZE + 20, AVATAR_SIZE + 20)
		avHalo.Image = "rbxassetid://127994770257821"
		avHalo.ImageColor3 = DexUI.Theme.Accent
		avHalo.ImageTransparency = 0.58
		avHalo.ZIndex = Z.Content + 2
		avHalo.Parent = row
		Core.Role(avHalo, "Accent")

		local avatar = Instance.new("Frame")
		avatar.Name = "Avatar"
		avatar.AnchorPoint = Vector2.new(0, 0.5)
		avatar.Position = UDim2.new(0, 16, 0.5, 0)
		avatar.Size = UDim2.fromOffset(AVATAR_SIZE, AVATAR_SIZE)
		avatar.BackgroundColor3 = DexUI.Theme.Accent
		avatar:SetAttribute("DexUIAccent", true)
		Core.Role(avatar, "Accent")
		avatar.BackgroundTransparency = 0.78
		avatar.BorderSizePixel = 0
		avatar.ZIndex = Z.Content + 3
		avatar.Parent = row

		local avCorner = Instance.new("UICorner")
		avCorner.CornerRadius = UDim.new(1, 0)
		avCorner.Parent = avatar

		local avStroke = Instance.new("UIStroke")
		avStroke.Color = DexUI.Theme.Glow or DexUI.Theme.Accent
		avStroke:SetAttribute("DexUIAccent", true)
		Core.Role(avStroke, "Glow")
		avStroke.Transparency = 0.25
		avStroke.Thickness = 1.5
		avStroke.Parent = avatar

		jan:Add(DexUI.ThemeChanged.Connect(function(theme)
			avatar.BackgroundColor3 = theme.Accent
			avStroke.Color = theme.Glow or theme.Accent
		end))

		local rawAvImg = credit.Image or DEFAULT_CREDIT_IMAGE
		local isRasterAv = type(rawAvImg) == "table" or (type(rawAvImg) == "string" and rawAvImg:match("^(rbxassetid://|rbxthumb://|https?://|game|thumb:|headshot:|%d+$)") ~= nil)
		local avImage = Instance.new("ImageLabel")
		avImage.Name = "Image"
		avImage.BackgroundTransparency = 1
		if isRasterAv then
			avImage:SetAttribute("DexUINoTheme", true)
			avImage.ScaleType = Enum.ScaleType.Crop
			avImage.Size = UDim2.new(1, -2, 1, -2)
		else
			avImage.ImageColor3 = Color3.new(1, 1, 1)
			avImage.ScaleType = Enum.ScaleType.Fit
			avImage.Size = UDim2.fromOffset(22, 22)
		end
		avImage.AnchorPoint = Vector2.new(0.5, 0.5)
		avImage.Position = UDim2.fromScale(0.5, 0.5)
		avImage.ZIndex = Z.Content + 4
		avImage.Parent = avatar
		DexUI:LoadImageAsset(avImage, rawAvImg, DEFAULT_CREDIT_IMAGE)

		local imgCorner = Instance.new("UICorner")
		imgCorner.CornerRadius = UDim.new(1, 0)
		imgCorner.Parent = avImage

		local copyTarget = credit.Copy or credit.Link or credit.Url
		local textX = 16 + AVATAR_SIZE + 14
		local rightReserve = (copyTarget and copyTarget ~= "") and 86 or 14

		local nameRow = Instance.new("Frame")
		nameRow.BackgroundTransparency = 1
		nameRow.AnchorPoint = Vector2.new(0, 1)
		nameRow.Position = UDim2.new(0, textX, 0.5, -3)
		nameRow.Size = UDim2.new(1, -(textX + rightReserve), 0, 20)
		nameRow.ZIndex = Z.Content + 3
		nameRow.Parent = row

		local nrLay = Instance.new("UIListLayout")
		nrLay.FillDirection = Enum.FillDirection.Horizontal
		nrLay.VerticalAlignment = Enum.VerticalAlignment.Center
		nrLay.Padding = UDim.new(0, 8)
		nrLay.SortOrder = Enum.SortOrder.LayoutOrder
		nrLay.Parent = nameRow

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Name = "Name"
		nameLabel.LayoutOrder = 1
		nameLabel.BackgroundTransparency = 1
		nameLabel.FontFace = DexUI.Theme.Font
		nameLabel.Text = credit.Name or ""
		nameLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(nameLabel, "Text")
		nameLabel.TextSize = 14
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.AutomaticSize = Enum.AutomaticSize.X
		nameLabel.Size = UDim2.fromOffset(0, 20)
		nameLabel.ZIndex = Z.Content + 3
		nameLabel.Parent = nameRow

		local roleText = credit.Role or credit.Badge or (i == 1 and "Founder" or "Contributor")
		local rolePill = Instance.new("TextLabel")
		rolePill.Name = "RoleBadge"
		rolePill.LayoutOrder = 2
		rolePill.BackgroundColor3 = DexUI.Theme.Accent
		rolePill.BackgroundTransparency = 0.85
		rolePill.BorderSizePixel = 0
		rolePill.FontFace = DexUI.Theme.Font
		rolePill.Text = tostring(roleText):gsub("^%l", string.upper)
		rolePill.TextColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
		rolePill.TextSize = 10.5
		rolePill.AutomaticSize = Enum.AutomaticSize.X
		rolePill.Size = UDim2.fromOffset(0, 18)
		rolePill.ZIndex = Z.Content + 3
		rolePill.Parent = nameRow
		Core.Corner(rolePill, 8)
		Core.Role(rolePill, "Glow")
		local rpPad = Instance.new("UIPadding")
		rpPad.PaddingLeft = UDim.new(0, 7)
		rpPad.PaddingRight = UDim.new(0, 7)
		rpPad.Parent = rolePill

		local textLabel = Instance.new("TextLabel")
		textLabel.Name = "Text"
		textLabel.BackgroundTransparency = 1
		textLabel.FontFace = DexUI.Theme.FontRegular
		textLabel.Text = credit.Text or ""
		textLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(textLabel, "TextDim")
		textLabel.TextSize = 12
		textLabel.TextTruncate = Enum.TextTruncate.AtEnd
		textLabel.TextXAlignment = Enum.TextXAlignment.Left
		textLabel.TextYAlignment = Enum.TextYAlignment.Top
		textLabel.Position = UDim2.new(0, textX, 0.5, 4)
		textLabel.Size = UDim2.new(1, -(textX + rightReserve), 0, 18)
		textLabel.ZIndex = Z.Content + 3
		textLabel.Parent = row

		if copyTarget and copyTarget ~= "" then
			local linkBtn = Instance.new("TextButton")
			linkBtn.Name = "CopyLink"
			linkBtn.AnchorPoint = Vector2.new(1, 0.5)
			linkBtn.Position = UDim2.new(1, -12, 0.5, 0)
			linkBtn.Size = UDim2.fromOffset(66, 26)
			linkBtn.BackgroundColor3 = DexUI.Theme.Accent
			linkBtn.BackgroundTransparency = 0.84
			linkBtn.BorderSizePixel = 0
			linkBtn.FontFace = DexUI.Theme.Font
			linkBtn.Text = tostring(credit.ButtonText or "Copy")
			linkBtn.TextColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
			linkBtn.TextSize = 11
			linkBtn.AutoButtonColor = false
			linkBtn.ZIndex = Z.Content + 4
			linkBtn.Parent = row
			Core.Corner(linkBtn, 8)
			Core.Role(linkBtn, "Glow")
			local lbStroke = Core.Stroke(linkBtn, DexUI.Theme.Accent, 1, 0.5)
			Core.Role(lbStroke, "Accent")
			linkBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				if DexUI._Vfx and DexUI._Vfx.SpawnRipple then
					DexUI._Vfx.SpawnRipple(linkBtn, DexUI.Theme.Glow or DexUI.Theme.Accent)
				end
				Core.CopyClipboard(copyTarget)
				DexUI:Notify({ Title = credit.Name or "Credits", Text = "Copied " .. tostring(copyTarget), Type = "success", Duration = 2.5 })
			end))
		end
	end

	dockBtn = self:AddDockButton({
		Icon = "Lucide:heart-handshake",
		Callback = function()
			panel.Toggle()
		end,
	})

	return panel
end

local TRANSITION_EXIT = 0.12
local TRANSITION_GAP = 0.03
local TRANSITION_ENTER = 0.22

function Window:AddTab(nameOrOpts)
	local Fn = {}
	local opts = type(nameOrOpts) == "table" and nameOrOpts or { Name = nameOrOpts }
	local name = opts.Name or opts.Title or "Tab"
	local iconAsset = opts.Icon and Core.ResolveIcon(opts.Icon) or nil
	local hasIcon = iconAsset ~= nil and iconAsset ~= ""
	local jan = self._janitor

	local hidden = opts.Hidden == true

	local tabButton = Instance.new("TextButton")
	tabButton.Name = name
	tabButton.Text = ""
	tabButton.AutoButtonColor = false
	tabButton.BackgroundColor3 = Color3.new(1, 1, 1)
	tabButton.BackgroundTransparency = 1
	tabButton.BorderSizePixel = 0
	tabButton.Size = UDim2.new(1, 0, 0, 34)
	tabButton.ZIndex = Z.Content
	if not hidden then
		tabButton.Parent = self._tabBar
	end
	Core.Corner(tabButton, 10)

	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundTransparency = 1
	row.Size = UDim2.fromScale(1, 1)
	row.ZIndex = Z.Content
	row.Parent = tabButton

	local rowPad = Instance.new("UIPadding")
	rowPad.PaddingLeft = UDim.new(0, 14)
	rowPad.PaddingRight = UDim.new(0, 10)
	rowPad.Parent = row

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 10)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row

	local iconLabel
	if hasIcon then
		iconLabel = Instance.new("ImageLabel")
		iconLabel.Name = "Icon"
		iconLabel.BackgroundTransparency = 1
		iconLabel.Image = iconAsset
		iconLabel.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(iconLabel, "TextDim")
		iconLabel.Size = UDim2.fromOffset(16, 16)
		iconLabel.LayoutOrder = 1
		iconLabel.ZIndex = Z.Content + 1
		iconLabel.Parent = row
	end

	local textLabel = Instance.new("TextLabel")
	textLabel.Name = "Label"
	textLabel.BackgroundTransparency = 1
	textLabel.FontFace = DexUI.Theme.Font
	textLabel.Text = name
	textLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(textLabel, "TextDim")
	textLabel.TextSize = 14
	textLabel.TextXAlignment = Enum.TextXAlignment.Left
	textLabel.TextTruncate = Enum.TextTruncate.AtEnd
	textLabel.Size = UDim2.new(1, hasIcon and -26 or 0, 1, 0)
	textLabel.LayoutOrder = 2
	textLabel.ZIndex = Z.Content + 1
	textLabel.Parent = row

	local pageGroup = Instance.new("Frame")
	pageGroup.Name = name .. "Group"
	pageGroup.BackgroundTransparency = 1
	pageGroup.ClipsDescendants = true
	pageGroup.Size = UDim2.fromScale(1, 1)
	pageGroup.Visible = false
	pageGroup.ZIndex = Z.Content
	pageGroup.Parent = self._content

	local page = Instance.new("ScrollingFrame")
	page.Name = name .. "Page"
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.Size = UDim2.fromScale(1, 1)
	page.ScrollingDirection = Enum.ScrollingDirection.Y
	page.ScrollBarThickness = 0
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.ZIndex = Z.Content
	page.Parent = pageGroup

	local pagePad = Instance.new("UIPadding")
	pagePad.Name = "PagePadding"
	pagePad.PaddingTop = UDim.new(0, 2)
	pagePad.PaddingLeft = UDim.new(0, 2)
	pagePad.PaddingRight = UDim.new(0, DexUI.Config.ShowScrollbars and 12 or 4)
	pagePad.PaddingBottom = UDim.new(0, 8)
	pagePad.Parent = page
	DexUI._PagePaddings = DexUI._PagePaddings or setmetatable({}, { __mode = "k" })
	DexUI._PagePaddings[pagePad] = true

	local pageLayout = Instance.new("UIListLayout")
	pageLayout.Name = "PageLayout"
	pageLayout.Padding = UDim.new(0, 8)
	pageLayout.SortOrder = Enum.SortOrder.LayoutOrder
	pageLayout.Parent = page

	Core.AddScrollbar(page)
	Core.AddContentScrollThumb(page, pageLayout, pageGroup, jan)
	Core.AddEmptyState(page, pageGroup, jan)

	local tabObj = setmetatable({
		Name = name,
		_page = page,
		_group = pageGroup,
		_button = tabButton,
		_icon = iconLabel,
		_label = textLabel,
		_window = self,
		_janitor = jan,
	}, Tab)

	local myIndex = #self._tabs + 1

	function Fn.indicatorY()
		return (tabButton.AbsolutePosition.Y - self._tabBar.AbsolutePosition.Y) / Core.GetUIScale()
	end

	function Fn.selectTab()
		local SubFn = {}
		if self._currentTab == tabObj then
			return
		end

		self._tabSwitchToken = (self._tabSwitchToken or 0) + 1
		local myToken = self._tabSwitchToken

		local direction = 0
		if self._currentIndex then
			direction = (myIndex > self._currentIndex) and 1 or -1
		end
		self._currentIndex = myIndex

		local previousTab = self._currentTab
		self._currentTab = tabObj
		if self._watermark and self._watermark.Parent then
			local nextWm = string.upper(tostring(tabObj.Name or ""))
			self._watermark.Visible = DexUI.Config.WatermarkEnabled ~= false
			if self._watermark.Visible and self._watermark.Text ~= nextWm then
				local wmPad = DexUI.Theme.Margin
				self._watermark.Text = nextWm
				self._watermark.FontFace = DexUI.Theme.Font
				self._watermark.Position = UDim2.new(1, -(wmPad - 14), 1, -(wmPad - 4))
				self._watermark.TextTransparency = 1
				if self._watermarkStroke then self._watermarkStroke.Transparency = 1 end
				Core.Tween(self._watermark, { Position = UDim2.new(1, -(wmPad + 4), 1, -(wmPad - 4)), TextTransparency = 0.96 }, 0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				if self._watermarkStroke then
					Core.Tween(self._watermarkStroke, { Transparency = 0.91 }, 0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				end
			end
		end
		for _, fn in self._tabChangeListeners do
			Core.SafeSpawn(fn, tabObj)
		end

		for _, t in self._tabs do
			local isSelected = (t == tabObj)
			Core.Tween(t._label, { TextColor3 = isSelected and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.26)
			t._label:SetAttribute(ROLE_ATTR, isSelected and "Text" or "TextDim")
			RoleRegistry[t._label] = isSelected and "Text" or "TextDim"
			if t._icon then
				local iconRole = isSelected and "Accent" or "TextDim"
				t._icon:SetAttribute(ROLE_ATTR, iconRole)
				RoleRegistry[t._icon] = iconRole
				Core.Tween(t._icon, { ImageColor3 = isSelected and DexUI.Theme.Accent or DexUI.Theme.TextDim }, 0.26)
			end
			if not isSelected then
				Core.Tween(t._button, { BackgroundTransparency = 1 }, 0.18)
			end
		end

		if hidden then
			Core.Tween(self._tabIndicator, { BackgroundTransparency = 1 }, 0.18)
			if self._tabIndStroke then
				Core.Tween(self._tabIndStroke, { Transparency = 1 }, 0.18)
			end
		else
			local st = tostring(DexUI.Config.TabIndicatorStyle or "Dual Pill")
			local targetBgAlpha = (st == "Clean" and 0.92) or (st == "Glow Bar Only" and 1) or (st == "Full Gradient" and 0.62) or (st == "Soft Ghost" and 0.90) or (st == "Neon Frame" and 0.92) or 0.78
			local targetStAlpha = (st == "Clean" and 1) or (st == "Glow Bar Only" and 1) or (st == "Full Gradient" and 0.35) or (st == "Soft Ghost" and 0.78) or (st == "Neon Frame" and 0.14) or 0.48
			Core.Tween(self._tabIndicator, {
				Position = UDim2.fromOffset(3, Fn.indicatorY() + 3),
				BackgroundTransparency = targetBgAlpha,
			}, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			if self._tabIndStroke then
				Core.Tween(self._tabIndStroke, { Transparency = targetStAlpha }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			end
			if self._RefreshTabIndicatorStyle then
				self:_RefreshTabIndicatorStyle()
			end
		end

		for _, t in self._tabs do
			if t ~= tabObj and t ~= previousTab and t._group.Visible then
				t._group.Visible = false
			end
		end

		function SubFn.playEnter()
			if self._tabSwitchToken ~= myToken then
				return
			end
			pageGroup.Visible = true
			if DexUI._Vfx and DexUI._Vfx.BumpVis then
				DexUI._Vfx.BumpVis()
			end
			pageGroup.Position = UDim2.fromOffset(direction * 18, 0)
			Core.Tween(pageGroup, {
				Position = UDim2.fromOffset(0, 0),
			}, TRANSITION_ENTER, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		end

		if previousTab and previousTab._group.Visible then
			local g = previousTab._group
			Core.Tween(g, {
				Position = UDim2.fromOffset(-direction * 18, 0),
			}, TRANSITION_EXIT, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			Core.SafeDelay(TRANSITION_EXIT, function()
				if self._tabSwitchToken ~= myToken then
					return
				end
				if g then
					g.Visible = false
				end
				Core.SafeDelay(TRANSITION_GAP, SubFn.playEnter)
			end)
		else
			SubFn.playEnter()
		end
	end

	tabObj._select = Fn.selectTab
	tabObj.Hidden = hidden

	if not hidden then
		jan:Add(tabButton:GetPropertyChangedSignal("AbsolutePosition"):Connect(Core.SafeSignalFn(function()
			if self._currentTab == tabObj then
				self._tabIndicator.Position = UDim2.fromOffset(3, Fn.indicatorY() + 3)
			end
		end)))

		jan:Add(tabButton.MouseButton1Click:Connect(Core.SafeSignalFn(Fn.selectTab)))

		jan:Add(tabButton.MouseEnter:Connect(Core.SafeSignalFn(function()
			if self._currentTab ~= tabObj then
				Core.Tween(tabButton, { BackgroundTransparency = 0.95 }, 0.18)
			end
		end)))
		jan:Add(tabButton.MouseLeave:Connect(Core.SafeSignalFn(function()
			if self._currentTab ~= tabObj then
				Core.Tween(tabButton, { BackgroundTransparency = 1 }, 0.18)
			end
		end)))
	end

	table.insert(self._tabs, tabObj)
	if not hidden then
		self._visibleTabCount = (self._visibleTabCount or 0) + 1
		if self._visibleTabCount == 1 then
			Fn.selectTab()
		end
		if self._defaultTabName and name == self._defaultTabName then
			Fn.selectTab()
		end
	end

	return tabObj
end

function Window:SelectTab(nameOrIndex)
	Core.CloseAnyOpenPopup()
	if type(nameOrIndex) == "number" then
		local visibleIdx = 0
		for _, t in self._tabs do
			if not t.Hidden then
				visibleIdx += 1
				if visibleIdx == nameOrIndex then
					t._select()
					return t
				end
			end
		end
		local t = self._tabs[nameOrIndex]
		if t then
			t._select()
		end
		return t
	end
	for _, t in self._tabs do
		if t.Name == nameOrIndex then
			t._select()
			return t
		end
	end
	return nil
end

function Window:_RegisterSearchable(tabObj, title, instance)
	if not title or title == "" or not instance then
		return
	end
	table.insert(self._searchIndex, { title = title, instance = instance, tabObj = tabObj })
end

function Core.SearchEntryPath(tabObj)
	if not tabObj then
		return ""
	end
	if tabObj._parentTabName then
		return tabObj._parentTabName .. " \226\128\186 " .. tabObj.Name
	end
	return tabObj.Name or ""
end

function Window:_JumpToSearchable(entry)
	local tabObj = entry.tabObj
	local inst = entry.instance
	if not tabObj or not inst or not inst.Parent then
		return
	end

	if tabObj._locked then
		if tabObj._parentTab and tabObj._parentTab._select then
			tabObj._parentTab._select()
		end
		if type(tabObj._NotifyLocked) == "function" then
			tabObj:_NotifyLocked()
		end
		return
	end

	if tabObj._parentTab then
		tabObj._parentTab._select()
		tabObj._parentTab:SelectSubTab(tabObj._subTabIdx)
	elseif tabObj._select then
		tabObj._select()
	end

	for _, section in tabObj._sectionList or {} do
		if section:IsCollapsed() and section:Owns(inst) then
			section:SetCollapsed(false, true)
		end
	end

	Core.SafeDelay(0.6, function()
		if not inst.Parent then
			return
		end
		local page = tabObj._page
		if not page then
			return
		end
		local targetY = math.max(0, (inst.AbsolutePosition.Y - page.AbsolutePosition.Y) + page.CanvasPosition.Y - 40)
		page.CanvasPosition = Vector2.new(page.CanvasPosition.X, targetY)

		local baseColor = inst.BackgroundColor3
		local baseBg = inst.BackgroundTransparency

		inst.BackgroundColor3 = DexUI.Theme.Accent
		Core.Tween(inst, { BackgroundTransparency = 0.85 }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

		Core.SafeDelay(0.5, function()
			if not inst.Parent then
				return
			end
			Core.Tween(inst, { BackgroundTransparency = baseBg }, 0.7, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
			Core.SafeDelay(0.7, function()
				if inst.Parent then
					inst.BackgroundColor3 = baseColor
				end
			end)
		end)
	end)
end

function Window:JumpToElement(query)
	query = tostring(query or "")
	if query == "" then
		return false, "No element name given"
	end

	local q = query:lower()
	local best, bestScore = nil, 0
	for _, entry in self._searchIndex do
		local title = tostring(entry.title or ""):lower()
		if title == q then
			best, bestScore = entry, math.huge
			break
		elseif title:find(q, 1, true) then
			local score = 1000 - math.abs(#title - #q)
			if score > bestScore then
				best, bestScore = entry, score
			end
		end
	end

	if not best then
		return false, "No element found matching '" .. query .. "'"
	end

	self:_JumpToSearchable(best)
	return true, best.title
end

function Window:_OpenSearch()
	local Fn = {}
	local self_ = self
	local ovRoot = Core.GetOverlayRoot()
	local baseScale = Core.GetUIScale()
	local ovSize = (ovRoot and ovRoot.AbsoluteSize.X > 0) and ovRoot.AbsoluteSize or Core.ViewportSize()
	local availW = math.floor(ovSize.X / baseScale)
	local availH = math.floor(ovSize.Y / baseScale)
	local panelW = math.clamp(math.floor(availW * 0.9), 300, 480)
	local HEADER_H = 54
	local FOOTER_H = 30
	local MAX_RESULTS_H = math.clamp(math.floor(availH * 0.52), 140, 290)
	local ROW_H = 46

	local open = true
	local backdrop, vig, panelWrap, shadow, panel, scale
	local scrollConns, textConn, focusConn = {}, nil, nil
	local lastMatches = {}
	local restY

	function Fn.closeSearch()
		if not open then
			return
		end
		open = false
		Core.RegisterPopupClose(Fn.closeSearch)
		for i = 1, #scrollConns do
			scrollConns[i]:Disconnect()
		end
		table.clear(scrollConns)
		if textConn then
			textConn:Disconnect()
			textConn = nil
		end
		if focusConn then
			focusConn:Disconnect()
			focusConn = nil
		end

		local b, v, w, p, sc = backdrop, vig, panelWrap, panel, scale
		backdrop, vig, panelWrap, panel = nil, nil, nil, nil
		if sc then
			Core.Tween(sc, { Scale = baseScale * 0.94 }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		end
		if shadow then
			Core.Tween(shadow, { ImageTransparency = 1 }, 0.2)
		end
		if p then
			Core.Tween(p, { GroupTransparency = 1 }, 0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		end
		if b then
			Core.Tween(b, { BackgroundTransparency = 1 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		end
		if v then
			Core.Tween(v, { ImageTransparency = 1 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		end
		Core.SafeDelay(0.25, function()
			if b then
				b:Destroy()
			end
			if w then
				w:Destroy()
			end
		end)
	end

	Core.RegisterPopupOpen(Fn.closeSearch)
	backdrop, vig = Core.MakeOverlayBackdrop(Fn.closeSearch)
	Core.Tween(backdrop, { BackgroundTransparency = 0.44 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	Core.Tween(vig, { ImageTransparency = 0.42 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	panelWrap = Instance.new("Frame")
	panelWrap.Name = "SearchPaletteWrap"
	panelWrap.BackgroundTransparency = 1
	panelWrap.BorderSizePixel = 0
	panelWrap.AnchorPoint = Vector2.new(0.5, 0.5)
	do
		local cx, cy = Core.ComputeOverlayCenter(self_._gui, panelW * 0.5, 195)
		restY = cy
		panelWrap.Position = UDim2.fromOffset(cx, cy - math.round(16 * baseScale))
	end
	panelWrap.Size = UDim2.fromOffset(panelW, HEADER_H + FOOTER_H)
	panelWrap.ZIndex = Z.ModalTop
	panelWrap.Parent = ovRoot

	scale = Instance.new("UIScale")
	scale.Scale = baseScale * 0.94
	scale.Parent = panelWrap

	shadow = Instance.new("ImageLabel")
	shadow.Name = "SearchShadow"
	shadow.BackgroundTransparency = 1
	shadow.Image = OVERLAY_SHADOW
	shadow.ImageColor3 = Color3.new(0, 0, 0)
	shadow.ImageTransparency = 1
	shadow.ScaleType = Enum.ScaleType.Slice
	shadow.SliceCenter = Rect.new(49, 49, 450, 450)
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.fromScale(0.5, 0.5)
	shadow.Size = UDim2.new(1, 48, 1, 48)
	shadow.ZIndex = Z.ModalTop - 1
	shadow.Parent = panelWrap

	panel = Instance.new("CanvasGroup")
	panel.Name = "SearchPalette"
	panel.BackgroundColor3 = DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.28)
	panel.BackgroundTransparency = 0
	panel.GroupTransparency = 1
	panel.BorderSizePixel = 0
	panel.Size = UDim2.fromScale(1, 1)
	panel.ClipsDescendants = true
	panel.ZIndex = Z.ModalTop
	panel.Parent = panelWrap
	Core.Corner(panel, 16)
	local cleanPanel = DexUI.Config.CardStyle == "Clean"
	Core.Stroke(panel, cleanPanel and DexUI.Tone("Line2") or DexUI.Theme.Accent, cleanPanel and 1 or 1.2, cleanPanel and 0 or 0.45)

	local topRim = Instance.new("Frame")
	topRim.Name = "TopAccentRim"
	topRim.BackgroundColor3 = DexUI.Theme.Accent
	topRim.BackgroundTransparency = 0.2
	topRim.BorderSizePixel = 0
	topRim.Position = UDim2.new(0, 28, 0, 0)
	topRim.Size = UDim2.new(1, -56, 0, 2)
	topRim.ZIndex = Z.ModalTop + 4
	topRim.Visible = not cleanPanel
	topRim.Parent = panel
	Core.Corner(topRim, 1)
	local rimGrad = Instance.new("UIGradient")
	rimGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.18),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.75, 0.18),
		NumberSequenceKeypoint.new(1, 1),
	})
	rimGrad.Parent = topRim

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, HEADER_H)
	header.ZIndex = Z.ModalTop + 2
	header.Parent = panel

	local iconBadge = Instance.new("Frame")
	iconBadge.BackgroundColor3 = DexUI.Theme.Accent
	iconBadge.BackgroundTransparency = 0.84
	iconBadge.BorderSizePixel = 0
	iconBadge.AnchorPoint = Vector2.new(0, 0.5)
	iconBadge.Position = UDim2.new(0, 14, 0.5, 0)
	iconBadge.Size = UDim2.fromOffset(30, 30)
	iconBadge.ZIndex = Z.ModalTop + 2
	iconBadge.Parent = header
	Core.Corner(iconBadge, 9)
	Core.Stroke(iconBadge, DexUI.Theme.Accent, 1, 0.58)

	local searchIcon = Instance.new("ImageLabel")
	searchIcon.BackgroundTransparency = 1
	searchIcon.Image = Core.ResolveIcon("search")
	searchIcon.ImageColor3 = DexUI.Theme.Accent
	Core.Role(searchIcon, "Accent")
	searchIcon.Size = UDim2.fromOffset(15, 15)
	searchIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	searchIcon.Position = UDim2.fromScale(0.5, 0.5)
	searchIcon.ZIndex = Z.ModalTop + 3
	searchIcon.Parent = iconBadge

	local countPill = Instance.new("TextLabel")
	countPill.Name = "MatchCountPill"
	countPill.BackgroundColor3 = DexUI.Theme.Surface
	countPill.BackgroundTransparency = 0.15
	countPill.BorderSizePixel = 0
	countPill.FontFace = DexUI.Theme.Font
	countPill.Text = "0"
	countPill.TextColor3 = DexUI.Theme.TextDim
	countPill.TextSize = 11
	countPill:SetAttribute("DexUINoTranslate", true)
	countPill.AnchorPoint = Vector2.new(1, 0.5)
	countPill.Position = UDim2.new(1, -48, 0.5, 0)
	countPill.AutomaticSize = Enum.AutomaticSize.X
	countPill.Size = UDim2.fromOffset(0, 22)
	countPill.ZIndex = Z.ModalTop + 2
	countPill.Parent = header
	Core.Corner(countPill, 7)
	local cPad = Instance.new("UIPadding")
	cPad.PaddingLeft = UDim.new(0, 8)
	cPad.PaddingRight = UDim.new(0, 8)
	cPad.Parent = countPill

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.Text = ""
	closeBtn.AutoButtonColor = false
	closeBtn.BackgroundColor3 = DexUI.Theme.Surface
	closeBtn.BackgroundTransparency = 0.35
	closeBtn.BorderSizePixel = 0
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Size = UDim2.fromOffset(28, 28)
	closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
	closeBtn.ZIndex = Z.ModalTop + 2
	closeBtn.Parent = header
	Core.Corner(closeBtn, 8)
	local closeStroke = Core.Stroke(closeBtn, Color3.new(1, 1, 1), 1, 0.85)

	local closeIcon = Instance.new("ImageLabel")
	closeIcon.BackgroundTransparency = 1
	closeIcon.Image = Core.ResolveIcon("x")
	closeIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(closeIcon, "TextDim")
	closeIcon.Size = UDim2.fromOffset(13, 13)
	closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIcon.Position = UDim2.fromScale(0.5, 0.5)
	closeIcon.ZIndex = Z.ModalTop + 3
	closeIcon.Parent = closeBtn

	closeBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(closeBtn, { BackgroundTransparency = 0.1 }, 0.12)
		Core.Tween(closeStroke, { Transparency = 0.58 }, 0.12)
		Core.Tween(closeIcon, { ImageColor3 = DexUI.Theme.Text }, 0.12)
	end))
	closeBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(closeBtn, { BackgroundTransparency = 0.35 }, 0.12)
		Core.Tween(closeStroke, { Transparency = 0.85 }, 0.12)
		Core.Tween(closeIcon, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
	end))
	closeBtn.MouseButton1Click:Connect(Core.SafeSignalFn(Fn.closeSearch))

	local box = Instance.new("TextBox")
	box.Name = "SearchBox"
	box.BackgroundTransparency = 1
	box.FontFace = DexUI.Theme.FontRegular
	box.PlaceholderText = "Search tabs, controls, and settings..."
	box.Text = ""
	box.TextColor3 = DexUI.Theme.Text
	Core.Role(box, "Text")
	box.PlaceholderColor3 = DexUI.Theme.TextDim
	box.TextSize = 14
	box.ClearTextOnFocus = false
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.ClipsDescendants = true
	box.Position = UDim2.new(0, 52, 0, 0)
	box.Size = UDim2.new(1, -148, 1, 0)
	box.ZIndex = Z.ModalTop + 2
	box.Parent = header

	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.BackgroundColor3 = DexUI.Theme.Accent
	divider.BackgroundTransparency = 0.68
	divider.BorderSizePixel = 0
	divider.Position = UDim2.new(0, 0, 0, HEADER_H)
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.Visible = false
	divider.ZIndex = Z.ModalTop + 2
	divider.Parent = panel
	local divGrad = Instance.new("UIGradient")
	divGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.15, 0.25),
		NumberSequenceKeypoint.new(0.85, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	divGrad.Parent = divider

	local resultsHolder = Instance.new("ScrollingFrame")
	resultsHolder.Name = "Results"
	resultsHolder.BackgroundTransparency = 1
	resultsHolder.BorderSizePixel = 0
	resultsHolder.Position = UDim2.new(0, 0, 0, HEADER_H + 1)
	resultsHolder.Size = UDim2.new(1, 0, 0, 0)
	resultsHolder.Visible = false
	resultsHolder.ScrollingDirection = Enum.ScrollingDirection.Y
	resultsHolder.ScrollBarThickness = 0
	resultsHolder.AutomaticCanvasSize = Enum.AutomaticSize.Y
	resultsHolder.CanvasSize = UDim2.new(0, 0, 0, 0)
	resultsHolder.ZIndex = Z.ModalTop + 1
	resultsHolder.Parent = panel

	local resultsPad = Instance.new("UIPadding")
	resultsPad.PaddingTop = UDim.new(0, 6)
	resultsPad.PaddingBottom = UDim.new(0, 6)
	resultsPad.PaddingLeft = UDim.new(0, 8)
	resultsPad.PaddingRight = UDim.new(0, 12)
	resultsPad.Parent = resultsHolder

	local resultsLayout = Instance.new("UIListLayout")
	resultsLayout.Padding = UDim.new(0, 3)
	resultsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	resultsLayout.Parent = resultsHolder

	Core.RegisterWheelSurface(panel)
	Core.AddScrollbar(resultsHolder)
	Core.AddContentScrollThumb(resultsHolder, resultsLayout, panel, {
		Add = function(_, conn)
			table.insert(scrollConns, conn)
		end,
	})

	local emptyWrap = Instance.new("Frame")
	emptyWrap.Name = "EmptyWrap"
	emptyWrap.BackgroundTransparency = 1
	emptyWrap.Position = UDim2.new(0, 0, 0, HEADER_H + 1)
	emptyWrap.Size = UDim2.new(1, 0, 0, 66)
	emptyWrap.Visible = false
	emptyWrap.ZIndex = Z.ModalTop + 2
	emptyWrap.Parent = panel

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.FontFace = DexUI.Theme.FontRegular
	emptyLabel.Text = "No matching controls found"
	emptyLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(emptyLabel, "TextDim")
	emptyLabel.TextSize = 13
	emptyLabel.Size = UDim2.fromScale(1, 1)
	emptyLabel.ZIndex = Z.ModalTop + 2
	emptyLabel.Parent = emptyWrap

	local footer = Instance.new("Frame")
	footer.Name = "Footer"
	footer.BackgroundColor3 = DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.55)
	footer.BackgroundTransparency = 0.2
	footer.BorderSizePixel = 0
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 0, 1, 0)
	footer.Size = UDim2.new(1, 0, 0, FOOTER_H)
	footer.ZIndex = Z.ModalTop + 2
	footer.Parent = panel

	local fLine = Instance.new("Frame")
	fLine.BackgroundColor3 = Color3.new(1, 1, 1)
	fLine.BackgroundTransparency = 0.92
	fLine.BorderSizePixel = 0
	fLine.Size = UDim2.new(1, 0, 0, 1)
	fLine.ZIndex = Z.ModalTop + 3
	fLine.Parent = footer

	local fPad = Instance.new("UIPadding")
	fPad.PaddingLeft = UDim.new(0, 14)
	fPad.PaddingRight = UDim.new(0, 14)
	fPad.Parent = footer

	local fHints = Instance.new("Frame")
	fHints.BackgroundTransparency = 1
	fHints.Size = UDim2.fromScale(1, 1)
	fHints.ZIndex = Z.ModalTop + 3
	fHints.Parent = footer

	local fLay = Instance.new("UIListLayout")
	fLay.FillDirection = Enum.FillDirection.Horizontal
	fLay.VerticalAlignment = Enum.VerticalAlignment.Center
	fLay.Padding = UDim.new(0, 6)
	fLay.SortOrder = Enum.SortOrder.LayoutOrder
	fLay.Parent = fHints

	function Fn.addHintTag(keyTxt, actionTxt, ord)
		local cap = Instance.new("TextLabel")
		cap.BackgroundColor3 = DexUI.Theme.Surface
		cap.BackgroundTransparency = 0.1
		cap.BorderSizePixel = 0
		cap.FontFace = DexUI.Theme.Font
		cap.Text = keyTxt
		cap.TextColor3 = DexUI.Theme.Text
		cap.TextSize = 10
		cap.AutomaticSize = Enum.AutomaticSize.X
		cap.Size = UDim2.fromOffset(0, 18)
		cap.LayoutOrder = ord * 2 - 1
		cap.ZIndex = Z.ModalTop + 3
		cap.Parent = fHints
		Core.Corner(cap, 5)
		Core.Stroke(cap, Color3.new(1, 1, 1), 1, 0.86)
		local p = Instance.new("UIPadding")
		p.PaddingLeft = UDim.new(0, 6)
		p.PaddingRight = UDim.new(0, 6)
		p.Parent = cap

		local lbl = Instance.new("TextLabel")
		lbl.BackgroundTransparency = 1
		lbl.FontFace = DexUI.Theme.FontRegular
		lbl.Text = actionTxt
		lbl.TextColor3 = DexUI.Theme.TextDim
		lbl.TextSize = 11
		lbl.AutomaticSize = Enum.AutomaticSize.X
		lbl.Size = UDim2.fromOffset(0, 18)
		lbl.LayoutOrder = ord * 2
		lbl.ZIndex = Z.ModalTop + 3
		lbl.Parent = fHints
	end

	Fn.addHintTag("Enter", "Jump", 1)
	Fn.addHintTag("Esc", "Close", 2)

	function Fn.activate(entry)
		Fn.closeSearch()
		self_:_JumpToSearchable(entry)
	end

	function Fn.rebuild(query)
		for _, child in resultsHolder:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end

		local q = query:lower():match("^%s*(.-)%s*$")
		local matches = {}
		local totalIndexed = 0
		for _, entry in self_._searchIndex do
			if entry.instance and entry.instance.Parent and not (entry.tabObj and entry.tabObj._locked) then
				totalIndexed = totalIndexed + 1
				local pathStr = Core.SearchEntryPath(entry.tabObj)
				if q == "" or entry.title:lower():find(q, 1, true) or pathStr:lower():find(q, 1, true) then
					if #matches < 25 then
						table.insert(matches, entry)
					end
				end
			end
		end
		lastMatches = matches
		countPill.Text = tostring(#matches) .. " / " .. tostring(totalIndexed)

		local showEmpty = (#matches == 0)
		emptyWrap.Visible = showEmpty
		resultsHolder.Visible = (#matches > 0)
		divider.Visible = (#matches > 0) or showEmpty

		local fallbackSearchIcon = Core.ResolveIcon("search")
		for i, entry in matches do
			local row = Instance.new("TextButton")
			row.Text = ""
			row.AutoButtonColor = false
			row.BackgroundColor3 = DexUI.Theme.Surface
			row.BackgroundTransparency = 1
			row.BorderSizePixel = 0
			row.Size = UDim2.new(1, 0, 0, ROW_H)
			row.LayoutOrder = i
			row.ZIndex = Z.ModalTop + 2
			row.Parent = resultsHolder
			Core.Corner(row, 10)

			local accentBar = Instance.new("Frame")
			accentBar.BackgroundColor3 = DexUI.Theme.Accent
			accentBar.BackgroundTransparency = 1
			accentBar.BorderSizePixel = 0
			accentBar.AnchorPoint = Vector2.new(0, 0.5)
			accentBar.Position = UDim2.new(0, 4, 0.5, 0)
			accentBar.Size = UDim2.fromOffset(3, 22)
			accentBar.ZIndex = Z.ModalTop + 3
			accentBar.Parent = row
			Core.Corner(accentBar, 2)

			local chip = Instance.new("Frame")
			chip.BackgroundColor3 = DexUI.Theme.Surface:Lerp(DexUI.Theme.Accent, 0.16)
			chip.BackgroundTransparency = 0.2
			chip.BorderSizePixel = 0
			chip.AnchorPoint = Vector2.new(0, 0.5)
			chip.Position = UDim2.new(0, 12, 0.5, 0)
			chip.Size = UDim2.fromOffset(30, 30)
			chip.ZIndex = Z.ModalTop + 3
			chip.Parent = row
			Core.Corner(chip, 8)
			Core.Stroke(chip, DexUI.Theme.Accent, 1, 0.7)

		local subImg = (entry.tabObj and entry.tabObj.Icon and entry.tabObj.Icon.Image) or ""
		local tabImg = (entry.tabObj and entry.tabObj._icon and entry.tabObj._icon.Image) or ""
		local parImg = (entry.tabObj and entry.tabObj._parentTab and entry.tabObj._parentTab._icon and entry.tabObj._parentTab._icon.Image) or ""
		local rowImg = (subImg ~= "" and subImg) or (tabImg ~= "" and tabImg) or (parImg ~= "" and parImg) or fallbackSearchIcon

			local chipIcon = Instance.new("ImageLabel")
			chipIcon.BackgroundTransparency = 1
			chipIcon.Image = rowImg
			chipIcon.ImageColor3 = DexUI.Theme.Accent
			chipIcon.AnchorPoint = Vector2.new(0.5, 0.5)
			chipIcon.Position = UDim2.fromScale(0.5, 0.5)
			chipIcon.Size = UDim2.fromOffset(15, 15)
			chipIcon.ZIndex = Z.ModalTop + 4
			chipIcon.Parent = chip

			local titleLbl = Instance.new("TextLabel")
			titleLbl.BackgroundTransparency = 1
			titleLbl.FontFace = DexUI.Theme.Font
			titleLbl.Text = entry.title
			titleLbl.TextColor3 = DexUI.Theme.Text
			Core.Role(titleLbl, "Text")
			titleLbl.TextSize = 13.5
			titleLbl.TextXAlignment = Enum.TextXAlignment.Left
			titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
			titleLbl.Position = UDim2.fromOffset(52, 6)
			titleLbl.Size = UDim2.new(1, -84, 0, 17)
			titleLbl.ZIndex = Z.ModalTop + 3
			titleLbl.Parent = row

			local pathLbl = Instance.new("TextLabel")
			pathLbl.BackgroundTransparency = 1
			pathLbl.FontFace = DexUI.Theme.FontRegular
			pathLbl.Text = Core.SearchEntryPath(entry.tabObj)
			pathLbl.TextColor3 = DexUI.Theme.TextDim
			Core.Role(pathLbl, "TextDim")
			pathLbl.TextSize = 11
			pathLbl.TextXAlignment = Enum.TextXAlignment.Left
			pathLbl.TextTruncate = Enum.TextTruncate.AtEnd
			pathLbl.Position = UDim2.fromOffset(52, 24)
			pathLbl.Size = UDim2.new(1, -84, 0, 14)
			pathLbl.ZIndex = Z.ModalTop + 3
			pathLbl.Parent = row

			local arrowIcon = Instance.new("ImageLabel")
			arrowIcon.BackgroundTransparency = 1
			arrowIcon.Image = Core.ResolveIcon("chevron-right")
			arrowIcon.ImageColor3 = DexUI.Theme.TextDim
			arrowIcon.ImageTransparency = 0.5
			arrowIcon.AnchorPoint = Vector2.new(1, 0.5)
			arrowIcon.Position = UDim2.new(1, -10, 0.5, 0)
			arrowIcon.Size = UDim2.fromOffset(14, 14)
			arrowIcon.ZIndex = Z.ModalTop + 3
			arrowIcon.Parent = row

			row.MouseEnter:Connect(Core.SafeSignalFn(function()
				Core.Tween(row, { BackgroundTransparency = 0.28 }, 0.12)
				Core.Tween(accentBar, { BackgroundTransparency = 0 }, 0.12)
				Core.Tween(arrowIcon, { ImageColor3 = DexUI.Theme.Accent, ImageTransparency = 0 }, 0.12)
			end))
			row.MouseLeave:Connect(Core.SafeSignalFn(function()
				Core.Tween(row, { BackgroundTransparency = 1 }, 0.12)
				Core.Tween(accentBar, { BackgroundTransparency = 1 }, 0.12)
				Core.Tween(arrowIcon, { ImageColor3 = DexUI.Theme.TextDim, ImageTransparency = 0.5 }, 0.12)
			end))
			row.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				Fn.activate(entry)
			end))
		end

		local resultsH = math.min(#matches > 0 and (#matches * (ROW_H + 3) + 12) or 0, MAX_RESULTS_H)
		local extraH = 0
		if resultsH > 0 then
			extraH = resultsH + 1
		elseif showEmpty then
			extraH = 67
		end

		Core.Tween(
			resultsHolder,
			{ Size = UDim2.new(1, 0, 0, resultsH) },
			0.26,
			Enum.EasingStyle.Quint,
			Enum.EasingDirection.Out
		)
		Core.Tween(
			panelWrap,
			{ Size = UDim2.fromOffset(panelW, HEADER_H + extraH + FOOTER_H) },
			0.26,
			Enum.EasingStyle.Quint,
			Enum.EasingDirection.Out
		)
	end

	local rebuildToken = 0
	textConn = box:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
		rebuildToken = rebuildToken + 1
		local myToken = rebuildToken
		local text = box.Text
		Core.SafeDelay(0.1, function()
			if rebuildToken == myToken and box.Parent then
				Fn.rebuild(text)
			end
		end)
	end))

	focusConn = box.FocusLost:Connect(Core.SafeSignalFn(function(enterPressed)
		if enterPressed and lastMatches[1] then
			Fn.activate(lastMatches[1])
		end
	end))

	Fn.rebuild("")

	Core.Tween(shadow, { ImageTransparency = 0.34 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	Core.Tween(panel, { GroupTransparency = 0 }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	Core.Tween(panelWrap, { Position = UDim2.fromOffset(panelWrap.Position.X.Offset, restY) }, 0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	Core.Tween(scale, { Scale = baseScale }, 0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	Core.SafeDefer(function()
		if box.Parent then
			box:CaptureFocus()
		end
	end)
end

local SUBTAB_EXIT = 0.18
local SUBTAB_GAP = 0.08
local SUBTAB_ENTER = 0.30

function Tab:AddSubTab(nameOrOpts)
	local opts = type(nameOrOpts) == "table" and nameOrOpts or { Name = nameOrOpts }
	local title = opts.Name or "SubTab"
	local iconAsset = opts.Icon and Core.ResolveIcon(opts.Icon) or nil
	local jan = self._janitor

	self._subTabCount = (self._subTabCount or 0) + 1
	local idx = self._subTabCount

	if not self._subTabHolder then
		local page = self._page
		page.ScrollingEnabled = false
		page.AutomaticCanvasSize = Enum.AutomaticSize.None
		page.CanvasSize = UDim2.new(0, 0, 0, 0)

		local pl = page:FindFirstChildOfClass("UIListLayout")
		if pl then
			pl:Destroy()
		end
		local pp = page:FindFirstChildOfClass("UIPadding")
		if pp then
			pp:Destroy()
		end
		local oldTrack = page:FindFirstChild("ScrollTrack")
		if oldTrack then
			oldTrack:Destroy()
		end

		self._subTabHolder = Instance.new("ScrollingFrame")
		self._subTabHolder.Name = "SubTabBar"
		self._subTabHolder.Size = UDim2.new(1, -4, 0, 40)
		self._subTabHolder.Position = UDim2.fromOffset(2, 6)
		self._subTabHolder.BackgroundTransparency = 1
		self._subTabHolder.BorderSizePixel = 0
		self._subTabHolder.ScrollingDirection = Enum.ScrollingDirection.X
		self._subTabHolder.ScrollBarThickness = 0
		self._subTabHolder.AutomaticCanvasSize = Enum.AutomaticSize.X
		self._subTabHolder.CanvasSize = UDim2.new(0, 0, 0, 40)
		self._subTabHolder.ZIndex = Z.Content
		self._subTabHolder.Parent = page
		Core.AddScrollbar(self._subTabHolder)

		self._subTabIndicatorLayer = Instance.new("Frame")
		self._subTabIndicatorLayer.Name = "SubTabIndicatorLayer"
		self._subTabIndicatorLayer.BackgroundTransparency = 1
		self._subTabIndicatorLayer.ClipsDescendants = true
		self._subTabIndicatorLayer.ZIndex = Z.Window
		self._subTabIndicatorLayer.Position = UDim2.fromOffset(0, 4)
		self._subTabIndicatorLayer.Size = UDim2.new(1, 0, 0, 44)
		self._subTabIndicatorLayer.Parent = page

		self._subTabIndicator = Instance.new("Frame")
		self._subTabIndicator.Name = "Indicator"
		self._subTabIndicator.BackgroundColor3 = Color3.new(1, 1, 1)
		self._subTabIndicator.BackgroundTransparency = 1
		self._subTabIndicator.BorderSizePixel = 0
		self._subTabIndicator.ZIndex = Z.Window + 1
		self._subTabIndicator.Size = UDim2.fromOffset(0, 32)
		self._subTabIndicator.Position = UDim2.fromOffset(2, 6)
		self._subTabIndicator.Parent = self._subTabIndicatorLayer
		Core.Corner(self._subTabIndicator, 9)
		self._subTabIndStroke = Core.Stroke(self._subTabIndicator, DexUI.Theme.Accent, 1, 0.45)
		Core.Role(self._subTabIndStroke, "Accent")

		local subIndGrad = Instance.new("UIGradient")
		subIndGrad.Rotation = 0
		subIndGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.06),
			NumberSequenceKeypoint.new(1, 0.38),
		})
		subIndGrad.Parent = self._subTabIndicator
		if DexUI.Config.CardStyle == "Clean" then
			subIndGrad.Transparency = NumberSequence.new(0)
			self._subTabIndStroke.Transparency = 1
		end
		if DexUI._Vfx and DexUI._Vfx.RegisterDualGrad then
			DexUI._Vfx.RegisterDualGrad(subIndGrad, 0)
		end

		local sl = Instance.new("UIListLayout")
		sl.FillDirection = Enum.FillDirection.Horizontal
		sl.VerticalAlignment = Enum.VerticalAlignment.Center
		sl.Padding = UDim.new(0, 4)
		sl.SortOrder = Enum.SortOrder.LayoutOrder
		sl.Parent = self._subTabHolder

		self._subTabBody = Instance.new("Frame")
		self._subTabBody.Name = "SubTabBody"
		self._subTabBody.Size = UDim2.new(1, -4, 1, -62)
		self._subTabBody.Position = UDim2.fromOffset(2, 56)
		self._subTabBody.BackgroundTransparency = 1
		self._subTabBody.BorderSizePixel = 0
		self._subTabBody.ClipsDescendants = true
		self._subTabBody.ZIndex = Z.Content
		self._subTabBody.Parent = page

		self._subTabScrollTrack = Instance.new("Frame")
		self._subTabScrollTrack.Name = "SubTabScrollTrack"
		self._subTabScrollTrack.BackgroundColor3 = DexUI.Theme.TextDim
		self._subTabScrollTrack.BackgroundTransparency = 1
		self._subTabScrollTrack.BorderSizePixel = 0
		self._subTabScrollTrack.Position = UDim2.new(0, 2, 0, 48)
		self._subTabScrollTrack.Size = UDim2.new(1, -12, 0, 3)
		self._subTabScrollTrack.Visible = false
		self._subTabScrollTrack.ZIndex = Z.Content
		self._subTabScrollTrack.Parent = page
		Core.Corner(self._subTabScrollTrack, 2)

		self._subTabScrollThumb = Instance.new("Frame")
		self._subTabScrollThumb.Name = "Thumb"
		self._subTabScrollThumb.BackgroundColor3 = DexUI.Theme.TextDim
		self._subTabScrollThumb.BackgroundTransparency = 1
		self._subTabScrollThumb.BorderSizePixel = 0
		self._subTabScrollThumb.Size = UDim2.new(0, 40, 1, 0)
		self._subTabScrollThumb.ZIndex = Z.Content + 1
		self._subTabScrollThumb.Parent = self._subTabScrollTrack
		Core.Corner(self._subTabScrollThumb, 2)

		function self._updateSubTabScrollbar()
			local holder = self._subTabHolder
			local track = self._subTabScrollTrack
			if not holder or not track then
				return
			end
			if not self._group or not self._group.Visible then
				track.Visible = false
				return
			end
			local windowW = holder.AbsoluteWindowSize.X
			local canvasW = holder.AbsoluteCanvasSize.X
			local overflow = canvasW - windowW
			if overflow <= 1 or windowW <= 0 then
				track.Visible = false
				return
			end
			track.Visible = false
			local trackW = track.AbsoluteSize.X
			if trackW <= 0 then
				return
			end
			local thumbW = math.min(trackW, math.max(30, trackW * (windowW / canvasW)))
			local maxThumbX = trackW - thumbW
			local ratio = math.clamp(holder.CanvasPosition.X / overflow, 0, 1)
			self._subTabScrollThumb.Size = UDim2.new(thumbW / trackW, 0, 1, 0)
			self._subTabScrollThumb.Position = UDim2.new((maxThumbX / trackW) * ratio, 0, 0, 0)
		end

		do
			local Fn = {}
			local holder = self._subTabHolder
			local queued = false
			function Fn.queueSubTabScrollbar()
				if queued then
					return
				end
				queued = true
				Core.QueueLayout(function()
					queued = false
					if self._updateSubTabScrollbar then
						self._updateSubTabScrollbar()
					end
				end)
			end
			jan:Add(holder:GetPropertyChangedSignal("CanvasPosition"):Connect(Core.SafeSignalFn(Fn.queueSubTabScrollbar)))
			jan:Add(holder:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(Core.SafeSignalFn(Fn.queueSubTabScrollbar)))
			jan:Add(holder:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(Core.SafeSignalFn(Fn.queueSubTabScrollbar)))
			jan:Add(self._subTabScrollTrack:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Fn.queueSubTabScrollbar)))
			if self._group then
				jan:Add(self._group:GetPropertyChangedSignal("Visible"):Connect(Core.SafeSignalFn(Fn.queueSubTabScrollbar)))
			end
			Fn.queueSubTabScrollbar()
		end

		self._subTabs = {}

		function self._syncSubIndicator(animated)
			local sel = self._subTabs and self._subTabs[self.SelectedSubTab]
			if not sel or not sel.Button.Parent then
				return
			end
			local holder = self._subTabHolder
			local s = Core.GetUIScale()
			local relX = (sel.Button.AbsolutePosition.X - holder.AbsolutePosition.X) / s
			local w = sel.Button.AbsoluteSize.X / s
			if w <= 0 then
				return
			end
			local winW = holder.AbsoluteWindowSize.X / s
			if animated and winW > 0 then
				local curX = holder.CanvasPosition.X
				local maxCanvasX = math.max(0, (holder.AbsoluteCanvasSize.X / s) - winW)
				if relX + w > winW - 4 then
					holder.CanvasPosition = Vector2.new(math.clamp(curX + (relX + w - winW + 8), 0, maxCanvasX), 0)
					relX = (sel.Button.AbsolutePosition.X - holder.AbsolutePosition.X) / s
				elseif relX < 4 then
					holder.CanvasPosition = Vector2.new(math.clamp(curX + relX - 8, 0, maxCanvasX), 0)
					relX = (sel.Button.AbsolutePosition.X - holder.AbsolutePosition.X) / s
				end
			end
			local goal = {
				Position = UDim2.fromOffset(math.round(relX) + 2, 6),
				Size = UDim2.fromOffset(math.round(w), 32),
				BackgroundTransparency = DexUI.Config.CardStyle == "Clean" and 0.9 or 0.78,
			}
			if animated then
				Core.Tween(self._subTabIndicator, goal, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			else
				self._subTabIndicator.Position = goal.Position
				self._subTabIndicator.Size = goal.Size
				self._subTabIndicator.BackgroundTransparency = goal.BackgroundTransparency
			end
		end

		jan:Add(self._subTabHolder:GetPropertyChangedSignal("CanvasPosition"):Connect(Core.SafeSignalFn(function()
			self._syncSubIndicator(false)
			self._updateSubTabScrollbar()
		end)))
	end

	local btn = Instance.new("TextButton")
	btn.Name = "SubTab_" .. title:gsub("%s", "")
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.AutomaticSize = Enum.AutomaticSize.X
	btn.Size = UDim2.fromOffset(0, 32)
	btn.LayoutOrder = idx
	btn.ZIndex = Z.Content
	btn.Parent = self._subTabHolder
	Core.Corner(btn, 8)

	local bl = Instance.new("UIListLayout")
	bl.FillDirection = Enum.FillDirection.Horizontal
	bl.VerticalAlignment = Enum.VerticalAlignment.Center
	bl.SortOrder = Enum.SortOrder.LayoutOrder
	bl.Padding = UDim.new(0, 4)
	bl.Parent = btn

	local bpad = Instance.new("UIPadding")
	bpad.PaddingLeft = UDim.new(0, 7)
	bpad.PaddingRight = UDim.new(0, 7)
	bpad.Parent = btn

	local ic = nil
	if iconAsset and iconAsset ~= "" then
		ic = Instance.new("ImageLabel")
		ic.BackgroundTransparency = 1
		ic.Image = iconAsset
		ic.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(ic, "TextDim")
		ic.Size = UDim2.fromOffset(14, 14)
		ic.LayoutOrder = 1
		ic.ZIndex = Z.Content + 1
		ic.Parent = btn
	end

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.FontFace = DexUI.Theme.Font
	lbl.Text = title
	lbl.TextColor3 = DexUI.Theme.TextDim
	Core.Role(lbl, "TextDim")
	lbl.TextSize = 12
	lbl:SetAttribute("DexUIFixedFont", true)
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.Size = UDim2.new(0, 0, 0, 32)
	lbl.AutomaticSize = Enum.AutomaticSize.X
	lbl.LayoutOrder = 2
	lbl.ZIndex = Z.Content + 1
	lbl.Parent = btn

	local lockIc = Instance.new("ImageLabel")
	lockIc.Name = "LockIcon"
	lockIc.BackgroundTransparency = 1
	lockIc.Image = Core.ResolveIcon("lock")
	lockIc.ImageColor3 = DexUI.Theme.Accent
	Core.Role(lockIc, "Accent")
	lockIc.Size = UDim2.fromOffset(12, 12)
	lockIc.LayoutOrder = 3
	lockIc.ZIndex = Z.Content + 1
	lockIc.Visible = false
	lockIc.Parent = btn

	local lockBadge = Instance.new("TextLabel")
	lockBadge.Name = "LockBadge"
	lockBadge.LayoutOrder = 4
	lockBadge.BackgroundColor3 = DexUI.Theme.Accent
	lockBadge.BackgroundTransparency = 0.84
	lockBadge.BorderSizePixel = 0
	lockBadge.FontFace = DexUI.Theme.Font
	lockBadge.Text = ""
	lockBadge.TextColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
	lockBadge.TextSize = 9
	lockBadge:SetAttribute("DexUIFixedFont", true)
	lockBadge.AutomaticSize = Enum.AutomaticSize.X
	lockBadge.Size = UDim2.fromOffset(0, 15)
	lockBadge.ZIndex = Z.Content + 1
	lockBadge.Visible = false
	lockBadge.Parent = btn
	Core.Corner(lockBadge, 6)
	local lbStroke = Core.Stroke(lockBadge, DexUI.Theme.Accent, 1, 0.65)
	Core.Role(lockBadge, "Glow")
	Core.Role(lbStroke, "Accent")
	local lbPad = Instance.new("UIPadding")
	lbPad.PaddingLeft = UDim.new(0, 5)
	lbPad.PaddingRight = UDim.new(0, 5)
	lbPad.Parent = lockBadge

	local group = Instance.new("Frame")
	group.Name = title .. "Group"
	group.Size = UDim2.fromScale(1, 1)
	group.BackgroundTransparency = 1
	group.Visible = false
	group.ZIndex = Z.Content
	group.Parent = self._subTabBody

	local container = Instance.new("ScrollingFrame")
	container.Name = title .. "Page"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ScrollingDirection = Enum.ScrollingDirection.Y
	container.ScrollBarThickness = 0
	container.AutomaticCanvasSize = Enum.AutomaticSize.Y
	container.CanvasSize = UDim2.new(0, 0, 0, 0)
	container.ZIndex = Z.Content
	container.Parent = group

	local cpad = Instance.new("UIPadding")
	cpad.Name = "PagePadding"
	cpad.PaddingTop = UDim.new(0, 2)
	cpad.PaddingLeft = UDim.new(0, 2)
	cpad.PaddingRight = UDim.new(0, DexUI.Config.ShowScrollbars and 12 or 4)
	cpad.PaddingBottom = UDim.new(0, 6)
	cpad.Parent = container
	DexUI._PagePaddings = DexUI._PagePaddings or setmetatable({}, { __mode = "k" })
	DexUI._PagePaddings[cpad] = true

	local clayout = Instance.new("UIListLayout")
	clayout.Name = "PageLayout"
	clayout.Padding = UDim.new(0, 8)
	clayout.SortOrder = Enum.SortOrder.LayoutOrder
	clayout.Parent = container

	Core.AddScrollbar(container)
	Core.AddContentScrollThumb(container, clayout, group, jan)
	Core.AddEmptyState(container, group, jan)

	local sub = setmetatable({
		Name = title,
		_page = container,
		_window = self._window,
		_janitor = jan,
		_parentTab = self,
		_parentTabName = self.Name,
		_subTabIdx = idx,
		Button = btn,
		Label = lbl,
		Icon = ic,
		LockIcon = lockIc,
		LockBadge = lockBadge,
		Container = container,
		Group = group,
		Selected = false,
		_locked = false,
		_lockReason = opts.LockReason,
		_lockBadge = opts.LockBadge,
		_lastLockNotifyAt = 0,
	}, Tab)

	function sub:_EnsureGroupLockOverlay()
		if self._groupLockOverlay then
			return self._groupLockOverlay
		end
		local blocker = Instance.new("TextButton")
		blocker.Name = "SubTabLockOverlay"
		blocker.Text = ""
		blocker.AutoButtonColor = false
		blocker.BackgroundColor3 = DexUI.Theme.Background
		blocker.BackgroundTransparency = 0.25
		blocker.BorderSizePixel = 0
		blocker.Size = UDim2.fromScale(1, 1)
		blocker.ZIndex = Z.Content + 20
		blocker.Visible = false
		blocker.Parent = group
		Core.Role(blocker, "Background")
		Core.Corner(blocker, 10)

		local card = Instance.new("Frame")
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Position = UDim2.fromScale(0.5, 0.5)
		card.Size = UDim2.fromOffset(310, 128)
		card.BackgroundColor3 = DexUI.Theme.Surface
		card.BackgroundTransparency = 0.1
		card.BorderSizePixel = 0
		card.ZIndex = blocker.ZIndex + 1
		card.Parent = blocker
		Core.Role(card, "Surface")
		Core.Corner(card, 12)
		local cStroke = Core.Stroke(card, DexUI.Theme.Accent, 1, 0.5)
		Core.Role(cStroke, "Accent")

		local badgeIc = Instance.new("ImageLabel")
		badgeIc.BackgroundTransparency = 1
		badgeIc.Image = Core.ResolveIcon("lock")
		badgeIc.ImageColor3 = DexUI.Theme.Accent
		Core.Role(badgeIc, "Accent")
		badgeIc.AnchorPoint = Vector2.new(0.5, 0)
		badgeIc.Position = UDim2.new(0.5, 0, 0, 16)
		badgeIc.Size = UDim2.fromOffset(22, 22)
		badgeIc.ZIndex = card.ZIndex + 1
		badgeIc.Parent = card

		local headLbl = Instance.new("TextLabel")
		headLbl.BackgroundTransparency = 1
		headLbl.FontFace = DexUI.Theme.Font
		headLbl.Text = title .. " Locked"
		headLbl.TextColor3 = DexUI.Theme.Text
		Core.Role(headLbl, "Text")
		headLbl.TextSize = 14
		headLbl.AnchorPoint = Vector2.new(0.5, 0)
		headLbl.Position = UDim2.new(0.5, 0, 0, 46)
		headLbl.Size = UDim2.new(1, -24, 0, 18)
		headLbl.ZIndex = card.ZIndex + 1
		headLbl.Parent = card

		local descLbl = Instance.new("TextLabel")
		descLbl.BackgroundTransparency = 1
		descLbl.FontFace = DexUI.Theme.Font
		descLbl.TextWrapped = true
		descLbl.Text = self._lockReason or "Upgrade to Paid key to unlock this section."
		descLbl.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLbl, "TextDim")
		descLbl.TextSize = 12
		descLbl.AnchorPoint = Vector2.new(0.5, 0)
		descLbl.Position = UDim2.new(0.5, 0, 0, 68)
		descLbl.Size = UDim2.new(1, -28, 0, 44)
		descLbl.TextYAlignment = Enum.TextYAlignment.Top
		descLbl.ZIndex = card.ZIndex + 1
		descLbl.Parent = card

		self._groupLockOverlay = blocker
		self._groupLockDesc = descLbl
		return blocker
	end

	function sub:_NotifyLocked()
		local now = os.clock()
		if now - (self._lastLockNotifyAt or 0) >= 0.45 then
			self._lastLockNotifyAt = now
			DexUI:Notify({
				Title = self.Name .. " [Locked]",
				Text = self._lockReason or "This section is locked.",
				Type = "warning",
				Icon = "lock",
				Duration = 3.5,
			})
		end
		for index, dx in { 3, -2, 1, 0 } do
			Core.SafeDelay(index * 0.045, function()
				if btn.Parent and bpad.Parent then
					bpad.PaddingLeft = UDim.new(0, 7 + dx)
					bpad.PaddingRight = UDim.new(0, 7 - dx)
				end
			end)
		end
	end

	function sub:SetLocked(locked, reason, badgeText)
		locked = locked and true or false
		if reason ~= nil then
			self._lockReason = reason
		end
		if badgeText ~= nil then
			self._lockBadge = badgeText
		end
		self._locked = locked
		lockIc.Visible = locked
		local badgeStr = self._lockBadge and tostring(self._lockBadge) or ""
		lockBadge.Text = badgeStr
		lockBadge.Visible = locked and badgeStr ~= ""
		lbl.TextTransparency = locked and 0.38 or 0
		if ic then
			ic.ImageTransparency = locked and 0.38 or 0
		end
		if self._groupLockDesc then
			self._groupLockDesc.Text = self._lockReason or "Upgrade to Paid key to unlock this section."
		end
		if self._parentTab._updateSubTabScrollbar then
			self._parentTab._updateSubTabScrollbar()
		end
		if locked and self._parentTab.SelectedSubTab == idx then
			local fallbackIdx = nil
			for i = 1, (self._parentTab._subTabCount or 0) do
				local cand = self._parentTab._subTabs[i]
				if cand and not cand._locked then
					fallbackIdx = i
					break
				end
			end
			if fallbackIdx then
				self._parentTab:SelectSubTab(fallbackIdx)
			else
				local overlay = self:_EnsureGroupLockOverlay()
				overlay.Visible = true
			end
		elseif not locked then
			if self._groupLockOverlay then
				self._groupLockOverlay.Visible = false
			end
			if not self._parentTab.SelectedSubTab then
				self._parentTab:SelectSubTab(idx)
			end
		elseif self._parentTab.SelectedSubTab == idx and self._groupLockOverlay then
			self._groupLockOverlay.Visible = true
		end
		if self._parentTab.SelectedSubTab and self._parentTab._syncSubIndicator then
			task.defer(function()
				if btn.Parent and self._parentTab._syncSubIndicator then
					self._parentTab._syncSubIndicator(false)
				end
			end)
		end
		return self
	end

	function sub:Lock(reason, badgeText)
		return self:SetLocked(true, reason, badgeText)
	end

	function sub:Unlock()
		return self:SetLocked(false)
	end

	function sub:IsLocked()
		return self._locked == true
	end

	function sub:BindLock(lock)
		if type(lock) ~= "table" or type(lock.Subscribe) ~= "function" then
			return self
		end
		if self._lockConn then
			pcall(function()
				self._lockConn:Disconnect()
			end)
			self._lockConn = nil
		end
		self._lockObj = lock
		local conn = lock:Subscribe(function(unlocked, reason)
			self:SetLocked(not unlocked, reason)
		end)
		self._lockConn = conn
		if conn and jan then
			jan:Add(conn)
		end
		self:SetLocked(not lock:IsUnlocked(), lock:GetReason())
		return self
	end

	self._subTabs[idx] = sub

	jan:Add(btn:GetPropertyChangedSignal("AbsolutePosition"):Connect(Core.SafeSignalFn(function()
		if self.SelectedSubTab == idx then
			self._syncSubIndicator(false)
		end
	end)))
	jan:Add(btn:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
		if self.SelectedSubTab == idx then
			self._syncSubIndicator(false)
		end
	end)))

	jan:Add(btn.MouseEnter:Connect(Core.SafeSignalFn(function()
		if idx ~= self.SelectedSubTab then
			Core.Tween(btn, { BackgroundTransparency = sub._locked and 0.97 or 0.94 }, 0.18)
		end
	end)))
	jan:Add(btn.MouseLeave:Connect(Core.SafeSignalFn(function()
		if idx ~= self.SelectedSubTab then
			Core.Tween(btn, { BackgroundTransparency = 1 }, 0.18)
		end
	end)))

	local downPos = nil
	jan:Add(btn.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			downPos = input.Position
		end
	end)))
	jan:Add(btn.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if
			(input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
			and downPos
		then
			if (input.Position - downPos).Magnitude < DRAG_THRESHOLD then
				self:SelectSubTab(idx)
			end
			downPos = nil
		end
	end)))

	if opts.Lock then
		sub:BindLock(opts.Lock)
	elseif opts.Locked then
		sub:Lock(opts.LockReason, opts.LockBadge)
	end

	if not self.SelectedSubTab and not sub:IsLocked() then
		self:SelectSubTab(idx)
	end

	return sub
end

function Tab:SelectSubTab(idx)
	local Fn = {}
	if not self._subTabs then
		return false
	end
	local target = self._subTabs[idx]
	if not target then
		return false
	end
	if target._locked then
		if type(target._NotifyLocked) == "function" then
			target:_NotifyLocked()
		end
		return false
	end
	local previous = self.SelectedSubTab
	if previous == idx then
		return true
	end

	self._subTabSwitchToken = (self._subTabSwitchToken or 0) + 1
	local myToken = self._subTabSwitchToken

	local direction = 0
	if previous then
		direction = (idx > previous) and 1 or -1
	end

	self.SelectedSubTab = idx
	local previousSub = previous and self._subTabs[previous]

	self._syncSubIndicator(previous ~= nil)

	for i, st in self._subTabs do
		local sel = (i == idx)
		st.Selected = sel
		if not sel then
			Core.Tween(st.Button, { BackgroundTransparency = 1 }, 0.18)
		end
		Core.Tween(st.Label, { TextColor3 = sel and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.26)
		if st.Icon then
			Core.Tween(st.Icon, { ImageColor3 = sel and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.26)
		end
	end

	for _, st in self._subTabs do
		if st ~= target and st ~= previousSub and st.Group.Visible then
			st.Group.Visible = false
		end
	end

	function Fn.playEnter()
		if self._subTabSwitchToken ~= myToken then
			return
		end
		target.Group.Visible = true
		if DexUI._Vfx and DexUI._Vfx.BumpVis then
			DexUI._Vfx.BumpVis()
		end
		target.Group.Position = UDim2.fromOffset(direction * 20, 0)
		Core.Tween(target.Group, {
			Position = UDim2.fromOffset(0, 0),
		}, SUBTAB_ENTER, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	if previousSub and previousSub.Group.Visible then
		local g = previousSub.Group
		Core.Tween(g, {
			Position = UDim2.fromOffset(-direction * 20, 0),
		}, SUBTAB_EXIT, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		Core.SafeDelay(SUBTAB_EXIT, function()
			if self._subTabSwitchToken ~= myToken then
				return
			end
			if g then
				g.Visible = false
			end
			Core.SafeDelay(SUBTAB_GAP, Fn.playEnter)
		end)
	else
		Fn.playEnter()
	end
end

function Tab:SelectSubTabByName(name)
	if not self._subTabs then
		return nil
	end
	for idx, st in self._subTabs do
		if st.Name == name then
			if self:SelectSubTab(idx) == false then
				return nil
			end
			return st
		end
	end
	return nil
end

function Core.AttachLockApi(api, opts)
	local Fn = {}
	local card = api.Instance
	if not card or not card:IsA("GuiObject") then
		return api
	end

	local state = {
		locked = false,
		reason = nil,
		overlay = nil,
		badge = nil,
		lock = nil,
		conn = nil,
	}
	api._lockState = state

	function Fn.buildOverlay()
		if state.overlay then
			return
		end

		local blocker = Instance.new("TextButton")
		blocker.Name = "LockOverlay"
		blocker.Text = ""
		blocker.AutoButtonColor = false
		blocker.BackgroundColor3 = DexUI.Theme.Background
		blocker.BackgroundTransparency = 0.45
		blocker.BorderSizePixel = 0
		blocker.Size = UDim2.fromScale(1, 1)
		blocker.ZIndex = (card.ZIndex or 0) + 20
		blocker.Parent = card
		Core.Corner(blocker, DexUI.Theme.CornerRadiusSm)

		local badge = Instance.new("ImageLabel")
		badge.Name = "LockBadge"
		badge.BackgroundTransparency = 1
		badge.Image = Core.ResolveIcon("lock")
		badge.ImageColor3 = DexUI.Theme.Text
		Core.Role(badge, "Text")
		badge.AnchorPoint = Vector2.new(0.5, 0.5)
		badge.Position = UDim2.new(0.5, 0, 0.5, 0)
		badge.Size = UDim2.fromOffset(18, 18)
		badge.ZIndex = blocker.ZIndex + 1
		badge.Parent = blocker

		blocker.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			DexUI:Notify({
				Title = api.Label or "Locked",
				Text = state.reason or "This feature is locked.",
				Type = "warning",
				Icon = "lock",
				Duration = 3,
			})
			local baseX = card.Position.X.Offset
			for index, dx in { 4, -3, 2, 0 } do
				Core.SafeDelay(index * 0.05, function()
					if blocker.Parent then
						Core.Tween(card, {
							Position = UDim2.new(
								card.Position.X.Scale,
								baseX + dx,
								card.Position.Y.Scale,
								card.Position.Y.Offset
							),
						}, 0.08)
					end
				end)
			end
		end))

		blocker.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(badge, { ImageColor3 = DexUI.Theme.Accent, Size = UDim2.fromOffset(20, 20) }, 0.12)
		end))
		blocker.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(badge, { ImageColor3 = DexUI.Theme.Text, Size = UDim2.fromOffset(18, 18) }, 0.12)
		end))

		state.overlay = blocker
		state.badge = badge
	end

	function api:SetLocked(locked, reason)
		locked = locked and true or false
		state.reason = reason or state.reason
		if state.locked == locked then
			if state.overlay and locked then
				state.overlay.Visible = true
			end
			return self
		end
		state.locked = locked
		if locked then
			Fn.buildOverlay()
			state.overlay.Visible = true
			state.overlay.BackgroundTransparency = 1
			Core.Tween(state.overlay, { BackgroundTransparency = 0.45 }, 0.18)
		elseif state.overlay then
			local overlay = state.overlay
			Core.Tween(overlay, { BackgroundTransparency = 1 }, 0.18)
			Core.SafeDelay(0.18, function()
				if overlay.Parent and not state.locked then
					overlay.Visible = false
				end
			end)
		end
		return self
	end

	function api:Lock(reason)
		return self:SetLocked(true, reason)
	end

	function api:Unlock()
		return self:SetLocked(false)
	end

	function api:IsLocked()
		return state.locked
	end

	function api:BindLock(lock)
		if type(lock) ~= "table" or type(lock.Subscribe) ~= "function" then
			return self
		end
		if state.conn then
			pcall(function()
				state.conn:Disconnect()
			end)
		end
		state.lock = lock
		state.conn = lock:Subscribe(function(unlocked, reason)
			api:SetLocked(not unlocked, reason)
		end)
		api:SetLocked(not lock:IsUnlocked(), lock:GetReason())
		return self
	end

	if opts then
		if opts.Lock then
			api:BindLock(opts.Lock)
		elseif opts.Locked then
			api:Lock(opts.LockReason)
		end
	end

	return api
end

function DexUI._NormOpts(idxOrOpts, maybeOpts)
	if type(idxOrOpts) == "string" then
		local copy = type(maybeOpts) == "table" and table.clone(maybeOpts) or {}
		if copy.Flag == nil then
			copy.Flag = idxOrOpts
		end
		if copy.Text == nil and copy.Title ~= nil then
			copy.Text = copy.Title
		end
		if copy.Description == nil and copy.Desc ~= nil then
			copy.Description = copy.Desc
		end
		if copy.Options == nil and copy.Values ~= nil then
			copy.Options = copy.Values
		end
		return copy
	end
	local opts = type(idxOrOpts) == "table" and idxOrOpts or {}
	if opts.Text == nil and opts.Title ~= nil then
		opts.Text = opts.Title
	end
	if opts.Description == nil and opts.Desc ~= nil then
		opts.Description = opts.Desc
	end
	if opts.Options == nil and opts.Values ~= nil then
		opts.Options = opts.Values
	end
	return opts
end

function Core.RegisterFlag(opts, api, kind)
	if api and api.Value == nil and type(api.Get) == "function" then
		local okVal, v = pcall(api.Get, api)
		if okVal then
			api.Value = v
		end
	end
	if api and api.SetValue == nil and type(api.Set) == "function" then
		api.SetValue = api.Set
	end
	local settingKey = opts.SettingKey or opts.Flag
	if opts.Flag then
		DexUI.Flags[opts.Flag] = api
		DexUI.Options[opts.Flag] = api
		api.Flag = opts.Flag
		api.SettingKey = settingKey
		api.Kind = kind
		api.Label = opts.Text or opts.Title or opts.Label or opts.Flag
	end
	local bound = DexUI._BoundSettings
	if bound and settingKey and not (bound.Ignore and bound.Ignore[settingKey]) and type(bound.Data) == "table" then
		local savedVal = bound.Data[settingKey]
		if savedVal ~= nil and not opts.SkipSavedLoad and type(api.Set) == "function" then
			local deserialized = Core.Deserialize(savedVal)
			if type(deserialized) == "table" or deserialized ~= api.Value then
				pcall(api.Set, api, deserialized, true)
			end
		elseif savedVal == nil and api.Value ~= nil then
			bound.Data[settingKey] = Core.Serialize(api.Value)
		end
		if type(api.OnChanged) == "function" and opts.AutoSave ~= false then
			local saveSeq = 0
			api:OnChanged(function(newVal)
				if kind == "Slider" then
					saveSeq += 1
					local seq = saveSeq
					bound.Data[settingKey] = Core.Serialize(newVal)
					Core.SafeDelay(0.18, function()
						if seq == saveSeq then
							DexUI:SaveSettings(settingKey, newVal)
						end
					end)
				else
					DexUI:SaveSettings(settingKey, newVal)
				end
			end)
		end
	end
	Core.AttachLockApi(api, opts)
	return api
end

function Tab:AddLabel(text)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = DexUI.Theme.FontRegular
	label.Text = text
	label.TextColor3 = DexUI.Theme.TextDim
	Core.Role(label, "TextDim")
	label.TextSize = 13
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.Size = UDim2.new(1, 0, 0, 16)
	label.ZIndex = Z.Content
	label.Parent = self._page

	return {
		Instance = label,
		Set = function(_, v)
			label.Text = v
		end,
		Get = function()
			return label.Text
		end,
		Destroy = function()
			label:Destroy()
		end,
	}
end

function Tab:AddSection(textOrOpts, maybeIcon)
	local Fn = {}
	local opts = type(textOrOpts) == "table" and textOrOpts or { Text = textOrOpts, Icon = maybeIcon }
	local text = tostring(opts.Text or "Section")
	local hasIcon = opts.Icon ~= nil and tostring(opts.Icon) ~= ""

	local holder = Instance.new("Frame")
	holder.Name = "Section"
	holder:SetAttribute("DexUISection", true)
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(1, 0, 0, 32)
	holder.ZIndex = Z.Content
	holder.Parent = self._page

	local holderPad = Instance.new("UIPadding")
	holderPad.PaddingTop = UDim.new(0, 6)
	holderPad.PaddingBottom = UDim.new(0, 2)
	holderPad.PaddingLeft = UDim.new(0, 4)
	holderPad.PaddingRight = UDim.new(0, 4)
	holderPad.Parent = holder

	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0, 0.5)
	row.Position = UDim2.new(0, 0, 0.5, 0)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Size = UDim2.fromOffset(0, 22)
	row.ZIndex = Z.Content
	row.Parent = holder

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.Parent = row

	if hasIcon then
		local img = Instance.new("ImageLabel")
		img.Name = "Icon"
		img.LayoutOrder = 1
		img.BackgroundTransparency = 1
		img.ImageColor3 = DexUI.Theme.Accent
		Core.Role(img, "Accent")
		img.ScaleType = Enum.ScaleType.Fit
		img.Size = UDim2.fromOffset(15, 15)
		img.ZIndex = Z.Content + 1
		img.Parent = row
		if DexUI._ApplyIcon then
			DexUI:_ApplyIcon(img, opts.Icon)
		else
			img.Image = Core.ResolveIcon(opts.Icon)
		end
	end

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.LayoutOrder = 2
	label.BackgroundTransparency = 1
	label.FontFace = DexUI.Theme.Font
	label.Text = text
	label.TextColor3 = DexUI.Theme.Text
	Core.Role(label, "Text")
	label.TextSize = 15
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.AutomaticSize = Enum.AutomaticSize.X
	label.Size = UDim2.fromOffset(0, 20)
	label.ZIndex = Z.Content + 1
	label.Parent = row

	if opts.Badge then
		local badgeCol = opts.BadgeColor or DexUI.Theme.Accent
		local badge = Instance.new("TextLabel")
		badge.Name = "Badge"
		badge.LayoutOrder = 3
		badge.BackgroundColor3 = badgeCol
		badge.BackgroundTransparency = 0.86
		badge.BorderSizePixel = 0
		badge.FontFace = DexUI.Theme.Font
		badge.Text = tostring(opts.Badge):gsub("^%l", string.upper)
		badge.TextColor3 = opts.BadgeColor or DexUI.Theme.Glow or DexUI.Theme.Accent
		badge.TextSize = 10
		badge.AutomaticSize = Enum.AutomaticSize.X
		badge.Size = UDim2.fromOffset(0, 17)
		badge.ZIndex = Z.Content + 1
		badge.Parent = row
		Core.Corner(badge, 8)
		local bStroke = Core.Stroke(badge, badgeCol, 1, 0.65)
		if not opts.BadgeColor then
			Core.Role(badge, "Glow")
			Core.Role(bStroke, "Accent")
		end
		local badgePad = Instance.new("UIPadding")
		badgePad.PaddingLeft = UDim.new(0, 8)
		badgePad.PaddingRight = UDim.new(0, 8)
		badgePad.Parent = badge
	end

	local rule = Instance.new("Frame")
	rule.Name = "Rule"
	rule.BackgroundColor3 = Color3.new(1, 1, 1)
	rule.BackgroundTransparency = 0.9
	rule.BorderSizePixel = 0
	rule.AnchorPoint = Vector2.new(0, 0.5)
	rule.Position = UDim2.new(0, 0, 0.5, 0)
	rule.Size = UDim2.fromOffset(0, 1)
	rule.Visible = false
	rule.ZIndex = Z.Content
	rule.Parent = holder
	local ruleGrad = Instance.new("UIGradient")
	ruleGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.85, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	ruleGrad.Parent = rule

	local page = self._page
	local collapsed = false
	local hiddenByUs = {}
	local hiddenSet = setmetatable({}, { __mode = "k" })
	local childConn = nil
	local owning = true
	local animToken = 0
	local childMeta = setmetatable({}, { __mode = "k" })

	local chevron = Instance.new("ImageLabel")
	chevron.Name = "Chevron"
	chevron.BackgroundTransparency = 1
	chevron.Image = Core.ResolveIcon("chevron-down")
	chevron.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(chevron, "TextDim")
	chevron.Size = UDim2.fromOffset(14, 14)
	chevron.AnchorPoint = Vector2.new(0.5, 0.5)
	chevron.Position = UDim2.new(1, -9, 0.5, 0)
	chevron.Rotation = opts.Collapsed == true and -90 or 0
	chevron.ZIndex = Z.Content + 1
	chevron.Parent = holder

	function Fn.fitRule()
		Core.RestoreIdentity()
		local okP, par = pcall(ReadInstParent, holder)
		if not okP or not par then
			return
		end
		local s = math.max(Core.GetUIScale(), 0.1)
		local x0 = (row.AbsoluteSize.X / s) + 12
		local x1 = (holder.AbsoluteSize.X / s) - 24
		local w = math.max(0, x1 - x0)
		rule.Position = UDim2.new(0, x0, 0.5, 0)
		rule.Size = UDim2.fromOffset(w, 1)
		rule.Visible = w > 12
	end
	local QueueFitRule
	QueueFitRule = function()
		Core.QueueLayout(Fn.fitRule)
	end
	row:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(QueueFitRule))
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(QueueFitRule))
	Core.QueueLayout(Fn.fitRule)

	local toggleButton = Instance.new("TextButton")
	toggleButton.Name = "Collapse"
	toggleButton.Text = ""
	toggleButton.AutoButtonColor = false
	toggleButton.BackgroundTransparency = 1
	toggleButton.Size = UDim2.fromScale(1, 1)
	toggleButton.ZIndex = Z.Content + 2
	toggleButton.Parent = holder

	function Fn.members()
		local list = {}
		local started = false
		local own = holder:GetAttribute("DexUISectionId")
		for _, child in page:GetChildren() do
			if child == holder then
				started = true
			elseif child:GetAttribute("DexUISection") then
				started = false
			elseif child:IsA("GuiObject") then
				local of = child:GetAttribute("DexUISectionOf")
				if (of ~= nil and of == own) or (of == nil and started) then
					list[#list + 1] = child
				end
			end
		end
		return list
	end

	function Fn.apply(state, animate)
		collapsed = state
		animToken += 1
		local myToken = animToken
		local scale = math.max(Core.GetUIScale(), 0.1)
		if DexUI._Vfx and DexUI._Vfx.BumpVis then
			DexUI._Vfx.BumpVis()
		end
		if state then
			for _, child in Fn.members() do
				if child.Visible and not hiddenSet[child] then
					hiddenSet[child] = true
					hiddenByUs[#hiddenByUs + 1] = child
				end
			end
			for index, child in hiddenByUs do
				if child.Parent then
					local meta = childMeta[child]
					if not meta then
						meta = { Auto = child.AutomaticSize, Clip = child.ClipsDescendants, Size = child.Size, LastH = nil }
						childMeta[child] = meta
					end
					local curH = child.AbsoluteSize.Y / scale
					if curH > 2 then
						meta.LastH = math.round(curH)
					elseif not meta.LastH and meta.Size.Y.Offset > 0 then
						meta.LastH = meta.Size.Y.Offset
					end
					if animate and index <= 14 and meta.LastH and meta.LastH > 0 then
						child.AutomaticSize = Enum.AutomaticSize.None
						child.ClipsDescendants = true
						child.Size = UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, math.max(1, math.round(child.AbsoluteSize.Y / scale)))
						Core.Tween(child, { Size = UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, 0) }, 0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
						Core.SafeDelay(0.21, function()
							if child.Parent and myToken == animToken and collapsed then
								child.Visible = false
								child.AutomaticSize = meta.Auto
								child.ClipsDescendants = meta.Clip
								child.Size = meta.Size
							end
						end)
					else
						child.Visible = false
					end
				end
			end
		else
			local restore = table.clone(hiddenByUs)
			table.clear(hiddenByUs)
			table.clear(hiddenSet)
			for index, child in restore do
				if child.Parent then
					local meta = childMeta[child] or { Auto = child.AutomaticSize, Clip = child.ClipsDescendants, Size = child.Size, LastH = nil }
					if animate and index <= 14 then
						local targetH = child:GetAttribute("DexUICardH") or meta.LastH or (meta.Size.Y.Offset > 0 and meta.Size.Y.Offset or nil)
						if not targetH then
							child.AutomaticSize = meta.Auto
							child.Visible = true
							targetH = math.max(36, math.round(child.AbsoluteSize.Y / scale))
							meta.LastH = targetH
						else
							child.Visible = true
						end
						child.AutomaticSize = Enum.AutomaticSize.None
						child.ClipsDescendants = true
						child.Size = UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, 0)
						Core.Tween(child, { Size = UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, targetH) }, 0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
						Core.SafeDelay(0.25, function()
							if child.Parent and myToken == animToken and not collapsed then
								child.AutomaticSize = meta.Auto
								child.ClipsDescendants = meta.Clip
								if meta.Auto ~= Enum.AutomaticSize.Y and meta.Auto ~= Enum.AutomaticSize.XY then
									child.Size = UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, child:GetAttribute("DexUICardH") or targetH)
								else
									child.Size = meta.Size
								end
							end
						end)
					else
						local cardH = child:GetAttribute("DexUICardH")
						child.AutomaticSize = meta.Auto
						child.ClipsDescendants = meta.Clip
						child.Size = cardH and UDim2.new(meta.Size.X.Scale, meta.Size.X.Offset, 0, cardH) or meta.Size
						child.Visible = true
					end
				end
			end
		end
		local targetRotation = state and -90 or 0
		if animate then
			Core.Tween(chevron, { Rotation = targetRotation }, 0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			Core.Tween(label, { TextColor3 = DexUI.Theme.Accent }, 0.1)
			Core.SafeDelay(0.12, function()
				if label.Parent then
					Core.Tween(label, { TextColor3 = DexUI.Theme.Text }, 0.3)
				end
			end)
		else
			chevron.Rotation = targetRotation
		end
	end

	toggleButton.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(chevron, { ImageColor3 = DexUI.Theme.Text }, 0.12)
	end))
	toggleButton.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(chevron, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
	end))
	toggleButton.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Fn.apply(not collapsed, true)
	end))

	if opts.Collapsed == true then
		collapsed = true
		childConn = page.ChildAdded:Connect(Core.SafeSignalFn(function(child)
			if not owning or child == holder then
				return
			end
			if child:GetAttribute("DexUISection") then
				owning = false
				if childConn then
					childConn:Disconnect()
					childConn = nil
				end
				return
			end
			if not child:IsA("GuiObject") then
				return
			end
			Core.SafeDefer(function()
				if not child.Parent or not holder.Parent or not collapsed then
					return
				end
				if child:GetAttribute("DexUISection") then
					return
				end
				local of = child:GetAttribute("DexUISectionOf")
				if of ~= nil and of ~= holder:GetAttribute("DexUISectionId") then
					return
				end
				if child.Visible and not hiddenSet[child] then
					if not childMeta[child] then
						childMeta[child] = { Auto = child.AutomaticSize, Clip = child.ClipsDescendants, Size = child.Size, LastH = nil }
					end
					hiddenSet[child] = true
					hiddenByUs[#hiddenByUs + 1] = child
					child.Visible = false
				end
			end)
		end))
		holder.Destroying:Connect(function()
			if childConn then
				childConn:Disconnect()
				childConn = nil
			end
		end)
		Core.SafeDefer(function()
			if holder.Parent and collapsed then
				Fn.apply(true, false)
			end
		end)
	end

	local api = {
		Instance = holder,
		Set = function(_, v)
			label.Text = tostring(v)
		end,
		SetCollapsed = function(_, state, instant)
			if (state == true) ~= collapsed then
				Fn.apply(state == true, instant ~= true)
			end
		end,
		IsCollapsed = function()
			return collapsed
		end,
		Owns = function(_, inst)
			return table.find(hiddenByUs, inst) ~= nil
		end,
		Destroy = function()
			if childConn then
				childConn:Disconnect()
				childConn = nil
			end
			holder:Destroy()
		end,
	}
	self._sectionList = self._sectionList or {}
	table.insert(self._sectionList, api)
	return api
end
function Tab:AddDivider()
	local holder = Instance.new("Frame")
	holder.Name = "Divider"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(1, 0, 0, 13)
	holder.ZIndex = Z.Content
	holder.Parent = self._page

	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0, 0.5)
	line.Position = UDim2.new(0, 0, 0.5, 0)
	line.Size = UDim2.new(1, 0, 0, 1)
	line.BackgroundColor3 = Color3.new(1, 1, 1)
	line.BackgroundTransparency = 0.92
	line.BorderSizePixel = 0
	line.ZIndex = Z.Content
	line.Parent = holder

	return {
		Instance = holder,
		Destroy = function()
			holder:Destroy()
		end,
	}
end

Tab.AddLine = Tab.AddDivider

function Tab:AddLineText(text)
	local Fn = {}
	text = tostring(text or "")

	local holder = Instance.new("Frame")
	holder.Name = "LineText"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(1, 0, 0, 20)
	holder.ZIndex = Z.Content
	holder.Parent = self._page

	local left = Instance.new("Frame")
	left.Name = "Left"
	left.AnchorPoint = Vector2.new(0, 0.5)
	left.Position = UDim2.fromScale(0, 0.5)
	left.Size = UDim2.new(0.5, -10, 0, 1)
	left.BackgroundColor3 = Color3.new(1, 1, 1)
	left.BackgroundTransparency = 0.92
	left.BorderSizePixel = 0
	left.ZIndex = Z.Content
	left.Parent = holder

	local right = Instance.new("Frame")
	right.Name = "Right"
	right.AnchorPoint = Vector2.new(1, 0.5)
	right.Position = UDim2.fromScale(1, 0.5)
	right.Size = UDim2.new(0.5, -10, 0, 1)
	right.BackgroundColor3 = Color3.new(1, 1, 1)
	right.BackgroundTransparency = 0.92
	right.BorderSizePixel = 0
	right.ZIndex = Z.Content
	right.Parent = holder

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.FontFace = DexUI.Theme.FontRegular
	label.Text = text
	label.TextColor3 = DexUI.Theme.TextDim
	Core.Role(label, "TextDim")
	label.TextSize = 12
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.Size = UDim2.fromOffset(0, 16)
	label.ZIndex = Z.Content + 1
	label.Parent = holder

	local gap = 10
	local minSide = 6
	local lastW = -1

	function Fn.relayout()
		Core.RestoreIdentity()
		local w = holder.AbsoluteSize.X / Core.GetUIScale()
		if w <= 0 or math.abs(w - lastW) < 1 then
			return
		end
		lastW = w

		local textW = Core.MeasureText(text, 12, w)
		local sideW = math.max((w - textW) / 2 - gap, minSide)
		left.Size = UDim2.new(0, sideW, 0, 1)
		right.Size = UDim2.new(0, sideW, 0, 1)
	end

	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Fn.relayout))
	Core.QueueLayout(Fn.relayout)

	return {
		Instance = holder,
		Set = function(_, v)
			text = tostring(v or "")
			label.Text = text
			lastW = -1
			Fn.relayout()
		end,
		Destroy = function()
			holder:Destroy()
		end,
	}
end

function Tab:AddParagraph(idxOrOpts, maybeOpts)
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local contentText = tostring(opts.Content or opts.Text or "")
	local titleAlignStr = tostring(opts.TitleAlignment or "Left")
	local titleXAlign = (titleAlignStr == "Middle" or titleAlignStr == "Center") and Enum.TextXAlignment.Center
		or (titleAlignStr == "Right" and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left)
	local rawContentAlign = opts.ContentAlignment
	local contentXAlign = Enum.TextXAlignment.Left
	if typeof(rawContentAlign) == "EnumItem" then
		contentXAlign = rawContentAlign
	elseif type(rawContentAlign) == "string" then
		contentXAlign = (rawContentAlign == "Middle" or rawContentAlign == "Center") and Enum.TextXAlignment.Center
			or (rawContentAlign == "Right" and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left)
	end

	local card = Core.BaseCard(self._page, 10)
	card.AutomaticSize = Enum.AutomaticSize.Y

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 12)
	pad.PaddingBottom = UDim.new(0, 12)
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = card

	local titleLabel
	if opts.Title then
		local titleRow = Instance.new("Frame")
		titleRow.BackgroundTransparency = 1
		titleRow.Size = UDim2.new(1, 0, 0, 18)
		titleRow.AutomaticSize = Enum.AutomaticSize.Y
		titleRow.LayoutOrder = 1
		titleRow.ZIndex = Z.Content + 1
		titleRow.Parent = card

		local rowLayout = Instance.new("UIListLayout")
		rowLayout.FillDirection = Enum.FillDirection.Horizontal
		rowLayout.HorizontalAlignment = titleXAlign == Enum.TextXAlignment.Center and Enum.HorizontalAlignment.Center
			or (titleXAlign == Enum.TextXAlignment.Right and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left)
		rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.Padding = UDim.new(0, 7)
		rowLayout.Parent = titleRow

		local iconAsset = opts.Icon and Core.ResolveIcon(opts.Icon) or ""
		if iconAsset ~= "" then
			local img = Instance.new("ImageLabel")
			img.BackgroundTransparency = 1
			img.Image = iconAsset
			img.ImageColor3 = DexUI.Theme.Text
			Core.Role(img, "Text")
			img.Size = UDim2.fromOffset(15, 15)
			img.LayoutOrder = 1
			img.ZIndex = Z.Content + 2
			img.Parent = titleRow
		end

		titleLabel = Instance.new("TextLabel")
		titleLabel.BackgroundTransparency = 1
		titleLabel.FontFace = DexUI.Theme.Font
		titleLabel.Text = opts.Title
		titleLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(titleLabel, "Text")
		titleLabel.TextSize = 14
		titleLabel.TextXAlignment = titleXAlign
		titleLabel.TextYAlignment = Enum.TextYAlignment.Center
		titleLabel.AutomaticSize = Enum.AutomaticSize.X
		titleLabel.Size = UDim2.fromOffset(0, 18)
		titleLabel.LayoutOrder = 2
		titleLabel.ZIndex = Z.Content + 2
		titleLabel.Parent = titleRow

	end

	local textLabel = Instance.new("TextLabel")
	textLabel.BackgroundTransparency = 1
	textLabel.FontFace = DexUI.Theme.FontRegular
	textLabel.Text = contentText
	textLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(textLabel, "TextDim")
	textLabel.TextSize = 13
	textLabel.TextWrapped = true
	textLabel.TextXAlignment = contentXAlign
	textLabel.AutomaticSize = Enum.AutomaticSize.Y
	textLabel.Size = UDim2.new(1, 0, 0, 16)
	textLabel.LayoutOrder = 2
	textLabel.ZIndex = Z.Content + 1
	textLabel.Parent = card

	local api
	api = {
		Instance = card,
		Value = contentText,
		Set = function(_, v, newTitle)
			local s = tostring(v or "")
			textLabel.Text = s
			api.Value = s
			if newTitle ~= nil and titleLabel then
				titleLabel.Text = tostring(newTitle)
			end
		end,
		SetValue = function(_, v, newTitle)
			api:Set(v, newTitle)
		end,
		Get = function()
			return textLabel.Text
		end,
		SetTitle = function(_, v)
			if titleLabel then
				titleLabel.Text = tostring(v)
			end
		end,
		Destroy = function()
			card:Destroy()
		end,
	}
	if opts.Flag then
		Core.RegisterFlag(opts, api, "Paragraph")
	end
	return api
end

function Tab:CreateParagraph(idxOrOpts, maybeOpts)
	return self:AddParagraph(idxOrOpts, maybeOpts)
end

do
	local Fn = {}
	local STATUS_COLORS = {
		idle = Color3.fromRGB(123, 130, 140),
		good = Color3.fromRGB(87, 211, 160),
		warn = Color3.fromRGB(240, 194, 100),
		bad = Color3.fromRGB(240, 120, 143),
	}

	function Fn.ClassifyStatus(value)
		local text = tostring(value or "")
		local low = string.lower(text)
		if string.find(text, "\u{1F7E2}", 1, true) then
			return "good"
		end
		if string.find(text, "\u{1F534}", 1, true) or string.find(text, "\u{1F7E1}", 1, true) then
			return "warn"
		end
		if low == "" or low == "none" or low == "idle" or low == "..." or low:find("^none") or low:find("^idle") or low:find("^%.%.%.") then
			return "idle"
		end
		if low:find("not spawned", 1, true) or low:find("not found", 1, true) or low:find("^no ") or low:find("^waiting") or low:find("^off") then
			return "idle"
		end
		if low:find("error", 1, true) or low:find("fail", 1, true) or low:find("cannot", 1, true) or low:find("can't", 1, true) or low:find("missing", 1, true) or low:find("lost", 1, true) or low:find("invalid", 1, true) then
			return "bad"
		end
		if low:find("resting", 1, true) or low:find("cooldown", 1, true) or low:find("needs", 1, true) or low:find("paused", 1, true) or low:find("stopped", 1, true) or low:find("limit", 1, true) then
			return "warn"
		end
		if low:find("^done") or low:find("complete", 1, true) or low:find("success", 1, true) or low:find("unlocked", 1, true) or low:find("equipped", 1, true) or low:find("finished", 1, true) or low:find("^spawned") or low:find("^ready") then
			return "good"
		end
		return "run"
	end

	function Tab:AddStatus(opts)
		local SubFn = {}
		opts = opts or {}
		local titleText = tostring(opts.Title or opts.Text or "Status")
		local valueText = tostring(opts.Value or opts.Content or "")
		if opts.Title and opts.Text and opts.Value == nil then
			valueText = tostring(opts.Text)
			titleText = tostring(opts.Title)
		end

		local card = Core.BaseCard(self._page, 10)
		card.AutomaticSize = Enum.AutomaticSize.Y

		local content = Instance.new("Frame")
		content.Name = "Content"
		content.BackgroundTransparency = 1
		content.AutomaticSize = Enum.AutomaticSize.Y
		content.Size = UDim2.new(1, 0, 0, 0)
		content.ZIndex = Z.Content + 1
		content.Parent = card

		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 11)
		pad.PaddingBottom = UDim.new(0, 11)
		pad.PaddingLeft = UDim.new(0, 26)
		pad.PaddingRight = UDim.new(0, 14)
		pad.Parent = content

		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 3)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = content

		local bar = Instance.new("Frame")
		bar.Name = "StatusBar"
		bar.BackgroundColor3 = DexUI.Theme.Accent
		bar.BorderSizePixel = 0
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.new(0, 12, 0.5, 0)
		bar.Size = UDim2.new(0, 3, 1, -20)
		bar.ZIndex = Z.Content + 2
		bar.Parent = card
		Core.Corner(bar, 2)

		local barHalo = Instance.new("ImageLabel")
		barHalo.Name = "StatusHalo"
		barHalo.BackgroundTransparency = 1
		barHalo.Image = "rbxassetid://127994770257821"
		barHalo.ImageColor3 = DexUI.Theme.Accent
		barHalo.ImageTransparency = 0.72
		barHalo.AnchorPoint = Vector2.new(0.5, 0.5)
		barHalo.Position = UDim2.fromScale(0.5, 0.5)
		barHalo.Size = UDim2.fromOffset(18, 34)
		barHalo.ZIndex = Z.Content + 1
		barHalo.Parent = bar

		local titleLabel = Instance.new("TextLabel")
		titleLabel.BackgroundTransparency = 1
		titleLabel.FontFace = DexUI.Theme.Font
		titleLabel.Text = titleText
		titleLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(titleLabel, "Text")
		titleLabel.TextSize = 13
		titleLabel.TextXAlignment = Enum.TextXAlignment.Left
		titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
		titleLabel.Size = UDim2.new(1, 0, 0, 16)
		titleLabel.LayoutOrder = 1
		titleLabel.ZIndex = Z.Content + 1
		titleLabel.Parent = content

		local valueLabel = Instance.new("TextLabel")
		valueLabel.BackgroundTransparency = 1
		valueLabel.FontFace = DexUI.Theme.Font
		valueLabel.Text = valueText
		valueLabel.TextColor3 = DexUI.Theme.TextDim
		valueLabel.TextSize = 12
		valueLabel.TextWrapped = true
		valueLabel.TextXAlignment = Enum.TextXAlignment.Left
		valueLabel.AutomaticSize = Enum.AutomaticSize.Y
		valueLabel.Size = UDim2.new(1, 0, 0, 14)
		valueLabel.LayoutOrder = 2
		valueLabel.Visible = valueText ~= ""
		valueLabel.ZIndex = Z.Content + 1
		valueLabel.Parent = content

		local current = nil
		local pulse = nil
		function SubFn.paint(state, instant)
			if state == current then
				return
			end
			current = state
			local color = STATUS_COLORS[state] or DexUI.Theme.Accent
			local role = state == "run" and "Accent" or nil
			bar:SetAttribute(ROLE_ATTR, role)
			RoleRegistry[bar] = role
			local tint = state == "idle" and DexUI.Theme.TextDim or (state == "run" and DexUI.Theme.Accent or color)
			local tintRole = state == "idle" and "TextDim" or (state == "run" and "Accent" or nil)
			valueLabel:SetAttribute(ROLE_ATTR, tintRole)
			RoleRegistry[valueLabel] = tintRole
			if instant then
				bar.BackgroundColor3 = color
				barHalo.ImageColor3 = color
				valueLabel.TextColor3 = tint
			else
				Core.Tween(bar, { BackgroundColor3 = color }, 0.25)
				Core.Tween(barHalo, { ImageColor3 = color }, 0.25)
				Core.Tween(valueLabel, { TextColor3 = tint }, 0.25)
			end
			if pulse then
				pulse:Cancel()
				pulse = nil
			end
			bar.BackgroundTransparency = state == "idle" and 0.55 or 0
			barHalo.ImageTransparency = state == "idle" and 0.9 or 0.68
			if state == "run" then
				pulse = TweenService:Create(
					bar,
					TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ BackgroundTransparency = 0.6 }
				)
				pulse:Play()
			end
		end
		SubFn.paint(opts.State or Fn.ClassifyStatus(valueText), true)

		card.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(bar, { Size = UDim2.new(0, 4, 1, -14) }, 0.15)
		end))
		card.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(bar, { Size = UDim2.new(0, 3, 1, -20) }, 0.2)
		end))

		local lockedState = opts.State
		return {
			Instance = card,
			Set = function(_, v, state)
				local newText = tostring(v or "")
				local changed = newText ~= valueLabel.Text
				valueLabel.Text = newText
				valueLabel.Visible = valueLabel.Text ~= ""
				SubFn.paint(state or lockedState or Fn.ClassifyStatus(v), false)
				if changed and valueLabel.Visible then
					valueLabel.TextTransparency = 0.65
					Core.Tween(valueLabel, { TextTransparency = 0 }, 0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				end
			end,
			Get = function()
				return valueLabel.Text
			end,
			SetTitle = function(_, v)
				titleLabel.Text = tostring(v or "")
			end,
			SetState = function(_, state)
				lockedState = state
				SubFn.paint(state or Fn.ClassifyStatus(valueLabel.Text), false)
			end,
			Destroy = function()
				if pulse then
					pulse:Cancel()
				end
				card:Destroy()
			end,
		}
	end
end

function Core.BuildStarRow(parent, layoutOrder, maxStars, starColor, starSize, default)
	local Fn = {}
	local starOutline = Core.ResolveIcon("Phosphor:star")
	local starFilled = Core.ResolveIcon("Material:star")

	local row = Instance.new("Frame")
	row.Name = "Stars"
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, starSize)
	row.LayoutOrder = layoutOrder
	row.ZIndex = Z.Content + 1
	row.Parent = parent

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row

	local stars = {}
	local selected = math.clamp(default or 0, 0, maxStars)

	function Fn.paint(previewCount)
		local count = previewCount or selected
		for i, button in stars do
			local on = i <= count
			button.Image = on and starFilled or starOutline
			Core.Tween(button, { ImageColor3 = on and starColor or DexUI.Theme.TextDim }, 0.12)
		end
	end

	for i = 1, maxStars do
		local button = Instance.new("ImageButton")
		button.Name = "Star" .. i
		button.BackgroundTransparency = 1
		button.AutoButtonColor = false
		button.Image = starOutline
		button.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(button, "TextDim")
		button.Size = UDim2.fromOffset(starSize, starSize)
		button.LayoutOrder = i
		button.ZIndex = Z.Content + 2
		button.Parent = row

		button.MouseEnter:Connect(Core.SafeSignalFn(function()
			Fn.paint(i)
		end))
		button.MouseLeave:Connect(Core.SafeSignalFn(function()
			Fn.paint()
		end))
		button.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			selected = i
			Fn.paint()
		end))

		stars[i] = button
	end
	Fn.paint()

	return {
		Row = row,
		Get = function()
			return selected
		end,
		Set = function(v)
			selected = math.clamp(v or 0, 0, maxStars)
			Fn.paint()
		end,
		Nudge = function()
			for _, button in stars do
				Core.Tween(button, { Rotation = 8 }, 0.08)
			end
			Core.SafeDelay(0.06, function()
				for _, button in stars do
					Core.Tween(button, { Rotation = 0 }, 0.12)
				end
			end)
		end,
	}
end

function Core.NormalizeFeedbackText(text)
	local invisibleChars = {
		["\226\128\139"] = "",
		["\226\128\142"] = "",
		["\226\128\143"] = "",
		["\239\187\191"] = "",
		["\194\173"] = "",
	}
	for char, replacement in invisibleChars do
		text = text:gsub(char, replacement)
	end
	text = text:gsub("%s+", " ")
	text = text:gsub("^%s+", "")
	text = text:gsub("%s+$", "")
	return text
end

local FeedbackEvasionPatterns = {
	{ pattern = "d%s*i%s*s%s*c%s*o%s*r%s*d", name = "discord" },
	{ pattern = "t%s*e%s*l%s*e%s*g%s*r%s*a%s*m", name = "telegram" },
	{ pattern = "w%s*h%s*a%s*t%s*s%s*a%s*p%s*p", name = "whatsapp" },
	{ pattern = "h%s*t%s*t%s*p", name = "http" },
	{ pattern = "h%s*t%s*t%s*p%s*s", name = "https" },
	{ pattern = "w%s*w%s*w", name = "www" },
	{ pattern = "c%s*o%s*m", name = "com" },
	{ pattern = "o%s*r%s*g", name = "org" },
	{ pattern = "n%s*e%s*t", name = "net" },
	{ pattern = ".%s*g%s*g", name = ".gg" },
	{ pattern = ".%s*c%s*o%s*m", name = ".com" },
	{ pattern = "/%s*i%s*n%s*v%s*i%s*t%s*e", name = "/invite" },
	{ pattern = "d%s*o%s*t%s*%s*c%s*o%s*m", name = "dot com" },
	{ pattern = "a%s*t%s*%s*%s*h%s*e%s*r%s*e", name = "@here" },
	{ pattern = "a%s*t%s*%s*%s*e%s*v%s*e%s*r%s*y%s*o%s*n%s*e", name = "@everyone" },
}

function Core.DetectFeedbackEvasion(text)
	for _, evasion in FeedbackEvasionPatterns do
		if text:match(evasion.pattern) then
			return true, evasion.name
		end
	end
	local dotCount, slashCount = 0, 0
	for i = 1, #text do
		local char = text:sub(i, i)
		if char == "." then
			dotCount = dotCount + 1
		end
		if char == "/" then
			slashCount = slashCount + 1
		end
	end
	if dotCount >= 3 or slashCount >= 3 then
		return true, "suspicious link/invite"
	end
	return false, nil
end

local FeedbackAsciiMap = {
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡"] = "a",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â "] = "a",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â£"] = "a",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "a",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¤"] = "a",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â"] = "A",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬"] = "A",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¾ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "A",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡"] = "A",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¾"] = "A",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â©"] = "e",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¨"] = "e",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âª"] = "e",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â«"] = "e",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°"] = "E",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¹ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â "] = "E",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â "] = "E",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¹"] = "E",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â­"] = "i",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬"] = "i",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â®"] = "i",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¯"] = "i",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â"] = "I",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¾ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "I",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â½"] = "I",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â"] = "I",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â³"] = "o",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â²"] = "o",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âµ"] = "o",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â´"] = "o",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¶"] = "o",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦ÃƒÂ¢Ã¢â€šÂ¬Ã…â€œ"] = "O",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¾ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "O",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "O",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â"] = "O",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã¢â‚¬Å“"] = "O",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âº"] = "u",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¹"] = "u",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â»"] = "u",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¼"] = "u",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡"] = "U",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¾ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢"] = "U",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âº"] = "U",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã¢â‚¬Å“"] = "U",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â§"] = "c",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡"] = "C",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â±"] = "n",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¾Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¹ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã¢â‚¬Å“"] = "N",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â°"] = " ",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âº"] = " ",
	["ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Âª"] = " ",
}

local FeedbackAllowedChars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,!?;:()[]{}@#%&*+-=/_\"'"

function Core.SanitizeFeedbackText(text)
	if not text or text == "" then
		return "_No message_"
	end

	text = Core.NormalizeFeedbackText(text)

	local hasEvasion, evasionType = Core.DetectFeedbackEvasion(text)
	if hasEvasion then
		return "[Message blocked - " .. evasionType .. "]"
	end

	text = text:gsub("@everyone", "@\226\128\139everyone")
	text = text:gsub("@here", "@\226\128\139here")
	text = text:gsub("<@!?(%d+)>", "[user]")
	text = text:gsub("<@&(%d+)>", "[role]")

	text = text:gsub("d[iI][sS][cC][oO][rR][dD]%.?[gG][gG]%s*/?%s*[%w%-_]+", "[invite removed]")
	text = text:gsub(
		"d[iI][sS][cC][oO][rR][dD]%.?[cC][oO][mM]%s*/?%s*[iI][nN][vV][iI][tT][eE]%s*/?%s*[%w%-_]+",
		"[invite removed]"
	)
	text = text:gsub("https?%s*:%s*//%s*[%w%-%.]+%s*%.%s*[%w]+[%w%-%./?=&%%]*", "[link removed]")
	text = text:gsub("www%s*%.%s*[%w%-]+%s*%.%s*[%w]+", "[link removed]")
	text = text:gsub("t[eE][lL][eE][gG][rR][aA][mM]%.?%s*[mM][eE]%s*/%s*[%w%-_]+", "[invite removed]")

	for old, new in FeedbackAsciiMap do
		text = text:gsub(old, new)
	end

	local cleaned = ""
	for i = 1, #text do
		local char = text:sub(i, i)
		if FeedbackAllowedChars:find(char, 1, true) then
			cleaned = cleaned .. char
		else
			cleaned = cleaned .. " "
		end
	end
	text = cleaned

	text = text:gsub("%s+", " ")
	text = text:gsub("^%s+", "")
	text = text:gsub("%s+$", "")

	local hasEvasionAfter = Core.DetectFeedbackEvasion(text)
	if hasEvasionAfter then
		return "[Message blocked - suspicious content]"
	end

	if #text > 500 then
		text = text:sub(1, 500) .. "..."
	end

	return text
end

function DexUI:SanitizeText(text, opts)
	opts = opts or {}
	local maxLength = opts.MaxLength or 500

	if not text or text == "" then
		return "", false, nil
	end

	local normalized = Core.NormalizeFeedbackText(tostring(text))
	local hasEvasion, evasionType = Core.DetectFeedbackEvasion(normalized)
	if hasEvasion then
		return "", true, evasionType
	end

	local cleaned = Core.SanitizeFeedbackText(text)
	if cleaned == "_No message_" then
		return "", false, nil
	end
	if cleaned:find("^%[Message blocked") then
		return "", true, "blocked content"
	end

	if #cleaned > maxLength then
		cleaned = cleaned:sub(1, maxLength)
	end

	return cleaned, false, nil
end

local FEEDBACK_WEBHOOK_COOLDOWN = 30
local LastFeedbackWebhookAt = 0

function DexUI:SendFeedbackWebhook(webhookUrl, stars, message, opts)
	opts = opts or {}
	stars = math.clamp(math.floor((stars or 0) + 0.5), 0, 5)

	local now = os.clock()
	if now - LastFeedbackWebhookAt < FEEDBACK_WEBHOOK_COOLDOWN then
		self:Notify({
			Title = "Feedback",
			Text = string.format(
				"Please wait %ds before sending more feedback.",
				math.ceil(FEEDBACK_WEBHOOK_COOLDOWN - (now - LastFeedbackWebhookAt))
			),
			Type = "warning",
			Duration = 3,
		})
		return false
	end

	if not webhookUrl or webhookUrl == "" then
		self:Notify({
			Title = "Feedback",
			Text = "No webhook configured.",
			Type = "warning",
			Duration = 4,
		})
		return false
	end

	local httpRequest = Core.ResolveRequestFn()
	if not httpRequest then
		self:Notify({
			Title = "Feedback",
			Text = "Your executor doesn't support HTTP requests.",
			Type = "error",
			Duration = 4,
		})
		return false
	end

	local normalizedMessage = Core.NormalizeFeedbackText(message or "")
	local hasEvasion = Core.DetectFeedbackEvasion(normalizedMessage)
	local cleanMessage = Core.SanitizeFeedbackText(message)

	if hasEvasion or cleanMessage:find("blocked") then
		LastFeedbackWebhookAt = now
		self:Notify({
			Title = "Blocked",
			Text = "Unallowed content detected.",
			Type = "error",
			Duration = 4,
		})
		return false
	end

	LastFeedbackWebhookAt = now

	local starDisplay = string.rep("\226\152\133", stars) .. string.rep("\226\152\134", 5 - stars)
	local embedColor = opts.Color or 0xFFC440
	local hasInvite = cleanMessage:find("%[invite removed%]") or cleanMessage:find("%[link removed%]")

	local body = HttpService:JSONEncode({
		allowed_mentions = { parse = {} },
		embeds = {
			{
				title = opts.Title or "New UI Feedback",
				description = starDisplay .. "  (" .. stars .. "/5)",
				color = embedColor,
				fields = {
					{ name = "Message", value = cleanMessage, inline = false },
				},
				footer = { text = hasInvite and "Invites removed" or "Submitted anonymously" },
				timestamp = DateTime.now():ToIsoDate(),
			},
		},
	})

	Core.SafeSpawn(function()
		local ok, err = pcall(httpRequest, {
			Url = webhookUrl,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = body,
		})
		self:Notify({
			Title = ok and "Feedback Sent" or "Failed to Send",
			Text = ok and "Thanks for rating the UI!" or tostring(err),
			Type = ok and "success" or "error",
			Duration = 3,
		})
	end)

	return true
end

function Core.BuildFeedbackRow(parent, layoutOrder, rowH, placeholder, buttonIcon)
	local row = Instance.new("Frame")
	row.Name = "Feedback"
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, rowH)
	row.LayoutOrder = layoutOrder
	row.ZIndex = Z.Content + 1
	row.Parent = parent

	local pill = Instance.new("Frame")
	pill.Name = "Pill"
	pill.BackgroundColor3 = Color3.new(1, 1, 1)
	pill.BackgroundTransparency = 0.95
	pill.BorderSizePixel = 0
	pill.Size = UDim2.new(1, -(rowH + 6), 1, 0)
	pill.ZIndex = Z.Content + 1
	pill.Parent = row
	Core.Corner(pill, 9)
	local pillStroke = Core.Stroke(pill, Color3.new(1, 1, 1), 1, 0.9)

	local pillPad = Instance.new("UIPadding")
	pillPad.PaddingLeft = UDim.new(0, 10)
	pillPad.PaddingRight = UDim.new(0, 10)
	pillPad.Parent = pill

	local box = Instance.new("TextBox")
	box.BackgroundTransparency = 1
	box.ClearTextOnFocus = false
	box.FontFace = DexUI.Theme.FontRegular
	box.PlaceholderText = placeholder or "Give us some feedback!"
	box.PlaceholderColor3 = DexUI.Tone("Faint")
	box.Text = ""
	box.TextColor3 = DexUI.Theme.Text
	Core.Role(box, "Text")
	box.TextSize = 13
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextYAlignment = Enum.TextYAlignment.Center
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.ClipsDescendants = true
	box.Size = UDim2.fromScale(1, 1)
	box.ZIndex = Z.Content + 2
	box.Parent = pill

	box.Focused:Connect(Core.SafeSignalFn(function()
		Core.Tween(pillStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)
	end))
	box.FocusLost:Connect(Core.SafeSignalFn(function()
		Core.Tween(pillStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.9 }, 0.18)
	end))

	local sendBtn = Instance.new("TextButton")
	sendBtn.Name = "Send"
	sendBtn.Text = ""
	sendBtn.AutoButtonColor = false
	sendBtn.BackgroundColor3 = Color3.new(1, 1, 1)
	sendBtn.BackgroundTransparency = 0.9
	sendBtn.BorderSizePixel = 0
	sendBtn.AnchorPoint = Vector2.new(1, 0)
	sendBtn.Position = UDim2.new(1, 0, 0, 0)
	sendBtn.Size = UDim2.fromOffset(rowH, rowH)
	sendBtn.ZIndex = Z.Content + 1
	sendBtn.Parent = row
	Core.Corner(sendBtn, 9)

	local sendIcon = Instance.new("ImageLabel")
	sendIcon.BackgroundTransparency = 1
	sendIcon.Image = Core.ResolveIcon(buttonIcon or "send")
	sendIcon.ImageColor3 = DexUI.Theme.Text
	Core.Role(sendIcon, "Text")
	sendIcon.Size = UDim2.fromOffset(12, 12)
	sendIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	sendIcon.Position = UDim2.fromScale(0.5, 0.5)
	sendIcon.ZIndex = Z.Content + 2
	sendIcon.Parent = sendBtn

	sendBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(sendBtn, { BackgroundTransparency = 0.8 }, 0.12)
	end))
	sendBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(sendBtn, { BackgroundTransparency = 0.9 }, 0.12)
	end))

	return { Row = row, Box = box, SendBtn = sendBtn }
end

function Tab:AddRating(opts)
	opts = opts or {}
	local maxStars = math.max(1, opts.MaxStars or 5)
	local starColor = opts.StarColor or DexUI.Status.warning
	local hasTitle = opts.Title and opts.Title ~= ""

	local card = Core.BaseCard(self._page, 10)
	card.AutomaticSize = Enum.AutomaticSize.Y

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = card

	if hasTitle then
		local titleLabel = Instance.new("TextLabel")
		titleLabel.BackgroundTransparency = 1
		titleLabel.FontFace = DexUI.Theme.Font
		titleLabel.Text = opts.Title
		titleLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(titleLabel, "Text")
		titleLabel.TextSize = 14
		titleLabel.TextXAlignment = Enum.TextXAlignment.Left
		titleLabel.Size = UDim2.new(1, 0, 0, 16)
		titleLabel.LayoutOrder = 1
		titleLabel.ZIndex = Z.Content + 1
		titleLabel.Parent = card

		self._window:_RegisterSearchable(self, opts.Title, card)
	end

	local starBar = Core.BuildStarRow(card, 2, maxStars, starColor, 20, opts.Default)
	local feedback = Core.BuildFeedbackRow(card, 3, 26, opts.Placeholder, opts.ButtonIcon)

	local clearOnSubmit = opts.ClearOnSubmit ~= false
	feedback.SendBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		local selected = starBar.Get()
		if selected <= 0 then
			starBar.Nudge()
			return
		end
		if opts.Callback then
			Core.SafeSpawn(opts.Callback, selected, feedback.Box.Text)
		end
		if opts.WebhookUrl then
			Core.SafeSpawn(function()
				DexUI:SendFeedbackWebhook(opts.WebhookUrl, selected, feedback.Box.Text, opts.WebhookOptions)
			end)
		end
		if clearOnSubmit then
			feedback.Box.Text = ""
			starBar.Set(opts.Default or 0)
		end
	end))

	return {
		Instance = card,
		Get = function()
			return starBar.Get(), feedback.Box.Text
		end,
		Set = function(_, newStars, newText)
			starBar.Set(newStars)
			if newText ~= nil then
				feedback.Box.Text = newText
			end
		end,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:AddButton(idxOrOpts, maybeOpts)
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local card = Core.BaseCard(self._page, height)
	local pressScale = Instance.new("UIScale")
	pressScale.Scale = 1
	pressScale.Parent = card

	local textX = Core.AddLeadingIcon(card, opts.Icon, height)
	Core.AddTitleDesc(card, textX, 44, opts.Text or "Button", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Button", card)

	local chev = Instance.new("ImageLabel")
	chev.BackgroundTransparency = 1
	chev.Image = Core.ResolveIcon("chevron-right")
	chev.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(chev, "TextDim")
	chev.Size = UDim2.fromOffset(14, 14)
	chev.AnchorPoint = Vector2.new(1, 0.5)
	chev.Position = UDim2.new(1, -16, 0.5, 0)
	chev.ZIndex = Z.Content + 1
	chev.Parent = card

	local click = Instance.new("TextButton")
	click.Text = ""
	click.AutoButtonColor = false
	click.BackgroundTransparency = 1
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = Z.Content + 3
	click.Parent = card

	click.MouseEnter:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
		Core.Tween(chev, { ImageColor3 = DexUI.Theme.Accent, Position = UDim2.new(1, -12, 0.5, 0) }, 0.16)
	end))
	click.MouseLeave:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
		Core.Tween(chev, { ImageColor3 = DexUI.Theme.TextDim, Position = UDim2.new(1, -16, 0.5, 0) }, 0.18)
	end))
	click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		if vfx and vfx.SpawnRipple then
			vfx.SpawnRipple(card, DexUI.Theme.Accent)
		end
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardPressAlpha() or 0.06 }, 0.08)
		Core.Tween(chev, { ImageColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent }, 0.08)
		Core.Tween(pressScale, { Scale = 0.985 }, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		Core.SafeDelay(0.08, function()
			if not card.Parent then
				return
			end
			Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.18)
			Core.Tween(chev, { ImageColor3 = DexUI.Theme.Text }, 0.18)
			Core.Tween(pressScale, { Scale = 1 }, 0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end)
		if opts.Callback then
			Core.SafeSpawn(opts.Callback)
		end
	end))

	return {
		Instance = card,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:CreateButton(idxOrOpts, maybeOpts)
	return self:AddButton(idxOrOpts, maybeOpts)
end

function Tab:AddCard(opts)
	opts = opts or {}
	local hasDesc = opts.Description and opts.Description ~= ""
	local rawMedia = opts.Image or opts.Icon
	local hasImage = (rawMedia and rawMedia ~= "") or opts.UserId ~= nil
	local hasButton = opts.ButtonText ~= nil and opts.ButtonText ~= ""
	local BUTTON_H, BUTTON_GAP, BUTTON_MARGIN = 32, 6, 4
	local buttonReserve = hasButton and (BUTTON_GAP + BUTTON_H + BUTTON_MARGIN) or 0

	local hasRating = type(opts.Rating) == "table"
	local RATING_LABEL_H, RATING_STAR_H, RATING_INPUT_H = 14, 20, 26
	local RATING_ROW_GAP, RATING_TOP_GAP, RATING_BOTTOM_MARGIN = 6, 10, 8
	local ratingHasTitle = hasRating and opts.Rating.Title and opts.Rating.Title ~= ""
	local ratingBlockH = 0
	if hasRating then
		local bodyH = (ratingHasTitle and (RATING_LABEL_H + RATING_ROW_GAP) or 0)
			+ RATING_STAR_H
			+ RATING_ROW_GAP
			+ RATING_INPUT_H
		ratingBlockH = RATING_TOP_GAP + bodyH + RATING_BOTTOM_MARGIN
	end

	local extraBottom = buttonReserve + ratingBlockH
	local topHeight = hasDesc and 54 or 40
	local height = topHeight + extraBottom
	local imgSize, imgPad = 34, 10

	local card = Core.BaseCard(self._page, height)
	local textX = 14

	if hasImage then
		local imgHolder = Instance.new("Frame")
		imgHolder.Name = "Image"
		imgHolder.AnchorPoint = Vector2.new(0, 0.5)
		imgHolder.Position = UDim2.fromOffset(10, topHeight / 2)
		imgHolder.Size = UDim2.fromOffset(imgSize, imgSize)
		imgHolder.BackgroundColor3 = DexUI.Theme.Background
		imgHolder.BackgroundTransparency = 0.25
		imgHolder.BorderSizePixel = 0
		imgHolder.ClipsDescendants = true
		imgHolder.ZIndex = Z.Content + 1
		imgHolder.Parent = card
		Core.Role(imgHolder, "Background")
		Core.Corner(imgHolder, DexUI.Theme.CornerRadiusSm)
		Core.Stroke(imgHolder, DexUI.Theme.Accent, 1, 0.65)

		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		local isRasterMedia = opts.UserId ~= nil or type(rawMedia) == "table" or (type(rawMedia) == "string" and rawMedia:match("^(rbxassetid://|rbxthumb://|https?://|game|thumb:|headshot:|%d+$)") ~= nil)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		if isRasterMedia then
			img.ScaleType = Enum.ScaleType.Crop
			img.Size = UDim2.fromScale(1, 1)
			img:SetAttribute("DexUINoTheme", true)
			Core.Corner(img, DexUI.Theme.CornerRadiusSm)
		else
			img.ScaleType = Enum.ScaleType.Fit
			img.Size = UDim2.fromScale(0.58, 0.58)
			img.ImageColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
			Core.Role(img, "Glow")
		end
		img.ZIndex = Z.Content + 2
		img.Parent = imgHolder

		if opts.UserId then
			Core.SafeSpawn(function()
				local ok, content = pcall(
					Players.GetUserThumbnailAsync,
					Players,
					opts.UserId,
					opts.ThumbnailType or Enum.ThumbnailType.HeadShot,
					opts.ThumbnailSize or Enum.ThumbnailSize.Size100x100
				)
				if ok and content and img.Parent then
					img.Image = content
				end
			end)
		elseif DexUI.LoadImageAsset then
			DexUI:LoadImageAsset(img, rawMedia, "Lucide:image")
		else
			img.Image = Core.ResolveIcon(rawMedia)
		end

		textX = 10 + imgSize + imgPad
	end

	local rightReserve = opts.Callback and 44 or 14
	Core.AddTitleDesc(card, textX, rightReserve, opts.Title or "Card", opts.Description, topHeight, extraBottom)
	self._window:_RegisterSearchable(self, opts.Title or "Card", card)

	if opts.Callback then
		local chev = Instance.new("ImageLabel")
		chev.BackgroundTransparency = 1
		chev.Image = Core.ResolveIcon("chevron-right")
		chev.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(chev, "TextDim")
		chev.Size = UDim2.fromOffset(14, 14)
		chev.AnchorPoint = Vector2.new(1, 0.5)
		chev.Position = UDim2.new(1, -16, 0.5, 0)
		chev.ZIndex = Z.Content + 1
		chev.Parent = card

		local click = Instance.new("TextButton")
		click.Text = ""
		click.AutoButtonColor = false
		click.BackgroundTransparency = 1
		click.Size = UDim2.fromScale(1, 1)
		click.ZIndex = Z.Content + 3
		click.Parent = card

		click.MouseEnter:Connect(Core.SafeSignalFn(function()
			local vfx = DexUI._Vfx
			Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
			Core.Tween(chev, { ImageColor3 = DexUI.Theme.Accent, Position = UDim2.new(1, -12, 0.5, 0) }, 0.16)
		end))
		click.MouseLeave:Connect(Core.SafeSignalFn(function()
			local vfx = DexUI._Vfx
			Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
			Core.Tween(chev, { ImageColor3 = DexUI.Theme.TextDim, Position = UDim2.new(1, -16, 0.5, 0) }, 0.18)
		end))
		click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			local vfx = DexUI._Vfx
			if vfx and vfx.SpawnRipple then
				vfx.SpawnRipple(card, DexUI.Theme.Accent)
			end
			Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardPressAlpha() or 0.06 }, 0.08)
			Core.SafeDelay(0.08, function()
				if card.Parent then
					Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.18)
				end
			end)
			Core.SafeSpawn(opts.Callback)
		end))
	end

	if hasButton then
		local footerBtn = Instance.new("TextButton")
		footerBtn.Name = "FooterButton"
		footerBtn.Text = ""
		footerBtn.AutoButtonColor = false
		footerBtn.BackgroundColor3 = Color3.new(1, 1, 1)
		footerBtn.BackgroundTransparency = 0.85
		footerBtn.BorderSizePixel = 0
		footerBtn.Position = UDim2.new(0, 10, 1, -(BUTTON_H + BUTTON_MARGIN))
		footerBtn.Size = UDim2.new(1, -20, 0, BUTTON_H)
		footerBtn.ZIndex = Z.Content + 1
		footerBtn.Parent = card
		Core.Corner(footerBtn, 8)
		local footerStroke = Core.Stroke(footerBtn, Color3.new(1, 1, 1), 1, 0.85)

		local footerLabel = Instance.new("TextLabel")
		footerLabel.BackgroundTransparency = 1
		footerLabel.FontFace = DexUI.Theme.Font
		footerLabel.Text = opts.ButtonText
		footerLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(footerLabel, "Text")
		footerLabel.TextSize = 13
		footerLabel.Size = UDim2.fromScale(1, 1)
		footerLabel.ZIndex = Z.Content + 2
		footerLabel.Parent = footerBtn

		footerBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(footerBtn, { BackgroundTransparency = 0.7 }, 0.12)
			Core.Tween(footerStroke, { Transparency = 0.7 }, 0.12)
		end))
		footerBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(footerBtn, { BackgroundTransparency = 0.85 }, 0.12)
			Core.Tween(footerStroke, { Transparency = 0.85 }, 0.12)
		end))
		footerBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			Core.Tween(footerBtn, { BackgroundTransparency = 0.55 }, 0.08)
			Core.SafeDelay(0.08, function()
				if footerBtn.Parent then
					Core.Tween(footerBtn, { BackgroundTransparency = 0.7 }, 0.18)
				end
			end)
			if opts.ButtonCallback then
				Core.SafeSpawn(opts.ButtonCallback)
			end
		end))
	end

	local ratingBar
	if hasRating then
		local ratingOpts = opts.Rating

		local ratingHolder = Instance.new("Frame")
		ratingHolder.Name = "Rating"
		ratingHolder.BackgroundTransparency = 1
		ratingHolder.Position = UDim2.new(0, 10, 1, -(ratingBlockH + buttonReserve))
		ratingHolder.Size = UDim2.new(1, -20, 0, ratingBlockH - RATING_BOTTOM_MARGIN)
		ratingHolder.ZIndex = Z.Content + 1
		ratingHolder.Parent = card

		local divider = Instance.new("Frame")
		divider.Name = "Divider"
		divider.BackgroundColor3 = Color3.new(1, 1, 1)
		divider.BackgroundTransparency = 0.94
		divider.BorderSizePixel = 0
		divider.Size = UDim2.new(1, 0, 0, 1)
		divider.ZIndex = Z.Content + 1
		divider.Parent = ratingHolder

		local ratingBody = Instance.new("Frame")
		ratingBody.BackgroundTransparency = 1
		ratingBody.Position = UDim2.new(0, 0, 0, RATING_TOP_GAP)
		ratingBody.Size = UDim2.new(1, 0, 1, -RATING_TOP_GAP)
		ratingBody.ZIndex = Z.Content + 1
		ratingBody.Parent = ratingHolder

		local ratingLayout = Instance.new("UIListLayout")
		ratingLayout.Padding = UDim.new(0, RATING_ROW_GAP)
		ratingLayout.SortOrder = Enum.SortOrder.LayoutOrder
		ratingLayout.Parent = ratingBody

		if ratingHasTitle then
			local ratingLabel = Instance.new("TextLabel")
			ratingLabel.BackgroundTransparency = 1
			ratingLabel.FontFace = DexUI.Theme.Font
			ratingLabel.Text = ratingOpts.Title
			ratingLabel.TextColor3 = DexUI.Theme.Text
			Core.Role(ratingLabel, "Text")
			ratingLabel.TextSize = 13
			ratingLabel.TextXAlignment = Enum.TextXAlignment.Left
			ratingLabel.Size = UDim2.new(1, 0, 0, RATING_LABEL_H)
			ratingLabel.LayoutOrder = 1
			ratingLabel.ZIndex = Z.Content + 1
			ratingLabel.Parent = ratingBody
		end

		local starBar = Core.BuildStarRow(
			ratingBody,
			2,
			math.max(1, ratingOpts.MaxStars or 5),
			ratingOpts.StarColor or DexUI.Status.warning,
			RATING_STAR_H,
			ratingOpts.Default
		)
		local feedback = Core.BuildFeedbackRow(ratingBody, 3, RATING_INPUT_H, ratingOpts.Placeholder, ratingOpts.ButtonIcon)

		local clearOnSubmit = ratingOpts.ClearOnSubmit ~= false
		feedback.SendBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			local sel = starBar.Get()
			if sel <= 0 then
				starBar.Nudge()
				return
			end
			if ratingOpts.Callback then
				Core.SafeSpawn(ratingOpts.Callback, sel, feedback.Box.Text)
			end
			if ratingOpts.WebhookUrl then
				Core.SafeSpawn(function()
					DexUI:SendFeedbackWebhook(ratingOpts.WebhookUrl, sel, feedback.Box.Text, ratingOpts.WebhookOptions)
				end)
			end
			if clearOnSubmit then
				feedback.Box.Text = ""
				starBar.Set(ratingOpts.Default or 0)
			end
		end))

		ratingBar = {
			Get = function()
				return starBar.Get(), feedback.Box.Text
			end,
			Set = function(newStars, newText)
				starBar.Set(newStars)
				if newText ~= nil then
					feedback.Box.Text = newText
				end
			end,
		}
	end

	return {
		Instance = card,
		Rating = ratingBar,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:AddGameCard(opts)
	opts = opts or {}
	local placeId = tonumber(opts.PlaceId) or game.PlaceId
	local card = Core.BaseCard(self._page, 72)
	card.ClipsDescendants = true
	self._window:_RegisterSearchable(self, opts.Title or "Game", card)

	local logoHolder = Instance.new("Frame")
	logoHolder.Name = "GameLogo"
	logoHolder.AnchorPoint = Vector2.new(0, 0.5)
	logoHolder.Position = UDim2.new(0, 14, 0.5, 0)
	logoHolder.Size = UDim2.fromOffset(50, 50)
	logoHolder.BackgroundColor3 = DexUI.Theme.Background
	logoHolder.BackgroundTransparency = 0.16
	logoHolder.BorderSizePixel = 0
	logoHolder.ClipsDescendants = true
	logoHolder.ZIndex = Z.Content + 2
	logoHolder.Parent = card
	Core.Role(logoHolder, "Background")
	Core.Corner(logoHolder, 12)
	if DexUI._Vfx and DexUI._Vfx.AddDirectionalStroke then
		DexUI._Vfx.AddDirectionalStroke(logoHolder, 1.4, 0.12, 0.6, 28, true, 0.72)
	else
		local logoStroke = Core.Stroke(logoHolder, DexUI.Theme.Accent, 1.2, 0.45)
		Core.Role(logoStroke, "Accent")
	end

	local logoHalo = Instance.new("ImageLabel")
	logoHalo.Name = "LogoHalo"
	logoHalo.BackgroundTransparency = 1
	logoHalo.AnchorPoint = Vector2.new(0, 0.5)
	logoHalo.Position = UDim2.new(0, 5, 0.5, 0)
	logoHalo.Size = UDim2.fromOffset(68, 68)
	logoHalo.Image = "rbxassetid://127994770257821"
	logoHalo.ImageColor3 = DexUI.Theme.Accent
	logoHalo.ImageTransparency = 0.68
	logoHalo.ZIndex = Z.Content + 1
	logoHalo.Parent = card
	Core.Role(logoHalo, "Accent")

	local logoFallback = Instance.new("ImageLabel")
	logoFallback.Name = "Fallback"
	logoFallback.BackgroundTransparency = 1
	logoFallback.AnchorPoint = Vector2.new(0.5, 0.5)
	logoFallback.Position = UDim2.fromScale(0.5, 0.5)
	logoFallback.Size = UDim2.fromOffset(24, 24)
	logoFallback.Image = Core.ResolveIcon("Lucide:gamepad-2")
	logoFallback.ImageColor3 = DexUI.Theme.Accent
	Core.Role(logoFallback, "Accent")
	logoFallback.ZIndex = Z.Content + 1
	logoFallback.Parent = logoHolder

	local logoImg = Instance.new("ImageLabel")
	logoImg.Name = "Icon"
	logoImg.BackgroundTransparency = 1
	logoImg.ScaleType = Enum.ScaleType.Crop
	logoImg.Size = UDim2.fromScale(1, 1)
	logoImg.ZIndex = Z.Content + 2
	logoImg.Parent = logoHolder
	Core.Corner(logoImg, 12)

	local imgSrc = opts.Image or ("game:" .. tostring(placeId))
	DexUI:LoadImageAsset(logoImg, imgSrc)
	Core.SafeSpawn(function()
		local t0 = os.clock()
		while logoImg.Parent and not logoImg.IsLoaded and os.clock() - t0 < 6 do
			task.wait(0.1)
		end
		if logoFallback.Parent and logoImg.IsLoaded then
			logoFallback.Visible = false
		end
	end)

	local badgeText = opts.Badge
	local badgeW = 0
	local badgeLbl
	if badgeText and badgeText ~= "" then
		badgeLbl = Instance.new("TextLabel")
		badgeLbl.Name = "Badge"
		badgeLbl.AnchorPoint = Vector2.new(1, 0.5)
		badgeLbl.Position = UDim2.new(1, -12, 0.5, 0)
		badgeLbl.BackgroundColor3 = DexUI.Theme.Accent
		badgeLbl.BackgroundTransparency = 0.85
		badgeLbl.BorderSizePixel = 0
		badgeLbl.FontFace = DexUI.Theme.Font
		badgeLbl.Text = tostring(badgeText)
		badgeLbl.TextColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
		badgeLbl.TextSize = 11
		badgeLbl.AutomaticSize = Enum.AutomaticSize.X
		badgeLbl.Size = UDim2.fromOffset(0, 22)
		badgeLbl.ZIndex = Z.Content + 2
		badgeLbl.Parent = card
		Core.Role(badgeLbl, "Glow")
		Core.Corner(badgeLbl, 7)
		local bStr = Core.Stroke(badgeLbl, DexUI.Theme.Accent, 1, 0.58)
		Core.Role(bStr, "Accent")
		local bp = Instance.new("UIPadding")
		bp.PaddingLeft = UDim.new(0, 10)
		bp.PaddingRight = UDim.new(0, 10)
		bp.Parent = badgeLbl
		badgeW = math.max(54, Core.MeasureText(tostring(badgeText), 11, 200) + 28)
	end

	local initialTitle = opts.Title or "Loading Game..."
	local initialDesc = opts.Description or ("Place Id: " .. tostring(placeId))
	local titleLbl, descLbl, refreshGameLayout = Core.AddTitleDesc(card, 76, function()
		if badgeLbl and badgeLbl.AbsoluteSize.X > 0 then
			return math.ceil(badgeLbl.AbsoluteSize.X / Core.GetUIScale()) + 20
		end
		return badgeW > 0 and (badgeW + 14) or 14
	end, initialTitle, initialDesc, 72)
	if badgeLbl then
		badgeLbl:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
			Core.RestoreIdentity()
			if refreshGameLayout then
				refreshGameLayout()
			end
		end))
	end

	if not opts.Title or not opts.Image then
		Core.SafeSpawn(function()
			local ok, info = pcall(function()
				return game:GetService("MarketplaceService"):GetProductInfo(placeId)
			end)
			if ok and type(info) == "table" then
				if not opts.Title and info.Name and titleLbl and titleLbl.Parent then
					titleLbl.Text = info.Name
				end
				if not opts.Image and info.IconImageAssetId and info.IconImageAssetId > 0 and logoImg and logoImg.Parent and not logoImg.IsLoaded then
					logoImg.Image = "rbxassetid://" .. tostring(info.IconImageAssetId)
				end
			end
		end)
	end

	return {
		Instance = card,
		Logo = logoImg,
		SetTitle = function(_, t)
			if titleLbl then
				titleLbl.Text = tostring(t or "")
			end
		end,
		SetDescription = function(_, d)
			if descLbl then
				descLbl.Text = tostring(d or "")
			end
		end,
		SetBadge = function(_, b)
			if badgeLbl then
				badgeLbl.Text = tostring(b or "")
			end
		end,
		SetImage = function(_, src)
			DexUI:LoadImageAsset(logoImg, src, "Lucide:gamepad-2")
		end,
		Destroy = function()
			card:Destroy()
		end,
	}
end

local CHANGELOG_TYPES = {
	Added = { Color = DexUI.Status.success, Icon = "plus" },
	Fixed = { Color = DexUI.Status.info, Icon = "wrench" },
	Changed = { Color = DexUI.Status.warning, Icon = "refresh-cw" },
	Removed = { Color = DexUI.Status.error, Icon = "minus" },
}

function Tab:AddChangelogEntry(opts)
	opts = opts or {}
	local version = opts.Version or "Update"
	local date = opts.Date
	local changes = opts.Changes or {}

	local PAD = 12
	local HEADER_H = 18
	local ROW_H = 22
	local ROW_GAP = 2
	local height = PAD * 2 + HEADER_H + (#changes > 0 and 8 or 0)

	local card = Core.BaseCard(self._page, height)
	card.AutomaticSize = Enum.AutomaticSize.Y
	self._window:_RegisterSearchable(self, version, card)

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, PAD)
	pad.PaddingBottom = UDim.new(0, PAD)
	pad.PaddingLeft = UDim.new(0, PAD)
	pad.PaddingRight = UDim.new(0, PAD)
	pad.Parent = card

	local versionLabel = Instance.new("TextLabel")
	versionLabel.BackgroundTransparency = 1
	versionLabel.FontFace = DexUI.Theme.Font
	versionLabel.Text = version
	versionLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(versionLabel, "Text")
	versionLabel.TextSize = 14
	versionLabel.TextXAlignment = Enum.TextXAlignment.Left
	versionLabel.TextTruncate = Enum.TextTruncate.AtEnd
	versionLabel.Size = UDim2.new(1, date and -90 or 0, 0, HEADER_H)
	versionLabel.ZIndex = Z.Content + 1
	versionLabel.Parent = card

	if date then
		local dateLabel = Instance.new("TextLabel")
		dateLabel.BackgroundTransparency = 1
		dateLabel.FontFace = DexUI.Theme.FontRegular
		dateLabel.Text = date
		dateLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(dateLabel, "TextDim")
		dateLabel.TextSize = 12
		dateLabel.TextXAlignment = Enum.TextXAlignment.Right
		dateLabel.AnchorPoint = Vector2.new(1, 0)
		dateLabel.Position = UDim2.new(1, 0, 0, 2)
		dateLabel.Size = UDim2.fromOffset(90, HEADER_H)
		dateLabel.ZIndex = Z.Content + 1
		dateLabel.Parent = card
	end

	local rowsHolder = Instance.new("Frame")
	rowsHolder.Name = "Rows"
	rowsHolder.BackgroundTransparency = 1
	rowsHolder.Position = UDim2.fromOffset(0, HEADER_H + 8)
	rowsHolder.Size = UDim2.new(1, 0, 0, 0)
	rowsHolder.AutomaticSize = Enum.AutomaticSize.Y
	rowsHolder.ZIndex = Z.Content + 1
	rowsHolder.Parent = card

	local rowsLayout = Instance.new("UIListLayout")
	rowsLayout.FillDirection = Enum.FillDirection.Vertical
	rowsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowsLayout.Padding = UDim.new(0, ROW_GAP)
	rowsLayout.Parent = rowsHolder

	for i, change in changes do
		local Fn = {}
		local kind = CHANGELOG_TYPES[change.Type] and change.Type or "Changed"
		local meta = CHANGELOG_TYPES[kind]

		local row = Instance.new("Frame")
		row.Name = "Row" .. i
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, ROW_H)
		row.AutomaticSize = Enum.AutomaticSize.Y
		row.LayoutOrder = i * 2 - 1
		row.ZIndex = Z.Content + 1
		row.Parent = rowsHolder

		local pill = Instance.new("Frame")
		pill.BackgroundColor3 = meta.Color
		pill.BackgroundTransparency = 0.85
		pill.BorderSizePixel = 0
		pill.AnchorPoint = Vector2.zero
		pill.Position = UDim2.fromOffset(0, 1)
		pill.Size = UDim2.fromOffset(66, 18)
		pill.ZIndex = Z.Content + 2
		pill.Parent = row
		Core.Corner(pill, 5)

		local pillLayout = Instance.new("UIListLayout")
		pillLayout.FillDirection = Enum.FillDirection.Horizontal
		pillLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		pillLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		pillLayout.Padding = UDim.new(0, 3)
		pillLayout.Parent = pill

		local pillIcon = Instance.new("ImageLabel")
		pillIcon.BackgroundTransparency = 1
		pillIcon.Image = Core.ResolveIcon(meta.Icon)
		pillIcon.ImageColor3 = meta.Color
		pillIcon.Size = UDim2.fromOffset(9, 9)
		pillIcon.LayoutOrder = 1
		pillIcon.ZIndex = Z.Content + 3
		pillIcon.Parent = pill

		local pillLabel = Instance.new("TextLabel")
		pillLabel.BackgroundTransparency = 1
		pillLabel.FontFace = DexUI.Theme.Font
		pillLabel.Text = tostring(kind):gsub("^%l", string.upper)
		pillLabel.TextColor3 = meta.Color
		pillLabel.TextSize = 9
		pillLabel.AutomaticSize = Enum.AutomaticSize.X
		pillLabel.Size = UDim2.fromOffset(0, 12)
		pillLabel.LayoutOrder = 2
		pillLabel.ZIndex = Z.Content + 3
		pillLabel.Parent = pill

		local changeLabel = Instance.new("TextLabel")
		changeLabel.BackgroundTransparency = 1
		changeLabel.FontFace = DexUI.Theme.FontRegular
		changeLabel.Text = tostring(change.Text or "")
		changeLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(changeLabel, "TextDim")
		changeLabel.TextSize = 12
		changeLabel.TextXAlignment = Enum.TextXAlignment.Left
		changeLabel.TextYAlignment = Enum.TextYAlignment.Top
		changeLabel.TextWrapped = true
		changeLabel.TextTruncate = Enum.TextTruncate.None
		changeLabel.AutomaticSize = Enum.AutomaticSize.Y
		changeLabel.Position = UDim2.fromOffset(76, 0)
		changeLabel.Size = UDim2.new(1, -76, 0, ROW_H)
		changeLabel.ZIndex = Z.Content + 2
		changeLabel.Parent = row

		function Fn.alignChangelogRow()
			local isMultiline = changeLabel.TextBounds.Y > 18
			if isMultiline then
				pill.AnchorPoint = Vector2.zero
				pill.Position = UDim2.fromOffset(0, 1)
				changeLabel.TextYAlignment = Enum.TextYAlignment.Top
			else
				pill.AnchorPoint = Vector2.new(0, 0.5)
				pill.Position = UDim2.new(0, 0, 0.5, 0)
				changeLabel.TextYAlignment = Enum.TextYAlignment.Center
			end
		end
		changeLabel:GetPropertyChangedSignal("TextBounds"):Connect(Core.SafeSignalFn(Fn.alignChangelogRow))
		Core.SafeDefer(Fn.alignChangelogRow)

		if i < #changes then
			local separator = Instance.new("Frame")
			separator.Name = "Separator" .. i
			separator.BackgroundColor3 = Color3.new(1, 1, 1)
			separator.BackgroundTransparency = 0.93
			separator.BorderSizePixel = 0
			separator.Size = UDim2.new(1, 0, 0, 1)
			separator.LayoutOrder = i * 2
			separator.ZIndex = Z.Content + 1
			separator.Parent = rowsHolder
		end
	end

	return {
		Instance = card,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:AddLoadoutGroup(opts)
	opts = opts or {}
	local title = opts.Title or "Loadout"
	local color = opts.Color or DexUI.Theme.Accent
	local icons = opts.Icons or {}
	local buttonText = opts.ButtonText or "Equip"

	local PAD = 12
	local HEADER_H = 16
	local ICON_SIZE = 44
	local ROW_GAP = 8
	local BUTTON_H = 30
	local GAP1, GAP2 = 8, 10
	local height = PAD * 2 + HEADER_H + GAP1 + ICON_SIZE + GAP2 + BUTTON_H

	local card = Core.BaseCard(self._page, height)
	self._window:_RegisterSearchable(self, title, card)

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, PAD)
	pad.PaddingBottom = UDim.new(0, PAD)
	pad.PaddingLeft = UDim.new(0, PAD)
	pad.PaddingRight = UDim.new(0, PAD)
	pad.Parent = card

	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(0, 0)
	header.Size = UDim2.new(1, 0, 0, HEADER_H)
	header.ZIndex = Z.Content + 1
	header.Parent = card

	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 1, 0.5, 0)
	dot.Size = UDim2.fromOffset(6, 6)
	dot.BackgroundColor3 = color
	dot.BorderSizePixel = 0
	dot.ZIndex = Z.Content + 2
	dot.Parent = header
	Core.Corner(dot, 3)
	if not opts.Color then
		Core.Role(dot, "Accent")
	end

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = tostring(title):gsub("^%l", string.upper)
	titleLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(titleLabel, "TextDim")
	titleLabel.TextSize = 12
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Position = UDim2.fromOffset(15, 0)
	titleLabel.Size = UDim2.new(1, -15, 1, 0)
	titleLabel.ZIndex = Z.Content + 2
	titleLabel.Parent = header

	local iconsRow = Instance.new("Frame")
	iconsRow.Name = "Icons"
	iconsRow.BackgroundTransparency = 1
	iconsRow.Position = UDim2.fromOffset(0, HEADER_H + GAP1)
	iconsRow.Size = UDim2.new(1, 0, 0, ICON_SIZE)
	iconsRow.ZIndex = Z.Content + 1
	iconsRow.Parent = card

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, ROW_GAP)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = iconsRow

	local slotCount = math.max(1, #icons)
	for i, iconAsset in icons do
		local slot = Instance.new("Frame")
		slot.Name = "Slot" .. i
		slot.BackgroundColor3 = Color3.new(1, 1, 1)
		slot.BackgroundTransparency = 0.95
		slot.BorderSizePixel = 0
		slot.ClipsDescendants = true
		slot.Size = UDim2.new(1 / slotCount, -ROW_GAP * (slotCount - 1) / slotCount, 1, 0)
		slot.LayoutOrder = i
		slot.ZIndex = Z.Content + 2
		slot.Parent = iconsRow
		Core.Corner(slot, DexUI.Theme.CornerRadiusSm)
		Core.Stroke(slot, Color3.new(1, 1, 1), 1, 0.94)

		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.ImageColor3 = color
		if not opts.Color then
			Core.Role(img, "Accent")
		end
		img.ScaleType = Enum.ScaleType.Fit
		img.Position = UDim2.fromOffset(8, 8)
		img.Size = UDim2.new(1, -16, 1, -16)
		img.ZIndex = Z.Content + 3
		img.Parent = slot
		if DexUI._ApplyIcon then
			DexUI:_ApplyIcon(img, iconAsset)
		else
			img.Image = Core.ResolveIcon(iconAsset)
		end
	end

	local btn = Instance.new("TextButton")
	btn.Name = "EquipButton"
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.BackgroundTransparency = 0.92
	btn.BorderSizePixel = 0
	btn.Position = UDim2.fromOffset(0, HEADER_H + GAP1 + ICON_SIZE + GAP2)
	btn.Size = UDim2.new(1, 0, 0, BUTTON_H)
	btn.ZIndex = Z.Content + 1
	btn.Parent = card
	Core.Corner(btn, 8)

	local btnLabel = Instance.new("TextLabel")
	btnLabel.BackgroundTransparency = 1
	btnLabel.FontFace = DexUI.Theme.Font
	btnLabel.Text = buttonText
	btnLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(btnLabel, "Text")
	btnLabel.TextSize = 12
	btnLabel.Size = UDim2.fromScale(1, 1)
	btnLabel.ZIndex = Z.Content + 2
	btnLabel.Parent = btn

	btn.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(btn, { BackgroundTransparency = 0.85 }, 0.12)
	end))
	btn.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(btn, { BackgroundTransparency = 0.92 }, 0.12)
	end))
	btn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		Core.Tween(btn, { BackgroundTransparency = 0.7 }, 0.08)
		Core.SafeDelay(0.08, function()
			if btn.Parent then
				Core.Tween(btn, { BackgroundTransparency = 0.85 }, 0.18)
			end
		end)
		if opts.Callback then
			Core.SafeSpawn(opts.Callback)
		end
	end))

	return {
		Instance = card,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:AddInfoGrid(opts)
	opts = opts or {}
	local title = opts.Title or "Info"
	local hasDesc = opts.Description and opts.Description ~= ""
	local items = opts.Items or {}
	local color = opts.Color
	local columns = opts.Columns or 2
	local delta = math.max(0, tonumber(DexUI.Config.TextSizeOffset) or 0)
	local hasAnyIcon = false
	for _, it in items do
		if it and it.Icon ~= nil and it.Icon ~= "" then
			hasAnyIcon = true
			break
		end
	end

	local PAD_Y = 12
	local PAD_R = 14
	local PAD_L = 14
	local TITLE_H = 18 + delta
	local DESC_H = hasDesc and (15 + delta) or 0
	local HEADER_H = hasDesc and (TITLE_H + 3 + DESC_H) or TITLE_H
	local CHIP_H = (hasAnyIcon and 50 or 44) + delta * 3
	local GRID_GAP = 8
	local rows = math.ceil(#items / columns)
	local gridH = rows > 0 and (rows * CHIP_H + (rows - 1) * GRID_GAP) or 0
	local height = PAD_Y * 2 + HEADER_H + (rows > 0 and (10 + gridH) or 0)

	local card = Core.BaseCard(self._page, height)
	card.AutomaticSize = Enum.AutomaticSize.Y
	self._window:_RegisterSearchable(self, title, card)

	local leftInset = 0
	if color then
		leftInset = 8
		local accent = Instance.new("Frame")
		accent.Name = "Accent"
		accent.BackgroundColor3 = color
		accent.BorderSizePixel = 0
		accent.Size = UDim2.new(0, 3, 1, -(PAD_Y * 2))
		accent.Position = UDim2.fromOffset(10, PAD_Y)
		accent.ZIndex = Z.Content + 2
		accent.Parent = card
		Core.Corner(accent, 2)
		Core.Role(accent, "Accent")
	end

	local body = Instance.new("Frame")
	body.Name = "GridBody"
	body.BackgroundTransparency = 1
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.Position = UDim2.fromOffset(leftInset, 0)
	body.Size = UDim2.new(1, -leftInset, 0, 0)
	body.ZIndex = Z.Content + 1
	body.Parent = card

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, PAD_Y)
	pad.PaddingBottom = UDim.new(0, PAD_Y)
	pad.PaddingLeft = UDim.new(0, PAD_L)
	pad.PaddingRight = UDim.new(0, PAD_R)
	pad.Parent = body

	local bodyLayout = Instance.new("UIListLayout")
	bodyLayout.FillDirection = Enum.FillDirection.Vertical
	bodyLayout.Padding = UDim.new(0, 4)
	bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bodyLayout.Parent = body

	local titleLabel = Instance.new("TextLabel")
	titleLabel.LayoutOrder = 1
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextWrapped = true
	titleLabel.AutomaticSize = Enum.AutomaticSize.Y
	titleLabel.Size = UDim2.new(1, 0, 0, TITLE_H)
	titleLabel.ZIndex = Z.Content + 1
	titleLabel.Parent = body

	if hasDesc then
		local descLabel = Instance.new("TextLabel")
		descLabel.LayoutOrder = 2
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = opts.Description
		descLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLabel, "TextDim")
		descLabel.TextSize = 12
		descLabel.TextWrapped = true
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextYAlignment = Enum.TextYAlignment.Top
		descLabel.AutomaticSize = Enum.AutomaticSize.Y
		descLabel.Size = UDim2.new(1, 0, 0, DESC_H)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = body
	end

	local chipValues = {}
	local chipIcons = {}
	local chipEntries = {}
	local currentItems = items
	local Fn = {}

	local grid = Instance.new("Frame")
	grid.Name = "Grid"
	grid.LayoutOrder = 3
	grid.BackgroundTransparency = 1
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.Size = UDim2.new(1, 0, 0, gridH)
	grid.Visible = rows > 0
	grid.ZIndex = Z.Content + 1
	grid.Parent = body

	local gridPad = Instance.new("UIPadding")
	gridPad.PaddingTop = UDim.new(0, 6)
	gridPad.Parent = grid

	local gridList = Instance.new("UIListLayout")
	gridList.FillDirection = Enum.FillDirection.Vertical
	gridList.Padding = UDim.new(0, GRID_GAP)
	gridList.SortOrder = Enum.SortOrder.LayoutOrder
	gridList.Parent = grid

	local allChips = {}
	local rowSyncFns = {}
	local relayoutConn

	function Fn.ensureEntryIcon(entry, itemColor, iconColor)
		if entry.IconBox then
			return entry.IconBox, entry.IconImg, entry.IconStroke
		end
		local iconBox = Instance.new("Frame")
		iconBox.Name = "ItemIconTile"
		iconBox.AnchorPoint = Vector2.new(0, 0.5)
		iconBox.Position = UDim2.new(0, 0, 0.5, 0)
		iconBox.Size = UDim2.fromOffset(30, 30)
		iconBox.BackgroundColor3 = DexUI.Theme.Surface
		iconBox.BackgroundTransparency = 0.2
		iconBox.BorderSizePixel = 0
		iconBox.ClipsDescendants = true
		iconBox.ZIndex = Z.Content + 3
		iconBox.Parent = entry.Chip
		Core.Role(iconBox, "Surface")
		Core.Corner(iconBox, 7)
		local iStroke = Core.Stroke(iconBox, itemColor or DexUI.Theme.Accent, 1, 0.62)
		if not itemColor then
			Core.Role(iStroke, "Accent")
		end

		local iconImg = Instance.new("ImageLabel")
		iconImg.Name = "ItemIcon"
		iconImg.BackgroundTransparency = 1
		iconImg.AnchorPoint = Vector2.new(0.5, 0.5)
		iconImg.Position = UDim2.fromScale(0.5, 0.5)
		iconImg.Size = UDim2.fromOffset(22, 22)
		iconImg.ScaleType = Enum.ScaleType.Fit
		iconImg.ZIndex = Z.Content + 4
		iconImg.Parent = iconBox
		if iconColor then
			iconImg.ImageColor3 = iconColor
		else
			iconImg.ImageColor3 = Color3.new(1, 1, 1)
			iconImg:SetAttribute("DexUINoTheme", true)
		end

		entry.IconBox = iconBox
		entry.IconImg = iconImg
		entry.IconStroke = iStroke
		if entry.Key then
			chipIcons[entry.Key] = iconImg
		end
		return iconBox, iconImg, iStroke
	end

	function Fn.setEntryIcon(entry, iconSpec, itemColor, iconColor)
		if not entry then
			return
		end
		local hasValid = iconSpec ~= nil and iconSpec ~= "" and iconSpec ~= false
		if hasValid then
			local iconBox, iconImg = Fn.ensureEntryIcon(entry, itemColor, iconColor)
			iconBox.Visible = true
			entry.TextWrap.Position = UDim2.new(0, 38, 0.5, 0)
			entry.TextWrap.Size = UDim2.new(1, -38, 0, 0)
			if DexUI._ApplyIcon then
				DexUI:_ApplyIcon(iconImg, iconSpec)
			else
				iconImg.Image = Core.ResolveIcon(iconSpec)
			end
		else
			if entry.IconBox then
				entry.IconBox.Visible = false
			end
			if entry.IconImg then
				entry.IconImg.Image = ""
			end
			entry.TextWrap.Position = UDim2.new(0, 0, 0.5, 0)
			entry.TextWrap.Size = UDim2.new(1, 0, 0, 0)
		end
		if entry.RowSync then
			Core.SafeDefer(entry.RowSync)
		end
	end

	function Fn.relayout()
		Core.RestoreIdentity()
		if not grid.Parent then
			return
		end
		local w = grid.AbsoluteSize.X / math.max(0.1, Core.GetUIScale())
		if w <= 0 then
			return
		end
		local cellW = math.max(40, math.floor((w - GRID_GAP * (columns - 1)) / columns))
		for _, c in allChips do
			c.Size = UDim2.new(0, cellW, 1, 0)
		end
		for _, syncFn in rowSyncFns do
			syncFn()
		end
	end

	function Fn.rebuild(list)
		currentItems = type(list) == "table" and list or {}
		for _, child in grid:GetChildren() do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
		chipValues = {}
		chipIcons = {}
		chipEntries = {}
		allChips = {}
		rowSyncFns = {}

		local anyIcon = false
		for _, it in currentItems do
			if it and it.Icon ~= nil and it.Icon ~= "" and it.Icon ~= false then
				anyIcon = true
				break
			end
		end
		local chipH = (anyIcon and 50 or 44) + delta * 3
		local nRows = math.ceil(#currentItems / columns)
		local gH = nRows > 0 and (nRows * chipH + (nRows - 1) * GRID_GAP) or 0
		grid.Visible = nRows > 0
		grid.Size = UDim2.new(1, 0, 0, gH)

		for r = 1, nRows do
			local rowFrame = Instance.new("Frame")
			rowFrame.Name = "Row" .. r
			rowFrame.LayoutOrder = r
			rowFrame.BackgroundTransparency = 1
			rowFrame.BorderSizePixel = 0
			rowFrame.Size = UDim2.new(1, 0, 0, chipH)
			rowFrame.ZIndex = Z.Content + 1
			rowFrame.Parent = grid

			local rowLayout = Instance.new("UIListLayout")
			rowLayout.FillDirection = Enum.FillDirection.Horizontal
			rowLayout.Padding = UDim.new(0, GRID_GAP)
			rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
			rowLayout.Parent = rowFrame

			local rowTextWraps = {}
			local lastRowH = chipH

			local RFn = {}
			function RFn.sync()
				if not rowFrame.Parent then
					return
				end
				local s = math.max(0.1, Core.GetUIScale())
				local maxH = chipH
				for _, tw in rowTextWraps do
					local h = math.ceil(tw.AbsoluteSize.Y / s) + 14
					if h > maxH then
						maxH = h
					end
				end
				if lastRowH ~= maxH then
					lastRowH = maxH
					rowFrame.Size = UDim2.new(1, 0, 0, maxH)
				end
			end
			rowSyncFns[r] = RFn.sync

			local startIdx = (r - 1) * columns + 1
			local endIdx = math.min(#currentItems, r * columns)
			for i = startIdx, endIdx do
				local item = currentItems[i]
				local chip = Instance.new("Frame")
				chip.Name = "Chip" .. i
				chip.BackgroundColor3 = DexUI.Theme.Background
				chip.BackgroundTransparency = 0.34
				chip.BorderSizePixel = 0
				chip.LayoutOrder = i - startIdx + 1
				chip.Size = UDim2.new(1 / columns, -math.ceil((GRID_GAP * (columns - 1)) / columns), 1, 0)
				chip.ZIndex = Z.Content + 2
				chip.Parent = rowFrame
				Core.Role(chip, "Background")
				Core.Corner(chip, 9)
				local chipStroke = Core.Stroke(chip, item.Color or DexUI.Theme.Accent, 1, 0.74)
				if not item.Color then
					Core.Role(chipStroke, "Accent")
				end
				table.insert(allChips, chip)

				local chipPad = Instance.new("UIPadding")
				chipPad.PaddingTop = UDim.new(0, 6)
				chipPad.PaddingBottom = UDim.new(0, 6)
				chipPad.PaddingLeft = UDim.new(0, 9)
				chipPad.PaddingRight = UDim.new(0, 9)
				chipPad.Parent = chip

				local textWrap = Instance.new("Frame")
				textWrap.Name = "TextWrap"
				textWrap.BackgroundTransparency = 1
				textWrap.AnchorPoint = Vector2.new(0, 0.5)
				textWrap.Position = UDim2.new(0, 0, 0.5, 0)
				textWrap.AutomaticSize = Enum.AutomaticSize.Y
				textWrap.Size = UDim2.new(1, 0, 0, 0)
				textWrap.ZIndex = Z.Content + 3
				textWrap.Parent = chip
				table.insert(rowTextWraps, textWrap)

				local chipLay = Instance.new("UIListLayout")
				chipLay.FillDirection = Enum.FillDirection.Vertical
				chipLay.VerticalAlignment = Enum.VerticalAlignment.Center
				chipLay.Padding = UDim.new(0, 2)
				chipLay.SortOrder = Enum.SortOrder.LayoutOrder
				chipLay.Parent = textWrap

				local labelLabel = Instance.new("TextLabel")
				labelLabel.LayoutOrder = 1
				labelLabel.BackgroundTransparency = 1
				labelLabel.FontFace = DexUI.Theme.Font
				labelLabel.Text = tostring(item.Label or ""):gsub("^%l", string.upper)
				labelLabel.TextColor3 = item.Color or DexUI.Theme.Glow or DexUI.Theme.Accent
				if not item.Color then
					Core.Role(labelLabel, "Glow")
				end
				labelLabel.TextSize = 11
				labelLabel.TextXAlignment = Enum.TextXAlignment.Left
				labelLabel.TextWrapped = true
				labelLabel.AutomaticSize = Enum.AutomaticSize.Y
				labelLabel.Size = UDim2.new(1, 0, 0, 13)
				labelLabel.ZIndex = Z.Content + 3
				labelLabel.Parent = textWrap

				local valueLabel = Instance.new("TextLabel")
				valueLabel.Name = "Value"
				valueLabel.LayoutOrder = 2
				valueLabel.BackgroundTransparency = 1
				valueLabel.FontFace = DexUI.Theme.Font
				valueLabel.Text = tostring(item.Value or "")
				valueLabel.TextColor3 = item.ValueColor or DexUI.Theme.Text
				if not item.ValueColor then
					Core.Role(valueLabel, "Text")
				end
				valueLabel.TextSize = 13
				valueLabel.TextXAlignment = Enum.TextXAlignment.Left
				valueLabel.TextWrapped = true
				valueLabel.AutomaticSize = Enum.AutomaticSize.Y
				valueLabel.Size = UDim2.new(1, 0, 0, 16)
				valueLabel.ZIndex = Z.Content + 3
				valueLabel.Parent = textWrap

				local entry = {
					Key = item.Label,
					Chip = chip,
					Stroke = chipStroke,
					TextWrap = textWrap,
					LabelLbl = labelLabel,
					ValueLbl = valueLabel,
					RowSync = RFn.sync,
				}
				if item.Label then
					chipValues[item.Label] = valueLabel
					chipEntries[item.Label] = entry
				end
				Fn.setEntryIcon(entry, item.Icon, item.Color, item.IconColor)

				textWrap:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(RFn.sync))
			end

			Core.SafeDefer(RFn.sync)
		end

		Core.SafeDefer(Fn.relayout)
	end

	relayoutConn = grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Fn.relayout))
	Fn.rebuild(items)

	return {
		Instance = card,
		SetValue = function(_, label, value, iconSpec, accentColor)
			local lbl = chipValues[label]
			if lbl and value ~= nil then
				local str = tostring(value)
				if lbl.Text ~= str then
					lbl.Text = str
				end
			end
			local entry = chipEntries[label]
			if entry then
				if accentColor then
					entry.LabelLbl.TextColor3 = accentColor
					entry.Stroke.Color = accentColor
					if entry.IconStroke then
						entry.IconStroke.Color = accentColor
					end
				end
				if iconSpec ~= nil then
					Fn.setEntryIcon(entry, iconSpec, accentColor, nil)
				end
			elseif iconSpec ~= nil and iconSpec ~= "" and iconSpec ~= false and chipIcons[label] and DexUI._ApplyIcon then
				DexUI:_ApplyIcon(chipIcons[label], iconSpec)
			end
		end,
		SetItem = function(self, label, value, iconSpec, accentColor)
			self:SetValue(label, value, iconSpec, accentColor)
		end,
		SetItems = function(_, newItems)
			Fn.rebuild(newItems)
		end,
		Destroy = function()
			if relayoutConn then
				relayoutConn:Disconnect()
				relayoutConn = nil
			end
			card:Destroy()
		end,
	}
end

function Tab:AddStockGrid(opts)
	local Fn = {}
	opts = opts or {}
	local title = opts.Title or "Devil Fruits Stock"
	local subtitleText = tostring(opts.Subtitle or opts.Description or "")
	local badgeText = tostring(opts.Badge or "")
	local iconSpec = opts.Icon
	local accentColor = typeof(opts.Color) == "Color3" and opts.Color or nil
	local baseColumns = math.max(1, tonumber(opts.Columns) or 2)
	local emptyText = tostring(opts.EmptyText or "No fruits currently on sale")
	local currentItems = type(opts.Items) == "table" and opts.Items or {}

	local card = Core.BaseCard(self._page, 84)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.ClipsDescendants = true
	self._window:_RegisterSearchable(self, title, card)

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 12)
	pad.PaddingBottom = UDim.new(0, 12)
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.Parent = card

	local body = Instance.new("Frame")
	body.Name = "StockBody"
	body.BackgroundTransparency = 1
	body.Size = UDim2.new(1, 0, 0, 0)
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.ZIndex = Z.Content + 1
	body.Parent = card

	local bodyList = Instance.new("UIListLayout")
	bodyList.FillDirection = Enum.FillDirection.Vertical
	bodyList.Padding = UDim.new(0, 8)
	bodyList.SortOrder = Enum.SortOrder.LayoutOrder
	bodyList.Parent = body

	local headerRow = Instance.new("Frame")
	headerRow.Name = "HeaderRow"
	headerRow.LayoutOrder = 1
	headerRow.BackgroundTransparency = 1
	headerRow.Size = UDim2.new(1, 0, 0, 26)
	headerRow.ZIndex = Z.Content + 2
	headerRow.Parent = body

	local titleX = 0
	if iconSpec ~= nil and iconSpec ~= "" and iconSpec ~= false then
		local hTile = Instance.new("Frame")
		hTile.Name = "HeaderIcon"
		hTile.AnchorPoint = Vector2.new(0, 0.5)
		hTile.Position = UDim2.new(0, 0, 0.5, 0)
		hTile.Size = UDim2.fromOffset(26, 26)
		hTile.BackgroundColor3 = accentColor or DexUI.Theme.Accent
		hTile.BackgroundTransparency = 0.84
		hTile.BorderSizePixel = 0
		hTile.ZIndex = Z.Content + 3
		hTile.Parent = headerRow
		Core.Corner(hTile, 7)
		local hStroke = Core.Stroke(hTile, accentColor or DexUI.Theme.Accent, 1, 0.52)
		if not accentColor then
			Core.Role(hTile, "Accent")
			Core.Role(hStroke, "Accent")
		end

		local hImg = Instance.new("ImageLabel")
		hImg.BackgroundTransparency = 1
		hImg.AnchorPoint = Vector2.new(0.5, 0.5)
		hImg.Position = UDim2.fromScale(0.5, 0.5)
		hImg.Size = UDim2.fromOffset(15, 15)
		hImg.ScaleType = Enum.ScaleType.Fit
		hImg.ImageColor3 = Color3.new(1, 1, 1)
		hImg.ZIndex = Z.Content + 4
		hImg.Parent = hTile
		if DexUI._ApplyIcon then
			DexUI:_ApplyIcon(hImg, iconSpec)
		else
			hImg.Image = Core.ResolveIcon(iconSpec)
		end
		titleX = 34
	end

	local badgeBox = Instance.new("Frame")
	badgeBox.Name = "StatusBadge"
	badgeBox.AnchorPoint = Vector2.new(1, 0.5)
	badgeBox.Position = UDim2.new(1, 0, 0.5, 0)
	badgeBox.AutomaticSize = Enum.AutomaticSize.X
	badgeBox.Size = UDim2.fromOffset(0, 22)
	badgeBox.BackgroundColor3 = accentColor or DexUI.Theme.Accent
	badgeBox.BackgroundTransparency = 0.84
	badgeBox.BorderSizePixel = 0
	badgeBox.Visible = badgeText ~= ""
	badgeBox.ZIndex = Z.Content + 3
	badgeBox.Parent = headerRow
	Core.Corner(badgeBox, 999)
	local bStroke = Core.Stroke(badgeBox, accentColor or DexUI.Theme.Accent, 1, 0.48)
	if not accentColor then
		Core.Role(badgeBox, "Accent")
		Core.Role(bStroke, "Accent")
	end

	local bPad = Instance.new("UIPadding")
	bPad.PaddingLeft = UDim.new(0, 9)
	bPad.PaddingRight = UDim.new(0, 9)
	bPad.Parent = badgeBox

	local badgeLbl = Instance.new("TextLabel")
	badgeLbl.BackgroundTransparency = 1
	badgeLbl.AutomaticSize = Enum.AutomaticSize.X
	badgeLbl.Size = UDim2.new(0, 0, 1, 0)
	badgeLbl.FontFace = DexUI.Theme.Font
	badgeLbl.TextSize = 11
	badgeLbl.Text = badgeText
	badgeLbl.TextColor3 = DexUI.Theme.Text
	badgeLbl.ZIndex = Z.Content + 4
	badgeLbl.Parent = badgeBox
	Core.Role(badgeLbl, "Text")

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "Title"
	titleLbl.BackgroundTransparency = 1
	titleLbl.Position = UDim2.new(0, titleX, 0, 0)
	titleLbl.Size = UDim2.new(1, -(titleX + 102), 1, 0)
	titleLbl.FontFace = DexUI.Theme.Font
	titleLbl.TextSize = 13
	titleLbl.Text = title
	titleLbl.TextColor3 = DexUI.Theme.Text
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
	titleLbl.ZIndex = Z.Content + 3
	titleLbl.Parent = headerRow
	Core.Role(titleLbl, "Text")

	local subtitleLbl = Instance.new("TextLabel")
	subtitleLbl.Name = "Subtitle"
	subtitleLbl.LayoutOrder = 2
	subtitleLbl.BackgroundTransparency = 1
	subtitleLbl.Size = UDim2.new(1, 0, 0, 0)
	subtitleLbl.AutomaticSize = Enum.AutomaticSize.Y
	subtitleLbl.FontFace = DexUI.Theme.FontRegular
	subtitleLbl.TextSize = 11.5
	subtitleLbl.Text = subtitleText
	subtitleLbl.TextColor3 = DexUI.Theme.TextDim
	subtitleLbl.TextXAlignment = Enum.TextXAlignment.Left
	subtitleLbl.TextWrapped = true
	subtitleLbl.Visible = subtitleText ~= ""
	subtitleLbl.ZIndex = Z.Content + 2
	subtitleLbl.Parent = body
	Core.Role(subtitleLbl, "TextDim")

	local gridHolder = Instance.new("Frame")
	gridHolder.Name = "StockGridHolder"
	gridHolder.LayoutOrder = 3
	gridHolder.BackgroundTransparency = 1
	gridHolder.Size = UDim2.new(1, 0, 0, 0)
	gridHolder.AutomaticSize = Enum.AutomaticSize.Y
	gridHolder.ZIndex = Z.Content + 2
	gridHolder.Parent = body

	local gridList = Instance.new("UIListLayout")
	gridList.FillDirection = Enum.FillDirection.Vertical
	gridList.Padding = UDim.new(0, 8)
	gridList.SortOrder = Enum.SortOrder.LayoutOrder
	gridList.Parent = gridHolder

	local CARD_H = 66
	local GAP = 8
	local lastCols = 0

	function Fn.getActiveCols()
		local w = gridHolder.AbsoluteSize.X / math.max(0.25, Core.GetUIScale())
		if w > 0 and w < 360 then
			return 1
		end
		return baseColumns
	end

	function Fn.clearRows()
		for _, ch in gridHolder:GetChildren() do
			if not ch:IsA("UIListLayout") then
				ch:Destroy()
			end
		end
	end

	function Fn.buildEmptyBanner(textVal, iconVal, colVal)
		local banner = Instance.new("Frame")
		banner.Name = "EmptyBanner"
		banner.LayoutOrder = 1
		banner.Size = UDim2.new(1, 0, 0, 44)
		banner.BackgroundColor3 = DexUI.Theme.Background
		banner.BackgroundTransparency = 0.25
		banner.BorderSizePixel = 0
		banner.ZIndex = Z.Content + 3
		banner.Parent = gridHolder
		Core.Role(banner, "Background")
		Core.Corner(banner, 9)
		Core.Stroke(banner, colVal or DexUI.Theme.Accent, 1, 0.72)

		local bIcon = Instance.new("ImageLabel")
		bIcon.BackgroundTransparency = 1
		bIcon.AnchorPoint = Vector2.new(0, 0.5)
		bIcon.Position = UDim2.new(0, 12, 0.5, 0)
		bIcon.Size = UDim2.fromOffset(18, 18)
		bIcon.ScaleType = Enum.ScaleType.Fit
		bIcon.ImageColor3 = DexUI.Theme.TextDim
		bIcon.ZIndex = Z.Content + 4
		bIcon.Parent = banner
		Core.Role(bIcon, "TextDim")
		if iconVal then
			if DexUI._ApplyIcon then
				DexUI:_ApplyIcon(bIcon, iconVal)
			else
				bIcon.Image = Core.ResolveIcon(iconVal)
			end
		end

		local bLbl = Instance.new("TextLabel")
		bLbl.BackgroundTransparency = 1
		bLbl.Position = UDim2.new(0, iconVal and 38 or 14, 0, 0)
		bLbl.Size = UDim2.new(1, iconVal and -50 or -28, 1, 0)
		bLbl.FontFace = DexUI.Theme.FontRegular
		bLbl.TextSize = 12
		bLbl.Text = tostring(textVal or emptyText)
		bLbl.TextColor3 = DexUI.Theme.TextDim
		bLbl.TextXAlignment = Enum.TextXAlignment.Left
		bLbl.TextTruncate = Enum.TextTruncate.AtEnd
		bLbl.ZIndex = Z.Content + 4
		bLbl.Parent = banner
		Core.Role(bLbl, "TextDim")
	end

	function Fn.buildCard(row, item, colIdx, activeCols)
		local rCol = (typeof(item.Color) == "Color3" and item.Color)
			or (typeof(item.Accent) == "Color3" and item.Accent)
			or DexUI.Theme.Accent
		local brightCol = rCol:Lerp(Color3.new(1, 1, 1), 0.32)

		local slot = Instance.new("Frame")
		slot.Name = "StockCard"
		slot.Size = UDim2.new(1 / activeCols, -(GAP * (activeCols - 1)) / activeCols, 0, CARD_H)
		slot.Position = UDim2.new((colIdx - 1) / activeCols, ((colIdx - 1) * GAP) / activeCols, 0, 0)
		slot.BackgroundColor3 = DexUI.Theme.Surface:Lerp(rCol, 0.16)
		slot.BackgroundTransparency = 0.18
		slot.BorderSizePixel = 0
		slot.ClipsDescendants = true
		slot.ZIndex = Z.Content + 3
		slot.Parent = row
		Core.Corner(slot, 10)
		local sStroke = Core.Stroke(slot, rCol, 1, 0.56)

		local sGrad = Instance.new("UIGradient")
		sGrad.Rotation = 18
		sGrad.Color = ColorSequence.new(rCol:Lerp(Color3.new(1, 1, 1), 0.22), DexUI.Theme.Background)
		sGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.72),
			NumberSequenceKeypoint.new(0.45, 0.9),
			NumberSequenceKeypoint.new(1, 0.94),
		})
		sGrad.Parent = slot

		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.new(0, 5, 0.5, 0)
		bar.Size = UDim2.new(0, 3, 1, -18)
		bar.BackgroundColor3 = rCol
		bar.BackgroundTransparency = 0.1
		bar.BorderSizePixel = 0
		bar.ZIndex = Z.Content + 4
		bar.Parent = slot
		Core.Corner(bar, 999)

		local ped = Instance.new("Frame")
		ped.AnchorPoint = Vector2.new(0, 0.5)
		ped.Position = UDim2.new(0, 12, 0.5, 0)
		ped.Size = UDim2.fromOffset(40, 40)
		ped.BackgroundColor3 = DexUI.Theme.Background:Lerp(rCol, 0.14)
		ped.BackgroundTransparency = 0.12
		ped.BorderSizePixel = 0
		ped.ClipsDescendants = true
		ped.ZIndex = Z.Content + 4
		ped.Parent = slot
		Core.Corner(ped, 9)
		Core.Stroke(ped, rCol, 1, 0.42)

		local pedScale = Instance.new("UIScale")
		pedScale.Scale = 1
		pedScale.Parent = ped

		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromOffset(33, 33)
		img.ScaleType = Enum.ScaleType.Fit
		img.ImageColor3 = Color3.new(1, 1, 1)
		img:SetAttribute("DexUINoTheme", true)
		img.ZIndex = Z.Content + 5
		img.Parent = ped
		if item.Icon then
			if DexUI._ApplyIcon then
				DexUI:_ApplyIcon(img, item.Icon)
			else
				img.Image = Core.ResolveIcon(item.Icon)
			end
		end

		local info = Instance.new("Frame")
		info.BackgroundTransparency = 1
		info.Position = UDim2.new(0, 58, 0, 7)
		info.Size = UDim2.new(1, -65, 1, -14)
		info.ZIndex = Z.Content + 4
		info.Parent = slot

		local nameLbl = Instance.new("TextLabel")
		nameLbl.BackgroundTransparency = 1
		nameLbl.Position = UDim2.new(0, 0, 0, 0)
		nameLbl.Size = UDim2.new(1, 0, 0, 20)
		nameLbl.FontFace = DexUI.Theme.Font
		nameLbl.TextSize = 12.5
		nameLbl.Text = tostring(item.Name or item.Label or "Fruit")
		nameLbl.TextColor3 = DexUI.Theme.Text
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl:SetAttribute("DexUINoTranslate", true)
		nameLbl.ZIndex = Z.Content + 5
		nameLbl.Parent = info
		Core.Role(nameLbl, "Text")

		local botRow = Instance.new("Frame")
		botRow.BackgroundTransparency = 1
		botRow.Position = UDim2.new(0, 0, 1, -22)
		botRow.Size = UDim2.new(1, 0, 0, 22)
		botRow.ZIndex = Z.Content + 5
		botRow.Parent = info

		local rarityText = tostring(item.RarityName or "")
		if rarityText ~= "" then
			local rPill = Instance.new("Frame")
			rPill.AnchorPoint = Vector2.new(0, 0.5)
			rPill.Position = UDim2.new(0, 0, 0.5, 0)
			rPill.AutomaticSize = Enum.AutomaticSize.X
			rPill.Size = UDim2.fromOffset(0, 18)
			rPill.BackgroundColor3 = rCol
			rPill.BackgroundTransparency = 0.82
			rPill.BorderSizePixel = 0
			rPill.ZIndex = Z.Content + 5
			rPill.Parent = botRow
			Core.Corner(rPill, 6)
			Core.Stroke(rPill, rCol, 1, 0.48)

			local rPad = Instance.new("UIPadding")
			rPad.PaddingLeft = UDim.new(0, 5)
			rPad.PaddingRight = UDim.new(0, 5)
			rPad.Parent = rPill

			local rLbl = Instance.new("TextLabel")
			rLbl.BackgroundTransparency = 1
			rLbl.AutomaticSize = Enum.AutomaticSize.X
			rLbl.Size = UDim2.new(0, 0, 1, 0)
			rLbl.FontFace = DexUI.Theme.Font
			rLbl.TextSize = 9.5
			rLbl.Text = rarityText
			rLbl.TextColor3 = brightCol
			rLbl.ZIndex = Z.Content + 6
			rLbl.Parent = rPill
		end

		local priceLbl = Instance.new("TextLabel")
		priceLbl.BackgroundTransparency = 1
		priceLbl.AnchorPoint = Vector2.new(rarityText ~= "" and 1 or 0, 0.5)
		priceLbl.Position = UDim2.new(rarityText ~= "" and 1 or 0, 0, 0.5, 0)
		priceLbl.AutomaticSize = Enum.AutomaticSize.X
		priceLbl.Size = UDim2.new(0, 0, 1, 0)
		priceLbl.FontFace = DexUI.Theme.Font
		priceLbl.TextSize = 11.5
		priceLbl.Text = tostring(item.PriceText or item.Value or "")
		priceLbl.TextColor3 = DexUI.Status.success
		priceLbl.TextXAlignment = rarityText ~= "" and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
		priceLbl:SetAttribute("DexUINoTranslate", true)
		priceLbl.ZIndex = Z.Content + 5
		priceLbl.Parent = botRow

		slot.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(sStroke, { Transparency = 0.16 }, 0.14)
			Core.Tween(slot, { BackgroundTransparency = 0.08 }, 0.14)
			Core.Tween(pedScale, { Scale = 1.07 }, 0.16)
		end))
		slot.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(sStroke, { Transparency = 0.56 }, 0.18)
			Core.Tween(slot, { BackgroundTransparency = 0.18 }, 0.18)
			Core.Tween(pedScale, { Scale = 1 }, 0.18)
		end))
	end

	function Fn.rebuild(list)
		currentItems = type(list) == "table" and list or {}
		Fn.clearRows()
		local activeCols = Fn.getActiveCols()
		lastCols = activeCols

		if #currentItems == 0 then
			Fn.buildEmptyBanner(emptyText, iconSpec, accentColor)
			return
		end
		if #currentItems == 1 and (currentItems[1].StatusOnly or currentItems[1].IsEmpty) then
			local single = currentItems[1]
			Fn.buildEmptyBanner(single.Value or single.PriceText or single.Name or single.Label or emptyText, single.Icon or iconSpec, single.Color or accentColor)
			return
		end

		local totalRows = math.ceil(#currentItems / activeCols)
		for r = 1, totalRows do
			local rowFrame = Instance.new("Frame")
			rowFrame.Name = "StockRow" .. tostring(r)
			rowFrame.LayoutOrder = r
			rowFrame.BackgroundTransparency = 1
			rowFrame.Size = UDim2.new(1, 0, 0, CARD_H)
			rowFrame.ZIndex = Z.Content + 2
			rowFrame.Parent = gridHolder

			for c = 1, activeCols do
				local itemIdx = (r - 1) * activeCols + c
				local item = currentItems[itemIdx]
				if item then
					Fn.buildCard(rowFrame, item, c, activeCols)
				end
			end
		end
	end

	function Fn.setHeaderMeta(newBadge, newSubtitle)
		if newBadge ~= nil then
			local bStr = tostring(newBadge)
			badgeLbl.Text = bStr
			badgeBox.Visible = bStr ~= ""
		end
		if newSubtitle ~= nil then
			local sStr = tostring(newSubtitle)
			subtitleLbl.Text = sStr
			subtitleLbl.Visible = sStr ~= ""
		end
	end

	local relayoutConn = gridHolder:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
		Core.RestoreIdentity()
		local nextCols = Fn.getActiveCols()
		if nextCols ~= lastCols then
			Fn.rebuild(currentItems)
		end
	end))

	Fn.rebuild(currentItems)

	return {
		Instance = card,
		SetItems = function(_, newItems, newBadge, newSubtitle)
			Fn.setHeaderMeta(newBadge, newSubtitle)
			Fn.rebuild(newItems)
		end,
		SetStatus = function(_, newBadge, newSubtitle)
			Fn.setHeaderMeta(newBadge, newSubtitle)
		end,
		Destroy = function()
			if relayoutConn then
				relayoutConn:Disconnect()
				relayoutConn = nil
			end
			card:Destroy()
		end,
	}
end

function Tab:AddSystemInfoGrid(opts)
	opts = opts or {}
	local Stats = game:GetService("Stats")
	local LocalPlayer = Players.LocalPlayer

	local runCount = Core.BumpRunCount()

	local grid = self:AddInfoGrid({
		Title = opts.Title or "System Info",
		Description = opts.Description,
		Color = opts.Color,
		Columns = opts.Columns or 2,
		Items = {
			{ Label = "FPS", Value = "--" },
			{ Label = "Ping", Value = "-- ms" },
			{ Label = "Executor", Value = Core.GetExecutorName() },
			{ Label = "Executions", Value = tostring(runCount) },
			{ Label = "Server Region", Value = "Unknown" },
			{ Label = "Time of Day", Value = "--:--" },
		},
	})

	local frames = 0
	local lastFpsUpdate = os.clock()
	self._janitor:Add(RunService.Heartbeat:Connect(Core.SafeSignalFn(function()
		if not (grid.Instance.Visible and self._group and self._group.Visible and self._window and self._window._state == "open") then
			frames = 0
			lastFpsUpdate = os.clock()
			return
		end
		frames = frames + 1
		local now = os.clock()
		local elapsed = now - lastFpsUpdate
		if elapsed >= 1 then
			grid:SetValue("FPS", math.floor(frames / elapsed + 0.5))
			frames = 0
			lastFpsUpdate = now
		end
	end)))

	local alive = true
	self._janitor:Add(function()
		alive = false
	end)

	Core.SafeSpawn(function()
		while alive and grid.Instance.Parent do
			if grid.Instance.Visible and (not self._group or self._group.Visible) and (not self._window or self._window._state == "open") then
				pcall(function()
					local ping = 0
					pcall(function()
						ping = math.clamp(Stats.Network.ServerStatsItem["Data Ping"]:GetValue(), 0, 9999)
					end)
					grid:SetValue("Ping", math.floor(ping) .. " ms")

					local h = tonumber(os.date("%H")) or 0
					local m = tonumber(os.date("%M")) or 0
					grid:SetValue("Time of Day", Core.FormatClock(h * 60 + m))
				end)
			end
			task.wait(1)
		end
	end)

	Core.SafeSpawn(function()
		local ok, region = pcall(function()
			return game:GetService("LocalizationService"):GetCountryRegionForPlayerAsync(LocalPlayer)
		end)
		if ok and region and alive then
			grid:SetValue("Server Region", region)
		end
	end)

	return grid
end

function Tab:AddActiveUsersGrid(opts)
	opts = opts or {}
	local service = opts.Service
	local interval = opts.Interval or 30

	local grid = self:AddInfoGrid({
		Title = opts.Title or "Active Users",
		Description = opts.Description,
		Color = opts.Color,
		Columns = 1,
		Items = { { Label = "Active Now", Value = "--" } },
	})

	if not service then
		grid:SetValue("Active Now", "No Service configured")
		return grid
	end

	local alive = true
	self._janitor:Add(function()
		alive = false
	end)

	Core.SafeSpawn(function()
		while alive and grid.Instance.Parent do
			service:Heartbeat()
			local count, err = service:GetActiveCount()
			if alive and grid.Instance.Parent then
				grid:SetValue("Active Now", count and tostring(count) or ("Error: " .. tostring(err)))
			end
			task.wait(interval)
		end
	end)

	return grid
end

function Tab:AddLeaderboard(opts)
	local Fn = {}
	opts = opts or {}
	local jan = self._janitor
	local service = opts.Service
	local interval = opts.Interval or 30
	local limit = math.clamp(opts.Limit or 5, 1, 50)
	local title = opts.Title or "Leaderboard"
	local hasDesc = opts.Description and opts.Description ~= ""

	local PAD = 12
	local HEADER_H = hasDesc and 32 or 16
	local ROW_H, ROW_GAP = 44, 6
	local listY = PAD + HEADER_H + 12
	local listH = limit * ROW_H + (limit - 1) * ROW_GAP
	local totalHeight = listY + listH + PAD

	local container = Instance.new("Frame")
	container.Name = "Leaderboard"
	container.BackgroundColor3 = DexUI.Theme.Surface
	container.BackgroundTransparency = 0.35
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.Size = UDim2.new(1, 0, 0, totalHeight)
	container.ZIndex = Z.Content
	container.Parent = self._page
	Core.Corner(container, DexUI.Theme.CornerRadiusSm)
	Core.Stroke(container, Color3.new(1, 1, 1), 1, 0.92)
	self._window:_RegisterSearchable(self, title, container)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Position = UDim2.fromOffset(PAD, PAD)
	titleLabel.Size = UDim2.new(1, -PAD * 2 - 32, 0, 16)
	titleLabel.ZIndex = Z.Content + 1
	titleLabel.Parent = container

	if hasDesc then
		local descLabel = Instance.new("TextLabel")
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = opts.Description
		descLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLabel, "TextDim")
		descLabel.TextSize = 12
		descLabel.TextWrapped = true
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextYAlignment = Enum.TextYAlignment.Top
		descLabel.Position = UDim2.fromOffset(PAD, PAD + 18)
		descLabel.Size = UDim2.new(1, -PAD * 2 - 32, 0, 14)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = container
	end

	local revealMe = opts.RevealByDefault == true

	local revealBtn = Instance.new("TextButton")
	revealBtn.Name = "RevealToggle"
	revealBtn.Text = ""
	revealBtn.AutoButtonColor = false
	revealBtn.BackgroundColor3 = Color3.new(1, 1, 1)
	revealBtn.BackgroundTransparency = 1
	revealBtn.BorderSizePixel = 0
	revealBtn.AnchorPoint = Vector2.new(1, 0)
	revealBtn.Position = UDim2.new(1, -PAD, 0, PAD - 4)
	revealBtn.Size = UDim2.fromOffset(24, 24)
	revealBtn.ZIndex = Z.Content + 2
	revealBtn.Parent = container
	Core.Corner(revealBtn, 7)

	local revealIcon = Instance.new("ImageLabel")
	revealIcon.BackgroundTransparency = 1
	revealIcon.Image = Core.ResolveIcon(revealMe and "eye" or "eye-off")
	revealIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(revealIcon, "TextDim")
	revealIcon.Size = UDim2.fromOffset(14, 14)
	revealIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	revealIcon.Position = UDim2.fromScale(0.5, 0.5)
	revealIcon.ZIndex = Z.Content + 3
	revealIcon.Parent = revealBtn

	jan:Add(revealBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(revealBtn, { BackgroundTransparency = 0.9 }, 0.12)
		Core.Tween(revealIcon, { ImageColor3 = DexUI.Theme.Text }, 0.12)
	end)))
	jan:Add(revealBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(revealBtn, { BackgroundTransparency = 1 }, 0.12)
		Core.Tween(revealIcon, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
	end)))

	local divider = Instance.new("Frame")
	divider.BackgroundColor3 = Color3.new(1, 1, 1)
	divider.BackgroundTransparency = 0.92
	divider.BorderSizePixel = 0
	divider.Position = UDim2.fromOffset(0, PAD + HEADER_H + 8)
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.ZIndex = Z.Content + 1
	divider.Parent = container

	local list = Instance.new("Frame")
	list.Name = "Rows"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(PAD, listY)
	list.Size = UDim2.new(1, -PAD * 2, 0, listH)
	list.ZIndex = Z.Content + 1
	list.Parent = container

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, ROW_GAP)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.FontFace = DexUI.Theme.FontRegular
	emptyLabel.Text = "No one's run this yet"
	emptyLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(emptyLabel, "TextDim")
	emptyLabel.TextSize = 12
	emptyLabel.Position = UDim2.fromOffset(PAD, listY + 10)
	emptyLabel.Size = UDim2.new(1, -PAD * 2, 0, 16)
	emptyLabel.Visible = false
	emptyLabel.ZIndex = Z.Content + 1
	emptyLabel.Parent = container

	local RANK_COLORS = {
		[1] = Color3.fromRGB(255, 196, 64),
		[2] = Color3.fromRGB(203, 209, 217),
		[3] = Color3.fromRGB(205, 141, 92),
	}
	local RANK_ICONS = { [1] = "crown", [2] = "medal", [3] = "medal" }

	function Fn.formatSeconds(total)
		total = math.floor(total or 0)
		local h = math.floor(total / 3600)
		local m = math.floor((total % 3600) / 60)
		if h > 0 then
			return string.format("%dh %dm", h, m)
		end
		if m > 0 then
			return string.format("%dm", m)
		end
		return string.format("%ds", total)
	end

	function Fn.fallbackLabel(identity)
		local tag = (identity or ""):gsub("-", ""):sub(1, 4):upper()
		return "Player-" .. (tag ~= "" and tag or "????")
	end

	local rowFrames = {}
	function Fn.clearRows()
		for _, f in rowFrames do
			f:Destroy()
		end
		table.clear(rowFrames)
	end

	function Fn.buildRow(index, item)
		local rankColor = RANK_COLORS[index]

		local row = Instance.new("Frame")
		row.Name = "Row" .. index
		row.Active = true
		row.BackgroundColor3 = Color3.new(1, 1, 1)
		row.BackgroundTransparency = item.IsYou and 0.9 or 0.96
		row.BorderSizePixel = 0
		row.LayoutOrder = index
		row.Size = UDim2.new(1, 0, 0, ROW_H)
		row.ZIndex = Z.Content + 2
		row.Parent = list
		Core.Corner(row, DexUI.Theme.CornerRadiusSm)
		Core.Stroke(row, Color3.new(1, 1, 1), 1, item.IsYou and 0.88 or 0.94)

		local baseTransparency = row.BackgroundTransparency
		row.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(row, { BackgroundTransparency = baseTransparency - 0.05 }, 0.12)
		end))
		row.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(row, { BackgroundTransparency = baseTransparency }, 0.12)
		end))

		local rowPad = Instance.new("UIPadding")
		rowPad.PaddingLeft = UDim.new(0, 10)
		rowPad.PaddingRight = UDim.new(0, 10)
		rowPad.Parent = row

		local badge = Instance.new("Frame")
		badge.AnchorPoint = Vector2.new(0, 0.5)
		badge.Position = UDim2.new(0, 0, 0.5, 0)
		badge.Size = UDim2.fromOffset(28, 28)
		badge.BackgroundColor3 = Color3.new(1, 1, 1)
		badge.BackgroundTransparency = 0.94
		badge.BorderSizePixel = 0
		badge.ZIndex = Z.Content + 3
		badge.Parent = row
		Core.Corner(badge, 14)
		Core.Stroke(badge, Color3.new(1, 1, 1), 1, 0.9)

		if rankColor then
			local badgeIcon = Instance.new("ImageLabel")
			badgeIcon.BackgroundTransparency = 1
			badgeIcon.Image = Core.ResolveIcon(RANK_ICONS[index])
			badgeIcon.ImageColor3 = rankColor
			badgeIcon.Size = UDim2.fromOffset(15, 15)
			badgeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
			badgeIcon.Position = UDim2.fromScale(0.5, 0.5)
			badgeIcon.ZIndex = Z.Content + 4
			badgeIcon.Parent = badge
		else
			local badgeLabel = Instance.new("TextLabel")
			badgeLabel.BackgroundTransparency = 1
			badgeLabel.FontFace = DexUI.Theme.Font
			badgeLabel.Text = "#" .. tostring(index)
			badgeLabel.TextColor3 = DexUI.Theme.TextDim
			Core.Role(badgeLabel, "TextDim")
			badgeLabel.TextSize = 11
			badgeLabel.Size = UDim2.fromScale(1, 1)
			badgeLabel.ZIndex = Z.Content + 4
			badgeLabel.Parent = badge
		end

		local avatarHolder = Instance.new("Frame")
		avatarHolder.AnchorPoint = Vector2.new(0, 0.5)
		avatarHolder.Position = UDim2.new(0, 34, 0.5, 0)
		avatarHolder.Size = UDim2.fromOffset(28, 28)
		avatarHolder.BackgroundColor3 = Color3.new(1, 1, 1)
		avatarHolder.BackgroundTransparency = 0.94
		avatarHolder.BorderSizePixel = 0
		avatarHolder.ClipsDescendants = true
		avatarHolder.ZIndex = Z.Content + 3
		avatarHolder.Parent = row
		Core.Corner(avatarHolder, 14)
		Core.Stroke(avatarHolder, Color3.new(1, 1, 1), 1, 0.85)

		if item.UserId and item.UserId ~= 0 then
			local avatarImg = Instance.new("ImageLabel")
			avatarImg.BackgroundTransparency = 1
			avatarImg.ScaleType = Enum.ScaleType.Crop
			avatarImg.Size = UDim2.fromScale(1, 1)
			avatarImg.ZIndex = Z.Content + 4
			avatarImg.Parent = avatarHolder
			Core.SafeSpawn(function()
				local ok, content = pcall(
					Players.GetUserThumbnailAsync,
					Players,
					item.UserId,
					Enum.ThumbnailType.HeadShot,
					Enum.ThumbnailSize.Size48x48
				)
				if ok and content and avatarImg.Parent then
					avatarImg.Image = content
				end
			end)
		else
			local placeholder = Instance.new("ImageLabel")
			placeholder.BackgroundTransparency = 1
			placeholder.Image = Core.ResolveIcon("user")
			placeholder.ImageColor3 = DexUI.Theme.TextDim
			Core.Role(placeholder, "TextDim")
			placeholder.Size = UDim2.fromOffset(14, 14)
			placeholder.AnchorPoint = Vector2.new(0.5, 0.5)
			placeholder.Position = UDim2.fromScale(0.5, 0.5)
			placeholder.ZIndex = Z.Content + 4
			placeholder.Parent = avatarHolder
		end

		local nameLabel = Instance.new("TextLabel")
		nameLabel.BackgroundTransparency = 1
		nameLabel.FontFace = DexUI.Theme.Font
		nameLabel.Text = (
			item.NamePreview and item.NamePreview ~= "" and item.NamePreview or Fn.fallbackLabel(item.Identity)
		) .. (item.IsYou and "  (You)" or "")
		nameLabel.TextColor3 = DexUI.Theme.Text
		Core.Role(nameLabel, "Text")
		nameLabel.TextSize = 13
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.Position = UDim2.fromOffset(70, 0)
		nameLabel.Size = UDim2.new(1, -70 - 68, 1, 0)
		nameLabel.ZIndex = Z.Content + 3
		nameLabel.Parent = row

		local timeLabel = Instance.new("TextLabel")
		timeLabel.BackgroundTransparency = 1
		timeLabel.FontFace = DexUI.Theme.FontRegular
		timeLabel.Text = Fn.formatSeconds(item.Seconds)
		timeLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(timeLabel, "TextDim")
		timeLabel.TextSize = 12
		timeLabel.TextXAlignment = Enum.TextXAlignment.Right
		timeLabel.AnchorPoint = Vector2.new(1, 0)
		timeLabel.Position = UDim2.new(1, 0, 0, 0)
		timeLabel.Size = UDim2.fromOffset(60, ROW_H)
		timeLabel.ZIndex = Z.Content + 3
		timeLabel.Parent = row

		return row
	end

	function Fn.renderRows(items)
		Fn.clearRows()
		emptyLabel.Visible = #items == 0

		for i, item in items do
			if i > limit then
				break
			end
			table.insert(rowFrames, Fn.buildRow(i, item))
		end
	end

	Fn.renderRows({})

	if not service then
		return { Instance = container }
	end

	function Fn.maskName(letters, stars)
		local name = LocalPlayer.Name or ""
		return name:sub(1, letters) .. stars
	end

	jan:Add(revealBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		revealMe = not revealMe
		revealIcon.Image = Core.ResolveIcon(revealMe and "eye" or "eye-off")
		DexUI:Notify({
			Title = "Leaderboard",
			Text = revealMe and "Your avatar and more of your name will show on the leaderboard."
				or "Back to anonymous -- only 2 letters of your name will show.",
			Type = "info",
			Duration = 3,
		})
	end)))

	local alive = true
	jan:Add(function()
		alive = false
	end)

	Core.SafeSpawn(function()
		while alive and container.Parent do
			local payload = revealMe and { UserId = LocalPlayer.UserId, NamePreview = Fn.maskName(4, "*******") }
				or { UserId = 0, NamePreview = Fn.maskName(2, "********") }
			service:Heartbeat(payload)

			local items, err = service:GetLeaderboard(limit)
			if alive and container.Parent and items then
				for _, item in items do
					item.IsYou = item.Identity == service.Identity
				end
				Fn.renderRows(items)
			end
			task.wait(interval)
		end
	end)

	return { Instance = container }
end

function Tab:AddGradientCard(opts)
	opts = opts or {}
	local title = opts.Title or "Card"
	local hasDesc = opts.Description and opts.Description ~= ""
	local colorA = opts.ColorA or Color3.fromRGB(88, 101, 242)
	local colorB = opts.ColorB or Color3.fromRGB(52, 58, 138)
	local height = hasDesc and 54 or 40

	local card = Instance.new("Frame")
	card.Name = title .. "GradientCard"
	card.BackgroundColor3 = colorA
	card.BorderSizePixel = 0
	card.Size = UDim2.new(1, 0, 0, height)
	card.ZIndex = Z.Content
	card.Parent = self._page
	Core.Corner(card, DexUI.Theme.CornerRadiusSm)

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(colorA, colorB)
	gradient.Rotation = 100
	gradient.Parent = card

	self._window:_RegisterSearchable(self, title, card)

	local PAD = 14
	local rightReserve = opts.Callback and 32 or PAD

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = Color3.new(1, 1, 1)
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Position = UDim2.fromOffset(PAD, hasDesc and 9 or 0)
	titleLabel.Size = UDim2.new(1, -(PAD + rightReserve), 0, 18)
	titleLabel.ZIndex = Z.Content + 1
	titleLabel.Parent = card

	if hasDesc then
		local descLabel = Instance.new("TextLabel")
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = opts.Description
		descLabel.TextColor3 = Color3.new(1, 1, 1)
		descLabel.TextTransparency = 0.3
		descLabel.TextSize = 12
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextTruncate = Enum.TextTruncate.AtEnd
		descLabel.Position = UDim2.fromOffset(PAD, 29)
		descLabel.Size = UDim2.new(1, -(PAD + rightReserve), 0, 14)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = card
	end

	if opts.Callback then
		local chev = Instance.new("ImageLabel")
		chev.BackgroundTransparency = 1
		chev.Image = Core.ResolveIcon("chevron-right")
		chev.ImageColor3 = Color3.new(1, 1, 1)
		chev.ImageTransparency = 0.2
		chev.Size = UDim2.fromOffset(14, 14)
		chev.AnchorPoint = Vector2.new(1, 0.5)
		chev.Position = UDim2.new(1, -14, 0.5, 0)
		chev.ZIndex = Z.Content + 1
		chev.Parent = card

		local veil = Instance.new("Frame")
		veil.Name = "HoverVeil"
		veil.BackgroundColor3 = Color3.new(1, 1, 1)
		veil.BackgroundTransparency = 1
		veil.BorderSizePixel = 0
		veil.Size = UDim2.fromScale(1, 1)
		veil.ZIndex = Z.Content + 2
		veil.Parent = card
		Core.Corner(veil, DexUI.Theme.CornerRadiusSm)

		local click = Instance.new("TextButton")
		click.Text = ""
		click.AutoButtonColor = false
		click.BackgroundTransparency = 1
		click.Size = UDim2.fromScale(1, 1)
		click.ZIndex = Z.Content + 3
		click.Parent = card

		click.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(veil, { BackgroundTransparency = 0.9 }, 0.18)
			Core.Tween(chev, { Position = UDim2.new(1, -10, 0.5, 0) }, 0.18)
		end))
		click.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(veil, { BackgroundTransparency = 1 }, 0.18)
			Core.Tween(chev, { Position = UDim2.new(1, -14, 0.5, 0) }, 0.18)
		end))
		click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			Core.Tween(veil, { BackgroundTransparency = 0.8 }, 0.08)
			Core.SafeDelay(0.08, function()
				if veil.Parent then
					Core.Tween(veil, { BackgroundTransparency = 0.9 }, 0.18)
				end
			end)
			Core.SafeSpawn(opts.Callback)
		end))
	end

	return {
		Instance = card,
		Destroy = function()
			card:Destroy()
		end,
	}
end

function Tab:AddToggle(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local state = opts.Default == true
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local card = Core.BaseCard(self._page, height)

	local textX = Core.AddLeadingIcon(card, opts.Icon, height)
	Core.AddTitleDesc(card, textX, 66, opts.Text or "Toggle", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Toggle", card)

	local switchBg = Instance.new("Frame")
	switchBg.AnchorPoint = Vector2.new(1, 0.5)
	switchBg.Position = UDim2.new(1, -14, 0.5, 0)
	switchBg.Size = UDim2.fromOffset(36, 18)
	function Fn.switchColor()
		if not state then
			return DexUI.Tone("Track")
		end
		return DexUI.Config.DualToneEnabled ~= false and Color3.new(1, 1, 1) or DexUI.Theme.Accent
	end
	switchBg.BackgroundColor3 = Fn.switchColor()
	switchBg.BackgroundTransparency = 0
	switchBg.BorderSizePixel = 0
	switchBg.ZIndex = Z.Content + 1
	switchBg.Parent = card
	Core.Corner(switchBg, 11)

	local switchStroke =
		Core.Stroke(switchBg, DexUI.Theme.Accent, 1, 1)

	local switchGradient = Instance.new("UIGradient")
	switchGradient.Rotation = 0
	if state then
		local da = DexUI.Theme.Accent
		local db = (DexUI.Config.DualToneEnabled ~= false) and (DexUI.Theme.Glow or da) or da
		switchGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, da),
			ColorSequenceKeypoint.new(1, db),
		})
	end
	switchGradient.Enabled = state and DexUI.Config.DualToneEnabled ~= false
	switchGradient.Parent = switchBg

	local switchScale = Instance.new("UIScale")
	switchScale.Scale = 1
	switchScale.Parent = switchBg

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(14, 14)
	knob.Position = state and UDim2.new(1, -16, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.BackgroundColor3 = state and Color3.fromRGB(12, 17, 19) or Color3.fromRGB(217, 222, 228)
	knob.BackgroundTransparency = state and 0 or 0.04
	knob.BorderSizePixel = 0
	knob.ZIndex = Z.Content + 2
	knob.Parent = switchBg
	Core.Corner(knob, 8)

	local click = Instance.new("TextButton")
	click.Text = ""
	click.AutoButtonColor = false
	click.BackgroundTransparency = 1
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = Z.Content + 3
	click.Parent = card

	function Fn.paintSwitchGrad()
		if state then
			local da = DexUI.Theme.Accent
			local db = (DexUI.Config.DualToneEnabled ~= false) and (DexUI.Theme.Glow or da) or da
			switchGradient.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, da),
				ColorSequenceKeypoint.new(1, db),
			})
		end
		switchGradient.Enabled = state and DexUI.Config.DualToneEnabled ~= false
	end
	function Fn.paintToggleTheme()
		Fn.paintSwitchGrad()
		switchBg.BackgroundColor3 = Fn.switchColor()
	end
	if DexUI._Vfx and DexUI._Vfx.ToggleRenderers then
		DexUI._Vfx.ToggleRenderers[card] = Fn.paintToggleTheme
	else
		self._janitor:Add(DexUI.ThemeChanged.Connect(Fn.paintToggleTheme))
	end

	function Fn.render()
		local anim = 0.28
		local style, dir = Enum.EasingStyle.Quint, Enum.EasingDirection.InOut

		local switchRole = state and "Accent" or nil
		switchStroke:SetAttribute(ROLE_ATTR, switchRole)
		RoleRegistry[switchStroke] = switchRole
		if switchGradient.Enabled and not state then
			switchBg.BackgroundColor3 = DexUI.Theme.Accent
		end
		Fn.paintSwitchGrad()
		Core.Tween(switchBg, {
			BackgroundColor3 = Fn.switchColor(),
			BackgroundTransparency = 0,
		}, anim, style, dir)
		Core.Tween(switchStroke, {
			Color = DexUI.Theme.Accent,
			Transparency = 1,
		}, anim, style, dir)
		Core.Tween(knob, {
			BackgroundColor3 = state and Color3.fromRGB(12, 17, 19) or Color3.fromRGB(217, 222, 228),
			BackgroundTransparency = state and 0 or 0.04,
			Position = state and UDim2.new(1, -16, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
		}, anim, style, dir)
	end

	local api
	local signal = Core.MakeSignal()
	function Fn.fireChanged(newState)
		if api then
			api.Value = newState
		end
		if opts.Callback then
			Core.SafeSpawn(opts.Callback, newState)
		end
		signal.Fire(newState)
	end

	local locked = opts.Locked == true
	click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if locked then
			return
		end
		if DexUI._Vfx and DexUI._Vfx.SpawnRipple then
			DexUI._Vfx.SpawnRipple(switchBg, state and DexUI.Theme.TextDim or DexUI.Theme.Accent)
		end
		Core.Tween(switchScale, { Scale = 0.91 }, 0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		Core.SafeDelay(0.08, function()
			if switchScale.Parent then
				Core.Tween(switchScale, { Scale = 1 }, 0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			end
		end)
		state = not state
		Fn.render()
		if state then
			Core.Tween(switchStroke, { Transparency = 0.15, Thickness = 2.6 }, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			Core.SafeDelay(0.1, function()
				if switchStroke.Parent then
					Core.Tween(switchStroke, { Transparency = 0.88, Thickness = 1 }, 0.42, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				end
			end)
		end
		Fn.fireChanged(state)
	end))

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		if not locked then
			local vfx = DexUI._Vfx
			Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
			if not state then
				Core.Tween(switchStroke, { Transparency = 0.5 }, 0.16)
				Core.Tween(switchBg, { BackgroundTransparency = 0.22 }, 0.16)
			end
		end
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
		if not state then
			Core.Tween(switchStroke, { Transparency = 0.72 }, 0.18)
			Core.Tween(switchBg, { BackgroundTransparency = 0.32 }, 0.18)
		end
	end))

	api = {
		Instance = card,
		Value = state,
		Set = function(_, value, silent)
			local nextState = value == true
			if nextState == state then
				api.Value = state
				if not silent then
					Fn.fireChanged(state)
				end
				return
			end
			state = nextState
			api.Value = state
			Fn.render()
			if not silent then
				Fn.fireChanged(state)
			end
		end,
		SetValue = function(_, value, silent)
			api:Set(value, silent)
		end,
		Get = function()
			return state
		end,
		SetLocked = function(_, v)
			locked = v == true
			local rest = DexUI._Vfx and DexUI._Vfx.CardRestAlpha() or 0.26
			card.BackgroundTransparency = locked and math.min(0.68, rest + 0.28) or rest
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			signal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "Toggle")
end

function Tab:CreateToggle(idxOrOpts, maybeOpts)
	return self:AddToggle(idxOrOpts, maybeOpts)
end

function Tab:AddProgress(opts)
	local Fn = {}
	opts = opts or {}
	local maxValue = math.max(tonumber(opts.Max) or 100, 1)
	local value = math.clamp(tonumber(opts.Value) or 0, 0, maxValue)
	local hasDesc = opts.Description and opts.Description ~= ""
	local baseHeight = hasDesc and 52 or 40
	local extraBottom = 18
	local card = Core.BaseCard(self._page, baseHeight + extraBottom)

	local textX = Core.AddLeadingIcon(card, opts.Icon, baseHeight)
	local _, _, _, getTopPortion = Core.AddTitleDesc(card, textX, 86, opts.Text or "Progress", opts.Description, baseHeight, extraBottom)
	self._window:_RegisterSearchable(self, opts.Text or "Progress", card)

	local valueLabel = Instance.new("TextLabel")
	valueLabel.BackgroundTransparency = 1
	valueLabel.FontFace = DexUI.Theme.Font
	valueLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(valueLabel, "TextDim")
	valueLabel.TextSize = 12
	valueLabel.TextXAlignment = Enum.TextXAlignment.Right
	valueLabel.AnchorPoint = Vector2.new(1, 0.5)
	valueLabel.Position = UDim2.new(1, -14, 0, math.floor(baseHeight / 2))
	valueLabel.Size = UDim2.fromOffset(72, 20)
	valueLabel.ZIndex = Z.Content + 1
	valueLabel.Parent = card

	function Fn.syncValPos()
		local tp = getTopPortion and getTopPortion() or baseHeight
		valueLabel.Position = UDim2.new(1, -14, 0, math.floor(tp / 2))
	end
	if hasDesc then
		card:GetPropertyChangedSignal("Size"):Connect(Core.SafeSignalFn(Fn.syncValPos))
		Core.QueueLayout(Fn.syncValPos)
	end

	local track = Instance.new("Frame")
	track.BackgroundColor3 = Color3.new(1, 1, 1)
	track.BackgroundTransparency = 0.9
	track.BorderSizePixel = 0
	track.AnchorPoint = Vector2.new(0, 1)
	track.Position = UDim2.new(0, 14, 1, -10)
	track.Size = UDim2.new(1, -28, 0, 5)
	track.ZIndex = Z.Content + 1
	track.Parent = card
	Core.Corner(track, 3)

	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(value / maxValue, 1)
	fill.ZIndex = Z.Content + 2
	fill.Parent = track
	Core.Corner(fill, 2)

	local fillGradient = Instance.new("UIGradient")
	fillGradient.Parent = fill
	if DexUI._Vfx and DexUI._Vfx.RegisterDualGrad then
		DexUI._Vfx.RegisterDualGrad(fillGradient, 0)
	end

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(track, { Size = UDim2.new(1, -28, 0, 7) }, 0.15)
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		Core.Tween(track, { Size = UDim2.new(1, -28, 0, 5) }, 0.2)
	end))

	local formatter = opts.Format
	function Fn.render(animate)
		local ratio = value / maxValue
		if animate then
			Core.Tween(fill, { Size = UDim2.fromScale(ratio, 1) }, 0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			Core.Tween(valueLabel, { TextColor3 = ratio >= 1 and DexUI.Status.success or DexUI.Theme.TextDim }, 0.3)
		else
			fill.Size = UDim2.fromScale(ratio, 1)
		end
		if type(formatter) == "function" then
			valueLabel.Text = tostring(formatter(value, maxValue))
		else
			valueLabel.Text = string.format("%s / %s", Core.FormatNumber(value), Core.FormatNumber(maxValue))
		end
	end
	Fn.render(false)

	return Core.RegisterFlag(opts, {
		Instance = card,
		Set = function(_, newValue, newMax)
			if newMax ~= nil then
				maxValue = math.max(tonumber(newMax) or maxValue, 1)
			end
			value = math.clamp(tonumber(newValue) or value, 0, maxValue)
			Fn.render(true)
		end,
		Get = function()
			return value, maxValue
		end,
		SetText = function(_, text)
			valueLabel.Text = tostring(text)
		end,
		Destroy = function()
			card:Destroy()
		end,
	}, "Progress")
end

local ActiveSliderOwner = nil

function Tab:AddSlider(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local min = tonumber(opts.Min) or 0
	local max = tonumber(opts.Max) or 100
	if max < min then
		min, max = max, min
	end
	local increment = tonumber(opts.Increment)
	if increment == nil and opts.Rounding ~= nil then
		local r = math.max(0, math.floor(tonumber(opts.Rounding) or 0))
		increment = 10 ^ (-r)
	end
	increment = increment or 1
	local value = math.clamp(tonumber(opts.Default) or min, min, max)
	if increment and increment > 0 then
		value = math.clamp(min + math.floor((value - min) / increment + 0.5) * increment, min, max)
	end

	local hasDesc = opts.Description and opts.Description ~= ""
	local jan = self._janitor
	local delta = math.max(0, tonumber(DexUI.Config.TextSizeOffset) or 0)
	local titleH = 18 + delta

	local card = Core.BaseCard(self._page, hasDesc and (74 + delta * 2) or (56 + delta))
	local textX = Core.AddLeadingIcon(card, opts.Icon, 24)
	local leadingIcon = card:FindFirstChild("LeadingIcon")
	if leadingIcon then
		leadingIcon.AnchorPoint = Vector2.new(0, 0.5)
		leadingIcon.Position = UDim2.fromOffset(14, 10 + math.floor(titleH / 2))
	end

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = DexUI.Theme.Font
	label.Text = opts.Text or "Slider"
	label.TextColor3 = DexUI.Theme.Text
	Core.Role(label, "Text")
	label.TextSize = 13
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Position = UDim2.fromOffset(textX, 10)
	label.Size = UDim2.new(1, -(textX + 76), 0, titleH)
	label.ZIndex = Z.Content + 1
	label.Parent = card
	self._window:_RegisterSearchable(self, opts.Text or "Slider", card)

	local descLabel
	if hasDesc then
		local SubFn = {}
		descLabel = Instance.new("TextLabel")
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = opts.Description
		descLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLabel, "TextDim")
		descLabel.TextSize = 12
		descLabel.TextWrapped = true
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextYAlignment = Enum.TextYAlignment.Top
		descLabel.AutomaticSize = Enum.AutomaticSize.Y
		descLabel.Position = UDim2.fromOffset(textX, 10 + titleH + 2)
		descLabel.Size = UDim2.new(1, -(textX + 14), 0, 14 + delta)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = card

		local lastSW, lastSD = -1, -1
		function SubFn.fitSliderH()
			local cw = card.AbsoluteSize.X / Core.GetUIScale()
			local curD = math.max(0, tonumber(DexUI.Config.TextSizeOffset) or 0)
			if cw <= 0 or (math.abs(cw - lastSW) < 1 and curD == lastSD) then
				return
			end
			lastSW, lastSD = cw, curD
			local curTH = 18 + curD
			label.Size = UDim2.new(1, -(textX + 76), 0, curTH)
			if leadingIcon then
				leadingIcon.Position = UDim2.fromOffset(14, 10 + math.floor(curTH / 2))
			end
			descLabel.Position = UDim2.fromOffset(textX, 10 + curTH + 2)
			local avail = math.max(cw - textX - 16, 40)
			local _, dh = Core.MeasureText(opts.Description, 12 + curD, avail)
			local needH = math.max(74 + curD * 2, 10 + curTH + 2 + math.max(14, dh) + 28)
			card.Size = UDim2.new(1, 0, 0, needH)
			card:SetAttribute("DexUICardH", needH)
		end
		card:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(SubFn.fitSliderH))
		Core.QueueLayout(SubFn.fitSliderH)
	end

	local valueLabel = Instance.new("TextLabel")
	valueLabel.BackgroundTransparency = 1
	valueLabel.FontFace = DexUI.Theme.FontRegular
	valueLabel.Text = Core.FormatNumber(value) .. (opts.Suffix or "")
	valueLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(valueLabel, "TextDim")
	valueLabel.TextSize = 13
	valueLabel.TextXAlignment = Enum.TextXAlignment.Right
	valueLabel.AnchorPoint = Vector2.new(1, 0)
	valueLabel.Position = UDim2.new(1, -14, 0, 10)
	valueLabel.Size = UDim2.fromOffset(62, titleH)
	valueLabel.ZIndex = Z.Content + 1
	valueLabel.Parent = card

	local track = Instance.new("Frame")
	track.Position = UDim2.new(0, 14, 1, -17)
	track.Size = UDim2.new(1, -28, 0, 6)
	track.BackgroundColor3 = DexUI.Theme.Background
	track.BackgroundTransparency = 0.25
	track.BorderSizePixel = 0
	track.ZIndex = Z.Content + 1
	track.Parent = card
	Core.Role(track, "Background")
	Core.Corner(track, 3)
	local trackStroke = Core.Stroke(track, DexUI.Theme.Accent, 1, 0.8)

	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.BackgroundTransparency = 0
	fill.BorderSizePixel = 0
	fill.Size = UDim2.new(Core.SafeAlpha(value, min, max), 0, 1, 0)
	fill.ZIndex = Z.Content + 2
	fill.Parent = track
	Core.Corner(fill, 3)

	local fillGrad = Instance.new("UIGradient")
	fillGrad.Parent = fill
	if DexUI._Vfx and DexUI._Vfx.RegisterDualGrad then
		DexUI._Vfx.RegisterDualGrad(fillGrad, 0)
	end

	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.new(Core.SafeAlpha(value, min, max), 0, 0.5, 0)
	knob.Size = UDim2.fromOffset(13, 13)
	knob.BackgroundColor3 = DexUI.Theme.Glow or DexUI.Theme.Accent
	knob.BackgroundTransparency = 0
	knob.BorderSizePixel = 0
	knob.ZIndex = Z.Content + 3
	knob.Parent = track
	knob:SetAttribute("DexUIAccent", true)
	Core.Role(knob, "Glow")
	Core.Corner(knob, 7)
	Core.Stroke(knob, Color3.fromRGB(10, 12, 11), 2, 0)

	function Fn.setVisual(alpha, animated, duration)
		if animated then
			Core.Tween(fill, { Size = UDim2.new(alpha, 0, 1, 0) }, duration or 0.16)
			Core.Tween(knob, { Position = UDim2.new(alpha, 0, 0.5, 0) }, duration or 0.16)
		else
			fill.Size = UDim2.new(alpha, 0, 1, 0)
			knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		end
	end

	local api
	local targetAlpha = Core.SafeAlpha(value, min, max)
	local visualAlpha = targetAlpha

	local signal = Core.MakeSignal()
	function Fn.fireChanged(v)
		if api then
			api.Value = v
		end
		if opts.Callback then
			Core.SafeSpawn(opts.Callback, v)
		end
		signal.Fire(v)
	end

	function Fn.setValueLabel()
		valueLabel.Text = Core.FormatNumber(value) .. (opts.Suffix or "")
	end

	local moveTo

	local canTypeValue = not IsMobileDevice and opts.ValueInput ~= false

	if canTypeValue then
		local SubFn = {}
		local boxWidth = 54

		local valueBox = Instance.new("TextBox")
		valueBox.Name = "ValueInput"
		valueBox.BackgroundColor3 = DexUI.Theme.Glass
		valueBox.BackgroundTransparency = 0.92
		valueBox.BorderSizePixel = 0
		valueBox.ClearTextOnFocus = false
		valueBox.FontFace = DexUI.Theme.FontRegular
		valueBox.Text = ""
		valueBox.PlaceholderText = ""
		valueBox.TextColor3 = DexUI.Theme.Text
		Core.Role(valueBox, "Text")
		valueBox.TextSize = 13
		valueBox.TextXAlignment = Enum.TextXAlignment.Center
		valueBox.AnchorPoint = Vector2.new(1, 0)
		valueBox.Position = UDim2.new(1, -12, 0, 6)
		valueBox.Size = UDim2.fromOffset(boxWidth, 22)
		valueBox.Visible = false
		valueBox.ZIndex = valueLabel.ZIndex + 2
		valueBox.Parent = card
		Core.Corner(valueBox, 6)
		local valueBoxStroke = Core.Stroke(valueBox, DexUI.Theme.Accent, 1, 0.4)

		local valueClick = Instance.new("TextButton")
		valueClick.Name = "ValueClick"
		valueClick.Text = ""
		valueClick.AutoButtonColor = false
		valueClick.BackgroundColor3 = DexUI.Theme.Glass
		valueClick.BackgroundTransparency = 1
		valueClick.BorderSizePixel = 0
		valueClick.AnchorPoint = valueBox.AnchorPoint
		valueClick.Position = valueBox.Position
		valueClick.Size = valueBox.Size
		valueClick.ZIndex = valueLabel.ZIndex + 1
		valueClick.Parent = card
		Core.Corner(valueClick, 6)

		valueLabel.AnchorPoint = Vector2.new(0.5, 0.5)
		valueLabel.Position = UDim2.new(1, -12 - boxWidth / 2, 0, 17)
		valueLabel.Size = UDim2.fromOffset(boxWidth, 22)
		valueLabel.TextXAlignment = Enum.TextXAlignment.Center

		function SubFn.closeValueBox(apply)
			if not valueBox.Visible then
				return
			end
			local typed = tonumber((valueBox.Text:gsub("[^%-%d%.]", "")))
			valueBox.Visible = false
			valueClick.Visible = true
			valueLabel.Visible = true
			if apply and typed then
				moveTo(typed, true)
				Fn.fireChanged(value)
			end
		end

		function SubFn.openValueBox()
			if valueBox.Visible or opts.ReadOnly then
				return
			end
			valueLabel.Visible = false
			valueClick.Visible = false
			valueBox.Visible = true
			valueBox.Text = Core.FormatNumber(value)
			valueBoxStroke.Color = DexUI.Theme.Accent
			valueBox:CaptureFocus()
			valueBox.CursorPosition = #valueBox.Text + 1
			valueBox.SelectionStart = 1
		end

		jan:Add(valueClick.MouseButton1Click:Connect(Core.SafeSignalFn(SubFn.openValueBox)))
		jan:Add(valueClick.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(valueClick, { BackgroundTransparency = 0.93 }, MOTION.Fast)
			Core.Tween(valueLabel, { TextColor3 = DexUI.Theme.Text }, MOTION.Fast)
		end)))
		jan:Add(valueClick.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(valueClick, { BackgroundTransparency = 1 }, MOTION.Fast)
			Core.Tween(valueLabel, { TextColor3 = DexUI.Theme.TextDim }, MOTION.Fast)
		end)))
		jan:Add(valueBox.FocusLost:Connect(Core.SafeSignalFn(function(enterPressed)
			SubFn.closeValueBox(enterPressed ~= false)
		end)))
	end

	moveTo = function(newValue, animated)
		value = math.clamp(newValue, min, max)
		if increment and increment > 0 then
			value = math.clamp(min + math.floor((value - min) / increment + 0.5) * increment, min, max)
		end
		local alpha = Core.SafeAlpha(value, min, max)
		targetAlpha = alpha
		visualAlpha = alpha
		Fn.setValueLabel()
		Fn.setVisual(alpha, animated ~= false, 0.18)
	end

	local dragging = false
	local sliderInput = nil
	local sliderOwner = {}
	local followConn = nil

	function Fn.updateFromX(xPos)
		if track.AbsoluteSize.X <= 0 then
			return
		end
		targetAlpha = math.clamp((xPos - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		local raw = min + targetAlpha * (max - min)
		local newValue = Core.SnapToIncrement(raw, min, max, increment)
		if newValue ~= value then
			value = newValue
			Fn.setValueLabel()
			Fn.fireChanged(value)
		end
	end

	local SLIDER_SMOOTH = 22

	function Fn.stopFollow()
		if followConn then
			followConn:Disconnect()
			followConn = nil
		end
	end

	local dragConns = {}

	function Fn.releaseSlider()
		if ActiveSliderOwner == sliderOwner then
			ActiveSliderOwner = nil
		end
		dragging = false
		sliderInput = nil
		Fn.stopFollow()
		for index = #dragConns, 1, -1 do
			dragConns[index]:Disconnect()
			dragConns[index] = nil
		end
	end
	jan:Add(Fn.releaseSlider)
	jan:Add(card.Destroying:Connect(Core.SafeSignalFn(Fn.releaseSlider)))

	local hitBox = Instance.new("TextButton")
	hitBox.Name = "SliderHitBox"
	hitBox.Text = ""
	hitBox.AutoButtonColor = false
	hitBox.BackgroundTransparency = 1
	hitBox.AnchorPoint = Vector2.new(0.5, 0.5)
	hitBox.Position = UDim2.fromScale(0.5, 0.5)
	hitBox.Size = UDim2.new(1, 10, 0, 26)
	hitBox.ZIndex = Z.Content + 4
	hitBox.Parent = track

	jan:Add(hitBox.MouseEnter:Connect(Core.SafeSignalFn(function()
		Core.Tween(knob, { Size = UDim2.fromOffset(16, 16) }, 0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		Core.Tween(trackStroke, { Transparency = 0.45 }, 0.14)
	end)))
	jan:Add(hitBox.MouseLeave:Connect(Core.SafeSignalFn(function()
		if not dragging then
			Core.Tween(knob, { Size = UDim2.fromOffset(13, 13) }, 0.16)
			Core.Tween(trackStroke, { Transparency = 0.8 }, 0.16)
		end
	end)))

	function Fn.onDragMove(input)
		if not dragging or ActiveSliderOwner ~= sliderOwner then
			return
		end
		if
			input == sliderInput
			or (
				sliderInput
				and sliderInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			)
		then
			Fn.updateFromX(input.Position.X)
		end
	end

	function Fn.onDragEnd(input)
		if not dragging or ActiveSliderOwner ~= sliderOwner then
			return
		end
		if
			input ~= sliderInput
			and not (
				sliderInput
				and sliderInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1
			)
		then
			return
		end
		Fn.releaseSlider()
		Core.Tween(knob, { Size = UDim2.fromOffset(13, 13) }, 0.16)
		Core.Tween(trackStroke, { Transparency = 0.8 }, 0.16)
		targetAlpha = Core.SafeAlpha(value, min, max)
		visualAlpha = targetAlpha
		Fn.setVisual(targetAlpha, true, 0.12)
	end

	jan:Add(hitBox.InputBegan:Connect(Core.SafeSignalFn(function(input)
		if
			input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch
		then
			return
		end
		if dragging or ActiveSliderOwner ~= nil then
			return
		end
		ActiveSliderOwner = sliderOwner
		dragging = true
		sliderInput = input
		Core.Tween(knob, { Size = UDim2.fromOffset(17, 17) }, 0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		Core.Tween(trackStroke, { Transparency = 0.3 }, 0.12)
		Fn.updateFromX(input.Position.X)

		Fn.stopFollow()
		followConn = RunService.RenderStepped:Connect(Core.SafeSignalFn(function(dt)
			if not track.Parent then
				Fn.stopFollow()
				return
			end
			local a = 1 - math.exp(-SLIDER_SMOOTH * dt)
			visualAlpha = visualAlpha + (targetAlpha - visualAlpha) * a
			if math.abs(targetAlpha - visualAlpha) < 0.001 then
				visualAlpha = targetAlpha
			end
			Fn.setVisual(visualAlpha, false)
		end))
		dragConns[1] = UserInputService.InputChanged:Connect(Core.SafeSignalFn(Fn.onDragMove))
		dragConns[2] = UserInputService.InputEnded:Connect(Core.SafeSignalFn(Fn.onDragEnd))
		dragConns[3] = UserInputService.WindowFocusReleased:Connect(Core.SafeSignalFn(Fn.releaseSlider))
	end)))

	api = {
		Instance = card,
		Value = value,
		Set = function(_, v, silent)
			local nextVal = Core.SnapToIncrement(math.clamp(tonumber(v) or min, min, max), min, max, increment)
			if nextVal == value then
				api.Value = value
				if not silent then
					Fn.fireChanged(value)
				end
				return
			end
			moveTo(nextVal, true)
			api.Value = value
			if not silent then
				Fn.fireChanged(value)
			end
		end,
		SetValue = function(_, v, silent)
			api:Set(v, silent)
		end,
		Get = function()
			return value
		end,
		SetRange = function(_, newMin, newMax)
			min, max = newMin, newMax
			moveTo(math.clamp(value, min, max), true)
			api.Value = value
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			Fn.stopFollow()
			signal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "Slider")
end

function Tab:CreateSlider(idxOrOpts, maybeOpts)
	return self:AddSlider(idxOrOpts, maybeOpts)
end

function Core.ComputePopupPosition(window, card, w, h, bounds)
	local s = Core.GetUIScale()
	local realW, realH = w * s, h * s

	local view = Core.ViewportSize()

	local winPos = (bounds and bounds.AbsolutePosition) or window.AbsolutePosition
	local winSize = (bounds and bounds.AbsoluteSize) or window.AbsoluteSize
	local cardPos = card.AbsolutePosition

	local cardSize = card.AbsoluteSize
	local pad = 8 * s

	local minX = winPos.X + pad
	local maxX = winPos.X + winSize.X - realW - pad
	local px
	if maxX < minX then
		px = winPos.X + (winSize.X - realW) / 2
	else
		px = Core.SafeClamp(cardPos.X + cardSize.X - realW + 2 * s, minX, maxX)
	end

	local topLimit = winPos.Y + pad
	local bottomLimit = winPos.Y + winSize.Y - pad

	local anchorY = cardPos.Y + cardSize.Y / 2
	local py = anchorY - realH / 2

	if py < topLimit then
		py = topLimit
	end
	if py + realH > bottomLimit then
		py = bottomLimit - realH
	end
	if py < topLimit then
		py = topLimit
	end

	px = Core.SafeClamp(px, 8, math.max(8, view.X - realW - 8))
	py = Core.SafeClamp(py, 8, math.max(8, view.Y - realH - 8))

	return math.round(px / s), math.round(py / s)
end

function Tab:AddDropdown(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local ownerTab = self
	function Fn.optionText(v)
		if typeof(v) == "Instance" then
			return v.Name
		end
		if type(v) == "table" then
			local picked = v.FileName or v.Name or v.Text or v.Label or v.Title or v.Value
			if picked ~= nil then
				return tostring(picked)
			end
			return ""
		end
		if v == nil then
			return ""
		end
		return tostring(v)
	end

	local optionItems = {}
	local options = {}
	local isFluentMulti = (opts.Multi == true and opts.MultiSelect == nil)
	local isMulti = (opts.MultiSelect == true) or (opts.Multi == true)
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local jan = self._janitor

	function Fn.rebuildOptions(list)
		table.clear(optionItems)
		table.clear(options)
		if type(list) == "table" then
			for _, raw in list do
				local label = Fn.optionText(raw)
				if label ~= "" then
					local id = #optionItems + 1
					optionItems[id] = { Id = id, Raw = raw, Label = label }
					options[id] = raw
				end
			end
		end
	end
	Fn.rebuildOptions(opts.Options or {})

	function Fn.findIdByValue(val)
		for _, item in optionItems do
			if item.Raw == val then
				return item.Id
			end
		end
		local txt = Fn.optionText(val)
		if txt ~= "" then
			for _, item in optionItems do
				if item.Label == txt then
					return item.Id
				end
			end
		end
		return nil
	end

	local selected
	if isMulti then
		selected = {}
		if type(opts.Default) == "table" then
			for k, v in opts.Default do
				if type(k) == "number" then
					local id = Fn.findIdByValue(v)
					if id then
						selected[id] = true
					end
				elseif v == true then
					local id = Fn.findIdByValue(k)
					if id then
						selected[id] = true
					end
				end
			end
		elseif opts.Default ~= nil then
			local id = Fn.findIdByValue(opts.Default)
			if id then
				selected[id] = true
			end
		end
	else
		if opts.Default ~= nil then
			local id = Fn.findIdByValue(opts.Default)
			if not id and type(opts.Default) == "number" and optionItems[opts.Default] then
				id = opts.Default
			end
			selected = id
		else
			selected = optionItems[1] and 1 or nil
		end
	end

	local api
	local signal = Core.MakeSignal()

	function Fn.getValueOut()
		if isMulti then
			if isFluentMulti then
				local map = {}
				for _, item in optionItems do
					if selected[item.Id] then
						map[item.Raw] = true
					end
				end
				return map
			end
			local list = {}
			for _, item in optionItems do
				if selected[item.Id] then
					table.insert(list, item.Label)
				end
			end
			return list
		end
		local item = selected and optionItems[selected] or nil
		return item and item.Raw or nil
	end

	function Fn.fireChanged(newValue)
		if api then
			api.Value = newValue
		end
		if opts.Callback then
			Core.SafeSpawn(opts.Callback, newValue)
		end
		signal.Fire(newValue)
	end

	function Fn.isOptionSelected(id)
		if isMulti then
			return selected[id] == true
		end
		return id == selected
	end

	function Fn.formatValue()
		if isMulti then
			local count, firstLabel = 0, nil
			for _, item in optionItems do
				if selected[item.Id] then
					count += 1
					if count == 1 then
						firstLabel = item.Label
					end
				end
			end
			if count == 0 then
				return "None"
			end
			if count == 1 then
				return firstLabel or "None"
			end
			return count .. " selected"
		end
		local item = selected and optionItems[selected] or nil
		return (item and item.Label ~= "" and item.Label) or "None"
	end

	local card = Core.BaseCard(self._page, height)
	local textX = Core.AddLeadingIcon(card, opts.Icon, height)

	local initialTxt = Fn.formatValue()
	local pillWidth = math.clamp(Core.MeasureText(initialTxt, 12, 400) + 38, 86, 168)

	local valuePill = Instance.new("Frame")
	valuePill.Name = "ValuePill"
	valuePill.AnchorPoint = Vector2.new(1, 0.5)
	valuePill.Position = UDim2.new(1, -12, 0.5, 0)
	valuePill.Size = UDim2.fromOffset(pillWidth, 26)
	valuePill.BackgroundColor3 = DexUI.Theme.Background
	valuePill.BackgroundTransparency = 0.25
	valuePill.BorderSizePixel = 0
	valuePill.ZIndex = Z.Content + 1
	valuePill.Parent = card
	Core.Role(valuePill, "Background")
	Core.Corner(valuePill, 8)
	if DexUI.Config.CardStyle == "Clean" then
		DexUI._Vfx.KeepTone(Core.Stroke(valuePill, DexUI.Tone("Line2"), 1, 0), "Color", "Line2")
	else
		Core.Stroke(valuePill, DexUI.Theme.Accent, 1, 0.7)
	end

	local valueLabel = Instance.new("TextLabel")
	valueLabel.BackgroundTransparency = 1
	valueLabel.FontFace = DexUI.Theme.Font
	valueLabel.Text = initialTxt
	valueLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(valueLabel, "Text")
	valueLabel.TextSize = 12
	valueLabel.TextTruncate = Enum.TextTruncate.AtEnd
	valueLabel.TextXAlignment = Enum.TextXAlignment.Left
	valueLabel.AnchorPoint = Vector2.new(0, 0.5)
	valueLabel.Position = UDim2.new(0, 10, 0.5, 0)
	valueLabel.Size = UDim2.new(1, -30, 1, 0)
	valueLabel.ZIndex = Z.Content + 2
	valueLabel.Parent = valuePill

	local chevron = Instance.new("ImageLabel")
	chevron.BackgroundTransparency = 1
	chevron.Image = Core.ResolveIcon("chevron-down")
	chevron.ImageColor3 = DexUI.Theme.Accent
	Core.Role(chevron, "Accent")
	chevron.Size = UDim2.fromOffset(13, 13)
	chevron.AnchorPoint = Vector2.new(1, 0.5)
	chevron.Position = UDim2.new(1, -8, 0.5, 0)
	chevron.ZIndex = Z.Content + 2
	chevron.Parent = valuePill

	local _, _, refreshDropdownLayout = Core.AddTitleDesc(card, textX, function()
		return pillWidth + 22
	end, opts.Text or "Dropdown", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Dropdown", card)

	function Fn.syncValuePill()
		local txt = Fn.formatValue()
		valueLabel.Text = txt
		local tw = Core.MeasureText(txt, 12, 400)
		local targetW = math.clamp(tw + 38, 86, 168)
		if math.abs(targetW - pillWidth) >= 2 then
			pillWidth = targetW
			valuePill.Size = UDim2.fromOffset(pillWidth, 26)
			refreshDropdownLayout()
		end
	end

	local click = Instance.new("TextButton")
	click.Text = ""
	click.AutoButtonColor = false
	click.BackgroundTransparency = 1
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = Z.Content + 3
	click.Parent = card

	local popupOpen = false
	local popupFrame, popupBackdrop, followConn, searchConn
	local searchGen = 0
	local scrollConns = {}
	local optionButtons = {}

	function Fn.closePopup()
		if not popupOpen then
			return
		end
		popupOpen = false
		Core.RegisterPopupClose(Fn.closePopup)
		Core.Tween(chevron, { Rotation = 0 }, 0.18)

		searchGen += 1
		if searchConn then
			searchConn:Disconnect()
			searchConn = nil
		end
		if followConn then
			followConn:Disconnect()
			followConn = nil
		end
		for i = 1, #scrollConns do
			scrollConns[i]:Disconnect()
		end
		table.clear(scrollConns)
		table.clear(optionButtons)

		if popupBackdrop then
			popupBackdrop:Destroy()
			popupBackdrop = nil
		end

		if popupFrame then
			local pf = popupFrame
			popupFrame = nil
			Core.Tween(
				pf,
				{ Size = UDim2.new(0, pf.Size.X.Offset, 0, 0), GroupTransparency = 1 },
				0.22,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.In
			)
			Core.SafeDelay(0.24, function()
				if pf then
					pf:Destroy()
				end
			end)
		end
	end

	function Fn.refreshOptionVisual(id)
		local entry = optionButtons[id]
		if not entry then
			return
		end
		local sel = Fn.isOptionSelected(id)
		Core.Tween(entry.button, { BackgroundTransparency = sel and 0.9 or 1 }, 0.12)
		Core.Tween(entry.label, { TextColor3 = sel and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.12)
		if entry.check then
			entry.check:SetAttribute(ROLE_ATTR, sel and "Accent" or nil)
			RoleRegistry[entry.check] = sel and "Accent" or nil
			Core.Tween(entry.check, {
				BackgroundColor3 = sel and DexUI.Theme.Accent or Color3.new(1, 1, 1),
				BackgroundTransparency = sel and 0 or 0.9,
			}, 0.12)
		end
		if entry.checkIcon then
			Core.Tween(entry.checkIcon, { ImageTransparency = sel and 0 or 1 }, 0.12)
		end
	end

	function Fn.openPopup()
		local SubFn = {}
		if popupOpen then
			return
		end
		popupOpen = true
		Core.RegisterPopupOpen(Fn.closePopup)
		Core.Tween(chevron, { Rotation = 180 }, 0.18)

		local root = DexUI._Root
		local mainWindow = self._window and self._window._gui or root

		local area = self._window and self._window._content
		local areaH = (area and area.AbsoluteSize.Y or mainWindow.AbsoluteSize.Y) / Core.GetUIScale()
		local areaW = (area and area.AbsoluteSize.X or mainWindow.AbsoluteSize.X) / Core.GetUIScale()

		local useSearch = #optionItems > 18
		local searchBarH = useSearch and 34 or 0
		local rowH, padV = IsMobileDevice and 34 or 30, 12
		local visibleEstimate = math.min(#optionItems, 80)
		local contentH = searchBarH + visibleEstimate * rowH + math.max(visibleEstimate - 1, 0) * 2 + padV
		local maxByArea = math.max(rowH * 3 + padV + searchBarH, areaH * (IsMobileDevice and 0.58 or 0.78))
		local targetHeight = math.min(
			contentH,
			(IsMobileDevice and 190 or 224) + (useSearch and 28 or 0),
			math.max(1, (Core.ViewportSize().Y - 16) / Core.GetUIScale()),
			maxByArea
		)

		local trailing = isMulti and 44 or 34
		local popupW = IsMobileDevice and 156 or 140
		local sampleStep = math.max(1, math.floor(#optionItems / 60))
		for idx = 1, #optionItems, sampleStep do
			local w = Core.MeasureText(optionItems[idx].Label, 13, 1000)
			popupW = math.max(popupW, w + trailing + 22)
		end
		popupW = math.min(popupW, Core.ViewportSize().X / Core.GetUIScale() - 24, math.max(132, areaW - 8))

		popupBackdrop = Core.MakePopupBackdrop(Fn.closePopup)

		popupFrame = Instance.new("CanvasGroup")
		popupFrame.Name = "DropdownPopup"
		popupFrame.Active = true
		popupFrame.BackgroundColor3 = DexUI.Theme.Background:Lerp(DexUI.Theme.Surface, 0.72)
		popupFrame.BackgroundTransparency = 0.04
		popupFrame.GroupTransparency = 1
		popupFrame.BorderSizePixel = 0
		popupFrame.ZIndex = Z.Popup
		popupFrame.Size = UDim2.new(0, popupW, 0, 0)
		popupFrame.Parent = root
		Core.Corner(popupFrame, 10)
		local calmPopup = DexUI.Config.CardStyle == "Clean"
		local popupStroke = Core.Stroke(
			popupFrame,
			calmPopup and DexUI.Tone("Line2") or DexUI.Theme.Accent,
			calmPopup and 1 or 1.2,
			0.48
		)

		Core.GlassLayer(popupFrame, 10, 0.97)

		local px, py =
			Core.ComputePopupPosition(mainWindow, card, popupW, targetHeight, self._window and self._window._content)
		popupFrame.Position = UDim2.fromOffset(px, py)

		local searchBox
		if useSearch then
			local searchBar = Instance.new("Frame")
			searchBar.Name = "SearchBar"
			searchBar.BackgroundColor3 = Color3.new(1, 1, 1)
			searchBar.BackgroundTransparency = 0.93
			searchBar.BorderSizePixel = 0
			searchBar.Position = UDim2.fromOffset(8, 8)
			searchBar.Size = UDim2.new(1, -16, 0, 26)
			searchBar.ZIndex = Z.Popup + 2
			searchBar.Parent = popupFrame
			Core.Corner(searchBar, 7)
			Core.Stroke(searchBar, Color3.new(1, 1, 1), 1, 0.88)

			local searchIcon = Instance.new("ImageLabel")
			searchIcon.BackgroundTransparency = 1
			searchIcon.Image = Core.ResolveIcon("search")
			searchIcon.ImageColor3 = DexUI.Theme.TextDim
			searchIcon.Size = UDim2.fromOffset(12, 12)
			searchIcon.AnchorPoint = Vector2.new(0, 0.5)
			searchIcon.Position = UDim2.new(0, 8, 0.5, 0)
			searchIcon.ZIndex = Z.Popup + 3
			searchIcon.Parent = searchBar

			searchBox = Instance.new("TextBox")
			searchBox.ClearTextOnFocus = false
			searchBox.FontFace = DexUI.Theme.FontRegular
			searchBox.PlaceholderText = "Search " .. tostring(#optionItems) .. " options..."
			searchBox.PlaceholderColor3 = Color3.fromRGB(120, 120, 125)
			searchBox.Text = ""
			searchBox.TextColor3 = DexUI.Theme.Text
			searchBox.TextSize = 12
			searchBox.TextXAlignment = Enum.TextXAlignment.Left
			searchBox.BackgroundTransparency = 1
			searchBox.Position = UDim2.fromOffset(26, 0)
			searchBox.Size = UDim2.new(1, -32, 1, 0)
			searchBox.ZIndex = Z.Popup + 3
			searchBox.Parent = searchBar
		end

		local optionsHolder = Instance.new("ScrollingFrame")
		optionsHolder.Name = "Options"
		optionsHolder.BackgroundTransparency = 1
		optionsHolder.BorderSizePixel = 0
		optionsHolder.Position = UDim2.fromOffset(0, searchBarH)
		optionsHolder.Size = UDim2.new(1, 0, 1, -searchBarH)
		optionsHolder.ScrollingDirection = Enum.ScrollingDirection.Y
		optionsHolder.ScrollBarThickness = 0
		optionsHolder.AutomaticCanvasSize = Enum.AutomaticSize.Y
		optionsHolder.CanvasSize = UDim2.new(0, 0, 0, 0)
		optionsHolder.ZIndex = Z.Popup + 1
		optionsHolder.Parent = popupFrame

		local optPad = Instance.new("UIPadding")
		optPad.PaddingTop = UDim.new(0, 6)
		optPad.PaddingBottom = UDim.new(0, 6)
		optPad.PaddingLeft = UDim.new(0, 6)
		optPad.PaddingRight = UDim.new(0, 16)
		optPad.Parent = optionsHolder

		local optLayout = Instance.new("UIListLayout")
		optLayout.Padding = UDim.new(0, 2)
		optLayout.SortOrder = Enum.SortOrder.LayoutOrder
		optLayout.Parent = optionsHolder

		Core.RegisterWheelSurface(popupFrame)
		Core.AddScrollbar(optionsHolder)
		Core.AddContentScrollThumb(optionsHolder, optLayout, popupFrame, {
			Add = function(_, conn)
				table.insert(scrollConns, conn)
			end,
		})

		function SubFn.renderList(filterQuery)
			for _, child in optionsHolder:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			table.clear(optionButtons)

			local q = tostring(filterQuery or ""):lower()
			local matched, totalMatched = 0, 0
			local maxRender = 80
			for _, item in optionItems do
				if q == "" or item.Label:lower():find(q, 1, true) then
					totalMatched += 1
					if matched < maxRender then
						matched += 1
						local id = item.Id
						local optBtn = Instance.new("TextButton")
						optBtn.Text = ""
						optBtn.AutoButtonColor = false
						optBtn.BackgroundColor3 = Color3.new(1, 1, 1)
						optBtn.BackgroundTransparency = Fn.isOptionSelected(id) and 0.9 or 1
						optBtn.BorderSizePixel = 0
						optBtn.Size = UDim2.new(1, 0, 0, rowH)
						optBtn.LayoutOrder = matched
						optBtn.ZIndex = Z.Popup + 2
						optBtn.Parent = optionsHolder
						Core.Corner(optBtn, 8)

						local optLabel = Instance.new("TextLabel")
						optLabel.BackgroundTransparency = 1
						optLabel.FontFace = DexUI.Theme.FontRegular
						optLabel.Text = item.Label
						optLabel.TextColor3 = Fn.isOptionSelected(id) and DexUI.Theme.Text or DexUI.Theme.TextDim
						optLabel.TextSize = 13
						optLabel.TextXAlignment = Enum.TextXAlignment.Left
						optLabel.TextTruncate = Enum.TextTruncate.AtEnd
						optLabel.Position = UDim2.fromOffset(10, 0)
						optLabel.Size = UDim2.new(1, -(isMulti and 44 or 34), 1, 0)
						optLabel.ZIndex = Z.Popup + 3
						optLabel.Parent = optBtn

						local entry = { button = optBtn, label = optLabel }

						if isMulti then
							local check = Instance.new("Frame")
							check.Name = "Check"
							check.AnchorPoint = Vector2.new(1, 0.5)
							check.Position = UDim2.new(1, -10, 0.5, 0)
							check.Size = UDim2.fromOffset(14, 14)
							check.BackgroundColor3 = Fn.isOptionSelected(id) and DexUI.Theme.Accent or Color3.new(1, 1, 1)
							check.BackgroundTransparency = Fn.isOptionSelected(id) and 0 or 0.9
							check:SetAttribute("DexUIAccent", true)
							check.BorderSizePixel = 0
							check.ZIndex = Z.Popup + 3
							check.Parent = optBtn
							Core.Corner(check, 4)
							Core.Stroke(check, Color3.new(1, 1, 1), 1, 0.75)

							local checkIcon = Instance.new("ImageLabel")
							checkIcon.Name = "Icon"
							checkIcon.BackgroundTransparency = 1
							checkIcon.Image = Core.ResolveIcon("check")
							checkIcon.ImageColor3 = DexUI.Theme.Background
							Core.Role(checkIcon, "Background")
							checkIcon.ImageTransparency = Fn.isOptionSelected(id) and 0 or 1
							checkIcon.Size = UDim2.fromOffset(10, 10)
							checkIcon.AnchorPoint = Vector2.new(0.5, 0.5)
							checkIcon.Position = UDim2.fromScale(0.5, 0.5)
							checkIcon.ZIndex = Z.Popup + 4
							checkIcon.Parent = check

							entry.check = check
							entry.checkIcon = checkIcon
						elseif Fn.isOptionSelected(id) then
							local check = Instance.new("ImageLabel")
							check.Name = "SingleCheck"
							check.BackgroundTransparency = 1
							check.Image = Core.ResolveIcon("check")
							check.ImageColor3 = DexUI.Theme.Text
							Core.Role(check, "Text")
							check.Size = UDim2.fromOffset(14, 14)
							check.AnchorPoint = Vector2.new(1, 0.5)
							check.Position = UDim2.new(1, -10, 0.5, 0)
							check.ZIndex = Z.Popup + 3
							check.Parent = optBtn
						end

						optionButtons[id] = entry

						optBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
							if not Fn.isOptionSelected(id) then
								Core.Tween(optBtn, { BackgroundTransparency = 0.85 }, 0.12)
							end
						end))
						optBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
							if not Fn.isOptionSelected(id) then
								Core.Tween(optBtn, { BackgroundTransparency = 1 }, 0.12)
							end
						end))

						optBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
							if isMulti then
								selected[id] = (not selected[id]) or nil
								Fn.refreshOptionVisual(id)
								Fn.syncValuePill()
								Fn.fireChanged(Fn.getValueOut())
							else
								selected = id
								Fn.syncValuePill()
								Fn.fireChanged(Fn.getValueOut())
								Fn.closePopup()
							end
						end))
					end
				end
			end

			if totalMatched > maxRender then
				local hint = Instance.new("TextLabel")
				hint.BackgroundTransparency = 1
				hint.FontFace = DexUI.Theme.FontRegular
				hint.Text = string.format("Showing %d of %d — use search to filter", maxRender, totalMatched)
				hint.TextColor3 = DexUI.Theme.TextDim
				hint.TextSize = 11
				hint.Size = UDim2.new(1, 0, 0, 22)
				hint.LayoutOrder = maxRender + 1
				hint.ZIndex = Z.Popup + 2
				hint.Parent = optionsHolder
			elseif matched == 0 then
				local empty = Instance.new("TextLabel")
				empty.BackgroundTransparency = 1
				empty.FontFace = DexUI.Theme.FontRegular
				empty.Text = "No matching options"
				empty.TextColor3 = DexUI.Theme.TextDim
				empty.TextSize = 12
				empty.Size = UDim2.new(1, 0, 0, 28)
				empty.LayoutOrder = 1
				empty.ZIndex = Z.Popup + 2
				empty.Parent = optionsHolder
			end
		end

		local lastSearchQ = ""
		SubFn.renderList("")
		if searchBox then
			searchConn = searchBox:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
				local qNow = searchBox.Text
				if qNow == lastSearchQ then return end
				lastSearchQ = qNow
				searchGen += 1
				local myGen = searchGen
				task.delay(0.045, function()
					if myGen == searchGen and popupFrame and popupFrame.Parent then
						SubFn.renderList(qNow)
					end
				end)
			end))
		end

		Core.Tween(popupFrame, {
			Size = UDim2.new(0, popupW, 0, targetHeight),
			GroupTransparency = 0,
		}, 0.24, MOTION.Style, MOTION.Direction)
		Core.Tween(
			popupStroke,
			{ Transparency = calmPopup and 0 or 0.36 },
			MOTION.Normal,
			MOTION.Style,
			MOTION.Direction
		)

		local lastCardPos, lastCardSize, lastWinPos, lastWinSize
		followConn = RunService.RenderStepped:Connect(Core.SafeSignalFn(function()
			if not popupFrame or not popupFrame.Parent or not card.Parent then
				Fn.closePopup()
				return
			end
			local cardPos, cardSize = card.AbsolutePosition, card.AbsoluteSize
			local winPos, winSize = mainWindow.AbsolutePosition, mainWindow.AbsoluteSize
			local outOfView = not card.Visible
				or cardSize.Y <= 0
				or (ownerTab and ownerTab._group and not ownerTab._group.Visible)
				or cardPos.Y + cardSize.Y < winPos.Y + 40
				or cardPos.Y > winPos.Y + winSize.Y - 10
			if outOfView then
				Fn.closePopup()
				return
			end
			if cardPos == lastCardPos and cardSize == lastCardSize and winPos == lastWinPos and winSize == lastWinSize then
				return
			end
			lastCardPos, lastCardSize, lastWinPos, lastWinSize = cardPos, cardSize, winPos, winSize
			local nx, ny = Core.ComputePopupPosition(
				mainWindow,
				card,
				popupW,
				targetHeight,
				ownerTab and ownerTab._window and ownerTab._window._content
			)
			popupFrame.Position = UDim2.fromOffset(nx, ny)
		end))
		jan:Add(followConn)
	end

	click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if popupOpen then
			Fn.closePopup()
		else
			Fn.openPopup()
		end
	end))

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
	end))

	api = {
		Instance = card,
		Value = Fn.getValueOut(),
		Values = options,
		Set = function(_, v, silent)
			if isMulti then
				if type(v) == "table" then
					local hasBoolKeys = false
					for k, stateVal in v do
						if type(k) ~= "number" and type(stateVal) == "boolean" then
							hasBoolKeys = true
							break
						end
					end
					if hasBoolKeys then
						selected = {}
						for rawKey, stateVal in v do
							local id = Fn.findIdByValue(rawKey)
							if id then
								selected[id] = stateVal == true or nil
							end
						end
					else
						selected = {}
						for _, rawVal in v do
							local id = Fn.findIdByValue(rawVal)
							if id then
								selected[id] = true
							end
						end
					end
				end
			else
				local id = Fn.findIdByValue(v)
				if not id and type(v) == "number" and optionItems[v] then
					id = v
				end
				selected = id
			end
			Fn.syncValuePill()
			for _, item in optionItems do
				Fn.refreshOptionVisual(item.Id)
			end
			local outVal = Fn.getValueOut()
			api.Value = outVal
			if not silent then
				Fn.fireChanged(outVal)
			end
		end,
		SetValue = function(_, v, silent)
			api:Set(v, silent)
		end,
		Get = function()
			return Fn.getValueOut()
		end,
		SetOptions = function(_, newOptions)
			Fn.rebuildOptions(newOptions or {})
			api.Values = options
			if isMulti then
				selected = {}
			else
				selected = optionItems[1] and 1 or nil
			end
			api.Value = Fn.getValueOut()
			Fn.closePopup()
			Fn.syncValuePill()
		end,
		SetValues = function(_, newOptions)
			api:SetOptions(newOptions)
		end,
		Refresh = function(_, newOptions)
			if newOptions then
				api:SetOptions(newOptions)
			else
				Fn.closePopup()
				Fn.syncValuePill()
			end
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			Fn.closePopup()
			signal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "Dropdown")
end

function Tab:CreateDropdown(idxOrOpts, maybeOpts)
	return self:AddDropdown(idxOrOpts, maybeOpts)
end

function Tab:AddTextbox(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local card = Core.BaseCard(self._page, height)

	local textX = Core.AddLeadingIcon(card, opts.Icon, height)

	local iconGap, rightPad, pillMinW = 29, 12, 90
	local titleReserve = pillMinW + 26

	local _, _, refreshTextLayout = Core.AddTitleDesc(card, textX, function()
		return titleReserve
	end, opts.Text or "Textbox", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Textbox", card)

	local pill = Instance.new("Frame")
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.Position = UDim2.new(1, -14, 0.5, 0)
	pill.Size = UDim2.fromOffset(pillMinW, 26)
	pill.BackgroundColor3 = Color3.new(1, 1, 1)
	pill.BackgroundTransparency = 0.9
	pill.BorderSizePixel = 0
	pill.ZIndex = Z.Content + 2
	pill.Parent = card
	Core.Corner(pill, 8)
	local pillStroke = Core.Stroke(pill, Color3.new(1, 1, 1), 1, 0.88)

	local penIcon = Instance.new("ImageLabel")
	penIcon.BackgroundTransparency = 1
	penIcon.Image = Core.ResolveIcon("pencil")
	penIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(penIcon, "TextDim")
	penIcon.Size = UDim2.fromOffset(13, 13)
	penIcon.AnchorPoint = Vector2.new(0, 0.5)
	penIcon.Position = UDim2.new(0, 10, 0.5, 0)
	penIcon.ZIndex = Z.Content + 3
	penIcon.Parent = pill

	local box = Instance.new("TextBox")
	box.ClearTextOnFocus = false
	box.FontFace = DexUI.Theme.FontRegular
	box.PlaceholderText = opts.Placeholder or ""
	box.PlaceholderColor3 = DexUI.Tone("Faint")
	box.Text = tostring(opts.Default or "")
	box.TextColor3 = DexUI.Theme.Text
	Core.Role(box, "Text")
	box.TextSize = 13
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextYAlignment = Enum.TextYAlignment.Center
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.ClipsDescendants = true
	box.BackgroundTransparency = 1
	box.Position = UDim2.fromOffset(iconGap, 0)
	box.Size = UDim2.new(1, -(iconGap + 10), 1, 0)
	box.ZIndex = Z.Content + 3
	box.Parent = pill

	local currentPillW = pillMinW

	function Fn.resizePill(animated)
		local sample = box.Text ~= "" and box.Text or box.PlaceholderText
		local textW = Core.MeasureText(sample, 13, 2000)
		local desiredW = iconGap + textW + rightPad

		local realCardW = card.AbsoluteSize.X > 0 and card.AbsoluteSize.X or 400
		local cardW = realCardW / Core.GetUIScale()
		local maxW = math.max(pillMinW, math.floor(cardW * 0.5))
		local targetW = math.clamp(desiredW, pillMinW, maxW)

		if math.abs(targetW - currentPillW) < 1 then
			return
		end
		currentPillW = targetW
		titleReserve = targetW + 26
		refreshTextLayout()

		if animated == false then
			pill.Size = UDim2.fromOffset(targetW, 26)
		else
			Core.Tween(
				pill,
				{ Size = UDim2.fromOffset(targetW, 26) },
				0.18,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.Out
			)
		end
	end

	local api
	local signal = Core.MakeSignal()
	local suppressTextChanged = false
	function Fn.fireChanged(text, enterPressed)
		if api then
			api.Value = text
		end
		if opts.Callback then
			Core.SafeSpawn(opts.Callback, text, enterPressed)
		end
		signal.Fire(text, enterPressed)
	end

	box:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
		if suppressTextChanged then
			return
		end
		if opts.Numeric == true then
			local cleaned = box.Text:gsub("[^%d%.%-]", "")
			if cleaned ~= box.Text then
				suppressTextChanged = true
				box.Text = cleaned
				suppressTextChanged = false
			end
		end
		Fn.resizePill(true)
		if api then
			api.Value = box.Text
		end
		if opts.Finished == false then
			Fn.fireChanged(box.Text, false)
		end
	end))
	card:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(function()
		Fn.resizePill(false)
	end))
	Core.SafeDefer(function()
		Fn.resizePill(false)
	end)

	local cardClick = Instance.new("TextButton")
	cardClick.Name = "CardFocus"
	cardClick.Text = ""
	cardClick.AutoButtonColor = false
	cardClick.BackgroundTransparency = 1
	cardClick.Size = UDim2.fromScale(1, 1)
	cardClick.ZIndex = Z.Content + 1
	cardClick.Parent = card
	self._janitor:Add(cardClick.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if box.Parent then
			box:CaptureFocus()
		end
	end)))

	self._janitor:Add(box.Focused:Connect(Core.SafeSignalFn(function()
		Core.Tween(pillStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)
		Core.Tween(pill, { BackgroundTransparency = 0.82 }, 0.18)
	end)))

	self._janitor:Add(box.FocusLost:Connect(Core.SafeSignalFn(function(enterPressed)
		Core.Tween(pillStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.88 }, 0.18)
		Core.Tween(pill, { BackgroundTransparency = 0.9 }, 0.18)
		if opts.Finished ~= false then
			Fn.fireChanged(box.Text, enterPressed)
		end
	end)))

	api = {
		Instance = card,
		Value = box.Text,
		Set = function(_, v, silent)
			suppressTextChanged = true
			box.Text = tostring(v or "")
			suppressTextChanged = false
			api.Value = box.Text
			Fn.resizePill()
			if not silent then
				Fn.fireChanged(box.Text, false)
			end
		end,
		SetValue = function(_, v, silent)
			api:Set(v, silent)
		end,
		Get = function()
			return box.Text
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			signal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "Textbox")
end

function Tab:CreateInput(idxOrOpts, maybeOpts)
	return self:AddTextbox(idxOrOpts, maybeOpts)
end

function Core.MiniField(parent, label, width, zBase)
	zBase = zBase or Z.Popup

	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromOffset(width, 36)
	holder.ZIndex = zBase + 1
	holder.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.FontFace = DexUI.Theme.FontRegular
	lbl.Text = label
	lbl.TextColor3 = DexUI.Theme.TextDim
	Core.Role(lbl, "TextDim")
	lbl.TextSize = 11
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Size = UDim2.new(1, 0, 0, 12)
	lbl.ZIndex = zBase + 2
	lbl.Parent = holder

	local field = Instance.new("Frame")
	field.Position = UDim2.fromOffset(0, 12)
	field.Size = UDim2.new(1, 0, 0, 24)
	field.BackgroundColor3 = Color3.new(1, 1, 1)
	field.BackgroundTransparency = 0.92
	field.BorderSizePixel = 0
	field.ZIndex = zBase + 2
	field.Parent = holder
	Core.Corner(field, 7)
	local fieldStroke = Core.Stroke(field, Color3.new(1, 1, 1), 1, 0.88)

	local box = Instance.new("TextBox")
	box.ClearTextOnFocus = false
	box.FontFace = DexUI.Theme.FontRegular
	box.Text = ""
	box.TextColor3 = DexUI.Theme.Text
	Core.Role(box, "Text")
	box.TextSize = 13
	box.TextXAlignment = Enum.TextXAlignment.Center
	box.TextYAlignment = Enum.TextYAlignment.Center
	box.BackgroundTransparency = 1
	box.Size = UDim2.fromScale(1, 1)
	box.ZIndex = zBase + 3
	box.Parent = field

	box.Focused:Connect(Core.SafeSignalFn(function()
		Core.Tween(fieldStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)
		Core.Tween(field, { BackgroundTransparency = 0.84 }, 0.18)
	end))
	box.FocusLost:Connect(Core.SafeSignalFn(function()
		Core.Tween(fieldStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.88 }, 0.18)
		Core.Tween(field, { BackgroundTransparency = 0.92 }, 0.18)
	end))

	return holder, box
end

function Tab:AddColorPicker(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local jan = self._janitor

	local card = Core.BaseCard(self._page, height)
	local textX = Core.AddLeadingIcon(card, opts.Icon, height)
	Core.AddTitleDesc(card, textX, 52, opts.Text or "Color", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Color", card)

	local color = opts.Default or Color3.fromRGB(255, 255, 255)
	local hue, sat, val = Color3.toHSV(color)
	local hasAlpha = opts.Transparency ~= nil
	local alphaVal = hasAlpha and math.clamp(tonumber(opts.Transparency) or 0, 0, 1) or 0

	local swatchHolder = Instance.new("Frame")
	swatchHolder.AnchorPoint = Vector2.new(1, 0.5)
	swatchHolder.Position = UDim2.new(1, -14, 0.5, 0)
	swatchHolder.Size = UDim2.fromOffset(24, 24)
	swatchHolder.BackgroundColor3 = Color3.new(1, 1, 1)
	swatchHolder.BackgroundTransparency = 0.9
	swatchHolder.BorderSizePixel = 0
	swatchHolder.ZIndex = Z.Content + 1
	swatchHolder.Parent = card
	Core.Corner(swatchHolder, 6)
	local swatchStroke = Core.Stroke(swatchHolder, Color3.new(1, 1, 1), 1, 0.85)

	local swatch = Instance.new("Frame")
	swatch.AnchorPoint = Vector2.new(0.5, 0.5)
	swatch.Position = UDim2.fromScale(0.5, 0.5)
	swatch.Size = UDim2.fromOffset(16, 16)
	swatch.BackgroundColor3 = color
	swatch.BackgroundTransparency = hasAlpha and alphaVal * 0.85 or 0
	swatch.BorderSizePixel = 0
	swatch.ZIndex = Z.Content + 2
	swatch.Parent = swatchHolder
	Core.Corner(swatch, 4)

	local click = Instance.new("TextButton")
	click.Text = ""
	click.AutoButtonColor = false
	click.BackgroundTransparency = 1
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = Z.Content + 3
	click.Parent = card

	local popupOpen = false
	local popupFrame, popupBackdrop, followConn
	local svCursor, hueCursor, alphaCursor, svBox, hueBar, alphaBar, satGradient, alphaGrad
	local hexBox, rBox, gBox, bBox
	local originalHue, originalSat, originalVal, originalAlpha
	local draggingSV, draggingHue, draggingAlpha = false, false, false
	local colorInput = nil
	local dragEndedAt = 0
	local syncingHex = false

	function Fn.currentColor()
		return Color3.fromHSV(hue, sat, val)
	end

	function Fn.syncFields()
		if svCursor then
			svCursor.Position = UDim2.new(sat, 0, 1 - val, 0)
		end
		if hueCursor then
			hueCursor.Position = UDim2.new(hue, 0, 0.5, 0)
		end
		if alphaCursor then
			alphaCursor.Position = UDim2.new(1 - alphaVal, 0, 0.5, 0)
		end
		if svBox then
			svBox.BackgroundColor3 = Color3.new(1, 1, 1)
		end
		if satGradient then
			satGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromHSV(hue, 1, 1))
		end

		local c = Fn.currentColor()
		if alphaGrad then
			alphaGrad.Color = ColorSequence.new(c, c)
		end
		local r = math.floor(c.R * 255 + 0.5)
		local g = math.floor(c.G * 255 + 0.5)
		local b = math.floor(c.B * 255 + 0.5)
		if hexBox and not hexBox:IsFocused() then
			syncingHex = true
			hexBox.Text = "#" .. c:ToHex():upper()
			syncingHex = false
		end
		if rBox and not rBox:IsFocused() then
			rBox.Text = tostring(r)
		end
		if gBox and not gBox:IsFocused() then
			gBox.Text = tostring(g)
		end
		if bBox and not bBox:IsFocused() then
			bBox.Text = tostring(b)
		end
	end

	local api
	local signal = Core.MakeSignal()
	local lastFired = nil
	local lastFiredAlpha = nil

	function Fn.ColorsClose(a, b)
		if a == nil or b == nil then
			return false
		end
		return math.abs(a.R - b.R) < 0.001 and math.abs(a.G - b.G) < 0.001 and math.abs(a.B - b.B) < 0.001
	end

	function Fn.applyColor(fireCallback)
		local c = Fn.currentColor()
		swatch.BackgroundColor3 = c
		swatch.BackgroundTransparency = hasAlpha and (alphaVal * 0.85) or 0
		if api then
			api.Value = c
			if hasAlpha then
				api.Transparency = alphaVal
			end
		end
		Fn.syncFields()
		if fireCallback then
			local alphaChanged = hasAlpha and (lastFiredAlpha == nil or math.abs(alphaVal - lastFiredAlpha) >= 0.005)
			if not Fn.ColorsClose(c, lastFired) or alphaChanged then
				lastFired = c
				lastFiredAlpha = alphaVal
				if opts.Callback then
					if hasAlpha then
						Core.SafeSpawn(opts.Callback, c, alphaVal)
					else
						Core.SafeSpawn(opts.Callback, c)
					end
				end
				signal.Fire(c, hasAlpha and alphaVal or nil)
			end
		end
	end

	function Fn.closePopup()
		if not popupOpen then
			return
		end
		popupOpen = false
		draggingSV, draggingHue, draggingAlpha = false, false, false
		colorInput = nil
		Core.RegisterPopupClose(Fn.closePopup)
		Core.Tween(swatchStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.85 }, 0.18)

		if followConn then
			followConn:Disconnect()
			followConn = nil
		end
		if popupBackdrop then
			popupBackdrop:Destroy()
			popupBackdrop = nil
		end

		if popupFrame then
			local pf = popupFrame
			popupFrame = nil
			svCursor, hueCursor, alphaCursor, svBox, hueBar, alphaBar, satGradient, alphaGrad =
				nil, nil, nil, nil, nil, nil, nil, nil
			hexBox, rBox, gBox, bBox = nil, nil, nil, nil
			Core.Tween(
				pf,
				{ Size = UDim2.new(0, pf.Size.X.Offset, 0, 0) },
				0.32,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.In
			)
			Core.Tween(pf, { BackgroundTransparency = 1 }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			Core.SafeDelay(0.4, function()
				if pf then
					pf:Destroy()
				end
			end)
		end
	end

	function Fn.updateSV(inputPos)
		if not svBox or svBox.AbsoluteSize.X <= 0 then
			return
		end
		local rel, sz = svBox.AbsolutePosition, svBox.AbsoluteSize
		sat = math.clamp((inputPos.X - rel.X) / sz.X, 0, 1)
		val = 1 - math.clamp((inputPos.Y - rel.Y) / sz.Y, 0, 1)
		Fn.applyColor(true)
	end

	function Fn.updateHue(inputPos)
		if not hueBar or hueBar.AbsoluteSize.X <= 0 then
			return
		end
		local rel, sz = hueBar.AbsolutePosition, hueBar.AbsoluteSize
		hue = math.clamp((inputPos.X - rel.X) / sz.X, 0, 1)
		Fn.applyColor(true)
	end

	function Fn.updateAlpha(inputPos)
		if not alphaBar or alphaBar.AbsoluteSize.X <= 0 then
			return
		end
		local rel, sz = alphaBar.AbsolutePosition, alphaBar.AbsoluteSize
		local pct = math.clamp((inputPos.X - rel.X) / sz.X, 0, 1)
		alphaVal = math.clamp(1 - pct, 0, 1)
		Fn.applyColor(true)
	end

	jan:Add(UserInputService.InputChanged:Connect(Core.SafeSignalFn(function(input)
		if not popupFrame then
			return
		end
		if
			input ~= colorInput
			and not (
				colorInput
				and colorInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			)
		then
			return
		end
		if draggingSV then
			Fn.updateSV(input.Position)
		end
		if draggingHue then
			Fn.updateHue(input.Position)
		end
		if draggingAlpha then
			Fn.updateAlpha(input.Position)
		end
	end)))

	jan:Add(UserInputService.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if
			input == colorInput
			or (
				colorInput
				and colorInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1
			)
		then
			if draggingSV or draggingHue or draggingAlpha then
				dragEndedAt = os.clock()
			end
			draggingSV, draggingHue, draggingAlpha = false, false, false
			colorInput = nil
		end
	end)))

	function Fn.requestCloseFromBackdrop()
		if draggingSV or draggingHue or draggingAlpha then
			return
		end
		if os.clock() - dragEndedAt < 0.2 then
			return
		end
		Fn.closePopup()
	end

	function Fn.openPopup()
		local SubFn = {}
		if popupOpen then
			return
		end
		popupOpen = true
		originalHue, originalSat, originalVal, originalAlpha = hue, sat, val, alphaVal
		lastFired = Fn.currentColor()
		lastFiredAlpha = alphaVal
		Core.RegisterPopupOpen(Fn.closePopup)
		Core.Tween(swatchStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)

		local root = DexUI._Root
		local mainWindow = self._window and self._window._gui or root
		local extraAlphaH = hasAlpha and 24 or 0
		local baseH = 290 + extraAlphaH
		local popupW, popupH = 208, math.min(baseH, math.max(1, (Core.ViewportSize().Y - 16) / Core.GetUIScale()))

		popupBackdrop = Core.MakePopupBackdrop(Fn.requestCloseFromBackdrop)

		popupFrame = Instance.new("ScrollingFrame")
		popupFrame.CanvasSize = UDim2.fromOffset(0, baseH)
		popupFrame.ScrollingDirection = Enum.ScrollingDirection.Y
		popupFrame.ScrollBarThickness = 0
		popupFrame.ScrollBarImageColor3 = DexUI.Theme.TextDim
		popupFrame.ScrollBarImageTransparency = 1
		popupFrame.BorderSizePixel = 0
		popupFrame.Name = "ColorPickerPopup"
		popupFrame.Active = true
		popupFrame.BackgroundColor3 = DexUI.Theme.Background
		popupFrame.BackgroundTransparency = 1
		popupFrame.ClipsDescendants = true
		popupFrame.ZIndex = Z.Popup
		popupFrame.Size = UDim2.new(0, popupW, 0, 0)
		popupFrame.Parent = root
		Core.Corner(popupFrame, 10)
		local popupStroke = Core.Stroke(popupFrame, Color3.new(1, 1, 1), 1, 0.92)
		Core.GlassLayer(popupFrame, 10, 0.985)

		local px, py = Core.ComputePopupPosition(mainWindow, card, popupW, popupH, self._window and self._window._content)
		popupFrame.Position = UDim2.fromOffset(px, py)

		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 14)
		pad.PaddingBottom = UDim.new(0, 14)
		pad.PaddingLeft = UDim.new(0, 14)
		pad.PaddingRight = UDim.new(0, 14)
		pad.Parent = popupFrame

		local innerW = popupW - 28

		svBox = Instance.new("Frame")
		svBox.Active = true
		svBox.Position = UDim2.fromOffset(0, 0)
		svBox.Size = UDim2.fromOffset(innerW, 104)
		svBox.BackgroundColor3 = Color3.new(1, 1, 1)
		svBox.BorderSizePixel = 0
		svBox.ClipsDescendants = true
		svBox.ZIndex = Z.Popup + 1
		svBox.Parent = popupFrame
		Core.Corner(svBox, 8)

		satGradient = Instance.new("UIGradient")
		satGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromHSV(hue, 1, 1))
		satGradient.Parent = svBox

		local valOverlay = Instance.new("Frame")
		valOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
		valOverlay.BorderSizePixel = 0
		valOverlay.Size = UDim2.fromScale(1, 1)
		valOverlay.ZIndex = Z.Popup + 1
		valOverlay.Parent = svBox
		local valGradient = Instance.new("UIGradient")
		valGradient.Rotation = 90
		valGradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 0),
		})
		valGradient.Parent = valOverlay

		local svCursorLayer = Instance.new("Frame")
		svCursorLayer.BackgroundTransparency = 1
		svCursorLayer.BorderSizePixel = 0
		svCursorLayer.ClipsDescendants = false
		svCursorLayer.Position = svBox.Position
		svCursorLayer.Size = svBox.Size
		svCursorLayer.ZIndex = Z.Popup + 2
		svCursorLayer.Parent = popupFrame

		svCursor = Instance.new("Frame")
		svCursor.AnchorPoint = Vector2.new(0.5, 0.5)
		svCursor.Position = UDim2.new(sat, 0, 1 - val, 0)
		svCursor.Size = UDim2.fromOffset(16, 16)
		svCursor.BackgroundTransparency = 1
		svCursor.ZIndex = Z.Popup + 3
		svCursor.Parent = svCursorLayer
		Core.Corner(svCursor, 8)
		Core.Stroke(svCursor, Color3.new(0, 0, 0), 2, 0.15)

		local svCursorInner = Instance.new("Frame")
		svCursorInner.AnchorPoint = Vector2.new(0.5, 0.5)
		svCursorInner.Position = UDim2.fromScale(0.5, 0.5)
		svCursorInner.Size = UDim2.fromOffset(11, 11)
		svCursorInner.BackgroundTransparency = 1
		svCursorInner.ZIndex = Z.Popup + 4
		svCursorInner.Parent = svCursor
		Core.Corner(svCursorInner, 6)
		Core.Stroke(svCursorInner, Color3.new(1, 1, 1), 2, 0)

		hueBar = Instance.new("Frame")
		hueBar.Active = true
		hueBar.Position = UDim2.fromOffset(0, 114)
		hueBar.Size = UDim2.fromOffset(innerW, 10)
		hueBar.BackgroundColor3 = Color3.new(1, 1, 1)
		hueBar.BorderSizePixel = 0
		hueBar.ClipsDescendants = true
		hueBar.ZIndex = Z.Popup + 1
		hueBar.Parent = popupFrame
		Core.Corner(hueBar, 5)

		local hueGradient = Instance.new("UIGradient")
		hueGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.000, Color3.fromHSV(0.000, 1, 1)),
			ColorSequenceKeypoint.new(0.166, Color3.fromHSV(0.166, 1, 1)),
			ColorSequenceKeypoint.new(0.333, Color3.fromHSV(0.333, 1, 1)),
			ColorSequenceKeypoint.new(0.500, Color3.fromHSV(0.500, 1, 1)),
			ColorSequenceKeypoint.new(0.666, Color3.fromHSV(0.666, 1, 1)),
			ColorSequenceKeypoint.new(0.833, Color3.fromHSV(0.833, 1, 1)),
			ColorSequenceKeypoint.new(1.000, Color3.fromHSV(1.000, 1, 1)),
		})
		hueGradient.Parent = hueBar

		local hueCursorLayer = Instance.new("Frame")
		hueCursorLayer.BackgroundTransparency = 1
		hueCursorLayer.BorderSizePixel = 0
		hueCursorLayer.ClipsDescendants = false
		hueCursorLayer.Position = hueBar.Position
		hueCursorLayer.Size = hueBar.Size
		hueCursorLayer.ZIndex = Z.Popup + 2
		hueCursorLayer.Parent = popupFrame

		hueCursor = Instance.new("Frame")
		hueCursor.AnchorPoint = Vector2.new(0.5, 0.5)
		hueCursor.Position = UDim2.new(hue, 0, 0.5, 0)
		hueCursor.Size = UDim2.fromOffset(6, 10)
		hueCursor.BackgroundColor3 = Color3.new(1, 1, 1)
		hueCursor.BorderSizePixel = 0
		hueCursor.ZIndex = Z.Popup + 3
		hueCursor.Parent = hueCursorLayer
		Core.Corner(hueCursor, 3)
		Core.Stroke(hueCursor, Color3.new(0, 0, 0), 1, 0.4)

		if hasAlpha then
			alphaBar = Instance.new("Frame")
			alphaBar.Active = true
			alphaBar.Position = UDim2.fromOffset(0, 134)
			alphaBar.Size = UDim2.fromOffset(innerW, 10)
			alphaBar.BackgroundColor3 = Color3.fromRGB(30, 34, 42)
			alphaBar.BorderSizePixel = 0
			alphaBar.ClipsDescendants = true
			alphaBar.ZIndex = Z.Popup + 1
			alphaBar.Parent = popupFrame
			Core.Corner(alphaBar, 5)

			local alphaFill = Instance.new("Frame")
			alphaFill.Size = UDim2.fromScale(1, 1)
			alphaFill.BorderSizePixel = 0
			alphaFill.BackgroundColor3 = Color3.new(1, 1, 1)
			alphaFill.ZIndex = Z.Popup + 2
			alphaFill.Parent = alphaBar
			Core.Corner(alphaFill, 5)
			alphaGrad = Instance.new("UIGradient")
			alphaGrad.Color = ColorSequence.new(Fn.currentColor(), Fn.currentColor())
			alphaGrad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.92),
				NumberSequenceKeypoint.new(1, 0),
			})
			alphaGrad.Parent = alphaFill

			local alphaCursorLayer = Instance.new("Frame")
			alphaCursorLayer.BackgroundTransparency = 1
			alphaCursorLayer.ClipsDescendants = false
			alphaCursorLayer.Position = alphaBar.Position
			alphaCursorLayer.Size = alphaBar.Size
			alphaCursorLayer.ZIndex = Z.Popup + 3
			alphaCursorLayer.Parent = popupFrame

			alphaCursor = Instance.new("Frame")
			alphaCursor.AnchorPoint = Vector2.new(0.5, 0.5)
			alphaCursor.Position = UDim2.new(1 - alphaVal, 0, 0.5, 0)
			alphaCursor.Size = UDim2.fromOffset(6, 10)
			alphaCursor.BackgroundColor3 = Color3.new(1, 1, 1)
			alphaCursor.BorderSizePixel = 0
			alphaCursor.ZIndex = Z.Popup + 4
			alphaCursor.Parent = alphaCursorLayer
			Core.Corner(alphaCursor, 3)
			Core.Stroke(alphaCursor, Color3.new(0, 0, 0), 1, 0.4)

			alphaBar.InputBegan:Connect(Core.SafeSignalFn(function(input)
				if
					input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch
				then
					if draggingSV or draggingHue or draggingAlpha then
						return
					end
					draggingAlpha = true
					colorInput = input
					Fn.updateAlpha(input.Position)
				end
			end))
		end

		local hexHolder, hexRef = Core.MiniField(popupFrame, "HEX", innerW, Z.Popup)
		hexHolder.Position = UDim2.fromOffset(0, 136 + extraAlphaH)
		hexBox = hexRef

		local rgbRow = Instance.new("Frame")
		rgbRow.BackgroundTransparency = 1
		rgbRow.Position = UDim2.fromOffset(0, 182 + extraAlphaH)
		rgbRow.Size = UDim2.fromOffset(innerW, 36)
		rgbRow.ZIndex = Z.Popup + 1
		rgbRow.Parent = popupFrame

		local rHolder, rRef = Core.MiniField(rgbRow, "R", 54, Z.Popup)
		rHolder.Position = UDim2.fromOffset(0, 0)
		rBox = rRef

		local gHolder, gRef = Core.MiniField(rgbRow, "G", 54, Z.Popup)
		gHolder.Position = UDim2.fromOffset(62, 0)
		gBox = gRef

		local bHolder, bRef = Core.MiniField(rgbRow, "B", 56, Z.Popup)
		bHolder.Position = UDim2.fromOffset(124, 0)
		bBox = bRef

		local btnRow = Instance.new("Frame")
		btnRow.BackgroundTransparency = 1
		btnRow.Position = UDim2.fromOffset(0, 232 + extraAlphaH)
		btnRow.Size = UDim2.fromOffset(innerW, 30)
		btnRow.ZIndex = Z.Popup + 1
		btnRow.Parent = popupFrame

		function SubFn.MakeButton(text, x, w, filled)
			local btn = Instance.new("TextButton")
			btn.Position = UDim2.fromOffset(x, 0)
			btn.Size = UDim2.fromOffset(w, 30)
			btn.FontFace = DexUI.Theme.Font
			btn.Text = text
			btn.TextSize = 13
			btn.AutoButtonColor = false
			btn.BorderSizePixel = 0
			btn.ZIndex = Z.Popup + 2
			if filled then
				btn.BackgroundColor3 = DexUI.Theme.Accent
				btn.BackgroundTransparency = 0
				btn.TextColor3 = DexUI.Theme.Background
			else
				btn.BackgroundColor3 = Color3.new(1, 1, 1)
				btn.BackgroundTransparency = 0.92
				btn.TextColor3 = DexUI.Theme.Text
				Core.Role(btn, "Text")
			end
			btn.Parent = btnRow
			Core.Corner(btn, 8)
			if not filled then
				Core.Stroke(btn, Color3.new(1, 1, 1), 1, 0.88)
			end
			return btn
		end

		local halfW = (innerW - 10) / 2
		local cancelBtn = SubFn.MakeButton("Cancel", 0, halfW, false)
		local doneBtn = SubFn.MakeButton("Done", halfW + 10, halfW, true)

		cancelBtn.Activated:Connect(Core.SafeSignalFn(function()
			hue, sat, val, alphaVal = originalHue, originalSat, originalVal, originalAlpha
			Fn.applyColor(true)
			Fn.closePopup()
		end))
		doneBtn.Activated:Connect(Core.SafeSignalFn(Fn.closePopup))

		svBox.InputBegan:Connect(Core.SafeSignalFn(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				if draggingSV or draggingHue or draggingAlpha then
					return
				end
				draggingSV = true
				colorInput = input
				Fn.updateSV(input.Position)
			end
		end))

		hueBar.InputBegan:Connect(Core.SafeSignalFn(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				if draggingSV or draggingHue or draggingAlpha then
					return
				end
				draggingHue = true
				colorInput = input
				Fn.updateHue(input.Position)
			end
		end))

		hexBox:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
			if syncingHex then
				return
			end
			local filtered = hexBox.Text:gsub("[^#%x]", ""):sub(1, 7)
			if filtered ~= hexBox.Text then
				syncingHex = true
				hexBox.Text = filtered
				syncingHex = false
			end
		end))

		hexBox.FocusLost:Connect(Core.SafeSignalFn(function()
			local clean = hexBox.Text:gsub("#", "")
			if #clean == 3 then
				clean = clean:sub(1, 1):rep(2) .. clean:sub(2, 2):rep(2) .. clean:sub(3, 3):rep(2)
			end
			if #clean == 6 then
				local ok, c = pcall(Color3.fromHex, clean)
				if ok and c then
					hue, sat, val = Color3.toHSV(c)
					Fn.applyColor(true)
					return
				end
			end
			Fn.syncFields()
		end))

		function SubFn.filterDigits(b)
			b:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
				local filtered = b.Text:gsub("%D", ""):sub(1, 3)
				if filtered ~= b.Text then
					b.Text = filtered
				end
			end))
		end
		SubFn.filterDigits(rBox)
		SubFn.filterDigits(gBox)
		SubFn.filterDigits(bBox)

		function SubFn.onRGBCommit()
			local r = math.clamp(tonumber(rBox.Text) or 0, 0, 255)
			local g = math.clamp(tonumber(gBox.Text) or 0, 0, 255)
			local b = math.clamp(tonumber(bBox.Text) or 0, 0, 255)
			hue, sat, val = Color3.toHSV(Color3.fromRGB(r, g, b))
			Fn.applyColor(true)
		end
		rBox.FocusLost:Connect(Core.SafeSignalFn(SubFn.onRGBCommit))
		gBox.FocusLost:Connect(Core.SafeSignalFn(SubFn.onRGBCommit))
		bBox.FocusLost:Connect(Core.SafeSignalFn(SubFn.onRGBCommit))

		Fn.syncFields()

		Core.Tween(popupFrame, {
			Size = UDim2.new(0, popupW, 0, popupH),
			BackgroundTransparency = 0.06,
		}, MOTION.Slow, MOTION.Style, MOTION.Direction)
		Core.Tween(popupStroke, { Transparency = 0.7 }, MOTION.Normal, MOTION.Style, MOTION.Direction)

		local lastCardPos, lastCardSize, lastWinPos, lastWinSize
		followConn = RunService.RenderStepped:Connect(Core.SafeSignalFn(function()
			if not popupFrame or not popupFrame.Parent or not card.Parent then
				Fn.closePopup()
				return
			end
			local cardPos, cardSize = card.AbsolutePosition, card.AbsoluteSize
			local winPos, winSize = mainWindow.AbsolutePosition, mainWindow.AbsoluteSize
			if not card.Visible or cardSize.Y <= 0 or cardPos.Y + cardSize.Y < winPos.Y + 40 or cardPos.Y > winPos.Y + winSize.Y - 10 then
				Fn.closePopup()
				return
			end
			if cardPos == lastCardPos and cardSize == lastCardSize and winPos == lastWinPos and winSize == lastWinSize then
				return
			end
			lastCardPos, lastCardSize, lastWinPos, lastWinSize = cardPos, cardSize, winPos, winSize
			local nx, ny =
				Core.ComputePopupPosition(mainWindow, card, popupW, popupH, self._window and self._window._content)
			popupFrame.Position = UDim2.fromOffset(nx, ny)
		end))
		jan:Add(followConn)
	end

	click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if popupOpen then
			Fn.closePopup()
		else
			Fn.openPopup()
		end
	end))

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
	end))

	api = {
		Instance = card,
		Value = Fn.currentColor(),
		Transparency = hasAlpha and alphaVal or nil,
		Set = function(_, c, silent)
			if typeof(c) == "Color3" then
				hue, sat, val = Color3.toHSV(c)
			end
			Fn.applyColor(not silent)
			if silent then
				lastFired = Fn.currentColor()
				lastFiredAlpha = alphaVal
			end
		end,
		SetValueRGB = function(_, c, transparency, silent)
			if typeof(c) == "Color3" then
				hue, sat, val = Color3.toHSV(c)
			end
			if transparency ~= nil and hasAlpha then
				alphaVal = math.clamp(tonumber(transparency) or 0, 0, 1)
			end
			Fn.applyColor(not silent)
			if silent then
				lastFired = Fn.currentColor()
				lastFiredAlpha = alphaVal
			end
		end,
		SetValue = function(_, c, silent)
			api:Set(c, silent)
		end,
		Get = function()
			return Fn.currentColor()
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			Fn.closePopup()
			signal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "ColorPicker")
end

function Tab:CreateColorpicker(idxOrOpts, maybeOpts)
	return self:AddColorPicker(idxOrOpts, maybeOpts)
end

function Tab:AddKeybind(idxOrOpts, maybeOpts)
	local Fn = {}
	local opts = DexUI._NormOpts(idxOrOpts, maybeOpts)
	local hasDesc = opts.Description and opts.Description ~= ""
	local height = hasDesc and 54 or 40
	local jan = self._janitor

	local card = Core.BaseCard(self._page, height)
	local textX = Core.AddLeadingIcon(card, opts.Icon, height)
	Core.AddTitleDesc(card, textX, 128, opts.Text or "Keybind", opts.Description, height)
	self._window:_RegisterSearchable(self, opts.Text or "Keybind", card)

	function Fn.parseKeySpec(spec)
		if spec == nil or spec == false then
			return nil
		end
		if typeof(spec) == "EnumItem" then
			return spec
		end
		local s = tostring(spec)
		if s == "" or s:lower() == "none" then
			return nil
		end
		if s == "MB1" or s == "MouseButton1" then
			return Enum.UserInputType.MouseButton1
		end
		if s == "MB2" or s == "MouseButton2" then
			return Enum.UserInputType.MouseButton2
		end
		if s == "MB3" or s == "MouseButton3" then
			return Enum.UserInputType.MouseButton3
		end
		return Enum.KeyCode[s]
	end

	function Fn.keyDisplayName(k)
		if k == nil then
			return "None"
		end
		if k == Enum.UserInputType.MouseButton1 then
			return "MB1"
		end
		if k == Enum.UserInputType.MouseButton2 then
			return "MB2"
		end
		if k == Enum.UserInputType.MouseButton3 then
			return "MB3"
		end
		return k.Name
	end

	local currentKey = Fn.parseKeySpec(opts.Default)
	local bindMode = opts.Mode
	local hasStateMode = bindMode ~= nil or opts.ChangedCallback ~= nil
	bindMode = bindMode or "Toggle"
	local activeState = false
	local holding = false

	local pill = Instance.new("Frame")
	pill.AnchorPoint = Vector2.new(1, 0.5)
	pill.Position = UDim2.new(1, -14, 0.5, 0)
	pill.Size = UDim2.fromOffset(104, 26)
	pill.BackgroundColor3 = Color3.new(1, 1, 1)
	pill.BackgroundTransparency = 0.9
	pill.BorderSizePixel = 0
	pill.ZIndex = Z.Content + 2
	pill.Parent = card
	Core.Corner(pill, 8)
	local pillStroke = Core.Stroke(pill, Color3.new(1, 1, 1), 1, 0.88)

	local keyIcon = Instance.new("ImageLabel")
	keyIcon.BackgroundTransparency = 1
	keyIcon.Image = Core.ResolveIcon("keyboard")
	keyIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(keyIcon, "TextDim")
	keyIcon.Size = UDim2.fromOffset(13, 13)
	keyIcon.AnchorPoint = Vector2.new(0, 0.5)
	keyIcon.Position = UDim2.new(0, 10, 0.5, 0)
	keyIcon.ZIndex = Z.Content + 3
	keyIcon.Parent = pill

	local keyLabel = Instance.new("TextLabel")
	keyLabel.BackgroundTransparency = 1
	keyLabel.FontFace = DexUI.Theme.FontRegular
	keyLabel.Text = Fn.keyDisplayName(currentKey)
	keyLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(keyLabel, "Text")
	keyLabel.TextSize = 13
	keyLabel.TextTruncate = Enum.TextTruncate.AtEnd
	keyLabel.TextXAlignment = Enum.TextXAlignment.Left
	keyLabel.Position = UDim2.fromOffset(29, 0)
	keyLabel.Size = UDim2.new(1, -37, 1, 0)
	keyLabel.ZIndex = Z.Content + 3
	keyLabel.Parent = pill

	local click = Instance.new("TextButton")
	click.Text = ""
	click.AutoButtonColor = false
	click.BackgroundTransparency = 1
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = Z.Content + 4
	click.Parent = pill

	local api
	local listening = false
	local listenAt = 0
	local listenConn = nil
	local signal = Core.MakeSignal()
	local clickSignal = Core.MakeSignal()

	function Fn.fireKeyChanged(key)
		if api then
			api.Value = hasStateMode and Fn.keyDisplayName(key) or key
		end
		if opts.ChangedCallback then
			Core.SafeSpawn(opts.ChangedCallback, key)
		end
		signal.Fire(key)
	end

	function Fn.stopListening()
		listening = false
		KeybindCapturing = false
		if listenConn then
			listenConn:Disconnect()
			listenConn = nil
		end
		Core.Tween(pillStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.88 }, 0.18)
		Core.Tween(pill, { BackgroundTransparency = 0.9 }, 0.18)
		keyLabel.Text = Fn.keyDisplayName(currentKey)
	end

	function Fn.startListening()
		if listening then
			return
		end
		listening = true
		listenAt = os.clock()
		KeybindCapturing = true
		keyLabel.Text = "..."
		Core.Tween(pillStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)
		Core.Tween(pill, { BackgroundTransparency = 0.82 }, 0.18)

		listenConn = UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input)
			if os.clock() - listenAt < 0.08 then
				return
			end
			if input.UserInputType == Enum.UserInputType.Keyboard then
				if input.KeyCode == Enum.KeyCode.Escape then
					Fn.stopListening()
					return
				end
				if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
					currentKey = nil
					Fn.stopListening()
					Fn.fireKeyChanged(nil)
					return
				end
				currentKey = input.KeyCode
				Fn.stopListening()
				if not hasStateMode and opts.Callback then
					Core.SafeSpawn(opts.Callback, currentKey, "bind")
				end
				Fn.fireKeyChanged(currentKey)
			elseif
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.MouseButton2
				or input.UserInputType == Enum.UserInputType.MouseButton3
			then
				currentKey = input.UserInputType
				Fn.stopListening()
				Fn.fireKeyChanged(currentKey)
			end
		end))
		jan:Add(listenConn)
	end

	click.MouseButton1Click:Connect(Core.SafeSignalFn(Fn.startListening))

	function Fn.inputMatches(input)
		if not currentKey then
			return false
		end
		if currentKey.EnumType == Enum.KeyCode then
			return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == currentKey
		end
		if currentKey.EnumType == Enum.UserInputType then
			return input.UserInputType == currentKey
		end
		return false
	end

	jan:Add(UserInputService.InputBegan:Connect(Core.SafeSignalFn(function(input, gameProcessed)
		if listening or KeybindCapturing or gameProcessed then
			return
		end
		if UserInputService:GetFocusedTextBox() then
			return
		end
		if Fn.inputMatches(input) then
			if not hasStateMode then
				if opts.Callback then
					Core.SafeSpawn(opts.Callback, currentKey, "press")
				end
				clickSignal.Fire()
				return
			end
			if bindMode == "Toggle" then
				activeState = not activeState
				clickSignal.Fire(activeState)
				if opts.Callback then
					Core.SafeSpawn(opts.Callback, activeState)
				end
			elseif bindMode == "Hold" then
				holding = true
				activeState = true
				if opts.Callback then
					Core.SafeSpawn(opts.Callback, true)
				end
			end
		end
	end)))

	jan:Add(UserInputService.InputEnded:Connect(Core.SafeSignalFn(function(input)
		if hasStateMode and bindMode == "Hold" and holding and Fn.inputMatches(input) then
			holding = false
			activeState = false
			if opts.Callback then
				Core.SafeSpawn(opts.Callback, false)
			end
		end
	end)))

	card.MouseEnter:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardHoverAlpha() or 0.16 }, 0.16)
	end))
	card.MouseLeave:Connect(Core.SafeSignalFn(function()
		local vfx = DexUI._Vfx
		Core.Tween(card, { BackgroundTransparency = vfx and vfx.CardRestAlpha() or 0.26 }, 0.18)
	end))

	api = {
		Instance = card,
		Value = hasStateMode and Fn.keyDisplayName(currentKey) or currentKey,
		Mode = bindMode,
		GetState = function()
			if bindMode == "Always" then
				return true
			elseif bindMode == "Hold" then
				return holding
			end
			return activeState
		end,
		SetValue = function(_, key, mode, silent)
			if mode ~= nil then
				bindMode = tostring(mode)
				api.Mode = bindMode
			end
			currentKey = Fn.parseKeySpec(key)
			keyLabel.Text = Fn.keyDisplayName(currentKey)
			api.Value = hasStateMode and Fn.keyDisplayName(currentKey) or currentKey
			if not silent then
				Fn.fireKeyChanged(currentKey)
			end
		end,
		Set = function(_, key, silent)
			currentKey = Fn.parseKeySpec(key)
			keyLabel.Text = Fn.keyDisplayName(currentKey)
			api.Value = hasStateMode and Fn.keyDisplayName(currentKey) or currentKey
			if not silent then
				Fn.fireKeyChanged(currentKey)
			end
		end,
		Get = function()
			return currentKey
		end,
		OnClick = function(_, fn)
			return clickSignal.Connect(fn)
		end,
		OnChanged = function(_, fn)
			return signal.Connect(fn)
		end,
		Destroy = function()
			Fn.stopListening()
			signal.Clear()
			clickSignal.Clear()
			card:Destroy()
		end,
	}
	return Core.RegisterFlag(opts, api, "Keybind")
end

function Tab:CreateKeybind(idxOrOpts, maybeOpts)
	return self:AddKeybind(idxOrOpts, maybeOpts)
end

local ConsoleColors = {
	[Enum.MessageType.MessageInfo] = DexUI.Status.info,
	[Enum.MessageType.MessageWarning] = DexUI.Status.warning,
	[Enum.MessageType.MessageError] = DexUI.Status.error,
	[Enum.MessageType.MessageOutput] = nil,
}

function Tab:AddConsole(opts)
	local Fn = {}
	opts = opts or {}
	local height = opts.Height or 200
	local maxLogs = opts.MaxLogs or 300
	local jan = self._janitor

	local container = Instance.new("Frame")
	container.Name = "Console"
	container.BackgroundColor3 = DexUI.Theme.Surface
	container.BackgroundTransparency = 0.35
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.Size = UDim2.new(1, 0, 0, height)
	container.ZIndex = Z.Content
	container.Parent = self._page
	Core.Corner(container, DexUI.Theme.CornerRadiusSm)
	Core.Stroke(container, Color3.new(1, 1, 1), 1, 0.92)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 34)
	header.ZIndex = Z.Content + 1
	header.Parent = container

	local headerPad = Instance.new("UIPadding")
	headerPad.PaddingLeft = UDim.new(0, 12)
	headerPad.PaddingRight = UDim.new(0, 8)
	headerPad.Parent = header

	local titleRow = Instance.new("Frame")
	titleRow.BackgroundTransparency = 1
	titleRow.Size = UDim2.new(1, -70, 1, 0)
	titleRow.ZIndex = Z.Content + 2
	titleRow.Parent = header

	local titleLayout = Instance.new("UIListLayout")
	titleLayout.FillDirection = Enum.FillDirection.Horizontal
	titleLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	titleLayout.Padding = UDim.new(0, 7)
	titleLayout.Parent = titleRow

	local titleIcon = Instance.new("ImageLabel")
	titleIcon.BackgroundTransparency = 1
	titleIcon.Image = Core.ResolveIcon("terminal")
	titleIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(titleIcon, "TextDim")
	titleIcon.Size = UDim2.fromOffset(14, 14)
	titleIcon.LayoutOrder = 1
	titleIcon.ZIndex = Z.Content + 3
	titleIcon.Parent = titleRow

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = opts.Title or "Debug Console"
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 13
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.AutomaticSize = Enum.AutomaticSize.X
	titleLabel.Size = UDim2.fromOffset(0, 14)
	titleLabel.LayoutOrder = 2
	titleLabel.ZIndex = Z.Content + 3
	titleLabel.Parent = titleRow

	local controls = Instance.new("Frame")
	controls.BackgroundTransparency = 1
	controls.AnchorPoint = Vector2.new(1, 0.5)
	controls.Position = UDim2.new(1, 0, 0.5, 0)
	controls.Size = UDim2.fromOffset(58, 24)
	controls.ZIndex = Z.Content + 2
	controls.Parent = header

	local controlsLayout = Instance.new("UIListLayout")
	controlsLayout.FillDirection = Enum.FillDirection.Horizontal
	controlsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	controlsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	controlsLayout.Padding = UDim.new(0, 4)
	controlsLayout.Parent = controls

	function Fn.iconButton(icon, order)
		local btn = Instance.new("TextButton")
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.BackgroundColor3 = Color3.new(1, 1, 1)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn.Size = UDim2.fromOffset(24, 24)
		btn.LayoutOrder = order
		btn.ZIndex = Z.Content + 3
		btn.Parent = controls
		Core.Corner(btn, 7)

		local ic = Instance.new("ImageLabel")
		ic.BackgroundTransparency = 1
		ic.Image = Core.ResolveIcon(icon)
		ic.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(ic, "TextDim")
		ic.Size = UDim2.fromOffset(13, 13)
		ic.AnchorPoint = Vector2.new(0.5, 0.5)
		ic.Position = UDim2.fromScale(0.5, 0.5)
		ic.ZIndex = Z.Content + 4
		ic.Parent = btn

		jan:Add(btn.MouseEnter:Connect(Core.SafeSignalFn(function()
			Core.Tween(btn, { BackgroundTransparency = 0.9 }, 0.12)
			Core.Tween(ic, { ImageColor3 = DexUI.Theme.Text }, 0.12)
		end)))
		jan:Add(btn.MouseLeave:Connect(Core.SafeSignalFn(function()
			Core.Tween(btn, { BackgroundTransparency = 1 }, 0.12)
			Core.Tween(ic, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
		end)))

		return btn, ic
	end

	local copyBtn, copyIcon = Fn.iconButton("copy", 1)
	local clearBtn = Fn.iconButton("trash-2", 2)

	local divider = Instance.new("Frame")
	divider.BackgroundColor3 = Color3.new(1, 1, 1)
	divider.BackgroundTransparency = 0.92
	divider.BorderSizePixel = 0
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.Position = UDim2.fromOffset(0, 34)
	divider.ZIndex = Z.Content + 1
	divider.Parent = container

	local logsScroll = Instance.new("ScrollingFrame")
	logsScroll.Name = "Logs"
	logsScroll.BackgroundTransparency = 1
	logsScroll.BorderSizePixel = 0
	logsScroll.Position = UDim2.fromOffset(0, 35)
	logsScroll.Size = UDim2.new(1, 0, 1, -35)
	logsScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	logsScroll.ScrollBarThickness = 0
	logsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	logsScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	logsScroll.ZIndex = Z.Content + 1
	logsScroll.Parent = container

	local logsPad = Instance.new("UIPadding")
	logsPad.PaddingTop = UDim.new(0, 8)
	logsPad.PaddingBottom = UDim.new(0, 8)
	logsPad.PaddingLeft = UDim.new(0, 10)
	logsPad.PaddingRight = UDim.new(0, 10)
	logsPad.Parent = logsScroll

	local logsLayout = Instance.new("UIListLayout")
	logsLayout.Padding = UDim.new(0, 4)
	logsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	logsLayout.Parent = logsScroll

	Core.AddScrollbar(logsScroll)
	Core.AddContentScrollThumb(logsScroll, logsLayout, container, jan)

	local emptyState = Instance.new("Frame")
	emptyState.Name = "EmptyState"
	emptyState.BackgroundTransparency = 1
	emptyState.Position = UDim2.fromOffset(0, 35)
	emptyState.Size = UDim2.new(1, 0, 1, -35)
	emptyState.ZIndex = Z.Content + 2
	emptyState.Parent = container

	local emptyLayout = Instance.new("UIListLayout")
	emptyLayout.FillDirection = Enum.FillDirection.Vertical
	emptyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	emptyLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	emptyLayout.Padding = UDim.new(0, 6)
	emptyLayout.Parent = emptyState

	local emptyIcon = Instance.new("ImageLabel")
	emptyIcon.BackgroundTransparency = 1
	emptyIcon.Image = Core.ResolveIcon("frown")
	emptyIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(emptyIcon, "TextDim")
	emptyIcon.Size = UDim2.fromOffset(22, 22)
	emptyIcon.LayoutOrder = 1
	emptyIcon.ZIndex = Z.Content + 3
	emptyIcon.Parent = emptyState

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.FontFace = DexUI.Theme.FontRegular
	emptyLabel.Text = "No logs at the moment"
	emptyLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(emptyLabel, "TextDim")
	emptyLabel.TextSize = 12
	emptyLabel.AutomaticSize = Enum.AutomaticSize.XY
	emptyLabel.Size = UDim2.fromOffset(0, 14)
	emptyLabel.LayoutOrder = 2
	emptyLabel.ZIndex = Z.Content + 3
	emptyLabel.Parent = emptyState

	local logs = {}
	local logCount = 0
	local counter = 0
	local autoScroll = true

	function Fn.trimLogs()
		while logCount > maxLogs do
			local oldest = table.remove(logs, 1)
			if oldest then
				oldest:Destroy()
				logCount = logCount - 1
			else
				break
			end
		end
	end

	function Fn.escapeRich(text)
		return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
	end

	function Fn.addLog(message, messageType)
		message = tostring(message or "")
		if message == "" then
			return
		end
		Fn.trimLogs()

		counter = counter + 1
		local color = ConsoleColors[messageType] or DexUI.Theme.Text

		local entry = Instance.new("TextLabel")
		entry.Name = "Entry"
		entry.BackgroundTransparency = 1
		entry.RichText = true
		entry.FontFace = DexUI.Theme.FontRegular
		entry.TextSize = 12
		entry.TextWrapped = true
		entry.TextXAlignment = Enum.TextXAlignment.Left
		entry.TextYAlignment = Enum.TextYAlignment.Top
		entry.LineHeight = 1.25
		entry.AutomaticSize = Enum.AutomaticSize.Y
		entry.Size = UDim2.new(1, 0, 0, 14)
		entry.LayoutOrder = counter
		entry.ZIndex = Z.Content + 2
		entry.Text = string.format(
			'<font color="#%s" transparency="0.45">[%s]</font> <font color="#%s">%s</font>',
			DexUI.Theme.TextDim:ToHex(),
			os.date("%H:%M:%S"),
			color:ToHex(),
			Fn.escapeRich(message)
		)
		entry.Parent = logsScroll

		table.insert(logs, entry)
		logCount = logCount + 1
		emptyState.Visible = false

		if autoScroll then
			Core.SafeDefer(function()
				logsScroll.CanvasPosition = Vector2.new(0, logsScroll.AbsoluteCanvasSize.Y)
			end)
		end
	end

	jan:Add(logsScroll:GetPropertyChangedSignal("CanvasPosition"):Connect(Core.SafeSignalFn(function()
		local atBottom = logsScroll.CanvasPosition.Y
			>= logsScroll.AbsoluteCanvasSize.Y - logsScroll.AbsoluteWindowSize.Y - 20
		autoScroll = atBottom
	end)))

	copyBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
		if #logs == 0 then
			return
		end

		local lines = table.create(#logs)
		for _, entry in logs do
			local clean = entry.Text
				:gsub("<font[^>]*>", "")
				:gsub("</font>", "")
				:gsub("&lt;", "<")
				:gsub("&gt;", ">")
				:gsub("&amp;", "&")
			lines[#lines + 1] = clean
		end
		if not Core.CopyClipboard(table.concat(lines, "\n")) then
			return
		end

		Core.Tween(copyIcon, { ImageColor3 = Color3.fromRGB(120, 220, 140) }, 0.12)
		Core.SafeDelay(0.4, function()
			if copyIcon.Parent then
				Core.Tween(copyIcon, { ImageColor3 = DexUI.Theme.TextDim }, 0.18)
			end
		end)
	end))

	function Fn.clearLogs()
		for _, entry in logs do
			entry:Destroy()
		end
		table.clear(logs)
		logCount = 0
		emptyState.Visible = true
	end

	clearBtn.MouseButton1Click:Connect(Core.SafeSignalFn(Fn.clearLogs))

	if opts.AutoCapture ~= false then
		local LogService = game:GetService("LogService")
		jan:Add(LogService.MessageOut:Connect(Core.SafeSignalFn(Fn.addLog)))
	end

	return {
		Instance = container,
		Log = function(_, message, messageType)
			Fn.addLog(message, messageType)
		end,
		Clear = function()
			Fn.clearLogs()
		end,
		Destroy = function()
			container:Destroy()
		end,
	}
end

function Tab:AddTable(opts)
	local Fn = {}
	opts = opts or {}
	local jan = self._janitor
	local title = opts.Title or "Table"
	local hasDesc = opts.Description and opts.Description ~= ""
	local columns = opts.Columns or {}
	local rowHeight = opts.RowHeight or 30
	local bodyHeight = opts.Height or 200
	local sortable = opts.Sortable ~= false
	local striped = opts.Striped ~= false

	local totalWeight = 0
	for _, col in columns do
		col.Weight = col.Weight or 1
		totalWeight = totalWeight + col.Weight
	end
	if totalWeight <= 0 then
		totalWeight = 1
	end

	function Fn.colAlign(col)
		if col.Align == "Right" then
			return Enum.TextXAlignment.Right
		end
		if col.Align == "Center" then
			return Enum.TextXAlignment.Center
		end
		return Enum.TextXAlignment.Left
	end

	function Fn.colX(index)
		local w = 0
		for i = 1, index - 1 do
			w = w + columns[i].Weight
		end
		return w / totalWeight
	end

	local PAD = 12
	local HEADER_H = hasDesc and 32 or 16
	local COLHEAD_H = 26
	local GAP1, GAP2 = 10, 6
	local colHeadY = PAD + HEADER_H + GAP1
	local scrollY = colHeadY + COLHEAD_H + GAP2
	local totalHeight = scrollY + bodyHeight + PAD

	local container = Instance.new("Frame")
	container.Name = "Table"
	container.BackgroundColor3 = DexUI.Theme.Surface
	container.BackgroundTransparency = 0.35
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.Size = UDim2.new(1, 0, 0, totalHeight)
	container.ZIndex = Z.Content
	container.Parent = self._page
	Core.Corner(container, DexUI.Theme.CornerRadiusSm)
	Core.Stroke(container, Color3.new(1, 1, 1), 1, 0.92)
	self._window:_RegisterSearchable(self, title, container)

	local titleLabel = Instance.new("TextLabel")
	titleLabel.BackgroundTransparency = 1
	titleLabel.FontFace = DexUI.Theme.Font
	titleLabel.Text = title
	titleLabel.TextColor3 = DexUI.Theme.Text
	Core.Role(titleLabel, "Text")
	titleLabel.TextSize = 14
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.Position = UDim2.fromOffset(PAD, PAD)
	titleLabel.Size = UDim2.new(1, -PAD * 2, 0, 16)
	titleLabel.ZIndex = Z.Content + 1
	titleLabel.Parent = container

	if hasDesc then
		local descLabel = Instance.new("TextLabel")
		descLabel.BackgroundTransparency = 1
		descLabel.FontFace = DexUI.Theme.FontRegular
		descLabel.Text = opts.Description
		descLabel.TextColor3 = DexUI.Theme.TextDim
		Core.Role(descLabel, "TextDim")
		descLabel.TextSize = 12
		descLabel.TextWrapped = true
		descLabel.TextXAlignment = Enum.TextXAlignment.Left
		descLabel.TextYAlignment = Enum.TextYAlignment.Top
		descLabel.Position = UDim2.fromOffset(PAD, PAD + 18)
		descLabel.Size = UDim2.new(1, -PAD * 2, 0, 14)
		descLabel.ZIndex = Z.Content + 1
		descLabel.Parent = container
	end

	local colHead = Instance.new("Frame")
	colHead.Name = "ColumnHeader"
	colHead.BackgroundTransparency = 1
	colHead.Position = UDim2.fromOffset(PAD, colHeadY)
	colHead.Size = UDim2.new(1, -PAD * 2, 0, COLHEAD_H)
	colHead.ZIndex = Z.Content + 1
	colHead.Parent = container

	local sortState = { Key = nil, Asc = true }
	local headerLabels = {}

	for ci, col in columns do
		local x0 = Fn.colX(ci)
		local wFrac = col.Weight / totalWeight

		local cellBtn = Instance.new("TextButton")
		cellBtn.Name = "Col" .. ci
		cellBtn.Text = ""
		cellBtn.AutoButtonColor = false
		cellBtn.BackgroundTransparency = 1
		cellBtn.Position = UDim2.new(x0, ci > 1 and 4 or 0, 0, 0)
		cellBtn.Size = UDim2.new(wFrac, ci > 1 and -4 or 0, 1, 0)
		cellBtn.ZIndex = Z.Content + 2
		cellBtn.Parent = colHead

		local lbl = Instance.new("TextLabel")
		lbl.BackgroundTransparency = 1
		lbl.FontFace = DexUI.Theme.Font
		lbl.Text = tostring(col.Title or col.Label or col.Key or "")
		lbl.TextColor3 = DexUI.Theme.TextDim
		Core.Role(lbl, "TextDim")
		lbl.TextSize = 12
		lbl.TextXAlignment = Fn.colAlign(col)
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.Size = UDim2.new(1, 0, 1, 0)
		lbl.ZIndex = Z.Content + 3
		lbl.Parent = cellBtn

		headerLabels[col.Key] = { Lbl = lbl, Text = tostring(col.Title or col.Label or col.Key or "") }

		if sortable then
			cellBtn.MouseEnter:Connect(Core.SafeSignalFn(function()
				if sortState.Key ~= col.Key then
					Core.Tween(lbl, { TextColor3 = DexUI.Theme.Text }, 0.12)
				end
			end))
			cellBtn.MouseLeave:Connect(Core.SafeSignalFn(function()
				if sortState.Key ~= col.Key then
					Core.Tween(lbl, { TextColor3 = DexUI.Theme.TextDim }, 0.12)
				end
			end))
		end
	end

	local divider = Instance.new("Frame")
	divider.BackgroundColor3 = Color3.new(1, 1, 1)
	divider.BackgroundTransparency = 0.92
	divider.BorderSizePixel = 0
	divider.Position = UDim2.fromOffset(0, colHeadY + COLHEAD_H)
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.ZIndex = Z.Content + 1
	divider.Parent = container

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Rows"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, scrollY)
	scroll.Size = UDim2.new(1, 0, 0, bodyHeight)
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.ZIndex = Z.Content + 1
	scroll.Parent = container

	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingLeft = UDim.new(0, PAD)
	scrollPad.PaddingRight = UDim.new(0, PAD)
	scrollPad.Parent = scroll

	local rowsLayout = Instance.new("UIListLayout")
	rowsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowsLayout.Parent = scroll

	Core.AddScrollbar(scroll)
	Core.AddContentScrollThumb(scroll, rowsLayout, container, jan)

	local emptyLabel = Instance.new("TextLabel")
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.FontFace = DexUI.Theme.FontRegular
	emptyLabel.Text = "No rows"
	emptyLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(emptyLabel, "TextDim")
	emptyLabel.TextSize = 12
	emptyLabel.Position = UDim2.fromOffset(PAD, scrollY + 10)
	emptyLabel.Size = UDim2.new(1, -PAD * 2, 0, 16)
	emptyLabel.Visible = false
	emptyLabel.ZIndex = Z.Content + 1
	emptyLabel.Parent = container

	local currentRows = {}
	local rowFrames = {}

	function Fn.clearRowFrames()
		for _, f in rowFrames do
			f:Destroy()
		end
		table.clear(rowFrames)
	end

	function Fn.renderRows()
		Fn.clearRowFrames()
		emptyLabel.Visible = #currentRows == 0
		for ri, row in currentRows do
			local rowFrame = Instance.new("Frame")
			rowFrame.Name = "Row" .. ri
			rowFrame.BackgroundColor3 = Color3.new(1, 1, 1)
			rowFrame.BackgroundTransparency = (striped and ri % 2 == 0) and 0.97 or 1
			rowFrame.BorderSizePixel = 0
			rowFrame.LayoutOrder = ri
			rowFrame.Size = UDim2.new(1, 0, 0, rowHeight)
			rowFrame.ZIndex = Z.Content + 2
			rowFrame.Parent = scroll

			for ci, col in columns do
				local x0 = Fn.colX(ci)
				local wFrac = col.Weight / totalWeight

				local cell = Instance.new("TextLabel")
				cell.Name = "Cell" .. ci
				cell.BackgroundTransparency = 1
				cell.FontFace = DexUI.Theme.FontRegular
				cell.Text = tostring(row[col.Key] == nil and "" or row[col.Key])
				cell.TextColor3 = DexUI.Theme.Text
				Core.Role(cell, "Text")
				cell.TextSize = 12
				cell.TextXAlignment = Fn.colAlign(col)
				cell.TextTruncate = Enum.TextTruncate.AtEnd
				cell.Position = UDim2.new(x0, ci > 1 and 4 or 0, 0, 0)
				cell.Size = UDim2.new(wFrac, ci > 1 and -4 or 0, 1, 0)
				cell.ZIndex = Z.Content + 3
				cell.Parent = rowFrame
			end

			table.insert(rowFrames, rowFrame)
		end
	end

	function Fn.compareValues(av, bv)
		local an, bn = tonumber(av), tonumber(bv)
		if an and bn then
			if an == bn then
				return 0
			end
			return an < bn and -1 or 1
		end
		local as, bs = tostring(av or ""), tostring(bv or "")
		if as == bs then
			return 0
		end
		return as < bs and -1 or 1
	end

	function Fn.applySort()
		if not sortState.Key then
			return
		end
		table.sort(currentRows, function(a, b)
			local c = Fn.compareValues(a[sortState.Key], b[sortState.Key])
			if sortState.Asc then
				return c < 0
			else
				return c > 0
			end
		end)
		Fn.renderRows()
	end

	if sortable then
		for ci, col in columns do
			local cellBtn = colHead:FindFirstChild("Col" .. ci)
			if cellBtn then
				cellBtn.MouseButton1Click:Connect(Core.SafeSignalFn(function()
					if sortState.Key == col.Key then
						sortState.Asc = not sortState.Asc
					else
						sortState.Key = col.Key
						sortState.Asc = true
					end
					for key, info in headerLabels do
						local arrow = ""
						if key == sortState.Key then
							arrow = sortState.Asc and "  \226\150\178" or "  \226\150\188"
						end
						info.Lbl.Text = info.Text .. arrow
						info.Lbl.TextColor3 = (key == sortState.Key) and DexUI.Theme.Text or DexUI.Theme.TextDim
					end
					Fn.applySort()
				end))
			end
		end
	end

	local api = {
		Instance = container,
		SetRows = function(_, rows)
			currentRows = rows or {}
			if sortState.Key then
				Fn.applySort()
			else
				Fn.renderRows()
			end
		end,
		GetRows = function()
			return currentRows
		end,
		Destroy = function()
			container:Destroy()
		end,
	}

	api:SetRows(opts.Rows or {})

	return api
end

function Core.Serialize(value)
	local t = typeof(value)
	if t == "Color3" then
		return { __t = "Color3", r = value.R, g = value.G, b = value.B }
	elseif t == "EnumItem" then
		return { __t = "Enum", v = tostring(value) }
	elseif t == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return 0
		end
		return value
	elseif t == "table" then
		local isArr = true
		local n = #value
		local count = 0
		for k in value do
			count = count + 1
			if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then
				isArr = false
			end
		end
		if isArr and count == n then
			local out = {}
			for i = 1, n do
				local sv = Core.Serialize(value[i])
				if sv ~= nil then
					out[i] = sv
				end
			end
			return out
		end
		local out = {}
		for k, v in value do
			local sv = Core.Serialize(v)
			if sv ~= nil then
				out[tostring(k)] = sv
			end
		end
		return out
	elseif t == "boolean" or t == "string" then
		return value
	end
	return nil
end

function Core.Deserialize(value)
	if type(value) ~= "table" then
		return value
	end
	if value.__t == "Color3" then
		return Color3.new(value.r, value.g, value.b)
	elseif value.__t == "Enum" then
		local parts = string.split(value.v, ".")
		local ok, result = pcall(function()
			return Enum[parts[2]][parts[3]]
		end)
		return ok and result or nil
	end
	local out = {}
	for k, v in value do
		out[k] = Core.Deserialize(v)
	end
	return out
end

function Tab:AddCardGrid(opts)
	local Fn = {}
	opts = opts or {}
	local height = opts.Height or 380
	local sorts = opts.Sorts or {}
	local pageSize = opts.PageSize or 20
	local showSearch = opts.Search ~= false
	local descriptionHeight = opts.DescriptionHeight or 28
	local showNativeScrollbar = opts.ShowScrollbar == true
	local cardPadding = opts.CardPadding or 10

	local outer = Instance.new("Frame")
	outer.Name = "CardGrid"
	outer.BackgroundColor3 = DexUI.Theme.Surface
	outer.BackgroundTransparency = DexUI._Vfx and DexUI._Vfx.CardRestAlpha() or 0.26
	outer.BorderSizePixel = 0
	outer.Size = UDim2.new(1, 0, 0, height)
	outer.ZIndex = Z.Content
	outer.Parent = self._page
	Core.Role(outer, "Surface")
	Core.Corner(outer, DexUI.Theme.CornerRadiusSm)
	Core.Stroke(outer, DexUI.Theme.Accent, 1.1, 0.6)
	self._window:_RegisterSearchable(self, opts.Title or "Cards", outer)

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.ZIndex = Z.Content + 1
	content.Parent = outer

	local OUTER_V_PAD = opts.OuterPadding or 18
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, OUTER_V_PAD)
	pad.PaddingBottom = UDim.new(0, OUTER_V_PAD)
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = content

	local TOP_H, TABS_H = 32, 28
	local headerH = 0
	if showSearch then
		headerH = headerH + TOP_H
	end
	if #sorts > 1 then
		if headerH > 0 then
			headerH = headerH + 8
		end
		headerH = headerH + TABS_H
	end
	if headerH > 0 then
		headerH = headerH + 10
	end

	local searchBox
	if showSearch then
		local searchPill = Instance.new("Frame")
		searchPill.BackgroundColor3 = Color3.new(1, 1, 1)
		searchPill.BackgroundTransparency = 0.92
		searchPill.BorderSizePixel = 0
		searchPill.Size = UDim2.new(1, 0, 0, TOP_H)
		searchPill.ZIndex = Z.Content + 1
		searchPill.Parent = content
		Core.Corner(searchPill, 9)
		local searchStroke = Core.Stroke(searchPill, Color3.new(1, 1, 1), 1, 0.88)

		local searchIcon = Instance.new("ImageLabel")
		searchIcon.BackgroundTransparency = 1
		searchIcon.Image = Core.ResolveIcon("search")
		searchIcon.ImageColor3 = DexUI.Theme.TextDim
		Core.Role(searchIcon, "TextDim")
		searchIcon.Size = UDim2.fromOffset(13, 13)
		searchIcon.AnchorPoint = Vector2.new(0, 0.5)
		searchIcon.Position = UDim2.new(0, 10, 0.5, 0)
		searchIcon.ZIndex = Z.Content + 2
		searchIcon.Parent = searchPill

		searchBox = Instance.new("TextBox")
		searchBox.ClearTextOnFocus = false
		searchBox.FontFace = DexUI.Theme.FontRegular
		searchBox.PlaceholderText = opts.SearchPlaceholder or "Search by name / tags..."
		searchBox.PlaceholderColor3 = DexUI.Tone("Faint")
		searchBox.Text = ""
		searchBox.TextColor3 = DexUI.Theme.Text
		Core.Role(searchBox, "Text")
		searchBox.TextSize = 13
		searchBox.TextXAlignment = Enum.TextXAlignment.Left
		searchBox.TextYAlignment = Enum.TextYAlignment.Center
		searchBox.BackgroundTransparency = 1
		searchBox.ClipsDescendants = true
		searchBox.Position = UDim2.fromOffset(30, 0)
		searchBox.Size = UDim2.new(1, -40, 1, 0)
		searchBox.ZIndex = Z.Content + 2
		searchBox.Parent = searchPill

		searchBox.Focused:Connect(Core.SafeSignalFn(function()
			Core.Tween(searchStroke, { Color = DexUI.Theme.Accent, Transparency = 0.3 }, 0.18)
		end))
		searchBox.FocusLost:Connect(Core.SafeSignalFn(function()
			Core.Tween(searchStroke, { Color = Color3.new(1, 1, 1), Transparency = 0.88 }, 0.18)
		end))
	end

	local currentSort = opts.DefaultSort or sorts[1]
	local sortButtons = {}
	if #sorts > 1 then
		local tabsRow = Instance.new("Frame")
		tabsRow.BackgroundTransparency = 1
		tabsRow.Position = UDim2.fromOffset(0, showSearch and (TOP_H + 8) or 0)
		tabsRow.Size = UDim2.new(1, 0, 0, TABS_H)
		tabsRow.ZIndex = Z.Content + 1
		tabsRow.Parent = content

		local tabsLayout = Instance.new("UIListLayout")
		tabsLayout.FillDirection = Enum.FillDirection.Horizontal
		tabsLayout.Padding = UDim.new(0, 6)
		tabsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		tabsLayout.Parent = tabsRow

		for i, sortName in sorts do
			local btn = Instance.new("TextButton")
			btn.AutoButtonColor = false
			btn.Text = ""
			btn.BackgroundColor3 = Color3.new(1, 1, 1)
			btn.BackgroundTransparency = (sortName == currentSort) and 0.85 or 1
			btn.BorderSizePixel = 0
			btn.AutomaticSize = Enum.AutomaticSize.X
			btn.Size = UDim2.fromOffset(0, TABS_H)
			btn.LayoutOrder = i
			btn.ZIndex = Z.Content + 1
			btn.Parent = tabsRow
			Core.Corner(btn, 7)

			local btnPad = Instance.new("UIPadding")
			btnPad.PaddingLeft = UDim.new(0, 10)
			btnPad.PaddingRight = UDim.new(0, 10)
			btnPad.Parent = btn

			local lbl = Instance.new("TextLabel")
			lbl.BackgroundTransparency = 1
			lbl.FontFace = DexUI.Theme.Font
			lbl.Text = tostring(sortName):gsub("^%l", string.upper)
			lbl.TextColor3 = (sortName == currentSort) and DexUI.Theme.Text or DexUI.Theme.TextDim
			lbl.TextSize = 11
			lbl.AutomaticSize = Enum.AutomaticSize.X
			lbl.Size = UDim2.fromOffset(0, TABS_H)
			lbl.ZIndex = Z.Content + 2
			lbl.Parent = btn

			sortButtons[sortName] = { Button = btn, Label = lbl }
		end
	end

	local gridScroll = Instance.new("ScrollingFrame")
	gridScroll.BackgroundTransparency = 1
	gridScroll.BorderSizePixel = 0
	gridScroll.Position = UDim2.fromOffset(0, headerH)
	gridScroll.Size = UDim2.new(1, 0, 1, -headerH)
	gridScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	gridScroll.ScrollingEnabled = true
	gridScroll.Active = true
	gridScroll.ElasticBehavior = Enum.ElasticBehavior.Never
	gridScroll.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	gridScroll.ScrollBarThickness = showNativeScrollbar and (opts.ScrollBarThickness or 4) or 0
	gridScroll.ScrollBarImageColor3 = DexUI.Theme.TextDim
	gridScroll.ScrollBarImageTransparency = 1
	gridScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	gridScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	gridScroll.ZIndex = Z.Content + 1
	gridScroll.Parent = content

	local GRID_RIGHT_PAD = gridScroll.ScrollBarThickness > 0 and (gridScroll.ScrollBarThickness + 6) or 16
	local GRID_TOP_PAD = 8
	local GRID_BOTTOM_PAD = 8
	local gridPad = Instance.new("UIPadding")
	gridPad.PaddingTop = UDim.new(0, GRID_TOP_PAD)
	gridPad.PaddingRight = UDim.new(0, GRID_RIGHT_PAD)
	gridPad.Parent = gridScroll

	local MIN_CELL_W = opts.CardMinWidth or opts.CardWidth or 190
	local FIXED_COLUMNS = opts.Columns
	local MAX_COLUMNS = opts.MaxColumns
	local CELL_H = opts.CardHeight or 88
	local CELL_GAP = 8

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellPadding = UDim2.fromOffset(CELL_GAP, CELL_GAP)
	gridLayout.CellSize = UDim2.fromOffset(MIN_CELL_W, CELL_H)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridScroll

	function Fn.updateGridCanvas()
		gridScroll.CanvasSize = UDim2.new(
			0,
			0,
			0,
			math.max(0, (gridLayout.AbsoluteContentSize.Y / Core.GetUIScale()) + GRID_TOP_PAD + GRID_BOTTOM_PAD)
		)
	end
	gridLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(Core.SafeSignalFn(Fn.updateGridCanvas))
	Core.SafeDefer(Fn.updateGridCanvas)

	local SAFETY_MARGIN = 4
	local currentColumns = 1
	function Fn.relayoutGridColumns()
		Core.RestoreIdentity()
		local availableW = (gridScroll.AbsoluteSize.X / Core.GetUIScale()) - GRID_RIGHT_PAD - SAFETY_MARGIN
		if availableW <= 0 then
			return
		end
		local columns = FIXED_COLUMNS and math.max(1, FIXED_COLUMNS)
			or math.max(1, math.floor((availableW + CELL_GAP) / (MIN_CELL_W + CELL_GAP)))
		if not FIXED_COLUMNS and MAX_COLUMNS then
			columns = math.min(columns, math.max(1, MAX_COLUMNS))
		end
		local cellW = math.floor((availableW - (columns - 1) * CELL_GAP) / columns)
		currentColumns = columns
		gridLayout.CellSize = UDim2.fromOffset(math.max(1, cellW), CELL_H)
	end
	gridScroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(Core.SafeSignalFn(Fn.relayoutGridColumns))
	Core.SafeDefer(Fn.relayoutGridColumns)

	if not showNativeScrollbar then
		Core.AddScrollbar(gridScroll)
		Core.AddContentScrollThumb(gridScroll, gridLayout, outer, self._janitor)
	end

	local MAX_OUTER_H = opts.Height or 300
	local showingCards = false

	function Fn.applyOuterHeight(target)
		Core.Tween(outer, { Size = UDim2.new(1, 0, 0, target) }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	local EMPTY_STATE_H = 220
	function Fn.resizeOuterEmpty()
		showingCards = false
		if opts.FixedHeight then
			Fn.applyOuterHeight(MAX_OUTER_H)
			return
		end
		Fn.applyOuterHeight(math.min(headerH + OUTER_V_PAD + EMPTY_STATE_H + OUTER_V_PAD, MAX_OUTER_H))
	end

	function Fn.resizeOuterToGridContent()
		if not showingCards then
			return
		end
		if opts.FixedHeight then
			Fn.applyOuterHeight(MAX_OUTER_H)
			return
		end
		local contentH = gridLayout.AbsoluteContentSize.Y
		if contentH <= 0 then
			return
		end
		local target = math.min(headerH + OUTER_V_PAD + contentH + OUTER_V_PAD, MAX_OUTER_H)
		Fn.applyOuterHeight(target)
	end
	gridLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(Core.SafeSignalFn(Fn.resizeOuterToGridContent))

	local statusHolder = Instance.new("Frame")
	statusHolder.BackgroundTransparency = 1
	statusHolder.Position = UDim2.fromOffset(0, headerH)
	statusHolder.Size = UDim2.new(1, 0, 1, -headerH)
	statusHolder.Visible = false
	statusHolder.ZIndex = Z.Content + 2
	statusHolder.Parent = content

	local statusLayout = Instance.new("UIListLayout")
	statusLayout.FillDirection = Enum.FillDirection.Vertical
	statusLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	statusLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	statusLayout.Padding = UDim.new(0, 6)
	statusLayout.Parent = statusHolder

	local statusIcon = Instance.new("ImageLabel")
	statusIcon.BackgroundTransparency = 1
	statusIcon.ImageColor3 = DexUI.Theme.TextDim
	Core.Role(statusIcon, "TextDim")
	statusIcon.Size = UDim2.fromOffset(24, 24)
	statusIcon.LayoutOrder = 1
	statusIcon.Visible = false
	statusIcon.ZIndex = Z.Content + 3
	statusIcon.Parent = statusHolder

	local statusLabel = Instance.new("TextLabel")
	statusLabel.BackgroundTransparency = 1
	statusLabel.FontFace = DexUI.Theme.FontRegular
	statusLabel.TextColor3 = DexUI.Theme.TextDim
	Core.Role(statusLabel, "TextDim")
	statusLabel.TextSize = 12
	statusLabel.TextWrapped = true
	statusLabel.TextXAlignment = Enum.TextXAlignment.Center
	statusLabel.AutomaticSize = Enum.AutomaticSize.Y
	statusLabel.Size = UDim2.new(1, -20, 0, 16)
	statusLabel.LayoutOrder = 2
	statusLabel.ZIndex = Z.Content + 3
	statusLabel.Parent = statusHolder

	local STATUS_ICONS = { loading = "loader-circle", empty = "frown", error = "triangle-alert" }

	function Fn.openCardMenu(anchor, actions)
		local SubFn = {}
		if type(actions) ~= "table" or #actions == 0 then
			return
		end

		local popup, backdrop
		function SubFn.closeMenu()
			Core.RegisterPopupClose(SubFn.closeMenu)
			if backdrop then
				backdrop:Destroy()
				backdrop = nil
			end
			if popup then
				popup:Destroy()
				popup = nil
			end
		end

		Core.RegisterPopupOpen(SubFn.closeMenu)
		backdrop = Core.MakePopupBackdrop(SubFn.closeMenu)

		local rowH, gap, pad = 32, 2, 8
		local popupW = 190
		local popupH = pad * 2 + #actions * rowH + math.max(0, #actions - 1) * gap
		local scale = Core.GetUIScale()
		local view = Core.ViewportSize()
		local anchorPos, anchorSize = anchor.AbsolutePosition, anchor.AbsoluteSize
		local px = (anchorPos.X + anchorSize.X) / scale - popupW
		local py = (anchorPos.Y + anchorSize.Y) / scale + 5
		px = Core.SafeClamp(px, 8, view.X / scale - popupW - 8)
		py = Core.SafeClamp(py, 8, view.Y / scale - popupH - 8)

		popup = Instance.new("CanvasGroup")
		popup.Name = "CardActionsPopup"
		popup.Active = true
		popup.BackgroundColor3 = DexUI.Theme.Background
		popup.BackgroundTransparency = 0.04
		popup.BorderSizePixel = 0
		popup.Position = UDim2.fromOffset(math.round(px), math.round(py))
		popup.Size = UDim2.fromOffset(popupW, popupH)
		popup.ZIndex = Z.Popup
		popup.Parent = DexUI._Root
		Core.Corner(popup, 10)
		Core.Stroke(popup, Color3.new(1, 1, 1), 1, 0.9)
		Core.GlassLayer(popup, 10, 0.985)

		local actionsHolder = Instance.new("Frame")
		actionsHolder.Name = "Actions"
		actionsHolder.BackgroundTransparency = 1
		actionsHolder.Size = UDim2.fromScale(1, 1)
		actionsHolder.ZIndex = Z.Popup + 1
		actionsHolder.Parent = popup

		local popupPad = Instance.new("UIPadding")
		popupPad.PaddingTop = UDim.new(0, pad)
		popupPad.PaddingBottom = UDim.new(0, pad)
		popupPad.PaddingLeft = UDim.new(0, pad)
		popupPad.PaddingRight = UDim.new(0, pad)
		popupPad.Parent = actionsHolder

		local popupLayout = Instance.new("UIListLayout")
		popupLayout.Padding = UDim.new(0, gap)
		popupLayout.SortOrder = Enum.SortOrder.LayoutOrder
		popupLayout.Parent = actionsHolder

		for i, action in actions do
			local button = Instance.new("TextButton")
			button.Name = "Action" .. i
			button.Text = ""
			button.AutoButtonColor = false
			button.BackgroundColor3 = Color3.new(1, 1, 1)
			button.BackgroundTransparency = 1
			button.BorderSizePixel = 0
			button.Size = UDim2.new(1, 0, 0, rowH)
			button.LayoutOrder = i
			button.ZIndex = Z.Popup + 1
			button.Parent = actionsHolder
			Core.Corner(button, 7)

			local icon = Instance.new("ImageLabel")
			icon.BackgroundTransparency = 1
			icon.Image = Core.ResolveIcon(action.Icon or "circle")
			icon.ImageColor3 = action.Danger and DexUI.Theme.Danger or DexUI.Theme.TextDim
			icon.Size = UDim2.fromOffset(14, 14)
			icon.AnchorPoint = Vector2.new(0, 0.5)
			icon.Position = UDim2.new(0, 9, 0.5, 0)
			icon.ZIndex = Z.Popup + 2
			icon.Parent = button

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.FontFace = DexUI.Theme.FontRegular
			label.Text = tostring(action.Text or "Action")
			label.TextColor3 = action.Danger and DexUI.Theme.Danger or DexUI.Theme.Text
			label.TextSize = 12
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.Position = UDim2.fromOffset(31, 0)
			label.Size = UDim2.new(1, -39, 1, 0)
			label.ZIndex = Z.Popup + 2
			label.Parent = button

			button.MouseEnter:Connect(Core.SafeSignalFn(function()
				Core.Tween(button, { BackgroundTransparency = 0.9 }, 0.12)
			end))
			button.MouseLeave:Connect(Core.SafeSignalFn(function()
				Core.Tween(button, { BackgroundTransparency = 1 }, 0.12)
			end))
			button.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				SubFn.closeMenu()
				if action.Callback then
					Core.SafeSpawn(action.Callback)
				end
			end))
		end
	end

	function Fn.buildCard(item, animDelay)
		local cell = Instance.new("Frame")
		cell.Name = "GridCard"
		cell.BackgroundColor3 = Color3.new(1, 1, 1)
		cell.BackgroundTransparency = 1
		cell.BorderSizePixel = 0
		cell.ClipsDescendants = true
		cell.ZIndex = Z.Content + 2
		cell.Parent = gridScroll
		Core.Corner(cell, DexUI.Theme.CornerRadiusSm)
		local cellStroke = Core.Stroke(cell, Color3.new(1, 1, 1), 1, 1)

		local cellScale = Instance.new("UIScale")
		cellScale.Scale = 0.9
		cellScale.Parent = cell

		Core.SafeDelay(animDelay or 0, function()
			if not cell.Parent then
				return
			end
			Core.Tween(cell, { BackgroundTransparency = 0.94 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			Core.Tween(cellStroke, { Transparency = 0.9 }, 0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			Core.Tween(cellScale, { Scale = 1 }, 0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end)

		local cellPad = Instance.new("UIPadding")
		cellPad.PaddingTop = UDim.new(0, cardPadding)
		cellPad.PaddingBottom = UDim.new(0, cardPadding)
		cellPad.PaddingLeft = UDim.new(0, cardPadding)
		cellPad.PaddingRight = UDim.new(0, cardPadding)
		cellPad.Parent = cell

		local textX = 0
		if item.Icon then
			local ICON_BOX = 24
			local iconHolder = Instance.new("Frame")
			iconHolder.BackgroundColor3 = Color3.new(1, 1, 1)
			iconHolder.BackgroundTransparency = 0.9
			iconHolder.BorderSizePixel = 0
			iconHolder.Size = UDim2.fromOffset(ICON_BOX, ICON_BOX)
			iconHolder.ZIndex = Z.Content + 3
			iconHolder.Parent = cell
			Core.Corner(iconHolder, 7)

			local iconImg = Instance.new("ImageLabel")
			iconImg.BackgroundTransparency = 1
			iconImg.ImageColor3 = DexUI.Theme.Accent
			iconImg.ScaleType = Enum.ScaleType.Fit
			iconImg.Size = UDim2.fromOffset(type(item.Icon) == "table" and 18 or 13, type(item.Icon) == "table" and 18 or 13)
			iconImg.AnchorPoint = Vector2.new(0.5, 0.5)
			iconImg.Position = UDim2.fromScale(0.5, 0.5)
			iconImg.ZIndex = Z.Content + 4
			iconImg.Parent = iconHolder
			if DexUI._ApplyIcon then
				DexUI:_ApplyIcon(iconImg, item.Icon)
			else
				iconImg.Image = Core.ResolveIcon(item.Icon)
			end

			textX = ICON_BOX + 8
		end

		local hasPrimaryAction = item.Callback ~= nil
		local hasSecondaryAction = item.SecondaryCallback ~= nil
		local hasMenuAction = item.Menu and #item.Menu > 0
		local trailingReserve = (hasPrimaryAction and 26 or 0)
			+ (hasSecondaryAction and 30 or 0)
			+ (hasMenuAction and 30 or 0)
		if hasPrimaryAction then
			local actionBadge = Instance.new("Frame")
			actionBadge.Name = "LoadBadge"
			actionBadge.BackgroundColor3 = DexUI.Theme.Accent
			actionBadge.BackgroundTransparency = 0.8
			actionBadge.BorderSizePixel = 0
			actionBadge.AnchorPoint = Vector2.new(1, 0)
			actionBadge.Position = UDim2.new(1, 0, 0, 0)
			actionBadge.Size = UDim2.fromOffset(22, 22)
			actionBadge.ZIndex = Z.Content + 6
			actionBadge.Parent = cell
			Core.Corner(actionBadge, 7)

			local actionIcon = Instance.new("ImageLabel")
			actionIcon.BackgroundTransparency = 1
			actionIcon.Image = Core.ResolveIcon(item.ActionIcon or "download")
			actionIcon.ImageColor3 = DexUI.Theme.Accent
			actionIcon.Size = UDim2.fromOffset(12, 12)
			actionIcon.AnchorPoint = Vector2.new(0.5, 0.5)
			actionIcon.Position = UDim2.fromScale(0.5, 0.5)
			actionIcon.ZIndex = Z.Content + 7
			actionIcon.Parent = actionBadge

			local actionClick = Instance.new("TextButton")
			actionClick.Text = ""
			actionClick.AutoButtonColor = false
			actionClick.BackgroundTransparency = 1
			actionClick.Size = UDim2.fromScale(1, 1)
			actionClick.ZIndex = Z.Content + 8
			actionClick.Parent = actionBadge
			actionClick.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				item.Callback()
			end))
		end

		if hasSecondaryAction then
			local secondaryBadge = Instance.new("Frame")
			secondaryBadge.Name = "SecondaryActionBadge"
			secondaryBadge.BackgroundColor3 = item.SecondaryDanger and Color3.fromRGB(225, 76, 88)
				or DexUI.Theme.Accent
			secondaryBadge.BackgroundTransparency = item.SecondaryDanger and 0.82 or 0.8
			secondaryBadge.BorderSizePixel = 0
			secondaryBadge.AnchorPoint = Vector2.new(1, 0)
			secondaryBadge.Position = UDim2.new(1, hasPrimaryAction and -30 or 0, 0, 0)
			secondaryBadge.Size = UDim2.fromOffset(22, 22)
			secondaryBadge.ZIndex = Z.Content + 6
			secondaryBadge.Parent = cell
			Core.Corner(secondaryBadge, 7)

			local secondaryIcon = Instance.new("ImageLabel")
			secondaryIcon.BackgroundTransparency = 1
			secondaryIcon.Image = Core.ResolveIcon(item.SecondaryIcon or "trash-2")
			secondaryIcon.ImageColor3 = item.SecondaryDanger and Color3.fromRGB(255, 125, 135) or DexUI.Theme.Accent
			secondaryIcon.Size = UDim2.fromOffset(12, 12)
			secondaryIcon.AnchorPoint = Vector2.new(0.5, 0.5)
			secondaryIcon.Position = UDim2.fromScale(0.5, 0.5)
			secondaryIcon.ZIndex = Z.Content + 7
			secondaryIcon.Parent = secondaryBadge

			local secondaryClick = Instance.new("TextButton")
			secondaryClick.Text = ""
			secondaryClick.AutoButtonColor = false
			secondaryClick.BackgroundTransparency = 1
			secondaryClick.Size = UDim2.fromScale(1, 1)
			secondaryClick.ZIndex = Z.Content + 8
			secondaryClick.Parent = secondaryBadge
			secondaryClick.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				item.SecondaryCallback()
			end))
		end

		if hasMenuAction then
			local menuBadge = Instance.new("Frame")
			menuBadge.Name = "MenuBadge"
			menuBadge.BackgroundColor3 = DexUI.Theme.Accent
			menuBadge.BackgroundTransparency = 0.8
			menuBadge.BorderSizePixel = 0
			menuBadge.AnchorPoint = Vector2.new(1, 0)
			menuBadge.Position =
				UDim2.new(1, -((hasPrimaryAction and 30 or 0) + (hasSecondaryAction and 30 or 0)), 0, 0)
			menuBadge.Size = UDim2.fromOffset(22, 22)
			menuBadge.ZIndex = Z.Content + 6
			menuBadge.Parent = cell
			Core.Corner(menuBadge, 7)

			local menuIcon = Instance.new("ImageLabel")
			menuIcon.BackgroundTransparency = 1
			menuIcon.Image = Core.ResolveIcon("Lucide:settings")
			menuIcon.ImageColor3 = DexUI.Theme.Accent
			menuIcon.Size = UDim2.fromOffset(12, 12)
			menuIcon.AnchorPoint = Vector2.new(0.5, 0.5)
			menuIcon.Position = UDim2.fromScale(0.5, 0.5)
			menuIcon.ZIndex = Z.Content + 7
			menuIcon.Parent = menuBadge

			local menuClick = Instance.new("TextButton")
			menuClick.Text = ""
			menuClick.AutoButtonColor = false
			menuClick.BackgroundTransparency = 1
			menuClick.Size = UDim2.fromScale(1, 1)
			menuClick.ZIndex = Z.Content + 8
			menuClick.Parent = menuBadge
			menuClick.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				Fn.openCardMenu(menuBadge, item.Menu)
			end))
		end

		local cursorY = 0

		local titleLbl = Instance.new("TextLabel")
		titleLbl.BackgroundTransparency = 1
		titleLbl.FontFace = DexUI.Theme.Font
		titleLbl.Text = item.Title or "Untitled"
		titleLbl.TextColor3 = DexUI.Theme.Text
		Core.Role(titleLbl, "Text")
		titleLbl.TextSize = 13
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextYAlignment = Enum.TextYAlignment.Center
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.Position = UDim2.fromOffset(textX, item.Icon and 4 or cursorY)
		titleLbl.Size = UDim2.new(1, -(textX + trailingReserve), 0, item.Icon and 24 or 16)
		titleLbl.ZIndex = Z.Content + 3
		titleLbl.Parent = cell
		cursorY = math.max(item.Icon and (24 + 6) or 0, cursorY + 16 + 3)

		if item.Description and item.Description ~= "" then
			local descLbl = Instance.new("TextLabel")
			descLbl.BackgroundTransparency = 1
			descLbl.FontFace = DexUI.Theme.FontRegular
			descLbl.Text = item.Description
			descLbl.TextColor3 = DexUI.Theme.TextDim
			Core.Role(descLbl, "TextDim")
			descLbl.TextSize = 11
			descLbl.TextWrapped = true
			descLbl.TextTruncate = Enum.TextTruncate.None
			descLbl.TextXAlignment = Enum.TextXAlignment.Left
			descLbl.TextYAlignment = Enum.TextYAlignment.Top
			descLbl.Position = UDim2.fromOffset(0, cursorY)
			descLbl.Size = UDim2.new(1, -trailingReserve, 0, descriptionHeight)
			descLbl.ZIndex = Z.Content + 3
			descLbl.Parent = cell
			cursorY = cursorY + descriptionHeight + 3
		end

		if item.Byline and item.Byline ~= "" then
			local bylineLbl = Instance.new("TextLabel")
			bylineLbl.BackgroundTransparency = 1
			bylineLbl.FontFace = DexUI.Theme.FontRegular
			bylineLbl.Text = item.Byline
			bylineLbl.TextColor3 = DexUI.Theme.TextDim
			Core.Role(bylineLbl, "TextDim")
			bylineLbl.TextTransparency = 0.25
			bylineLbl.TextSize = 10
			bylineLbl.TextXAlignment = Enum.TextXAlignment.Left
			bylineLbl.TextTruncate = Enum.TextTruncate.AtEnd
			bylineLbl.Position = UDim2.fromOffset(0, cursorY)
			bylineLbl.Size = UDim2.new(1, -trailingReserve, 0, 12)
			bylineLbl.ZIndex = Z.Content + 3
			bylineLbl.Parent = cell
		end

		if item.Stats and #item.Stats > 0 then
			local statsRow = Instance.new("Frame")
			statsRow.BackgroundTransparency = 1
			statsRow.AnchorPoint = Vector2.new(0, 1)
			statsRow.Position = UDim2.new(0, 0, 1, 0)
			statsRow.Size = UDim2.new(1, 0, 0, 16)
			statsRow.ZIndex = Z.Content + 3
			statsRow.Parent = cell

			local statsLayout = Instance.new("UIListLayout")
			statsLayout.FillDirection = Enum.FillDirection.Horizontal
			statsLayout.Padding = UDim.new(0, 10)
			statsLayout.SortOrder = Enum.SortOrder.LayoutOrder
			statsLayout.Parent = statsRow

			for i, stat in item.Stats do
				local statFrame = Instance.new(stat.Callback and "TextButton" or "Frame")
				statFrame.BackgroundTransparency = 1
				statFrame.AutomaticSize = Enum.AutomaticSize.X
				statFrame.Size = UDim2.fromOffset(0, 14)
				statFrame.LayoutOrder = i
				statFrame.ZIndex = Z.Content + 3
				statFrame.Parent = statsRow
				if stat.Callback then
					statFrame.Text = ""
					statFrame.AutoButtonColor = false
				end

				local statLayout = Instance.new("UIListLayout")
				statLayout.FillDirection = Enum.FillDirection.Horizontal
				statLayout.VerticalAlignment = Enum.VerticalAlignment.Center
				statLayout.Padding = UDim.new(0, 3)
				statLayout.Parent = statFrame

				local statIcon = Instance.new("ImageLabel")
				statIcon.BackgroundTransparency = 1
				statIcon.Image = Core.ResolveIcon(stat.Icon or "circle")
				statIcon.ImageColor3 = DexUI.Theme.TextDim
				Core.Role(statIcon, "TextDim")
				statIcon.Size = UDim2.fromOffset(11, 11)
				statIcon.LayoutOrder = 1
				statIcon.ZIndex = Z.Content + 4
				statIcon.Parent = statFrame

				local statLbl = Instance.new("TextLabel")
				statLbl.BackgroundTransparency = 1
				statLbl.FontFace = DexUI.Theme.FontRegular
				statLbl.Text = tostring(stat.Text or "")
				statLbl.TextColor3 = DexUI.Theme.TextDim
				Core.Role(statLbl, "TextDim")
				statLbl.TextSize = 10
				statLbl.AutomaticSize = Enum.AutomaticSize.X
				statLbl.Size = UDim2.fromOffset(0, 12)
				statLbl.LayoutOrder = 2
				statLbl.ZIndex = Z.Content + 4
				statLbl.Parent = statFrame

				if stat.Callback then
					statFrame.MouseEnter:Connect(Core.SafeSignalFn(function()
						Core.Tween(statIcon, { ImageColor3 = DexUI.Theme.Accent }, 0.12)
						Core.Tween(statLbl, { TextColor3 = DexUI.Theme.Accent }, 0.12)
					end))
					statFrame.MouseLeave:Connect(Core.SafeSignalFn(function()
						Core.Tween(statIcon, { ImageColor3 = DexUI.Theme.TextDim }, 0.12)
						Core.Tween(statLbl, { TextColor3 = DexUI.Theme.TextDim }, 0.12)
					end))
					statFrame.MouseButton1Click:Connect(Core.SafeSignalFn(function()
						Core.SafeSpawn(stat.Callback)
					end))
				end
			end
		end

		if item.Callback then
			local hasInteractiveStat = false
			if item.Stats then
				for _, stat in item.Stats do
					if stat.Callback then
						hasInteractiveStat = true
					end
				end
			end

			local click = Instance.new("TextButton")
			click.Text = ""
			click.AutoButtonColor = false
			click.BackgroundTransparency = 1
			click.Size = hasInteractiveStat and UDim2.new(1, 0, 1, -20) or UDim2.fromScale(1, 1)
			click.ZIndex = Z.Content + 5
			click.Parent = cell

			click.MouseEnter:Connect(Core.SafeSignalFn(function()
				Core.Tween(cell, { BackgroundTransparency = 0.88 }, 0.12)
				Core.Tween(cellStroke, { Transparency = 0.8 }, 0.12)
			end))
			click.MouseLeave:Connect(Core.SafeSignalFn(function()
				Core.Tween(cell, { BackgroundTransparency = 0.94 }, 0.12)
				Core.Tween(cellStroke, { Transparency = 0.9 }, 0.12)
			end))
			click.MouseButton1Click:Connect(Core.SafeSignalFn(function()
				Core.SafeSpawn(item.Callback)
			end))
		end

		return cell
	end

	local currentQuery = ""
	local loadToken = 0

	function Fn.clearGrid()
		for _, child in gridScroll:GetChildren() do
			if child.Name == "GridCard" then
				child:Destroy()
			end
		end
	end

	function Fn.setStatus(msg, kind)
		local visible = msg ~= nil and msg ~= ""
		statusLabel.Text = msg or ""
		statusHolder.Visible = visible
		local iconName = visible and STATUS_ICONS[kind]
		statusIcon.Visible = iconName ~= nil
		if iconName then
			statusIcon.Image = Core.ResolveIcon(iconName)
		end
	end

	function Fn.computeCellHeight(items)
		local hasIcon, hasDesc, hasByline, hasStats = false, false, false, false
		for _, item in items do
			if item.Icon then
				hasIcon = true
			end
			if item.Description and item.Description ~= "" then
				hasDesc = true
			end
			if item.Byline and item.Byline ~= "" then
				hasByline = true
			end
			if item.Stats and #item.Stats > 0 then
				hasStats = true
			end
		end
		local h = 20
		h = h + (hasIcon and 24 or 16) + 3
		if hasDesc then
			h = h + descriptionHeight + 3
		end
		if hasByline then
			h = h + 12
		end
		if hasStats then
			h = h + 16 + 4
		end
		return h
	end

	function Fn.refresh()
		if not opts.Fetch then
			return
		end
		loadToken = loadToken + 1
		local myToken = loadToken
		Fn.clearGrid()
		Fn.setStatus(opts.LoadingText or "Loading...", "loading")
		Fn.resizeOuterEmpty()
		Core.SafeSpawn(function()
			local ok, items, fetchErr = pcall(opts.Fetch, {
				Query = currentQuery,
				Sort = currentSort,
				PageSize = pageSize,
			})
			if myToken ~= loadToken then
				return
			end
			if not ok then
				Fn.setStatus(opts.ErrorText or tostring(items), "error")
				Fn.resizeOuterEmpty()
				return
			end
			if fetchErr then
				Fn.setStatus(opts.ErrorText or tostring(fetchErr), "error")
				Fn.resizeOuterEmpty()
				return
			end
			items = items or {}
			if #items == 0 then
				Fn.setStatus(opts.EmptyText or "Nothing here yet.", "empty")
				Fn.resizeOuterEmpty()
				return
			end
			Fn.setStatus(nil)
			if opts.AutoCardHeight ~= false then
				CELL_H = math.max(Fn.computeCellHeight(items), opts.MinCardHeight or 0)
				gridLayout.CellSize = UDim2.new(gridLayout.CellSize.X.Scale, gridLayout.CellSize.X.Offset, 0, CELL_H)
			end
			showingCards = true
			for i, item in items do
				Fn.buildCard(item, math.min(i - 1, 8) * 0.035)
			end

			Core.SafeSpawn(function()
				RunService.Heartbeat:Wait()
				RunService.Heartbeat:Wait()
				if myToken == loadToken then
					Fn.resizeOuterToGridContent()
				end
			end)
		end)
	end

	if searchBox then
		local debounceToken = 0
		searchBox:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
			currentQuery = searchBox.Text
			debounceToken = debounceToken + 1
			local myDebounce = debounceToken
			Core.SafeDelay(0.35, function()
				if myDebounce == debounceToken then
					Fn.refresh()
				end
			end)
		end))
	end

	for sortName, entry in sortButtons do
		entry.Button.MouseButton1Click:Connect(Core.SafeSignalFn(function()
			if currentSort == sortName then
				return
			end
			currentSort = sortName
			for otherName, otherEntry in sortButtons do
				local active = otherName == currentSort
				Core.Tween(otherEntry.Button, { BackgroundTransparency = active and 0.85 or 1 }, 0.12)
				Core.Tween(otherEntry.Label, { TextColor3 = active and DexUI.Theme.Text or DexUI.Theme.TextDim }, 0.12)
			end
			Fn.refresh()
		end))
	end

	if opts.AutoLoad ~= false and opts.Fetch then
		Core.SafeDefer(Fn.refresh)
	end

	return {
		Instance = outer,
		Refresh = Fn.refresh,
		SetQuery = function(_, q)
			currentQuery = q or ""
			if searchBox then
				searchBox.Text = currentQuery
			end
			Fn.refresh()
		end,
		SetSort = function(_, s)
			currentSort = s
			Fn.refresh()
		end,
		Destroy = function()
			outer:Destroy()
		end,
	}
end

function DexUI:GetConfig()
	local data = {}
	local ignored = DexUI._ConfigPaths and DexUI._ConfigPaths.Ignore or {}
	for flag, api in DexUI.Flags do
		if not ignored[flag] and api and api.Get then
			local ok, value = pcall(api.Get, api)
			if ok then
				local sv = Core.Serialize(value)
				if sv ~= nil then
					data[flag] = sv
				end
			end
		end
	end
	return data
end

function DexUI:SetConfig(data, silent)
	if type(data) ~= "table" then
		return false
	end
	for flag, raw in data do
		local api = DexUI.Flags[flag]
		if api and api.Set then
			pcall(api.Set, api, Core.Deserialize(raw), silent ~= false)
		end
	end
	return true
end

function DexUI:ListUIElements()
	local out = {}
	for flag, api in DexUI.Flags do
		local ok, value = pcall(api.Get)
		table.insert(out, {
			Flag = flag,
			Kind = api.Kind,
			Label = api.Label,
			Value = ok and value or nil,
		})
	end
	table.sort(out, function(a, b)
		return a.Flag < b.Flag
	end)
	return out
end

function DexUI:SetUIElementValue(flag, value, silent)
	local api = DexUI.Flags[flag]
	if not api or not api.Set then
		return false, "Unknown UI element: " .. tostring(flag)
	end
	local ok, err = pcall(api.Set, api, value, silent ~= false)
	if not ok then
		return false, tostring(err)
	end
	return true
end

DexUI._ConfigPaths = DexUI._ConfigPaths or { Root = "DexUI", Ignore = {}, Autoload = "autoload.txt" }
local CONFIGS_FOLDER = "DexUI/Configs"

function Core.EnsureConfigsFolder()
	if not (fn_isfolder and fn_makefolder) then
		return false
	end
	local ok = pcall(function()
		local acc = ""
		for seg in CONFIGS_FOLDER:gmatch("[^/]+") do
			acc = acc == "" and seg or (acc .. "/" .. seg)
			if not fn_isfolder(acc) then
				fn_makefolder(acc)
			end
		end
	end)
	return ok
end

function DexUI:SetFolder(folder)
	local clean = tostring(folder or "DexUI"):gsub("\\", "/"):gsub("/+$", "")
	if clean == "" then
		clean = "DexUI"
	end
	DexUI._ConfigPaths.Root = clean
	CONFIGS_FOLDER = clean .. "/Configs"
	return clean
end

function DexUI:GetFolder()
	return DexUI._ConfigPaths.Root
end

function DexUI:SetSaveFolder(folder)
	local clean = tostring(folder or ""):gsub("\\", "/"):gsub("/+$", "")
	if clean == "" then
		CONFIGS_FOLDER = DexUI._ConfigPaths.Root .. "/Configs"
	else
		CONFIGS_FOLDER = clean .. "/Configs"
	end
	return CONFIGS_FOLDER
end

function DexUI:SetIgnoreIndexes(list)
	table.clear(DexUI._ConfigPaths.Ignore)
	if type(list) == "table" then
		for k, v in list do
			if type(k) == "number" and type(v) == "string" then
				DexUI._ConfigPaths.Ignore[v] = true
			elseif v == true and type(k) == "string" then
				DexUI._ConfigPaths.Ignore[k] = true
			end
		end
	end
end

function DexUI:IgnoreThemeSettings()
	for _, flagName in {
		"InterfaceTheme",
		"InterfaceAccent",
		"InterfaceBackgroundTheme",
		"InterfaceBgImage",
		"InterfacePatternOpacity",
		"InterfaceWindowOpacity",
		"InterfaceAcrylic",
		"InterfaceLiquidGlass",
		"InterfaceVfxPreset",
		"InterfaceUiVfx",
		"InterfaceWorldVfx",
		"InterfaceWorldStrength",
		"InterfaceFont",
		"InterfaceLanguage",
		"InterfaceWindowSize",
		"InterfaceScale",
		"InterfaceAutoScale",
		"InterfaceTextBoost",
		"InterfaceNotifyPos",
		"InterfaceMinimizeKey",
		"InterfaceFloatingButton",
		"InterfaceFloatingSize",
		"InterfaceFloatingVfx",
	} do
		DexUI._ConfigPaths.Ignore[flagName] = true
	end
end

function DexUI:SetAutoloadConfig(name)
	if not fn_writefile then
		return false
	end
	Core.EnsureConfigsFolder()
	local path = CONFIGS_FOLDER .. "/" .. DexUI._ConfigPaths.Autoload
	return pcall(fn_writefile, path, tostring(name or ""))
end

function DexUI:LoadAutoloadConfig()
	if not (fn_isfile and fn_readfile) then
		return false
	end
	local path = CONFIGS_FOLDER .. "/" .. DexUI._ConfigPaths.Autoload
	local okExists, exists = pcall(fn_isfile, path)
	if not okExists or not exists then
		return false
	end
	local okRead, name = pcall(fn_readfile, path)
	if okRead and type(name) == "string" then
		local clean = name:gsub("^%s+", ""):gsub("%s+$", "")
		if clean ~= "" then
			return DexUI:LoadConfig(clean, true)
		end
	end
	return false
end

function Core.SafeConfigName(name)
	name = tostring(name or "config"):gsub("[^%w_%- ]", "_"):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then
		name = "config"
	end
	return name
end

function Core.ConfigPath(name)
	return CONFIGS_FOLDER .. "/" .. Core.SafeConfigName(name) .. ".json"
end

function Core.LegacyConfigPath(name)
	return "DexUI/" .. Core.SafeConfigName(name) .. ".json"
end

function Core.BuildConfigEnvelope(name, data, meta)
	meta = meta or {}
	return {
		Schema = 1,
		Name = name,
		Description = meta.Description or "",
		Tags = meta.Tags or {},
		CreatedAt = meta.CreatedAt or os.time(),
		Data = data,
	}
end

function Core.ReadConfigFile(path)
	if not (fn_isfile and fn_readfile) then
		return nil, "readfile unavailable"
	end
	local existsOk, exists = pcall(fn_isfile, path)
	if not existsOk or not exists then
		return nil, "config does not exist"
	end
	local ok, raw = pcall(fn_readfile, path)
	if not ok then
		return nil, raw
	end
	local decodeOk, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not decodeOk then
		return nil, "failed to decode config"
	end
	if type(decoded) ~= "table" then
		return nil, "malformed config"
	end

	if decoded.Data == nil then
		return Core.BuildConfigEnvelope(nil, decoded, {}), nil
	end
	return decoded, nil
end

function DexUI:SaveConfig(name, opts)
	if not fn_writefile then
		return false, "writefile unavailable"
	end
	opts = opts or {}
	Core.EnsureConfigsFolder()
	name = name or "config"
	local envelope = Core.BuildConfigEnvelope(name, DexUI:GetConfig(), opts)
	local ok, err = pcall(function()
		fn_writefile(Core.ConfigPath(name), HttpService:JSONEncode(envelope))
	end)
	return ok, err
end

function DexUI:LoadConfig(name, silent)
	name = name or "config"
	local envelope, err = Core.ReadConfigFile(Core.ConfigPath(name))
	if not envelope then
		envelope, err = Core.ReadConfigFile(Core.LegacyConfigPath(name))
	end
	if not envelope then
		return false, err
	end
	return DexUI:SetConfig(envelope.Data, silent)
end

function DexUI:GetConfigMeta(name)
	local envelope, err = Core.ReadConfigFile(Core.ConfigPath(name))
	if not envelope then
		return nil, err
	end
	return {
		Name = envelope.Name or name,
		Description = envelope.Description or "",
		Tags = envelope.Tags or {},
		CreatedAt = envelope.CreatedAt,
	}
end

function DexUI:GetSavedConfig(name)
	local envelope, err = Core.ReadConfigFile(Core.ConfigPath(name))
	if not envelope then
		return nil, err
	end
	return envelope, nil
end

function DexUI:ListConfigs()
	if not fn_listfiles then
		return {}, "listfiles unavailable"
	end
	Core.EnsureConfigsFolder()
	local ok, files = pcall(fn_listfiles, CONFIGS_FOLDER)
	if not ok or type(files) ~= "table" then
		return {}, "failed to list configs"
	end

	local out = {}
	for _, path in files do
		if tostring(path):match("%.json$") then
			local envelope = Core.ReadConfigFile(path)
			if envelope then
				local fileName = tostring(path):match("([^/\\]+)%.json$") or envelope.Name
				table.insert(out, {
					Name = envelope.Name or fileName,
					FileName = fileName,
					Description = envelope.Description or "",
					Tags = envelope.Tags or {},
					CreatedAt = envelope.CreatedAt or 0,
				})
			end
		end
	end

	table.sort(out, function(a, b)
		return (a.CreatedAt or 0) > (b.CreatedAt or 0)
	end)
	return out, nil
end

function DexUI:DeleteConfig(name)
	if not (fn_isfile and fn_delfile) then
		return false, "delfile unavailable"
	end
	local path = Core.ConfigPath(name)
	local ok, exists = pcall(fn_isfile, path)
	if not ok or not exists then
		return false, "config does not exist"
	end
	local delOk, err = pcall(fn_delfile, path)
	return delOk, err
end

function DexUI:RenameConfig(oldName, newName)
	local envelope, err = Core.ReadConfigFile(Core.ConfigPath(oldName))
	if not envelope then
		return false, err
	end
	envelope.Name = newName
	local ok, writeErr = pcall(function()
		Core.EnsureConfigsFolder()
		fn_writefile(Core.ConfigPath(newName), HttpService:JSONEncode(envelope))
	end)
	if not ok then
		return false, writeErr
	end
	if Core.ConfigPath(oldName) ~= Core.ConfigPath(newName) then
		pcall(fn_delfile, Core.ConfigPath(oldName))
	end
	return true
end

function DexUI:CreateSnapshot()
	return { Data = DexUI:GetConfig(), CreatedAt = os.time() }
end

function DexUI:RestoreSnapshot(snapshot, silent)
	if type(snapshot) ~= "table" or type(snapshot.Data) ~= "table" then
		return false, "invalid snapshot"
	end
	return DexUI:SetConfig(snapshot.Data, silent)
end

function Core.EnsureFolderPath(folderPath)
	if not (fn_isfolder and fn_makefolder) then
		return false
	end
	local clean = tostring(folderPath or ""):gsub("\\", "/"):gsub("/+$", "")
	if clean == "" then
		return true
	end
	return pcall(function()
		local acc = ""
		for seg in clean:gmatch("[^/]+") do
			acc = acc == "" and seg or (acc .. "/" .. seg)
			if not fn_isfolder(acc) then
				fn_makefolder(acc)
			end
		end
	end)
end

function DexUI:ReadSettings(folder, fileName, targetTable)
	local bound = DexUI._BoundSettings
	local useFolder = folder or (bound and bound.Folder) or "VxezeHub"
	local useFile = fileName or (bound and bound.File) or ((Players.LocalPlayer and Players.LocalPlayer.Name or "Player") .. "-Settings.json")
	local path = useFolder ~= "" and (useFolder .. "/" .. useFile) or useFile
	local out = type(targetTable) == "table" and targetTable or (bound and bound.Data) or {}
	if not (fn_isfile and fn_readfile) then
		return out, false
	end
	local existsOk, exists = pcall(fn_isfile, path)
	if not existsOk or not exists then
		return out, false
	end
	local readOk, raw = pcall(fn_readfile, path)
	if not readOk or type(raw) ~= "string" or raw == "" then
		return out, false
	end
	local decOk, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if decOk and type(decoded) == "table" then
		for k, v in decoded do
			out[k] = Core.Deserialize(v)
		end
		return out, true
	end
	return out, false
end

function DexUI:SaveSettings(settingName, settingKey, settingValue)
	local bound = DexUI._BoundSettings
	if not bound or type(bound.Data) ~= "table" then
		return false
	end
	if settingName ~= nil then
		if settingValue ~= nil then
			if type(bound.Data[settingName]) ~= "table" then
				bound.Data[settingName] = {}
			end
			bound.Data[settingName][settingKey] = Core.Serialize(settingValue)
		elseif settingKey ~= nil then
			bound.Data[settingName] = Core.Serialize(settingKey)
		end
	end
	if not fn_writefile then
		return false
	end
	if bound.Folder and bound.Folder ~= "" then
		Core.EnsureFolderPath(bound.Folder)
	end
	local ok, encoded = pcall(function()
		if next(bound.Data) == nil then
			return "{}"
		end
		return HttpService:JSONEncode(bound.Data)
	end)
	if not ok or type(encoded) ~= "string" then
		return false
	end
	return pcall(fn_writefile, bound.Path, encoded)
end

function DexUI:BindSettings(opts)
	opts = opts or {}
	local folder = tostring(opts.Folder or "VxezeHub"):gsub("\\", "/"):gsub("/+$", "")
	local fileName = tostring(opts.File or ((Players.LocalPlayer and Players.LocalPlayer.Name or "Player") .. "-Settings.json"))
	local data = type(opts.Data) == "table" and opts.Data or {}
	local ignore = {}
	if type(opts.Ignore) == "table" then
		for k, v in opts.Ignore do
			if type(k) == "number" and type(v) == "string" then
				ignore[v] = true
			elseif v == true and type(k) == "string" then
				ignore[k] = true
			end
		end
	end
	local path = folder ~= "" and (folder .. "/" .. fileName) or fileName
	DexUI._BoundSettings = {
		Folder = folder,
		File = fileName,
		Path = path,
		Data = data,
		Ignore = ignore,
	}
	local _, found = DexUI:ReadSettings(folder, fileName, data)
	if type(opts.OnLoad) == "function" then
		pcall(opts.OnLoad, data, found)
	end
	if not found and opts.CreateIfMissing ~= false then
		DexUI:SaveSettings()
	end
	return data
end

function Core.DestroyAllWindowJanitors()
	for _, win in DexUI._Windows do
		win._destroyed = true
		if win._janitor then
			win._janitor:Destroy()
		end
	end
	table.clear(DexUI._Windows)
end

DexUI._Root.Destroying:Connect(Core.SafeSignalFn(function()
	AcrylicShuttingDown = true
	Core.DestroyAllWindowJanitors()
	Core.DestroyAllAcrylicControllers()
	LibJanitor:Destroy()
end))

function DexUI:Unload()
	if DexUI._Unloaded then
		return
	end
	DexUI._Unloaded = true
	DexUI.Unloaded = true
	pcall(function()
		DexUI.OnUnload.Fire()
	end)
	pcall(Core.CloseAnyOpenPopup)
	AcrylicShuttingDown = true
	if DexUI._Vfx and DexUI._Vfx.Destroy then
		pcall(DexUI._Vfx.Destroy)
	end
	if type(DexUI._DynamicIslands) == "table" then
		for Handle in DexUI._DynamicIslands do
			if type(Handle) == "table" and type(Handle.Destroy) == "function" then
				pcall(Handle.Destroy, Handle)
			end
		end
		table.clear(DexUI._DynamicIslands)
	end
	pcall(Core.DestroyAllWindowJanitors)
	pcall(Core.DestroyAllAcrylicControllers)
	pcall(function()
		LibJanitor:Destroy()
	end)
	if DexUI._Root then
		pcall(function()
			DexUI._Root:Destroy()
		end)
		DexUI._Root = nil
	end
	if DexUI._OverlayRoot then
		pcall(function()
			DexUI._OverlayRoot:Destroy()
		end)
		DexUI._OverlayRoot = nil
	end
	DexUI._Windows = {}
	DexUI.Flags = {}
	DexUI.Options = DexUI.Flags
	local globalTable = Core.GetGlobalTable()
	if globalTable.__DexUI_Unload then
		globalTable.__DexUI_Unload = nil
	end
end


DexUI.Config.LanguageMode = DexUI.Config.LanguageMode or "Auto"

do
	local LOCALES_CDN = "https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/assets/locales/"
	local I18n = {
		Mode = "Auto",
		Active = "en",
		Detected = "en",
		Tracked = setmetatable({}, { __mode = "k" }),
		LastApplied = setmetatable({}, { __mode = "k" }),
		Listeners = {},
		Loading = {},
		Failed = {},
		Languages = { "Auto", "English", "Tiếng Việt" },
		LangLabelSet = { ["Auto"] = true, ["English"] = true, ["Tiếng Việt"] = true },
		CodeToLabel = { en = "English", vi = "Tiếng Việt" },
		Lookup = {
			en = { Code = "en", Label = "English" },
			english = { Code = "en", Label = "English" },
			vi = { Code = "vi", Label = "Tiếng Việt" },
			vietnamese = { Code = "vi", Label = "Tiếng Việt" },
			["tiếng việt"] = { Code = "vi", Label = "Tiếng Việt" },
		},
		Specs = {
			{ Code = "pl", Label = "Polish (Polski)", Aliases = { "pl", "pl-pl", "polski", "polish" } },
			{ Code = "pt", Label = "Portuguese - Brazil (Português)", Aliases = { "pt-br", "pt", "portuguese - brazil", "português (brasil)", "portuguese" } },
			{ Code = "pt", Label = "Portuguese - Portugal (Português)", Aliases = { "pt-pt", "portuguese - portugal", "português (portugal)" } },
			{ Code = "hi", Label = "Hindi (हिन्दी)", Aliases = { "hi", "hi-in", "hindi", "हिन्दी" } },
			{ Code = "nl", Label = "Dutch (Nederlands)", Aliases = { "nl", "nl-nl", "dutch", "nederlands" } },
			{ Code = "ko", Label = "Korean (한국어)", Aliases = { "ko", "ko-kr", "korean", "한국어" } },
			{ Code = "id", Label = "Indonesian (Bahasa Indonesia)", Aliases = { "id", "in", "id-id", "indonesian", "bahasa indonesia" } },
			{ Code = "ru", Label = "Russian (Русский)", Aliases = { "ru", "ru-ru", "russian", "русский" } },
			{ Code = "ja", Label = "Japanese (日本語)", Aliases = { "ja", "ja-jp", "japanese", "日本語" } },
			{ Code = "tl", Label = "Filipino (Tagalog)", Aliases = { "tl", "fil", "tl-ph", "fil-ph", "filipino", "tagalog" } },
			{ Code = "fr", Label = "French - Canada (Français)", Aliases = { "fr-ca", "french - canada", "français (canada)" } },
			{ Code = "fr", Label = "French - France (Français)", Aliases = { "fr", "fr-fr", "french - france", "french", "français" } },
			{ Code = "th", Label = "Thai (ไทย)", Aliases = { "th", "th-th", "thai", "ไทย" } },
			{ Code = "tr", Label = "Turkish (Türkçe)", Aliases = { "tr", "tr-tr", "turkish", "türkçe" } },
			{ Code = "zh-cn", Label = "Chinese Simplified (简体中文)", Aliases = { "zh", "zh-cn", "zh-hans", "zh-sg", "chinese simplified", "简体中文" } },
			{ Code = "zh-tw", Label = "Chinese Traditional (繁體中文)", Aliases = { "zh-tw", "zh-hant", "zh-hk", "zh-mo", "chinese traditional", "繁體中文" } },
			{ Code = "es", Label = "Spanish - Mexico (Español)", Aliases = { "es-mx", "es-419", "spanish - mexico", "español (méxico)" } },
			{ Code = "es", Label = "Spanish - Spain (Español)", Aliases = { "es", "es-es", "spanish - spain", "spanish", "español" } },
			{ Code = "it", Label = "Italian (Italiano)", Aliases = { "it", "it-it", "italiano", "italian" } },
			{ Code = "de", Label = "German (Deutsch)", Aliases = { "de", "de-de", "deutsch", "german" } },
			{ Code = "ar", Label = "Arabic (العربية)", Aliases = { "ar", "ar-001", "ar-sa", "arabic", "العربية" } },
		},
		Dict = {
			vi = {
				["Search tabs, controls, and settings..."] = "Tìm nhanh tab, tính năng và cài đặt...",
				["No matching controls found"] = "Không tìm thấy mục nào phù hợp",
				["Jump"] = "Đi tới",
				["Enter"] = "Enter",
				["Esc"] = "Esc",
				["Search"] = "Tìm kiếm",
				["There's nothing here yet"] = "Chưa có nội dung nào",
				["No matching options"] = "Không có lựa chọn phù hợp",
				["Confirm"] = "Xác nhận",
				["Cancel"] = "Hủy",
				["Remove"] = "Xóa",
				["Close"] = "Đóng",
				["Close Window"] = "Đóng cửa sổ",
				["Close & Unload"] = "Đóng & Gỡ script",
				["Credits"] = "Thông tin",
				["Founder"] = "Nhà sáng lập",
				["Founder of Vxeze Hub"] = "Nhà sáng lập Vxeze Hub",
				["None"] = "Không có",
				["Copy"] = "Sao chép",
				["Action"] = "Thao tác",
				["Notification"] = "Thông báo",
				["Dialog"] = "Hộp thoại",
				["Input"] = "Nhập liệu",
				["Toggle"] = "Công tắc",
				["Slider"] = "Thanh trượt",
				["Dropdown"] = "Danh sách",
				["Button"] = "Nút bấm",
				["Paragraph"] = "Đoạn văn",
				["Section"] = "Mục",
				["Interface"] = "Giao Diện",
				["Appearance"] = "Hiển thị",
				["Button Hub"] = "Nút nổi",
				["Effects"] = "Hiệu ứng",
				["Layout"] = "Bố cục",
				["Configs"] = "Cấu Hình",
				["Bug Report"] = "Báo Lỗi",
				["System"] = "Hệ Thống",
				["Setting"] = "Cài Đặt",
				["Settings"] = "Cài đặt",
				["Home"] = "Trang Chủ",
				["Overview"] = "Tổng Quan",
				["Network"] = "Mạng & Server",
				["Live Finder"] = "Dò Sự Kiện",
				["Actor"] = "Nhân Vật",
				["Grind"] = "Cày Cuốc",
				["Controls"] = "Điều Khiển",
				["Macros"] = "Macro Farm",
				["Routine"] = "Lộ Trình",
				["Apex"] = "Săn Boss & Sự Kiện",
				["Angling"] = "Câu Cá",
				["Progress"] = "Tiến Trình",
				["Harvest"] = "Thành Thạo & Nguyên Liệu",
				["Milestones"] = "Cột Mốc Sea",
				["Gauntlet"] = "Raid & Thử Thách",
				["Sanctum"] = "Dojo & Thức Tỉnh Tộc",
				["Origin"] = "Nhiệm Vụ Ẩn",
				["Relics"] = "Phụ Kiện & Cuộn",
				["Voyage"] = "Thám Hiểm Biển",
				["Merchant"] = "Cửa Hàng",
				["Styles"] = "Võ Thuật",
				["Arsenal"] = "Vũ Khí & Chế Tạo",
				["Passives"] = "Haki & Nội Tại",
				["Services"] = "Dịch Vụ & Đổi Chỉ Số",
				["Overlay"] = "Hiển Thị",
				["Tracers"] = "ESP & Định Vị",
				["Duel"] = "Hỗ Trợ PvP",
				["Graphics"] = "Đồ Họa & Hiệu Năng",
				["Alerts"] = "Thông Báo",
				["Webhook"] = "Webhook Discord",
				["Key & Access"] = "Key & Quyền Truy Cập",
				["Key Status"] = "Trạng Thái Key",
				["Custom Key"] = "Key Tùy Chỉnh",
				["Optional. Enter another key to save instead of your current key."] = "Tùy chọn. Nhập key khác để lưu thay vì key hiện tại.",
				["Enter key (optional)"] = "Nhập key (tùy chọn)",
				["Save Key"] = "Lưu Key",
				["Remember your key for automatic login next time."] = "Ghi nhớ key để tự động đăng nhập ở lần chạy tiếp theo.",
				["Clear Saved Key"] = "Xóa Key Đã Lưu",
				["Remove your saved key from this device."] = "Xóa key đã lưu khỏi thiết bị này.",
				["Remove your saved key from this device? You will need to enter a key next time."] = "Xóa key đã lưu khỏi thiết bị? Lần sau bạn sẽ phải nhập lại key.",
				["Script"] = "Script",
				["Unload Script"] = "Tắt Script",
				["Close the menu and stop all active features."] = "Đóng giao diện và dừng toàn bộ tính năng đang chạy.",
				["Close the menu and stop all running script features?"] = "Đóng giao diện và dừng toàn bộ tính năng đang hoạt động?",
				["Unload"] = "Tắt Ngay",
				["Color & Palette"] = "Màu sắc & Bảng màu",
				["Theme"] = "Chủ đề màu",
				["Curated multi-color palette with matched primary and secondary tones"] = "Bảng phối đa sắc hài hòa giữa màu chính và màu phụ",
				["Primary Accent"] = "Màu nhấn chính",
				["Primary highlight color used across borders, tabs, and fills"] = "Màu nổi bật chính cho viền, tab và thanh chọn",
				["Secondary Accent"] = "Màu nhấn phụ",
				["Companion gradient tone paired with the primary accent"] = "Tông chuyển sắc đi kèm với màu nhấn chính",
				["Dual-Tone Gradients"] = "Chuyển sắc hai tông",
				["Blends Primary and Secondary tones across sliders, toggles, borders, and patterns"] = "Hòa trộn màu chính và phụ trên thanh trượt, nút bật, viền và nền",
				["Reset Theme Colors"] = "Khôi phục màu mặc định",
				["Restores the current theme's default primary and secondary colors"] = "Đưa màu chính và màu phụ về mặc định của chủ đề",
				["Backdrop & Surface"] = "Nền & Bề mặt",
				["Background Theme"] = "Họa tiết nền",
				["Seamless Roblox texture overlays and ambient gradients"] = "Lớp họa tiết nền Roblox mượt và dải màu chuyển nhẹ",
				["Pattern Opacity"] = "Độ rõ họa tiết",
				["Visibility of the background pattern texture layer"] = "Điều chỉnh độ đậm của lớp họa tiết nền",
				["Pattern Tile Scale"] = "Tỉ lệ lặp họa tiết",
				["Adjusts repeat density for tiled Creator Store textures"] = "Điều chỉnh độ dày của họa tiết nền lặp",
				["Custom Background Image"] = "Ảnh nền tùy chỉnh",
				["Custom rbxassetid:// image or blank to use preset pattern"] = "Dán rbxassetid:// để dùng ảnh riêng hoặc bỏ trống",
				["Custom Image Opacity"] = "Độ rõ ảnh nền",
				["Opacity level when using a custom background image"] = "Độ đậm khi hiển thị ảnh nền tùy chỉnh",
				["Window Transparency"] = "Độ trong suốt cửa sổ",
				["Controls canvas depth and card translucency"] = "Điều chỉnh độ mờ xuyên thấu của khung chính và thẻ",
				["Corner Style"] = "Kiểu bo góc",
				["Window border roundness preset"] = "Mức độ bo tròn của khung cửa sổ",
				["Acrylic Blur"] = "Làm mờ Acrylic",
				["Applies semi-transparent backdrop depth behind the window"] = "Tạo hiệu ứng làm mờ chiều sâu phía sau cửa sổ",
				["Liquid Glass"] = "Hiệu ứng Kính lỏng",
				["Enables frosted glass specular highlights on surfaces"] = "Bật độ bóng kính mờ nhẹ trên các bề mặt",
				["Card Style"] = "Kiểu thẻ nội dung",
				["Surface finish for cards, sections, and containers"] = "Phong cách hiển thị của các thẻ và khung chứa",
				["Tab Indicator Style"] = "Kiểu đánh dấu Tab",
				["Visual highlight style for the active navigation tab"] = "Kiểu thanh sáng hiển thị tab đang chọn",
				["Shape & Appearance"] = "Hình dạng & Giao diện",
				["Show Button Hub"] = "Hiện nút nổi",
				["Displays the draggable quick-toggle launcher button"] = "Hiển thị nút tròn kéo thả để bật tắt nhanh menu",
				["Button Shape"] = "Hình dáng nút",
				["Changes launcher geometry between circle, squircle, square, diamond, and capsule"] = "Đổi hình dáng nút giữa tròn, bo vuông, kim cương và viên thuốc",
				["Button Style"] = "Kiểu nền nút",
				["Surface finish using glass, dual neon gradient, solid fill, or outline"] = "Kiểu bề mặt kính, viền phát sáng, đặc hoặc viền mảnh",
				["Button Badge Text"] = "Chữ trên nút nổi",
				["Optional short label displayed beside the launcher icon"] = "Chữ ngắn tùy chọn hiện cạnh logo nút nổi",
				["Button Icon Preset"] = "Biểu tượng mẫu",
				["Select a built-in Lucide or Phosphor vector symbol"] = "Chọn biểu tượng có sẵn từ bộ Lucide hoặc Phosphor",
				["Custom Button Icon ID"] = "ID ảnh nút tùy chỉnh",
				["Optional rbxassetid:// image or icon name (overrides preset)"] = "Dán rbxassetid:// hoặc tên icon để thay mẫu mặc định",
				["Button Size"] = "Kích thước nút",
				["Base diameter or height of the floating launcher"] = "Độ lớn cơ bản của nút bật tắt nổi",
				["Background Opacity"] = "Độ mờ nền nút",
				["Translucency of the button body inside the ring"] = "Độ trong suốt phần nền bên trong vòng viền",
				["Border Thickness"] = "Độ dày viền",
				["Stroke width around the floating launcher edge"] = "Độ rộng đường viền quanh nút nổi",
				["Motion & Placement"] = "Chuyển động & Vị trí",
				["Button VFX Layers"] = "Hiệu ứng nút nổi",
				["Ring spin, halo pulse, idle float, click ripple, and hover bounce"] = "Xoay viền, hào quang nhịp thở, trôi nổi và gợn sóng bấm",
				["Quick Anchor Position"] = "Gắn nhanh góc màn hình",
				["Snaps the launcher smoothly to a screen corner or edge"] = "Đưa nút nổi về nhanh các góc hoặc cạnh màn hình",
				["Lock Drag Position"] = "Khóa kéo vị trí",
				["Prevents accidental dragging while clicking in gameplay"] = "Tránh kéo nhầm nút khi đang thao tác trong game",
				["Reset Button Position"] = "Đặt lại vị trí nút",
				["Returns the floating button back to its default top-left slot"] = "Đưa nút nổi về lại vị trí góc trên bên trái",
				["Interface Motion & VFX"] = "Chuyển động & Hiệu ứng UI",
				["UI VFX Preset"] = "Cấu hình hiệu ứng UI",
				["Switch visual fidelity vs performance across all window layers"] = "Cân bằng giữa độ đẹp hiệu ứng và độ mượt FPS",
				["UI VFX Layers"] = "Các lớp hiệu ứng UI",
				["Choose which animated effects render inside the window"] = "Chọn các hiệu ứng chuyển động hiển thị trong cửa sổ",
				["Animation Speed"] = "Tốc độ chuyển động",
				["Controls transition pacing across tabs, dropdowns, and cards"] = "Điều chỉnh tốc độ chuyển cảnh của tab, danh sách và thẻ",
				["Window Drop Shadow"] = "Đổ bóng cửa sổ",
				["Soft ambient elevation shadow around the main frame"] = "Bóng đổ nhẹ giúp nổi khối khung giao diện",
				["Roblox Lighting & Shaders"] = "Ánh sáng & Bộ lọc game",
				["Shader Mood"] = "Tông ánh sáng",
				["Roblox Lighting color grading, tint, and bloom atmosphere presets"] = "Bộ lọc màu, ánh sáng và độ rực cho không gian game",
				["World Lighting Layers"] = "Lớp ánh sáng thế giới",
				["Combine Bloom, Blur, SunRays, ColorCorrection, DOF, and Atmosphere"] = "Kết hợp Bloom, Blur, SunRays, ColorCorrection, DOF và Khí quyển",
				["World Effect Strength"] = "Cường độ hiệu ứng game",
				["Master blend strength for active Roblox Lighting passes"] = "Mức độ tác động tổng thể của các bộ lọc ánh sáng",
				["Icons & Typography"] = "Biểu tượng, Ngôn ngữ & Chữ",
				["Language"] = "Ngôn ngữ",
				["Auto follows your Roblox Account / Game Language setting, or choose manually"] = "Tự động theo ngôn ngữ Game / Tài khoản Roblox, hoặc chọn thủ công",
				["Select interface language or auto-detect from Roblox and device locale"] = "Tự động theo ngôn ngữ Game / Tài khoản Roblox, hoặc chọn thủ công",
				["Icon Pack"] = "Bộ biểu tượng",
				["Default vector icon source for unprefixed icon names"] = "Nguồn biểu tượng mặc định cho các mục không ghi tiền tố",
				["Font Family"] = "Phông chữ",
				["Typography applied across titles and interactive controls"] = "Phông chữ áp dụng cho toàn bộ tiêu đề và nút điều khiển",
				["Text Size Boost"] = "Tăng cỡ chữ",
				["Adjust global label font size offset"] = "Điều chỉnh tăng giảm kích thước chữ toàn giao diện",
				["Window Layout & Chrome"] = "Bố cục & Thanh tiêu đề",
				["Window Size"] = "Kích thước cửa sổ",
				["Snap the main window to a layout dimension preset"] = "Đặt kích thước cửa sổ theo mẫu tiêu chuẩn",
				["Auto Scale"] = "Tự động co giãn",
				["Automatically fit window scaling to screen resolution"] = "Tự căn tỉ lệ giao diện theo độ phân giải màn hình",
				["Interface Scale"] = "Tỉ lệ giao diện",
				["Manual multiplier for overall UI scale"] = "Hệ số phóng to thu nhỏ giao diện thủ công",
				["Show Scrollbars"] = "Hiện thanh cuộn",
				["Keep disabled for a clean edge while wheel/touch scrolling stays active"] = "Tắt để giao diện gọn sạch nhưng vẫn cuộn bình thường",
				["Header Place Badge"] = "Thẻ tên game ở tiêu đề",
				["Shows current Roblox experience pill in the window top bar"] = "Hiển thị thẻ tên game hiện tại trên thanh tiêu đề",
				["Header Search Button"] = "Nút tìm kiếm ở tiêu đề",
				["Shows quick element search trigger in window controls"] = "Hiển thị kính lúp tìm nhanh mục trong thanh tiêu đề",
				["Notifications & Hotkey"] = "Thông báo & Phím tắt",
				["Notification Style"] = "Kiểu thông báo",
				["Toast visual styling across glass, dual gradient, pill, and neon border"] = "Phong cách hiển thị thẻ thông báo",
				["Notification Position"] = "Vị trí thông báo",
				["Screen corner where alerts stack and animate"] = "Góc màn hình nơi thông báo xuất hiện",
				["Notification Duration"] = "Thời gian hiển thị",
				["Default display timeout when alerts omit a custom duration"] = "Thời gian tự ẩn thông báo mặc định",
				["Notification Width"] = "Chiều rộng thông báo",
				["Horizontal width of active notification cards"] = "Độ rộng ngang của thẻ thông báo",
				["Max Notifications"] = "Số thông báo tối đa",
				["Maximum simultaneous stacked alerts visible on screen"] = "Số lượng thông báo hiện cùng lúc tối đa",
				["Show Progress Bar"] = "Hiện thanh đếm thời gian",
				["Displays the animated countdown bar inside toast alerts"] = "Hiển thị thanh chạy đếm ngược ở đáy thông báo",
				["Pause On Hover"] = "Tạm dừng khi di chuột",
				["Freezes countdown progress while your cursor hovers over a toast"] = "Dừng đếm ngược khi con trỏ chuột đặt lên thông báo",
				["Test Notification"] = "Thử thông báo",
				["Sends a sample notification using the current anchor position"] = "Gửi một thông báo mẫu tại vị trí đã chọn",
				["Minimize Bind"] = "Phím ẩn/hiện menu",
				["Hotkey to hide or restore the main window"] = "Phím tắt để ẩn hoặc mở lại cửa sổ chính",
				["Configuration"] = "Quản lý cấu hình",
				["Config Name"] = "Tên cấu hình",
				["Profile name to save, overwrite, or delete"] = "Tên cấu hình dùng để lưu, ghi đè hoặc xóa",
				["Saved Configs"] = "Cấu hình đã lưu",
				["Select an existing profile on disk"] = "Chọn một file cấu hình đã lưu sẵn",
				["Save Config"] = "Lưu cấu hình",
				["Writes all flags and settings to file"] = "Lưu toàn bộ thiết lập hiện tại thành file",
				["Load Config"] = "Tải cấu hình",
				["Loads settings from the selected profile"] = "Áp dụng thiết lập từ file cấu hình đã chọn",
				["Overwrite Config"] = "Ghi đè cấu hình",
				["Replaces the selected saved profile with current values"] = "Cập nhật cấu hình đã chọn bằng các thiết lập mới",
				["Set as Autoload"] = "Tự tải khi mở",
				["Automatically loads this profile next time the script runs"] = "Tự động nạp cấu hình này ở những lần chạy sau",
				["Delete Config"] = "Xóa cấu hình",
				["Removes the selected profile from disk"] = "Xóa vĩnh viễn file cấu hình đang chọn",
				["Reset Defaults"] = "Khôi phục mặc định",
				["Restores theme, button hub, effects, and layout to defaults"] = "Đặt lại màu sắc, nút nổi, hiệu ứng và bố cục về mặc định",
				["Activity Log"] = "Nhật ký hoạt động",
				["Session Log"] = "Nhật ký phiên chạy",
				["Copy Log"] = "Sao chép nhật ký",
				["Copy recent session log lines to clipboard"] = "Sao chép các dòng nhật ký gần đây",
				["Clear Log"] = "Xóa nhật ký",
				["Clear entries shown in the activity console"] = "Xóa các dòng hiển thị trong bảng nhật ký",
				["Report Diagnostics"] = "Thông tin chuẩn đoán",
				["Collecting diagnostics..."] = "Đang thu thập thông tin...",
				["Category"] = "Phân loại",
				["Module or system where the issue happened"] = "Mục hoặc tính năng xảy ra lỗi",
				["Severity"] = "Mức độ",
				["Minor glitch, broken feature, or crash/freeze"] = "Lỗi nhẹ, hỏng tính năng hoặc văng/đơ game",
				["Attach Game Log"] = "Đính kèm log game",
				["Includes cleaned Developer Console warnings and errors"] = "Đưa thêm cảnh báo và lỗi từ Console F9",
				["Attach Enabled Flags"] = "Đính kèm mục đang bật",
				["Lists toggles currently turned on in the interface"] = "Liệt kê các tính năng đang được bật",
				["Copy Bug Report"] = "Sao chép báo lỗi",
				["Copies formatted diagnostics and logs to clipboard"] = "Sao chép bản báo lỗi đầy đủ vào bộ nhớ tạm",
				["Save Report to File"] = "Lưu báo lỗi thành file",
				["Copy Game Log Only"] = "Chỉ sao chép log game",
				["Copies filtered console entries without config state"] = "Sao chép log lỗi game không kèm cấu hình",
				["Open Developer Console"] = "Mở bảng F9",
				["Opens the built-in F9 console overlay"] = "Mở cửa sổ Console mặc định của Roblox",
				["Error History"] = "Lịch sử lỗi",
				["Recent Errors"] = "Lỗi gần đây",
				["Captured script errors sorted newest first"] = "Các lỗi script ghi nhận được mới nhất lên trước",
				["Refresh Error List"] = "Làm mới danh sách lỗi",
				["Reloads captured error entries above"] = "Cập nhật lại bảng lỗi phía trên",
				["Clear Error List"] = "Xóa danh sách lỗi",
				["Empties captured session errors"] = "Làm sạch danh sách lỗi đã ghi nhận",
				["Executor Check"] = "Kiểm tra Executor",
				["Executor Capabilities"] = "Hàm Executor hỗ trợ",
				["Environment functions checked at startup"] = "Các hàm môi trường đã kiểm tra lúc khởi động",
				["Time"] = "Thời gian",
				["Error"] = "Lỗi",
				["Function"] = "Hàm",
				["State"] = "Trạng thái",
				["Blox Fruit"] = "Blox Fruit",
				["Copy Discord Invite"] = "Sao Chép Link Discord",
				["Session Telemetry"] = "Thông Số Hệ Thống",
				["Executor Time"] = "Thời Gian Chạy Script",
				["Server Time"] = "Thời Gian Server",
				["Worlds"] = "Thế Giới",
				["World Status"] = "Trạng Thái Thế Giới",
				["Legendary Items"] = "Vật Phẩm Huyền Thoại",
				["Moon"] = "Mặt Trăng",
				["Tyrant Eyes"] = "Mắt Tyrant",
				["Cake Prince"] = "Cake Prince",
				["Leviathan Hunt"] = "Săn Leviathan",
				["Account Data"] = "Thông Tin Tài Khoản",
				["Character Data"] = "Dữ Liệu Nhân Vật",
				["Ancient One"] = "Ancient One",
				["Race"] = "Tộc",
				["Pull Lever"] = "Kéo Cần Gạt",
				["Bone"] = "Xương",
				["Observation"] = "Haki Quan Sát",
				["Beli"] = "Tiền Beli",
				["Bounty / Honor"] = "Truy Nã / Danh Dự",
				["Fragments"] = "Mảnh F",
				["Islands"] = "Đảo Sự Kiện",
				["Special Islands"] = "Đảo Đặc Biệt",
				["Mirage"] = "Đảo Bí Ẩn (Mirage)",
				["Kitsune"] = "Đảo Kitsune",
				["Prehistoric"] = "Đảo Tiền Sử",
				["Frozen Dimension"] = "Vùng Băng Giá",
				["Fruits Dealer Stock"] = "Kho Trái Ác Quỷ",
				["Advance Fruits Stock"] = "Shop Trái Cao Cấp",
				["Normal Fruits Stock"] = "Shop Trái Thường",
				["Idle"] = "Đang Chờ",
				["Not Spawned"] = "Chưa Xuất Hiện",
				["Unavailable"] = "Không Khả Dụng",
				["Browser & Hopping"] = "Trình Duyệt & Đổi Server",
				["Open Server Browser"] = "Mở Danh Sách Server",
				["Open the public server list browser"] = "Mở bảng danh sách server công khai",
				["Server Identifiers"] = "Mã Định Danh Server",
				["Job Id"] = "Job Id",
				["Place Id"] = "Place Id",
				["Input JobId"] = "Nhập JobId",
				["Enter target server JobId to join"] = "Nhập mã JobId của server muốn vào",
				["Paste JobId here"] = "Dán JobId tại đây",
				["Span Join"] = "Spam Vào Server",
				["Repeatedly attempt joining the target JobId"] = "Thử vào lại liên tục mã JobId đã nhập",
				["Join JobId"] = "Vào Theo JobId",
				["Connect directly to the entered server JobId"] = "Kết nối trực tiếp đến server theo JobId đã nhập",
				["Rejoin Server"] = "Vào Lại Server",
				["Reconnect back to the current server"] = "Kết nối lại server hiện tại",
				["Time Hop Server"] = "Thời Gian Chờ Đổi Server",
				["Delay in seconds before server hopping"] = "Thời gian chờ (giây) trước khi chuyển server",
				["Hop Server"] = "Đổi Server",
				["Switch to another available public server"] = "Chuyển sang một server công khai khác",
				["Hop Server Less People"] = "Đổi Server Ít Người",
				["Find and join a low-population server"] = "Tìm và vào server đang có ít người chơi",
				["Tween & Items"] = "Tween & Vật Phẩm",
				["Stop Tween"] = "Dừng Tween",
				["Cancel all active tween movement"] = "Hủy toàn bộ di chuyển tween đang chạy",
				["Show / Hide Floating Stop Tween"] = "Hiện / Ẩn Nút Dừng Tween Nổi",
				["Toggle the standalone mini Stop Tween button"] = "Bật hoặc tắt nút mini Dừng Tween hiển thị riêng",
				["Show Items"] = "Xem Vật Phẩm",
				["Display equipped and inventory items overview"] = "Hiển thị tổng quan vật phẩm đang đeo và trong túi",
				["Menus & Shops"] = "Bảng & Cửa Hàng",
				["Open Title & Color"] = "Mở Danh Hiệu & Màu Haki",
				["Open the Titles and Aura Colors menu"] = "Mở giao diện chọn Danh Hiệu và Màu Haki",
				["Open Devil Fruits Shop [ Normal ]"] = "Mở Shop Trái Ác Quỷ [ Thường ]",
				["Open the normal Blox Fruit Dealer shop"] = "Mở cửa hàng Trái Ác Quỷ thông thường",
				["Open Devil Fruits Shop [ Advanced ]"] = "Mở Shop Trái Ác Quỷ [ Cao Cấp ]",
				["Open the Advanced Blox Fruit Dealer shop"] = "Mở cửa hàng Trái Ác Quỷ Cao Cấp",
				["Stats & Team"] = "Chỉ Số & Phe",
				["Select Stats"] = "Chọn Chỉ Số",
				["Choose stats for automatic point allocation"] = "Chọn các chỉ số cần tự động cộng điểm",
				["Auto Add Stats"] = "Tự Động Cộng Chỉ Số",
				["Automatically add stat points into selected stats"] = "Tự động cộng điểm tiềm năng vào mục đã chọn",
				["Select Team"] = "Chọn Phe",
				["Choose Pirates or Marines faction"] = "Chọn phe Hải Tặc hoặc Hải Quân",
				["Change Team"] = "Đổi Phe",
				["Switch to the selected team"] = "Chuyển sang phe đã chọn",
				["Teleport"] = "Dịch Chuyển",
				["Select Islands / Npcs"] = "Chọn Đảo / NPC",
				["Choose a destination island or NPC"] = "Chọn đảo hoặc NPC muốn đi tới",
				["Teleport To Islands / Npcs"] = "Di Chuyển Tới Đảo / NPC",
				["Travel to the selected island or NPC"] = "Di chuyển tới đảo hoặc NPC đã chọn",
				["Teleport To Mirage Island"] = "Di Chuyển Tới Đảo Bí Ẩn",
				["Travel directly to Mirage Island"] = "Di chuyển thẳng tới Đảo Bí Ẩn (Mirage)",
				["Teleport To Prehistoric Island"] = "Di Chuyển Tới Đảo Tiền Sử",
				["Travel directly to Prehistoric Island"] = "Di chuyển thẳng tới Đảo Tiền Sử",
				["UI control ready — awaiting game logic hook."] = "Giao diện đã sẵn sàng — đang chờ gắn logic xử lý.",
				["Server & Connection"] = "Máy Chủ & Kết Nối",
				["Browse public servers, join by Job ID, and manage server hopping."] = "Xem danh sách server, vào nhanh bằng Job ID và chuyển server.",
				["World Events & Spawns"] = "Sự Kiện Thế Giới & Spawn",
				["Track Mirage Island, Full Moon, Legendary Swords, Fruits, and Bosses."] = "Theo dõi Đảo Bí Ẩn, Trăng Tròn, Kiếm Huyền Thoại, Trái Ác Quỷ và Boss.",
				["Character & Stats"] = "Nhân Vật & Chỉ Số",
				["Check your level, bounty, equipped fruit, and active combat stats."] = "Xem cấp độ, truy nã, trái đang dùng và chỉ số chiến đấu hiện tại.",
				["Combat & Auto Farm"] = "Chiến Đấu & Tự Động Farm",
				["Configure quest farming, enemy targets, weapons, and attack settings."] = "Thiết lập farm nhiệm vụ, mục tiêu quái, vũ khí và tốc độ đánh.",
				["Boss & Drop Macros"] = "Macro Boss & Vật Phẩm",
				["Automate boss fights, material farming, and repeatable drops."] = "Tự động đánh boss, cày nguyên liệu và vật phẩm rơi lặp lại.",
				["Daily & Level Routine"] = "Chuỗi Farm Theo Cấp",
				["Set up multi-step progression and automated farming rotations."] = "Thiết lập chuỗi nhiệm vụ và luân chuyển khu vực farm tự động.",
				["Endgame & Events"] = "Săn Cuối Game & Sự Kiện",
				["Hunt high-tier bosses, elite enemies, and timed world events."] = "Săn boss cấp cao, quái tinh anh và các sự kiện theo giờ.",
				["Fishing"] = "Câu Cá Tự Động",
				["Automate rod casting, bait choice, and rare sea catches."] = "Tự động quăng cần, chọn mồi và câu cá hiếm trên biển.",
				["Mastery & Materials"] = "Thông Thạo & Nguyên Liệu",
				["Farm weapon mastery, fruit mastery, and upgrade resources."] = "Cày thông thạo vũ khí, trái ác quỷ và tài nguyên nâng cấp.",
				["Sea Progression"] = "Tiến Độ Qua Sea",
				["Track First, Second, and Third Sea unlocks and key quests."] = "Theo dõi mở khóa Sea 1, Sea 2, Sea 3 và các nhiệm vụ cốt lõi.",
				["Raids & Challenges"] = "Raid & Vượt Ải",
				["Clear dungeons, fruit raids, and timed wave gauntlets."] = "Hoàn thành phó bản, raid trái ác quỷ và thử thách theo đợt.",
				["Dojo & Race Awakening"] = "Dojo & Thức Tỉnh Tộc V4",
				["Complete Dojo belts, Temple trials, and Race V4 upgrades."] = "Làm đai Dojo, vượt ải Đền Thời Gian và nâng cấp Tộc V4.",
				["Questlines & Unlocks"] = "Chuỗi Nhiệm Vụ Mở Khóa",
				["Unlock secret fighting styles, mythical swords, and special quests."] = "Mở khóa võ ẩn, kiếm thần thoại và nhiệm vụ đặc biệt.",
				["Accessories & Scrolls"] = "Phụ Kiện & Cuộn Sức Mạnh",
				["Collect rare accessories, scrolls, and special equipment."] = "Thu thập phụ kiện hiếm, cuộn nâng cấp và trang bị đặc biệt.",
				["Sea Exploration"] = "Thám Hiểm Đại Dương",
				["Explore Sea Beasts, Leviathan hunts, Kitsune Island, and boat tools."] = "Săn Quái Biển, Leviathan, Đảo Kitsune và điều khiển thuyền.",
				["Fighting Styles"] = "Hệ Thống Võ Thuật",
				["Buy and upgrade melee fighting styles across every sea."] = "Mua và nâng cấp các môn võ cận chiến qua từng Sea.",
				["Weapons & Crafting"] = "Vũ Khí & Chế Tạo",
				["Purchase and craft swords, guns, and ranged gear."] = "Mua và chế tạo kiếm, súng cùng trang bị tầm xa.",
				["Aura & Instinct"] = "Haki Vũ Trang & Quan Sát",
				["Manage Aura colors, Instinct upgrades, and passive abilities."] = "Quản lý màu Haki, nâng cấp Quan Sát và kỹ năng nội tại.",
				["Shops & Rerolls"] = "Cửa Hàng & Đổi Lại",
				["Access stat resets, race rerolls, and the Blox Fruit dealer."] = "Đặt lại chỉ số, đổi tộc và kiểm tra cửa hàng Trái Ác Quỷ.",
				["ESP & World Markers"] = "Định Vị ESP & Bản Đồ",
				["Highlight players, islands, chests, fruits, and active bosses."] = "Hiển thị vị trí người chơi, đảo, rương, trái và boss đang xuất hiện.",
				["Combat Visuals"] = "Hỗ Trợ Hình Ảnh PvP",
				["Configure aim helpers, hitbox visuals, and PvP indicators."] = "Điều chỉnh hỗ trợ ngắm, hiển thị hitbox và chỉ báo PvP.",
				["Display & Performance"] = "Hiển Thị & Tối Ưu FPS",
				["Adjust FPS boost, lighting, camera view, and idle screens."] = "Chỉnh tăng FPS, ánh sáng, góc camera và màn hình treo máy.",
				["Discord Alerts"] = "Thông Báo Discord",
				["Send Discord notifications for drops, bosses, and milestones."] = "Gửi thông báo Discord khi nhặt đồ hiếm, gặp boss và đạt cột mốc.",
				["Loaded successfully. Press RightControl or click the floating button to toggle the menu."] = "Tải thành công. Nhấn RightControl hoặc bấm nút nổi để bật/tắt giao diện.",
				["Components"] = "Thành phần",
				["Applies values from the selected profile"] = "Áp dụng các thiết lập từ cấu hình đã chọn",
				["Automatically loads the selected profile next launch"] = "Tự động tải cấu hình đã chọn ở lần chạy tiếp theo",
				["Delete"] = "Xóa",
				["Optional label (e.g. Dex)"] = "Nhãn tùy chọn (vd: Dex)",
				["Reset"] = "Đặt lại",
				["Reset Interface Defaults"] = "Khôi phục mặc định giao diện",
				["Restore Ice theme, Topographic background, Balanced VFX, and default Button Hub layout?"] = "Khôi phục chủ đề Ice, nền Topographic, VFX cân bằng và vị trí nút nổi mặc định?",
				["__FMT_SELECTED_1"] = "{1} đã chọn",
				["__FMT_SELECTED_2"] = "Đã chọn {1} / {2}",
				["__FMT_SELECTED_LOWER"] = "Đã chọn {1}",
				["__FMT_SHOWING_OF"] = "Hiển thị {1}/{2} — nhập để lọc",
				["__FMT_TOGGLE_KEY"] = "Nhấn {1} để ẩn/hiện giao diện.",
				["__FMT_STYLE_SET"] = "Đã đổi sang kiểu {1}",
				["__FMT_NOTIFY_ANCHOR"] = "Vị trí thông báo: {1}",
				["__FMT_ANCHORED_AT"] = "Đang neo tại {1}",
				["__FMT_KEY_STATUS"] = "Gói: {1}  •  Thời hạn: {2}  •  Lưu Key: {3}\nExecutor: {4}  •  Tài khoản: {5}",
				["__FMT_OVERVIEW"] = "Thế giới: {1}  •  Place ID: {2}\nGói: {3}  •  Executor: {4}",
			},
		},
	}

	for _, sp in I18n.Specs do
		table.insert(I18n.Languages, sp.Label)
		I18n.LangLabelSet[sp.Label] = true
		if not I18n.CodeToLabel[sp.Code] then
			I18n.CodeToLabel[sp.Code] = sp.Label
		end
		if not I18n.Lookup[string.lower(sp.Code)] then
			I18n.Lookup[string.lower(sp.Code)] = sp
		end
		I18n.Lookup[string.lower(sp.Label)] = sp
		local engOnly = string.match(sp.Label, "^(.-)%s+%(")
		if engOnly and engOnly ~= "" and not I18n.Lookup[string.lower(engOnly)] then
			I18n.Lookup[string.lower(engOnly)] = sp
		end
		local nativeOnly = string.match(sp.Label, "%((.-)%)")
		if nativeOnly and nativeOnly ~= "" and not I18n.Lookup[string.lower(nativeOnly)] then
			I18n.Lookup[string.lower(nativeOnly)] = sp
		end
		for _, al in sp.Aliases do
			if not I18n.Lookup[string.lower(al)] then
				I18n.Lookup[string.lower(al)] = sp
			end
		end
	end

	function I18n.EnsureLocalesFolder()
		if not Core.EnsureAssetsFolder() then
			return false
		end
		if fn_isfolder and fn_makefolder then
			local sub = ASSETS_FOLDER .. "/locales"
			if not fn_isfolder(sub) then
				pcall(fn_makefolder, sub)
			end
		end
		return true
	end

	function I18n.NormalizeLocaleTag(rawTag)
		local loc = string.lower(tostring(rawTag or "")):gsub("_", "-"):gsub("^%s+", ""):gsub("%s+$", "")
		if loc == "" then
			return nil
		end
		if loc == "zh-tw" or loc == "zh-hant" or loc:sub(1, 5) == "zh-hk" or loc:sub(1, 5) == "zh-mo" or loc:sub(1, 7) == "zh-hant" then
			return "zh-tw"
		elseif loc == "zh" or loc:sub(1, 5) == "zh-cn" or loc:sub(1, 7) == "zh-hans" or loc:sub(1, 5) == "zh-sg" then
			return "zh-cn"
		end
		if I18n.Lookup[loc] then
			return I18n.Lookup[loc].Code
		end
		local primary = string.match(loc, "^([a-z]+)")
		if primary and I18n.Lookup[primary] then
			return I18n.Lookup[primary].Code
		end
		return nil
	end

	function I18n.DetectSystemLang()
		local ls = game:GetService("LocalizationService")
		local loc = ""
		local okR, rLoc = pcall(function()
			return tostring(ls.RobloxLocaleId or "")
		end)
		if okR and rLoc ~= "" then
			loc = rLoc
		end
		if loc == "" then
			local okP, pLoc = pcall(function()
				return tostring(LocalPlayer and LocalPlayer.LocaleId or "")
			end)
			if okP and pLoc ~= "" then
				loc = pLoc
			end
		end
		if loc == "" then
			local okS, sLoc = pcall(function()
				return tostring(ls.SystemLocaleId or "")
			end)
			if okS and sLoc ~= "" then
				loc = sLoc
			end
		end
		return I18n.NormalizeLocaleTag(loc) or "en"
	end

	function I18n.ResolveMode(mode)
		local raw = tostring(mode or "Auto")
		local low = string.lower(raw):gsub("^%s+", ""):gsub("%s+$", "")
		if low == "" or low == "auto" or raw == "Tự động" or low == "tự động" then
			return "Auto", I18n.Detected
		end
		local hit = I18n.Lookup[low]
		if hit then
			return hit.Label, hit.Code
		end
		local norm = I18n.NormalizeLocaleTag(raw)
		if norm and I18n.CodeToLabel[norm] then
			return I18n.CodeToLabel[norm], norm
		end
		return "Auto", I18n.Detected
	end

	function I18n.MergeLocale(code, tbl)
		if type(tbl) ~= "table" then
			return false
		end
		local dst = I18n.Dict[code]
		if not dst then
			dst = {}
			I18n.Dict[code] = dst
		end
		for k, v in tbl do
			if type(k) == "string" and type(v) == "string" and dst[k] == nil then
				dst[k] = v
			end
		end
		return true
	end

	function I18n.TryLoadCachedLocale(code)
		if not (fn_isfile and fn_readfile) then
			return false
		end
		local path = ASSETS_FOLDER .. "/locales/" .. code .. ".luau"
		local okEx, exists = pcall(fn_isfile, path)
		if not okEx or not exists then
			return false
		end
		local okRd, body = pcall(fn_readfile, path)
		if not okRd or type(body) ~= "string" or #body < 16 then
			return false
		end
		local chunk = Core.LoadChunk(body)
		if not chunk then
			return false
		end
		local okRun, tbl = pcall(chunk)
		if okRun and type(tbl) == "table" and next(tbl) ~= nil then
			return I18n.MergeLocale(code, tbl)
		end
		return false
	end

	function I18n.EnsureLocaleLoaded(code)
		if not code or code == "en" or (I18n.Dict[code] and I18n.Dict[code]["__LOCALE_PACKED"]) then
			return true
		end
		if code == "vi" and I18n.Dict.vi then
			I18n.Dict.vi["__LOCALE_PACKED"] = "1"
			return true
		end
		if I18n.TryLoadCachedLocale(code) then
			I18n.Dict[code]["__LOCALE_PACKED"] = "1"
			return true
		end
		if I18n.Loading[code] or I18n.Failed[code] then
			return false
		end
		I18n.Loading[code] = true
		Core.SafeSpawn(function()
			local okGet, body = Core.HttpGet(LOCALES_CDN .. code .. ".luau")
			local loaded = false
			if okGet and type(body) == "string" and #body >= 16 then
				local chunk = Core.LoadChunk(body)
				if chunk then
					local okRun, tbl = pcall(chunk)
					if okRun and type(tbl) == "table" and next(tbl) ~= nil then
						I18n.MergeLocale(code, tbl)
						I18n.Dict[code]["__LOCALE_PACKED"] = "1"
						loaded = true
						if fn_writefile and I18n.EnsureLocalesFolder() then
							pcall(fn_writefile, ASSETS_FOLDER .. "/locales/" .. code .. ".luau", body)
						end
					end
				end
			end
			I18n.Loading[code] = nil
			if not loaded then
				I18n.Failed[code] = true
			elseif I18n.Active == code then
				I18n.RefreshAll()
				for _, fn in I18n.Listeners do
					Core.SafeSpawn(fn, code, I18n.Mode)
				end
			end
		end)
		return false
	end

	function I18n.ReadSavedMode()
		if not (fn_isfile and fn_readfile) then
			return nil
		end
		local path = ASSETS_FOLDER .. "/language.pref"
		local okEx, ex = pcall(fn_isfile, path)
		if not okEx or not ex then
			return nil
		end
		local okRd, raw = pcall(fn_readfile, path)
		if okRd and type(raw) == "string" then
			local clean = raw:gsub("^%s+", ""):gsub("%s+$", "")
			if clean ~= "" then
				return clean
			end
		end
		return nil
	end

	function I18n.SaveMode(normMode)
		if not fn_writefile then
			return
		end
		if Core.EnsureAssetsFolder() then
			pcall(fn_writefile, ASSETS_FOLDER .. "/language.pref", tostring(normMode or "Auto"))
		end
	end

	I18n.Detected = I18n.DetectSystemLang()
	do
		local savedMode = I18n.ReadSavedMode()
		local normMode, code = I18n.ResolveMode(savedMode or DexUI.Config.LanguageMode or "Auto")
		I18n.Mode = normMode
		I18n.Active = code
		DexUI.Config.LanguageMode = normMode
		I18n.EnsureLocaleLoaded(code)
	end

	function I18n.SyncAutoFromGame()
		local det = I18n.DetectSystemLang()
		I18n.Detected = det
		if I18n.Mode == "Auto" and I18n.Active ~= det then
			I18n.Active = det
			I18n.EnsureLocaleLoaded(det)
			I18n.RefreshAll()
			for _, fn in I18n.Listeners do
				Core.SafeSpawn(fn, det, "Auto")
			end
		end
	end

	pcall(function()
		local ls = game:GetService("LocalizationService")
		LibJanitor:Add(ls:GetPropertyChangedSignal("RobloxLocaleId"):Connect(Core.SafeSignalFn(I18n.SyncAutoFromGame)))
		if LocalPlayer then
			LibJanitor:Add(LocalPlayer:GetPropertyChangedSignal("LocaleId"):Connect(Core.SafeSignalFn(I18n.SyncAutoFromGame)))
		end
	end)

	function I18n.FormatTemplate(dict, fmtKey, ...)
		local tmpl = dict and dict[fmtKey]
		if type(tmpl) ~= "string" then
			return nil
		end
		local args = { ... }
		return (tmpl:gsub("{(%d+)}", function(idxStr)
			local v = args[tonumber(idxStr)]
			return v ~= nil and tostring(v) or ""
		end))
	end

	function I18n.Translate(raw, forceLang)
		if type(raw) ~= "string" or raw == "" or I18n.LangLabelSet[raw] then
			return raw
		end
		local lang = forceLang or I18n.Active
		if lang == "en" then
			return raw
		end
		local dict = I18n.Dict[lang]
		if dict and dict[raw] then
			return dict[raw]
		end
		if dict then
			local n1 = raw:match("^(%d+) Selected$")
			if n1 then
				return I18n.FormatTemplate(dict, "__FMT_SELECTED_1", n1) or raw
			end
			local s1, s2 = raw:match("^(%d+) / (%d+) Selected$")
			if s1 and s2 then
				return I18n.FormatTemplate(dict, "__FMT_SELECTED_2", s1, s2) or raw
			end
			local n2 = raw:match("^(%d+) selected$")
			if n2 then
				return I18n.FormatTemplate(dict, "__FMT_SELECTED_LOWER", n2) or raw
			end
			local a, b = raw:match("^Showing (%d+) of (%d+) — use search to filter$")
			if a and b then
				return I18n.FormatTemplate(dict, "__FMT_SHOWING_OF", a, b) or raw
			end
			local k = raw:match("^Press (.+) to toggle the interface%.$")
			if k then
				return I18n.FormatTemplate(dict, "__FMT_TOGGLE_KEY", k) or raw
			end
			local sty = raw:match("^Switched style to (.+)$")
			if sty then
				return I18n.FormatTemplate(dict, "__FMT_STYLE_SET", sty) or raw
			end
			local anc = raw:match("^Notifications anchored to (.+)$")
			if anc then
				return I18n.FormatTemplate(dict, "__FMT_NOTIFY_ANCHOR", anc) or raw
			end
			local ancp = raw:match("^Anchored at (.+)$")
			if ancp then
				return I18n.FormatTemplate(dict, "__FMT_ANCHORED_AT", ancp) or raw
			end
			local plan, dur, sav, exc, acc = raw:match("^Plan: (.-)  •  Duration: (.-)  •  Saved Key: (.-)\nExecutor: (.-)  •  Account: (.+)$")
			if plan then
				local sv = dict[sav] or sav
				return I18n.FormatTemplate(dict, "__FMT_KEY_STATUS", plan, dur, sv, exc, acc) or raw
			end
			local wrd, pid, oPlan, oExc = raw:match("^World: (.-)  •  Place ID: (.-)\nPlan: (.-)  •  Executor: (.+)$")
			if wrd then
				return I18n.FormatTemplate(dict, "__FMT_OVERVIEW", wrd, pid, oPlan, oExc) or raw
			end
		end
		return raw
	end

	I18n.Roots = {}
	I18n.BoundRoots = setmetatable({}, { __mode = "k" })
	I18n.BoundActive = false
	I18n.Writing = nil

	function I18n.ApplyObj(obj)
		if not obj or not obj.Parent or I18n.Writing == obj then
			return
		end
		if obj:IsA("TextBox") then
			if obj:GetAttribute("DexUINoTranslate") then
				return
			end
			local ph = obj.PlaceholderText
			if type(ph) == "string" and ph ~= "" then
				local last = I18n.LastApplied[obj]
				local lastPh = type(last) == "table" and last.ph or nil
				local meta = I18n.Tracked[obj] or {}
				if ph ~= lastPh then
					meta.ph = ph
					I18n.Tracked[obj] = meta
				end
				if meta.ph then
					local out = I18n.Translate(meta.ph)
					if out ~= ph then
						last = type(last) == "table" and last or {}
						last.ph = out
						I18n.LastApplied[obj] = last
						I18n.Writing = obj
						obj.PlaceholderText = out
						I18n.Writing = nil
					end
				end
			end
			return
		end
		if not (obj:IsA("TextLabel") or obj:IsA("TextButton")) then
			return
		end
		if obj.Name == "LogLine" or obj:GetAttribute("DexUINoTranslate") then
			return
		end
		local txt = obj.Text
		if type(txt) ~= "string" or txt == "" then
			return
		end
		local last = I18n.LastApplied[obj]
		local lastTxt = type(last) == "table" and last.txt or nil
		local meta = I18n.Tracked[obj] or {}
		if txt ~= lastTxt then
			meta.txt = txt
			I18n.Tracked[obj] = meta
		end
		if meta.txt then
			local out = I18n.Translate(meta.txt)
			if out ~= txt then
				last = type(last) == "table" and last or {}
				last.txt = out
				I18n.LastApplied[obj] = last
				I18n.Writing = obj
				obj.Text = out
				I18n.Writing = nil
			end
		end
	end

	function I18n.BindObj(obj)
		if not obj then
			return
		end
		if obj:IsA("TextBox") then
			if obj:GetAttribute("DexUII18nBound") then
				return
			end
			obj:SetAttribute("DexUII18nBound", true)
			I18n.ApplyObj(obj)
			obj:GetPropertyChangedSignal("PlaceholderText"):Connect(Core.SafeSignalFn(function()
				if I18n.Writing ~= obj then
					I18n.ApplyObj(obj)
				end
			end))
		elseif obj:IsA("TextLabel") or obj:IsA("TextButton") then
			if obj.Name == "LogLine" or obj:GetAttribute("DexUINoTranslate") or obj:GetAttribute("DexUII18nBound") then
				return
			end
			obj:SetAttribute("DexUII18nBound", true)
			I18n.ApplyObj(obj)
			obj:GetPropertyChangedSignal("Text"):Connect(Core.SafeSignalFn(function()
				if I18n.Writing ~= obj then
					I18n.ApplyObj(obj)
				end
			end))
		end
	end

	function I18n.ActivateRoot(rootGui)
		if not rootGui or I18n.BoundRoots[rootGui] then
			return
		end
		I18n.BoundRoots[rootGui] = true
		rootGui.DescendantAdded:Connect(Core.SafeSignalFn(function(inst)
			I18n.BindObj(inst)
		end))
		for _, inst in rootGui:GetDescendants() do
			I18n.BindObj(inst)
		end
	end

	function I18n.EnsureActiveBindings()
		if I18n.BoundActive or I18n.Active == "en" then
			return
		end
		I18n.BoundActive = true
		for i = #I18n.Roots, 1, -1 do
			local rootGui = I18n.Roots[i]
			if rootGui and rootGui.Parent then
				I18n.ActivateRoot(rootGui)
			else
				table.remove(I18n.Roots, i)
			end
		end
	end

	function I18n.RefreshAll()
		local justBound = (not I18n.BoundActive) and I18n.Active ~= "en"
		I18n.EnsureActiveBindings()
		if justBound or next(I18n.Tracked) == nil then
			return
		end
		for obj in I18n.Tracked do
			if obj and obj.Parent then
				I18n.ApplyObj(obj)
			else
				I18n.Tracked[obj] = nil
			end
		end
	end

	function I18n.AttachRoot(rootGui)
		if not rootGui then
			return
		end
		if not table.find(I18n.Roots, rootGui) then
			table.insert(I18n.Roots, rootGui)
		end
		if I18n.Active ~= "en" then
			I18n.BoundActive = true
			I18n.ActivateRoot(rootGui)
		end
	end

	function DexUI:T(text)
		return I18n.Translate(text)
	end

	function DexUI:GetLanguages()
		return table.clone(I18n.Languages)
	end

	function DexUI:GetLanguageMode()
		return I18n.Mode
	end

	function DexUI:GetLanguage()
		return I18n.Active
	end

	function DexUI:SetLanguage(mode)
		local normMode, code = I18n.ResolveMode(mode)
		I18n.Mode = normMode
		DexUI.Config.LanguageMode = normMode
		I18n.SaveMode(normMode)
		local changed = (I18n.Active ~= code)
		I18n.Active = code
		I18n.EnsureLocaleLoaded(code)
		if changed then
			I18n.RefreshAll()
			for _, fn in I18n.Listeners do
				Core.SafeSpawn(fn, code, normMode)
			end
		end
		return I18n.Active
	end

	function DexUI:RegisterTranslations(langCode, dict)
		local norm = I18n.NormalizeLocaleTag(langCode) or tostring(langCode or ""):lower()
		if norm == "" or type(dict) ~= "table" then
			return false
		end
		local dst = I18n.Dict[norm]
		if not dst then
			dst = {}
			I18n.Dict[norm] = dst
		end
		for k, v in dict do
			if type(k) == "string" and type(v) == "string" then
				dst[k] = v
			end
		end
		if I18n.Active == norm then
			I18n.RefreshAll()
		end
		return true
	end

	function DexUI:OnLanguageChanged(fn)
		if type(fn) == "function" then
			table.insert(I18n.Listeners, fn)
		end
	end

	DexUI._OnOverlayCreated = function(ovGui)
		I18n.AttachRoot(ovGui)
	end
	if DexUI._Root then
		I18n.AttachRoot(DexUI._Root)
	end
	if DexUI._OverlayRoot then
		I18n.AttachRoot(DexUI._OverlayRoot)
	end
end


do
	local globalTable = Core.GetGlobalTable()
	globalTable.__DexUI_Unload = function()
		pcall(function()
			DexUI:Unload()
		end)
	end
end

return DexUI
