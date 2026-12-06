# SpaceAspire

[English](../README.md) | [中文 README](../README.zh-CN.md) | **详细说明**

![SpaceAspire 预览](preview.png)

SpaceAspire 是一个原生 macOS 磁盘空间可视化工具：用树形平铺面积图（treemap）展示磁盘占用，并可为任意目录（尤其是软件数据目录）添加颜色标记、备注和置顶。

- Bundle ID：`me.whynbnb.SpaceAspire`
- 最低系统：macOS 15.0
- 仅支持 Apple Silicon（arm64）Mac
- 技术栈：Swift 6 / SwiftUI / AppKit，无第三方依赖
- 开源地址：https://github.com/whynbnb/SpaceAspire
- 许可证：MIT

## 功能

### 1. 磁盘树形平铺面积图

- 使用 squarified treemap 算法按文件/目录大小铺满窗口，面积越大占用越大。
- 应用包及标准目录显示 macOS Finder 中看到的本地化名称（如 `剪映专业版.app`、`Downloads` → “下载”），悬浮详情中显示实际文件系统名称。
- 单击任意目录或文件色块只会选中并在右侧查看信息，不会改变当前层级；双击目录进入并重新平铺，双击文件用系统默认应用打开。
- 右侧信息栏可直接为选中项添加标记和备注，并可进入文件夹、回到扫描根目录、在 Finder 中显示、以该目录重新扫描、固定到侧边栏、移到废纸篓、永久删除或复制路径。删除按钮为红色，永久删除需要二次确认且无法恢复。
- 右键任意色块可快速：打开/进入平铺、快速预览、在 Finder 中显示、复制路径、以该目录重新扫描、移到废纸篓或永久删除。永久删除同样需要二次确认。
- 设置中可选择预览方式：默认“应用内只读预览”用于 `.app`，避免系统 Quick Look 的编辑动作触发 macOS 的“阻止修改 App”提示；开启“使用系统 Quick Look 预览”后对所有项目使用系统预览。
- 已补全 Apple Music / 照片的用途说明，并扩大媒体库相关路径的默认排除范围；若开启系统预览，macOS 仍可能在预览媒体文件时自行弹出授权，此时可关闭该开关改回应用内预览。
- 中间列顶部为细窄面包屑栏，右侧详情栏从顶部到底部独立显示，互不占用。
- 窗口工具栏使用独立背景，左侧栏与内容区都从工具栏下方开始；面包屑栏使用内容区背景，与窗口工具栏分层。
- 悬停显示完整路径、大小、子项数量。
- 侧边栏可快速扫描：主目录、应用程序、用户资源库、整个磁盘，或自选目录。“扫描”标题右侧有两个小按钮：临时打开文件夹（不加入侧边栏）和添加到左侧栏（固定为常用目录）。常用目录只支持取消固定，并直接使用软件当前的显示设置。
- 扫描过程实时显示文件数、已扫描字节，可随时取消；⌘R 重新扫描。
- 面包屑栏提供“隐藏前 5”勾选框：隐藏当前层最大的 5 项，方便查看较小的文件；此选项不会记忆，下次启动自动关闭。
- 设置中可开启“扫描时动态显示色块”（默认开启）：已完成的目录会在扫描过程中逐步出现；期间可随时点击、进入目录、快速预览或在 Finder 中打开，这些操作不会中断扫描。
- 设置 → 显示中可关闭“启用动画”（默认开启）：关闭后扫描过程中的色块更新、侧栏切换等界面过渡立即完成，不再播放动画。
- 设置中可开启“递归显示子项”（默认开启）：文件夹色块内部会继续绘制子文件夹和文件，最多递归 4 层，并受色块尺寸与总量限制；文件夹顶部显示名称、大小和标记状态，子项不会再遮挡文件夹自身信息。关闭后每个色块只显示当前层级。自定义分组可在独立的“显示设置”中覆盖或继承此全局选项。
- 设置中提供九种配色方案：默认的“同系分层”让子项沿用父文件夹色相并逐层变暗，递归展开时最清晰；“彩虹”为每项独立配色；“柔和”使用低饱和柔和色；“单色”使用中性明暗层次；另有“暖阳”“冷调”“日落”“霓虹”“大地”五种风格化配色。
- 设置窗口使用系统原生标签栏（通用 / 侧边栏 / 显示 / 缓存 / 扫描 / 排除），在支持 Liquid Glass 的系统上自动呈现玻璃选中效果；“通用”只保留语言与外观。
- 动态显示会先呈现每个顶层目录的真实自身大小，并在扫描时按每个已读文件实时累加，大目录会立即出现并持续增长；完成后平滑替换为完整子树大小。

### 2. 标记与备注

- 为任意文件或文件夹设置标记颜色（红/橙/黄/绿/蓝/紫/灰）、显示名称和备注。
- 色块左上角的小圆点表示标记状态：**实心圆点**表示该项自身已标记，颜色就是标记颜色；**空心圆点**表示该文件夹内部存在标记项，颜色取最近更新的内部标记。
- 悬浮色块时，提示框会显示该项的直接标记（名称与备注），或内含标记的数量与名称。
- 右上角“更多 → 标记”（⌘B）打开独立的标记列表窗口，支持搜索、跳转和移除标记；左侧栏不再显示标记列表。
- 支持“在标记列表中置顶”；标记列表按置顶 + 更新时间排序。
- 设置 → 侧边栏可管理“常用目录”：添加或取消固定；也可整体关闭“应用数据”分组，或单独隐藏其中某个入口（`Application Support`、`Containers`、`Group Containers`、`Caches`、`Preferences`、`Saved Application State`、`Logs`）；“自定义分组”同样可以整体关闭而不删除已有规则组。
- 侧边栏内置常用软件数据目录入口：`Application Support`、`Containers`、`Group Containers`、`Caches`、`Preferences`、`Saved Application State`、`Logs`。当前扫描结果已包含该目录时直接跳转；否则会自动切换为扫描该目录，规则视图下也能正常使用。目录不存在时仍可选中，主界面会显示“目录不存在”，不会继续显示上一个目录的内容；顶部保留路径面包屑，可点击已存在的上一级返回，工具栏返回按钮也可回到上一层。
- 右键文件夹可将其标记为“忽略”：忽略项仍保留真实大小，但默认只占很小一块面积，不再按实际大小挤压其他内容；右键可随时取消忽略。
- 面包屑栏最右侧的“忽略”勾选框默认开启；关闭后，已忽略的文件夹会恢复按实际大小显示，忽略标记仍会保留。
- 路径不存在时标记仍然保留（适合记录已卸载应用的残留目录），并在标记列表中显示警告。
- 支持在 Finder 中显示、复制路径、直接以该目录为根扫描。
- 标记自动保存为 JSON，重启后恢复。

### 3. 扫描排除与授权控制

- 设置（⌘,）中默认开启“排除受保护目录”和“不访问敏感路径”。
- 排除规则在任何属性读取之前生效；目录列举不预取子项属性，因此不会触碰受保护的媒体目录。
- 受保护目录包括桌面、文稿、下载、iCloud Drive 与外置卷，默认不访问，避免 macOS 反复弹出授权提示。
- 音乐、照片图库及其 Apple 媒体容器目录也在默认排除范围内，扫描时不会触发 Apple Music / 照片授权；带 `com.apple.Music` / `com.apple.Photos` 等标识的目录按前缀自动排除。
- 敏感路径包括 `/System`、`/private`、`/Library` 等系统目录，默认跳过。
- 可自定义排除目录，支持直接输入路径或选择文件夹。
- 侧边栏“自定义分组”可添加规则组：每组可选择包含或排除。编辑器以“路径”为主，可直接选择一个或多个绝对路径（文件夹、文件或 `.app` 包），新分组默认使用包含；路径支持 `*`、`**`、`?` 通配符。
- 逻辑匹配为低频选项，收纳在可折叠的“高级匹配逻辑”中：按“任一/全部”组合名称、Bundle ID 通配符或其他规则组引用，并支持单条件取反和整组取反。选择规则组时从磁盘根开始按规则裁剪；包含规则保留匹配目录及其内容。
- 包含规则可设置“平铺层级”：保留原始层级，或平铺到匹配项。默认“应用”规则使用平铺，顶层直接显示所有 `.app` 的大小，而不是 Applications、Users 等父目录。开启平铺时，扫描过程中已完成分支的匹配项会逐步出现，不需要等全盘扫描结束。
- 每个自定义分组都有独立的“显示设置”窗口（也可从“更多”菜单打开），可分别设置配色方案、递归显示子项、扫描时动态显示色块和使用系统 Quick Look 预览；每项都可选择“继承软件设置”后实时跟随设置 → 显示，或单独覆盖，仅在该分组被选中时生效。开启“平铺到匹配项”的新分组默认关闭递归，其他新分组默认继承全局设置。
- “临时扫描（包含敏感路径）”只影响本次扫描，不会修改设置。
- 修改设置后点击“应用并重新扫描”即可生效。

### 4. 扫描缓存

- 扫描完成后保存快照；取消或失败的扫描不会写入缓存。
- 下次**启动**时先显示缓存结果，再在后台更新。本地 APFS 目录可利用 FSEvents 变更记录重扫受影响的目录、复用未变化的分支。确认没有变化时直接复用缓存；记录不可用或缓存过期时回退到全量扫描。
- 旧版缓存仍可显示；升级后第一次全量扫描完成才会建立增量所需的变更记录位置。距离上次全量扫描超过一天会重新校验整棵树。手动重新扫描（⌘R）和切换目录始终全量扫描。
- 开启动态显示时，色块会从缓存布局开始分批更新，未扫完的目录仍可浏览缓存内容。
- 缓存按扫描根目录 + 排除规则分别存放；规则变化后不会误用旧缓存。
- 缓存目录有上限：始终保留最新快照，超过 24 个文件或 512 MB 后淘汰最旧的快照；写入会串行合并，连续重新扫描不会同时保留多棵树。
- 使用紧凑二进制格式，子节点只存文件名，解码时从缓存根目录重建完整路径；`/Applications` 的完整树约 2 MB，加载约 0.2 秒。
- 设置（⌘,）的“缓存”中可开关缓存、选择有效期（永不过期 / 1 小时 / 6 小时 / 1 天 / 7 天，默认 1 天）并查看、清理缓存。过期缓存仍会先显示，但会标注为已过期并立即后台刷新。
- 使用缓存启动扫描时，状态栏显示“正在刷新缓存”；缓存已过期时显示橙色提示。

### 5. 布局、语言与主题

- 设置窗口顶部用“通用 / 缓存 / 扫描 / 排除”标签分类切换，常用选项更集中。
- “通用”中可切换界面语言：跟随系统 / 中文 / English，切换后立即生效，无需重启。
- 同一页可切换主题：跟随系统 / 浅色 / 深色；选择跟随系统时会随 macOS 外观自动变化。
- 主内容区（窗口减去左侧栏）默认按约 3:1 分配面积图与右侧详情栏。
- 拖动分隔线可调整左侧栏、右侧栏宽度，宽度会写入 `UserDefaults`，下次启动恢复。
- 右侧详情栏可通过工具栏按钮收起/展开（⌘⌥R），面积图会占满主内容区。
- 左侧栏使用原生 `NavigationSplitView`，可通过工具栏自带的侧边栏按钮收起/展开。
- 窗口位置与大小自动保存，下次启动恢复。

## 构建运行

```bash
cd SpaceAspire
xcodegen generate          # 修改 project.yml 或新增源文件后执行
open SpaceAspire.xcodeproj    # 在 Xcode 中运行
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

工程使用 Swift 6 语言模式并开启完整并发检查，仅编译 arm64。已经过 `xcodebuild` 验证；构建后产物位于 `build/Build/Products/Release/SpaceAspire.app`，可自行复制到任意位置运行。`dist/` 为本地分发目录，不纳入 Git 跟踪。

## 数据位置

| 内容 | 位置 |
| --- | --- |
| 目录标记 / 备注 | `~/Library/Application Support/SpaceAspire/marks.json` |
| 扫描排除设置 | `UserDefaults`，key `skipProtectedPaths` / `skipSensitivePaths` / `customExcludedPaths` |
| 界面语言 | `UserDefaults`，key `appLanguage`（`system` / `chinese` / `english`） |
| 主题 | `UserDefaults`，key `appTheme`（`system` / `light` / `dark`） |
| 动态色块开关 | `UserDefaults`，key `liveTreemap`（默认开启） |
| 递归显示子项 | `UserDefaults`，key `recursiveTreemap`（默认开启；自定义分组可继承或覆盖） |
| 分组显示覆盖 | `UserDefaults`，key `scanRuleGroups` 中的 `display` 字段（每项可为空表示继承） |
| 配色方案 | `UserDefaults`，key `treemapPalette`（`family` / `rainbow` / `soft` / `mono` / `warm` / `cool` / `sunset` / `neon` / `earth`，默认 `family`） |
| 忽略项显示开关 | `UserDefaults`，key `showIgnoredFolders`（默认开启） |
| 已忽略的文件夹 | `UserDefaults`，key `ignoredFolderPaths`（绝对路径数组） |
| 预览方式 | `UserDefaults`，key `useSystemPreview`（默认关闭，使用应用内预览） |
| 扫描缓存开关 | `UserDefaults`，key `cacheEnabled`（默认开启） |
| 缓存有效期 | `UserDefaults`，key `cacheLifetime`（秒，默认 86400；0 表示永不过期） |
| 扫描缓存快照 | `~/Library/Caches/me.whynbnb.SpaceAspire/treemap/*.svc` |
| 窗口位置与大小 | `UserDefaults`，key `SpaceAspireWindowFrame` |
| 左侧栏宽度 | `UserDefaults`，key `sidebarWidth` |
| 右侧栏宽度 / 显示状态 | `UserDefaults`，key `inspectorWidth` / `inspectorVisible` |

`marks.json` 是普通 JSON，可直接备份或迁移。

## 扫描规则与说明

- 使用文件的实际分配大小（`totalFileAllocatedSize`）统计。
- 跳过符号链接，避免循环与重复统计；扫描 `/` 时跳过 `/System/Volumes`、`/Volumes` 等会产生重复数据的路径。
- 扫描器对根目录的直接子项使用并发任务组，多目录磁盘的扫描速度比串行遍历提升约 2–3 倍；每个子目录内部仍为同步遍历，避免逐文件创建任务的开销。
- 扫描“下载”“桌面”“文稿”等受保护目录时，刷新会保持当前根目录可用；浏览过程中某个子目录被删除时，会自动回退到最近的存活父目录，不会让整棵树失效。
- 小于 64 KB 的文件会合并为一个带文件图标的“小文件”色块，其大小始终计入所属目录；目录节点显示的总大小保持准确。
- 每层面积图最多绘制最大的 160 项，避免超大目录拖慢渲染；开启递归显示时，文件夹内部最多继续绘制 4 层，并限制嵌套色块总数；状态栏会显示实际可显示项数。
- 应用未启用 App Sandbox，以便读取用户目录；首次访问桌面、文稿、下载等受 TCC 保护的目录时，macOS 可能弹出授权提示。扫描系统目录可在“系统设置 → 隐私与安全性 → 完全磁盘访问权限”中授权。
- 当前版本只做展示、标记与备注，不会删除磁盘文件。

## 目录结构

```
SpaceAspire/
├── project.yml                         # XcodeGen 工程定义
├── SpaceAspire.xcodeproj                  # 生成的 Xcode 工程
├── SpaceAspire/
│   ├── SpaceAspireApp.swift
│   ├── Models/
│   │   ├── DiskNode.swift              # 面积图节点（含缓存解码初始化）
│   │   ├── ScanService.swift           # 递归磁盘扫描
│   │   ├── ScanCache.swift             # 紧凑二进制扫描缓存
│   │   ├── ExplorerModel.swift         # 扫描 / 下钻 / 面包屑 / 缓存状态
│   │   ├── FolderMark.swift            # 标记模型
│   │   ├── NoteStore.swift             # 标记持久化
│   │   └── QuickLocation.swift         # 常用目录
│   ├── Views/
│   │   ├── ContentView.swift
│   │   ├── SidebarView.swift
│   │   ├── TreemapView.swift           # squarified treemap + SwiftUI 色块
│   │   ├── MarkDetailView.swift        # 标记编辑器
│   │   ├── MarkListView.swift          # 独立标记列表窗口
│   │   └── ChromeViews.swift           # 面包屑 / 状态栏
│   ├── Support/
│   └── Resources/Assets.xcassets       # App 图标
├── tools/import_icon.swift             # 从源图生成 App 图标集
└── build/Build/Products/Release/SpaceAspire.app  # 本地构建产物（忽略）
```

## 开源与许可证

- 源码地址：https://github.com/whynbnb/SpaceAspire
- 许可证：MIT，完整文本见仓库根目录的 [LICENSE](../LICENSE)。
- 关于窗口（应用菜单 → 关于 SpaceAspire）会显示版本、开源地址和 MIT 许可证信息。
