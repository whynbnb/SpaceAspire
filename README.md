# SpaceAspire

<p align="center"><img src="docs/icon.png" width="112" alt="SpaceAspire icon"></p>

**English** | [中文](README.zh-CN.md)

![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white) ![macOS](https://img.shields.io/badge/macOS-native-black?logo=apple&logoColor=white) ![MIT](https://img.shields.io/badge/License-MIT-green)

> Built with Vibe Coding (DeepSeek V4.1 Flash 1017 / OpenCode)

A native macOS disk space visualizer. SpaceAspire turns your disk into a treemap, streams results while scanning, and helps you find large folders, app data, and forgotten caches.

> **About the name:** SpaceAspire = **Space** + **aspire**. *Aspire* means to long for or aim high, but it comes from Latin *aspirare* ("to breathe in"), keeping the vacuum imagery. This version only visualizes disk usage and does not clean files.

![SpaceAspire preview](docs/preview.png)

## Features

- Squarified treemap with click-to-drill navigation and live scanning.
- Recursive folder tiles, nine color palettes, and Liquid Glass settings on macOS 26+.
- Color marks, notes, and pinned entries for any file or folder.
- Ignore folders without losing their real size.
- Custom include/exclude rule groups with wildcards, Bundle ID matching, and group references.
- Per-group display overrides that can inherit app settings.
- Cache-first launch with APFS incremental refresh.
- Chinese and English interface; light, dark, or system appearance.

## Requirements

- macOS 15.0 or later
- Apple Silicon (arm64)
- Xcode 16 or later / Swift 6

## Build

```bash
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

The app is written to `build/Build/Products/Release/SpaceAspire.app`.

## Documentation

- [Full feature guide](docs/features.md)
- [Development notes and data locations](docs/development.md)
- [中文 README](README.zh-CN.md)
- [中文完整功能说明](docs/features.zh-CN.md)

## License

MIT. See [LICENSE](LICENSE).

Source: https://github.com/whynbnb/SpaceAspire
