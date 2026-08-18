import Foundation

protocol TaskRepository: Sendable {
    func load() async throws -> PersistedStore
    func save(_ store: PersistedStore) async throws
}

struct ResolvedBookmark: Sendable {
    let url: URL
    let isStale: Bool
}

protocol BookmarkStoring: Sendable {
    func createBookmark(for url: URL) throws -> Data
    func resolve(_ data: Data) throws -> ResolvedBookmark
}

protocol ProjectDiscovering: Sendable {
    func discoverProjects(
        under rootURL: URL,
        maximumDepth: Int,
        resultLimit: Int
    ) async throws -> [ProjectContainer]
}

@MainActor
protocol XcodeLocating: Sendable {
    func resolveSelectedXcode(bookmark: Data?) throws -> XcodeApplication?
    func discoverDefaultXcode() -> XcodeApplication?
    func validateApplication(at url: URL) throws -> XcodeApplication
}

@MainActor
protocol ProjectOpening: Sendable {
    func openProject(at projectURL: URL, using xcodeURL: URL) async throws
}

@MainActor
protocol FinderRevealing: Sendable {
    func reveal(_ url: URL)
    func openDirectory(_ url: URL)
}
