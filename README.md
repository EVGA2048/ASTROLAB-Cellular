<p align="center">
  <img src="docs/assets/wordmark.svg" alt="ASTROLAB Cellular" width="960">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.6.6-2859CC?style=flat-square" alt="Version 0.6.6">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-536275?style=flat-square" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-tested-82996a?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/status-development-74747B?style=flat-square" alt="In development">
</p>

<p align="center">
  <a href="#features">功能</a> · <a href="#hardware">硬件</a> · <a href="#architecture">架构</a> · <a href="#build">编译</a> · <a href="#development">开发状态</a> · <a href="#notes">注意事项</a> · <a href="#english">English</a>
</p>

---

**Cellular** 是 ASTROLAB 的原生 macOS WWAN 管理工具，用于 USB 蜂窝通信模块的配置、网络监测、短信与通话。当前适配移远 RM500U-CNV。

<a id="features"></a>

## 01 / Features

| 模块 | 功能 |
|:--|:--|
| OVERVIEW | 运营商、网络制式、频段、注册状态、IP、信号强度、实时流量 |
| USB | MBIM / ECM / RNDIS / NCM 配置，区分已保存与实际运行模式，重启确认 |
| NETWORK | 射频、首选制式、APN / PDP、频段、NAT 与数据连接 |
| SIM | SIM 状态、IMEI / IMSI / ICCID、号码、Code 128 IMEI 条码 |
| MESSAGES | macOS 短信通知、 PDU 与兼容文本发送、SIM / 模块短信同步、会话归并、号码格式化、长短信分段发送 |
| CALLS | macOS 来电通知、 拨号、接听、挂断、通话记录、实验性 USB PCM 双向音频及本地双轨录音 |
| TERMINAL | AT 命令与响应日志 |

流量监测读取 RM500U 对应网络接口的收发计数，显示实时速率、60 秒历史及累计流量。

<a id="hardware"></a>

## 02 / Hardware

| 项目 | 实机验证 |
|:--|:--|
| 模块 | Quectel RM500U-CNV |
| USB VID / PID | 2C7C / 0900 |
| 固件 | RM500UCNVAAR03A14M2G |
| 主机 | Apple Silicon Mac，macOS |
| AT 通道 | Vendor-specific USB interface 4 |
| 网络接口 | ECM 实机验证；MBIM AT 通信已验证 |
| USB Audio | UAC 8 kHz 单声道输入与输出已枚举 |

<a id="architecture"></a>

## 03 / Architecture

~~~text
               Cellular / SwiftUI
                       |
              Store / AT transport
                       |
             wwanctl / libusb
                       |
             Quectel RM500U-CNV
                 /          \
         USB networking    USB Audio
                |               |
        macOS interface    CoreAudio
        traffic counters    PCM queues
                                |
                        local CAF tracks
~~~

| 组件 | 实现 |
|:--|:--|
| UI | Swift / SwiftUI / AppKit |
| USB | C / libusb 1.0 |
| SMS | PDU 编解码、文本模式、SIM 归属地号码归并 |
| Audio | CoreAudio AudioQueue / AVFoundation |
| Traffic | I/O Registry 接口识别与系统收发计数器 |
| Storage | UserDefaults 本地记录、SIM / 模块短信存储、CAF 文件 |

短信发送记录与通话记录按 SIM 归档，录音保存为本地 CAF 文件。应用不依赖云服务。

<a id="build"></a>

## 04 / Build

macOS 13+，Xcode Command Line Tools，Homebrew libusb。开发平台为 Apple Silicon。

~~~bash
xcode-select --install
brew install libusb
./scripts/build.sh
open "build/ASTROLAB Cellular.app"
~~~

Apple Silicon 发行包：[Releases](https://github.com/EVGA2048/ASTROLAB-Cellular/releases)。可使用 \`./scripts/release.sh\` 构建随包动态库及 ZIP 发行文件。

构建脚本生成应用图标、编译 USB helper 与 SwiftUI 应用，并执行 ad-hoc 签名。

<a id="development"></a>

## 05 / Development

当前版本 **0.6.6**。

| 版本 | 主要变化 |
|:--|:--|
| 0.6.6 | macOS 短信通知、未读计数、通知回复草稿 |
| 0.6.5 | macOS 系统来电通知、接听与拒接、全局来电气泡 |
| 0.6.4 | Cellular 命名、仓库与可复现构建脚本 |
| 0.6.3 | 独立 USB 网络接口实时流量及累计计数 |
| 0.6.2 | 收件人号码格式化与短信内电话识别 |
| 0.6.1 | 会话号码归并、气泡对比度及时区 |
| 0.6.0 | 原生桌面布局与精简配置页 |
| 0.5.1 | 独立 PCM 队列与自动音频连接 |
| 0.5.0 | Apple Messages 式短信布局、重启交互及状态栏 |
| 0.4.0 | UAC、音频桥接、双轨录音及短信接收配置 |
| 0.3.0 | 会话、长短信分段、拨号与通话记录 |
| 0.2.0 | IMEI 条码、短信及电话原型 |
| 0.1.0 | macOS USB AT 通信及 WWAN 配置 |

<a id="notes"></a>

## 06 / 可能需要的注意事项

<details>
<summary>网络、兼容性与当前开发状态</summary>

- macOS 可能将 ECM 选为默认出口。仅使用短信和电话时，可在网络设置中将 Wi-Fi 排在模块之前，或停用模块的网络服务。流量统计为接口收发量，并非运营商账单。
- ECM 流量统计及 MBIM AT 通信已测试；NCM / RNDIS 取决于系统驱动。其他模块、固件和 Intel Mac 待测试，Windows 版本待开发。
- 部分网络的国际短信收发、双向通话音频仍在调试；接收长短信暂未自动合并。「已提交」为模块发送回执。
- 本地构建未经过 Apple 公证。分享 AT 日志前可先隐藏设备识别号码及短信内容。

- 来电监测需保持应用运行且主窗口打开；系统横幅取决于通知权限与专注模式。通话等待暂仅提示。

</details>

### Third-party components

[libusb](https://github.com/libusb/libusb) 适用 LGPL-2.1-or-later；开发构建使用本地 libusb；发行包内置动态链接版 libusb 1.0.30，附对应源码及许可证。Cellular 源码许可证暂未确定。

<a id="english"></a>

## English

Cellular is a native macOS WWAN management utility by ASTROLAB, currently adapted to the Quectel RM500U-CNV. It provides USB network mode configuration, cellular and SIM diagnostics, interface traffic monitoring, SMS conversations, call control and experimental USB audio with local two-track recording.

Built with SwiftUI, libusb and CoreAudio. The current development platform is Apple Silicon. See [Notes](#notes) for compatibility and development status.

---

<p align="center"><sub>ASTROLAB / Cellular</sub></p>
