# Xcode 项目启动器第一版技术架构文档

## 1. 文档信息

| 项目 | 内容 |
| --- | --- |
| 产品暂定名 | Xcode 项目启动器（Xcode Project Launcher） |
| 文档版本 | 1.0 |
| 对应需求版本 | [REQUIREMENTS_V1.md](./REQUIREMENTS_V1.md) 1.0 |
| 架构状态 | 开发基线 |
| 编写日期 | 2026-08-17 |
| 目标平台 | macOS 14.0 及以上，Apple Silicon |

## 2. 架构目标

本架构服务于一个原生 macOS 本地应用。应用负责管理任务、解析用户授权的项目路径，并通过 macOS Workspace API 使用指定 Xcode 打开 `.xcworkspace` 或 `.xcodeproj`。

架构必须保证：

1. 不绕过 Xcode 页面执行构建、运行或调试。
2. 不依赖 Shell、AppleScript、辅助功能或 UI 自动化。
3. 文件访问符合 App Sandbox 和最小权限原则。
4. 任务数据、路径书签和打开逻辑可独立测试。
5. 路径移动、授权失效、Xcode 不可用等异常可以恢复。
6. V1 保持单一应用 Target 和较少依赖，避免过早模块化。

## 3. 架构约束

### 3.1 产品约束

- 唯一核心外部动作是用 Xcode 打开工程文件。
- “打开成功”表示 macOS Workspace API 接受请求，不表示 Xcode 已完成索引。
- 任务不能携带脚本、构建参数、Scheme 或设备配置。
- 删除任务不能触碰用户源码和工程文件。
- V1 完全离线运行。

### 3.2 平台约束

- 使用 macOS 原生 SwiftUI 应用生命周期。
- Deployment Target 为 macOS 14.0。
- 使用 Swift 6 语言模式；启用严格并发检查。
- 只要求 Apple Silicon，开发阶段使用当前稳定版 Xcode。
- 启用 App Sandbox。
- 文件权限使用 User Selected File 的只读能力。
- 不声明网络、辅助功能、自动化控制或全磁盘访问权限。

### 3.3 依赖约束

- V1 只使用 Apple SDK：SwiftUI、AppKit、Foundation、OSLog。
- 不引入第三方数据库、依赖注入框架、日志框架或响应式框架。
- 不使用 `Process` 启动 `xed`、`open`、`xcodebuild` 或其他命令。

## 4. 架构概览

采用轻量分层架构：

```mermaid
flowchart TB
    UI["Presentation<br/>SwiftUI Views"]
    APP["Application<br/>View Models / Use Cases"]
    DOMAIN["Domain<br/>Entities / Rules / Protocols"]
    INFRA["Infrastructure<br/>Bookmarks / JSON / NSWorkspace / File Scan"]
    SYS["macOS Services<br/>File System / Finder / Xcode"]

    UI --> APP
    APP --> DOMAIN
    APP --> INFRA
    INFRA --> DOMAIN
    INFRA --> SYS
```

依赖方向约束：

- SwiftUI View 不直接访问文件系统或 `NSWorkspace`。
- Application 层负责串联用例和界面状态。
- Domain 层不依赖 SwiftUI、AppKit 或具体持久化格式。
- Infrastructure 层实现 Domain 定义的协议，并封装系统 API。
- 不为简单值对象增加无实际收益的抽象。

## 5. 推荐工程结构

V1 使用一个应用 Target、一个单元测试 Target 和一个 UI 测试 Target：

```text
XcodeTaskLauncher/
├── App/
│   ├── XcodeTaskLauncherApp.swift
│   ├── AppEnvironment.swift
│   └── AppCommands.swift
├── Domain/
│   ├── Models/
│   │   ├── LaunchTask.swift
│   │   ├── ProjectContainer.swift
│   │   ├── XcodeApplication.swift
│   │   └── PersistedStore.swift
│   ├── Errors/
│   │   └── LauncherError.swift
│   └── Protocols/
│       ├── TaskRepository.swift
│       ├── BookmarkStore.swift
│       ├── ProjectDiscovering.swift
│       ├── XcodeLocating.swift
│       └── ProjectOpening.swift
├── Application/
│   ├── AppModel.swift
│   ├── TaskListModel.swift
│   ├── TaskEditorModel.swift
│   ├── SettingsModel.swift
│   └── UseCases/
│       ├── CreateTask.swift
│       ├── UpdateTask.swift
│       ├── DeleteTask.swift
│       ├── RelocateTask.swift
│       └── OpenTaskInXcode.swift
├── Infrastructure/
│   ├── Persistence/
│   │   ├── JSONTaskRepository.swift
│   │   ├── AtomicFileWriter.swift
│   │   └── StoreMigrator.swift
│   ├── SecurityScope/
│   │   ├── SecurityScopedBookmarkStore.swift
│   │   └── SecurityScopedAccess.swift
│   ├── Discovery/
│   │   └── FileSystemProjectDiscovery.swift
│   ├── Workspace/
│   │   ├── NSWorkspaceXcodeLocator.swift
│   │   ├── NSWorkspaceProjectOpener.swift
│   │   └── NSWorkspaceFinderRevealer.swift
│   └── Diagnostics/
│       └── AppLogger.swift
├── Presentation/
│   ├── Main/
│   │   ├── MainView.swift
│   │   ├── TaskSidebar.swift
│   │   └── TaskDetailView.swift
│   ├── Editor/
│   │   └── TaskEditorView.swift
│   ├── Settings/
│   │   └── SettingsView.swift
│   └── Shared/
│       ├── EmptyStateView.swift
│       ├── PathStatusView.swift
│       └── ErrorPresentation.swift
├── Resources/
│   ├── Assets.xcassets
│   └── Localizable.xcstrings
├── XcodeTaskLauncherTests/
└── XcodeTaskLauncherUITests/
```

上述目录是逻辑建议，不要求每个协议都立即拆成独立 Swift Package。V1 中保持单工程可降低构建和维护成本。

## 6. 领域模型

### 6.1 LaunchTask

```swift
struct LaunchTask: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var note: String
    var isFavorite: Bool
    var projectRootBookmark: Data
    var projectRootLastKnownPath: String
    var container: ProjectContainer?
    let createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date?
}
```

设计说明：

- `id` 在编辑和重新定位时保持不变。
- 以项目根目录书签作为主要授权入口。
- 工程文件保存为可选容器；没有工程时任务仅指向根目录并用于 Finder 快捷打开。
- 容器编码仍使用 `containerRelativePath` 与 `containerKind`，两字段必须同时存在或同时缺失。
- `projectRootLastKnownPath` 仅用于未能解析书签时展示和诊断，不能直接绕过授权访问。
- `lastOpenedAt` 只在系统接受打开请求后更新。

### 6.2 ProjectContainer

```swift
struct ProjectContainer: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case workspace
        case project
    }

    let relativePath: String
    let kind: Kind
}
```

不直接持久化扫描时得到的绝对 URL。运行时通过已解析的项目根目录和规范化相对路径生成 URL。

### 6.3 XcodeApplication

```swift
struct XcodeApplication: Equatable, Sendable {
    let url: URL
    let displayName: String
    let bundleIdentifier: String
    let version: String?
    let buildVersion: String?
}
```

全局设置只保存选定 Xcode 的安全书签和上次已知路径；名称和版本在解析后从应用 bundle 重新读取。

### 6.4 持久化根对象

```swift
struct PersistedStore: Codable, Sendable {
    var schemaVersion: Int
    var tasks: [LaunchTask]
    var selectedXcodeBookmark: Data?
    var selectedXcodeLastKnownPath: String?
    var lastSelectedTaskID: UUID?
}
```

当前 `schemaVersion` 为 `2`。版本 1 数据在读取时迁移，不能依靠静默解码失败后清空数据。

## 7. 数据持久化架构

### 7.1 存储位置

数据文件存放于应用容器的 Application Support：

```text
Application Support/<bundle-id>/store-v1.json
Application Support/<bundle-id>/Backups/store-v1.previous.json
```

实际 URL 通过 `FileManager.url(for:in:appropriateFor:create:)` 获取，不硬编码用户路径。

### 7.2 存储方案选择

V1 使用版本化 JSON，而不是 SwiftData/Core Data，原因是：

- 数据结构规模小，预计不超过 1,000 条。
- 不需要关系查询、云同步或多进程并发写入。
- JSON 易于迁移、备份和单元测试。
- 可以用 `Data.write(options: .atomic)` 或临时文件替换保证原子写入。

当未来出现标签多对多、历史记录或同步需求时，再评估 SwiftData。

### 7.3 Repository 协议

```swift
protocol TaskRepository: Sendable {
    func load() async throws -> PersistedStore
    func save(_ store: PersistedStore) async throws
}
```

`JSONTaskRepository` 使用 `actor` 串行化读写，防止收藏、编辑和最近使用同时触发覆盖。

### 7.4 写入流程

1. 在内存中验证完整 `PersistedStore`。
2. 编码为 JSON Data。
3. 将当前有效文件复制或原子替换为 `previous` 备份。
4. 原子写入新文件。
5. 写入成功后更新界面状态。
6. 写入失败时保留内存编辑内容并报告错误，不清空旧文件。

### 7.5 数据恢复

- 主文件解码失败时不进行自动覆盖。
- 记录隐私保护后的错误，并检查 `previous` 是否可解码。
- 若备份有效，由界面提示用户恢复。
- 恢复动作先保留损坏文件，便于诊断。
- 存储文件整体 JSON 语法有效、但某条任务结构无效时，使用自定义 Store Decoder 逐条解码任务；有效任务正常载入，无效条目原样隔离到恢复文件并向用户展示非阻断警告。
- 逐条容错只用于数据恢复，不允许静默丢弃无效任务，也不允许用载入后的有效任务覆盖原始问题文件。

## 8. 文件授权与安全书签

### 8.1 授权入口

- 项目目录：`NSOpenPanel`，`canChooseDirectories = true`，`canChooseFiles = false`。
- Xcode 应用：`NSOpenPanel`，限定 `.application` 内容类型，再校验 bundle identifier。
- 用户取消选择视为正常结果，不记录错误。

### 8.2 创建书签

用户完成选择后，使用 security-scoped bookmark option 创建书签并持久化。上次已知路径只用于展示，不能替代书签。

### 8.3 解析书签

`SecurityScopedBookmarkStore` 提供：

```swift
protocol BookmarkStore: Sendable {
    func createBookmark(for url: URL) throws -> Data
    func resolve(_ data: Data) throws -> ResolvedBookmark
}

struct ResolvedBookmark: Sendable {
    let url: URL
    let isStale: Bool
}
```

解析后处理规则：

1. 调用 `startAccessingSecurityScopedResource()`。
2. 在受控闭包或对象生命周期内执行文件检查、扫描或打开请求。
3. 使用 `defer` 调用 `stopAccessingSecurityScopedResource()`。
4. 若 `isStale` 为 true，在本次访问成功后重新生成并保存书签。

建议使用小型 RAII 包装，避免异常路径漏掉 `stopAccessing...`：

```swift
struct SecurityScopedAccess {
    let url: URL
    private let didStart: Bool

    init(url: URL) {
        self.url = url
        self.didStart = url.startAccessingSecurityScopedResource()
    }

    func close() {
        if didStart {
            url.stopAccessingSecurityScopedResource()
        }
    }
}
```

实际实现应通过 `withSecurityScopedAccess` 闭包进一步约束生命周期，避免值类型复制导致重复关闭。

### 8.4 路径拼接安全

- 存在工程容器时，`containerRelativePath` 必须是相对路径，不能以 `/` 开头。
- 标准化后不得包含逃离根目录的 `..` 段。
- 拼接后使用 `standardizedFileURL`，并验证结果仍位于授权根目录内。
- 工程类型必须与后缀匹配：workspace 对应 `.xcworkspace`，project 对应 `.xcodeproj`。

## 9. 工程扫描服务

### 9.1 接口

```swift
protocol ProjectDiscovering: Sendable {
    func discoverProjects(
        under rootURL: URL,
        maximumDepth: Int,
        resultLimit: Int
    ) async throws -> [ProjectContainer]
}
```

### 9.2 算法

1. 在后台任务中使用 `FileManager.DirectoryEnumerator`。
2. 从根目录开始，最多进入两级子目录。
3. 遇到忽略目录时调用 `skipDescendants()`。
4. 识别 `.xcworkspace` 和 `.xcodeproj` 文件包后记录结果，并跳过包内部。
5. 对规范化相对路径去重。
6. 达到 100 个结果时停止并返回“结果过多”状态。
7. 排序：workspace 在前、深度较浅在前、路径按本地化不区分大小写排序。

### 9.3 忽略项

固定忽略集合：

```text
.git
DerivedData
Pods
.build
.swiftpm
Carthage
build
所有隐藏目录
```

注意：部分使用 CocoaPods 的项目会把 workspace 放在项目根目录，因此忽略 `Pods` 不影响根目录 workspace 的识别。

### 9.4 取消与并发

- 用户重新选择目录时取消上一次扫描任务。
- 枚举循环定期调用 `Task.checkCancellation()`。
- 扫描不在 `MainActor` 上执行。
- 结果回到 `TaskEditorModel` 后再更新 SwiftUI 状态。

## 10. Xcode 发现与选择

### 10.1 接口

```swift
@MainActor
protocol XcodeLocating: Sendable {
    func resolveSelectedXcode(bookmark: Data?) async throws -> XcodeApplication?
    func discoverDefaultXcode() async -> XcodeApplication?
    func validateApplication(at url: URL) throws -> XcodeApplication
}
```

### 10.2 默认发现顺序

1. 尝试解析用户已保存的 Xcode 书签。
2. 使用 `NSWorkspace.urlForApplication(withBundleIdentifier:)` 查找系统注册的 Xcode。
3. 检查标准位置 `/Applications/Xcode.app`，但仍执行完整验证。
4. 无可靠结果时要求用户手动选择。

不调用 `xcode-select`，因为 V1 关心的是图形 Xcode 应用，而不是 Command Line Tools 当前路径。

### 10.3 应用验证

选定 URL 必须满足：

- 是存在且可读的 `.app` bundle。
- `Bundle(url:)` 可创建。
- `CFBundleIdentifier` 精确等于 `com.apple.dt.Xcode`。
- 可以读取基本 bundle 信息。
- `NSWorkspace` 能将其作为应用打开。

不能只通过文件名“Xcode.app”判断，以免打开伪装或错误应用。

### 10.4 多版本策略

V1 使用一个全局 Xcode 设置，不在单个任务中保存 Xcode 版本。这样可以减少配置复杂度，并确保切换 Xcode 后所有任务行为一致。

## 11. 使用 Xcode 打开工程

### 11.1 接口

```swift
@MainActor
protocol ProjectOpening: Sendable {
    func openProject(
        at projectURL: URL,
        using xcodeURL: URL
    ) async throws
}
```

### 11.2 系统实现

`NSWorkspaceProjectOpener` 使用：

- `NSWorkspace.shared.open(_:withApplicationAt:configuration:completionHandler:)`
- `NSWorkspace.OpenConfiguration.activates = true`
- 明确传入一个工程 URL 和选定 Xcode 应用 URL

实现将 completion handler 包装成 `async throws`。只有 completion 返回成功后，用例层才更新 `lastOpenedAt`。

### 11.3 打开序列

```mermaid
sequenceDiagram
    actor User as 用户
    participant View as TaskDetailView
    participant UC as OpenTaskInXcode
    participant Repo as TaskRepository
    participant BM as BookmarkStore
    participant Xcode as XcodeLocator
    participant WS as NSWorkspaceProjectOpener

    User->>View: 点击“用 Xcode 打开”
    View->>UC: open(taskID)
    UC->>Repo: 读取任务和设置
    UC->>Xcode: 解析并验证 Xcode
    UC->>BM: 解析项目目录书签
    UC->>UC: 生成并验证工程 URL
    UC->>WS: 使用指定 Xcode 打开工程
    WS-->>UC: 系统接受或返回错误
    alt 系统接受
        UC->>Repo: 更新 lastOpenedAt
        UC-->>View: success
    else 打开失败
        UC-->>View: 可恢复错误
    end
```

### 11.4 OpenTaskInXcode 用例

执行顺序必须固定：

1. 根据 ID 取得任务。
2. 解析并验证全局 Xcode 设置。
3. 解析项目根目录安全书签。
4. 对陈旧书签准备刷新。
5. 验证根目录存在且为目录。
6. 安全拼接工程相对路径。
7. 验证工程存在、为目录文件包且后缀正确。
8. 调用 `ProjectOpening`。
9. 成功后更新最近使用时间。
10. 若书签陈旧且访问成功，保存新书签。
11. 释放安全作用域。

任何检查失败都不调用后续打开服务，也不更新最近使用时间。

### 11.5 去重与防抖

- `AppModel` 持有 `openingTaskID: UUID?`。
- 当值非空时，不接受新的打开请求。
- 同一按钮在请求期间显示 `ProgressView`。
- completion 返回后清理状态。
- UI 增加 500 毫秒同任务防抖，但正确性不能只依赖按钮禁用；用例入口也应拒绝并发打开。

### 11.6 明确禁止的实现

代码审查应拒绝以下方式进入 V1：

- `Process` 调用 `xed`、`open`、`xcodebuild` 或 `simctl`。
- `NSAppleScript`、Apple Events 或 `System Events`。
- `CGEvent` 键盘事件和模拟 `Cmd+R`。
- 读取或修改 Xcode 用户状态来切换 Scheme。
- 修改项目内容后再打开。

## 12. Finder 显示服务

Finder 服务协议和具体实现标记为 `@MainActor`。工程使用 `activateFileViewerSelecting` 定位，文件夹任务使用 `open` 直接打开目标目录。

规则：

1. 文件夹任务直接打开目标根目录。
2. 工程存在时选中工程文件包。
3. 工程不存在但根目录有效时显示根目录。
4. 根目录也无效时返回与重新定位相关的错误。
5. Finder 操作不更新 `lastOpenedAt`。

## 13. Application 层设计

### 13.1 AppEnvironment

`AppEnvironment` 在应用入口组装具体依赖：

```swift
struct AppEnvironment {
    let taskRepository: any TaskRepository
    let bookmarkStore: any BookmarkStore
    let projectDiscovery: any ProjectDiscovering
    let xcodeLocator: any XcodeLocating
    let projectOpener: any ProjectOpening
    let finderRevealer: any FinderRevealing
}
```

生产环境注入 Infrastructure 实现，测试注入内存仓库和 Mock 服务。不引入第三方依赖注入容器。

### 13.2 AppModel

`@MainActor @Observable` 的 `AppModel` 负责全局状态：

- 应用数据加载状态。
- 任务数组和当前选择。
- 全局 Xcode 状态。
- 当前打开请求。
- 需要展示的全局错误。

### 13.3 TaskListModel

负责：

- 搜索文本和过滤。
- 收藏、最近使用、更新时间排序。
- 当前选择。
- 列表空状态和搜索空状态。

过滤数据在内存中派生，不为每次输入访问文件系统。

### 13.4 TaskEditorModel

维护独立草稿，避免取消编辑时污染已保存对象：

```swift
enum EditorMode {
    case create
    case edit(taskID: UUID)
    case relocate(taskID: UUID)
}
```

主要状态包括目录 URL、扫描状态、候选工程、已选工程、名称、备注、收藏和校验错误。

### 13.5 SettingsModel

负责 Xcode 自动发现、手动选择、bundle 验证和保存设置。设置变化只更新全局配置，不遍历或修改任务。

## 14. Presentation 层设计

### 14.1 主界面

采用 `NavigationSplitView`：

- 左侧：搜索框、任务列表、新建按钮。
- 右侧：任务详情、路径状态、主要打开按钮、Finder 辅助操作。
- 未选择任务时显示中性占位状态。

主窗口设置最小尺寸 760 × 480 点。任务名称采用正文或小标题尺寸，不使用营销页面式大标题。

### 14.2 新建与编辑

使用 sheet 或独立窗口承载表单：

1. 任务名称。
2. 项目目录选择。
3. 工程扫描结果和手动选择。
4. 可选备注和收藏。
5. 取消、保存。

保存按钮由同步字段校验和异步路径校验共同控制。

### 14.3 图标与可访问性

- 打开使用系统可识别的启动/打开图标，并同时显示“用 Xcode 打开”文本。
- Finder、收藏、编辑和删除优先使用 SF Symbols。
- 仅图标按钮必须提供 `.help` 和 accessibility label。
- 错误状态同时使用图标、文本和颜色，不只依赖红色。

### 14.4 错误呈现

错误按影响范围呈现：

- 字段错误：表单内联提示。
- 单任务路径错误：任务详情状态区。
- 打开请求失败：alert，包含恢复操作。
- 数据库级加载错误：主窗口阻断状态，允许恢复备份或打开诊断位置。

## 15. 错误模型

定义稳定领域错误，不直接把 `NSError.localizedDescription` 暴露为唯一文案：

```swift
enum LauncherError: Error, Equatable {
    case taskNotFound
    case xcodeNotConfigured
    case xcodeApplicationMissing(lastKnownPath: String?)
    case invalidXcodeApplication
    case bookmarkResolutionFailed(resource: ResourceKind)
    case projectRootUnavailable(lastKnownPath: String)
    case projectContainerMissing(relativePath: String)
    case invalidProjectContainer
    case projectPathEscapesRoot
    case tooManyDiscoveryResults(limit: Int)
    case workspaceOpenFailed
    case persistenceReadFailed
    case persistenceWriteFailed
    case corruptedStore(backupAvailable: Bool)
}
```

错误到界面文案和操作的映射集中在 `ErrorPresentation`，例如：

| 错误 | 用户提示 | 主要操作 |
| --- | --- | --- |
| `xcodeNotConfigured` | 尚未选择 Xcode | 选择 Xcode |
| `projectRootUnavailable` | 项目目录不可用 | 重新定位 |
| `projectContainerMissing` | 工程文件不存在 | 编辑任务 |
| `invalidXcodeApplication` | 所选应用不是有效 Xcode | 重新选择 |
| `workspaceOpenFailed` | 系统未能用 Xcode 打开工程 | 重试 |
| `corruptedStore` | 任务数据无法读取 | 恢复备份或查看诊断 |

底层错误作为 `underlyingError` 仅供日志记录，不参与 `Equatable` 领域错误。

## 16. 并发模型

- 所有 View Model 标记 `@MainActor`。
- JSON Repository 使用 actor 串行化磁盘访问。
- 文件扫描运行在非主线程异步任务中并支持取消。
- `NSWorkspace` 和 Finder 服务在 `MainActor` 上调用；completion 通过 continuation 转换为 async 接口。
- Security-scoped access 的开始和结束放在同一异步操作边界内。
- 不使用 detached task 持有安全作用域，避免生命周期失控。

## 17. 日志与诊断

使用 `OSLog.Logger`，建议子系统为应用 bundle identifier，分类包括：

- `persistence`
- `bookmark`
- `discovery`
- `workspace`
- `ui`

日志规范：

- 用户完整路径使用 `privacy: .private`。
- 不记录 security-scoped bookmark Data。
- 不记录源码、工程文件内容或用户备注。
- 正常打开记录任务 ID、工程类型和结果，不记录任务名称。
- 错误日志保留系统错误域和错误码，方便本机诊断。

V1 不上传日志，也不集成远程崩溃或遥测 SDK。

## 18. 安全设计

### 18.1 威胁与控制

| 风险 | 控制措施 |
| --- | --- |
| 恶意相对路径逃离授权目录 | 规范化并验证最终 URL 仍位于根目录 |
| 用户误选非 Xcode 应用 | 校验 bundle identifier |
| 路径包含命令字符 | 不使用 Shell 或字符串命令 |
| 删除任务误删源码 | Repository 只管理应用数据，不提供项目删除接口 |
| 书签数据泄露 | 不输出日志、不进入诊断导出文本 |
| 文件扫描范围过大 | 深度和结果数量硬限制、支持取消 |
| 路径变化后打开错误目标 | 每次打开前重新解析书签并验证工程类型 |

### 18.2 Entitlements

预计需要：

```text
com.apple.security.app-sandbox = true
com.apple.security.files.user-selected.read-only = true
com.apple.security.files.bookmarks.app-scope = true
```

不启用网络客户端、Apple Events、下载目录或全盘访问权限。

## 19. 测试架构

### 19.1 单元测试

重点覆盖纯逻辑和用例：

- 任务名称与备注校验。
- workspace/project 后缀映射。
- 相对路径规范化与逃逸阻止。
- 扫描排序和忽略目录规则。
- 搜索匹配和列表排序。
- 打开成功后更新时间。
- 打开失败时不更新时间。
- 重复打开请求被拒绝。
- stale bookmark 刷新流程。
- JSON 编解码和 schema 迁移。
- 单条无效任务的隔离恢复，以及其他有效任务继续载入。
- 原子写失败时保留旧数据。
- 错误到用户恢复操作的映射。

### 19.2 基础设施集成测试

使用临时目录创建最小文件结构，验证：

- 根目录、一级和二级工程能够发现。
- 三级工程不在自动扫描范围。
- 忽略目录不会被遍历。
- 文件名含中文、空格、`#`、括号时正确处理。
- `.xcworkspace` 和 `.xcodeproj` 被视为文件包，不扫描内部。
- 结果上限生效。
- JSON 文件可保存、加载和备份恢复。

涉及真实安全书签和 `NSWorkspace` 的测试在签名应用环境中执行，不依赖普通单元测试宿主。

### 19.3 UI 测试

UI 测试使用内存 Repository 和可控 Mock 服务，通过 launch arguments 注入测试环境：

- 空状态创建入口。
- 搜索和无结果状态。
- 收藏排序。
- 打开中的禁用和进度状态。
- 路径失效错误与重新定位入口。
- 删除确认文案明确“不删除本地项目”。
- Xcode 未配置时跳转设置。

UI 测试不真正启动 Xcode，避免自动化不稳定和影响开发者环境。

### 19.4 手工系统测试

发布前在签名构建上执行：

1. 从真实目录创建任务并重启应用。
2. 使用正式版 Xcode 打开 project。
3. 使用正式版 Xcode 打开 workspace。
4. Xcode 已启动和未启动两种状态。
5. 工程已打开和未打开两种状态。
6. 路径含中文和空格。
7. 外接磁盘移除后重新连接。
8. Xcode 移动或重新选择。
9. 浅色、深色、键盘和 VoiceOver 基础流程。

### 19.5 需求追踪

测试命名包含需求编号，例如：

```text
test_FR011_workspaceSortsBeforeProject()
test_FR041_openUsesConfiguredXcodeURL()
test_FR042_failureDoesNotUpdateLastOpenedAt()
test_AT027_duplicateOpenIsSuppressed()
```

## 20. 构建与质量门槛

### 20.1 Build Settings

- Swift Language Mode：Swift 6。
- Strict Concurrency Checking：Complete。
- Treat Warnings as Errors：CI 的 Debug 和 Release 构建启用。
- App Sandbox：启用。
- Hardened Runtime：发布构建启用。
- Deployment Target：macOS 14.0。

### 20.2 持续集成

若后续建立 Git 仓库和 CI，最小流水线为：

1. `xcodebuild` 编译 Debug。
2. 执行单元测试。
3. 执行不依赖真实 Xcode 启动的 UI 测试。
4. 编译 Release。
5. 检查未引入第三方依赖和禁止 API 路径。

这里的 `xcodebuild` 只用于开发本工具自身的 CI，不属于产品运行时功能。

## 21. 实现阶段划分

### 阶段 1：工程骨架与领域模型

- 创建 macOS SwiftUI 工程和测试 Target。
- 实现领域模型、错误模型和内存 Repository。
- 建立 AppEnvironment 和测试依赖注入。

### 阶段 2：任务持久化与授权

- 实现 JSON Repository、原子写入和 schema 版本。
- 实现目录选择、安全书签创建与解析。
- 完成任务创建、编辑、删除。

### 阶段 3：扫描与主界面

- 实现限制深度的工程扫描。
- 完成主列表、搜索、收藏、详情和路径状态。
- 实现重新定位。

### 阶段 4：Xcode 打开链路

- 实现 Xcode 发现、手动选择和验证。
- 实现 `NSWorkspaceProjectOpener`。
- 完成打开前检查、前台激活、最近使用和错误恢复。

### 阶段 5：质量与发布准备

- 补齐单元测试、UI 测试和手工验收。
- 验证 App Sandbox、签名和书签持久化。
- 完成可访问性、深色模式和日志隐私检查。

## 22. 关键架构决策记录

### ADR-001 使用 NSWorkspace 而不是命令行

- 决策：使用 `NSWorkspace` 指定 Xcode 打开工程。
- 原因：符合原生 macOS 应用模型，不需要 Shell 转义，不绕过 Xcode 页面，也便于激活前台应用。
- 影响：系统回调只能确认打开请求结果，不能确认 Xcode 是否完成索引。

### ADR-002 使用安全书签保存目录授权

- 决策：启用 App Sandbox，并保存 security-scoped bookmark。
- 原因：满足重启后继续访问用户选择目录的需求，同时遵循最小权限。
- 影响：必须正确管理访问生命周期，并处理 stale bookmark。

### ADR-003 使用 JSON 而不是数据库

- 决策：V1 使用版本化 JSON 和原子写入。
- 原因：数据量小、结构简单、无需复杂查询。
- 影响：所有写入由 actor 串行化，未来复杂模型可能需要迁移到 SwiftData。

### ADR-004 全局选择一个 Xcode

- 决策：V1 只设置一个全局 Xcode 应用。
- 原因：满足主要场景并降低任务配置和验证复杂度。
- 影响：需要按项目选择 Xcode 版本的用户需等待后续版本。

### ADR-005 不做 Xcode UI 自动化

- 决策：不使用 AppleScript、辅助功能或键盘模拟。
- 原因：产品目标仅为打开工程；UI 自动化受窗口焦点和 Xcode 版本影响，稳定性与权限成本不符合 V1。
- 影响：用户必须在 Xcode 中手动运行或调试。

## 23. 需求与组件映射

| 需求范围 | 主要组件 |
| --- | --- |
| FR-001 | `AppModel`、`MainView`、`EmptyStateView` |
| FR-010 至 FR-014 | `TaskEditorModel`、`SecurityScopedBookmarkStore`、`CreateTask` |
| FR-020 至 FR-023 | `TaskListModel`、`TaskSidebar`、`JSONTaskRepository` |
| FR-030 至 FR-033 | `TaskDetailView`、`UpdateTask`、`RelocateTask`、`DeleteTask` |
| FR-040 至 FR-043 | `OpenTaskInXcode`、`NSWorkspaceProjectOpener`、`AppModel` |
| FR-050 | `NSWorkspaceFinderRevealer` |
| FR-060 至 FR-062 | `SettingsModel`、`NSWorkspaceXcodeLocator` |
| FR-070 至 FR-071 | `LauncherError`、`ErrorPresentation`、`StoreMigrator` |
| NFR-002 | 后台扫描、内存过滤、结果上限 |
| NFR-003 | actor Repository、原子写入、备份 |
| NFR-004 | App Sandbox、安全书签、OSLog 隐私 |
| NFR-005 | SwiftUI accessibility、系统颜色、键盘行为 |

## 24. 开发前需要固定的工程参数

创建 Xcode 工程时应记录并统一以下值：

- 最终产品名称。
- Bundle Identifier。
- Development Team 和签名方式。
- 最低 macOS 版本是否维持 14.0。
- 是否计划进行 Mac App Store 分发或仅本地/签名分发。

这些参数不会改变核心分层，但会影响容器路径、Entitlements、签名测试和发布流程。
