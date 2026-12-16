# Status Trio Redmi

个人维护的 macOS 菜单栏应用。基于 [Status Trio v1.12.0](https://github.com/lingyired/status-trio/tree/v1.12.0)，在原生 Mi Monitor 音频输出上显示 Redmi G Pro 32U 的真实媒体音量。顶部百分比、设备行和菜单栏圆弧共享读数。音量条支持拖动，面板和菜单栏跟随显示器静音状态，其他音频设备沿用上游逻辑。

## 开发入口

- [音量状态与事件处理](Sources/StatusTrioCore/Monitoring/VolumeMonitor.swift)负责路由、请求合并、设备切换和休眠时的结果失效。[USB 读取](Sources/StatusTrioCore/Monitoring/RedmiVolumeReader.swift)负责核验配对设备与解析返回值。
- [音量面板](Sources/StatusTrioCore/Presentation/Panel/AudioPanelMapper.swift)、[图标](Sources/StatusTrioCore/Presentation/Icon/IconPresentationMapper.swift)、[原生界面](Sources/StatusTrioCore/UI/)和 [Redmi 验证](Tests/Redmi/)均在此仓库维护。上游文档见 [README.upstream.md](README.upstream.md)。
- [mac-control](https://github.com/AdamSuperTramp/mac-control/tree/main/devices/redmi-g-pro-32u/status-trio) 负责 USB 配对、设备控制与 MacBook 快捷键。独立编译不要求检出 mac-control。实机读数仍需已有的配对记录。

## 本地构建和验证

在 Apple Silicon Mac 上，使用 Swift 6、Command Line Tools 和本机 macOS 26.5 SDK。在仓库根目录执行以下命令。

```sh
bash build.sh
bash check.sh
```

构建只写工程内的缓存和 `dist/Status Trio Redmi.app`，不安装、不启动、不写应用偏好。使用本地签名，保持应用标识 `com.lingsmbp.StatusTrio.dev.redmiair` 和开发标识 Redmi USB Mute，不带正式更新源或高权限电源助手。不要在运行 dist 产物时重新构建。

首次运行按 SHA-256 校验并解压 Sparkle 2.9.6。打包优先从签名通过的同版本官方应用复用图标与移动设备电量组件。官方应用不在或版本不一致时，脚本从固定版本 DMG 只读加载资源。可用 `REDMI_USE_DMG=1 bash build.sh` 验证该路径。编译不需要开发者证书。下载缓存、构建产物和本地偏好不入库。

检查脚本要求当前输出已是 Mi Monitor，显示器通过 USB 配对并已授权本机 ADB。脚本使用单独的测试通知名，避免让日用应用收到合成按键事件。覆盖显隐、连续请求、模拟休眠、设备切换、真实读数、面板与圆弧，默认不执行实机音量写入。需要验证滑块写入时，执行 `REDMI_VERIFY_WRITE=1 bash check.sh`，会降一格并恢复。上游完整 XCTest 需要完整 Xcode。

## 与 mac-control 的边界

1. 只在指定原生输出下读取。校验 USB 型号、VID/PID、唯一序列号和本机 `~/Projects/mac-control/.state/redmi-usb.sha256` 后，使用 `/opt/homebrew/bin/adb` 定向复核型号并读取媒体音量。配对文件由 mac-control 独立维护，切勿入库。未配对时显示不可用。
2. MacBook 的 Hammerspoon 处理 F10/F11/F12。操作成功后，发送者 `org.hammerspoon.Hammerspoon` 发布无载荷的 `com.lingsmbp.StatusTrio.dev.redmiair.volumeChanged`，应用按需重新读取。通知不能指定目标、传入音量或触发写入。遥控器调节后可重新展开面板校正。
3. 不增加周期查询。子进程读取预算 1.1 秒，普通面板成功后合并 350 毫秒内的重复请求，失败后冷却 2 秒。按键通知绕过面板冷却，读取起点间隔至少 200 毫秒，最多一个在途请求及一个待处理刷新。

滑块仅在已验证的 OS3.0.120.0.UFFMAMN 固件上启用。读写前核对 USB 配对、型号与固件，使用实机 framework 中确认的音频接口设置媒体音量，随后读回。拖动立即响应，最多一个 USB 操作和一个待处理目标。每次实际写入时请求显示器弹出原生音量浮层。确认的快捷键通知会丢弃未发送的拖动目标并重新读取。无额外轮询或常驻进程。

静音按钮通过同一条已配对的 USB 路径发送一次静音切换，并读回媒体流的 Muted 标志。F10 使用现有快捷键路径，确认执行后发同一个刷新通知。标志读取失败时显示为不可用。可用 `REDMI_VERIFY_MUTE=1 bash check.sh` 验证实机切换和恢复。

## 来源与回退

迁移自 mac-control 的 `945ac89` 与 `cc8fe5d`。上游源包 SHA-256 为 `7596c2468d8657769502e983a84a0c720a5dd50af11dfb2a346299bcce23f7e0`。本仓库直接保存应用源码，已包含 Redmi 音量、资源加载与构建适配。原许可与声明见 [LICENSE](LICENSE) 和 [NOTICE](NOTICE)。上游发布工作流在 docs/upstream/workflows 存档，不会在本仓库自动发布。

日用应用位于 `/Applications/Status Trio Redmi.app`，登录项指向此路径，与本仓库及 dist 产物分开。官方版已卸载，回退时需先恢复官方应用，再退出日用版并切换登录项。应用偏好按不同标识独立保存。不要因迁移工程而变更登录项、重设权限或覆盖现用包。

## 双屏亮度验证

内建屏使用 DisplayServices。Mi Monitor 按 EDID UUID 匹配，通过同级 mac-control 工程的 devices/redmi-g-pro-32u/usb_brightness.py 操作配对 USB 背光，独立于当前音频输出。拖动期间只保留最新待写目标。亮度面板打开时，Ctrl-F1/F2 成功通知会取消待写目标并触发读回。遥控器操作后重新打开面板刷新。

两屏都连接时运行 REDMI_BRIGHTNESS_ONLY=1 bash check.sh 检查面板行及实际读数。加 REDMI_VERIFY_BRIGHTNESS=1 会小幅调整两块屏幕并恢复，验证原生亮度变化和外屏通知。

## 屏下灯

亮度区的笔记本和显示器共用第一行的显示设置入口。Redmi 行下方点灯泡开关，点箭头选择照明、纯色、同色或七彩。照明与纯色可调 15 档，鼠标每格一档，滚动遵循现有面板开关。仅展开可见面板时刷新，拖动本地即时显示，最多一项在途和一个最新待写目标。未确认时点刷新读取设备配置，不能据此证明灯带的光输出。需要同级 mac-control 的 usb_lamp.py 与 lamp/RedmiLamp.jar。无轮询，无常驻灯控服务。

测试使用 `RedmiLampTests`，模拟写入，不会切换设备灯效。

### 面板响应

同时请求亮度与屏下灯时，共用一次已配对 USB 的设置查询，完成后不复用旧请求。两项背光设置都有效且一致时先显示临时读数，约 1.25 秒后面板仍可见才启动一次真实硬件复核。若两项一起滞后，首屏可能短暂显示旧值。冲突时直接取硬件值，键盘和滑块写后仍走原有硬件确认。屏下灯拖动和滚轮合并 90 毫秒内的连续变化，松手、收面板或模式切换会立即提交待写值。在途写操作结束前只保留最新目标。灯效切换仍受设备执行时间影响。
