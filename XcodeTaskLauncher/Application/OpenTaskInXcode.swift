import Foundation

struct OpenTaskResult: Sendable {
    let task: LaunchTask
    let refreshedXcodeBookmark: Data?
}

@MainActor
struct OpenTaskInXcode {
    let bookmarkStore: any BookmarkStoring
    let xcodeLocator: any XcodeLocating
    let projectOpener: any ProjectOpening

    func execute(
        task: LaunchTask,
        selectedXcodeBookmark: Data?,
        fallbackXcode: XcodeApplication?
    ) async throws -> OpenTaskResult {
        let resolvedRoot: ResolvedBookmark
        do {
            resolvedRoot = try bookmarkStore.resolve(task.projectRootBookmark)
        } catch {
            throw LauncherError.bookmarkResolutionFailed
        }

        let didStartRootAccess = resolvedRoot.url.startAccessingSecurityScopedResource()
        defer {
            if didStartRootAccess {
                resolvedRoot.url.stopAccessingSecurityScopedResource()
            }
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: resolvedRoot.url.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw LauncherError.projectRootUnavailable(
                lastKnownPath: task.projectRootLastKnownPath
            )
        }

        guard let container = task.container else {
            throw LauncherError.taskHasNoXcodeProject
        }
        let projectURL = try ProjectPathValidator.containerURL(
            rootURL: resolvedRoot.url,
            relativePath: container.relativePath,
            kind: container.kind
        )

        let resolvedXcode = try resolveXcodeResource(
            bookmark: selectedXcodeBookmark,
            fallback: fallbackXcode
        )
        let didStartXcodeAccess = resolvedXcode.resolvedURL?.startAccessingSecurityScopedResource() ?? false
        defer {
            if didStartXcodeAccess {
                resolvedXcode.resolvedURL?.stopAccessingSecurityScopedResource()
            }
        }

        let xcodeApplication = try xcodeLocator.validateApplication(at: resolvedXcode.url)

        try await projectOpener.openProject(at: projectURL, using: xcodeApplication.url)

        var updatedTask = task
        updatedTask.lastOpenedAt = Date()
        updatedTask.updatedAt = task.updatedAt
        if resolvedRoot.isStale {
            updatedTask.projectRootBookmark = try bookmarkStore.createBookmark(for: resolvedRoot.url)
            updatedTask.projectRootLastKnownPath = resolvedRoot.url.path
        }

        let refreshedXcodeBookmark: Data?
        if resolvedXcode.isStale, let resolvedURL = resolvedXcode.resolvedURL {
            refreshedXcodeBookmark = try bookmarkStore.createBookmark(for: resolvedURL)
        } else {
            refreshedXcodeBookmark = selectedXcodeBookmark
        }

        return OpenTaskResult(task: updatedTask, refreshedXcodeBookmark: refreshedXcodeBookmark)
    }

    private func resolveXcodeResource(
        bookmark: Data?,
        fallback: XcodeApplication?
    ) throws -> (url: URL, resolvedURL: URL?, isStale: Bool) {
        if let bookmark {
            let resolved: ResolvedBookmark
            do {
                resolved = try bookmarkStore.resolve(bookmark)
            } catch {
                throw LauncherError.xcodeApplicationMissing(lastKnownPath: fallback?.url.path)
            }
            return (resolved.url, resolved.url, resolved.isStale)
        }

        if let fallback {
            return (fallback.url, nil, false)
        }

        if let discovered = xcodeLocator.discoverDefaultXcode() {
            return (discovered.url, nil, false)
        }

        throw LauncherError.xcodeNotConfigured
    }
}
