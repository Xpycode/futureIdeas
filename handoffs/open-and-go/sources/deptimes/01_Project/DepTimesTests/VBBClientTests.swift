import Foundation
import XCTest
@testable import DepTimes

@MainActor
final class VBBClientTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_948_203)
    private let station = Station(id: "900007103", name: "U Voltastr. (Berlin)")

    func testSearchEncodesQueryExcludesNonStopsAndUsesTimeout() async throws {
        let stub = StubTransport(data: Data("""
            [{"type":"stop","id":"123","name":"S+U Test"},
             {"type":"location","address":"A street"},{"type":"poi","name":"Museum"}]
            """.utf8))
        let client = makeClient(stub)
        let results = try await client.searchStations(query: "  S+U / Ä &=?  ")
        XCTAssertEqual(results, [Station(id: "123", name: "S+U Test")])
        let requests = await stub.requests
        let request = try XCTUnwrap(requests.first)
        let url = try XCTUnwrap(request.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(url.host, "v6.vbb.transport.rest")
        XCTAssertEqual(url.path, "/locations")
        let values = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(values["query"], "S+U / Ä &=?")
        XCTAssertTrue(components.percentEncodedQuery?.contains("query=S%2BU%20/") == true)
        XCTAssertFalse(components.percentEncodedQuery?.contains("+") == true)
        XCTAssertEqual(values["addresses"], "false")
        XCTAssertEqual(values["poi"], "false")
        XCTAssertEqual(request.timeoutInterval, 15)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
    }

    func testShortQueriesDoNotStartRequests() async throws {
        let stub = StubTransport()
        let client = makeClient(stub)
        for query in ["", " ", " a "] {
            let results = try await client.searchStations(query: query)
            XCTAssertEqual(results, [])
        }
        let count = await stub.requests.count
        XCTAssertEqual(count, 0)
    }

    func testCapturedBoardsMapModesAndReceiptTime() async throws {
        for mode in BoardMode.allCases {
            let stub = StubTransport(data: try fixture("\(mode.rawValue)-volta"))
            let result = try await makeClient(stub).board(for: station, mode: mode)
            XCTAssertEqual(result.mode, mode)
            XCTAssertEqual(result.station, station)
            XCTAssertEqual(result.entries.count, 5)
            XCTAssertEqual(result.fetchedAt, now)
            XCTAssertNotNil(result.providerUpdatedAt)
            XCTAssertEqual(result.entries.first?.travelLabel(for: mode), mode == .departures
                           ? "U Leopoldplatz" : "S Nordbahnhof/Gartenstr. (Berlin)")
            let requests = await stub.requests
            let url = try XCTUnwrap(requests.first?.url)
            XCTAssertEqual(url.path, "/stops/900007103/\(mode.rawValue)")
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.queryItems, [URLQueryItem(name: "duration", value: "30"),
                                                   URLQueryItem(name: "results", value: "40")])
        }
    }

    func testStopIDIsEncodedAsOnePathSegment() async throws {
        let stub = StubTransport(data: Data("{\"departures\":[]}".utf8))
        _ = try await makeClient(stub).board(for: Station(id: "a/b?c#d%", name: "Synthetic"), mode: .departures)
        let requests = await stub.requests
        let url = try XCTUnwrap(requests.first?.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.percentEncodedPath, "/stops/a%2Fb%3Fc%23d%25/departures")
    }

    func testMalformedWrappersAreErrorsAndEmptyBoardsSucceed() async throws {
        for payload in ["{}", "[]", "{\"departures\":null}", "{\"arrivals\":[]}", "not JSON"] {
            let client = makeClient(StubTransport(data: Data(payload.utf8)))
            do {
                _ = try await client.board(for: station, mode: .departures)
                XCTFail("Accepted malformed wrapper: \(payload)")
            } catch { XCTAssertEqual(error as? TransitError, .invalidPayload) }
        }
        let empty = try await makeClient(StubTransport(data: Data("{\"departures\":[]}".utf8)))
            .board(for: station, mode: .departures)
        XCTAssertEqual(empty.entries, [])
    }

    func testStatusTransportAndNonHTTPFailures() async throws {
        let clients: [(VBBClient, TransitError)] = [
            (makeClient(StubTransport(status: 503)), .httpStatus(503)),
            (makeClient(StubTransport(error: URLError(.timedOut))), .transport(code: URLError.timedOut.rawValue)),
            (makeClient(StubTransport(error: URLError(.notConnectedToInternet))),
             .transport(code: URLError.notConnectedToInternet.rawValue)),
            (makeClient(StubTransport(nonHTTP: true)), .invalidResponse)
        ]
        for (client, expected) in clients {
            do {
                _ = try await client.searchStations(query: "Volta")
                XCTFail("Expected \(expected)")
            } catch { XCTAssertEqual(error as? TransitError, expected) }
        }
    }

    func testTransportAndTaskCancellationStaySeparateFromTransitErrors() async throws {
        for error in [CancellationError(), URLError(.cancelled)] as [any Error & Sendable] {
            do {
                _ = try await makeClient(StubTransport(error: error)).searchStations(query: "Volta")
                XCTFail("Expected cancellation")
            } catch { XCTAssertTrue(error is CancellationError) }
        }
        let stub = StubTransport()
        let client = makeClient(stub)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.searchStations(query: "Volta")
        }
        do {
            _ = try await task.value
            XCTFail("Expected task cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
        let count = await stub.requests.count
        XCTAssertEqual(count, 0)
    }

    func testInFlightCancellationDiscardsSuccessfulTransportResponse() async throws {
        let gate = GatedTransport()
        let client = VBBClient(transport: { try await gate.send($0) }, clock: TestClock(now))
        let request = Task { try await client.searchStations(query: "Volta") }
        await gate.waitUntilStarted()
        request.cancel()
        // Deliberately simulate a transport that returns success despite cancellation.
        await gate.finish()
        do {
            _ = try await request.value
            XCTFail("Cancelled in-flight result was published")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testZeroAndPastRetryAfterPermitImmediateNextRequest() async throws {
        for header in ["0", "Thu, 01 Oct 2026 00:00:00 GMT"] {
            let stub = StubTransport(status: 429, retryAfter: header)
            let client = makeClient(stub)
            do {
                _ = try await client.searchStations(query: "Volta")
                XCTFail("Expected 429 response to remain an error")
            } catch { XCTAssertEqual(error as? TransitError, .rateLimited(until: now)) }
            await stub.respond(data: Data("[]".utf8), status: 200)
            _ = try await client.searchStations(query: "Volta")
            let count = await stub.requests.count
            XCTAssertEqual(count, 2)
        }
    }

    func testRetryAfterSecondsDateAndFallbackApplyAcrossEndpoints() async throws {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT: 0)
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        for (header, delay) in [("120", 120.0), (date.string(from: now.addingTimeInterval(90)), 90),
                                (nil, 60), ("nonsense", 60), ("-1", 60)] as [(String?, Double)] {
            let clock = TestClock(now)
            let stub = StubTransport(status: 429, retryAfter: header)
            let client = makeClient(stub, clock: clock)
            let expected = TransitError.rateLimited(until: now.addingTimeInterval(delay))
            do {
                _ = try await client.searchStations(query: "Volta")
                XCTFail("Expected provider cooldown")
            } catch { XCTAssertEqual(error as? TransitError, expected) }
            await stub.respond(data: Data("{\"arrivals\":[]}".utf8), status: 200)
            await clock.set(now.addingTimeInterval(delay - 0.001))
            do {
                _ = try await client.board(for: station, mode: .arrivals)
                XCTFail("Manual board request bypassed cooldown")
            } catch { XCTAssertEqual(error as? TransitError, expected) }
            let blockedCount = await stub.requests.count
            XCTAssertEqual(blockedCount, 1)
            await clock.set(now.addingTimeInterval(delay))
            _ = try await client.board(for: station, mode: .arrivals)
            let resumedCount = await stub.requests.count
            XCTAssertEqual(resumedCount, 2)
        }
    }

    func testRollingBudgetCountsFailedStartsAndOpensAtExactBoundary() async throws {
        let clock = TestClock(now)
        let stub = StubTransport(status: 503)
        let client = makeClient(stub, clock: clock)
        for _ in 0..<60 { _ = try? await client.searchStations(query: "Volta") }
        await clock.set(now.addingTimeInterval(59.999))
        do {
            _ = try await client.board(for: station, mode: .departures)
            XCTFail("Expected shared budget limit")
        } catch {
            XCTAssertEqual(error as? TransitError, .rateLimited(until: now.addingTimeInterval(60)))
        }
        let limitedCount = await stub.requests.count
        XCTAssertEqual(limitedCount, 60)
        await clock.set(now.addingTimeInterval(60))
        await stub.respond(data: Data("[]".utf8), status: 200)
        _ = try await client.searchStations(query: "Volta")
        let resumedCount = await stub.requests.count
        XCTAssertEqual(resumedCount, 61)
    }

    func testConcurrentRequestsCannotOverbookBudget() async throws {
        let stub = StubTransport()
        let client = makeClient(stub)
        let successes = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for _ in 0..<100 {
                group.addTask {
                    do { _ = try await client.searchStations(query: "Volta"); return true }
                    catch { return false }
                }
            }
            var count = 0
            for await succeeded in group where succeeded { count += 1 }
            return count
        }
        XCTAssertEqual(successes, 60)
        let count = await stub.requests.count
        XCTAssertEqual(count, 60)
    }

    func testConcurrentRequestsCannotBypassEstablishedCooldown() async throws {
        let stub = StubTransport(status: 429, retryAfter: "120")
        let client = makeClient(stub)
        _ = try? await client.searchStations(query: "Volta")
        await stub.respond(data: Data("[]".utf8), status: 200)
        let expected = TransitError.rateLimited(until: now.addingTimeInterval(120))
        let matched = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for index in 0..<100 {
                let station = self.station
                group.addTask {
                    do {
                        if index.isMultiple(of: 2) { _ = try await client.searchStations(query: "Volta") }
                        else { _ = try await client.board(for: station, mode: .arrivals) }
                        return false
                    } catch { return error as? TransitError == expected }
                }
            }
            var count = 0
            for await matched in group where matched { count += 1 }
            return count
        }
        XCTAssertEqual(matched, 100)
        let count = await stub.requests.count
        XCTAssertEqual(count, 1)
    }

    func testRollingWindowRetainsStartsNewerThanBoundary() async throws {
        let clock = TestClock(now)
        let stub = StubTransport()
        let client = makeClient(stub, clock: clock)
        for _ in 0..<30 { _ = try await client.searchStations(query: "Volta") }
        await clock.set(now.addingTimeInterval(30))
        for _ in 0..<30 { _ = try await client.searchStations(query: "Volta") }
        await clock.set(now.addingTimeInterval(60))
        for _ in 0..<30 { _ = try await client.searchStations(query: "Volta") }
        do {
            _ = try await client.searchStations(query: "Volta")
            XCTFail("The newer half of the rolling window was discarded")
        } catch {
            XCTAssertEqual(error as? TransitError, .rateLimited(until: now.addingTimeInterval(90)))
        }
        let count = await stub.requests.count
        XCTAssertEqual(count, 90)
    }

    private func makeClient(_ stub: StubTransport, clock: TestClock? = nil) -> VBBClient {
        VBBClient(transport: { try await stub.send($0) }, clock: clock ?? TestClock(now))
    }

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name,
                                                        withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}

private actor TestClock: AppClock {
    private var date: Date
    init(_ date: Date) { self.date = date }
    func now() async -> Date { date }
    func set(_ date: Date) { self.date = date }
    func sleep(for duration: Duration) async throws { try Task.checkCancellation() }
}

private actor StubTransport {
    private(set) var requests: [URLRequest] = []
    private var data: Data
    private var status: Int
    private let retryAfter: String?
    private let error: (any Error & Sendable)?
    private let nonHTTP: Bool

    init(data: Data = Data("[]".utf8), status: Int = 200, retryAfter: String? = nil,
         error: (any Error & Sendable)? = nil, nonHTTP: Bool = false) {
        self.data = data
        self.status = status
        self.retryAfter = retryAfter
        self.error = error
        self.nonHTTP = nonHTTP
    }

    func respond(data: Data, status: Int) { self.data = data; self.status = status }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        if let error { throw error }
        let url = request.url!
        if nonHTTP { return (data, URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)) }
        let headers = retryAfter.map { ["Retry-After": $0] }
        return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

private actor GatedTransport {
    private var started = false
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var responseWaiter: CheckedContinuation<Void, Never>?

    func waitUntilStarted() async {
        if started { return }
        await withCheckedContinuation { startWaiter = $0 }
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        await withCheckedContinuation { continuation in
            responseWaiter = continuation
            started = true
            startWaiter?.resume()
            startWaiter = nil
        }
        return (Data("[]".utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                               httpVersion: nil, headerFields: nil)!)
    }

    func finish() {
        responseWaiter?.resume()
        responseWaiter = nil
    }
}
