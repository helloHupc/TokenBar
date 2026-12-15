<p align="center">
  <img src="Resources/AppIcon_1024.png" width="120" height="120" alt="TokenBar App Icon" />
</p>

<h1 align="center">TokenBar</h1>

<p align="center">
  <strong>轻量、原生、非入侵的 macOS 状态栏多 Agent AI Token 使用量统计应用</strong><br/>
  A lightweight, native, non-invasive macOS menu bar app for tracking AI coding agent token usage &amp; costs locally.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-555B69?style=flat-square" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/swift-6.0-orange?style=flat-square" alt="Swift 6" />
  <img src="https://img.shields.io/badge/dependencies-zero%20Swift%20deps-18B886?style=flat-square" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

## 核心特性

- **纯原生 Swift / AppKit / SwiftUI（零 Electron / 零 WebView）**：基于系统原生框架与内置 `libsqlite3` 构建，空闲物理内存仅 **~17–24 MB**、空闲 **0% CPU**，关闭弹窗 15 秒后自动释放视图树。
- **本地 SQLite 聚合索引（`< 1 ms` 毫秒查询）**：只保存按「日 × Agent × Model」聚合后的数值行（一年约 < 2 MB），**绝不存储任何对话正文或代码内容**；切换时间范围、筛选 Agent / 模型全部毫秒级响应。
- **智能增量同步 & 目录脏检查**：首次冷启动后台回填历史数据，日常仅同步近 2 天滑动窗口；通过目录 `mtime` 指纹检测，未与 AI Agent 交互时零子进程启动。
- **多维度即时统计与可视化**：
  - 默认展示 **今日** 用量，一键切换 **今日 / 近 7 天 / 近 30 天 / 自定义日期范围**（内置全宽范围日历选择器）
  - 支持 **Agent 多选筛选**、**模型关键词实时搜索** 与 **下拉精确筛选**
  - 内置 **KPI 概览卡**、**Token 构成与缓存命中率条**、**Swift Charts 每日堆叠趋势图**（点击柱体可下钻查看当日）
  - 支持「按 Agent 分组展开」与「按 Model 排行」双视角、一键 **导出 CSV**
- **独立三层模型定价引擎**：
  1. **用户自定义单价**（最高优先级，支持 Input / Output / Cache Read / Cache Write）
  2. **独立在线开源价格库**（默认离线，按需一键拉取 **LiteLLM + OpenRouter** 最新官方价格表并本地缓存，无需等待 `ccusage` 更新即可自动补齐新发布模型价格）
  3. **`ccusage` 原始费用兜底**
- **开箱即用 & 绝对非入侵**：
  - 支持将 MIT 协议的 `ccusage` 原生二进制直接打包进 `TokenBar.app/Contents/Helpers/ccusage`，终端用户无需安装 Node.js 或任何前置 CLI；亦支持自动探测系统已安装的 `ccusage`。
  - 纯只读访问、默认 `--offline` 零外网请求、不改 `.zshrc`、不注入 Hook、不申请 `sudo` / 辅助功能 / 录屏等敏感权限；删除 `.app` 与数据目录即彻底无残留。

## 支持的 AI Coding Agents

兼容 20+ 种主流与新兴本地 Coding Agent（取决于本机日志存在与否），包括但不限于：
Claude Code · Codex · OpenCode · Gemini CLI · Antigravity · Pi · DeepSeek Harness (`dsh`) · Hermes · Cline · Kilo · ZCode · Cursor · Amp · Goose · GitHub Copilot CLI 等。

## 架构概览

```mermaid
flowchart LR
    UI["NSStatusItem + NSPopover\n(AppKit + SwiftUI)"] --> Repo["UsageRepository\n(< 1ms 多维 SQL 聚合)"]
    Repo --> Pricing["三层价格引擎\n(自定义 > 在线价格库 > 原始)"]
    Repo --> DB[("SQLite 本地索引\n~/Library/Application Support/TokenBar")]
    Watcher["目录 mtime 脏检查"] -.->|"仅变更时触发"| Sync["SyncCoordinator\n(首次回填 + 近2天增量)"]
    Sync --> Collector["UsageCollector\n(内置/本机原生 ccusage 二进制)"]
    Collector --> DB
```

## 快速构建与安装

环境要求：**macOS 14+**，**Swift 6**（仅需 Apple CommandLineTools，无需安装完整 Xcode）。

```bash
# 克隆仓库
git clone https://github.com/helloHupc/TokenBar.git
cd TokenBar

# 运行单元测试
./scripts/test.sh

# 构建发布版 TokenBar.app（自动打包内嵌 MIT 原生采集引擎，如本机存在）
./scripts/build_app.sh

# 直接运行
open dist/TokenBar.app

# 安装到 /Applications（安装后可在偏好设置开启「登录 macOS 时自动启动」）
./scripts/build_app.sh --install
```

### 可选打包方式

```bash
# 构建不内嵌采集引擎、纯调用系统 ccusage 的极简包
./scripts/build_app.sh --no-bundle-ccusage

# 打包可分发的 .dmg 安装镜像
./scripts/build_dmg.sh
```

## 本地数据与卸载

- 全部本地状态仅存放于 `~/Library/Application Support/TokenBar/`：
  - `usage.db`：按日聚合的 SQLite 索引
  - `preferences.json`：偏好设置
  - `pricing_overrides.json`：用户自定义模型单价
  - `pricing_catalog.json`：按需更新的开源价格库缓存
- 彻底卸载只需退出应用，删除 `/Applications/TokenBar.app` 与上述目录即可。

## 社区与致谢

- **[LINUX DO](https://linux.do/)** — 学AI 上L站，真诚、友善、团结、专业，致力于打造新的理想型开源技术交流社区。
- 感谢开源项目 [ccusage](https://github.com/ccusage/ccusage)（MIT License）在多 Agent 日志解析规范上的贡献。

## License

MIT License — see [LICENSE](LICENSE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
