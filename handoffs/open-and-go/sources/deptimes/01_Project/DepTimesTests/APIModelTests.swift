import Foundation
import XCTest
@testable import DepTimes

final class APIModelTests: XCTestCase {
    private let station = Station(id: "900007103", name: "U Voltastr. (Berlin)")
    private let fetchedAt = Date(timeIntervalSince1970: 1_790_948_203)

    func testCapturedSearchStops() throws {
        let stops = try JSONDecoder().decode([APIStop].self, from: fixture("locations-volta"))
        XCTAssertEqual(stops.count, 3)
        XCTAssertEqual(stops[0].type, "stop")
        XCTAssertEqual(stops[0].station, station)
        XCTAssertEqual(stops[1].station.id, "900203873")
    }

    func testCapturedDeparturesPreserveTimesAndOptionalData() throws {
        let response = try JSONDecoder().decode(APIDeparturesResponse.self,
                                               from: fixture("departures-volta"))
        let snapshot = response.snapshot(for: station, fetchedAt: fetchedAt)
        let first = try XCTUnwrap(snapshot.entries.first)
        XCTAssertEqual(snapshot.entries.count, 5)
        XCTAssertEqual(snapshot.mode, .departures)
        XCTAssertEqual(snapshot.fetchedAt, fetchedAt)
        XCTAssertEqual(snapshot.providerUpdatedAt, Date(timeIntervalSince1970: 1_790_948_065))
        XCTAssertEqual(first.plannedTime, date("2026-10-02T13:36:00Z"))
        XCTAssertEqual(first.predictedTime, date("2026-10-02T13:37:00Z"))
        XCTAssertEqual(first.effectiveTime, first.predictedTime)
        XCTAssertEqual(first.delaySeconds, 60)
        XCTAssertNil(first.platform)
        XCTAssertNil(first.plannedPlatform)
        XCTAssertEqual(first.travelLabel(for: .departures), "U Leopoldplatz")
        XCTAssertNil(first.provenance)
        XCTAssertEqual(first.line?.name, "247")
        XCTAssertEqual(first.line?.product, "bus")
        XCTAssertEqual(first.remarks?.first?.text, "BVG")
        XCTAssertEqual(snapshot.entries[1].platform, "1")
        XCTAssertFalse(first.isCancelled)
    }

    func testCapturedArrivalsUseProvenanceNotIntermediateOrigin() throws {
        let response = try JSONDecoder().decode(APIArrivalsResponse.self,
                                               from: fixture("arrivals-volta"))
        let snapshot = response.snapshot(for: station, fetchedAt: fetchedAt)
        XCTAssertEqual(snapshot.mode, .arrivals)
        XCTAssertEqual(snapshot.entries.count, 5)
        XCTAssertEqual(snapshot.entries[0].travelLabel(for: .arrivals),
                       "S Nordbahnhof/Gartenstr. (Berlin)")
        XCTAssertEqual(snapshot.entries[1].travelLabel(for: .arrivals), "S+U Wittenau (Berlin)")
        XCTAssertNil(snapshot.entries[0].travelLabel(for: .departures))
    }

    func testSyntheticCancellationMissingDatesAndInvalidPrediction() throws {
        let response = try JSONDecoder().decode(APIDeparturesResponse.self,
                                               from: fixture("synthetic-edge-departures"))
        let snapshot = response.snapshot(for: station, fetchedAt: fetchedAt)
        let cancelled = snapshot.entries[0]
        XCTAssertTrue(cancelled.isCancelled)
        XCTAssertEqual(cancelled.effectiveTime, date("2026-10-02T13:40:00Z"))
        XCTAssertEqual(cancelled.delaySeconds, 300)
        XCTAssertNil(cancelled.travelLabel(for: .departures))
        XCTAssertEqual(cancelled.line?.product, "future-product")
        XCTAssertEqual(cancelled.remarks?.first?.summary, "Cancelled service")
        XCTAssertEqual(cancelled.remarks?.first?.text, "<b>Plain text only</b>")
        let missing = snapshot.entries[1]
        XCTAssertNil(missing.effectiveTime)
        XCTAssertNil(missing.line)
        XCTAssertNil(missing.delaySeconds)
        XCTAssertNil(missing.remarks)
        XCTAssertFalse(missing.isCancelled)
        let invalid = snapshot.entries[2]
        XCTAssertNil(invalid.predictedTime)
        XCTAssertEqual(invalid.effectiveTime, date("2026-10-02T13:42:00Z")?.addingTimeInterval(0.5))
        XCTAssertEqual(invalid.remarks, [])
        XCTAssertNil(snapshot.providerUpdatedAt)
    }

    func testWrongMissingOrNullWrapperIsNotEmptySuccess() throws {
        for json in ["{}", "[]", "{\"departures\":null}", "{\"departures\":{}}",
                     "{\"arrivals\":[]}", "{\"departures\":[{}]}",
                     "{\"departures\":[],\"realtimeDataUpdatedAt\":\"bad\"}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(APIDeparturesResponse.self,
                                                         from: Data(json.utf8)), json)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(APIArrivalsResponse.self,
                                                     from: fixture("departures-volta")))
        let empty = try JSONDecoder().decode(APIDeparturesResponse.self,
                                            from: Data("{\"departures\":[]}".utf8))
        XCTAssertTrue(empty.snapshot(for: station, fetchedAt: fetchedAt).entries.isEmpty)
    }

    func testIdentityUsesStopModeTripAndPlannedTimeNotPrediction() throws {
        let raw = try firstDeparture()
        let original = try mapped([raw])[0]
        var changed = raw
        changed["when"] = "2026-10-02T15:59:00+02:00"
        changed["delay"] = 1_380
        XCTAssertEqual(try mapped([changed])[0].id, original.id)
        changed["plannedWhen"] = "2026-10-02T15:38:00+02:00"
        XCTAssertNotEqual(try mapped([changed])[0].id, original.id)
        changed = raw
        changed["tripId"] = "another-trip"
        XCTAssertNotEqual(try mapped([changed])[0].id, original.id)
        changed = raw
        changed["stop"] = ["type": "stop", "id": "another-stop", "name": "Other"]
        XCTAssertNotEqual(try mapped([changed])[0].id, original.id)
        let arrivalData = try JSONSerialization.data(withJSONObject: ["arrivals": [raw]])
        let arrival = try JSONDecoder().decode(APIArrivalsResponse.self, from: arrivalData)
            .snapshot(for: station, fetchedAt: fetchedAt).entries[0]
        XCTAssertNotEqual(arrival.id, original.id)
    }

    func testDuplicateIDsAreUniqueDeterministicAndSurviveReordering() throws {
        var first = try firstDeparture()
        first["direction"] = "A"
        var second = first
        second["direction"] = "B"
        let forward = try mapped([first, second])
        let reversed = try mapped([second, first])
        XCTAssertEqual(forward[0].id, reversed[1].id)
        XCTAssertEqual(forward[1].id, reversed[0].id)
        let identical = try mapped([first, first, first])
        XCTAssertEqual(Set(identical.map(\.id)).count, 3)
        XCTAssertEqual(identical.map(\.id.duplicateOrdinal), [0, 1, 2])
        XCTAssertEqual(try mapped([first, first, first]), identical)
    }

    func testDomainSnapshotRoundTripPreservesCacheDataAndIdentity() throws {
        let response = try JSONDecoder().decode(APIDeparturesResponse.self,
                                               from: fixture("synthetic-edge-departures"))
        let snapshot = response.snapshot(for: station, fetchedAt: fetchedAt)
        let restored = try JSONDecoder().decode(BoardSnapshot.self,
                                               from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(restored, snapshot)
    }

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name,
                                                         withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func date(_ string: String) -> Date? {
        ISO8601DateFormatter().date(from: string)
    }

    private func firstDeparture() throws -> [String: Any] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("departures-volta"))
            as? [String: Any])
        return try XCTUnwrap((root["departures"] as? [[String: Any]])?.first)
    }

    private func mapped(_ rows: [[String: Any]]) throws -> [BoardEntry] {
        let data = try JSONSerialization.data(withJSONObject: ["departures": rows])
        return try JSONDecoder().decode(APIDeparturesResponse.self, from: data)
            .snapshot(for: station, fetchedAt: fetchedAt).entries
    }
}
