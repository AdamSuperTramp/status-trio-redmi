# Status Trio Redmi

在 Mac 菜单栏查看 Wi-Fi、电池和音量，点开同一个面板就能调节 **Redmi G Pro 32U** 的扬声器、硬件背光和屏下灯。适合 MacBook 接外屏办公，尤其是 macOS 将显示器识别为 `Mi Monitor`、系统音量滑块却无法调节的情况。

## 日常使用

| 想做什么 | 怎么操作 |
| --- | --- |
| 看音量、调音量 | 把 Mac 声音输出选为原生 `Mi Monitor`。菜单栏圆弧、面板百分比和设备行共用显示器的媒体音量读数。拖动音量条可直接调节，点扬声器按钮切换静音。 |
| 分别调整两块屏幕 | 在亮度区分别拖动 MacBook 和 Redmi 的滑块。外屏调节的是硬件背光。切到耳机听歌时，仍然能调外屏亮度。 |
| 调屏下灯 | 点 Redmi 下方的灯泡开关，展开箭头可选照明、纯色、同色或七彩。照明和纯色支持 15 档亮度。 |
| 固定显示常用蓝牙设备 | 在「设置 → 蓝牙 → 固定显示设备」选中常用的耳机或音箱。面板会显示设备名，有电量读数时一并显示，断开后标明未连接。 |
| 查看 iPhone、iPad 电量 | 在蓝牙设置中开启 Apple 设备与电量显示。读数取决于设备信任、连接和授权情况，详见 [Apple 设备电量说明](docs/apple-device-battery.md)。 |
| 自定义菜单栏 | 在设置中调整图标、面板顺序和快捷操作。还可以使用 Dock 动态图标、系统监控、网络详情及[设置导入导出](docs/settings-transfer.md)。 |

配合 [mac-control 的 MacBook 快捷键](https://github.com/AdamSuperTramp/mac-control/tree/main/devices/redmi-g-pro-32u)，按 **F10** 切换静音，**F11 / F12** 调音量，**Control + F1 / F2** 调外屏背光。快捷键由 Hammerspoon 处理，应用收到成功通知后刷新。只安装本应用不会注册这些按键。

用遥控器调过音量或亮度后，重新展开面板即可刷新。应用按需查询 Redmi，不持续轮询显示器。刚打开时亮度可能先显示上次的配置值，随后以硬件读数为准。屏下灯显示设备返回的配置，实际灯效以灯带为准。

## 终端设备（可选）

「快捷操作」和「终端设备」分栏显示。每行列数决定按钮宽度，不足一行时靠左排列。快捷操作保留右键菜单。

在「设置 → 终端设备」勾选、拖动或点铅笔编辑。可调整名称、图标、颜色、插孔和操作确认。清空别名后使用设备名和插孔号。换线后先核对负载，选择已占用的插孔会交换两个设备的映射并开启确认。移除只改本机列表。

「刷新设备」通过 `~/Projects/mac-control/devices/mijia/mijia` 手动获取清单，更新名称和可用性，保留别名。离线设备恢复后请再次刷新。当前可添加 `iot.plug.pw6u1` 的 S1–S6 和 USB，以及 `iot.plug.socn1`、`cuco.plug.cp1d` 的单路开关。「忽略」隐藏发现列表中的设备，可在「显示已忽略设备」中恢复。其他型号仅列出，不提供操作。首次添加前先配置 Mac mini 的米家授权和 Air 的 SSH 别名，核对目标和接线。

设置窗口可用黄色按钮或 ⌘M 最小化，再次打开设置恢复原窗口。设备别名经 SSH 保存到 mini，打开设置中的终端设备页或成功读取面板状态时同步。保存失败请刷新核对。清空别名后使用米家名称，排插分路附插孔号。米家官方名称不会被改写。显示、排序、确认、颜色、图标和忽略列表仅在本机生效。

打开面板时每个已显示且可用的设备只查询一次。状态未知时点按只刷新。没有后台轮询。配置保存在 `~/Projects/mac-control/.state/terminal-devices.json`，不随偏好导出。旧版已核对的海缸排插从同目录 `reef-strip-id` 和原有灯具偏好初始化一次。保留两灯的可见性和顺序，其余五路默认隐藏并开启确认。

## 连接显示器

1. 使用支持数据传输的 USB 连接，将显示器接到 Mac。仅接 HDMI 或充电线无法使用 USB 控制。
2. 按 [mac-control 设备说明](https://github.com/AdamSuperTramp/mac-control/tree/main/devices/redmi-g-pro-32u) 完成 USB 调试授权和本机配对。配对摘要仅保存在本机，换电脑需重新核对设备。
3. 打开面板，查看 Redmi 亮度行。要控制扬声器，再确认声音输出为原生 Mi Monitor。使用耳机或内置扬声器时，音量区跟随当前音频设备。

目前按个人设备环境适配，型号为 `MiTV-MFFU1`，USB 音量接口针对固件 `OS3.0.120.0.UFFMAMN`。应用还会检查设备标识和配对摘要。其他型号、另一台同型号设备或升级后的固件可能需要重新适配。若显示不可用，请先检查 USB、授权和固件。

### 本机依赖

- 音量和静音使用 `/opt/homebrew/bin/adb` 和 `~/Projects/mac-control/.state/redmi-usb.sha256`。
- 背光及屏下灯使用 `/opt/homebrew/bin/python3`，并调用 `~/Projects/mac-control/devices/redmi-g-pro-32u/` 下的 `usb_brightness.py`、`usb_lamp.py` 及其配套工具。
- 普通 Mac 状态显示和编译可独立使用。缺少上述依赖时，Redmi 专属控制受限。

## 固定工作站的 HDMI 适配

默认保持 USB 配对。若本机已单独核实 HDMI 音频 UID 与外屏 EDID UUID 一致，可以在 mac-control 的本地 .state/redmi-lan-uid 记录该 UUID，并使用同目录 redmi-lan.sha256 记录已核验设备的序列号摘要。仅在本机保存，重启应用生效。此模式需要匹配版本的 lan_panel.py、背光和灯控脚本以及已授权的局域网 ADB。网络、型号、固件或配对不匹配时停止操作。移走本机 LAN 配置并重启应用可恢复默认模式。两种连接方式不会自动互相回退。

## 从源码构建

在 Apple Silicon Mac 上使用 Swift 6 和 macOS 26 或更高版本的 SDK。应用部署目标为 macOS 13。完整测试需要 Xcode。

```sh
git clone https://github.com/AdamSuperTramp/status-trio-redmi.git
cd status-trio-redmi
bash build.sh
```

生成的应用位于 `dist/Status Trio Redmi.app`，使用本地签名。脚本不会安装、启动或重启应用。首次构建会从签名通过的 Status Trio 1.12.0 应用复用图标和 Apple 移动设备电量组件。本机没有这个版本时，脚本下载并校验固定版本的 DMG。

手动升级前退出旧版，将新应用放回原安装位置。应用标识沿用 `com.lingsmbp.StatusTrio.dev.redmiair`。本版本提供简体中文和英文，手动更新，无匿名统计上报、特权电源助手或充电上限写入功能。

### 固定签名与本机更新

在本机钥匙串保留同一个代码签名身份，将其 40 位 SHA-1 证书指纹单独一行写到 `.local/signing-id`。不要提交证书、私钥或本机配置。配置后 `bash build.sh` 使用该身份做本机签名，不使用时间戳服务。未配置的新检出默认仍可临时签名构建。此流程只用于本机，不提供公证或分发。

已安装到 `/Applications/Status Trio Redmi.app` 后，用 Python 3 执行 `python3 scripts/update-local.py`。仅首次从临时签名迁移时加 `--migrate-adhoc`。脚本执行完整验证，核对证书、应用标识与签名要求，再备份、退出、原位交换和启动。若启动报告超时，会尝试换回旧版。首次换签可能需要重新授权。更新不会代替用户同意隐私请求。

启动后应用只在更新参数存在时回报一次定位、蓝牙、登录项和进程号。脚本检查进程和偏好变化。出现 `Installed. Review` 表示已安装，退出码 2，需核对列出的项目。定位用于显示 Wi-Fi 名称。登录项以系统主应用注册状态为准，独立 LaunchAgent 不在检查范围内。偏好差异可能包含正常的缓存更新，不会自动覆盖。

`.local/updates/` 保留最近三份完成更新的备份，失败备份单独保留。手动回退时退出应用，解压对应 `app.zip` 到临时目录，核验签名后替换原路径并启动。仅在需要恢复偏好时趁应用退出执行 `defaults import com.lingsmbp.StatusTrio.dev.redmiair /完整路径/preferences.plist`。回退到临时签名可能再次触发授权。

## 验证

| 命令 | 检查范围 |
| --- | --- |
| `bash scripts/verify-local.sh full` | 非交互测试、构建、签名、语言资源和 Apple 移动设备电量组件 |
| `bash check.sh` | 模拟按键、休眠与设备切换，再核对 Mi Monitor 实际音量、设备行和圆弧。需先选中该音频输出 |
| `REDMI_BRIGHTNESS_ONLY=1 bash check.sh` | 在内外屏同时连接时读取两屏亮度，不依赖音频输出 |

以上命令默认不改变显示器设置。实机写入测试会短暂改变设备状态，单独由 `REDMI_VERIFY_WRITE`、`REDMI_VERIFY_MUTE` 和 `REDMI_VERIFY_BRIGHTNESS` 控制。

## 来源与许可

基于 [lingyired 的 Status Trio v1.12.0](https://github.com/lingyired/status-trio/tree/v1.12.0) 修改。项目使用 Apache 2.0 许可，详见 [LICENSE](LICENSE)、[NOTICE](NOTICE) 和[第三方组件说明](docs/legal/third-party-licenses.md)。
