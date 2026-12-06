import CryptoKit
import Foundation

/// Disposable cache only. All file operations are synchronous within this actor;
/// load samples the clock before reading so a suspended clock cannot resurrect an eviction.
actor JSONBoardCache: BoardCache {
    private struct Document: Codable {
        let version: Int
        let snapshot: BoardSnapshot
    }

    private let directory: URL
    private let clock: any AppClock
    private let write: @Sendable (Data, URL) throws -> Void
    private let lifetime: TimeInterval = 24 * 60 * 60
    private var mutation: UInt64 = 0

    init(directory: URL = URL.cachesDirectory.appendingPathComponent("DepTimes/Boards", isDirectory: true),
         clock: any AppClock,
         write: @escaping @Sendable (Data, URL) throws -> Void = {
             try $0.write(to: $1, options: .atomic)
         }) {
        self.directory = directory
        self.clock = clock
        self.write = write
    }

    func load(stationID: String, mode: BoardMode) async throws -> BoardSnapshot? {
        var now: Date
        while true {
            let observedMutation = mutation
            now = await clock.now()
            try Task.checkCancellation()
            // A save during clock suspension may be newer than the sampled time.
            // Retry before reading; otherwise a valid new snapshot looks future-dated.
            if observedMutation == mutation { break }
        }
        let url = fileURL(stationID: stationID, mode: mode)
        guard let snapshot = try read(url) else { return nil }
        let age = now.timeIntervalSince(snapshot.fetchedAt)
        guard snapshot.station.id == stationID, snapshot.mode == mode,
              age.isFinite, age >= 0, age <= lifetime else {
            try remove(url)
            return nil
        }
        return snapshot
    }

    func save(_ snapshot: BoardSnapshot) async throws {
        try Task.checkCancellation()
        let url = fileURL(stationID: snapshot.station.id, mode: snapshot.mode)
        // A late response must never displace a more recent successful snapshot.
        if let saved = try read(url) {
            if saved.station.id != snapshot.station.id || saved.mode != snapshot.mode {
                try remove(url)
            } else if saved.fetchedAt > snapshot.fetchedAt { return }
        }
        do {
            let data = try JSONEncoder().encode(Document(version: 1, snapshot: snapshot))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try write(data, url)
            mutation &+= 1
        } catch {
            throw StorageError.writeFailed
        }
    }

    func evict(stationID: String) async throws {
        try Task.checkCancellation()
        for mode in BoardMode.allCases {
            try remove(fileURL(stationID: stationID, mode: mode))
        }
    }

    func evict(exceptStationIDs stationIDs: Set<String>) async throws {
        try Task.checkCancellation()
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: directory,
                                                               includingPropertiesForKeys: nil)
        } catch where Self.isMissing(error) {
            return
        } catch {
            throw StorageError.evictionFailed
        }
        for url in files where url.pathExtension == "json" {
            guard let snapshot = try read(url) else { continue }
            if !stationIDs.contains(snapshot.station.id)
                || fileURL(stationID: snapshot.station.id, mode: snapshot.mode).lastPathComponent
                    != url.lastPathComponent {
                try remove(url)
            }
        }
    }

    private func fileURL(stationID: String, mode: BoardMode) -> URL {
        // Fixed-length filenames also support nonnumeric/long IDs without path traversal.
        let digest = SHA256.hash(data: Data(stationID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest)-\(mode.rawValue).json")
    }

    private func read(_ url: URL) throws -> BoardSnapshot? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch where Self.isMissing(error) {
            return nil
        } catch {
            throw StorageError.unreadable
        }
        guard let document = try? JSONDecoder().decode(Document.self, from: data),
              document.version == 1 else {
            try remove(url)
            return nil
        }
        return document.snapshot
    }

    private func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
            mutation &+= 1
        } catch where Self.isMissing(error) {
            return
        } catch {
            throw StorageError.evictionFailed
        }
    }

    private static func isMissing(_ error: any Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError
            || error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError
    }
}
