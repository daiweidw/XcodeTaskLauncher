import AppKit
import Foundation
import OSLog

@MainActor
final class NSWorkspaceXcodeLocator: XcodeLocating {
    private static let xcodeBundleIdentifier = "com.apple.dt.Xcode"

    private let workspace: NSWorkspace
    private let fileManager: FileManager

    init(workspace: NSWorkspace = .shared, fileManager: FileManager = .default) {
        self.workspace = workspace
        self.fileManager = fileManager
    }

    func resolveSelectedXcode(bookmark: Data?) throws -> XcodeApplication? {
        guard let bookmark else { return nil }
        let resolved = try SecurityScopedBookmarkStore().resolve(bookmark)
        let didStart = resolved.url.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                resolved.url.stopAccessingSecurityScopedResource()
            }
        }
        return try validateApplication(at: resolved.url)
    }

    func discoverDefaultXcode() -> XcodeApplication? {
        if let registeredURL = workspace.urlForApplication(withBundleIdentifier: Self.xcodeBundleIdentifier),
           let application = try? validateApplication(at: registeredURL) {
            return application
        }

        let standardURL = URL(fileURLWithPath: "/Applications/Xcode.app", isDirectory: true)
        return try? validateApplication(at: standardURL)
    }

    func validateApplication(at url: URL) throws -> XcodeApplication {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              bundle.bundleIdentifier == Self.xcodeBundleIdentifier
        else {
            throw LauncherError.invalidXcodeApplication
        }

        let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        return XcodeApplication(
            url: url,
            displayName: displayName,
            bundleIdentifier: Self.xcodeBundleIdentifier,
            version: version,
            buildVersion: build
        )
    }
}

@MainActor
final class NSWorkspaceProjectOpener: ProjectOpening {
    private let workspace: NSWorkspace
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.local.XcodeTaskLauncher",
        category: "workspace"
    )

    init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
    }

    func openProject(at projectURL: URL, using xcodeURL: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true

        logger.info("Submitting Xcode open request for project type: \(projectURL.pathExtension, privacy: .public)")

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            workspace.open(
                [projectURL],
                withApplicationAt: xcodeURL,
                configuration: configuration
            ) { _, error in
                if let error {
                    continuation.resume(
                        throwing: LauncherError.workspaceOpenFailed(
                            description: (error as NSError).localizedDescription
                        )
                    )
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

@MainActor
final class NSWorkspaceFinderRevealer: FinderRevealing {
    private let workspace: NSWorkspace

    init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
    }

    func reveal(_ url: URL) {
        workspace.activateFileViewerSelecting([url])
    }

    func openDirectory(_ url: URL) {
        workspace.open(url)
    }
}
