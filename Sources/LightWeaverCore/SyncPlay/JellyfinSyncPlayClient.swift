import Foundation
import JellyfinAPI

public enum SyncPlayRequest: Sendable {
    case pause, unpause
    case seek(seconds: Double)
    case next(playlistItemID: String)
    case previous(playlistItemID: String)
    case stop
}

public protocol SyncPlayServicing: Sendable {
    func groups() async throws -> [SyncPlayGroup]
    func create(name: String) async throws -> SyncPlayGroup
    func join(groupID: String) async throws
    func leave() async throws
    func setQueue(itemIDs: [String], position: Double) async throws
    func request(_ request: SyncPlayRequest) async throws
    func readiness(
        playlistItemID: String, position: Double, playing: Bool, buffering: Bool, when: Date
    )
        async throws
    func synchronizeClock() async throws -> SyncPlayClock
    func messages() -> AsyncThrowingStream<SyncPlayMessage, any Error>
    func close()
}

public final class JellyfinSyncPlayClient: SyncPlayServicing, @unchecked Sendable {
    private typealias PingReply = CheckedContinuation<Void, any Error>

    private let client: JellyfinClient
    private let session: URLSession
    private let socketRequest: URLRequest
    private let socketLock = NSLock()
    private var socket: URLSessionWebSocketTask?

    public init(session credentials: JellyfinSession, deviceID: String) throws {
        client = JellyfinClient(
            configuration: .init(
                url: credentials.serverURL,
                accessToken: credentials.accessToken,
                client: "LightWeaver",
                deviceName: "LightWeaver",
                deviceID: deviceID,
                version: LightWeaver.version
            ),
            delegate: DiagnosticRequestDelegate(store: .shared)
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
        var components = URLComponents(
            url: credentials.serverURL.appendingPathComponent("socket"),
            resolvingAgainstBaseURL: false
        )
        components?.scheme = credentials.serverURL.scheme == "https" ? "wss" : "ws"
        components?.queryItems = [
            URLQueryItem(name: "api_key", value: credentials.accessToken),
            URLQueryItem(name: "deviceId", value: deviceID),
        ]
        guard let url = components?.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(credentials.authorizationHeader, forHTTPHeaderField: "Authorization")
        socketRequest = request
    }

    public func groups() async throws -> [SyncPlayGroup] {
        try await client.send(Paths.syncPlayGetGroups).value.compactMap(Self.group)
    }

    public func create(name: String) async throws -> SyncPlayGroup {
        let group = try await client.send(Paths.syncPlayCreateGroup(.init(groupName: name))).value
        guard let created = Self.group(group) else { throw URLError(.badServerResponse) }
        return created.name.isEmpty
            ? SyncPlayGroup(
                id: created.id,
                name: name,
                participants: created.participants,
                state: created.state
            )
            : created
    }

    public func join(groupID: String) async throws {
        guard let socket = socketLock.withLock({ socket }) else {
            throw URLError(.notConnectedToInternet)
        }
        try await withCheckedThrowingContinuation { (continuation: PingReply) in
            socket.sendPing { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        try await client.send(
            Paths.postFullCapabilities(
                .init(
                    isSupportsMediaControl: false,
                    playableMediaTypes: [],
                    supportedCommands: []
                )
            )
        )
        try await client.send(Paths.syncPlayJoinGroup(.init(groupID: groupID)))
    }

    public func leave() async throws { try await client.send(Paths.syncPlayLeaveGroup) }

    public func setQueue(itemIDs: [String], position: Double) async throws {
        try await client.send(
            Paths.syncPlaySetNewQueue(
                .init(
                    playingItemPosition: 0,
                    playingQueue: itemIDs,
                    startPositionTicks: Self.ticks(position)
                )
            )
        )
    }

    public func request(_ request: SyncPlayRequest) async throws {
        switch request {
        case .pause: try await client.send(Paths.syncPlayPause)
        case .unpause: try await client.send(Paths.syncPlayUnpause)
        case .seek(let seconds):
            try await client.send(Paths.syncPlaySeek(.init(positionTicks: Self.ticks(seconds))))
        case .next(let item):
            try await client.send(Paths.syncPlayNextItem(.init(playlistItemID: item)))
        case .previous(let item):
            try await client.send(Paths.syncPlayPreviousItem(.init(playlistItemID: item)))
        case .stop: try await client.send(Paths.syncPlayStop)
        }
    }

    public func readiness(
        playlistItemID: String,
        position: Double,
        playing: Bool,
        buffering: Bool,
        when: Date
    ) async throws {
        let body = PlaybackQueueStateInfo(
            isPlaying: playing,
            playlistItemID: playlistItemID,
            positionTicks: Self.ticks(position),
            when: when
        )
        if buffering {
            try await client.send(Paths.syncPlayBuffering(body))
        } else {
            try await client.send(Paths.syncPlayReady(body))
        }
    }

    public func synchronizeClock() async throws -> SyncPlayClock {
        var clock = SyncPlayClock()
        for _ in 0..<4 {
            try Task.checkCancellation()
            let sent = Date()
            let times = try await client.send(Paths.getUtcTime).value
            let received = Date()
            guard let reception = times.requestReceptionTime,
                let transmission = times.responseTransmissionTime
            else {
                throw URLError(.badServerResponse)
            }
            clock.sample(
                sent: sent,
                received: received,
                serverReceived: reception,
                serverSent: transmission
            )
        }
        guard clock.isSynchronized else { throw URLError(.badServerResponse) }
        try await client.send(Paths.syncPlayPing(.init(ping: Int(clock.roundTrip * 1000))))
        return clock
    }

    public func messages() -> AsyncThrowingStream<SyncPlayMessage, any Error> {
        let socket = session.webSocketTask(with: socketRequest)
        socketLock.withLock {
            self.socket?.cancel(with: .goingAway, reason: nil)
            self.socket = socket
        }
        socket.resume()
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    while !Task.isCancelled {
                        let message = try await socket.receive()
                        let data: Data
                        switch message {
                        case .data(let value): data = value
                        case .string(let value): data = Data(value.utf8)
                        @unknown default: continue
                        }
                        if let event = try? SyncPlayMessage.decode(data) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in
                task.cancel()
                socket.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    public func close() {
        socketLock.withLock { socket?.cancel(with: .goingAway, reason: nil) }
        session.invalidateAndCancel()
    }

    private static func group(_ info: GroupInfoDto) -> SyncPlayGroup? {
        info.groupID.map {
            SyncPlayGroup(
                id: $0,
                name: info.groupName ?? "",
                participants: info.participants ?? [],
                state: info.state?.rawValue
            )
        }
    }

    private static func ticks(_ seconds: Double) -> Int {
        guard seconds.isFinite else { return 0 }
        return Int(min(Double(Int.max / 2), max(0, seconds) * 10_000_000))
    }
}
