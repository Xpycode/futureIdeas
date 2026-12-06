import Foundation

struct SystemAppClock: AppClock {
    func now() async -> Date { Date() }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

/// One instance is shared by search and all boards, so neither manual requests
/// nor switching screens can bypass the service budget or provider cooldown.
actor VBBClient: TransitClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let transport: Transport
    private let clock: any AppClock
    private var starts: [Date] = []
    private var cooldownUntil: Date?
    private var pendingCooldowns = 0
    private var admissionLocked = false
    private var admissionWaiters: [CheckedContinuation<Void, Never>] = []

    init(session: URLSession = .shared, clock: any AppClock = SystemAppClock()) {
        self.transport = { try await session.data(for: $0) }
        self.clock = clock
    }

    init(transport: @escaping Transport, clock: any AppClock) {
        self.transport = transport
        self.clock = clock
    }

    func searchStations(query: String) async throws -> [Station] {
        try Task.checkCancellation()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return [] }
        let request = try request(path: "/locations", query: [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "results", value: "20"),
            URLQueryItem(name: "addresses", value: "false"),
            URLQueryItem(name: "poi", value: "false")
        ])
        let (data, _) = try await fetch(request)
        // The requested endpoint excludes non-stops; also filter unexpected types
        // without requiring address/POI objects to contain stop-only properties.
        return try decode([SearchLocation].self, from: data).compactMap(\.station)
    }

    func board(for station: Station, mode: BoardMode) async throws -> BoardSnapshot {
        var segmentCharacters = CharacterSet.urlPathAllowed
        segmentCharacters.remove(charactersIn: "/%?#")
        guard let stationID = station.id.addingPercentEncoding(withAllowedCharacters: segmentCharacters) else {
            throw TransitError.invalidResponse
        }
        let request = try request(path: "/stops/\(stationID)/\(mode.rawValue)", query: [
            URLQueryItem(name: "duration", value: "30"),
            URLQueryItem(name: "results", value: "40")
        ])
        let (data, receivedAt) = try await fetch(request)
        switch mode {
        case .departures:
            return try decode(APIDeparturesResponse.self, from: data)
                .snapshot(for: station, fetchedAt: receivedAt)
        case .arrivals:
            return try decode(APIArrivalsResponse.self, from: data)
                .snapshot(for: station, fetchedAt: receivedAt)
        }
    }

    private func request(path: String, query: [URLQueryItem]) throws -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "v6.vbb.transport.rest"
        components.percentEncodedPath = path
        components.queryItems = query
        // Form-style query parsers interpret a literal plus as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw TransitError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func fetch(_ request: URLRequest) async throws -> (Data, Date) {
        do {
            try await reserveStart()
            try Task.checkCancellation()
            let (data, response) = try await transport(request)
            guard let response = response as? HTTPURLResponse else { throw TransitError.invalidResponse }
            // Record throttling even if the caller cancelled while the response arrived.
            if response.statusCode == 429 {
                let until = await recordCooldown(response.value(forHTTPHeaderField: "Retry-After"))
                try Task.checkCancellation()
                throw TransitError.rateLimited(until: until)
            }
            try Task.checkCancellation()
            guard (200..<300).contains(response.statusCode) else {
                throw TransitError.httpStatus(response.statusCode)
            }
            let receivedAt = await clock.now()
            try Task.checkCancellation()
            return (data, receivedAt)
        } catch {
            if error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if let error = error as? TransitError { throw error }
            throw TransitError.transport(code: (error as NSError).code)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw TransitError.invalidPayload }
    }

    private func reserveStart() async throws {
        while true {
            if try await attemptReservation() { return }
        }
    }

    private func attemptReservation() async throws -> Bool {
        await lockAdmission()
        defer { unlockAdmission() }
        try Task.checkCancellation()
        // Hold admission across the async clock: another request cannot read an
        // older time then resume after a newer reservation and prune its history.
        let now = await clock.now()
        try Task.checkCancellation()
        // A 429 received while the clock suspended takes precedence over starts.
        if pendingCooldowns > 0 { return false }
        if let until = cooldownUntil, now < until { throw TransitError.rateLimited(until: until) }
        starts.removeAll { now.timeIntervalSince($0) >= 60 }
        if starts.count >= 60, let first = starts.first {
            throw TransitError.rateLimited(until: first.addingTimeInterval(60))
        }
        starts.append(now)
        return true
    }

    private func recordCooldown(_ header: String?) async -> Date {
        pendingCooldowns += 1
        await lockAdmission(priority: true)
        defer {
            pendingCooldowns -= 1
            unlockAdmission()
        }
        let now = await clock.now()
        let proposed = Self.retryDate(header, now: now)
        let until = max(cooldownUntil ?? proposed, proposed)
        cooldownUntil = until
        return until
    }

    private static func retryDate(_ header: String?, now: Date) -> Date {
        if let header {
            let value = header.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }),
               let seconds = TimeInterval(value), seconds.isFinite {
                return now.addingTimeInterval(seconds)
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            formatter.isLenient = false
            if let date = formatter.date(from: value) { return max(now, date) }
        }
        return now.addingTimeInterval(60)
    }

    private func lockAdmission(priority: Bool = false) async {
        if !admissionLocked {
            admissionLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            if priority { admissionWaiters.insert(continuation, at: 0) }
            else { admissionWaiters.append(continuation) }
        }
    }

    private func unlockAdmission() {
        if admissionWaiters.isEmpty { admissionLocked = false }
        else { admissionWaiters.removeFirst().resume() }
    }
}

private struct SearchLocation: Decodable {
    let station: Station?

    private enum CodingKeys: String, CodingKey { case type, id, name }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let type = try values.decode(String.self, forKey: .type)
        station = type == "stop" ? Station(id: try values.decode(String.self, forKey: .id),
                                           name: try values.decode(String.self, forKey: .name)) : nil
    }
}
