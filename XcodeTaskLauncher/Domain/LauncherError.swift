import Foundation

enum LauncherError: Error, Equatable, Sendable {
    case invalidTaskName
    case noteTooLong
    case taskNotFound
    case xcodeNotConfigured
    case xcodeApplicationMissing(lastKnownPath: String?)
    case invalidXcodeApplication
    case bookmarkCreationFailed
    case bookmarkResolutionFailed
    case securityScopeDenied
    case projectRootUnavailable(lastKnownPath: String)
    case projectContainerMissing(relativePath: String)
    case invalidProjectContainer
    case projectOutsideRoot
    case projectPathEscapesRoot
    case noProjectFound
    case tooManyDiscoveryResults(limit: Int)
    case taskHasNoXcodeProject
    case workspaceOpenFailed(description: String?)
    case persistenceReadFailed
    case persistenceWriteFailed
    case unsupportedSchemaVersion(Int)
    case corruptedStore(backupAvailable: Bool)
    case openAlreadyInProgress

    var title: String {
        switch self {
        case .invalidTaskName, .noteTooLong:
            "请检查任务信息"
        case .taskNotFound:
            "任务不存在"
        case .xcodeNotConfigured, .xcodeApplicationMissing, .invalidXcodeApplication,
             .taskHasNoXcodeProject:
            "Xcode 不可用"
        case .bookmarkCreationFailed, .bookmarkResolutionFailed, .securityScopeDenied:
            "无法访问项目"
        case .projectRootUnavailable, .projectContainerMissing, .invalidProjectContainer,
             .projectOutsideRoot, .projectPathEscapesRoot, .noProjectFound,
             .tooManyDiscoveryResults:
            "项目路径不可用"
        case .workspaceOpenFailed:
            "无法用 Xcode 打开"
        case .persistenceReadFailed, .persistenceWriteFailed, .unsupportedSchemaVersion,
             .corruptedStore:
            "任务数据错误"
        case .openAlreadyInProgress:
            "正在打开项目"
        }
    }

    var message: String {
        switch self {
        case .invalidTaskName:
            "任务名称需要包含 1 至 80 个非空白字符。"
        case .noteTooLong:
            "备注不能超过 500 个字符。"
        case .taskNotFound:
            "该任务可能已经被删除，请刷新任务列表。"
        case .xcodeNotConfigured:
            "尚未选择可用的 Xcode，请先在设置中选择。"
        case let .xcodeApplicationMissing(path):
            if let path {
                "上次选择的 Xcode 已移动或删除：\(path)"
            } else {
                "上次选择的 Xcode 已移动或删除。"
            }
        case .invalidXcodeApplication:
            "所选应用不是有效的 Xcode，请重新选择 Xcode.app。"
        case .bookmarkCreationFailed:
            "无法保存该位置的访问授权，请重新选择。"
        case .bookmarkResolutionFailed:
            "已保存的目录授权已经失效，请重新定位项目。"
        case .securityScopeDenied:
            "macOS 未授予该位置的访问权限，请重新选择目录。"
        case let .projectRootUnavailable(path):
            "项目目录不存在或所在磁盘未挂载：\(path)"
        case let .projectContainerMissing(path):
            "找不到已配置的工程文件：\(path)"
        case .invalidProjectContainer:
            "请选择有效的 .xcworkspace 或 .xcodeproj 文件包。"
        case .projectOutsideRoot:
            "工程文件必须位于当前选择的项目目录内。"
        case .projectPathEscapesRoot:
            "工程路径超出了已授权的项目目录。"
        case .noProjectFound:
            "目录中没有发现 Xcode 工程，可以换一个目录或手动选择。"
        case let .tooManyDiscoveryResults(limit):
            "扫描结果超过 \(limit) 个，请缩小目录范围或手动选择工程。"
        case .taskHasNoXcodeProject:
            "该任务只关联了文件夹，请使用 Finder 打开。"
        case let .workspaceOpenFailed(description):
            if let description, !description.isEmpty {
                "系统未能提交打开请求：\(description)"
            } else {
                "系统未能提交打开请求，请确认 Xcode 和工程文件可用后重试。"
            }
        case .persistenceReadFailed:
            "无法读取本地任务数据。原数据不会被覆盖。"
        case .persistenceWriteFailed:
            "无法保存任务数据，请检查磁盘空间和目录权限。"
        case let .unsupportedSchemaVersion(version):
            "任务数据版本 \(version) 高于当前应用支持的版本。"
        case let .corruptedStore(backupAvailable):
            backupAvailable
                ? "任务数据已损坏，但检测到可用备份。"
                : "任务数据已损坏，且没有可用备份。原文件不会被覆盖。"
        case .openAlreadyInProgress:
            "请等待当前打开请求完成。"
        }
    }
}

struct AlertState: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String

    init(error: LauncherError) {
        title = error.title
        message = error.message
    }

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    static func == (lhs: AlertState, rhs: AlertState) -> Bool {
        lhs.id == rhs.id
    }
}
