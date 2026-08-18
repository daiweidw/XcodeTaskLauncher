# Xcode 项目启动器

一个原生 macOS SwiftUI 工具，用任务列表管理本地目录。Xcode 工程可通过指定的 Xcode 打开，普通目录可作为 Finder 快捷入口。

## 功能

- 创建、编辑、收藏、搜索和删除本地任务。
- 自动扫描项目目录下最多两级子目录中的 Xcode 工程。
- 未发现 Xcode 工程时，可将目录保存为 Finder 文件夹任务。
- 使用 security-scoped bookmark 持久保存目录授权。
- 自动发现或手动选择 Xcode。
- 通过 `NSWorkspace` 打开工程并激活 Xcode。
- 在 Finder 中打开普通目录或显示工程文件。
- JSON 原子持久化、备份和损坏任务隔离恢复。

应用不会执行 `xcodebuild`、`simctl`、AppleScript 或键盘模拟。构建、运行和调试仍由用户在 Xcode 页面内完成。

## 开发环境

- macOS 14.0 及以上
- Apple Silicon
- Xcode 16 及以上（应用运行时仍可选择并打开已安装的 Xcode 15）
- Swift 6

## 打开与运行

在 Xcode 中打开 [XcodeTaskLauncher.xcodeproj](./XcodeTaskLauncher.xcodeproj)，选择共享 Scheme `XcodeTaskLauncher` 后运行。

命令行构建和测试本工具自身：

```sh
xcodebuild -project XcodeTaskLauncher.xcodeproj \
  -scheme XcodeTaskLauncher \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/DerivedData \
  build

xcodebuild -project XcodeTaskLauncher.xcodeproj \
  -scheme XcodeTaskLauncher \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/DerivedData \
  test
```

应用可以使用 Xcode 的本地签名直接运行，并已配置 App Sandbox、用户选择文件只读权限和应用级安全书签。需要归档、签名分发或公证时，再在 Signing & Capabilities 中选择实际 Development Team。

## 文档

- [第一版需求文档](./docs/REQUIREMENTS_V1.md)
- [第一版技术架构](./docs/TECHNICAL_ARCHITECTURE_V1.md)
