# Status Trio 1.12.0 的 Mi Monitor 音量控制测试版

适用于这台 MacBook Air 与已配对的 Redmi G Pro 32U。改动基于 [lingyired/status-trio v1.12.0](https://github.com/lingyired/status-trio/tree/v1.12.0)，保留上游 LICENSE、NOTICE。仅用于本机测试。

## 运行与恢复

打开 `~/Applications/Status Trio Redmi.app`，在系统已选中原生 Mi Monitor 时展开音量面板。建议先退出官方版，以免两个相似图标混淆。测试版的「关于」显示 Redmi USB Slider。退出测试版、打开 `/Applications/Status Trio.app` 即可恢复原版。两个应用标识分别为 `com.lingsmbp.StatusTrio.dev.redmiair` 与 `com.lingsmbp.StatusTrio`，偏好分开保存，系统授权也可能独立。不带正式更新源或高权限电源助手。保留原生输出、Hammerspoon 音量键和其余音频设备的原逻辑。

## 音量路径与限制

- 修改上游 VolumeMonitor，只对项目已有 Mi Monitor 音频 UID 跳过 DDC。通过 ioreg 验证 USB 型号、VID/PID、唯一序列号及本机 `~/Projects/mac-control/.state/redmi-usb.sha256` 的配对摘要。只对匹配序列号的 ADB 设备执行型号复核与媒体音量查询。依赖已有 `/opt/homebrew/bin/adb` 和显示器 USB 授权。
- 仅接受 0–100 范围的单条有效返回。通过现有数据模型供面板顶部、当前设备行和图标圆弧使用。支持音量滑块，静音操作保持禁用，静音状态未知。显示的是媒体音量设定值。
- 进入目标输出、打开音量详情或恢复显示连接时按需读取。实体遥控器或其他电脑调整后，重新打开面板刷新。最多一个异步任务，读取共用 1.1 秒预算，超时后还有子进程回收时间。普通面板请求成功后 350 毫秒内合并，失败后 2 秒内跳过重复请求。休眠、切换输出、拓扑变化和停止会使未完成的旧结果失效。
- 若显示空值，先核实当前输出、数据线、配对摘要与 ADB 授权。不要取消身份校验或向其他 ADB 设备发送命令。原版自动更新后不应将此补丁直接套用到新版本。

## MacBook 音量键同步

- 只在原生 Mi Monitor 输出且屏幕唤醒时订阅本机分布式通知。Hammerspoon 的 F11/F12 操作收到小米 HTTP 成功响应后先释放控制队列，再用 `hs.distributednotifications.post` 发布 `com.lingsmbp.StatusTrio.dev.redmiair.volumeChanged`，发送者标记为 `org.hammerspoon.Hammerspoon`。通知只表示需要刷新，不能指定设备、执行写入或提供音量值。测试版未运行时不会拉起应用。
- 面板关闭时也更新菜单栏。首个按键事件跳过普通面板冷却，后续按键读取起点至少间隔 200 毫秒。等待期间合并通知，读取期间有新事件只保留一次后续读取。没有新事件就没有后续任务，不增加定时轮询、端口、常驻进程或音量写入重试。切换输出、休眠或停止时移除订阅并废弃旧结果。F10 静音与音量设定值分开，未接管静音状态。
- 排查时先核对测试版「关于」和 Hammerspoon 的 `redmiDiagnostics()`，确认按键事件和发送成功。若手动展开面板也无读数，先查 USB。回退时退出测试版，恢复旧应用及配套的 MacBook init.lua 后重载 Hammerspoon。无需改动原版、Mac mini 或显示器。

## USB 滑块控制

仅在已验证的 OS3.0.120.0.UFFMAMN 固件上启用。标准 Android media_session 设置命令在此固件返回成功却没有改变音量。对实机 framework.jar 的 IAudioService Stub 静态常量只读解析确认 setStreamVolume 为事务 12、getStreamVolume 为 21，实测直接 Binder 指定值写入及读回成功。每次读写均核对配对摘要、型号与固件。目标值限 0–100，通过已有的有界 ADB 调用写入并读回，不安装 APK。固件变化时返回不可用，须重新验证接口。

拖动立即更新界面，同一时刻最多一个读写任务，最多保留一个最新目标。请求间隔沿用按事件触发的 200 毫秒节流，失败不重放写入。键盘成功通知会丢弃尚未发送的鼠标目标并重新读取。已发出的操作无法撤回。禁用原版 DDC 路径，保留蓝牙、内置音频原有控制。没有新增周期查询、服务、辅助常驻进程或快捷键。
