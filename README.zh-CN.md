# SpaceAspire

<p align="center"><img src="docs/icon.png" width="112" alt="SpaceAspire 图标"></p>

[English](README.md) | **中文**

![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white) ![macOS](https://img.shields.io/badge/macOS-native-black?logo=apple&logoColor=white) ![MIT](https://img.shields.io/badge/License-MIT-green)

> Vibe Coding而成（DeepSeek V4.1 Flash 1017 / OpenCode）

原生 macOS 磁盘空间可视化工具。用树形平铺面积图展示磁盘占用，扫描时实时更新，帮你快速定位大目录、应用数据和遗留缓存。

> **名称说明：** SpaceAspire = **Space** + **aspire**。aspire 意为“渴望、立志”，但词源来自拉丁语 *aspirare*（吸入），保留了“吸气”的意象。当前版本只查看空间，不清理文件。

![SpaceAspire 预览](docs/preview.png)

## 功能

- 树形平铺面积图，点击色块直接进入目录并重新平铺。
- 递归显示文件夹内部子项，支持九种配色方案；macOS 26+ 设置窗口使用原生 Liquid Glass 标签栏。
- 为任意文件或文件夹添加颜色标记、备注和置顶。
- 右键忽略文件夹：保留真实大小，但缩小显示，不再挤压其他内容。
- 自定义包含/排除分组，支持路径通配符、Bundle ID、分组引用和任意/全部逻辑。
- 每个分组可单独覆盖显示设置，也可逐项继承软件设置。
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
