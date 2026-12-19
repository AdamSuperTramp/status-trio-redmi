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
