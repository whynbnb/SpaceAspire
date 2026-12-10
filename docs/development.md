# Development

## Requirements

- macOS 15.0 or later
- Apple Silicon (arm64)
- Xcode 16 or later with Swift 6
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build

```bash
cd SpaceAspire
xcodegen generate
open SpaceAspire.xcodeproj
```

Command-line build:

```bash
xcodebuild -project SpaceAspire.xcodeproj \
  -scheme SpaceAspire \
  -destination 'platform=macOS,arch=arm64' \
  -configuration Release \
  -derivedDataPath build \
  build
```

The app is produced at `build/Build/Products/Release/SpaceAspire.app`. The project uses Swift 6 language mode with complete concurrency checking and builds only for arm64.

To regenerate the app icon set after replacing `icon-source.png`:

```bash
swift tools/import_icon.swift icon-source.png
```

## Project Layout

```
SpaceAspire/
├── project.yml                  # XcodeGen project definition
├── SpaceAspire/
│   ├── SpaceAspireApp.swift
│   ├── Models/                  # scanning, cache, rules, marks, navigation
│   ├── Views/                   # SwiftUI interface
│   ├── Support/                 # settings, themes, palettes, path helpers
│   └── Resources/Assets.xcassets
├── docs/                        # screenshots and documentation
├── tools/import_icon.swift      # generates the app icon set from a source image
└── LICENSE
```

## Data Locations

| Content | Location |
| --- | --- |
| Marks and notes | `~/Library/Application Support/SpaceAspire/marks.json` |
| Scan exclusions | `UserDefaults`: `skipProtectedPaths`, `skipSensitivePaths`, `customExcludedPaths` |
| Interface language | `UserDefaults`: `appLanguage` (`system` / `chinese` / `english`) |
| Theme | `UserDefaults`: `appTheme` (`system` / `light` / `dark`) |
| Live tiles | `UserDefaults`: `liveTreemap` |
| Recursive display | `UserDefaults`: `recursiveTreemap` |
| Per-group display overrides | `scanRuleGroups[].display` (empty values inherit) |
| Palette | `UserDefaults`: `treemapPalette` |
| Ignored display switch | `UserDefaults`: `showIgnoredFolders` |
| Ignored folders | `UserDefaults`: `ignoredFolderPaths` |
| Preview mode | `UserDefaults`: `useSystemPreview` |
| Cache settings | `UserDefaults`: `cacheEnabled`, `cacheLifetime` |
| Scan snapshots | `~/Library/Caches/me.whynbnb.SpaceAspire/treemap/*.svc` (newest kept; older files beyond 24 snapshots or 512 MB are pruned) |
| Window frame and pane widths | `UserDefaults`: `SpaceAspireWindowFrame`, `sidebarWidth`, `inspectorWidth` |

`marks.json` is plain JSON and can be backed up or moved directly.

## Scanning Notes

- Sizes use allocated size (`totalFileAllocatedSize`).
- Symbolic links are skipped to avoid cycles and double counting. When scanning `/`, duplicate volume paths such as `/System/Volumes`, `/Volumes`, and the hidden `/.nofollow` root mirror are skipped.
- Direct children of the scan root are scanned concurrently; each subtree is then traversed synchronously to avoid per-file task overhead.
- Scan requests choose a cache policy. `showSnapshot` displays the stored snapshot and refreshes in the background; `baselineOnly` keeps the current tree and reuses the in-memory raw tree plus checkpoint, falling back to a decoded snapshot only when no usable baseline exists. Launch, navigation and rule-group switches use the former; refresh-after-delete, `⌘R` and settings refreshes use the latter.
- A completed scan stores a checkpoint tied to the volume's FSEvents journal. Deleting an item marks its relative path dirty so the parent is rebuilt without walking unaffected cached branches; when a cached tree exists, the same dirty path avoids a full walk even without a journal cursor.
- Cache identity is a hash of the root, exclusions and rule matching rules. Rule matching is serialized with sorted JSON keys so the identity is stable across processes; display-only settings are deliberately excluded.
- Files smaller than 64 KB are grouped into one “Small files” tile with a document icon; their bytes still count toward the parent folder size.
- Up to 160 tiles are drawn per level. Recursive drawing is limited to four levels and a bounded nested-tile budget.
- App Sandbox is disabled so the scanner can read user directories. TCC may still ask for Desktop, Documents, or Downloads access. Full Disk Access can be granted in System Settings for system locations.
- Scanning is read-only. The app only deletes items you explicitly choose to move to the Trash or delete permanently.

## Release

- Version is defined by `MARKETING_VERSION` in `project.yml`
- Bundle ID: `me.whynbnb.SpaceAspire`
- License: MIT
