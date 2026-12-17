# Swift 工具链

使用 `xcode-select -p`、`xcrun --sdk macosx --show-sdk-version` 和 `swift --version` 检查本机环境。完整测试需要 Xcode。入口为 `bash scripts/test.sh`，执行前自动运行 `scripts/check-forbidden-patterns.sh`。

- 避免直接把隔离到主线程的实例方法传给非隔离回调，显式声明闭包并核对调用上下文。
- 在测试里观察对象释放时使用 DeinitProbe，避免依赖 weak let 或实验性的 isolated deinit。
- 本地化资源由 SwiftPM 打包，按语言代码同时兼容规范和小写目录名。
- 目前使用 SwiftPM native 后端生成应用，Xcode 27 已提示该选项将来会移除。替换后端时重新验证动态库路径、签名、部署版本和资源目录。
