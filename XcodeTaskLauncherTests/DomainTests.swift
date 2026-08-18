import Foundation
import Testing
@testable import XcodeTaskLauncher

struct DomainTests {
    @Test
    func projectKindRecognizesOnlySupportedExtensions() {
        #expect(ProjectContainerKind(fileExtension: "xcworkspace") == .workspace)
        #expect(ProjectContainerKind(fileExtension: "XCODEPROJ") == .project)
        #expect(ProjectContainerKind(fileExtension: "swift") == nil)
    }

    @Test
    func validatorAcceptsProjectInsideRoot() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent("示例 Project.xcodeproj", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)

        let relativePath = try ProjectPathValidator.relativePath(for: project, under: root)
        let resolved = try ProjectPathValidator.containerURL(
            rootURL: root,
            relativePath: relativePath,
            kind: .project
        )

        #expect(relativePath == "示例 Project.xcodeproj")
        #expect(resolved.resolvingSymlinksInPath() == project.resolvingSymlinksInPath())
    }

    @Test
    func validatorRejectsEscapingRelativePath() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(throws: LauncherError.projectPathEscapesRoot) {
            try ProjectPathValidator.containerURL(
                rootURL: root,
                relativePath: "../Outside.xcodeproj",
                kind: .project
            )
        }
    }

    @Test
    func repositoryRoundTripsStoreAndCreatesBackup() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = JSONTaskRepository(directoryURL: directory)
        let task = sampleTask(name: "第一次")
        var store = PersistedStore.empty
        store.tasks = [task]

        try await repository.save(store)
        var loaded = try await repository.load()
        #expect(loaded.tasks == [task])

        loaded.tasks[0].name = "第二次"
        try await repository.save(loaded)

        let backupURL = directory
            .appendingPathComponent("Backups", isDirectory: true)
            .appendingPathComponent("store-v1.previous.json")
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
    }

    @Test
    func repositoryPreservesCorruptPrimaryWhenSavingRecoveredBackup() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = JSONTaskRepository(directoryURL: directory)
        var firstStore = PersistedStore.empty
        firstStore.tasks = [sampleTask(name: "备份任务")]
        try await repository.save(firstStore)

        var secondStore = firstStore
        secondStore.tasks[0].name = "当前任务"
        try await repository.save(secondStore)

        let storeURL = directory.appendingPathComponent("store-v1.json")
        try Data("not-json".utf8).write(to: storeURL, options: .atomic)

        let recoveredStore = try await repository.load()
        #expect(recoveredStore.tasks[0].name == "备份任务")
        #expect(recoveredStore.recoveryNotice == .restoredFromBackup)
        try await repository.save(recoveredStore)

        let recoveryDirectory = directory.appendingPathComponent("Recovery", isDirectory: true)
        let recoveryFiles = try FileManager.default.contentsOfDirectory(
            at: recoveryDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(!recoveryFiles.isEmpty)

        let reloadedStore = try await repository.load()
        #expect(reloadedStore.tasks[0].name == "备份任务")
    }

    @Test
    func storeDecoderSkipsOnlyInvalidTask() throws {
        let validTask = sampleTask(name: "有效任务")
        var store = PersistedStore.empty
        store.tasks = [validTask]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(store)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var tasks = try #require(object["tasks"] as? [[String: Any]])
        tasks.append(["name": 42])
        object["tasks"] = tasks
        let mixedData = try JSONSerialization.data(withJSONObject: object)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(PersistedStore.self, from: mixedData)

        #expect(decoded.tasks == [validTask])
        #expect(decoded.recoveryNotice == .skippedInvalidTasks(count: 1, recoveryFile: nil))
    }

    @Test
    func folderTaskRoundTripsWithoutXcodeContainer() throws {
        var store = PersistedStore.empty
        store.tasks = [sampleTask(name: "图片压缩", container: nil)]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(store)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(PersistedStore.self, from: data)

        #expect(decoded.tasks == store.tasks)
        #expect(decoded.tasks[0].isFolderOnly)
    }

    @Test
    func repositoryMigratesVersionOneStore() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = PersistedStore.empty
        store.schemaVersion = 1
        store.tasks = [sampleTask(name: "旧版任务")]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(store)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("store-v1.json"), options: .atomic)

        let migrated = try await JSONTaskRepository(directoryURL: directory).load()

        #expect(migrated.schemaVersion == PersistedStore.currentSchemaVersion)
        #expect(migrated.tasks == store.tasks)
    }

    @Test @MainActor
    func openUseCaseSubmitsExactProjectAndUpdatesLastOpenedTime() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let projectURL = root.appendingPathComponent("Sample.xcodeproj", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)

        var task = sampleTask(name: "打开测试")
        task.projectRootBookmark = Data([9])
        task.projectRootLastKnownPath = root.path
        let xcode = XcodeApplication(
            url: URL(fileURLWithPath: "/Applications/Xcode.app", isDirectory: true),
            displayName: "Xcode",
            bundleIdentifier: "com.apple.dt.Xcode",
            version: "26.5",
            buildVersion: nil
        )
        let opener = RecordingProjectOpener()
        let useCase = OpenTaskInXcode(
            bookmarkStore: FixedBookmarkStore(rootURL: root),
            xcodeLocator: StubXcodeLocator(application: xcode),
            projectOpener: opener
        )

        let result = try await useCase.execute(
            task: task,
            selectedXcodeBookmark: nil,
            fallbackXcode: xcode
        )

        #expect(opener.openedProjectURL == projectURL)
        #expect(opener.usedXcodeURL == xcode.url)
        #expect(result.task.lastOpenedAt != nil)
        #expect(result.task.updatedAt == task.updatedAt)
    }

    @Test @MainActor
    func openUseCaseRejectsFolderOnlyTaskBeforeResolvingXcode() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        var task = sampleTask(name: "文件夹任务", container: nil)
        task.projectRootBookmark = Data([9])
        task.projectRootLastKnownPath = root.path
        let xcode = XcodeApplication(
            url: URL(fileURLWithPath: "/Applications/Xcode.app", isDirectory: true),
            displayName: "Xcode",
            bundleIdentifier: "com.apple.dt.Xcode",
            version: nil,
            buildVersion: nil
        )
        let useCase = OpenTaskInXcode(
            bookmarkStore: FixedBookmarkStore(rootURL: root),
            xcodeLocator: StubXcodeLocator(application: xcode),
            projectOpener: RecordingProjectOpener()
        )

        await #expect(throws: LauncherError.taskHasNoXcodeProject) {
            try await useCase.execute(
                task: task,
                selectedXcodeBookmark: nil,
                fallbackXcode: xcode
            )
        }
    }

    @Test @MainActor
    func editorAllowsFolderOnlyTaskToBeSaved() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        var task = sampleTask(name: "目录快捷方式", container: nil)
        task.projectRootBookmark = Data([9])
        task.projectRootLastKnownPath = root.path
        let model = TaskEditorModel(
            route: TaskEditorRoute(kind: .edit(task.id)),
            existingTask: task,
            bookmarkStore: FixedBookmarkStore(rootURL: root),
            projectDiscovery: EmptyProjectDiscovery()
        )

        #expect(model.canSave)
        #expect(try model.makeTask().isFolderOnly)
    }

    private func sampleTask(
        name: String,
        container: ProjectContainer? = ProjectContainer(
            relativePath: "Sample.xcodeproj",
            kind: .project
        )
    ) -> LaunchTask {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        return LaunchTask(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            name: name,
            note: "",
            isFavorite: false,
            projectRootBookmark: Data([1, 2, 3]),
            projectRootLastKnownPath: "/tmp/Sample",
            container: container,
            createdAt: date,
            updatedAt: date,
            lastOpenedAt: nil
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("XcodeTaskLauncherTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private struct FixedBookmarkStore: BookmarkStoring {
    let rootURL: URL

    func createBookmark(for url: URL) throws -> Data {
        Data([9])
    }

    func resolve(_ data: Data) throws -> ResolvedBookmark {
        ResolvedBookmark(url: rootURL, isStale: false)
    }
}

private struct EmptyProjectDiscovery: ProjectDiscovering {
    func discoverProjects(
        under rootURL: URL,
        maximumDepth: Int,
        resultLimit: Int
    ) async throws -> [ProjectContainer] {
        []
    }
}

@MainActor
private final class StubXcodeLocator: XcodeLocating {
    let application: XcodeApplication

    init(application: XcodeApplication) {
        self.application = application
    }

    func resolveSelectedXcode(bookmark: Data?) throws -> XcodeApplication? {
        application
    }

    func discoverDefaultXcode() -> XcodeApplication? {
        application
    }

    func validateApplication(at url: URL) throws -> XcodeApplication {
        application
    }
}

@MainActor
private final class RecordingProjectOpener: ProjectOpening {
    private(set) var openedProjectURL: URL?
    private(set) var usedXcodeURL: URL?

    func openProject(at projectURL: URL, using xcodeURL: URL) async throws {
        openedProjectURL = projectURL
        usedXcodeURL = xcodeURL
    }
}
