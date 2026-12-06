import Foundation

struct BoardEntry: Codable, Equatable, Identifiable, Sendable {
    /// Structured components avoid separator collisions and process-randomized hashes.
    /// Duplicate ordinals sort by scheduled/service labels, then provider order
    /// for otherwise indistinguishable rows. Realtime changes do not affect IDs.
    struct ID: Codable, Hashable, Sendable {
        let stopID: String
        let mode: BoardMode
        let tripID: String
        let plannedTime: Date?
        let duplicateOrdinal: Int
    }

    struct Line: Codable, Equatable, Sendable {
        let id: String?
        let name: String?
        /// Preserve unknown products rather than rejecting a new provider value.
        let product: String?
    }

    struct Remark: Codable, Equatable, Sendable {
        let type: String?
        let code: String?
        let text: String?
        let summary: String?
    }

    let id: ID
    let stop: Station
    let tripID: String
    let plannedTime: Date?
    let predictedTime: Date?
    let delaySeconds: Int?
    let platform: String?
    let plannedPlatform: String?
    let prognosisType: String?
    let isCancelled: Bool
    let direction: String?
    let provenance: String?
    let line: Line?
    let remarks: [Remark]?

    /// Never substitute the other mode's label or an intermediate origin stop.
    func travelLabel(for mode: BoardMode) -> String? {
        mode == .departures ? direction : provenance
    }

    var effectiveTime: Date? {
        isCancelled ? plannedTime : predictedTime ?? plannedTime
    }
}
