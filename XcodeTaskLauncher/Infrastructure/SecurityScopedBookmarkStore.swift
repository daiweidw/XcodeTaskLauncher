import Foundation

struct SecurityScopedBookmarkStore: BookmarkStoring {
    func createBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            throw LauncherError.bookmarkCreationFailed
        }
    }

    func resolve(_ data: Data) throws -> ResolvedBookmark {
        do {
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return ResolvedBookmark(url: url, isStale: isStale)
        } catch {
            throw LauncherError.bookmarkResolutionFailed
        }
    }
}
