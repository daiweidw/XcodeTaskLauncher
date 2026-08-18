import Foundation

actor JSONTaskRepository: TaskRepository {
    private let directoryURL: URL
    private let storeURL: URL
    private let backupURL: URL
    private let recoveryDirectoryURL: URL
    private let fileManager: FileManager

    init(directoryURL: URL, fileManager: FileManager = .default) {
        self.directoryURL = directoryURL
        self.storeURL = directoryURL.appendingPathComponent("store-v1.json")
        self.backupURL = directoryURL
            .appendingPathComponent("Backups", isDirectory: true)
            .appendingPathComponent("store-v1.previous.json")
        self.recoveryDirectoryURL = directoryURL.appendingPathComponent("Recovery", isDirectory: true)
        self.fileManager = fileManager
    }

    func load() async throws -> PersistedStore {
        guard fileManager.fileExists(atPath: storeURL.path) else {
            return .empty
        }

        do {
            var store = try decodeStore(at: storeURL)
            if case let .skippedInvalidTasks(count, _) = store.recoveryNotice {
                let recoveryFile = preserveRecoveryCopy()
                store.recoveryNotice = .skippedInvalidTasks(
                    count: count,
                    recoveryFile: recoveryFile?.lastPathComponent
                )
            }
            return store
        } catch let error as LauncherError {
            if case .unsupportedSchemaVersion = error {
                throw error
            }
            return try loadBackupOrThrow()
        } catch {
            return try loadBackupOrThrow()
        }
    }

    func save(_ store: PersistedStore) async throws {
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(
                at: backupURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let encoder = makeEncoder()
            var cleanStore = store
            cleanStore.recoveryNotice = nil
            let data = try encoder.encode(cleanStore)

            if fileManager.fileExists(atPath: storeURL.path) {
                if store.recoveryNotice != nil {
                    _ = preserveRecoveryCopy()
                } else {
                    let currentData = try Data(contentsOf: storeURL)
                    try currentData.write(to: backupURL, options: .atomic)
                }
            }
            try data.write(to: storeURL, options: .atomic)
        } catch {
            throw LauncherError.persistenceWriteFailed
        }
    }

    private func loadBackupOrThrow() throws -> PersistedStore {
        guard fileManager.fileExists(atPath: backupURL.path) else {
            throw LauncherError.corruptedStore(backupAvailable: false)
        }

        do {
            var store = try decodeStore(at: backupURL)
            store.recoveryNotice = .restoredFromBackup
            return store
        } catch let error as LauncherError {
            if case .unsupportedSchemaVersion = error {
                throw error
            }
            throw LauncherError.corruptedStore(backupAvailable: true)
        } catch {
            throw LauncherError.corruptedStore(backupAvailable: true)
        }
    }

    private func decodeStore(at url: URL) throws -> PersistedStore {
        let data = try Data(contentsOf: url)
        var store = try makeDecoder().decode(PersistedStore.self, from: data)
        guard (1...PersistedStore.currentSchemaVersion).contains(store.schemaVersion) else {
            throw LauncherError.unsupportedSchemaVersion(store.schemaVersion)
        }
        store.schemaVersion = PersistedStore.currentSchemaVersion
        return store
    }

    private func preserveRecoveryCopy() -> URL? {
        do {
            try fileManager.createDirectory(at: recoveryDirectoryURL, withIntermediateDirectories: true)
            let destination = recoveryDirectoryURL.appendingPathComponent(
                "store-v1-invalid-\(Int(Date().timeIntervalSince1970)).json"
            )
            try fileManager.copyItem(at: storeURL, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
