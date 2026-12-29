<div align="center">
  <img src="Resources/AppIconPreview.png" width="116" height="116" alt="PulseBar Icon" />
  <h1>PulseBar</h1>
  <p><strong>轻量级 macOS 原生顶部菜单栏系统监控 · 开发者清理 · 网络诊断工具</strong></p>
  <p>
    <a href="https://github.com/6d616c66/PulseBar/actions/workflows/ci.yml"><img src="https://github.com/6d616c66/PulseBar/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-13.0%2B-0A84FF?style=flat-square&logo=apple" alt="macOS 13+" />
    <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20(arm64)%20%7C%20Intel%20(x86__64)-34D399?style=flat-square" alt="Apple Silicon & Intel" />
    <img src="https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
    <img src="https://img.shields.io/badge/Footprint-~12MB%20RAM%20%C2%B7%20~0.2%25%20CPU-8B5CF6?style=flat-square" alt="Lightweight" />
    <img src="https://img.shields.io/badge/i18n-%E4%B8%AD%E6%96%87%20%2F%20English-06B6D4?style=flat-square" alt="Bilingual" />
  </p>
</div>

---

**PulseBar** 是一款纯原生 Swift（AppKit + SwiftUI）打造的 macOS 菜单栏系统脉搏监控、开发者专项清理与网络一键诊断修复工具。零第三方依赖，专为低能耗 24/7 常驻而优化，内置中英双语即时切换与液态玻璃（Liquid Glass）Bento 仪表盘体验。

## 📸 界面预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="Resources/Screenshots/overview.png" width="380" alt="PulseBar 概览与 Top 5 进程" /><br />
      <sub><b>概览</b> · CPU 表盘 / 温区 / 内存磁盘 / 实时网速 / Top 5 进程</sub>
    </td>
    <td align="center" width="50%">
      <img src="Resources/Screenshots/cleaner.png" width="380" alt="PulseBar 开发者与系统清理" /><br />
      <sub><b>清理</b> · 12 类开发与系统缓存 + 沉睡项目构建产物扫描</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="Resources/Screenshots/doctor.png" width="380" alt="PulseBar 网络诊断" /><br />
      <sub><b>网络诊断</b> · 六项体检 / 离线官方根证书 / 一键修复与还原</sub>
    </td>
    <td align="center" width="50%">
      <img src="Resources/Screenshots/sensors.png" width="380" alt="PulseBar 传感器与电池健康" /><br />
      <sub><b>传感器</b> · 电池健康与实时功耗 + 全硬件温区光谱</sub>
    </td>
  </tr>
</table>

---

## ✨ 核心特性

### 1. 顶部菜单栏双行紧凑监控（零抖动）
- **六项指标按需组合**：实时上传/下载网速（`↑ / ↓`，支持 `B/s` 与 `bps` 切换、支持「全部物理网卡 / 仅主路由网卡」）、CPU 占用（`CPU`）、CPU 核心温度（`TMP`）、内存占用（`MEM`）、磁盘占用（`SSD`）、电池电量与实时功率（`BAT / PWR`，MacBook 可选开启）。
- **强制等宽数字 + 固定列宽**：数值跳动绝不引起右侧系统图标左右晃动。
- **双风格随时切换**：
  - **仪表增强（默认）**：配双色渐变微缩垂直负载槽、精绘矢量箭头与分级字重。
  - **纯净双行**：隐藏微缩指示条，极致节省刘海屏菜单栏空间。
- **字体、字号与颜色全项自定义**：支持 4 套一键预设（`原厂纯净 / 高对比锐利 / 霓虹等宽 / 圆润暖光`），可分别独立调节字体族（`系统 / 圆体 / 等宽`）、数值/标签/单位各自的字号与字重、标签透明度、列间距，以及数字/标签/上传/下载/偏高预警/严重预警 6 项独立配色（支持自动壁纸对比度适配或自定义取色盘）。
- **智能着色预警**：高负载、高温、高内存压力、低磁盘空间或低电量自动过渡为深浅壁纸自适应的高对比度警示色。

### 2. 液态玻璃 Bento 控制面板（五标签 · 中英双语）
- **概览**：
  - **CPU &amp; 核心温度**：44 刻度瑞士表盘圆弧仪表、示波器二维网格实时曲线、暖光玻璃核心温度舱（内置全光谱迷你温度条与指针）及多核均衡器（自适应 Apple Silicon 8 核与 Intel 12/16 线程）。
  - **内存 &amp; 磁盘双栏卡**：对齐 macOS「活动监视器」内存口径（App / 联动 / 压缩 + 压力状态 + Swap）；对齐访达磁盘可用空间 + 实时磁盘读写速率 + 一键「清理」直达入口。
  - **实时网络**：64 位接口计数防 4GB 溢出、双层发光波形曲线与动态量程标尺，支持 `B/s` / `bps` 显示与网卡范围切换；点击 `en0 · IP` 胶囊**一键复制本机 IP**，右侧提供**「网络体检」**直达入口。
  - **Top 5 进程监控**：基于 BSD `libproc` 零子进程纯原生采集（仅打开概览页时按需运行，关闭即零开销），支持 `CPU / 内存` 一键切换，并提供**两步确认安全结束进程（`SIGTERM`）**（自动保护 PID ≤ 100 系统核心与自身进程）。
  - **底栏**：常驻系统运行时长、1/5/15 分钟平均负载，以及一键直达系统「活动监视器」。
- **清理（12 大分类 + 代码沉睡构建产物 · 二次确认防误删）**：
  - **12 大分类零重复统计 + 技术栈快捷筛选**（`全部 / 开发专项 / Apple / 前端 / JVM·安卓 / Py·Go·Rust / IDE / 系统通用`）：
    - **Apple / iOS**：Xcode `DerivedData` / `Previews` / `CoreSimulator` / `SwiftPM` / `CocoaPods` / `Carthage` / `Tuist`；**已淘汰的 Xcode 模拟器**（`xcrun simctl` 不可用设备数据）；另单列 **Xcode 真机调试符号**（`DeviceSupport`，默认不勾选，可展开按旧系统版本单删，绝不误删 `Archives`）。
    - **前端 / Node.js**：Bun / npm / Yarn / pnpm / TypeScript / Electron / Cypress / Vite / Turbo 缓存。
    - **Android / JVM**：Gradle 缓存与守护日志 / Android 构建缓存 / Kotlin / Android Studio 缓存。
    - **Python / Go / Rust / Brew / Docker**：Homebrew / pip / uv / Poetry / ruff / mypy / Go `go-build` 与 `mod/cache/download` / Cargo registry / Zig / ccache；以及 **Docker / OrbStack 悬空构建缓存与未标记镜像**（默认不勾选，保留运行中容器；自动跳过 Conda 硬链接环境与 HuggingFace AI 大模型）。
    - **IDE 与编辑器**：JetBrains / VS Code / Cursor / Windsurf / Zed 纯缓存与旧 `.vsix` 安装包（保留设置、插件与工作区）。
    - **系统通用**：第三方应用缓存（自动跳过 Apple 系统保护项）、浏览器 HTTP 缓存、应用与崩溃日志、废纸篓（默认不勾选）。
  - **代码目录沉睡构建产物扫描**：自选本地代码根目录与沉睡阈值（`>14天 / >30天 / >60天`），一键定位长期未修改老项目中的 `node_modules` / `.build` / `target` / `Pods` / `.next` / `.nuxt` 等大体积构建目录并精准白名单清理。
  - **防误删与透明可控**：所有单项删除均采用**行内两步确认（3 秒自动复位）**；Swift 并发高速扫描 + 白名单前缀校验 + 跳过符号链接与锁定文件，清理后自动刷新顶部栏磁盘可用空间。
- **网络诊断（内置 MacNetworkDoctor 引擎）**：
  - **一键检测（免密码只读）**：六项全面体检 —— Wi-Fi/IP 与路由、外网连通性、系统/公共 DNS 对比、HTTP/HTTPS/SOCKS/PAC 死代理实测、网络实时时间校对、HTTPS / `nscurl` 原生栈与 **10 张官方核心根证书**信任巡检。
  - **一键安全修复**：Captive Portal 网页认证自动跳过、首次修复前自动建立多服务原始备份、保留实测可用的代理与内网正常 DNS、公共 DNS 失效自动回退 DHCP、自动对时、离线 SHA-256 强校验补齐 10 张核心根证书。
  - **还原备份**：随时一键将多服务 DNS 与代理恢复至首次修复前的初始状态。
  - **规范日志管理**：日志静默归档至 `~/Library/Logs/PulseBar/`（自动保留最近 20 份，不污染桌面），支持一键**脱敏**（隐藏 SSID / 内网 IP 末段 / 代理主机）、**复制剪贴板**、**原生「存储为」导出**与**打开日志目录**。
- **传感器 &amp; 电池健康**：
  - **硬件运行概览**：运行时长、负载、物理内存/Swap、活跃网卡。
  - **电池健康与实时功耗**（MacBook 自动显示）：基于 IOKit `AppleSmartBattery`，实时展示电量、电池健康度、循环次数、实时充放功率（`+W` / `-W`）、适配器功率、预计剩余时间与电池温度。
  - **全硬件温区光谱**：CPU 性能核 / 能效核 / SoC / GPU / SSD 闪存 / PMU / 电池 + 按温度降序展开的全部原始传感器读数。
- **设置 &amp; 字体配色工坊**：
  - 顶部内置**常驻吸顶实时菜单栏预览条**；提供 **4 套一键视觉预设**与**「字体与字号 / 独立配色」双分栏工坊**（数字/标签/单位各自字号字重、透明度、列间距与 6 项独立色板/原生取色盘，随时一键恢复默认）。
  - 支持界面语言切换（`跟随系统 / 中文 / English`）、顶部栏风格、6 项模块独立开关、刷新频率（1s / 2s / 3s / 5s）、温度单位（°C / °F）、网速单位（`B/s` / `bps`）、网速统计范围（全部物理网卡 / 仅主路由网卡）、预警着色开关与登录自动启动（`SMAppService`）。
  - 底部展示当前版本号并提供**手动按需「检查更新」**按钮（零后台静默联网，仅点击时查询 GitHub Releases）。

### 3. 极致轻量与低功耗（Apple M1 实测）
- **常驻内存**：约 `11–12 MB`（弹出面板关闭时自动卸载 SwiftUI 视图树与 Metal 显存表面）。
- **常驻 CPU**：约 `0.1% – 0.6%`（1 秒刷新稳态；IOHID/AppleSMC 传感器句柄缓存 + 按面板可见性分层采样 + 进程监控关闭即零消耗 + 顶部栏差量重绘）。
- **休眠零唤醒**：监听系统休眠与息屏事件自动暂停采集，唤醒后重置采样基线，杜绝唤醒瞬间虚假峰值。

---

## 📦 安装与使用说明

### 系统要求
- **操作系统**：macOS 13.0 (Ventura) 及以上版本（已验证支持至 macOS 26）
- **处理器架构**：分别提供 **Apple Silicon（M1 / M2 / M3 / M4，`arm64`）** 与 **Intel（`x86_64`）** 独立原生安装包（体积更小，按机型直接选择）
- **权限说明**：日常监控、进程查看、缓存清理与网络诊断均**无需 `sudo` / root 权限**；仅执行「一键修复」或「还原备份」修改系统网络配置时会通过 macOS 原生授权窗口请求管理员密码。

### 快速安装（推荐）
1. 前往本仓库右侧的 **[Releases](../../releases)** 页面，按你的 Mac 芯片下载对应版本（可点左上角 ` → 关于本机` 查看芯片类型）：
   - **M 系列芯片（M1 / M2 / M3 / M4）**：下载 **`PulseBar-v1.2.1-macOS-AppleSilicon-arm64.zip`**
   - **Intel 芯片 Mac**：下载 **`PulseBar-v1.2.1-macOS-Intel-x86_64.zip`**
2. 双击解压，将 **`PulseBar.app`** 拖入 **`/Applications`（应用程序）** 文件夹。
3. 双击启动，软件以纯菜单栏常驻模式（无 Dock 图标）运行，屏幕右上角将立刻出现实时监控数值。

### 首次启动提示「无法验证开发者」或「已损坏」？
由于个人开源发布包采用本地 Ad-Hoc 签名（未经过 Apple Developer ID 付费公证），macOS Gatekeeper 首次打开下载的压缩包可能会拦截。可通过以下任一方式放行：

- **方式一（终端一行命令，推荐）**：将应用拖入 `/Applications` 后，在终端执行：
  ```bash
  xattr -dr com.apple.quarantine /Applications/PulseBar.app
  open /Applications/PulseBar.app
  ```
- **方式二（图形界面）**：在「应用程序」中**右键**点击 `PulseBar.app` → 选择「打开」；若弹窗未显示「打开」按钮，请打开 **系统设置 → 隐私与安全性**，滑到最底部点击 **「仍要打开」**。

### 日常操作速查
| 操作 | 效果 |
| :--- | :--- |
| **左键点击**顶部栏指标 | 打开 / 收起五标签液态玻璃控制面板 |
| **右键点击**顶部栏指标 | 弹出快捷菜单（打开面板 / 垃圾清理一键扫描 / 一键网络体检 / 活动监视器 / 切换风格 / 调整刷新频率 / 退出） |
| 点击「概览」磁盘卡 **「清理」** | 跳转至「清理」页并自动一键查询可释放缓存 |
| 点击「概览」右上角 **`en0 · IP`** | 一键复制本机局域网 IPv4 地址 |
| 点击「概览」右上角 **「网络体检」** | 跳转至「网络诊断」页并自动开始只读体检 |
| 进入「设置」开启 **「登录 macOS 时自动启动」** | 需将 `PulseBar.app` 放入 `/Applications` 后运行即可注册生效 |

### 数据与日志存储位置
- **偏好设置**：`UserDefaults`（`com.pulsebar.app`）
- **网络诊断日志归档**：`~/Library/Logs/PulseBar/`（自动轮转保留最近 20 份）
- **网络修复配置备份**：`~/Library/Application Support/PulseBar/NetworkDoctor/`（`original_backup.env` / `last_backup.env`）

### 彻底卸载
1. 在设置中关闭「登录 macOS 时自动启动」，右键顶部栏退出 PulseBar。
2. 删除 `/Applications/PulseBar.app`。
3. （可选）清理日志与配置：
   ```bash
   rm -rf ~/Library/Logs/PulseBar ~/Library/Application\ Support/PulseBar
   defaults delete com.pulsebar.app 2>/dev/null || true
   ```

---

## 🔧 底层采集口径说明

| 指标 | Apple Silicon (`arm64`) | Intel (`x86_64`) | 统计口径与特性 |
| :--- | :--- | :--- | :--- |
| **CPU 占用** | `host_processor_info` | `host_processor_info` | 逐核 tick 差值，拆分用户 / 系统 / 空闲与分核负载 |
| **CPU 温度** | `IOHIDEventSystemClient`（`AppleSMC` 兜底） | `AppleSMC` 80 字节内核 ABI（`IOHID` 兜底） | 缓存有效传感器列表；面板关闭时仅低频采 CPU 核心温区 |
| **内存占用** | `host_statistics64` + `sysctl` | `host_statistics64` + `sysctl` | 对齐活动监视器：`App + 联动 + 压缩` + 内存压力与 Swap |
| **磁盘占用** | `URLResourceValues` + `IOBlockStorageDriver` | `URLResourceValues` + `IOBlockStorageDriver` | 对齐访达 APFS 可用空间（30s 低频刷新）+ 弹窗内实时读写速率 |
| **实时网速** | `sysctl (NET_RT_IFLIST2)` | `sysctl (NET_RT_IFLIST2)` | 真 64 位字节计数（杜绝 4GB 溢出），支持全物理网卡或仅主路由网卡 |
| **电池功耗** | `IOKit (AppleSmartBattery)` | `IOKit (AppleSmartBattery)` | 健康度、循环次数、实时充放功率（W）、适配器功率与电池温度 |
| **Top 5 进程** | `libproc (PROC_PIDTASKINFO)` | `libproc (PROC_PIDTASKINFO)` | 零子进程采样，仅概览页可见时运行，支持安全 `SIGTERM` 终止 |

---

## 🛠 从源码构建（开发者）

需要 macOS 13.0+ 与 Xcode Command Line Tools（Swift 5.10+）：

```bash
git clone https://github.com/6d616c66/PulseBar.git
cd PulseBar

# 1. 一键分别构建 M 系列 (arm64) 与 Intel (x86_64) 两个独立 Release 压缩包及 SHA-256 校验文件
./scripts/build_app.sh --split --zip

# 2. 单独构建 Apple Silicon (arm64) 或 Intel (x86_64) 包
./scripts/build_app.sh --arm64 --zip
./scripts/build_app.sh --x86_64 --zip

# 3. 构建本机架构、安装到 /Applications 并立即启动
./scripts/build_app.sh --install --run

# 4. 运行自动化单元测试套件（28 项 XCTest，含清理器防越界/防软链/沉睡目录安全测试）
swift test

# 5. 终端硬件与只读垃圾扫描探针自检（不修改系统或删除文件）
./dist/PulseBar.app/Contents/MacOS/PulseBar --probe
./dist/PulseBar.app/Contents/MacOS/PulseBar --probe-junk
```

### 工程结构
```text
PulseBar/
├── .github/workflows/
│   ├── ci.yml                      # push/PR 自动运行 swift test & Release 编译验证
│   └── release.yml                 # 推送 v* Tag 自动构建双架构包并发布 GitHub Release
├── Package.swift
├── Resources/
│   ├── AppIconSource.jpg           # 高分辨率图标原图
│   ├── AppIconPreview.png          # macOS HIG 圆角方框图标预览
│   ├── AppIcon.icns                # 全尺寸应用图标
│   ├── Screenshots/                # 脱敏 @2x Retina 真实仪表盘截图
│   └── NetworkDoctor/              # 内置网络诊断/修复/还原脚本与 10 张官方根证书
├── Sources/
│   ├── PulseBar/                   # PulseBarCore（App / Cleaner / Models / Monitors / NetworkDoctor / UI）
│   └── PulseBarApp/                # 可执行入口
├── Tests/PulseBarTests/            # 28 项自动化 XCTest 单元测试套件
└── scripts/
    ├── build_app.sh                # 一键构建 Apple Silicon / Intel 独立 .app / .zip / SHA256
    └── generate_icon.swift         # CoreGraphics macOS 圆角图标生成器
```

---

## ❓ 常见问题

- **Q：刘海屏 MacBook 顶部菜单栏图标太多，PulseBar 被遮挡怎么办？**
  - 可打开「设置」切换为 **「纯净双行」** 模式，或关闭不需要常驻的模块（如只留实时网速 + CPU/温度，内存和磁盘点开面板查看）。
- **Q：为什么不直接上架 Mac App Store？**
  - 读取 Apple Silicon IOHID 温度传感器、Intel AppleSMC 硬件温度以及执行网络修复脚本均需要关闭 App Sandbox，因此通过 GitHub Releases 开源分发。
- **Q：开启 VPN 后网速会翻倍吗？**
  - 不会。PulseBar 默认只统计物理活跃网卡（`en*` / `pdp_ip*` / `ppp*`），自动排除 `utun*`、`bridge*`、`awdl*`、`lo0` 等虚拟与回环接口；也可在「设置」中切换为 **「仅主路由网卡」**。
