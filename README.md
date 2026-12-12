# Dex UI

> Standalone, modular **Fluent-inspired Luau UI library** for Roblox featuring clean neutral-gray **Dark** + blank backdrop defaults out of the box, full Fluent-compatible `Create*` APIs, rich extended components, **54** themes, **24** backgrounds, **16** Lighting shaders, customizable **Button Hub**, **5** Notification styles, and modular **Interface** & **Bug Report** addons.

[![Version](https://img.shields.io/badge/Version-1.0.0-40444b?style=flat-square)](#)
[![Language](https://img.shields.io/badge/Language-Luau-blue?style=flat-square)](#)
[![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)](./LICENSE)

---

## Previews

| Overview (`Dark` + `None` Default) | Core Fluent Controls (`Main`) |
| :---: | :---: |
| ![Dex UI Overview](./assets/preview-overview.jpg) | ![Dex UI Controls](./assets/preview-controls.jpg) |

| Cards, Banners & Loadout Slots | Settings SubTabs & Notifications |
| :---: | :---: |
| ![Dex UI Components](./assets/preview-components.jpg) | ![Dex UI Settings & Notifications](./assets/preview-settings-notify.jpg) |

| Custom Theme & Topographic Backdrop (`Ice`) |
| :---: |
| ![Dex UI Custom Theme Showcase](./assets/preview-themes-custom.jpg) |

---

## Repository Structure

```text
Dex UI/
├── DexUI_Library.lua              # Core UI library & Fluent-compatible API
├── DexUI_Example.lua              # Complete showcase script (Overview, Main, Components, Bug Report, Settings)
├── Addons/
│   ├── DexUI_Interface.lua        # 5-SubTab Settings & Config Save/Load Addon
│   └── DexUI_BugReport.lua        # Diagnostics, Environment & Console Log Collector Addon
├── assets/                        # UI preview screenshots
├── CHANGELOG.md                   # Release history (v1.0.0)
├── LICENSE                        # MIT License
└── README.md                      # Documentation & API reference
```

---

## Quick Start (`loadstring`)

Load the modular files directly from [`Dex-Bear/Dex-UI`](https://github.com/Dex-Bear/Dex-UI) (branch `main`) just like Fluent:

```lua
local Library = loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/DexUI_Library.lua"))()
local BugReportManager = loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/Addons/DexUI_BugReport.lua"))()
local InterfaceManager = loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/Addons/DexUI_Interface.lua"))()

local Window = Library:CreateWindow{
	Title = "Dex UI",
	SubTitle = `Version {Library.Version}`,
	TabWidth = 152,
	Size = UDim2.fromOffset(640, 470),
	Resize = true,
	MinSize = Vector2.new(470, 360),
	Acrylic = true,
	Theme = "Dark",
	MinimizeKey = Enum.KeyCode.LeftControl
}

local Tabs = {
	Main = Window:CreateTab{ Title = "Main", Icon = "home" },
	Settings = Window:CreateTab{ Title = "Settings", Icon = "settings" }
}

local Options = Library.Options

Tabs.Main:CreateToggle("MyToggle", {
	Title = "Example Toggle",
	Default = false
})

Options.MyToggle:OnChanged(function(val)
	print("Toggle:", val)
end)

InterfaceManager:SetLibrary(Library)
InterfaceManager:SetFolder("MyHub")
InterfaceManager:SetSaveFolder("MyHub/MyGame")
InterfaceManager:BuildInterfaceSection(Tabs.Settings)
InterfaceManager:BuildConfigSection(Tabs.Settings)

Window:SelectTab(1)

Library:Notify{
	Title = "Dex UI",
	Content = "Loaded cleanly with Dark monochrome theme.",
	Duration = 5
}

InterfaceManager:LoadAutoloadConfig()
```

Run the full showcase right away with [`DexUI_Example.lua`](./DexUI_Example.lua):

```lua
loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/Dex-Bear/Dex-UI/main/DexUI_Example.lua"))()
```

---

## Key Features

- **Clean Fluent-Style Defaults**: Starts in neutral monochrome charcoal gray (`Theme = "Dark"`, `BackgroundTheme = "None"`, `UI VFX Preset = "Fluent Clean"`, `ShowScrollbars = false`) with zero distracting watermarks or floating noise.
- **Fluent-Compatible + Dual Syntax**: Supports both Fluent-style `Create*` methods (`CreateParagraph`, `CreateButton`, `CreateToggle`, `CreateSlider`, `CreateDropdown`, `CreateColorpicker`, `CreateKeybind`, `CreateInput`) and native `Add*` builders (`AddSection`, `AddSubTab`, `AddStatus`, `AddProgress`, `AddInfoGrid`, `AddSystemInfoGrid`, `AddGameCard`, `AddRating`, `AddCardGrid`, `AddLoadout`, `AddConsole`).
- **Extensive Visual Customization**:
  - **54 Curated Themes** (including `Dark`, `Ice`, `Tokyo Night`, `Aurora Neon`, `Cyber Sunset`, `Nordic Ice`, `Royal Velvet`, `Oceanic Teal`, and more) + Primary & Secondary Accent Pickers + Dual-Tone mode.
  - **24 Background Themes** (`None`, `Solid Obsidian`, `Minimal Frost`, `Topographic`, `Topographic Vivid`, `Circuit Board`, `Dot Matrix`, `Hexagon Tech`, `Hexagon Mosaic`, `Blueprint Grid`, `Cyber Mesh`, `Micro Mesh`, `Starfield`, `Diagonal Stripes`, `Diagonal Tech`, `Soft Mosaic`, `Prism Shards`, `Checkered`, `Halftone Dots`, `Halftone Fade`, `Arctic Wind`, `Aurora Dual`, `Horizon Glow`, `Custom Image`) with opacity, tile scale, and custom `rbxassetid://` support.
  - **6 Card Styles** (`Elevated Glass`, `Dual Border`, `Frosted Matte`, `Neon Rim`, `Compact Dark`, `Minimal Flat`) & **5 Tab Indicator Styles** (`Dual Pill`, `Glow Bar Only`, `Full Gradient`, `Soft Ghost`, `Neon Frame`).
  - **6 Corner Styles** (`Sharp`, `Technical`, `Sleek`, `Rounded`, `Smooth`, `Soft Pill`), **18 Font Families**, and **7 Window Size Presets**.
- **Button Hub (`Window:AddFloatingButton`)**:
  - **8 Shapes**: `Circle`, `Squircle`, `Rounded Square`, `Sharp Square`, `Diamond`, `Capsule`, `Pill Wide`, `Soft Badge`.
  - **7 Surface Styles**: `Glass Gradient`, `Dual Neon`, `Solid Accent`, `Minimal Outline`, `Frosted Matte`, `Neon Halo`, `Dark Emblem`.
  - **Optional Pill Badge Label** (`SetFloatingButtonLabel`), **16 Vector Presets** + custom icon ID, **8 Anchor Positions**, drag lock, opacity, border thickness, and **6 Button VFX Layers**.
- **Rich Notification Stack (`Library:Notify`)**:
  - **5 Styles**: `Glass Gradient`, `Modern Dual`, `Compact Pill`, `Neon Border`, `Minimal Solid`.
  - **5 Positions**: `Bottom Right`, `Top Right`, `Bottom Left`, `Top Left` (clears topbar floating button automatically), `Top Center`.
  - Configurable duration (`2–15s`), width (`250–440px`), max visible queue (`1–10`), wall-clock progress countdown unaffected by animation speed, pause-on-hover, interactive action buttons, and active-theme `info` coloring.
- **VFX & World Shaders**:
  - **8 UI VFX Presets**, **7 Toggleable UI VFX Layers**, **4 Animation Speeds** (`Instant`, `Snappy`, `Smooth`, `Cinematic`).
  - **16 Roblox Lighting Shader Moods** + **6 World Lighting Layers** (`Bloom Glow`, `Camera Depth Blur`, `Sun Rays`, `Color Vibrant`, `Depth Of Field`, `Atmospheric Haze`).
- **Multi-Pack Vector Icons**: Automatic Lucide, Phosphor (`phosphor-*`), Material, SF Symbols, custom asset URLs/IDs, and Roblox experience/item thumbnails.

---

## Core API Overview

### Window & Tabs

```lua
local Window = Library:CreateWindow{
	Title = "Dex UI",
	SubTitle = "Version " .. Library.Version,
	TabWidth = 152,
	Size = UDim2.fromOffset(640, 470),
	Resize = true,
	MinSize = Vector2.new(470, 360),
	Acrylic = true,
	Theme = "Dark",
	MinimizeKey = Enum.KeyCode.LeftControl
}

local Tab = Window:CreateTab{ Title = "Main", Icon = "home" }
local SubTab = Tab:AddSubTab{ Name = "Sub View", Icon = "layers" }
```

### Floating Button Hub

```lua
local HubButton = Window:AddFloatingButton{
	Name = "DexUIFloatingLauncher",
	Icon = "Lucide:layers",
	Size = 46,
	Position = UDim2.new(0, 108, 0, 14)
}

Library:SetFloatingButtonShape("Capsule")
Library:SetFloatingButtonStyle("Dual Neon")
Library:SetFloatingButtonLabel("Dex")
```

### Notifications

```lua
Library:Notify{
	Title = "Operation Complete",
	Content = "Profile saved and synchronized.",
	SubContent = "Click Dismiss or hover to pause timer",
	Type = "success", -- "info" | "success" | "warning" | "error"
	Style = "Glass Gradient",
	Duration = 5,
	Actions = {
		{ Title = "Confirm", Callback = function() end }
	}
}
```

### Runtime Customization Methods

```lua
Library:SetTheme("Ice")
Library:SetBackgroundTheme("Topographic")
Library:SetBackgroundImage("rbxassetid://123456789")
Library:SetCardStyle("Dual Border")
Library:SetTabIndicatorStyle("Glow Bar Only")
Library:ApplyVfxPreset("Balanced")
Library:SetShaderPreset("Crisp Studio")
Library:SetCornerStyle("Smooth")
Library:SetFont("Montserrat")
Library:SetWindowSizePreset("Compact")
Library:SetScrollbarsVisible(false)
```

---

## Addons

- **[`Addons/DexUI_Interface.lua`](./Addons/DexUI_Interface.lua)**: Populates the **Settings** tab with 5 organized subtabs (`Appearance`, `Button Hub`, `Effects`, `Layout`, `Configs`), managing config persistence (`SaveConfig`, `LoadConfig`, `DeleteConfig`, `Autoload`), in-memory snapshots, activity logging, and default restoration.
- **[`Addons/DexUI_BugReport.lua`](./Addons/DexUI_BugReport.lua)**: Captures executor support checks, theme/version info, and runtime console errors with one-click clipboard copy.

---

## License

Released under the [MIT License](./LICENSE).
