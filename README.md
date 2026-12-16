# Status Trio Redmi

个人维护的 macOS 菜单栏应用。基于 [Status Trio v1.12.0](https://github.com/lingyired/status-trio/tree/v1.12.0)，在原生 Mi Monitor 音频输出上显示 Redmi G Pro 32U 的真实媒体音量。顶部百分比、设备行和菜单栏圆弧共享读数。本分支保留迁移时的[滑块测试代码](docs/redmi-slider-migration.md)，在指定固件上允许调节音量，静音保留只读，其他音频设备沿用上游逻辑。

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

构建只写工程内的缓存和 `dist/Status Trio Redmi.app`，不安装、不启动、不写应用偏好。使用本地签名，保持应用标识 `com.lingsmbp.StatusTrio.dev.redmiair` 和开发标识 Redmi USB Slider，不带正式更新源或高权限电源助手。不要在运行 dist 产物时重新构建。

首次运行按 SHA-256 校验并解压 Sparkle 2.9.6。打包优先从签名通过的同版本官方应用复用图标与移动设备电量组件。官方应用不在或版本不一致时，脚本从固定版本 DMG 只读加载资源。可用 `REDMI_USE_DMG=1 bash build.sh` 验证该路径。编译不需要开发者证书。下载缓存、构建产物和本地偏好不入库。

检查脚本要求当前输出已是 Mi Monitor，显示器通过 USB 配对并已授权本机 ADB。脚本使用单独的测试通知名，避免让日用应用收到合成按键事件。覆盖显隐、连续请求、模拟休眠、设备切换、真实读数、面板与圆弧，不执行音量写入。上游完整 XCTest 需要完整 Xcode。

## 与 mac-control 的边界

1. 只在指定原生输出下读取。校验 USB 型号、VID/PID、唯一序列号和本机 `~/Projects/mac-control/.state/redmi-usb.sha256` 后，使用 `/opt/homebrew/bin/adb` 定向复核型号并读取媒体音量。配对文件由 mac-control 独立维护，切勿入库。未配对时显示不可用。
2. MacBook 的 Hammerspoon 处理 F11/F12。操作成功后，发送者 `org.hammerspoon.Hammerspoon` 发布无载荷的 `com.lingsmbp.StatusTrio.dev.redmiair.volumeChanged`，应用按需重新读取。通知不能指定目标、传入音量或触发写入。遥控器调节后可重新展开面板校正。
3. 不增加周期查询。子进程读取预算 1.1 秒，普通面板成功后合并 350 毫秒内的重复请求，失败后冷却 2 秒。按键通知绕过面板冷却，读取起点间隔至少 200 毫秒，最多一个在途请求及一个待处理刷新。

## 来源与回退

迁移自 mac-control 的 `945ac89` 与 `cc8fe5d`。上游源包 SHA-256 为 `7596c2468d8657769502e983a84a0c720a5dd50af11dfb2a346299bcce23f7e0`。本仓库直接保存应用源码，已包含 Redmi 音量、资源加载与构建适配。原许可与声明见 [LICENSE](LICENSE) 和 [NOTICE](NOTICE)。上游发布工作流在 docs/upstream/workflows 存档，不会在本仓库自动发布。

日用应用位于 `~/Applications/Status Trio Redmi.app`，与本仓库及 dist 产物分开。需要回退时退出测试版，再打开原有官方版。应用偏好按不同标识独立保存。不要因迁移工程而变更登录项、重设权限或覆盖现用包。
