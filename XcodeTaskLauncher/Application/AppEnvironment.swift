import Foundation

@MainActor
struct AppEnvironment {
    let taskRepository: any TaskRepository
    let bookmarkStore: any BookmarkStoring
    let projectDiscovery: any ProjectDiscovering
    let xcodeLocator: any XcodeLocating
    let projectOpener: any ProjectOpening
    let finderRevealer: any FinderRevealing

    static func live() -> AppEnvironment {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.local.XcodeTaskLauncher"
        let dataDirectory = applicationSupport.appendingPathComponent(
            bundleIdentifier,
            isDirectory: true
        )

        return AppEnvironment(
            taskRepository: JSONTaskRepository(directoryURL: dataDirectory),
            bookmarkStore: SecurityScopedBookmarkStore(),
            projectDiscovery: FileSystemProjectDiscovery(),
            xcodeLocator: NSWorkspaceXcodeLocator(),
            projectOpener: NSWorkspaceProjectOpener(),
            finderRevealer: NSWorkspaceFinderRevealer()
        )
    }
}
