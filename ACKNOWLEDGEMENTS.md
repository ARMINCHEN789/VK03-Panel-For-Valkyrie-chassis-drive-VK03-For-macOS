# 致谢 / Acknowledgements

## 原作者与上游项目

**本仓库是 [Archibald-Lewis/vk03-panel](https://github.com/Archibald-Lewis/vk03-panel) 的衍生版本（fork），不是原创项目。**

- 原仓库：<https://github.com/Archibald-Lewis/vk03-panel>
- 原作者发布页 / Releases：<https://github.com/Archibald-Lewis/vk03-panel/releases>
- Windows 版镜像：<https://gitee.com/archibald-lewis/vk03-panel-macos>
- 配套 Stats 补丁：<https://github.com/Archibald-Lewis/stats-hackintosh-patches>

原作者完成了这个项目绝大部分、也是最困难的工作：逆向并实现了 VK03 机箱 USB 副屏的显示传输协议、MS912C 初始化与 EDID/面板校验、USB/HID 双通道触控、原生 Swift / AppKit 菜单栏应用、Now Playing 与系统音量控制、Stats 数据接口约定、完整的 .NET / WPF Windows 版、构建脚本、图标、文档以及 MIT 许可的确立。没有这些基础工作，后面的一切都无从谈起。

本分支只在原版之上做了**增量适配**，没有改动 upstream 的核心传输与触控实现：

| 版本 | 相对上游的改动 |
|---|---|
| 1.3.0 | 重绘深浅色界面与应用图标；新增触摸可进入的硬件信息页、电源控制页；新增用户态指标导出器 `tools/VK03MetricsExporter.swift`，不依赖打补丁的 Stats |
| 1.3.1 | 新增 `src/AudirvanaBridge.swift`，接入 Audirvana Studio 的 AppleScript 字典与曲库封面；重绘媒体卡 |
| 1.3.2 | 修复重启后中文曲名乱码；新增 `src/AudirvanaUPnP.swift`，通过本地 UPnP 服务控制 Audirvana 软件音量；授权失败自动恢复 |

上游代码按 MIT 许可使用，原始版权归原作者及上游贡献者所有；本仓库 `LICENSE` 与上游保持一致，各第三方组件的许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。**本分支的预编译包同样未经 Apple 公证，为 ad-hoc 签名；如需官方版本，请前往原作者 [Releases 页面](https://github.com/Archibald-Lewis/vk03-panel/releases)。**

## 其他上游项目

同样感谢：

- [codehz/msdisplay](https://github.com/codehz/msdisplay) —— USB 显示协议研究参考
- [exelban/Stats](https://github.com/exelban/stats) —— macOS 硬件监控数据来源与 JSON 接口约定
- [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) —— MediaRemote 适配框架（BSD 3-Clause）
- [libusb](https://libusb.info/) —— USB 访问（LGPL-2.1-or-later）
- Audirvana Studio —— 本分支的媒体与音量接入基于其公开的 AppleScript 字典与本地 UPnP MediaRenderer 服务

本分支是社区自发适配，与上述项目、Apple 及机箱厂商均无隶属或官方合作关系。

---

## English

**This repository is a derivative (fork) of [Archibald-Lewis/vk03-panel](https://github.com/Archibald-Lewis/vk03-panel), not an original project.**

The upstream author did the overwhelming majority of the hard work: reverse-engineering and implementing the USB display transport for the VK03 case screen, MS912C initialization and EDID/panel validation, USB and HID touch input, the native Swift/AppKit menu-bar application, Now Playing and system volume controls, the Stats JSON feed contract, the complete .NET/WPF Windows build, build scripts, icons, documentation and the MIT license. None of the work below would exist without it.

- Upstream repository: <https://github.com/Archibald-Lewis/vk03-panel>
- Original releases: <https://github.com/Archibald-Lewis/vk03-panel/releases>
- Companion Stats patch: <https://github.com/Archibald-Lewis/stats-hackintosh-patches>

This branch only adds incremental adaptations on top of the upstream code (1.3.0: redesigned light/dark UI, hardware and power pages, user-space metrics exporter; 1.3.1: Audirvana Studio bridge and redesigned media card; 1.3.2: reboot-proof CJK metadata and UPnP volume control). Upstream transport and touch implementations are unchanged.

Upstream code is used under the MIT license and its original copyright remains with the upstream author and contributors. The prebuilt app in this branch is ad-hoc signed and not notarized; for official builds please use the [upstream Releases page](https://github.com/Archibald-Lewis/vk03-panel/releases).

Thanks also to [codehz/msdisplay](https://github.com/codehz/msdisplay), [exelban/Stats](https://github.com/exelban/stats), [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) and [libusb](https://libusb.info/). This is a community adaptation and is not affiliated with Apple, Stats, Audirvana, the case vendor or any upstream maintainer.
