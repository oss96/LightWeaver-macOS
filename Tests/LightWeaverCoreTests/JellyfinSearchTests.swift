import Foundation
import Get
import Network
import Testing

@testable import LightWeaverCore

private struct StubItem {
    let id: String
    let type: String

    var json: String {
        "{\"Id\":\"\(id)\",\"Name\":\"\(id)\",\"Type\":\"\(type)\"}"
    }
}

private final class LoopbackJellyfin: @unchecked Sendable {
    static let mixedTypePageLimit = 50

    private let listener: NWListener
    private let lock = NSLock()
    private var recordedItemQueries: [[String: [String]]] = []
    private let failingTypes: Set<String>
    private let queue = DispatchQueue(label: "loopback-jellyfin")

    private init(listener: NWListener, failingTypes: Set<String>) {
        self.listener = listener
        self.failingTypes = failingTypes
    }

    static func start(failingTypes: Set<String> = []) async throws -> (LoopbackJellyfin, URL) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters, on: .any)
        let server = LoopbackJellyfin(listener: listener, failingTypes: failingTypes)
        listener.newConnectionHandler = { connection in
            server.serve(connection)
        }
        listener.start(queue: server.queue)
        var port = listener.port
        for _ in 0..<500 where port == nil || port?.rawValue == 0 {
            try await Task.sleep(for: .milliseconds(10))
            port = listener.port
        }
        let boundPort = try #require(port)
        let url = try #require(URL(string: "http://127.0.0.1:\(boundPort.rawValue)"))
        return (server, url)
    }

    func stop() {
        listener.cancel()
    }

    var itemQueries: [[String: [String]]] {
        lock.withLock { recordedItemQueries }
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let (status, body) = self.respond(toRequestText: request)
            let head = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\n"
                + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(
                content: Data((head + body).utf8),
                completion: .contentProcessed { _ in connection.cancel() }
            )
        }
    }

    private func respond(toRequestText request: String) -> (Int, String) {
        let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        guard let components = URLComponents(string: target) else { return (400, "{}") }
        if components.path.hasSuffix("/Users/Me") {
            return (200, "{\"Id\":\"user1\",\"Name\":\"me\"}")
        }
        var query: [String: [String]] = [:]
        for item in components.queryItems ?? [] {
            query[item.name.lowercased(), default: []].append(item.value ?? "")
        }
        lock.withLock { recordedItemQueries.append(query) }
        let types = query["includeitemtypes"] ?? []
        if types.contains(where: failingTypes.contains) { return (500, "{}") }
        let limit = query["limit"]?.first.flatMap { Int($0) } ?? Self.mixedTypePageLimit
        let items = types.count == 1
            ? (0..<3).map { StubItem(id: "\(types[0])-\($0)", type: types[0]) }
            : (0..<limit).map { StubItem(id: "episode-\($0)", type: "Episode") }
        let list = items.map(\.json).joined(separator: ",")
        return (200, "{\"Items\":[\(list)],\"TotalRecordCount\":\(items.count)}")
    }
}

private func connectedService(to url: URL) async throws -> JellyfinService {
    let service = JellyfinService(
        deviceID: "device-1",
        deviceName: "Test Mac",
        version: "1.0.0"
    )
    let saved = SavedCredentials(
        serverURL: url.absoluteString,
        username: "me",
        accessToken: "token",
        userID: "user1"
    )
    #expect(await service.reconnect(saved))
    return service
}

@Suite("Jellyfin library queries")
struct JellyfinLibraryQueryTests {
    @Test("A library page sends every chosen genre with the watched filter and sort")
    func pageSendsGenres() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        _ = try await service.items(
            parentID: "movies",
            startIndex: 0,
            limit: 200,
            sortBy: .sortName,
            filter: .isUnplayed,
            genres: ["Drama", "Thriller"]
        )

        let query = try #require(server.itemQueries.last)
        #expect(query["genres"] == ["Drama", "Thriller"])
        #expect(query["filters"] == ["IsUnplayed"])
        #expect(query["parentid"] == ["movies"])
        #expect(query["namestartswith"] == nil)
    }

    @Test("A count asks for one item under a name prefix and returns the server's total")
    func countAsksForTotal() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let count = try await service.itemCount(
            parentID: "movies", genres: ["Drama"], nameStartsWith: "M"
        )

        let query = try #require(server.itemQueries.last)
        #expect(count == 1)
        #expect(query["namestartswith"] == ["M"])
        #expect(query["limit"] == ["1"])
        #expect(query["genres"] == ["Drama"])
        #expect(query["enabletotalrecordcount"] == ["true"])
        #expect(query["namelessthan"] == nil)
    }

    @Test("A count of what sorts before a bound sends NameLessThan")
    func countBeforeBound() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        _ = try await service.itemCount(parentID: "movies", nameLessThan: "A")

        let query = try #require(server.itemQueries.last)
        #expect(query["namelessthan"] == ["A"])
        #expect(query["namestartswith"] == nil)
    }
}

@Suite("Jellyfin search")
struct JellyfinSearchTests {

    @Test("A term that matches every type returns movies and series, not only episodes")
    func searchesEachTypeSeparately() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let items = try await service.search(term: "the", limit: 24)

        let types = items.map(\.type)
        #expect(types.contains(.movie))
        #expect(types.contains(.series))
        #expect(types.contains(.episode))
    }

    @Test("Results are ordered movies, then series, then episodes")
    func ordersByType() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let items = try await service.search(term: "the", limit: 24)

        #expect(items.map(\.id) == [
            "Movie-0", "Movie-1", "Movie-2",
            "Series-0", "Series-1", "Series-2",
            "Episode-0", "Episode-1", "Episode-2",
        ])
    }

    @Test("Each type is queried on its own with the caller's limit")
    func queriesOneTypePerRequest() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        _ = try await service.search(term: "the", limit: 24)

        let queries = server.itemQueries
        #expect(queries.map { $0["includeitemtypes"] ?? [] }.sorted { $0.joined() < $1.joined() }
                    == [["Episode"], ["Movie"], ["Series"]])
        #expect(queries.allSatisfy { $0["limit"] == ["24"] && $0["searchterm"] == ["the"] })
    }

    @Test("A type whose query fails does not blank the other types")
    func partialFailureKeepsTheRest() async throws {
        let (server, url) = try await LoopbackJellyfin.start(failingTypes: ["Series"])
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let items = try await service.search(term: "PrivateTitle?api_key=SECRET", limit: 24)

        let entries = DiagnosticLogStore.shared.entries(category: "Jellyfin")
        #expect(entries.contains { $0.message == "Search failed: HTTP 500" })
        for message in entries.map(\.message) {
            #expect(!message.contains("PrivateTitle"))
            #expect(!message.contains("SECRET"))
            #expect(!message.contains(url.absoluteString))
        }
        #expect(items.map(\.type).contains(.movie))
        #expect(items.map(\.type).contains(.episode))
        #expect(!items.map(\.type).contains(.series))
    }

    @Test("A failed search is summarised without its request URL")
    func failureSummaryOmitsTheURL() throws {
        let url = try #require(URL(string: "http://host/Items?SearchTerm=private"))
        let error = URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLErrorKey: url])

        let summary = JellyfinService.searchFailureSummary(error)

        #expect(summary == "URLError \(URLError.Code.cannotConnectToHost.rawValue)")
        #expect(!summary.contains("private"))
    }

    @Test("A cancelled search throws instead of returning partial results")
    func cancelledSearchThrows() async throws {
        let (server, url) = try await LoopbackJellyfin.start()
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let search = Task { try await service.search(term: "the", limit: 24) }
        search.cancel()

        await #expect(throws: CancellationError.self) {
            try await search.value
        }
    }

    @Test("When every type query fails the search throws")
    func totalFailureThrows() async throws {
        let (server, url) = try await LoopbackJellyfin.start(
            failingTypes: ["Movie", "Series", "Episode"]
        )
        defer { server.stop() }
        let service = try await connectedService(to: url)

        let error = await #expect(throws: APIError.self) {
            try await service.search(term: "the", limit: 24)
        }
        #expect(error.map { JellyfinService.searchFailureSummary($0) } == "HTTP 500")
    }
}
