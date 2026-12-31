# VK03 Panel

![VK03 机箱副屏实机画面（1.3.3，Audirvana Studio 播放中）](screenshots/live-audirvana.png)

[上游原仓库](https://github.com/Archibald-Lewis/vk03-panel) · [原作者 Releases](https://github.com/Archibald-Lewis/vk03-panel/releases) · [Gitee](https://gitee.com/archibald-lewis/vk03-panel-macos) · [配套补丁](https://github.com/Archibald-Lewis/stats-hackintosh-patches) · [English](README.en.md)

把瓦尔基里 VK03 机箱上的 USB 触控副屏变成 macOS 监控与触控面板：CPU / 内存 / GPU 实时读数、正在播放的音乐、音量与播放控制，以及触摸可进入的硬件信息页和电源控制页。

## 项目简介

> **这只是我为自己这台电脑做的修改版，不是官方版本。**
> 一切基础都来自原作者 **Archibald-Lewis** 的 [vk03-panel](https://github.com/Archibald-Lewis/vk03-panel)。我的改动只是为了让**我自己这台机器**能用、好用：Intel i5-14600KF / 48 GB DDR5 / RX 6900 XT 仿冒 W6900X 的黑苹果、macOS 26 Tahoe，外接卷上的本地 FLAC 曲库由 Audirvana Studio 播放。界面、指标数据源和播放器接入都按这台机器的实际环境调整过，**没有在别的配置上验证，也不保证适配其他电脑**。要官方、经过验证的版本，请到 [原作者 Releases 页面](https://github.com/Archibald-Lewis/vk03-panel/releases)。

### 原作者与上游项目

[Archibald-Lewis](https://github.com/Archibald-Lewis) 的 [vk03-panel](https://github.com/Archibald-Lewis/vk03-panel)（MIT 许可，另有 [Gitee 镜像](https://gitee.com/archibald-lewis/vk03-panel-macos) 与 [配套 Stats 补丁](https://github.com/Archibald-Lewis/stats-hackintosh-patches)）是这个项目的源头。原作者完成了绝大部分、也是最困难的工作：

- 逆向并实现 VK03 机箱 USB 副屏的显示传输协议、MS912C 初始化与 EDID / 面板型号校验
- USB / HID 双通道触控、方向设置、断线重连
- 原生 Swift / AppKit 菜单栏应用、Now Playing、系统音量与按住锁屏
- Stats 数据接口约定，以及完整的 .NET / WPF Windows 版
- 构建脚本、图标、文档与 MIT 许可

**本分支没有改动上游核心的显示与触控实现**，只是在其上做了增量适配：

| 版本 | 相对上游的改动 |
|---|---|
| 1.3.0 | 深浅色界面与应用图标重绘；触摸可进入的硬件信息页、长按确认的电源控制页；不依赖打补丁 Stats 的用户态指标导出器 |
| 1.3.1 | Audirvana Studio 直连（曲目 / 封面 / 播放控制），媒体卡重绘 |
| 1.3.2 | 修复重启后中文曲名乱码；通过本地 UPnP 控制 Audirvana 软件音量；自动化授权自愈 |
| 1.3.3 | 内置「科技蓝（原版）」与「手绘星空」两套可切换主题；不再自动拉起 Audirvana Studio |

完整致谢与改动对照见 [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md)，版本详情见 [CHANGELOG.md](CHANGELOG.md)。**原始代码采用 MIT 许可、版权归原作者所有**；官方预编译包请前往 [原作者 Releases 页面](https://github.com/Archibald-Lewis/vk03-panel/releases)。

### 软件截图

| 深色主界面 | 浅色主界面 |
|---|---|
| ![深色主界面](assets/demo-dark.png) | ![浅色主界面](assets/demo-light.png) |
| 硬件信息页 | 电源控制页 |
| ![硬件信息页](screenshots/hardware-dark.png) | ![电源控制页](screenshots/power-dark.png) |

<p align="center"><img src="screenshots/app-icon.png" width="160" alt="应用图标"><br><sub>应用图标</sub></p>

四张界面图由程序用合成数据渲染，不读取任何硬件、账户或播放信息；顶部第一张是副屏实机画面。

## 选择平台

| 平台 | 源码与使用说明 | 构建入口 |
|---|---|---|
| Windows 11 | [Windows 版](windows/README.md) · .NET / WPF | `cd windows` 后运行 `./build.ps1` |
| macOS 26 | 本页下方 · Swift / AppKit | 仓库根目录运行 `bash build.sh` |

## 主题说明（1.3.3 起，1.3.4 新增动效主题）

内置七套主题，**均随昼光 / 星夜外观自动切换**，选择保存在本机偏好设置中，重启后保留；主题切换只在桌面端进行，不在副屏触控上提供入口，避免误触。

| 主题 | 风格 | 深色 | 浅色 |
|---|---|---|---|
| **科技蓝（原版）** `tech` | 默认主题。原版深蓝渐变 + 半透明玻璃卡片 + 蓝色高亮与实时负载曲线 | ![科技蓝深色](screenshots/theme-tech-dark.png) | ![科技蓝浅色](screenshots/theme-tech-light.png) |
| **手绘星空** `sketch` | 梵高手绘星空底图（内置深 / 浅两套 960×360 背板）+ 暖色纸片标签 + 手绘双描边 + 手写字体与金色星点 | ![手绘星空深色](screenshots/theme-sketch-dark.png) | ![手绘星空浅色](screenshots/theme-sketch-light.png) |
| **星云动效** `nebula` | 1.3.4 新增。ROG 动态主题之一：109 帧暗色流光星空 GIF + 手绘星空那套双描边界面；推帧 5 fps | ![星云动效星夜](screenshots/theme-nebula-handdrawn-dark.gif) | ![星云动效昼光](screenshots/theme-nebula-handdrawn-light.png) |
| **ROG 赤焰** `rog` | 1.3.4 新增。ROG 动态主题之二：90 帧 ROG 金属 LOGO / 赤红火焰 GIF + 同一套手绘仪表面板；推帧 5 fps | ![ROG 赤焰星夜](screenshots/theme-rog-night.gif) | ![ROG 赤焰昼光](screenshots/theme-rog-day.gif) |
| **ROG 光脉** `pulse` | 1.3.4 新增。ROG 动态主题之三：43 帧红色发光电路光脉 GIF + 同一套手绘仪表面板；推帧 5 fps | ![ROG 光脉星夜](screenshots/theme-pulse-night.gif) | ![ROG 光脉昼光](screenshots/theme-pulse-day.gif) |
| **ROG 银辉** `silver` | 1.3.4 新增。ROG 动态主题之四：102 帧银白金属 ROG 大字 + 紫粉 AURA 灯效 GIF + 同一套手绘仪表面板；推帧 5 fps | ![ROG 银辉星夜](screenshots/theme-silver-night.gif) | ![ROG 银辉昼光](screenshots/theme-silver-day.gif) |
| **ROG 星瞳** `eye` | 1.3.4 新增。ROG 动态主题之五：ROG LOGO 极轻微呼吸，星光从 LOGO 最亮处向外飞散，全屏大小不一微闪星点异步闪烁，72 帧 / 6 秒无缝循环 + 同一套手绘仪表面板；推帧 5 fps | ![ROG 星瞳星夜](screenshots/theme-eye-night.gif) | ![ROG 星瞳昼光](screenshots/theme-eye-day.gif) |

切换方式：菜单栏显示器图标 →「副屏主题」/「副屏外观」；或打开「副屏设置…」窗口顶部的「副屏主题」与「昼光/星夜模式」下拉框。切换即时生效，当前页面保持不变。1.3.4 起外观可独立于系统设为「跟随系统」「昼光模式」「星夜模式」，并保存在本机偏好中。详细见 [docs/THEMES.md](docs/THEMES.md)。预览图均以合成数据渲染，不读取硬件、账户或播放信息。

Windows 版已在 Ryzen 7 9700X + RTX 5070 / MCVKC03 实机验证；触屏使用 USB 直读，支持音量、播放控制和按住锁屏。当前硬件界面参考 Windows 11 任务管理器性能页。

![Windows 深色界面，演示数据](windows/assets/demo-win11-dark.png)

## macOS 版

[English](README.en.md) · [构建说明](docs/BUILD.md) · [数据接口](docs/METRICS.md) · [来源与许可](THIRD_PARTY_NOTICES.md)

CPU 温度和频率、内存、GPU 负载、正在播放的音乐，再加上伸手就能点的音量和播放控制。界面跟随系统深浅色，关闭设置窗口后继续在菜单栏运行。

## 预编译安装

本分支 1.3.3 的预编译包见 [本仓库 Releases](https://github.com/ARMINCHEN789/VK03-Panel-For-Valkyrie-chassis-drive-VK03-For-macOS/releases)；**官方版本请到 [原作者 Releases 页面](https://github.com/Archibald-Lewis/vk03-panel/releases/latest)**。[安装、签名与兼容性说明](docs/INSTALL.md)

x86_64 版，只在我自己这台 Intel i5-14600KF + RX 6900 XT（仿冒 W6900X）黑苹果上实机验证；ad-hoc 签名、未经 Apple 公证，其他配置未验证。


## 已实现

- 原生 Swift / AppKit 应用，面向 macOS 26 Tahoe。
- 从定制 Stats 读取监控数据，不重复采集传感器。
- 触屏调节音量、静音、切歌、播放暂停；按住 1.2 秒锁屏。
- 系统 Now Playing 状态；系统封面缺失或全黑时，尝试从 Apple 曲库匹配。
- USB 断连自动重连，触控支持 HID 与 USB 直读两条路径。
- 方向设置，以及可关闭的登录自启。

## 支持范围

上游项目在 AMD Ryzen 7 9700X（8 核 16 线程）+ GeForce RTX 5070 + 32 GB 内存的 macOS 26 黑苹果上实机验证；**本分支 1.3.3 只在我自己这台 Intel i5-14600KF + 48 GB DDR5 + RX 6900 XT（仿冒 W6900X）、macOS 26.7.3 的黑苹果上验证过**，其他机器能否正常工作未测。显示设备为 `345f:9132`，面板 `MCVKC03`，MS912C，原生分辨率 `360 × 960`，横向使用时为 `960 × 360`；触摸设备为 `374a:a401`。

这是一款监控面板。它不提供可拖入普通窗口的扩展桌面。相同外观的小屏可能使用不同控制器；程序会检查芯片、EDID 和面板型号，匹配失败时停止初始化。当前实测使用 90° 横向，其他安装方向的触控映射仍需实机验证。Apple Silicon 尚未验证。

## 从源码构建

需要 macOS 26、包含 macOS 26 SDK 的 Xcode 或 Command Line Tools、Python 3，以及 libusb：

```bash
brew install libusb
bash build.sh
```

产物为 `build/VK03 Panel.app`。构建脚本从源码生成应用、图标与播放器助手，不依赖预装应用模板。它只构建，不安装、不启动、不修改 EFI。[更多构建选项](docs/BUILD.md)

硬件监控需要另一个发布包 `stats-hackintosh-patches` 中的 Stats 数据导出补丁。普通版 Stats 尚不提供此接口；没有数据时读数显示为破折号。

**1.3.0 起也可使用本仓库自带的导出器**：`tools/VK03MetricsExporter.swift`（安装脚本 `tools/install-exporter.sh`）。它在用户态从 `host_statistics`、`sysctl`、AppleSMC、Intel Power Gadget 和 `IOAccelerator/PerformanceStatistics` 采集数据，按同一 JSON 接口写入 `~/Library/Application Support/Stats/VK03Panel/`。应用会把导出器打包进 app，并在数据中断时自动拉起，无需替换官方 Stats、无需内核扩展、无需改动 EFI 或 OpenCore 配置。已在 Intel i5-14600KF + RX 6900 XT（仿冒 W6900X）上实机验证。

**1.3.1 起支持 Audirvana Studio 直连**：普通版面板依赖的系统 Now Playing 通道读不到 Audirvana 的曲目，因此新增 `src/AudirvanaBridge.swift`，通过 Audirvana 自带的 AppleScript 字典读取曲名、艺术家、专辑、时长、播放位置和播放状态，并把底部上一曲 / 播放暂停 / 下一曲直接连到它的 `previous track` / `playpause` / `next track`；系统媒体键作为免授权兜底。封面取自 Audirvana 自己的曲库数据库（`ALBUMS.frontcover_image_id` → `IMAGES.data`），位于用户目录、换碟自动跟随，另支持曲目同目录图片。首次启动会请求一次 macOS「自动化」授权（允许一次即可，之后按 bundle id 长期有效）；菜单栏显示器图标里有「连接 Audirvana Studio…」可手动重试。未授权时仍会用 `lsof` / `ffprobe` 显示当前播放文件，播放按钮通过媒体键照常可用。

**1.3.2 修复重启后的两个问题**：登录自启的 launchd 环境没有 UTF-8 locale，`lsof` 会把中文路径转义成 `\xNN` 字面串，媒体卡因此显示乱码。现在为子进程显式设置 `LANG` / `LC_ALL`，并解码残留转义；未授权兜底也补上时长与艺术家 / 专辑。另外本机 DAC 没有硬件音量、Audirvana 用软件音量，原来的 CoreAudio 调节对它无效；新增 `src/AudirvanaUPnP.swift` 通过 Audirvana 自带的本地 UPnP `RenderingControl` 服务（`SetVolume` / `SetMute` / `GetVolume`）读写音量，端口从 `lsof` 动态发现，重启或换 IP 自动跟随，系统音量媒体键作辅助与兜底。音量条现在显示真实百分比，拖动可精确设定。直连授权若在登录时因 Audirvana 尚未就绪而失败，会低频自动重试恢复，不会一直停在文件兜底。

**1.3.3 不再自动拉起 Audirvana Studio**：所有 AppleScript 读取与控制都先检查播放器是否在运行；登录自启或只打开副屏监控时，Audirvana 保持关闭，媒体卡也不加载其播放信息。请手动打开 Audirvana Studio，副屏检测到它运行后会自动请求一次「自动化」授权并载入曲目 / 封面 / 音量；退出播放器后旧曲目自动清空。同时新增「科技蓝（原版）」与「手绘星空」两套可切换主题，详见上方[主题说明](#主题说明13-起)。

## 使用

连接匹配的小屏后，打开应用，在菜单栏的显示器图标中选择"副屏设置"。当前实测方向为 90°。勾选"登录后自动启动"可启用自启，取消即可关闭。

1.3.0 的触控交互：点按 CPU / 内存 / GPU 任意卡片进入「硬件信息」页；点底部「电源」进入「电源控制」页，长按 1.2 秒执行睡眠 / 重启 / 关机，点「取消」或「返回」不执行任何操作；二级页点任意处返回主界面。首次执行电源动作时，macOS 会弹出「自动化」授权，允许一次即可。界面外观跟随系统深浅色，右上角显示版本号。

实体屏幕观感会受面板和拍摄条件影响；界面预览见上方「软件截图」。

## 资源与已知限制

此前实机版本在 30 秒后台采样中，主程序加播放器助手平均约占 **1.6% 单核 CPU、118 MiB 内存**，不含 Stats。它是一次短测，不能代表所有设备和长期运行结果。

界面目前为中文。监控项目取决于 Stats 和对应驱动实际提供的数据；不提供的传感器不会凭空补出。封面匹配可能找不到或匹配错误，也不会修复系统原生播放面板中的黑图。系统私有 MediaRemote 接口可能随 macOS 更新变化。

## 数据与网络

监控数据在本机用户目录交换。封面备用查询会向 Apple 搜索接口发送歌手和专辑名，并下载匹配图片；图片缓存在本机，最多 32 张。应用没有自己的遥测服务器。详情见[数据接口与本地文件](docs/METRICS.md)。

## 反馈和贡献

遇到问题时，请提供 macOS 版本、CPU 架构、显示与触摸设备的 VID/PID，以及具体表现。请勿上传完整 EFI、设备序列号、账户数据或未经清理的系统日志。

欢迎补充其他同控制器面板的测试、触控方向适配和英文界面。有用的话，欢迎点个 Star，让更多同款机箱用户找到它。

## 致谢与许可

**首先、也是最主要地感谢原作者 [Archibald-Lewis](https://github.com/Archibald-Lewis)** 和他的 [vk03-panel](https://github.com/Archibald-Lewis/vk03-panel)（[原作者 Releases 页面](https://github.com/Archibald-Lewis/vk03-panel/releases)）。USB 显示协议、触控、原生 macOS 应用、Windows 版、构建脚本、文档与 MIT 许可全部出自上游；本仓库只是站在这些工作之上的增量适配。完整致谢与改动对照见 [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md)。

原生面板代码采用 MIT 许可。同时感谢 [codehz/msdisplay](https://github.com/codehz/msdisplay) 的 USB 协议研究、[exelban/Stats](https://github.com/exelban/stats)、[MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) 和 [libusb](https://libusb.info/)。各第三方组件保留原作者与许可证，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
