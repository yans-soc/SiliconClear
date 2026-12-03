# SiliconClear — Native SwiftUI/AppKit Design Specification

**Source of Truth:** `/Users/mymac/Downloads/stitch_modern_desktop_ui_redesign 2`  
**Runtime Technology:** 100% Native macOS SwiftUI + AppKit (`arm64` Mach-O, macOS 14.0+) — **No WebView, No Electron, No HTML Runtime**  
**Appearance Default:** Dark Mode (zero white flash on launch); Light Mode selectable live in Settings and persisted via `SettingsStore`.

---

## 1. Extracted Color Tokens (`DesignTokens.swift`)

### A. Surface, Text & Border Tokens (Semantic Dark / Light)

| Semantic Token | Dark Mode (Default) | Light Mode | HTML Reference Token |
| --- | --- | --- | --- |
| `shell` (window canvas) | `#0F1014` | `#FDF8FF` | `dark-shell` / `light-background` |
| `sidebar` (icon-rail & inset card) | `#131419` | `#F7F1FD` | `dark-sidebar` / `light-surface-container-low` |
| `card` (primary bento card) | `#18191F` | `#FFFFFF` | `dark-card` / `light-surface-container-lowest` |
| `cardElevated` (pills, tracks, hover) | `#21232C` | `#F1ECF8` | `dark-card-elevated` / `light-surface-container` |
| `border` (`1pt` stroke & dividers) | `#262832` | `#C9C4D6` | `dark-border` / `light-outline-variant` |
| `textPrimary` | `#F4F4F6` | `#1C1B23` | `dark-text` / `light-on-surface` |
| `textMuted` | `#9CA3AF` | `#474554` | `dark-text-muted` / `light-on-surface-variant` |
| `heroSurface` (focal card & primary pill) | `#FFFFFF` | `#18181B` | `hero-white` / `ink-black` |
| `onHeroSurface` | `#111217` | `#FFFFFF` | `on-hero-white` / `on-ink-black` |
| `heroMuted` | `#52525B` | `#C9C4D6` | `hero-white-muted` / `dark-on-surface-variant` |

### B. Brand, Accent, Chart & Signature Pastel Tokens

| Token | Hex | On-Color Hex | Usage |
| --- | --- | --- | --- |
| `accentBlue` | `#3B63E6` | `#FFFFFF` | Primary brand icon, Open UI CTA, focus rings, active theme ring |
| `chartBlue` | `#6388FF` | `#FFFFFF` | Pressure Timeline bar chart, Menu Bar footer action links |
| `pastelBlue` | `#7BA0FF` | `#0F172A` | Memory Used card header, Active RAM bar segment |
| `pastelPeach` | `#F59E7A` | `#1C100B` | Compressed RAM card header, Wired RAM bar segment, warning dot |
| `pastelYellow` | `#FDE073` | `#1C1908` | Swap Used card header, Compressed RAM bar segment |
| `pastelMint` | `#6EE7A0` | `#091E12` | Purgeable Cache card header, Purgeable RAM bar segment, live dot |

### C. Semantic Status Pill Tokens

| Status | Dark Mode (`bg` / `fg`) | Light Mode (`bg` / `fg`) |
| --- | --- | --- |
| Positive / Ready / Enabled / Safe | `#143325` / `#6EE7A0` | `#DCFCE7` / `#14532D` |
| Warning / Caution | `#38191E` / `#F59E7A` | `#FFEDD5` / `#7C2D12` |
| High / Danger / Locked / Quit | `#38191E` / `#FDA4AF` | `#FEE2E2` / `#7F1D1D` |
| Hero Safe Badge (on focal card) | `#DCFCE7` / `#14532D` | `#143325` / `#6EE7A0` |

---

## 2. Typography Tokens (`SCTypography`)

HTML references specify `Wix Madefor Display` (display/headline/title), `Instrument Sans` (body/label), and `Spline Sans Mono` (mono). Native macOS SwiftUI maps these to system **SF Pro Display / SF Pro Text / SF Mono** with exact point sizes, font weights, letter-spacing (`tracking`), and `.monospacedDigit()` (`tabular-nums`).

| Token | Size | Line Height | Tracking | Weight | Native Mapping |
| --- | --- | --- | --- | --- | --- |
| `displayLg` | `36 pt` | `42 pt` | `-0.75 pt` | Bold | `.system(size: 36, weight: .bold)` |
| `headlineLg` | `26 pt` | `32 pt` | `-0.40 pt` | Semibold | `.system(size: 26, weight: .semibold)` |
| `headlineMd` | `20 pt` | `26 pt` | `-0.25 pt` | Semibold | `.system(size: 20, weight: .semibold)` |
| `titleMd` | `16 pt` | `22 pt` | `-0.10 pt` | Semibold | `.system(size: 16, weight: .semibold)` |
| `bodyMd` | `14 pt` | `20 pt` | `0.00 pt` | Regular | `.system(size: 14, weight: .regular)` |
| `bodySm` | `13 pt` | `18 pt` | `0.00 pt` | Regular | `.system(size: 13, weight: .regular)` |
| `labelLg` | `14 pt` | `20 pt` | `0.00 pt` | Semibold | `.system(size: 14, weight: .semibold)` |
| `labelSm` | `12 pt` | `16 pt` | `+0.10 pt` | Medium | `.system(size: 12, weight: .medium)` |
| `monoSm` | `12 pt` | `16 pt` | `0.00 pt` | Regular | `.system(size: 12, weight: .regular, design: .monospaced)` |

---

## 3. Spacing, Radius & Motion Tokens

- **Spacing (`SCSpacing`):** `gutterXs = 4`, `gutterSm = 8`, `gutterMd = 16`, `gutterLg = 24`, `gutterXl = 32`, `section = 40`, `pageMargin = 24`.
- **Border Radius (`SCRadius`):** `sm = 6`, `regular = 10`, `md = 12`, `lg = 16`, `xl = 24`, `full = 9999` (`Capsule`).
- **Motion:** state-change `0.12s` `.easeOut`, surface-enter `0.22s` `.timingCurve(0.2, 0, 0, 1)`, surface-exit `0.15s` `.timingCurve(0.3, 0, 1, 1)`.

---

## 4. Layout & Surface Specifications

1. **Dashboard Shell:** `16pt` outer padding on `shell` background, `16pt` horizontal gap between:
   - **Slim Icon-Rail Sidebar (`80pt` width, `24pt` radius, `sidebar` fill, `1pt` border):** Top `40×40` circular brand icon, centered vertical rail of `44×44` circular navigation buttons (active button uses `heroSurface` circle with `onHeroSurface` icon), bottom `44×44` circular Quit button.
   - **Main Workspace:** Top Utility Bar (pill search input `280–320pt` + hardware spec subtitle + circular Settings, Dark/Light appearance toggle, Notifications indicator dot, and `SC` badge) + Page Header + Bento Content Grid + compact bottom Status Banner when active.
2. **RAM & Pressure (`ram_pressure/code.html`):**
   - 4 Pastel-Topped Status Cards (`Memory Used`, `Compressed RAM`, `Swap Used`, `Purgeable Cache`).
   - Middle Bento Row (`1.05fr : 1.15fr`): Left 2 cards (`Purge Inactive RAM` focal hero card + `System & Wired` card) + Right `Pressure Timeline` 8-bar Periwinkle (`#6388FF`) chart fed by live rolling telemetry history.
   - Bottom `Top Processes` 5-column Bento table (`PROCESS`, `PID`, `SUBSYSTEM`, `MEMORY`, `ACTION`) with `Show Overlay` & `+ Purge RAM` header pills.
3. **Settings & Features (`settings_features/code.html`):**
   - Top Bento Row (`1.05fr : 1.15fr`): Left 2×2 KPI Grid (`Active Theme` focal card, `Auto-Scan Scope`, `Floating Overlay`, `LaunchAgent`) + Right `Appearance & Themes` card (Dark/Light mode switcher + 10-theme 5×2 gradient preset grid).
   - Bottom `Auto-Scan Categories & Guardrails` 2-column checkbox/pill card + Automation Schedule, Overlay Controls, and Clean Install/Uninstall Bento cards.
4. **Floating Status Overlay (`floating_status_overlay/code.html`):** `440pt` wide, `24pt` radius, `card` fill, `1pt` border, `16pt` padding, `8pt` vertical gap; status dot + `SiliconClear` + pressure pill + `% RAM` + Pin/Expand/Close circular `28×28` buttons; `10pt` 4-segment pastel bar; Free/Swap telemetry row; 3 quick-action pills (`Purge RAM`, `Clear X`, `Open UI`).
5. **Menu Bar Popover (`menu_bar_popover/code.html`):** `380pt` wide, `24pt` radius, `card` fill, `1pt` border, `16pt` padding, `16pt` vertical gap; App header (`36×36` accent icon + chip/RAM + pressure pill); inset `RAM & Memory Pressure` card (`16pt` radius, `sidebar` fill, 4-segment bar, 2×2 legend, Swap + Purge RAM footer); inset `Cache & Junk` card (safe/total summary + `Auto Scan` & `+ Clear Safe` pills); `Top RAM Processes` top-3 list + scan status; footer bar (`Open Dashboard`, `Overlay`, `Quit`).
6. **Cleaner & Scan, Storage Analyzer, and Cleaning History:** Built with the identical Bento shell, 4 pastel-topped / focal KPI cards, pill filter controls, and clean Bento data tables while preserving 100% of existing backend actions, confirmation alerts, and Dry Run sheet.
