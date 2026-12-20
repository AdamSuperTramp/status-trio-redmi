# 界面文字与尺寸覆盖（不重新构建）

只调文案或显示尺寸时，改这个文件，不用重新构建或签名：

`~/Library/Application Support/StatusTrio/ui-overrides.json`

```json
{
  "version": 1,
  "strings": {
    "zh-Hans": { "battery.state.trickleCharging": "涓流充电中" },
    "en": { "battery.state.trickleCharging": "Trickle charge" }
  },
  "metrics": {
    "panel.width": 350,
    "panel.side": 14
  }
}
```

改完重新打开状态面板或设置窗口即生效：这两处显示前会检查文件的修改时间和大小，
有变化才重读并刷新界面。没有定时器或文件监听，不写设置、不影响导入导出或签名。
只想恢复内置值，删掉对应键或整个文件即可。

## 规则

- `strings` 的 key 是 `LocalizationKey` 的 rawValue，语言只接受 `zh-Hans` 和 `en`。
  覆盖值必须是非空字符串，`%@`、`%d` 等占位符要和内置文案一致，否则忽略该条。
- `metrics` 只接受下面列出的 key。值必须是有限数字并在范围内，否则忽略。
- 未知 key、未知语言、类型错误、JSON 损坏或 `version` 不是 1：回退内置值，不影响启动。
- 这里只放展示数据。超时、刷新间隔、轮询、重试、权限、设备身份校验和操作逻辑
  继续留在 Swift 代码里。

## Metrics

面板：`panel.width` 240–600，`panel.side` 0–60，`panel.end` 0–60，
`panel.dividerGap` 0–40，`panel.gap` 0–40，`panel.nameWidth` 24–160，
`panel.valueWidth` 16–120。

字号：`panelText.nameSize`、`panelText.valueSize`、`panelText.headingSize`、
`panelText.noteSize`，范围 8–28。

动作栏：`panelAction.hitTarget` 12–64，`panelAction.leadingGlyphSlot` 12–64，
`panelAction.actionSlot` 12–80，`panelAction.actionSpacing` 0–24，
`panelAction.iconInset` 0–30。

立即充满动作：`chargeToFullAction.stackSpacing` 0–24、
`chargeToFullAction.iconTextSpacing` 0–24、`chargeToFullAction.iconSize` 8–28、
`chargeToFullAction.horizontalPadding` 0–30、`chargeToFullAction.buttonHeight` 16–64、
`chargeToFullAction.cornerRadius` 0–30。

蓝牙：`bluetooth.iconColumnWidth` 12–64，`bluetooth.iconTextSpacing` 0–40，
`bluetooth.componentBatteryLineSpacing` 0–24，`bluetooth.componentRowBottomPadding` 0–30，
`bluetooth.inlineHeight` 12–100，`bluetooth.componentContentHeight` 12–160，
`bluetooth.mobileObservationLineHeight` 0–60。

设置页：`settings.groupSpacing` 0–80，`settings.cardCorner` 0–40，
`settings.rowPaddingH` 0–60，`settings.rowPaddingV` 0–60，`settings.iconSize` 12–64，
`settings.iconCorner` 0–24，`settings.dividerInset` 0–200，`settings.pageMargin` 0–120，
`settings.pageTopMargin` 0–120，`settings.selectionRingInset` 0–30，
`settings.appIconPictureOptionPreviewWidth` 20–200，
`settings.appIconPictureOptionPreviewHeight` 20–200，
`settings.appIconPictureOptionSpacing` 0–30，`settings.menuPickerWidth` 60–400，
`settings.compactMenuPickerWidth` 40–300，`settings.visualChoiceCardWidth` 40–300，
`settings.visualChoiceCardHeight` 24–200，`settings.visualChoiceSpacing` 0–40。

设置侧栏：`settingsSidebar.topInset` 0–120，`settingsSidebar.horizontalPadding` 0–40，
`settingsSidebar.rowHorizontalPadding` 0–30，
`settingsSidebar.subtopicRowHorizontalPadding` 0–30，
`settingsSidebar.categoryRowHeight` 16–64，`settingsSidebar.subtopicRowHeight` 16–64，
`settingsSidebar.categoryGroupSpacing` 0–24，`settingsSidebar.pinnedGroupVerticalPadding` 0–30，
`settingsSidebar.groupSeparatorInset` 0–80，`settingsSidebar.tileSize` 12–48，
`settingsSidebar.iconSlotWidth` 12–48，`settingsSidebar.iconPointSize` 8–30，
`settingsSidebar.iconTextSpacing` 0–30，`settingsSidebar.runeFrame` 12–48，
`settingsSidebar.runeStroke` 0–6，`settingsSidebar.categoryFontSize` 8–22,
`settingsSidebar.subtopicFontSize` 8–22，`settingsSidebar.aboutVersionFontSize` 8–22，
`settingsSidebar.chevronPointSize` 8–22，`settingsSidebar.subtopicIndent` 0–80,
`settingsSidebar.subtopicCornerRadius` 0–20，`settingsSidebar.categoryCornerRadius` 0–20。

完整范围和新增 key 的入口在 `Sources/StatusTrioCore/Localization/RuntimeUIOverrides.swift`
的 `metricBounds`。新增可覆盖项时，在那里登记 key 和范围，再把读常量的地方改成：

```swift
static var width: CGFloat { RuntimeUIOverrides.shared.metric("panel.width", fallback: 330) }
```

## 新增界面内容的默认归类

以后新增或修改界面内容时直接按这张表处理，不用再逐次确认哪些能免构建。
只影响呈现的数据优先外置；会影响行为、安全或存储的内容留在 Swift 里，按正常流程测试和构建。

| 内容 | 默认归类 | 做法 |
|---|---|---|
| 所有用户可见文案：标题、说明、按钮、菜单、提示、tooltip、无障碍标签、空态和错误说明、单位 | 免构建 | 必须走 `LocalizationKey` 和 `Localization.string`，同步补中英资源。不得写 `chinese ? "…" : "…"` 或直接把中英文写进视图。新 key 编译一次后，以后改措辞只改覆盖值。 |
| 展示尺寸与外观数值：宽高、边距、间距、行高、字号、圆角、图标尺寸、透明度、动画时长 | 免构建 | 在 `RuntimeUIOverrides` 登记 metric key、范围和内置回退值，调用点用 `RuntimeUIOverrides.shared.metric(...)` 读取。 |
| 语义色、SF Symbol 名称、字体粗细 | 免构建 | 做成有白名单和校验的覆盖项（颜色按分量校验，Symbol 名确认系统能找到）；无效值回退内置值。 |
| 简单设置项的展示定义：标题、说明、选项文字、分组内顺序 | 免构建 | 文字走 `LocalizationKey`；控件类型和页面结构仍由 Swift 决定。 |
| 简单设置项的默认值、选项、范围、步长 | 可免构建，先接入统一 schema | 值仍写回原 `SettingsStore` key，只接受白名单内的合法值；存储 key、迁移和导入导出规则不变。 |
| 本机数据和用户选择：设置当前值、设备别名/配色/顺序、终端设备清单、插件 data.json | 免构建 | 用原来的 `SettingsStore`、本机 JSON 或插件数据，不放进 `ui-overrides.json`。 |
| 控制逻辑、条件分支、界面和控件结构、新增功能或交互 | 必须构建 | 留在 Swift，不属于界面覆盖。 |

不纳入免构建范围：超时、刷新间隔、轮询、重试、并发、缓存有效期、校验门槛，
设备身份核验、配对摘要、权限、签名，`UserDefaults` key、迁移和导入导出语义。

### 新增覆盖项时

1. 在 `RuntimeUIOverrides` 登记 key、类型、范围、白名单和内置回退值；
2. 调用点改成读取这个 key，不再使用字面量；
3. 同步更新本文档和回归测试：合法值生效，非法值回退，未覆盖时行为不变；
4. 不新增定时器、文件监听、进程或网络请求，仍在打开状态面板或设置窗口时读取。

目前已经接入的是 `strings`（1882 条 `LocalizationKey` 文案）和 `metrics`（69 项）。
色板、图标名和简单设置项定义还没有接入。现存直接写死的中英文（`chinese ?` 三元式和
`BluetoothPanelStrings.text` 一类 helper 等）也还没迁入；迁成 `LocalizationKey` 后
即可用 `strings` 覆盖，迁移本身需构建一次。

## 本机面板设置

本机设置 local.panel.width（300–400）、gap（4–16）优先，重置后沿用 panel.width 和 panel.dividerGap。两端色板通过 panel.paletteHeight 和 panel.paletteWidth 调整。屏幕按钮用 panel.screenRadius 设置圆角， panel.screenPadding、panel.screenTint、panel.screenHover、panel.screenBorder 分别调整内距、底色、悬停和描边强度。蓝牙固定设备及简称独立保存于本机。
