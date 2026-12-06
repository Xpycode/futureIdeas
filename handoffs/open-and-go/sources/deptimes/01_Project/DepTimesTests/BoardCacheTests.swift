import Foundation
import XCTest
@testable import DepTimes

final class BoardCacheTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_948_203)

    func testRoundTripKeepsReceiptAndProviderTimesAndSeparatesModes() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
        let departure = snapshot()
        let arrival = snapshot(mode: .arrivals)
        try await cache.save(departure)
        try await cache.save(arrival)
        let restored = try await cache.load(stationID: departure.station.id, mode: .departures)
        let other = try await cache.load(stationID: departure.station.id, mode: .arrivals)
        XCTAssertEqual(restored, departure)
        XCTAssertEqual(other, arrival)
        XCTAssertNotEqual(restored?.fetchedAt, restored?.providerUpdatedAt)
    }

    func testExpiryBoundaryAndFutureSnapshotsAreDiscarded() async throws {
        for age in [86_399.0, 86_400, 86_400.001, -1] {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
            try await cache.save(snapshot(fetchedAt: now.addingTimeInterval(-age)))
            let result = try await cache.load(stationID: "900007103", mode: .departures)
            XCTAssertEqual(result != nil, age >= 0 && age <= 86_400, "age \(age)")
            XCTAssertEqual(try files(directory).count, result == nil ? 0 : 1)
        }
    }

    func testMissingCorruptUnsupportedAndWrongKeyCacheAreDisposable() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
        let missing = try await cache.load(stationID: "900007103", mode: .departures)
        XCTAssertNil(missing)
        for mutation in ["corrupt", "version", "station", "mode"] {
            try await cache.save(snapshot())
            let url = try XCTUnwrap(files(directory).first)
            if mutation == "corrupt" {
                try Data("broken".utf8).write(to: url)
            } else {
                var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
                if mutation == "version" { json["version"] = 999 }
                else {
                    var board = try XCTUnwrap(json["snapshot"] as? [String: Any])
                    if mutation == "station" { board["station"] = ["id": "other", "name": "Other"] }
                    else { board["mode"] = "arrivals" }
                    json["snapshot"] = board
                }
                try JSONSerialization.data(withJSONObject: json).write(to: url)
            }
            let result = try await cache.load(stationID: "900007103", mode: .departures)
            XCTAssertNil(result, mutation)
            XCTAssertTrue(try files(directory).isEmpty)
        }
    }

    func testOnlyLatestSnapshotIsStoredAndEmptySuccessReplacesOldBoard() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
        let older = try capturedSnapshot(fetchedAt: now.addingTimeInterval(-30))
        try await cache.save(older)
        try await cache.save(snapshot())
        try await cache.save(older)
        let result = try await cache.load(stationID: "900007103", mode: .departures)
        XCTAssertEqual(result, snapshot())
        XCTAssertTrue(result?.entries.isEmpty == true)
        XCTAssertEqual(try files(directory).count, 1)
    }

    func testFailedAtomicWritePreservesLastGoodBytes() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = CacheFixedClock(value: now)
        let cache = JSONBoardCache(directory: directory, clock: clock)
        let original = snapshot(fetchedAt: now.addingTimeInterval(-30))
        try await cache.save(original)
        let url = try XCTUnwrap(files(directory).first)
        let bytes = try Data(contentsOf: url)
        let failing = JSONBoardCache(directory: directory, clock: clock, write: { _, _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
        do {
            try await failing.save(snapshot())
            XCTFail("Expected write failure")
        } catch { XCTAssertEqual(error as? StorageError, .writeFailed) }
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        let restored = try await cache.load(stationID: original.station.id, mode: .departures)
        XCTAssertEqual(restored, original)
    }

    func testEvictionPrunesBothModesAndOrphansButKeepsPinnedStations() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
        for id in ["keep", "unpin", "orphan"] {
            for mode in BoardMode.allCases { try await cache.save(snapshot(id: id, mode: mode)) }
        }
        try await cache.evict(stationID: "unpin")
        XCTAssertEqual(try files(directory).count, 4)
        try await cache.evict(exceptStationIDs: ["keep"])
        XCTAssertEqual(try files(directory).count, 2)
        let kept = try await cache.load(stationID: "keep", mode: .arrivals)
        let gone = try await cache.load(stationID: "orphan", mode: .departures)
        XCTAssertNotNil(kept)
        XCTAssertNil(gone)
        try await cache.evict(exceptStationIDs: [])
        XCTAssertTrue(try files(directory).isEmpty)
        try await cache.evict(stationID: "absent")
    }

    func testArbitraryStationIDsStayInsideCacheDirectory() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
        for id in ["../../pins", "a/b", "a_b", String(repeating: "🚆", count: 500)] {
            let board = snapshot(id: id)
            try await cache.save(board)
            let restored = try await cache.load(stationID: id, mode: .departures)
            XCTAssertEqual(restored, board)
        }
        XCTAssertEqual(try files(directory).count, 4)
    }

    func testLoadResamplesAfterSaveDuringSuspendedClock() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = CacheSuspendingClock(value: now)
        let cache = JSONBoardCache(directory: directory, clock: clock)
        try await cache.save(snapshot())
        let load = Task { try await cache.load(stationID: "900007103", mode: .departures) }
        await clock.waitForRequest()
        let newer = snapshot(fetchedAt: now.addingTimeInterval(1))
        try await cache.save(newer)
        await clock.resume(sample: now, current: now.addingTimeInterval(1))
        let result = try await load.value
        XCTAssertEqual(result, newer)
        XCTAssertEqual(try files(directory).count, 1)
    }

    func testEvictionDuringSuspendedLoadCannotResurrectSnapshot() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = CacheSuspendingClock(value: now)
        let cache = JSONBoardCache(directory: directory, clock: clock)
        try await cache.save(snapshot())
        let load = Task { try await cache.load(stationID: "900007103", mode: .departures) }
        await clock.waitForRequest()
        try await cache.evict(stationID: "900007103")
        await clock.resume(sample: now, current: now)
        let result = try await load.value
        XCTAssertNil(result)
        XCTAssertTrue(try files(directory).isEmpty)
    }

    func testMisplacedNewerDocumentCannotSuppressValidSave() async throws {
        for field in ["station", "mode"] {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let cache = JSONBoardCache(directory: directory, clock: CacheFixedClock(value: now))
            try await cache.save(snapshot(fetchedAt: now.addingTimeInterval(100)))
            let url = try XCTUnwrap(files(directory).first)
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            var board = try XCTUnwrap(json["snapshot"] as? [String: Any])
            if field == "station" { board["station"] = ["id": "other", "name": "Other"] }
            else { board["mode"] = "arrivals" }
            json["snapshot"] = board
            try JSONSerialization.data(withJSONObject: json).write(to: url)
            try await cache.save(snapshot())
            let result = try await cache.load(stationID: "900007103", mode: .departures)
            XCTAssertEqual(result, snapshot())
        }
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func files(_ directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    private func snapshot(id: String = "900007103", mode: BoardMode = .departures,
                          fetchedAt: Date? = nil) -> BoardSnapshot {
        BoardSnapshot(station: Station(id: id, name: "Test station"), mode: mode, entries: [],
                      fetchedAt: fetchedAt ?? now, providerUpdatedAt: now.addingTimeInterval(-60))
    }

    private func capturedSnapshot(fetchedAt: Date) throws -> BoardSnapshot {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "departures-volta",
                                                         withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(APIDeparturesResponse.self, from: Data(contentsOf: url))
            .snapshot(for: snapshot().station, fetchedAt: fetchedAt)
    }
}

private struct CacheFixedClock: AppClock {
    let value: Date
    func now() async -> Date { value }
    func sleep(for duration: Duration) async throws { try Task.checkCancellation() }
}

private actor CacheSuspendingClock: AppClock {
    private var value: Date
    private var first = true
    private var pending: CheckedContinuation<Date, Never>?
    private var observers: [CheckedContinuation<Void, Never>] = []
    init(value: Date) { self.value = value }
    func now() async -> Date {
        guard first else { return value }
        first = false
        return await withCheckedContinuation { continuation in
            pending = continuation
            observers.forEach { $0.resume() }
            observers.removeAll()
        }
    }
    func waitForRequest() async {
        if pending != nil { return }
        await withCheckedContinuation { observers.append($0) }
    }
    func resume(sample: Date, current: Date) {
        value = current
        pending?.resume(returning: sample)
        pending = nil
    }
    func sleep(for duration: Duration) async throws { try Task.checkCancellation() }
}
