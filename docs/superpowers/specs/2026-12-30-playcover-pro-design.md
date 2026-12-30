# PlayCover Pro（个人增强版）系统设计规格书

> **日期**：2026-12-30  
> **架构选型**：方案 B — 纯 Swift All-in-One 深度 Fork（`PlayCover/PlayCover` + `PlayCover/PlayTools` 双仓库联动）  
> **核心目标**：在 Apple Silicon Mac 上打造一站式 iOS 应用商店、多开隔离与 Mac 原生级交互体验，彻底替代本地 Android 虚拟机与应用宝。

---

## 1. 背景、目标与明确边界

### 1.1 目标能力
1. **多源聚合商店**：兼容 PlayCover / AltStore 标准 JSON 源与外置规则源，结合 App Store 元数据补全，提供统一搜索、分类浏览与多源版本切换。
2. **复杂下载链路接管**：原生 Swift 多线程 HTTP Range 分片下载与断点续传，配合内置 `WKWebView` 嗅探器处理跳转/登录/验证码落地页，并支持压缩包自动解压提取 `.ipa`。
3. **应用更新管理**：自动比对已安装应用（含多开副本）与各源最新版本，支持保留沙盒数据的覆盖升级与失败回滚。
4. **国内 App 预设模板**：安装时自动套用窗口比例、设备型号、渲染及交互预设，支持用户微调后在升级时保留个人配置。
5. **多开与独立容器隔离**：通过改写 Bundle ID、App Group 与 Keychain 分组实现彻底账号隔离，带角标区分，并与更新中心联动升级。
6. **Mac 深度交互增强**：在 `PlayTools` 注入层与主程序托盘协同实现滚轮惯性滑动、右键返回/长按、双指捏合缩放、`Esc` 返回、窗口自由缩放/比例切换/置顶、`Cmd` 快捷键修复、老板键、文件拖拽/截图粘贴互通、沙盒直达及日常连点宏。

### 1.2 明确非目标（Out of Scope）
- **不包含 FairPlay DRM 脱壳/砸壳功能**：本项目不涉及绕过 Apple App Store FairPlay 加密。应用包来源限定为用户自行配置的兼容未加密 IPA 源或本地导入的 `.ipa` 文件；仅借鉴 `ipadn` 的多区 App Store 元数据检索与版本信息展示体验。
- **不以公开发行/多用户云同步为目标**：面向个人单机自用，所有配置与状态以本地文件系统持久化，便于 Git 或 iCloud 备份。

---

## 2. 总体架构与双仓库组织

### 2.1 双仓库 Fork 结构
PlayCover 的运行期由两个独立仓库构成，均需 Fork 并在同一 Xcode Workspace 下联动构建：

```text
PlayCoverPro/
├── PlayCoverPro.xcworkspace          # 统一开发工作区
├── PlayCover/                        # Fork of PlayCover/PlayCover (macOS 主程序, Swift/SwiftUI)
│   └── PlayCover/
│       ├── ...                       # 原生代码（仅保留最小 Hook 接入点）
│       └── Pro/                      # 本项目新增代码独立命名空间
│           ├── Sources/              # SourceEngine + Providers + MetadataEnricher
│           ├── Downloads/            # DownloadEngine + RangeDownloader + WebDownloadSniffer
│           ├── Updates/              # UpdateCenter + SafeUpgrader
│           ├── Presets/              # PresetEngine + 内置国内 App 预设 JSON
│           ├── Cloning/              # CloneEngine + IconBadger + EntitlementsRewriter
│           ├── MenuBar/              # MenuBarController + GlobalHotkeyManager (老板键)
│           └── UI/                   # 升级版商店/下载队列/更新中心/多开管理视图
├── PlayTools/                        # Fork of PlayCover/PlayTools (注入每个 iOS App 的动态库)
│   └── PlayTools/
│       ├── ...                       # 原生键位与触控合成内核
│       └── Pro/                      # Mac 交互增强独立命名空间
│           ├── InputEnhancer/        # 滚轮模拟、右键返回/长按、双指捏合、Esc 返回
│           ├── WindowAndHotkey/      # 比例切换、自由缩放、置顶、Cmd 快捷键修复
│           ├── FileBridge/           # UIDropInteraction、剪贴板图片桥接、沙盒通知
│           └── MacroEngine/          # 日常点击/滑动/定时连点宏与 HUD 编辑器
└── docs/
    └── superpowers/specs/
```

### 2.2 系统分层交互图

```text
+-------------------------------------------------------------------------+
|  PlayCover.app (Pure Swift / SwiftUI, macOS 主程序 + 菜单栏常驻)         |
|  [UI] StoreView+ | DownloadCenter | UpdateCenter | AppLibrary+ | MenuBar|
|  [Core] SourceEngine | DownloadEngine | PresetEngine | CloneEngine      |
+------------------------------------+------------------------------------+
                                     | 安装/覆盖更新时注入 + 写入应用配置
                                     v
+-------------------------------------------------------------------------+
|  PlayTools.framework (注入每个运行的 iOS App 进程)                       |
|  InputEnhancer | WindowAndHotkey | FileBridge | MacroEngine             |
+-------------------------------------------------------------------------+
```

### 2.3 本地数据目录规范
所有外置配置与状态统一存放在 `~/Library/Application Support/PlayCover/Pro/`：
- `SourceRules/`：外置 JSON/JS 站点解析规则（支持热重载，站点小改版免重编 Xcode）。
- `Presets/`：用户自定义或覆盖的 App 预设 JSON。
- `Downloads/`：分片下载临时文件（`*.part` + `*.meta.json`）与缓存 IPA。
- `Backups/`：覆盖升级前的旧 `.app` 临时回滚快照（仅保留最近 1 份，成功启动后可自动清理）。
- `clones.json`：原版 Bundle ID 与多开副本的映射注册表。
- `macros/<bundleID>.json`：按应用隔离的日常键位与连点宏配置。

---

## 3. 模块一：多源聚合商店、下载引擎与更新管理

### 3.1 源抽象层 (`SourceEngine`)
定义统一协议 `IPASourceProvider`：

```swift
protocol IPASourceProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    func fetchCatalog() async throws -> [StoreAppItem]
    func search(query: String) async throws -> [StoreAppItem]
    func resolveDownload(for item: StoreAppItem) async throws -> ResolvedDownload
}
```

- **`JSONRepoProvider`**：兼容 PlayCover / AltStore 标准 JSON 源，支持并发拉取多个订阅源并按 `bundleID` 聚合，同一 App 详情页可列出所有可用源与版本号供切换。
- **`RuleBasedProvider`**：读取 `SourceRules/*.json`（包含列表/搜索 URL 模板、CSS 选择器或可选 JS 提取片段），使用 `SwiftSoup` 解析静态 HTML，遇动态渲染页面通过 `JavaScriptCore` 或隐藏 `WKWebView` 执行提取脚本。
- **`AppStoreMetadataEnricher`**：调用官方 iTunes Search / Lookup API（支持切换地区 `cn` / `us` / `hk` / `jp`），按 `bundleID` 或应用名自动补全高清图标、中文名称、分类、截图、官方最新版本号与更新日志，结果本地缓存 24 小时。

### 3.2 复杂下载链路接管 (`DownloadEngine`)
1. **两段式解析**：
   - `ResolvedDownload.direct(url, headers)`：直接进入原生下载队列。
   - `ResolvedDownload.webPage(url, scriptHint)`：弹出内置 **`WebDownloadSniffer`（`WKWebView` Sheet）**，用户可在内完成网盘登录/点击下载/验证；通过 `WKNavigationDelegate` 与 `WKDownloadDelegate` 拦截带有 `application/octet-stream` 或 `Content-Disposition: attachment` 的真实响应，提取最终 URL、`Cookie`、`Referer`、`User-Agent` 后自动关闭弹窗并转交原生下载器。
2. **纯 Swift 多线程分片下载器 (`RangeDownloader`)**：
   - 先发 `HEAD` 探测 `Accept-Ranges: bytes` 与 `Content-Length`。
   - 支持分片时：按 4~8 并发段（Swift Concurrency `TaskGroup`）使用 `Range: bytes=start-end` 写入同一 `.part` 文件（`FileHandle` 定位偏移），并在 `.meta.json` 持久化每段已完成字节数，支持随时暂停/崩溃恢复。
   - 不支持分片时：降级为 `URLSessionDownloadTask`，保存 `resumeData` 支持断点续传。
3. **自动解包与校验**：
   - 下载完成后检查文件头魔数：标准 `.ipa`（内含 `Payload/*.app/Info.plist`）直接校验并移交安装；若为外层包裹的 `.zip`（或嵌套压缩包），使用 `ZIPFoundation` 自动解压提取 `.ipa`；若校验失败则保留原文件并提示用户手动查看。

### 3.3 更新中心 (`UpdateCenter`)
- 扫描 PlayCover 应用目录与 `clones.json`，读取每个已安装 App 的 `sourceBundleID`、`CFBundleShortVersionString` 与 `CFBundleVersion`。
- 与所有已启用源按语义化版本号（SemVer + Build 兜底）比对，在侧边栏展示可更新角标。
- **保留数据一键覆盖升级 (`SafeUpgrader`)**：
  1. 将现有 `.app` 移动至 `Backups/<bundleID>.app.bak`；
  2. 解包新 IPA，重新注入增强版 `PlayTools.framework`；
  3. 合并应用预设（保留用户 `userCustomized` 字段）并执行本地重签名；
  4. **完全不触碰 `~/Library/Containers/<BundleID>/Data` 数据目录**；
  5. 若多开副本关联了该原版应用，按用户勾选自动触发各副本同步覆盖升级；
  6. 若新版本启动崩溃，在应用库右键提供“回滚上一版本”一键恢复备份。

---

## 4. 模块二：国内 App 预设模板与多开容器隔离

### 4.1 预设模板引擎 (`PresetEngine`)
匹配优先级：**精确 Bundle ID > 应用分类模板（社交/短视频/购物/阅读/影音/手游）> 全局默认**。

单个预设 JSON 结构（`AppPreset`）：
- `window`：`orientation`（`portrait` / `landscape`）、`aspectRatio`（如 `9:19.5`、`3:4`）、`defaultSize`、`scaleFactor`、`resizable`、`alwaysOnTop`。
- `playCoverSettings`：`iosDeviceModel`（如 `iPhone15,3` / `iPad13,8`）、`adaptiveDisplay`、`maxFPS`、`bypassFlags`。
- `input`：`scrollMode`（`nativeEnhanced` / `touchEmulated`）、`scrollSpeed`、`invertScroll`、`rightClickAction`（`back` / `longPress` / `native`）、`escToBack`、`pinchZoomEnabled`。
- `defaultMacroProfile`：可选默认键位/滑动宏（如短视频类预绑定 `J`/`K` 上下滑动）。

生效规则：首次安装自动静默应用；用户手动修改项记录在 `customizedKeys` 集合中，覆盖升级时仅合并未自定义的字段，随时支持一键恢复预设。

### 4.2 多开与独立容器隔离引擎 (`CloneEngine`)
克隆流水线（5 步原子执行，任一步失败自动清理半成品目录）：
1. **复制应用包**：从原版 `.app` 复制到 `Applications/<AppName>_Clone<N>.app`。
2. **重写应用标识与角标**：
   - 将主 `Info.plist` 的 `CFBundleIdentifier` 改为 `<originalBundleID>.pcclone.<N>`；
   - 修改 `CFBundleDisplayName` 为 `<原名称> #<N>`；
   - 通过 `CoreGraphics` 在 `.app` 主图标右下角绘制高对比度编号角标（`#2`、`#3`...），便于在 Dock 与 `Cmd+Tab` 区分。
3. **处理嵌套扩展与隔离 Entitlements**：
   - 默认剥离 `PlugIns/*.appex` 与 `Watch/`（避免小组件/手表扩展触发签名与沙盒冲突，高级选项可改为重写前缀保留）；
   - 重写导出后的 `entitlements.plist`：为 `com.apple.security.application-groups` 和 `keychain-access-groups` 中的每一项追加 `.pcclone.<N>` 后缀，保证登录态、数据库与 Keychain 彻底隔离。
4. **注入与本地重签名**：确保 `PlayTools.framework` 链接完整，调用 `codesign --force --deep --sign - --entitlements <rewritten.plist> <clone.app>`。
5. **注册与管理**：写入 `clones.json`（记录 `originalBundleID`、`cloneBundleID`、`cloneIndex`、`displayName`、`createdAt`）。应用库右键支持「创建多开」「打开沙盒目录」「清空缓存（保留登录态）」「彻底删除副本及对应 Container」。

---

## 5. 模块三：Mac 交互深度增强

### 5.1 注入层增强（`PlayTools/Pro/`，运行在每个 iOS App 进程内）

| 子模块 | 核心能力 | 实现机制 |
| :--- | :--- | :--- |
| **`InputEnhancer`** | 滚轮流畅滑动（双模式）、右键返回/长按、双指捏合缩放、`Esc` 返回 | 1) 拦截 Catalyst 滚轮事件：原生模式乘以倍率/反转方向；触控兜底模式将滚轮 delta 转为光标处平滑 `UITouch` 拖拽序列（含阻尼惯性）。<br>2) 右键事件映射为屏幕左缘 `0→120pt` 合成右滑手势（或 `UINavigationController.pop`），可切换为 350ms 长按合成触摸。<br>3) 捕获触控板 `NSMagnificationGestureRecognizer` 及 `Cmd+滚轮`，实时合成以光标为中心的双指反向 `UITouch`。<br>4) `Esc` 优先调用 `endEditing(true)` 收起键盘，否则触发返回手势。 |
| **`WindowAndHotkey`** | 自由缩放、一键切比例、窗口置顶、`Cmd` 快捷键修复、`Cmd+W` 隐藏 | 1) 配置 `UIWindowScene.sizeRestrictions` 解除尺寸锁；`Cmd+Shift+R` 在手机竖屏 / 平板竖屏 / 横屏比例间循环切换。<br>2) 通过 AppKit 动态桥接定位对应 `NSWindow`，`Cmd+Shift+P` 切换 `NSWindow.level`（`.floating` / `.normal`）。<br>3) 拦截 `Cmd+C/V/X/A/Z`，对不响应原生菜单的自绘输入框/WebView 直接转发至 `UIApplication.shared.sendAction` 与 `UIPasteboard`。<br>4) `Cmd+W` 调用 `NSWindow.orderOut(nil)` 隐藏窗口，`Cmd+Q` 退出。 |
| **`FileBridge`** | 拖拽 Mac 文件/图片进 App、截图直接粘贴、沙盒目录互通 | 1) 在根 `UIWindow` 注册 `UIDropInteraction`（配合 AppKit 拖拽接收）：拖入图片时写入 `UIPasteboard` 并弹出悬浮轻按钮（「直接粘贴」/「存入沙盒」）；拖入通用文件时拷贝至 `Documents/Inbox/`（触发 `openURL` 回调）或 `Documents/MacDrop/` 并提示。<br>2) 拦截 `Cmd+V` 时读取 macOS `NSPasteboard` 的 PNG/TIFF/图片文件 URL 同步写入 `UIPasteboard.general.image`，实现截图直贴。<br>3) 顶部菜单项直接发送分布式通知给 PlayCover 或调用 `NSWorkspace` 在 Finder 打开该 App 沙盒 `Documents`。 |
| **`MacroEngine`** | 日常通用点击、方向滑动、定时连点/开关循环宏 | 扩展原生 `Cmd+K` 键位编辑 HUD，新增 `tap`、`multiTap`、`swipe`、`autoClicker` 四种动作类型；所有坐标按窗口宽高归一化存储（`0.0~1.0`），窗口缩放不偏移；连点支持间隔（ms）与随机抖动范围配置，按 `bundleID` 持久化至 `macros/<bundleID>.json`。 |

### 5.2 主程序系统协同（`PlayCover/Pro/MenuBar/`）
- **菜单栏常驻 (`MenuBarController`)**：提供 `NSStatusItem` 图标，支持一键打开主窗口、快速启动收藏的 iOS App、查看当前运行中的应用列表、一键打开任意应用沙盒目录。
- **全局老板键 (`GlobalHotkeyManager`)**：通过 Carbon `RegisterEventHotKey` 注册全局快捷键（默认 `Option+Space`，可自定义），一键隐藏/恢复所有由 PlayCover 启动的运行中 iOS App 窗口。

---

## 6. 核心数据模型概要

- **`StoreAppItem`**：`id`, `bundleID`, `name`, `version`, `buildNumber`, `iconURL`, `downloadSpec`, `sizeBytes`, `sourceID`, `releaseNotes`, `updatedAt`。
- **`DownloadTaskState`**：`id`, `item`, `status`（`queued` / `sniffing` / `downloading` / `extracting` / `completed` / `failed`）, `totalBytes`, `completedBytes`, `segments: [SegmentRange]`, `localIPAPath`。
- **`CloneRecord`**：`originalBundleID`, `cloneBundleID`, `cloneIndex`, `displayName`, `appPath`, `containerPath`, `createdAt`。
- **`MacroAction`**：`id`, `hotkey`, `type`（`tap` / `swipe` / `sequence` / `autoClick`）, `normalizedPoints: [CGPoint]`, `intervalMs`, `jitterMs`, `toggleMode`。

---

## 7. 错误处理与降级策略

- **单源故障隔离**：聚合搜索/刷新时，单个 `IPASourceProvider` 超时（10s）或解析报错仅标记该源离线并给出轻提示，不阻塞其余源结果展示。
- **下载降级**：HTTP Range 416/不支持分片时自动无感降级为单流 `URLSessionDownloadTask`；`WebDownloadSniffer` 若未自动捕获下载流，提供“手动复制当前链接/在外部浏览器打开”兜底按钮。
- **安装/升级原子性**：覆盖升级失败自动从 `Backups/` 还原旧 `.app`，保证原应用和数据容器不受损。
- **多开重签失败回滚**：清理临时克隆 `.app` 目录且不写入 `clones.json`，并展示具体 `codesign` 错误日志便于排查。
- **PlayTools 安全开关**：每个 App 的设置页提供“安全模式（仅启用原生 PlayTools，临时关闭所有 Pro 增强 Hook）”开关，若某个 App 出现手势/快捷键冲突可一键排查。

---

## 8. 测试与验证策略

### 8.1 单元测试（XCTest）
- `SourceEngineTests`：多源 JSON 解析、按 `bundleID` 合并去重、语义化版本号比对（含 `1.2.10 > 1.2.9` 与 Build 回退）。
- `DownloadEngineTests`：本地 mock HTTP Server 验证 4 线程 Range 分片合并、强制中断后断点续传校验 SHA256、嵌套 `.zip` 自动提取 `.ipa`。
- `CloneEngineTests`：验证 `Info.plist` 与 `entitlements.plist` 改写正确性（原版与副本 Bundle ID / App Group / Keychain 完全不重叠）。
- `PresetEngineTests`：三层优先级匹配与升级合并保留 `customizedKeys`。

### 8.2 端到端冒烟验证矩阵
挑选 3 类典型真实兼容 IPA（社交通讯类、短视频/图文内容类、工具/文档类）验证：
1. 商店多源检索 → 元数据补全 → 断点下载（含 WebView 嗅探场景）→ 自动套用预设并启动；
2. 覆盖安装新版 → 验证登录态与聊天/缓存数据完整保留；
3. 创建 `#2` 多开副本 → 验证与原版同时运行、独立登录、图标角标清晰、同步更新；
4. Mac 交互验收 → 滚轮流畅滑动、右键返回、`Esc` 返回、双指缩放、窗口切比例与置顶、老板键、拖拽文件与截图 `Cmd+V` 粘贴、沙盒目录打开、快捷键滑动与连点宏。

---

## 9. 推荐分期实施里程碑（供后续实施计划拆分）

- **M0（工程基建）**：Fork `PlayCover` 与 `PlayTools`，搭建 `PlayCoverPro.xcworkspace`，跑通双工程本地编译、注入与安装链路。
- **M1（PlayTools 交互增强）**：优先落地 `InputEnhancer`、`WindowAndHotkey`、`FileBridge`、`MacroEngine` 与菜单栏老板键——第一时间让现有已装 App 用起来像原生 Mac 软件。
- **M2（多源商店 + 下载引擎 + 更新中心）**：实现 `SourceEngine`、`RangeDownloader`、`WebDownloadSniffer` 与保留数据覆盖升级。
- **M3（预设模板 + 多开容器隔离）**：完成 `PresetEngine`（含常见国内 App 预设库）与 `CloneEngine` 完整闭环及更新联动。
- **M4（集成回归与自用打磨）**：跑通 3 类真实 App 冒烟矩阵，补齐单元测试与文档。
