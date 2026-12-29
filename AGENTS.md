# Status Trio Redmi 本地维护

这是独立的公开源码仓库。Redmi 适配直接编辑 Sources 和 Tests/Redmi，使用根目录 bash build.sh 与 bash check.sh。日用应用按下方「日用更新」执行。未经要求不要修改偏好、登录项、配对摘要与 Hammerspoon。mac-control 仅保留管理入口、设备控制和通知发送端。两库分别核对 Git 授权。上游工作流只作参考，禁止自动发布或同步到上游。

## App 界面开发规范

新增或修改看板模块、详情页和设置项前阅读[本应用设计规范](docs/design/STATUS-TRIO-DESIGN-SYSTEM.md)。复用 PanelText、PanelLayout、PanelSummaryActionMetrics、SettingsChrome 和共用交互组件。同类文字、数值、对齐和操作状态遵循统一规则，禁止按选中状态改变设备名字重。新增通用样式时同步更新规范和回归用例。

新增或修改界面内容时按[界面内容的免构建归类](docs/runtime-ui-overrides.md#新增界面内容的默认归类)处理：只影响呈现的文案、尺寸、颜色、图标名和简单设置项的展示定义默认走运行时覆盖，不必逐次问用户；新增文案必须走 `LocalizationKey`，新增展示数值、颜色或图标名必须先在 `RuntimeUIOverrides` 登记 key、范围与回退值。控制逻辑、安全边界和持久化语义继续留在 Swift。

## 本项目 Git 自动同步

用户于 2026-12-16 授权，每次本项目任务完成并通过相应验证后，自动暂存本次改动、提交并推送至本仓库 GitHub origin，无需再次询问。任务结束时执行，不设置定时任务或后台监听。

- 操作前确认仓库根目录为 `~/Projects/status-trio-redmi`，origin 的拉取和推送地址均为 `https://github.com/AdamSuperTramp/status-trio-redmi.git` 或等价 SSH 地址。授权仅限此仓库，不延伸至其他项目、嵌套仓库、子模块、上游或镜像。
- 先获取远端状态，检查工作区、未跟踪文件及暂存差异。只提交本任务相关内容。公开推送前排查凭据、设备标识、配对摘要、个人偏好、日志和构建产物。无法安全区分改动或发现敏感信息时保留现场并说明。
- 默认在 main 上按正常快进方式同步，推送后核对远端提交。用户指定分支时遵循其要求。遇到冲突、远端分支变化或认证失败时保留本地工作并说明，禁止强推或改写历史。此授权不包含发布版本、安装或重启应用。

## 构建和验证

- 使用现有应用标识和设置。只构建 dist 下的日用版本，不另建或启动测试版。保留 USB 身份、固件和音频路由校验，不新增常驻轮询。
- 运行 bash scripts/test.sh '过滤条件' 做定向回归，交付时由日用更新脚本调用 bash scripts/verify-local.sh full，避免重复构建。可见界面测试默认关闭，未经明确授权不启用。没有实测的系统版本或硬件行为要单独说明。
- 实机验证见 README。默认不执行音量、静音、亮度或灯效写入。设备配对、快捷键和亮度、灯控脚本在 mac-control 维护。
- 保持菜单栏与 Dock 图标一致，界面文案同步英语和简体中文。修改设置时检查导入导出范围和设置目录，用 SettingsSchemaExporter 更新 .agents/skills/status-trio-settings/references 并验证一致性。
- 立即充满电依赖 macOS 26.4+ 的 PowerUI 私有接口；只在电池详情页按需读取，不新增 Helper、常驻任务或后台轮询，接口校验失败时隐藏按钮。
- 保留原作者声明、第三方许可与 Apple 设备电量组件。发布脚本和上游自动更新不属于本项目。

## 日用更新

Air 默认按一轮需求集中迭代（2026-12-30 用户确认）。单项改完、一次对话结束或预览满意都不自动触发正式构建。无需逐项询问是否构建。

- **连续修改**：累积本轮功能，做轻量静态检查，按需定向测试。说明哪些改动尚未安装，不逐项构建或重启。
- **看效果**：用户要求预览或快速更新时，优先用已有的[运行时覆盖](docs/runtime-ui-overrides.md)。需要编译时合并当前改动运行一次 `python3 scripts/update-local.py --fast`，增量构建 Debug 并原位安装、重启检查。需要定向单测时加 `--filter <TestFilter>`，不加则跳过单测。预览保留签名核验和备份，之后可继续修改。
- **正式交付**：等用户明确说“开始构建”“正式交付”等，再对本轮全部改动运行一次 `python3 scripts/update-local.py`。脚本统一完成全量测试、Release 构建、签名核验、备份、原位安装、重启与检查，无需另跑全量或重复构建。验证失败不安装。用户指定只测试或只构建不安装时按当次要求执行。其他主机另行授权。
- 签名身份由本机钥匙串和忽略的 `.local/signing-id` 固定。不能静默更换证书、回退临时签名或重置隐私授权。仅首次从临时签名迁移时加 `--migrate-adhoc`。退出码 2 若伴随 Installed 表示已安装但有待核对项，先检查报告，勿重复安装。
- Air 与 Mac mini 分别维护各自版本与独立本地签名证书（不可直接用 Air 产物覆盖 Mini 或盲目重置 Mini 本地改动）。Mini 仅装 Command Line Tools（无 `XCTest`，生产构建走 `bash build.sh`），且 macOS 的 SSH 会话与 GUI 钥匙串解锁隔离，SSH 下无密码无法调用锁定钥匙串的 `codesign`。
