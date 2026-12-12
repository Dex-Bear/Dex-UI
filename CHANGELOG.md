# Changelog

All notable changes to **Dex UI** will be documented in this file.

## [1.0.0] - 2026-12-12

### Added
- **Core UI Library (`DexUI_Library.lua`)**:
  - Standalone Fluent-compatible UI library (`CreateWindow`, `CreateTab`, `CreateParagraph`, `CreateButton`, `CreateToggle`, `CreateSlider`, `CreateDropdown`, `CreateColorpicker`, `CreateKeybind`, `CreateInput`, `Dialog`, `Notify`, `Options`).
  - **Neutral Monochrome Default**: Ships with the Fluent-inspired neutral gray `Dark` palette and blank `None` backdrop (`Fluent Clean` VFX) out of the box.
  - **Full Appearance & Theme Engine**: 54 dual-tone curated palettes (including `Dark`, `Ice`, `Tokyo Night`, `Aurora Neon`, `Nordic Ice`, `Royal Velvet`, `Oceanic Teal`, and more), independent Primary/Secondary accent color pickers, and Dual-Tone gradient mode toggle.
  - **Backdrop & Surface Customization**: 24 Background Themes (`None`, `Solid Obsidian`, `Minimal Frost`, `Aurora Dual`, `Horizon Glow`, `Custom Image`, plus 18 seamless textures including verified Roblox Creator Store patterns), pattern opacity, tile scale, custom `rbxassetid://` background support, window opacity, Acrylic Blur, Liquid Glass, 6 Corner Styles, 6 Card Styles, and 5 Tab Indicator Styles.
  - **Floating Button Hub (`Window:AddFloatingButton`)**: 8 geometry shapes (`Circle`, `Squircle`, `Rounded Square`, `Sharp Square`, `Diamond`, `Capsule`, `Pill Wide`, `Soft Badge`), 7 visual styles, custom badge label (`SetFloatingButtonLabel`), 16 built-in vector icon presets + custom asset/ID input, draggable & lockable placement with 8 anchor presets, opacity/stroke controls, and 6 toggleable Button VFX layers.
  - **Notification System (`Library:Notify`)**: 5 visual styles (`Glass Gradient`, `Modern Dual`, `Compact Pill`, `Neon Border`, `Minimal Solid`), 5 screen anchor positions (`Bottom Right`, `Top Right`, `Bottom Left`, `Top Left` clearing the floating button, `Top Center`), configurable duration (`2–15s`), width (`250–440px`), max stacked count (`1–10`), event-driven toast queue, real-time wall-clock countdown progress bar with pause-on-hover, action buttons, and theme-matched `info` accent colors without left accent-bar clutter.
  - **Lightweight Runtime & Pixel Polish**: Trimmed ~4,900 lines of unused chat/Spotify/cloud/translator bloat, lazy-allocated ambient bokeh/spore/sheen layers on demand, disconnected idle VFX tickers and window-drag `RenderStepped` listeners at rest, skipped typography `DescendantAdded` hooks when using default `Figtree` (`0px` boost), fixed `TabIndicator` / `SubTabIndicator` / `ScrollingFrame` corner and 1px stroke clipping, and aligned `TextSizeOffset = 0` defaults.
  - **Effects & Roblox Lighting**: 8 UI VFX presets, 7 toggleable UI VFX layers, 4 animation speed profiles, 16 Roblox Lighting Shader Moods, and 6 World Lighting effects (`Bloom Glow`, `Camera Depth Blur`, `Sun Rays`, `Color Vibrant`, `Depth Of Field`, `Atmospheric Haze`).
  - **Extended Components**: `AddSubTab`, `AddInfoGrid`, `AddSystemInfoGrid`, `AddGameCard`, `AddStatus`, `AddProgress`, `AddRating`, `AddCardGrid`, `AddLoadout`, `AddConsole`, hidden edge-clean scrollbars (`ShowScrollbars = false`), Lucide, Phosphor, Material, and SF Symbols icon loading, plus `DexUI_Example.lua` showcase.
- **Interface Manager Addon (`Addons/DexUI_Interface.lua`)**:
  - 5-subtab settings builder (`Appearance`, `Button Hub`, `Effects`, `Layout`, `Configs`) with config save/load/delete/autoload, in-memory snapshots, session console log, and full Reset to Defaults (`Dark` + `None` + `Fluent Clean`).
- **Bug Report Addon (`Addons/DexUI_BugReport.lua`)**:
  - Diagnostics builder collecting executor capabilities, runtime metrics, and recent session error logs with clipboard formatting and console hook attachment.
