import Foundation

public struct ControlStateStore {
    public let fileURL: URL

    public init(fileURL: URL = ControlStateStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CambridgeVPNAuto", isDirectory: true)
            .appendingPathComponent("control-state.json", isDirectory: false)
    }

    // A separate preference lets an in-flight VPN observation finish writing
    // its own state without undoing a manager stop from another process.
    private var managerStopURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("manager-stopped")
    }

    public var managerIsStopped: Bool {
        FileManager.default.fileExists(atPath: managerStopURL.path)
    }

    public func stopManager() throws {
        try FileManager.default.createDirectory(at: managerStopURL.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
        try Data().write(to: managerStopURL, options: .atomic)
    }

    public func resumeManager() throws {
        guard managerIsStopped else { return }
        var state = try load()
        if state.manualStopPending {
            state.manualStopPending = false
            state.updatedAt = Date()
            try save(state)
        }
        try FileManager.default.removeItem(at: managerStopURL)
    }

    public func load() throws -> PersistentControlState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .armed()
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PersistentControlState.self, from: data)
    }

    public func save(_ state: PersistentControlState) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: nil
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }
}
