# Status Trio design system

This is the app's UI contract. Keep it in sync with StatusPanelTypography.swift,
PanelPresentationStyle.swift, PanelDetailControls.swift and SettingsChrome.swift.

## Mac 看板与设置页开发规范

- 新增或修改摘要、详情、设置项时沿用同一文字层级。面板调用 `panelText`，设置页用共用行及 `PanelText` 默认字重。设备名、功能名用 name（13 pt Medium），模块标题用 heading（12 pt Semibold），行尾数值用 value（11 pt Semibold、等宽数字、次级色、右对齐），说明和状态用 note（11 pt Regular）。面板响应已有字重开关，选中或已连接只改变图标和颜色。电池摘要主读数、图表、侧栏、卡片和系统原生控件保留专用层级。
- 使用 `PanelLayout`。面板宽 330 pt，左右 14 pt，摘要上下 12 pt，横线两侧各 8 pt。详情顶部为返回行保留 8 pt。设备图标占 24 pt，距名称 10 pt。长名称单行省略，悬停可见全称。双栏、排序、卡片尺寸档位、蓝牙独立标题与设备列表保持可用。
- 亮度和灯光使用单行，名称固定 60 pt，尾列 34 pt，间距 10 pt。滑条两端对齐，保留粗细、拖动和滚轮热区。灯光尾列只显示展开或重试图标，手动模式保留 15 档和辅助功能读数。非手动模式在中间显示状态。简称在亮度设置修改，留空恢复默认，按本机设备保存在 `panel.levelLabel.*`，不参与控制、身份校验或设置迁移。
- 音频输入、输出设备在「设置 › 音频」的各自顺序列表中用铅笔修改显示名，留空恢复系统名称；按 Core Audio UID 保存在本机 `outputDeviceAliases` / `inputDeviceAliases`，输入与输出各自独立。别名只影响显示，不参与设备匹配、控制、排序或设置迁移；面板、排序列表、中间图标和滚轮步长等出现设备名的位置统一使用它，悬停和辅助功能仍可辨认系统原名。
- 充电操作用 PanelSurfaceButtonStyle 的整行强调色和同形描边，色块只加外圈，保留真实色值。禁用或忙碌时不显示悬停反馈。行、图标、开关、滑条、卡片复用 `PanelRowStyle`、`panelGlyphFeedback`、`panelSwitch`、`PanelLevelSlider`、`ActionTile`。悬停轻亮、按下反馈，尊重减少动态效果。禁用控件降亮且不能触发，独立按钮不要嵌套。读取中预留空间，失败显示真实状态、未知或重试，不把未确认操作显示为成功。
- 状态面板控制行不显示齿轮设置按钮。音量与麦克风控制行统一通过右键或辅助功能同名动作打开声音设置，没有可用设备的空状态保留设置按钮。选中设备即当前设备，只用选中样式表示，不再追加“使用中”文字。
- 菜单栏主面板固定顶部，按内容伸缩。保留未裁切高度，按所在屏幕与 Dock 的可用区域限高，底部留 8 pt，超限只用外层滚动。动画结束按当前内容校正，旧窗口回调不得覆盖新窗口。不得用持续轮询修复布局。
- 中间图标默认大小与声音输出设备共用 `CenterSizeSlider`（80%～280%，每步 5%）。设备行点百分比调整，弹出时顶部预览该设备，关闭后恢复实际输出。跟随默认大小仅清除本机尺寸覆盖，保留图标和颜色。
- 验收覆盖中英文、深浅色、字重开关、长名称、读写失败、设备增减、灯光展开收起、重复打开、双屏切换和 Dock 位置。新增设置复核本机与导入导出范围。

It adapts the upstream BAMA `mac-design`, `layout-grid`, and `design-system`
skills to this project. Read `.agents/rules/native-design.md` first; the project
architecture and these values override the upstream templates.

## Architecture

- The app is AppKit + SwiftUI. The Settings window is managed by the existing
  AppKit window controller; its content is SwiftUI.
- The Settings navigation is a custom folder sidebar with its own chrome: three
  collapsible folders (Icon & Menu Bar, System & Devices, Monitoring & Data)
  plus a fixed footer list (Status Panel, App Settings, About). App Icon keeps
  its four leaf pages. Do not replace it with a `Settings` scene, `TabView`, or
  `NavigationSplitView` unless an architecture change is explicitly requested.
- The menu bar and Dock share one icon scene source; see `.agents/rules/rendering.md`.
- Minimum deployment target is macOS 13. macOS 26 appearance APIs are isolated
  with availability checks; a newer compile SDK does not raise the floor.

## What is a token here

The tokens are the existing metrics enums and the system semantic styles they
use. There is no second `Theme.swift` / `Palette` layer, and BAMA's template
tokens are not copied in.

| Kind | Authority |
| --- | --- |
| Settings spacing, card, row, icon, picker sizes | `SettingsMetrics` (`SettingsChrome.swift:5`) |
| Sidebar spacing, row heights, tile, type sizes, motion | `SettingsSidebarMetrics` (`SettingsChrome.swift:1129`) |
| Surfaces | `SettingsGroup` card, `SidebarMaterial`, `Color(nsColor:)` system colors |
| Type | `PanelText` in StatusPanelTypography.swift and shared components |
| Accent | The system accent via `.accentColor`, passed through `SettingsIcon(tint:)`; feature-specific colors (battery, arc) are product semantics, not a global theme |

## Layout and spacing

From `SettingsMetrics`:

| Token | Value | Use |
| --- | --- | --- |
| `pageMargin` | 24 | Outer leading/trailing/bottom margin of a settings page |
| `pageTopMargin` | 20 | Top margin, owned by the pinned menu bar preview when present |
| `groupSpacing` | 20 | Vertical gap between card groups |
| `cardCorner` | 10 | Card corner radius (continuous) |
| `rowPaddingH` | 14 | Row horizontal padding |
| `rowPaddingV` | 10 | Row vertical padding |
| `iconSize` | 26 | Row icon tile side |
| `iconCorner` | 6.5 | Icon tile corner for the default 26 pt tile; `SettingsIcon` derives `size * 0.25` |
| `dividerInset` | 52 | Divider start: `rowPaddingH + iconSize + 12` |
| `selectionRingInset` | 5 | Selection ring outside a card edge |
| `menuPickerWidth` | 160 | Shared pop-up menu width in Settings |
| `compactMenuPickerWidth` | 96 | Data-collection cadence table only; two pickers share one card |
| `visualChoiceCardWidth` / `Height` | 82 / 42 | Horizontal picture-card picker |
| `visualChoiceSpacing` | 8 | Gap between visual-choice cards |
| `appIconPictureOptionPreviewSize` | 64 × 42 | App-icon picture option preview |
| `appIconPictureOptionSpacing` | 6 | Gap for app-icon picture options |

Group internals: `SettingsGroup` uses a 7 pt title-to-card gap, a 12 pt
semibold secondary title, a `controlBackgroundColor` card, a 0.07-opacity
primary hairline, and an 11 pt tertiary footnote. `SettingsHintRow` uses 11 pt
secondary text with an 11 pt `info.circle`, 6 pt spacing, `rowPaddingH`
horizontal and 8 pt vertical padding.

The 4 pt scale from `layout-grid` is the design basis for new layouts. The
existing values above are screenshot-tuned and stay as documented exceptions:
do not mechanically rewrite them to multiples of 4, and do not duplicate them
as literals when a shared metric exists.

The data-collection hardware table is the one deliberate compact-control
exception: it uses `compactMenuPickerWidth` and splits into two side-by-side
cards only when the content column can give each card 800 pt. The table is a
page-specific view; ordinary settings rows keep `menuPickerWidth`.

## Sidebar

From `SettingsSidebarMetrics`:

- `topInset` 42 (below traffic lights), `horizontalPadding` 10,
  `rowHorizontalPadding` 8, `subtopicRowHorizontalPadding` 6.
- `categoryRowHeight` 32 minimum (one folder row; long localized folder names
  wrap to two lines), `subtopicRowHeight` 26 (one page row),
  `categoryGroupSpacing` 4 between folders, `pinnedGroupVerticalPadding` 6 and
  `groupSeparatorInset` 18 around the fixed footer list.
- `tileSize` 22, `iconSlotWidth` 18, `iconPointSize` 16, `iconTextSpacing` 10,
  `runeFrame` 26, `runeStroke` 1.8.
- Type: category 13, subtopic 12, About version 10, chevron 10.
- `subtopicIndent` 34, `subtopicCornerRadius` 6, `categoryCornerRadius` 6.
- Motion: `expandAnimationDuration` 0.17; selected-row accent opacity 0.18.

Page text lines up with the folder text (not its tile): outer padding +
indent + page row padding = folder text x. Keep that alignment when touching
the sidebar. Folder expansion is window-only state, and every scrolling folder
opens by default. The panel/app pages stay
pinned below a hairline as a fixed list of coloured-tile rows, so Settings and
About never scroll away and cannot be collapsed.

## Typography

The Settings chrome uses one small type ladder. Do not add a new size without a
reason; prefer these:

| Role | Size / weight | Color |
| --- | --- | --- |
| Group title | 12 semibold | `.secondary` |
| Row title | 13 medium | primary |
| Row description / status | 11 regular | `.secondary` (status may carry its own color) |
| Card footnote | 11 regular | `.tertiary` |
| Hint row | 11 regular | `.secondary` |
| Sidebar category | 13 | per selection state |
| Sidebar subtopic | 12 | per selection state |
| About version | 10 | `.secondary` |

Numbers and live values follow the surrounding text size; use a monospaced digit
font only where a changing number would otherwise shift layout.

## Color and materials

- Prefer system semantic colors and materials first: `.primary`, `.secondary`,
  `.tertiary`, `.accentColor`, `Color(nsColor: .windowBackgroundColor)`,
  `.controlBackgroundColor`, and `SidebarMaterial` (`.sidebar`, behind-window).
- Custom color only where the system has no semantic equivalent. It must remain
  legible in Light and Dark and under Increase Contrast.
- Liquid Glass belongs to navigation, toolbars, popovers, and control layers.
  Do not add glass, extra backgrounds, strokes, or nested containers to content
  rows, settings cards, or data content.
- Status colors (battery, Bluetooth, network, memory, etc.) are product
  semantics and keep their existing definitions; the generic card chrome does
  not gain per-status tinting.
- The status panel's Bluetooth-connected badge, selected audio output and
  selected audio input use three independent role colours (`PanelAudioRolePalette`).
  Role defaults are fixed product colours, not the system accent; users can
  override and reset each role in Audio settings. A role fill also colours its
  matching volume bar, while device-identity glyphs and other status colours
  keep their own meaning.
- Approved exception: the menu-bar instance editor's row-style and spacing
  rows use per-function icon tints (indigo, orange, teal, purple, blue, cyan,
  green, brown, pink) so the long editor is scannable by color. This is limited
  to that editor; new generic settings rows still use `.accentColor`.

## States

| State | Treatment |
| --- | --- |
| Hover | Only where interaction is otherwise invisible; do not animate content rows |
| Selected | Accent fill at `activeSelectionOpacity` (0.18) in the key window; sidebar rows use their existing ring/fill |
| Disabled | System `.disabled`; keep contrast, do not gray out explanatory text that is still needed |
| Closed path | Dim the device-identity badge (`PanelDeviceBadgeDimming`, 45%) while keeping its role-colour hue: a muted output/input or radio-off Bluetooth still shows which device is current/connected. Rows stay clickable; only the last-known Bluetooth snapshot is read-only. Never use this for unknown/busy/disabled. |
| Focus | System focus ring; do not draw a custom one on top of AppKit/SwiftUI controls |
| Warning / error | Text plus symbol or color already used by the feature; never color alone |

## System control or custom view

Use the system control when it already expresses the choice: `Toggle`,
`Picker`, `Menu`, `TextField`, `Button`, `LabeledContent`, `Form` in its Mac
form. Custom views are for product-specific rendering that the system cannot
express: the visual-choice picture cards, live previews, color wells,
hardware-monitor rings, and the menu bar simulation.

A new reusable chrome component (group, row, hint, metric set) needs a design
review and a documented reason. A page-specific view is fine.

## Change process

1. Read `.agents/rules/native-design.md`.
2. Reuse the existing components and metrics; change a shared value once, not
   per page.
3. Align through containers and a single leading edge per column; no ad-hoc
   `.offset` / `.position` or per-page magic numbers.
4. Isolate macOS 26+ APIs with availability checks; keep macOS 13 compiling.
5. Review the real rendering in Light and Dark, with long copy and supported
   window sizes, using the background UI testing flow and the installed
   `agent-desktop` provider.
6. Update this page if a documented value or rule changes.

## Upstream mapping

| Upstream | Status Trio use |
| --- | --- |
| `mac-design` | Read for HIG, native controls, hierarchy, menus, toolbars, Liquid Glass; project architecture overrides its Settings templates |
| `layout-grid` | Principles only (scale, margins, one leading edge, containers align); its `Grid.swift`, lint, probe, and overlay are not installed |
| `design-system` | Concept only; the tokens are `SettingsMetrics` / `SettingsSidebarMetrics`, and this page is the "which token when" reference |

Upstream template files (`Theme.swift`, `AppearanceSettings.swift`,
`Grid.swift`, snapshot tools) are not part of this project and must not be
copied in as-is.

## 本机面板设置

看板默认宽 330 pt，可按本机调整宽度、分隔间距和分区标题。当前输出锁图标替代行内重复音量。锁定输入精简为单行，解锁或异常时恢复列表。蓝牙摘要可放两个设备，保留独立行，未知电量留空，电量 ≤10% 红色、11–20% 橙色。异常在原位提示，成功静默。屏幕开关与 Wi-Fi、VPN 共用 PanelPowerButton，亮屏用强调色，熄屏用次要色，未知或忙碌时禁用。悬停提示下一步操作。当前输出与其他设备的锁和音量共用同一列，仅当前设备可锁定。蓝牙单设备和双设备都显示图标。中间图标收藏色使用自绘色点，信号源始终展开。
