import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    @Published private(set) var store: PersistedStore = .empty
    @Published private(set) var loadState: LoadState = .idle
    @Published var selectedTaskID: UUID?
    @Published var searchText = ""
    @Published private(set) var currentXcode: XcodeApplication?
    @Published private(set) var openingTaskID: UUID?
    @Published private(set) var pathStatuses: [UUID: TaskPathStatus] = [:]
    @Published var alert: AlertState?

    let environment: AppEnvironment
    private let openTaskUseCase: OpenTaskInXcode

    init(environment: AppEnvironment) {
        self.environment = environment
        self.openTaskUseCase = OpenTaskInXcode(
            bookmarkStore: environment.bookmarkStore,
            xcodeLocator: environment.xcodeLocator,
            projectOpener: environment.projectOpener
        )
    }

    var tasks: [LaunchTask] {
        store.tasks
    }

    var selectedTask: LaunchTask? {
        guard let selectedTaskID else { return nil }
        return store.tasks.first { $0.id == selectedTaskID }
    }

    var filteredTasks: [LaunchTask] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [LaunchTask]

        if query.isEmpty {
            filtered = store.tasks
        } else {
            filtered = store.tasks.filter { task in
                task.name.localizedCaseInsensitiveContains(query)
                    || task.note.localizedCaseInsensitiveContains(query)
                    || (task.container?.relativePath.localizedCaseInsensitiveContains(query) ?? false)
                    || URL(fileURLWithPath: task.projectRootLastKnownPath)
                        .lastPathComponent
                        .localizedCaseInsensitiveContains(query)
            }
        }

        return filtered.sorted(by: Self.taskSort)
    }

    var isXcodeReady: Bool {
        currentXcode != nil
    }

    func load() async {
        guard loadState == .idle else { return }
        loadState = .loading

        do {
            let loadedStore = try await environment.taskRepository.load()
            store = loadedStore
            selectedTaskID = loadedStore.lastSelectedTaskID.flatMap { selectedID in
                loadedStore.tasks.contains { $0.id == selectedID } ? selectedID : nil
            } ?? loadedStore.tasks.sorted(by: Self.taskSort).first?.id

            if loadedStore.selectedXcodeBookmark != nil {
                currentXcode = try? environment.xcodeLocator.resolveSelectedXcode(
                    bookmark: loadedStore.selectedXcodeBookmark
                )
            } else {
                currentXcode = environment.xcodeLocator.discoverDefaultXcode()
            }

            refreshAllPathStatuses()
            loadState = .loaded
            presentRecoveryNoticeIfNeeded(loadedStore.recoveryNotice)
        } catch let error as LauncherError {
            loadState = .failed
            alert = AlertState(error: error)
        } catch {
            loadState = .failed
            alert = AlertState(error: .persistenceReadFailed)
        }
    }

    func selectTask(_ id: UUID?) {
        selectedTaskID = id
        guard store.lastSelectedTaskID != id else { return }
        store.lastSelectedTaskID = id
        Task { await persistCurrentStore() }
    }

    func saveTask(_ task: LaunchTask) async -> Bool {
        do {
            try validate(task: task)
            var updatedStore = store
            if let index = updatedStore.tasks.firstIndex(where: { $0.id == task.id }) {
                updatedStore.tasks[index] = task
            } else {
                updatedStore.tasks.append(task)
            }
            updatedStore.lastSelectedTaskID = task.id
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
            selectedTaskID = task.id
            pathStatuses[task.id] = pathStatus(for: task)
            return true
        } catch let error as LauncherError {
            alert = AlertState(error: error)
            return false
        } catch {
            alert = AlertState(error: .persistenceWriteFailed)
            return false
        }
    }

    func deleteTask(id: UUID) async {
        guard let currentIndex = store.tasks.firstIndex(where: { $0.id == id }) else {
            alert = AlertState(error: .taskNotFound)
            return
        }

        var updatedStore = store
        updatedStore.tasks.remove(at: currentIndex)
        let sortedRemaining = updatedStore.tasks.sorted(by: Self.taskSort)
        let nextSelection = sortedRemaining.indices.contains(currentIndex)
            ? sortedRemaining[currentIndex].id
            : sortedRemaining.last?.id
        updatedStore.lastSelectedTaskID = nextSelection

        do {
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
            pathStatuses[id] = nil
            selectedTaskID = nextSelection
        } catch {
            alert = AlertState(error: .persistenceWriteFailed)
        }
    }

    func toggleFavorite(id: UUID) async {
        guard let index = store.tasks.firstIndex(where: { $0.id == id }) else { return }
        var updatedStore = store
        updatedStore.tasks[index].isFavorite.toggle()
        updatedStore.tasks[index].updatedAt = Date()

        do {
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
        } catch {
            alert = AlertState(error: .persistenceWriteFailed)
        }
    }

    func openTask(id: UUID) async {
        guard openingTaskID == nil else {
            alert = AlertState(error: .openAlreadyInProgress)
            return
        }
        guard let task = store.tasks.first(where: { $0.id == id }) else {
            alert = AlertState(error: .taskNotFound)
            return
        }

        openingTaskID = id
        defer { openingTaskID = nil }

        do {
            let result = try await openTaskUseCase.execute(
                task: task,
                selectedXcodeBookmark: store.selectedXcodeBookmark,
                fallbackXcode: currentXcode
            )

            var updatedStore = store
            guard let index = updatedStore.tasks.firstIndex(where: { $0.id == id }) else {
                throw LauncherError.taskNotFound
            }
            updatedStore.tasks[index] = result.task
            updatedStore.selectedXcodeBookmark = result.refreshedXcodeBookmark
            updatedStore.selectedXcodeLastKnownPath = currentXcode?.url.path
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
            pathStatuses[id] = .valid
        } catch let error as LauncherError {
            pathStatuses[id] = pathStatus(for: task)
            alert = AlertState(error: error)
        } catch {
            alert = AlertState(
                error: .workspaceOpenFailed(description: (error as NSError).localizedDescription)
            )
        }
    }

    func openTaskInFinder(id: UUID) {
        guard let task = store.tasks.first(where: { $0.id == id }) else {
            alert = AlertState(error: .taskNotFound)
            return
        }

        do {
            let resolved = try environment.bookmarkStore.resolve(task.projectRootBookmark)
            let didStart = resolved.url.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(
                atPath: resolved.url.path,
                isDirectory: &isDirectory
            ), isDirectory.boolValue else {
                throw LauncherError.projectRootUnavailable(
                    lastKnownPath: task.projectRootLastKnownPath
                )
            }

            if let container = task.container {
                if let projectURL = try? ProjectPathValidator.containerURL(
                    rootURL: resolved.url,
                    relativePath: container.relativePath,
                    kind: container.kind
                ) {
                    environment.finderRevealer.reveal(projectURL)
                } else {
                    environment.finderRevealer.reveal(resolved.url)
                }
            } else {
                environment.finderRevealer.openDirectory(resolved.url)
            }
        } catch let error as LauncherError {
            alert = AlertState(error: error)
        } catch {
            alert = AlertState(error: .bookmarkResolutionFailed)
        }
    }

    func chooseXcodeApplication() async {
        let panel = NSOpenPanel()
        panel.title = "选择 Xcode"
        panel.message = "请选择用于打开工程的 Xcode.app"
        panel.prompt = "选择"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let application = try environment.xcodeLocator.validateApplication(at: url)
            let bookmark = try environment.bookmarkStore.createBookmark(for: url)
            var updatedStore = store
            updatedStore.selectedXcodeBookmark = bookmark
            updatedStore.selectedXcodeLastKnownPath = url.path
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
            currentXcode = application
        } catch let error as LauncherError {
            alert = AlertState(error: error)
        } catch {
            alert = AlertState(error: .persistenceWriteFailed)
        }
    }

    func makeEditorModel(route: TaskEditorRoute) -> TaskEditorModel {
        let existingTask: LaunchTask?
        switch route.kind {
        case .create:
            existingTask = nil
        case let .edit(id), let .relocate(id):
            existingTask = store.tasks.first { $0.id == id }
        }
        return TaskEditorModel(
            route: route,
            existingTask: existingTask,
            bookmarkStore: environment.bookmarkStore,
            projectDiscovery: environment.projectDiscovery
        )
    }

    func refreshPathStatus(for id: UUID) {
        guard let task = store.tasks.first(where: { $0.id == id }) else { return }
        pathStatuses[id] = pathStatus(for: task)
    }

    private func refreshAllPathStatuses() {
        pathStatuses = Dictionary(
            uniqueKeysWithValues: store.tasks.map { ($0.id, pathStatus(for: $0)) }
        )
    }

    private func pathStatus(for task: LaunchTask) -> TaskPathStatus {
        let resolved: ResolvedBookmark
        do {
            resolved = try environment.bookmarkStore.resolve(task.projectRootBookmark)
        } catch {
            return .permissionRequired
        }

        let didStart = resolved.url.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                resolved.url.stopAccessingSecurityScopedResource()
            }
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: resolved.url.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            return .rootUnavailable
        }

        guard let container = task.container else {
            return .valid
        }

        do {
            _ = try ProjectPathValidator.containerURL(
                rootURL: resolved.url,
                relativePath: container.relativePath,
                kind: container.kind
            )
            return .valid
        } catch LauncherError.projectContainerMissing {
            return .containerMissing
        } catch {
            return .invalidContainer
        }
    }

    private func validate(task: LaunchTask) throws {
        let trimmedName = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(trimmedName.count) else {
            throw LauncherError.invalidTaskName
        }
        guard task.note.count <= 500 else {
            throw LauncherError.noteTooLong
        }
    }

    private func persistCurrentStore() async {
        do {
            var updatedStore = store
            try await environment.taskRepository.save(updatedStore)
            updatedStore.recoveryNotice = nil
            store = updatedStore
        } catch {
            alert = AlertState(error: .persistenceWriteFailed)
        }
    }

    private func presentRecoveryNoticeIfNeeded(_ notice: StoreRecoveryNotice?) {
        switch notice {
        case .restoredFromBackup:
            alert = AlertState(
                title: "已载入备份",
                message: "主任务数据无法读取，当前显示最近一次有效备份。原文件没有被覆盖。"
            )
        case let .skippedInvalidTasks(count, recoveryFile):
            let suffix = recoveryFile.map { " 原始数据已保存在 Recovery/\($0)。" } ?? ""
            alert = AlertState(
                title: "部分任务无法读取",
                message: "已跳过 \(count) 条无效任务，其余任务仍可使用。\(suffix)"
            )
        case .none:
            break
        }
    }

    private static func taskSort(_ lhs: LaunchTask, _ rhs: LaunchTask) -> Bool {
        if lhs.isFavorite != rhs.isFavorite {
            return lhs.isFavorite
        }
        switch (lhs.lastOpenedAt, rhs.lastOpenedAt) {
        case let (.some(left), .some(right)) where left != right:
            return left > right
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        default:
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}
