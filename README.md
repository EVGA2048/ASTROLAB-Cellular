<p align="center">
  <img src="docs/assets/wordmark.svg" alt="ASTROLAB Cellular" width="960">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.6.4-2859CC?style=flat-square" alt="Version 0.6.4">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-536275?style=flat-square" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-tested-82996a?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/status-development-74747B?style=flat-square" alt="In development">
</p>

<p align="center">
  <a href="#features">功能</a> · <a href="#hardware">硬件</a> · <a href="#architecture">架构</a> · <a href="#build">编译</a> · <a href="#development">开发状态</a> · <a href="#english">English</a>
</p>

---

**Cellular** 是 ASTROLAB 的原生 macOS WWAN 管理工具，用于 USB 蜂窝通信模块的配置、网络监测、短信与通话。当前适配移远 RM500U-CNV（RM500U 中国版本）；Windows 版本尚未实现。

<a id="features"></a>

## 01 / Features

| 模块 | 功能 |
|:--|:--|
| OVERVIEW | 运营商、网络制式、频段、注册状态、IP、信号强度、实时流量 |
| USB | MBIM / ECM / RNDIS / NCM 配置，区分已保存与实际运行模式，重启确认 |
| NETWORK | 射频、首选制式、APN / PDP、频段、NAT 与数据连接 |
| SIM | SIM 状态、IMEI / IMSI / ICCID、号码、Code 128 IMEI 条码 |
| MESSAGES | PDU 与兼容文本发送、SIM / 模块短信同步、会话归并、号码格式化、长短信分段发送 |
| CALLS | 拨号、接听、挂断、通话记录、实验性 USB PCM 双向音频及本地双轨录音 |
| TERMINAL | AT 命令与响应日志 |

流量监测按 RM500U 对应的 macOS 网络接口读取系统计数器，显示 60 秒历史及本次累计，不主动测速。ECM 已验证；其他模式需要主机驱动枚举网络接口。

**连接 Wi-Fi 不等于默认路由走 Wi-Fi。** ECM 可能被 macOS 优先选为默认网络出口。若希望仅使用模块的短信及电话功能，可在系统网络设置中调整服务顺序，或停用其数据网络服务。统计值为接口流量，不是运营商计费数据。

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

目前底层 USB 匹配规则针对该型号与接口，其他 RM500 系列变体、不同固件以及其他厂商模块均未验证。协议列表中的 RNDIS / NCM 配置支持不代表 macOS 已提供相应驱动。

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

短信发送记录及通话记录按 SIM 区分，录音仅在用户主动确认后保存在本机。应用不依赖云服务。开发版本并非加密通信工具，导出数据和 AT 日志可能包含个人信息。

<a id="build"></a>

## 04 / Build

macOS 13+，Xcode Command Line Tools，Homebrew libusb。当前在 Apple Silicon 实机编译，Intel Mac 尚未验证。

~~~bash
xcode-select --install
brew install libusb
./scripts/build.sh
open "build/ASTROLAB Cellular.app"
~~~

构建脚本生成应用图标、编译 USB helper 与 SwiftUI 应用并执行临时签名；尚未进行 Apple 公证。仓库不包含预编译应用或用户数据。

<a id="development"></a>

## 05 / Development

当前版本 **0.6.4**。

| 版本 | 主要变化 |
|:--|:--|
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

开发限制：国际短信在部分网络下仍有收发异常；实际双向通话音频尚待验证；接收长短信暂未自动合并；其他模块、Windows 及未测试网络模式不保证兼容。发送成功回执仅代表已提交，不保证送达。

### Third-party components

[libusb](https://github.com/libusb/libusb) 适用 LGPL-2.1-or-later；本仓库构建依赖用户本地安装的 libusb，暂不发布静态链接二进制。Cellular 源码许可证暂未确定。

<a id="english"></a>

## English

Cellular is a native macOS WWAN management utility by ASTROLAB, currently adapted to the Quectel RM500U-CNV. It provides USB network mode configuration, cellular and SIM diagnostics, interface traffic monitoring, SMS conversations, call control and experimental USB audio with local two-track recording.

Built with SwiftUI, libusb and CoreAudio. ECM and AT communication in MBIM have been tested on Apple Silicon. International SMS delivery and end-to-end call audio are still under investigation. Other modem variants and Windows support are not yet validated.

---

<p align="center"><sub>ASTROLAB / Cellular</sub></p>
