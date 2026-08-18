import Foundation
import Testing
@testable import XcodeTaskLauncher

struct ProjectDiscoveryTests {
    @Test
    func discoverySortsWorkspaceFirstAndIgnoresGeneratedDirectories() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        try createPackage(named: "Main.xcodeproj", under: root)
        try createPackage(named: "Main.xcworkspace", under: root)

        let nested = root.appendingPathComponent("Clients/Example", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try createPackage(named: "Nested.xcodeproj", under: nested)

        let pods = root.appendingPathComponent("Pods", isDirectory: true)
        try FileManager.default.createDirectory(at: pods, withIntermediateDirectories: true)
        try createPackage(named: "Ignored.xcodeproj", under: pods)

        let projects = try await FileSystemProjectDiscovery().discoverProjects(
            under: root,
            maximumDepth: 2,
            resultLimit: 100
        )

        #expect(projects.map(\.relativePath) == [
            "Main.xcworkspace",
            "Main.xcodeproj",
            "Clients/Example/Nested.xcodeproj"
        ])
    }

    @Test
    func discoveryDoesNotEnterBeyondMaximumDepth() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let tooDeep = root.appendingPathComponent("One/Two/Three", isDirectory: true)
        try FileManager.default.createDirectory(at: tooDeep, withIntermediateDirectories: true)
        try createPackage(named: "TooDeep.xcodeproj", under: tooDeep)

        let projects = try await FileSystemProjectDiscovery().discoverProjects(
            under: root,
            maximumDepth: 2,
            resultLimit: 100
        )

        #expect(projects.isEmpty)
    }

    @Test
    func discoveryEnforcesResultLimit() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try createPackage(named: "One.xcodeproj", under: root)
        try createPackage(named: "Two.xcodeproj", under: root)

        await #expect(throws: LauncherError.tooManyDiscoveryResults(limit: 1)) {
            try await FileSystemProjectDiscovery().discoverProjects(
                under: root,
                maximumDepth: 2,
                resultLimit: 1
            )
        }
    }

    private func createPackage(named name: String, under directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent(name, isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProjectDiscoveryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
