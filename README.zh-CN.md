# SpaceAspire

<p align="center"><img src="docs/icon.png" width="112" alt="SpaceAspire 图标"></p>

[English](README.md) | **中文**

![Version](https://img.shields.io/badge/version-1.1-blue) ![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white) ![macOS](https://img.shields.io/badge/macOS-native-black?logo=apple&logoColor=white) ![MIT](https://img.shields.io/badge/License-MIT-green)

> Vibe Coding而成（DeepSeek V4.1 Flash 1017 / OpenCode）

原生 macOS 磁盘空间可视化工具。用树形平铺面积图展示磁盘占用，扫描时实时更新，帮你快速定位大目录、应用数据和遗留缓存。

> **名称说明：** SpaceAspire = **Space** + **aspire**。aspire 意为“渴望、立志”，但词源来自拉丁语 *aspirare*（吸入），保留了“吸气”的意象。SpaceAspire 只查看空间，不会自动清理文件；只有你明确选择移到废纸篓或永久删除时才会执行删除。

![SpaceAspire 预览](docs/preview.png)

## 功能

- 树形平铺面积图实时扫描更新；单击色块查看信息，双击目录进入或双击文件打开。
- 递归显示文件夹内部子项，支持九种配色方案；macOS 26+ 设置窗口使用原生 Liquid Glass 标签栏。
- 右侧信息栏显示大小、项数、文件数、创建时间和更新时间；标记与备注编辑器默认折叠。
- 可在信息栏或右键菜单中移到废纸篓或永久删除；废纸篓确认可在设置中关闭。
- “隐藏前 N”支持 −5 / +5 / 重置，每个目录在本次启动内记住自己的数量。
- 小于 64 KB 的文件合并为一个“小文件”色块；标准目录使用 Finder 风格的本地化名称。
- 为任意文件或文件夹添加颜色标记、备注，并将文件夹固定到侧边栏；提供可搜索的标记窗口。
- 右键忽略文件夹：保留真实大小，但缩小显示。
- 自定义包含/排除分组，支持路径通配符、Bundle ID、分组引用和任意/全部逻辑。
- 每个分组可单独覆盖显示设置，也可逐项继承软件设置。
- 设置 → 侧边栏可管理固定目录，并可整体隐藏“应用数据”或“自定义分组”；缺失的侧边栏位置仍可选择。
- 启动时先显示缓存，APFS 上支持增量刷新。
- 中英文界面，跟随系统/浅色/深色主题。

## 系统要求

- macOS 15.0 或更高版本
- Apple Silicon（arm64）
- Xcode 16 或更高版本 / Swift 6

## 构建

```bash
xcodegen generate
open SpaceAspire.xcodeproj
```

命令行构建：

```bash
xcodebuild -project SpaceAspire.xcodeproj \
  -scheme SpaceAspire \
  -destination 'platform=macOS,arch=arm64' \
  -configuration Release \
  -derivedDataPath build \
  build
```

产物位于 `build/Build/Products/Release/SpaceAspire.app`。

## 文档

- [完整功能说明](docs/features.zh-CN.md)
- [English feature guide](docs/features.md)
- [开发说明与数据位置](docs/development.md)

## 许可证

MIT，详见 [LICENSE](LICENSE)。

开源地址：https://github.com/whynbnb/SpaceAspire
