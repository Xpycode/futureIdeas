import Foundation
import XCTest
@testable import DepTimes

@MainActor
final class PinsStoreTests: XCTestCase {
    private let first = Station(id: "900170019", name: "Allee der Kosmonauten/Poelchaustr. (Berlin)")
    private let second = Station(id: "900171003", name: "S Springpfuhl (Berlin)")

    func testMissingDiffersFromSavedEmptyAcrossRelaunch() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        let store = JSONPinsStore(fileURL: url)
        let initial = try await store.load()
        XCTAssertEqual(initial, .missing)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        try await store.save([])
        let relaunched = JSONPinsStore(fileURL: url)
        let restored = try await relaunched.load()
        XCTAssertEqual(restored, .saved([]))
        let initialized = try await relaunched.loadOrSeed()
        XCTAssertEqual(initialized, [])
    }

    func testRoundTripReorderRenameAndRemoval() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("nested/pins.json")
        let store = JSONPinsStore(fileURL: url)
        try await store.save([first, second])
        let renamed = Station(id: first.id, name: "Updated name")
        try await store.save([second, renamed])
        let reordered = try await JSONPinsStore(fileURL: url).load()
        XCTAssertEqual(reordered, .saved([second, renamed]))
        try await store.save([renamed])
        let removed = try await JSONPinsStore(fileURL: url).load()
        XCTAssertEqual(removed, .saved([renamed]))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(root["version"] as? Int, 1)
    }

    func testBundledVerifiedSeedsInHandoffOrderPersistOfflineOnlyOnce() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        let store = JSONPinsStore(fileURL: url)
        // App-hosted test intentionally reads only immutable application resources.
        // All mutable storage is injected into a unique temporary directory.
        let seeds = try await store.loadOrSeed()
        XCTAssertEqual(seeds.map(\.id), ["900170019", "900171003", "900007103", "900007102"])
        XCTAssertEqual(seeds.map(\.name), [
            "Allee der Kosmonauten/Poelchaustr. (Berlin)", "S Springpfuhl (Berlin)",
            "U Voltastr. (Berlin)", "S+U Gesundbrunnen Bhf (Berlin)"
        ])
        let restored = try await JSONPinsStore(fileURL: url).load()
        XCTAssertEqual(restored, .saved(seeds))
        try await store.save([second])
        let subsequent = try await store.loadOrSeed()
        XCTAssertEqual(subsequent, [second])
    }

    func testCorruptDuplicateAndUnsupportedDocumentsArePreserved() async throws {
        let samples: [(String, StorageError)] = [
            ("broken json", .corrupt),
            ("{\"version\":1}", .corrupt),
            ("{\"version\":1,\"stations\":[{\"id\":\"a\",\"name\":\"A\"},{\"id\":\"a\",\"name\":\"Other\"}]}", .corrupt),
            ("{\"version\":1,\"stations\":[{\"id\":\"\",\"name\":\"A\"}]}", .corrupt),
            ("{\"version\":2,\"futureSchema\":true}", .unsupportedVersion(2))
        ]
        for (json, expected) in samples {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("pins.json")
            let original = Data(json.utf8)
            try original.write(to: url)
            let store = JSONPinsStore(fileURL: url)
            await assertFailure(expected) { _ = try await store.load() }
            await assertFailure(expected) { _ = try await store.loadOrSeed() }
            await assertFailure(expected) { try await store.save([]) }
            // A fresh store also protects disk contents if save precedes load.
            await assertFailure(expected) { try await JSONPinsStore(fileURL: url).save([self.first]) }
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }

    func testInvalidSavePreservesLastGoodDocument() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        let store = JSONPinsStore(fileURL: url)
        try await store.save([first])
        let original = try Data(contentsOf: url)
        for stations in [[first, first], [Station(id: "  ", name: "Empty ID")],
                         [Station(id: "new", name: "\n")]] {
            await assertFailure(.writeFailed) { try await store.save(stations) }
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }

    func testUnreadableFileIsNotMissingAndCannotBeOverwritten() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        try await JSONPinsStore(fileURL: url).save([first])
        let original = try Data(contentsOf: url)
        let access = PinsFileAccess(
            read: { _ in throw CocoaError(.fileReadNoPermission) },
            writeAtomically: PinsFileAccess.live.writeAtomically
        )
        let store = JSONPinsStore(fileURL: url, files: access)
        await assertFailure(.unreadable) { _ = try await store.load() }
        await assertFailure(.unreadable) { _ = try await store.loadOrSeed() }
        await assertFailure(.unreadable) { try await store.save([]) }
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testFailedAtomicWritePreservesPreviousPinsAndSurfacesFailure() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        try await JSONPinsStore(fileURL: url).save([first])
        let original = try Data(contentsOf: url)
        let store = JSONPinsStore(fileURL: url, files: failingWriteAccess())
        await assertFailure(.writeFailed) { try await store.save([self.second]) }
        XCTAssertEqual(try Data(contentsOf: url), original)
        let restored = try await store.load()
        XCTAssertEqual(restored, .saved([first]))
    }

    func testFirstRunWriteFailureDoesNotReportSeedSuccess() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        let store = JSONPinsStore(fileURL: url, files: failingWriteAccess())
        await assertFailure(.writeFailed) { _ = try await store.loadOrSeed() }
        let result = try await store.load()
        XCTAssertEqual(result, .missing)
    }

    func testRealDirectoryCreationFailureIsSurfaced() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let parentFile = directory.appendingPathComponent("not-a-directory")
        let original = Data("preserve parent".utf8)
        try original.write(to: parentFile)
        // The read seam isolates this case to the real atomic writer's mkdir failure.
        let access = PinsFileAccess(read: { _ in nil }, writeAtomically: PinsFileAccess.live.writeAtomically)
        let store = JSONPinsStore(fileURL: parentFile.appendingPathComponent("pins.json"), files: access)
        await assertFailure(.writeFailed) { try await store.save([self.first]) }
        XCTAssertEqual(try Data(contentsOf: parentFile), original)
    }

    func testExternalRecoveryAllowsRetryWithoutAutomaticReset() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("pins.json")
        try Data("bad".utf8).write(to: url)
        let store = JSONPinsStore(fileURL: url)
        await assertFailure(.corrupt) { _ = try await store.load() }
        let recovered = Data("{\"version\":1,\"stations\":[]}".utf8)
        try recovered.write(to: url, options: .atomic)
        let restored = try await store.loadOrSeed()
        XCTAssertEqual(restored, [])
        try await store.save([first])
        let saved = try await store.load()
        XCTAssertEqual(saved, .saved([first]))
    }

    func testRapidOrderedSavesPersistLatestSnapshot() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pins.json")
        let store = JSONPinsStore(fileURL: url)
        // Establish an explicit edit order, matching transactional UI callers.
        // Concurrent independent Tasks do not have a defined submission order.
        for index in 0..<100 {
            try await store.save([Station(id: "edit-\(index)", name: "Edit \(index)"), first])
        }
        let restored = try await JSONPinsStore(fileURL: url).load()
        XCTAssertEqual(restored, .saved([Station(id: "edit-99", name: "Edit 99"), first]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["pins.json"])
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PinsStoreTests-\(UUID().uuidString)")
    }

    private func failingWriteAccess() -> PinsFileAccess {
        PinsFileAccess(read: PinsFileAccess.live.read, writeAtomically: { _, _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
    }

    private func assertFailure(_ expected: StorageError,
                               file: StaticString = #filePath, line: UInt = #line,
                               operation: () async throws -> Void) async {
        do {
            try await operation()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? StorageError, expected, file: file, line: line)
        }
    }
}
