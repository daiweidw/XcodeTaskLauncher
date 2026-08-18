import Foundation

enum ProjectContainerKind: String, Codable, CaseIterable, Sendable {
    case workspace
    case project

    var fileExtension: String {
        switch self {
        case .workspace: "xcworkspace"
        case .project: "xcodeproj"
        }
    }

    var displayName: String {
        switch self {
        case .workspace: "Workspace"
        case .project: "Project"
        }
    }

    init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "xcworkspace": self = .workspace
        case "xcodeproj": self = .project
        default: return nil
        }
    }
}

struct ProjectContainer: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { relativePath }

    let relativePath: String
    let kind: ProjectContainerKind

    var displayName: String {
        URL(fileURLWithPath: relativePath).lastPathComponent
    }

    var directoryDepth: Int {
        max(relativePath.split(separator: "/").count - 1, 0)
    }
}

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

    var isFolderOnly: Bool {
        container == nil
    }

    init(
        id: UUID,
        name: String,
        note: String,
        isFavorite: Bool,
        projectRootBookmark: Data,
        projectRootLastKnownPath: String,
        container: ProjectContainer?,
        createdAt: Date,
        updatedAt: Date,
        lastOpenedAt: Date?
    ) {
        self.id = id
        self.name = name
        self.note = note
        self.isFavorite = isFavorite
        self.projectRootBookmark = projectRootBookmark
        self.projectRootLastKnownPath = projectRootLastKnownPath
        self.container = container
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case note
        case isFavorite
        case projectRootBookmark
        case projectRootLastKnownPath
        case containerRelativePath
        case containerKind
        case createdAt
        case updatedAt
        case lastOpenedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        note = try values.decode(String.self, forKey: .note)
        isFavorite = try values.decode(Bool.self, forKey: .isFavorite)
        projectRootBookmark = try values.decode(Data.self, forKey: .projectRootBookmark)
        projectRootLastKnownPath = try values.decode(String.self, forKey: .projectRootLastKnownPath)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        lastOpenedAt = try values.decodeIfPresent(Date.self, forKey: .lastOpenedAt)

        let relativePath = try values.decodeIfPresent(String.self, forKey: .containerRelativePath)
        let kind = try values.decodeIfPresent(ProjectContainerKind.self, forKey: .containerKind)
        switch (relativePath, kind) {
        case let (.some(relativePath), .some(kind)):
            container = ProjectContainer(relativePath: relativePath, kind: kind)
        case (.none, .none):
            container = nil
        default:
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: decoder.codingPath,
                    debugDescription: "Xcode project path and kind must both be present or absent."
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(note, forKey: .note)
        try values.encode(isFavorite, forKey: .isFavorite)
        try values.encode(projectRootBookmark, forKey: .projectRootBookmark)
        try values.encode(projectRootLastKnownPath, forKey: .projectRootLastKnownPath)
        try values.encodeIfPresent(container?.relativePath, forKey: .containerRelativePath)
        try values.encodeIfPresent(container?.kind, forKey: .containerKind)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
    }
}

struct XcodeApplication: Equatable, Sendable {
    let url: URL
    let displayName: String
    let bundleIdentifier: String
    let version: String?
    let buildVersion: String?

    var versionDescription: String {
        switch (version, buildVersion) {
        case let (.some(version), .some(build)):
            "\(version) (\(build))"
        case let (.some(version), .none):
            version
        default:
            "版本未知"
        }
    }
}

enum StoreRecoveryNotice: Equatable, Sendable {
    case restoredFromBackup
    case skippedInvalidTasks(count: Int, recoveryFile: String?)
}

struct PersistedStore: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int
    var tasks: [LaunchTask]
    var selectedXcodeBookmark: Data?
    var selectedXcodeLastKnownPath: String?
    var lastSelectedTaskID: UUID?
    var recoveryNotice: StoreRecoveryNotice?

    static var empty: PersistedStore {
        PersistedStore(
            schemaVersion: currentSchemaVersion,
            tasks: [],
            selectedXcodeBookmark: nil,
            selectedXcodeLastKnownPath: nil,
            lastSelectedTaskID: nil,
            recoveryNotice: nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case tasks
        case selectedXcodeBookmark
        case selectedXcodeLastKnownPath
        case lastSelectedTaskID
    }

    init(
        schemaVersion: Int,
        tasks: [LaunchTask],
        selectedXcodeBookmark: Data?,
        selectedXcodeLastKnownPath: String?,
        lastSelectedTaskID: UUID?,
        recoveryNotice: StoreRecoveryNotice?
    ) {
        self.schemaVersion = schemaVersion
        self.tasks = tasks
        self.selectedXcodeBookmark = selectedXcodeBookmark
        self.selectedXcodeLastKnownPath = selectedXcodeLastKnownPath
        self.lastSelectedTaskID = lastSelectedTaskID
        self.recoveryNotice = recoveryNotice
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)

        let decodedTasks = try container.decode([LossyDecodable<LaunchTask>].self, forKey: .tasks)
        tasks = decodedTasks.compactMap(\.value)
        let invalidCount = decodedTasks.count - tasks.count
        recoveryNotice = invalidCount > 0 ? .skippedInvalidTasks(count: invalidCount, recoveryFile: nil) : nil

        selectedXcodeBookmark = try container.decodeIfPresent(Data.self, forKey: .selectedXcodeBookmark)
        selectedXcodeLastKnownPath = try container.decodeIfPresent(String.self, forKey: .selectedXcodeLastKnownPath)
        lastSelectedTaskID = try container.decodeIfPresent(UUID.self, forKey: .lastSelectedTaskID)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(tasks, forKey: .tasks)
        try container.encodeIfPresent(selectedXcodeBookmark, forKey: .selectedXcodeBookmark)
        try container.encodeIfPresent(selectedXcodeLastKnownPath, forKey: .selectedXcodeLastKnownPath)
        try container.encodeIfPresent(lastSelectedTaskID, forKey: .lastSelectedTaskID)
    }
}

private struct LossyDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

enum TaskPathStatus: Equatable, Sendable {
    case checking
    case valid
    case permissionRequired
    case rootUnavailable
    case containerMissing
    case invalidContainer

    var label: String {
        switch self {
        case .checking: "正在检查"
        case .valid: "路径有效"
        case .permissionRequired: "需要重新授权"
        case .rootUnavailable: "项目目录不可用"
        case .containerMissing: "工程文件不存在"
        case .invalidContainer: "工程文件无效"
        }
    }

    var systemImage: String {
        switch self {
        case .checking: "clock"
        case .valid: "checkmark.circle.fill"
        case .permissionRequired: "lock.trianglebadge.exclamationmark"
        case .rootUnavailable: "externaldrive.badge.exclamationmark"
        case .containerMissing, .invalidContainer: "exclamationmark.triangle.fill"
        }
    }
}

enum ProjectPathValidator {
    static func relativePath(for childURL: URL, under rootURL: URL) throws -> String {
        let root = rootURL.resolvingSymlinksInPath().standardizedFileURL
        let child = childURL.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"

        guard child.path.hasPrefix(rootPrefix) else {
            throw LauncherError.projectOutsideRoot
        }

        let relativePath = String(child.path.dropFirst(rootPrefix.count))
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else {
            throw LauncherError.invalidProjectContainer
        }
        return relativePath
    }

    static func containerURL(
        rootURL: URL,
        relativePath: String,
        kind: ProjectContainerKind,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.split(separator: "/").contains("..")
        else {
            throw LauncherError.projectPathEscapesRoot
        }

        let root = rootURL.resolvingSymlinksInPath().standardizedFileURL
        let candidate = root
            .appendingPathComponent(relativePath)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"

        guard candidate.path.hasPrefix(rootPrefix) else {
            throw LauncherError.projectPathEscapesRoot
        }
        guard candidate.pathExtension.lowercased() == kind.fileExtension else {
            throw LauncherError.invalidProjectContainer
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory) else {
            throw LauncherError.projectContainerMissing(relativePath: relativePath)
        }
        guard isDirectory.boolValue else {
            throw LauncherError.invalidProjectContainer
        }
        return candidate
    }
}
