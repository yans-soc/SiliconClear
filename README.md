<img width="60" height="60" alt="Silicon Clear Logo" src="https://github.com/user-attachments/assets/ab6948cc-2fcb-4add-b10e-58f3dbb0c166" />

# SiliconClear

![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B-0F1014?style=flat-square&logo=apple)
![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20(arm64)-3B63E6?style=flat-square)
![Swift](https://img.shields.io/badge/Swift-6.0%20Native%20SwiftUI%2FAppKit-F05138?style=flat-square&logo=swift)
![WebView](https://img.shields.io/badge/WebView-None%20(100%25%20Native)-16A34A?style=flat-square)
[![License: GPL v3](https://img.shields.io/badge/license-GPLv3-0EA5E9?style=flat-square)](LICENSE)

**Native Swift 6** utility built for **Apple Silicon** to inspect APFS storage, track Darwin/Mac VM telemetry, and safely clean caches without Electron or WebView bloat.

---

## UI Showcase

SiliconClear defaults to **Dark Mode** and supports instant **Light Mode** switching with 10 synchronized accent themes across the Dashboard, Menu Bar Popover, and Floating Overlay.

| Dark Mode | Light Mode |
| :---: | :---: |
| ![RAM & Pressure — Dark](docs/screenshots/dark-01-ram-pressure.jpg) | ![RAM & Pressure — Light](docs/screenshots/light-01-ram-pressure.jpg) |
| **RAM & Memory Pressure** | **RAM & Memory Pressure** |
| ![Auto Scan & Cleaner — Dark](docs/screenshots/dark-03-cleaner.jpg) | ![Auto Scan & Cleaner — Light](docs/screenshots/light-03-cleaner.jpg) |
| **Auto Scan & Cleaner** | **Auto Scan & Cleaner** |
| ![Storage Analyzer — Dark](docs/screenshots/dark-04-storage.jpg) | ![Storage Analyzer — Light](docs/screenshots/light-04-storage.jpg) |
| **Storage & Large Files** | **Storage & Large Files** |
| ![Settings & Features — Dark](docs/screenshots/dark-02-settings-features.jpg) | ![Settings & Features — Light](docs/screenshots/light-02-settings-features.jpg) |
| **Settings & Features (10 Themes)** | **Settings & Features (10 Themes)** |

<details>
<summary><strong>More Views: Cleaning History, Floating Overlay & Menu Bar Popover</strong></summary>

<br>

| Dark Mode | Light Mode |
| :---: | :---: |
| ![Cleaning History — Dark](docs/screenshots/dark-05-history.jpg) | ![Cleaning History — Light](docs/screenshots/light-05-history.jpg) |
| **Cleaning History** | **Cleaning History** |
| ![Floating Overlay — Dark](docs/screenshots/dark-06-floating-overlay.jpg) | ![Floating Overlay — Light](docs/screenshots/light-06-floating-overlay.jpg) |
| **Floating Status Overlay** | **Floating Status Overlay** |
| ![Menu Bar Popover — Dark](docs/screenshots/dark-07-menubar-popover.jpg) | ![Menu Bar Popover — Light](docs/screenshots/light-07-menubar-popover.jpg) |
| **Menu Bar Popover** | **Menu Bar Popover** |

</details>

---

## Requirements

- **Hardware:** Apple Silicon Mac (`arm64`)
- **OS:** macOS 14.0 (Sonoma) or newer
- **Toolchain (build from source):** Swift 6.0+ / Xcode Command Line Tools (`xcode-select --install`)

---

## Quick Start (Build & Install)

```bash
# 1. Clone repository
git clone https://github.com/yans-soc/SiliconClear.git
cd SiliconClear

# 2. Build & clean install to /Applications
./scripts/install_app.sh

# 3. Launch SiliconClear
open /Applications/SiliconClear.app
```

### Update / Reinstall

If you have already cloned the repository:

```bash
cd SiliconClear
git pull origin main
pkill -x SiliconClear 2>/dev/null || true
./scripts/install_app.sh
open /Applications/SiliconClear.app
```

> **Note:** `./scripts/install_app.sh` builds the arm64 Release bundle (`./scripts/build_app.sh`), stops any running instance, unloads the previous `LaunchAgent` if present, and asks for confirmation before replacing an older `/Applications/SiliconClear.app`.

---

## Usage

### 1. Desktop GUI, Menu Bar & Floating Overlay

Launch `/Applications/SiliconClear.app` to access:
- **Auto Scan & Cleaner** — Classifies caches into `Safe`, `Active App`, and `Review` tiers, with **Dry Run** simulation before deleting.
- **Storage Analyzer** — APFS volume metrics and Large Files finder (`>= 100 MB`, review-only).
- **RAM & Pressure** — Live Mach VM counters (`Active`, `Wired`, `Compressed`, `Purgeable`), Swap monitoring, live Pressure Timeline chart, and Top Memory Processes.
- **Settings & Features** — Instant **Dark Mode / Light Mode** switcher (persisted, zero white flash), 10 accent presets, Floating Overlay pinning/corner anchor, `LaunchAgent` login auto-start, and Clean Reinstall/Uninstall.
- **Menu Bar Popover & Floating Overlay** — Always-accessible telemetry and quick actions synchronized in real time.

### 2. Headless CLI Mode

Run directly from Terminal or automation scripts (see full reference in [docs/CLI.md](docs/CLI.md)):

```bash
BIN="/Applications/SiliconClear.app/Contents/MacOS/SiliconClear"

# Print live Apple Silicon RAM, Memory Pressure, Swap & APFS Disk stats
"$BIN" --status

# Scan junk & classify safety tiers (read-only, no deletion)
"$BIN" --scan

# Simulate safe cleanup without modifying any files
"$BIN" --clean-safe --dry-run

# Execute cleanup on Safe (auto-clear eligible) items only
"$BIN" --clean-safe

# Show CLI help
"$BIN" --help
```

---

## Development & Verification

```bash
# Run Swift debug build
swift build

# Run full automated test suite (safety, TOCTOU, memory fixtures 8 GB–512 GB, persistence)
swift test

# Run 8-hour stability soak monitor against dist/SiliconClear.app
./scripts/soak_monitor.sh 8 60

# Verify Mach-O arm64 binary, minOS 14.0 & code signature
file dist/SiliconClear.app/Contents/MacOS/SiliconClear
otool -l dist/SiliconClear.app/Contents/MacOS/SiliconClear | grep -A 6 LC_BUILD_VERSION
codesign --verify --deep --strict -vv dist/SiliconClear.app
```

---

## Safety & Privacy Invariants

- **Allowlist-only deletion:** Only operates within user-owned cache, log, temp, trash, and dev-cache directories.
- **Anti-TOCTOU protection:** Resolves canonical paths (`resolvingSymlinksInPath()`), rejects symlinks (`lstat`), verifies UID ownership, and blocks cross-mount-point targets before every removal.
- **Never touched:** `/System`, `/usr`, Keychains, `.ssh`, `.gnupg`, browser `Cookies`, `Login Data`, `Bookmarks`, `Preferences`, and iCloud system caches.
- **Transparent Memory Relief:** Non-root relief only advises SiliconClear's own process allocator (`malloc_zone_pressure_relief`); `/usr/sbin/purge` requires explicit Administrator / Touch ID authorization and flushes inactive disk buffers without touching other apps' active RAM.

---

## Documentation

- [CLI Reference](docs/CLI.md) — Headless commands, examples, and safety guarantees.
- [Compatibility & QA Report](docs/COMPATIBILITY_REPORT.md) — Apple Silicon (M1–M4) matrix, memory fixtures (8 GB–512 GB), and 8-hour soak results.

---

## Uninstall

Either click **Uninstall** inside **Settings & Features → Installation & Clean Reinstall**, or run:

```bash
pkill -x SiliconClear 2>/dev/null || true
launchctl bootout "gui/$(id -u)/com.siliconclear.app" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.siliconclear.app.plist"
rm -rf "$HOME/Applications/SiliconClear.app"
sudo rm -rf "/Applications/SiliconClear.app"
sudo pkgutil --forget com.siliconclear.app.pkg 2>/dev/null || true
```

---

## License

**SiliconClear** is open-source software licensed under the **GNU General Public License v3.0 (GPL-3.0)**.

Copyright © 2026 [yans-soc](https://github.com/yans-soc). You are free to use, study, modify, and redistribute this software under the terms of the GPL-3.0, provided that any derivative works or redistributed versions remain open-source under the same license. See the [LICENSE](LICENSE) file for the full text.
