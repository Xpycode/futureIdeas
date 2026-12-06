import Foundation

/// Synchronous operations keep each actor transaction free of suspension points.
/// `read` returns nil only for a missing file; every other read failure must throw.
struct PinsFileAccess: Sendable {
    var read: @Sendable (URL) throws -> Data?
    var writeAtomically: @Sendable (Data, URL) throws -> Void

    static let live = PinsFileAccess(
        read: { url in
            do {
                return try Data(contentsOf: url)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return nil
            }
        },
        writeAtomically: { data, url in
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        }
    )
}

/// Use one shared instance. Transactions serialize in actor admission order; callers
/// should await each user edit's save before submitting the next edit.
actor JSONPinsStore: PinsStore {
    private struct Document: Codable {
        let version: Int
        let stations: [Station]
    }

    private struct Header: Decodable {
        let version: Int
    }

    private let fileURL: URL
    private let files: PinsFileAccess

    init(fileURL: URL = URL.applicationSupportDirectory
        .appendingPathComponent("DepTimes", isDirectory: true)
        .appendingPathComponent("pins.json"), files: PinsFileAccess = .live) {
        self.fileURL = fileURL
        self.files = files
    }

    func load() throws -> PinsLoadResult {
        let data: Data?
        do {
            data = try files.read(fileURL)
        } catch {
            throw StorageError.unreadable
        }
        guard let data else { return .missing }
        return .saved(try Self.decode(data))
    }

    func save(_ stations: [Station]) throws {
        // Even saving before load must never overwrite an unreadable, corrupt or
        // newer-version document. Retry becomes possible after external recovery.
        _ = try load()
        guard Self.isValid(stations) else { throw StorageError.writeFailed }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(Document(version: 1, stations: stations))
            try files.writeAtomically(data, fileURL)
        } catch {
            throw StorageError.writeFailed
        }
    }

    /// Startup convenience: seeds are committed only for missing storage, never
    /// after a load error or for saved([]). A failed initial save is surfaced.
    /// Consumers using the protocol can instead switch on load(), then load the
    /// bundled seeds and await save() before publishing successful initialization.
    func loadOrSeed(bundle: Bundle = .main) throws -> [Station] {
        switch try load() {
        case .saved(let stations):
            return stations
        case .missing:
            let stations = try Self.bundledSeedStations(bundle: bundle)
            try save(stations)
            return stations
        }
    }

    nonisolated static func bundledSeedStations(bundle: Bundle = .main) throws -> [Station] {
        guard let url = bundle.url(forResource: "SeedStations", withExtension: "json") else {
            throw StorageError.unreadable
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw StorageError.unreadable
        }
        return try decode(data)
    }

    private nonisolated static func decode(_ data: Data) throws -> [Station] {
        do {
            let decoder = JSONDecoder()
            // Check version before decoding a potentially different future schema.
            let header = try decoder.decode(Header.self, from: data)
            guard header.version == 1 else { throw StorageError.unsupportedVersion(header.version) }
            let document = try decoder.decode(Document.self, from: data)
            guard isValid(document.stations) else { throw StorageError.corrupt }
            return document.stations
        } catch let error as StorageError {
            throw error
        } catch {
            throw StorageError.corrupt
        }
    }

    private nonisolated static func isValid(_ stations: [Station]) -> Bool {
        Set(stations.map(\.id)).count == stations.count && stations.allSatisfy {
            !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}
