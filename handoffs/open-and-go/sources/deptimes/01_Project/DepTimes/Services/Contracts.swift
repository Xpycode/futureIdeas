import Foundation

/// Implementations normalize task/URLSession cancellation to CancellationError,
/// never TransitError. A failed fetch must not produce an empty success snapshot.
protocol TransitClient: Sendable {
    func searchStations(query: String) async throws -> [Station]
    /// Requests the next 30 minutes, at most 40 entries. fetchedAt is successful receipt time.
    func board(for station: Station, mode: BoardMode) async throws -> BoardSnapshot
}

enum TransitError: Error, Equatable, Sendable {
    case transport(code: Int)
    case invalidResponse
    case httpStatus(Int)
    case invalidPayload
    /// Applies service-wide to manual and automatic requests.
    case rateLimited(until: Date)
}

enum PinsLoadResult: Equatable, Sendable {
    case missing
    case saved([Station])
}

/// Missing storage permits first-run seeds; saved([]) does not. Corrupt/unreadable
/// files throw StorageError and must be preserved. Saves are atomic and serialized.
protocol PinsStore: Sendable {
    func load() async throws -> PinsLoadResult
    func save(_ stations: [Station]) async throws
}

enum StorageError: Error, Equatable, Sendable {
    case unreadable
    case corrupt
    case unsupportedVersion(Int)
    case writeFailed
    case evictionFailed
}

/// One latest snapshot per station/mode. Missing, expired (>24 h) or corrupt
/// cache returns nil; cache corruption must never affect pins. I/O failures throw.
protocol BoardCache: Sendable {
    func load(stationID: String, mode: BoardMode) async throws -> BoardSnapshot?
    func save(_ snapshot: BoardSnapshot) async throws
    /// Removes both modes for an unpinned station.
    func evict(stationID: String) async throws
    /// Startup reconciliation removes orphaned entries left by interrupted eviction.
    func evict(exceptStationIDs stationIDs: Set<String>) async throws
}

/// Implementations provide cancellation-aware sleep (throwing CancellationError).
/// Async now permits actor-backed test clocks without main-actor coupling.
protocol AppClock: Sendable {
    func now() async -> Date
    func sleep(for duration: Duration) async throws
}
