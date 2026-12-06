import Foundation

struct BoardSnapshot: Codable, Equatable, Sendable {
    let station: Station
    let mode: BoardMode
    let entries: [BoardEntry]
    /// Client receipt time for the last successful request, independent of provider time.
    let fetchedAt: Date
    let providerUpdatedAt: Date?
}
