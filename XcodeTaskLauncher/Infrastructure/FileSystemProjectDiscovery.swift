import Foundation

struct FileSystemProjectDiscovery: ProjectDiscovering {
    private static let ignoredDirectoryNames: Set<String> = [
        ".git",
        "DerivedData",
        "Pods",
        ".build",
        ".swiftpm",
        "Carthage",
        "build"
    ]

    func discoverProjects(
        under rootURL: URL,
        maximumDepth: Int = 2,
        resultLimit: Int = 100
    ) async throws -> [ProjectContainer] {
        try await Task.detached(priority: .userInitiated) {
            try Self.scan(
                rootURL: rootURL,
                maximumDepth: maximumDepth,
                resultLimit: resultLimit
            )
        }.value
    }

    private static func scan(
        rootURL: URL,
        maximumDepth: Int,
        resultLimit: Int
    ) throws -> [ProjectContainer] {
        let fileManager = FileManager.default
        let root = rootURL.resolvingSymlinksInPath().standardizedFileURL

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw LauncherError.projectRootUnavailable(lastKnownPath: root.path)
        }

        let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey, .nameKey]
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw LauncherError.projectRootUnavailable(lastKnownPath: root.path)
        }

        var projects: [ProjectContainer] = []
        var seenPaths: Set<String> = []

        for case let url as URL in enumerator {
            try Task.checkCancellation()

            let values = try? url.resourceValues(forKeys: Set(resourceKeys))
            let name = values?.name ?? url.lastPathComponent
            let relativePath: String
            do {
                relativePath = try ProjectPathValidator.relativePath(for: url, under: root)
            } catch {
                if values?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            let components = relativePath.split(separator: "/")
            let directoryDepth = max(components.count - 1, 0)

            if values?.isDirectory == true,
               (ignoredDirectoryNames.contains(name) || values?.isHidden == true) {
                enumerator.skipDescendants()
                continue
            }

            if let kind = ProjectContainerKind(fileExtension: url.pathExtension),
               directoryDepth <= maximumDepth {
                let normalizedPath = url.standardizedFileURL.path
                if seenPaths.insert(normalizedPath).inserted {
                    projects.append(ProjectContainer(relativePath: relativePath, kind: kind))
                }
                enumerator.skipDescendants()

                if projects.count > resultLimit {
                    throw LauncherError.tooManyDiscoveryResults(limit: resultLimit)
                }
                continue
            }

            if values?.isDirectory == true, components.count > maximumDepth {
                enumerator.skipDescendants()
            }
        }

        return projects.sorted { lhs, rhs in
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
