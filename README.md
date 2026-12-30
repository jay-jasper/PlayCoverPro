# PlayCover Pro（个人自用增强版）

基于官方 [`PlayCover/PlayCover`](https://github.com/PlayCover/PlayCover) 与 [`PlayCover/PlayTools`](https://github.com/PlayCover/PlayTools) 双仓库深度 Fork 的纯 Swift All-in-One 增强版，面向 Apple Silicon Mac，旨在提供一站式 iOS 应用商店、多开容器隔离、国内 App 预设与原生级 Mac 交互体验。

> 详细架构设计见：[2026-12-30-playcover-pro-design.md](docs/superpowers/specs/2026-12-30-playcover-pro-design.md)

## 核心增强能力

### 1. 多源聚合商店 & 下载中心 & 更新中心 (`PlayCover/Pro/`)
- **多源聚合商店**：同时兼容 PlayCover / AltStore 标准 JSON 源与外置热重载 HTML/JS 规则源（`~/Library/Containers/io.playcover.PlayCover/Pro/SourceRules/*.json`），集成多区（CN/US/HK/JP）App Store 元数据检索与高清图标补全。
- **断点下载与链路嗅探**：基于 `URLSessionDownloadTask` 的下载队列（最多 4 个任务并行，支持暂停/断点续传、外层 `.zip` 自动解包提取 `.ipa`），遇到网页跳转/登录/网盘落地页时弹出内置 `WKWebView` 嗅探器自动接管下载。
- **保留数据一键升级**：自动比对已装应用版本，覆盖升级时完整保留沙盒 `Data` 目录并生成回滚快照；支持一键同步升级关联多开副本。

### 2. 国内 App 预设模板 & 多开容器隔离
- **三层预设匹配**：内置微信、小红书、抖音、B站、美团、淘宝、京东、知乎、网易云音乐及 7 类通用分类模板；安装时自动生效，升级时保留用户自定义项。
- **独立多开隔离**：一键创建 `#2`/`#3` 独立副本，自动改写 `CFBundleIdentifier`、叠加图标编号角标、隔离 `application-groups` 与 `keychain-access-groups` 并本地重签名。

### 3. Mac 深度交互增强 (`PlayTools/Pro/` + 菜单栏托盘)
- **鼠标与触控板**：原生增强/触控模拟双模式滚轮滑动、右键返回或长按、触控板双指捏合缩放 & `⌘ + 滚轮` 缩放、`Esc` 返回。
- **窗口与系统快捷键**：
  - `⌘⇧P`：切换窗口置顶
  - `⌘⇧R`：循环切换窗口比例（手机竖屏 / 平板竖屏 / 横屏大窗 / 自由拉伸）
  - `⌘⇧O`：在 Finder 中打开当前 App 沙盒 `Documents` 目录
  - `⌘W`：隐藏窗口而不强杀进程（`⌘Q` 退出）
  - `⌘C/V/X/A` 修复 + Mac 截图直接 `⌘V` 粘贴进 iOS App
  - `⌥Space`：全局老板键（一键隐藏/恢复所有 PlayCover 运行中的 iOS App）
- **文件拖拽互通 & 日常宏**：直接把 Mac 图片/文件拖入 iOS App 窗口即可复制剪贴板或导入沙盒 `MacDrop/Inbox`；支持点击/滑动/定时连点宏（归一化坐标）。

## 构建与测试

```bash
# 一键构建 PlayTools.framework + AKInterface.bundle + PlayCover.app
./scripts/build_all.sh

# 运行自动化测试与深层签名校验
./scripts/run_tests.sh
```

构建产物位置：`build/PlayCover/Release/PlayCover.app`（可直接拖入 `/Applications` 使用）。
