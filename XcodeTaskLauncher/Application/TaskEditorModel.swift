import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

struct TaskEditorRoute: Identifiable, Equatable {
    enum Kind: Equatable {
        case create
        case edit(UUID)
        case relocate(UUID)
    }

    let id = UUID()
    let kind: Kind
}

@MainActor
final class TaskEditorModel: ObservableObject {
    enum ScanState: Equatable {
        case idle
        case scanning
        case results
        case empty
        case failed(String)
    }

    let route: TaskEditorRoute
    let existingTask: LaunchTask?

    @Published var name: String
    @Published var note: String
    @Published var isFavorite: Bool
    @Published private(set) var projectRootDisplayPath: String
    @Published private(set) var candidates: [ProjectContainer]
    @Published var selectedRelativePath: String?
    @Published private(set) var scanState: ScanState
    @Published private(set) var validationMessage: String?

    private let bookmarkStore: any BookmarkStoring
    private let projectDiscovery: any ProjectDiscovering
    private var projectRootBookmark: Data?
    private var projectRootURL: URL?
    private var scanTask: Task<Void, Never>?

    init(
        route: TaskEditorRoute,
        existingTask: LaunchTask?,
        bookmarkStore: any BookmarkStoring,
        projectDiscovery: any ProjectDiscovering
    ) {
        self.route = route
        self.existingTask = existingTask
        self.bookmarkStore = bookmarkStore
        self.projectDiscovery = projectDiscovery
        self.name = existingTask?.name ?? ""
        self.note = existingTask?.note ?? ""
        self.isFavorite = existingTask?.isFavorite ?? false
        self.projectRootDisplayPath = existingTask?.projectRootLastKnownPath ?? ""
        self.projectRootBookmark = existingTask?.projectRootBookmark
        self.candidates = existingTask?.container.map { [$0] } ?? []
        self.selectedRelativePath = existingTask?.container?.relativePath
        if let existingTask {
            self.scanState = existingTask.isFolderOnly ? .empty : .results
        } else {
            self.scanState = .idle
        }
    }

    deinit {
        scanTask?.cancel()
    }

    var title: String {
        switch route.kind {
        case .create: "新建任务"
        case .edit: "编辑任务"
        case .relocate: "重新定位项目"
        }
    }

    var canSave: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...80).contains(trimmedName.count)
            && note.count <= 500
            && projectRootBookmark != nil
            && scanState != .scanning
            && (selectedContainer != nil || scanState == .empty)
    }

    var selectedContainer: ProjectContainer? {
        guard let selectedRelativePath else { return nil }
        return candidates.first { $0.relativePath == selectedRelativePath }
    }

    var shouldRequireExplicitProjectChoice: Bool {
        candidates.count > 1 && selectedRelativePath == nil
    }

    func chooseProjectDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择项目目录"
        panel.message = "请选择要保存为任务的目标目录"
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            projectRootBookmark = try bookmarkStore.createBookmark(for: url)
            projectRootURL = url
            projectRootDisplayPath = url.path
            validationMessage = nil
            beginScan(at: url)
        } catch let error as LauncherError {
            validationMessage = error.message
        } catch {
            validationMessage = LauncherError.bookmarkCreationFailed.message
        }
    }

    func rescan() {
        do {
            let rootURL = try resolveCurrentRoot()
            beginScan(at: rootURL)
        } catch let error as LauncherError {
            validationMessage = error.message
        } catch {
            validationMessage = LauncherError.bookmarkResolutionFailed.message
        }
    }

    func chooseProjectManually() {
        let rootURL: URL
        do {
            rootURL = try resolveCurrentRoot()
        } catch let error as LauncherError {
            validationMessage = error.message
            return
        } catch {
            validationMessage = LauncherError.bookmarkResolutionFailed.message
            return
        }

        let panel = NSOpenPanel()
        panel.title = "选择 Xcode 工程"
        panel.message = "请选择当前项目目录中的 .xcworkspace 或 .xcodeproj"
        panel.prompt = "选择"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = rootURL
        panel.allowedContentTypes = ["xcworkspace", "xcodeproj"].compactMap {
            UTType(filenameExtension: $0)
        }

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        do {
            guard let kind = ProjectContainerKind(fileExtension: selectedURL.pathExtension) else {
                throw LauncherError.invalidProjectContainer
            }
            let relativePath = try ProjectPathValidator.relativePath(
                for: selectedURL,
                under: rootURL
            )
            _ = try ProjectPathValidator.containerURL(
                rootURL: rootURL,
                relativePath: relativePath,
                kind: kind
            )
            let candidate = ProjectContainer(relativePath: relativePath, kind: kind)
            if !candidates.contains(candidate) {
                candidates.append(candidate)
                sortCandidates()
            }
            selectedRelativePath = relativePath
            scanState = .results
            validationMessage = nil
            setDefaultNameIfNeeded(from: candidate)
        } catch let error as LauncherError {
            validationMessage = error.message
        } catch {
            validationMessage = LauncherError.invalidProjectContainer.message
        }
    }

    func makeTask() throws -> LaunchTask {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(trimmedName.count) else {
            throw LauncherError.invalidTaskName
        }
        guard note.count <= 500 else {
            throw LauncherError.noteTooLong
        }
        guard let bookmark = projectRootBookmark else {
            throw LauncherError.bookmarkResolutionFailed
        }
        let rootURL = try resolveCurrentRoot()
        let didStart = rootURL.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                rootURL.stopAccessingSecurityScopedResource()
            }
        }
        if let selectedContainer {
            _ = try ProjectPathValidator.containerURL(
                rootURL: rootURL,
                relativePath: selectedContainer.relativePath,
                kind: selectedContainer.kind
            )
        } else if scanState != .empty {
            throw LauncherError.invalidProjectContainer
        }

        let now = Date()
        return LaunchTask(
            id: existingTask?.id ?? UUID(),
            name: trimmedName,
            note: note,
            isFavorite: isFavorite,
            projectRootBookmark: bookmark,
            projectRootLastKnownPath: rootURL.path,
            container: selectedContainer,
            createdAt: existingTask?.createdAt ?? now,
            updatedAt: now,
            lastOpenedAt: existingTask?.lastOpenedAt
        )
    }

    func setValidationError(_ error: LauncherError) {
        validationMessage = error.message
    }

    private func beginScan(at rootURL: URL) {
        scanTask?.cancel()
        candidates = []
        selectedRelativePath = nil
        scanState = .scanning

        scanTask = Task { [weak self] in
            guard let self else { return }
            let didStart = rootURL.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    rootURL.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let results = try await projectDiscovery.discoverProjects(
                    under: rootURL,
                    maximumDepth: 2,
                    resultLimit: 100
                )
                guard !Task.isCancelled else { return }
                candidates = results
                if results.isEmpty {
                    scanState = .empty
                    validationMessage = nil
                    setDefaultNameIfNeeded(from: rootURL)
                } else {
                    scanState = .results
                    validationMessage = nil
                    if results.count == 1 {
                        selectedRelativePath = results[0].relativePath
                        setDefaultNameIfNeeded(from: results[0])
                    }
                }
            } catch is CancellationError {
                return
            } catch let error as LauncherError {
                scanState = .failed(error.message)
                validationMessage = error.message
            } catch {
                let message = LauncherError.noProjectFound.message
                scanState = .failed(message)
                validationMessage = message
            }
        }
    }

    private func resolveCurrentRoot() throws -> URL {
        if let projectRootURL {
            return projectRootURL
        }
        guard let projectRootBookmark else {
            throw LauncherError.bookmarkResolutionFailed
        }
        let resolved = try bookmarkStore.resolve(projectRootBookmark)
        projectRootURL = resolved.url
        projectRootDisplayPath = resolved.url.path
        return resolved.url
    }

    private func setDefaultNameIfNeeded(from container: ProjectContainer) {
        guard name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        name = URL(fileURLWithPath: container.displayName)
            .deletingPathExtension()
            .lastPathComponent
    }

    private func setDefaultNameIfNeeded(from directoryURL: URL) {
        guard name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        name = directoryURL.lastPathComponent
    }

    private func sortCandidates() {
        candidates.sort { lhs, rhs in
            if lhs.kind != rhs.kind {
                return lhs.kind == .workspace
            }
            if lhs.directoryDepth != rhs.directoryDepth {
                return lhs.directoryDepth < rhs.directoryDepth
            }
            return lhs.relativePath.localizedCaseInsensitiveCompare(rhs.relativePath) == .orderedAscending
        }
    }
}
