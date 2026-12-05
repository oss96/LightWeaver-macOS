import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("SyncPlay loopback two-client playback", .serialized)
@MainActor
struct SyncPlayIntegrationTests {
    private func wait(_ phase: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !condition() {
            if ContinuousClock.now >= deadline {
                print("SyncPlay timed out:", phase)
                throw URLError(.timedOut)
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test(
        "Readiness reports use server time with either sign of clock offset",
        arguments: [-30.0, 30]
    )
    func readinessServerTime(offset: TimeInterval) async throws {
        let server = try SyncPlayFixtureServer(serverTimeOffset: offset)
        defer { server.stop() }
        let session = JellyfinSession(
            serverURL: server.baseURL,
            accessToken: "lightweaver-fixture-token",
            userID: "fixture-user"
        )
        let service = try JellyfinSyncPlayClient(session: session, deviceID: "sync-clock")
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        player.setHttpHeaders(authorization: session.authorizationHeader)
        let model = SyncPlayModel()
        model.setService(service)
        defer {
            model.setService(nil)
            player.dispose()
        }
        model.onLoadItem = { id, _ in
            player.setPause(true)
            try player.loadFile(session.streamURL(itemID: id).absoluteString)
            return player
        }
        let started = Date().addingTimeInterval(offset)
        model.newGroupName = "Offset"
        model.createGroup(itemIDs: ["movie-0000"], position: 3)
        try await wait("offset playback starts") {
            model.isJoined && !model.isWorking && player.isFileLoaded && !player.isPaused
        }
        #expect(abs(model.clock.offset - offset) < 0.1)
        player.onBufferingChanged?(true)
        try await wait("offset buffering pauses") { player.isPaused }
        player.onBufferingChanged?(false)
        try await wait("offset buffering resumes") { !player.isPaused }
        var request = URLRequest(url: server.baseURL.appendingPathComponent("__requests"))
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let finished = Date().addingTimeInterval(offset)
        let journal = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let reports = journal.filter {
            ["/SyncPlay/Ready", "/SyncPlay/Buffering"].contains($0["path"] as? String ?? "")
        }
        #expect(reports.contains { $0["path"] as? String == "/SyncPlay/Buffering" })
        #expect(reports.filter { $0["path"] as? String == "/SyncPlay/Ready" }.count >= 2)
        let formatter = ISO8601DateFormatter()
        for report in reports {
            let body = try #require(report["body"] as? [String: Any])
            let timestamp = try #require(body["When"] as? String)
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fractional = formatter.date(from: timestamp)
            formatter.formatOptions = [.withInternetDateTime]
            let when = try #require(fractional ?? formatter.date(from: timestamp))
            #expect(when >= started.addingTimeInterval(-0.1))
            #expect(when <= finished.addingTimeInterval(0.1))
        }
    }

    @Test(
        "Two authenticated sockets coordinate loaded media, transport, buffering, queues and rejoin"
    )
    func twoClientPlayback() async throws {
        let server = try SyncPlayFixtureServer()
        defer { server.stop() }
        let session = JellyfinSession(
            serverURL: server.baseURL,
            accessToken: "lightweaver-fixture-token",
            userID: "fixture-user"
        )
        let first = SyncPlayModel()
        let second = SyncPlayModel()
        let firstService = try JellyfinSyncPlayClient(session: session, deviceID: "sync-first")
        let secondService = try JellyfinSyncPlayClient(session: session, deviceID: "sync-second")
        first.setService(firstService)
        second.setService(secondService)
        var players: [MpvPlayerController] = []
        var firstPlayer: MpvPlayerController?
        var secondPlayer: MpvPlayerController?
        func load(_ id: String) throws -> MpvPlayerController {
            let client = try MpvClient.create()
            try client.setOptionString(name: "vo", value: "null")
            try client.setOptionString(name: "ao", value: "null")
            try client.setOptionString(name: "keep-open", value: "yes")
            try client.initialize()
            let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
            players.append(player)
            player.setHttpHeaders(authorization: session.authorizationHeader)
            player.setPause(true)
            try player.loadFile(session.streamURL(itemID: id).absoluteString)
            return player
        }
        first.onLoadItem = { id, _ in
            firstPlayer?.dispose()
            let player = try load(id)
            firstPlayer = player
            return player
        }
        second.onLoadItem = { id, _ in
            secondPlayer?.dispose()
            let player = try load(id)
            secondPlayer = player
            return player
        }
        defer {
            first.setService(nil)
            second.setService(nil)
            players.forEach { $0.dispose() }
        }
        first.newGroupName = "Movie night"
        first.createGroup(itemIDs: ["movie-0000", "movie-0001"], position: 3)
        do {
            try await wait("first starts") {
                first.group != nil && !first.isWorking && firstPlayer?.isPaused == false
            }
        } catch {
            print(
                "SyncPlay first state",
                first.group as Any,
                first.notice as Any,
                first.queue as Any,
                firstPlayer?.isFileLoaded as Any
            )
            throw error
        }
        let group = try #require(first.group)
        #expect(group.name == "Movie night")
        #expect(first.newGroupName.isEmpty)
        second.join(group)
        try await wait("second starts") { !second.isWorking && secondPlayer?.isPaused == false }
        try await wait("second lists both participants") {
            second.joinedGroup?.participants.count == 2
        }
        #expect(second.joinedGroup?.name == "Movie night")
        try await wait("second advances") { (secondPlayer?.timePos ?? 0) > 3 }
        #expect(abs((firstPlayer?.timePos ?? 0) - (secondPlayer?.timePos ?? 0)) < 0.4)
        #expect(first.intercept(.togglePause))
        try await wait("shared pause") {
            firstPlayer?.isPaused == true && secondPlayer?.isPaused == true
        }
        #expect(first.intercept(.seek(10)))
        try await wait("first seek settles") { abs((firstPlayer?.timePos ?? 0) - 10) < 0.2 }
        try await wait("second seek settles") { abs((secondPlayer?.timePos ?? 0) - 10) < 0.2 }
        #expect(first.intercept(.togglePause))
        try await wait("shared resume") {
            firstPlayer?.isPaused == false && secondPlayer?.isPaused == false
        }
        firstPlayer?.onBufferingChanged?(true)
        try await wait("buffering pauses both") {
            firstPlayer?.isPaused == true && secondPlayer?.isPaused == true
        }
        firstPlayer?.onBufferingChanged?(false)
        try await wait("buffering resumes both") {
            firstPlayer?.isPaused == false && secondPlayer?.isPaused == false
        }
        #expect(first.intercept(.seek(44.6)))
        try await wait("EOF advances queue") {
            first.queue?.current?.itemID == "movie-0001"
                && second.queue?.current?.itemID == "movie-0001"
        }
        try await wait("next item starts") {
            firstPlayer?.isFileLoaded == true && secondPlayer?.isPaused == false
        }
        #expect(first.intercept(.previous))
        try await wait("previous starts") {
            first.queue?.current?.itemID == "movie-0000"
                && second.queue?.current?.itemID == "movie-0000"
                && secondPlayer?.isPaused == false
        }
        #expect(first.intercept(.next))
        try await wait("next starts") {
            first.queue?.current?.itemID == "movie-0001"
                && second.queue?.current?.itemID == "movie-0001"
                && secondPlayer?.isPaused == false
        }
        second.leave()
        try await wait("second leaves") { !second.isWorking && !second.isJoined }
        try await Task.sleep(for: .milliseconds(200))
        let paused = try #require(secondPlayer).isPaused
        #expect(first.intercept(.togglePause))
        try await wait("first pause after second leaves") { firstPlayer?.isPaused == true }
        #expect(secondPlayer?.isPaused == paused)
        second.join(group)
        try await wait("second rejoins") {
            second.isJoined && !second.isWorking && !second.isLoadingGroupItem
        }
        #expect(second.queue?.current?.itemID == "movie-0001")
        try await firstService.request(.stop)
        try await secondService.readiness(
            playlistItemID: try #require(second.queue?.current?.playlistItemID),
            position: secondPlayer?.timePos ?? 0,
            playing: false,
            buffering: false,
            when: second.clock.serverTime()
        )
        do {
            try await wait("stop unloads both") {
                firstPlayer?.isFileLoaded == false && secondPlayer?.isFileLoaded == false
            }
        } catch {
            print(
                "SyncPlay stop state",
                firstPlayer?.isFileLoaded as Any,
                secondPlayer?.isFileLoaded as Any,
                first.lastCommand as Any,
                second.lastCommand as Any,
                first.pendingCommand as Any,
                second.pendingCommand as Any
            )
            throw error
        }
        #expect(first.isJoined && second.isJoined)
        var request = URLRequest(url: server.baseURL.appendingPathComponent("__requests"))
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let journal = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let paths = journal.compactMap { $0["path"] as? String }
        #expect(paths.filter { $0 == "/socket" }.count == 3)
        #expect(paths.filter { $0 == "/GetUtcTime" }.count == 12)
        #expect(paths.contains("/SyncPlay/Buffering"))
        #expect(paths.contains("/SyncPlay/Ready"))
        #expect(paths.contains("/SyncPlay/NextItem"))
        #expect(paths.contains("/SyncPlay/PreviousItem"))
        #expect(paths.contains("/SyncPlay/Stop"))
        let capabilities = journal.filter { $0["path"] as? String == "/Sessions/Capabilities/Full" }
        #expect(capabilities.count == 3)
        for request in capabilities {
            let body = try #require(request["body"] as? [String: Any])
            #expect(body["SupportsMediaControl"] as? Bool == false)
            #expect((body["SupportedCommands"] as? [String])?.isEmpty == true)
            #expect((body["PlayableMediaTypes"] as? [String])?.isEmpty == true)
        }
    }
}
