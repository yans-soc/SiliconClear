# SiliconClear CLI Reference

In addition to the native macOS Dashboard, Menu Bar, and Floating Overlay, the `SiliconClear` binary supports headless CLI flags for terminal inspection, dry-run auditing, and automated safe cleanup.

## Binary Path

If installed via `./scripts/install_app.sh`:

```bash
/Applications/SiliconClear.app/Contents/MacOS/SiliconClear
```

Optional shell alias (`~/.zshrc`):

```zsh
alias siliconclear="/Applications/SiliconClear.app/Contents/MacOS/SiliconClear"
```

## Commands

| Command | Description |
| :--- | :--- |
| `SiliconClear` | Launch the native macOS Menu Bar & Dashboard UI. |
| `SiliconClear --help` / `-h` | Print CLI usage summary. |
| `SiliconClear --status` | Print live Apple Silicon chip info, Unified Memory usage, Memory Pressure, Swap, and APFS disk capacity. |
| `SiliconClear --scan` | Scan user-owned cache/log/temp/dev-cache locations and classify items by safety tier (read-only, no deletion). |
| `SiliconClear --clean-safe` | Clean only `.safe` (auto-clear eligible) items while preserving `.review` items and active cooldown files. |
| `SiliconClear --clean-safe --dry-run` | Simulate `--clean-safe` and report reclaimable space without deleting any files. |

## Examples

### Check Live System Telemetry

```bash
/Applications/SiliconClear.app/Contents/MacOS/SiliconClear --status
```

### Run a Read-Only Scan

```bash
/Applications/SiliconClear.app/Contents/MacOS/SiliconClear --scan
```

### Preview Safe Cleanup (Dry Run)

```bash
/Applications/SiliconClear.app/Contents/MacOS/SiliconClear --clean-safe --dry-run
```

### Execute Safe Cleanup

```bash
/Applications/SiliconClear.app/Contents/MacOS/SiliconClear --clean-safe
```

## Safety Guarantees

Headless CLI runs enforce the exact same `SafetyGuard` invariants as the GUI:

- Only user-owned cache, log, temp, trash, and developer-cache directories are targeted.
- `.review` tier items (e.g., Downloads, Xcode Archives, DeviceSupport) and recently modified files within the cooldown window are never auto-deleted.
- Symlinks are resolved and verified for canonical containment before any deletion (`lstat` non-symlink check).
- Protected paths (Keychains, `.ssh`, `.gnupg`, browser cookies/sessions, `/System`) are strictly excluded.
