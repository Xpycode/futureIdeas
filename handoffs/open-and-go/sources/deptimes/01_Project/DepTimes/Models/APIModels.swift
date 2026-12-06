import Foundation

// Transport DTOs deliberately retain provider names and do not contain UI text.
struct APIStop: Decodable, Sendable {
    let type: String
    let id: String
    let name: String

    var station: Station { Station(id: id, name: name) }
}

struct APILine: Decodable, Sendable {
    let id: String?
    let name: String?
    let product: String?
}

struct APIRemark: Decodable, Sendable {
    let type: String?
    let code: String?
    let text: String?
    let summary: String?
}

struct APIBoardEntry: Decodable, Sendable {
    let tripId: String
    let stop: APIStop
    let when: String?
    let plannedWhen: String?
    let delay: Int?
    let platform: String?
    let plannedPlatform: String?
    let prognosisType: String?
    let cancelled: Bool?
    let direction: String?
    let provenance: String?
    let line: APILine?
    let remarks: [APIRemark]?

    fileprivate var duplicateSortKey: [String] {
        [line?.id, line?.name, line?.product, direction, provenance, plannedPlatform]
            .map { $0 ?? "" }
    }

    fileprivate func domain(id: BoardEntry.ID) -> BoardEntry {
        BoardEntry(
            id: id, stop: stop.station, tripID: tripId,
            plannedTime: APIBoardMapping.date(plannedWhen),
            predictedTime: APIBoardMapping.date(when), delaySeconds: delay,
            platform: platform, plannedPlatform: plannedPlatform,
            prognosisType: prognosisType, isCancelled: cancelled ?? false,
            direction: direction, provenance: provenance,
            line: line.map { BoardEntry.Line(id: $0.id, name: $0.name, product: $0.product) },
            remarks: remarks?.map {
                BoardEntry.Remark(type: $0.type, code: $0.code, text: $0.text, summary: $0.summary)
            }
        )
    }
}

struct APIDeparturesResponse: Decodable, Sendable {
    // Required wrapper: absent/null/wrong type is a schema error, never an empty board.
    let departures: [APIBoardEntry]
    let realtimeDataUpdatedAt: Double?

    func snapshot(for station: Station, fetchedAt: Date) -> BoardSnapshot {
        APIBoardMapping.snapshot(entries: departures, station: station, mode: .departures,
                                 fetchedAt: fetchedAt, providerTimestamp: realtimeDataUpdatedAt)
    }
}

struct APIArrivalsResponse: Decodable, Sendable {
    let arrivals: [APIBoardEntry]
    let realtimeDataUpdatedAt: Double?

    func snapshot(for station: Station, fetchedAt: Date) -> BoardSnapshot {
        APIBoardMapping.snapshot(entries: arrivals, station: station, mode: .arrivals,
                                 fetchedAt: fetchedAt, providerTimestamp: realtimeDataUpdatedAt)
    }
}

private enum APIBoardMapping {
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        // Invalid optional date strings become unavailable, so presentation can
        // fall back to planned time. Structural JSON type errors still fail decoding.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    static func snapshot(entries: [APIBoardEntry], station: Station, mode: BoardMode,
                         fetchedAt: Date, providerTimestamp: Double?) -> BoardSnapshot {
        // Assign ordinals before any display-time sorting/filtering. Distinguishable
        // duplicates are stable when the server reorders them. Fully identical
        // scheduled identities have no provider discriminator: their tie uses input order.
        let ordered = entries.indices.sorted {
            let left = entries[$0].duplicateSortKey
            let right = entries[$1].duplicateSortKey
            return left == right ? $0 < $1 : left.lexicographicallyPrecedes(right)
        }
        var counts: [BoardEntry.ID: Int] = [:]
        var mapped: [Int: BoardEntry] = [:]
        for index in ordered {
            let entry = entries[index]
            let base = BoardEntry.ID(stopID: entry.stop.id, mode: mode, tripID: entry.tripId,
                                     plannedTime: date(entry.plannedWhen), duplicateOrdinal: 0)
            let ordinal = counts[base, default: 0]
            counts[base] = ordinal + 1
            let id = BoardEntry.ID(stopID: base.stopID, mode: mode, tripID: base.tripID,
                                   plannedTime: base.plannedTime, duplicateOrdinal: ordinal)
            mapped[index] = entry.domain(id: id)
        }
        return BoardSnapshot(station: station, mode: mode,
                             entries: entries.indices.compactMap { mapped[$0] },
                             fetchedAt: fetchedAt,
                             providerUpdatedAt: providerTimestamp.map(Date.init(timeIntervalSince1970:)))
    }
}
