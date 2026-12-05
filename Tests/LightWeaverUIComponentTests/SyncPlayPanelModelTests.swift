import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

/// An in-memory SyncPlay server whose join can be held open to observe a pending membership.
private final class FakeSyncPlayService: SyncPlayServicing, @unchecked Sendable {
    private let lock = NSLock()
    private var listed: [SyncPlayGroup]
    private var listFailure: (any Error)?
    private var joinFailure: (any Error)?
    private var holdsJoin = false
    private var createdNames: [String] = []
    private var joinedIDs: [String] = []
    private var leaves = 0

    init(groups: [SyncPlayGroup] = []) {
        listed = groups
    }

    var created: [String] { lock.withLock { createdNames } }
    var joined: [String] { lock.withLock { joinedIDs } }
    var leaveCount: Int { lock.withLock { leaves } }

    func setGroups(_ groups: [SyncPlayGroup]) { lock.withLock { listed = groups } }
    func failListing(_ error: (any Error)?) { lock.withLock { listFailure = error } }
    func failJoining(_ error: (any Error)?) { lock.withLock { joinFailure = error } }
    func holdJoin() { lock.withLock { holdsJoin = true } }

    func groups() async throws -> [SyncPlayGroup] {
        let (groups, failure) = lock.withLock { (listed, listFailure) }
        if let failure { throw failure }
        return groups
    }

    func create(name: String) async throws -> SyncPlayGroup {
        let group = SyncPlayGroup(id: "created", name: name, participants: [], state: "Idle")
        lock.withLock {
            createdNames.append(name)
            listed.append(SyncPlayGroup(id: "created", name: name, participants: ["Me"]))
        }
        return group
    }

    func join(groupID: String) async throws {
        let (failure, holds) = lock.withLock { (joinFailure, holdsJoin) }
        if holds { try await Task.sleep(for: .seconds(60)) }
        if let failure { throw failure }
        lock.withLock { joinedIDs.append(groupID) }
    }

    func leave() async throws { lock.withLock { leaves += 1 } }
    func setQueue(itemIDs: [String], position: Double) async throws {}
    func request(_ request: SyncPlayRequest) async throws {}
    func readiness(
        playlistItemID: String, position: Double, playing: Bool, buffering: Bool, when: Date
    ) async throws {}

    func synchronizeClock() async throws -> SyncPlayClock {
        var clock = SyncPlayClock()
        let now = Date()
        clock.sample(sent: now, received: now, serverReceived: now, serverSent: now)
        return clock
    }

    func messages() -> AsyncThrowingStream<SyncPlayMessage, any Error> {
        AsyncThrowingStream { _ in }
    }

    func close() {}
}

@Suite("SyncPlay panel model")
@MainActor
struct SyncPlayPanelModelTests {
    private let movieNight = SyncPlayGroup(
        id: "movie-night", name: "Movie night", participants: ["Ada", "Lin"], state: "Playing"
    )

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() {
            if ContinuousClock.now >= deadline { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Refreshing reports looking, found, empty and failed states and drops stale selections")
    func refreshNotices() async throws {
        let service = FakeSyncPlayService(groups: [movieNight])
        let model = SyncPlayModel()
        model.setService(service)
        #expect(model.statusText == "Choose a group or create one.")
        model.selectedGroupID = "gone"
        model.refreshGroups()
        #expect(model.notice == .lookingForGroups)
        #expect(!model.isReady)
        try await wait { model.isReady }
        #expect(model.statusText == "Choose a group to join.")
        #expect(model.selectedGroupID == nil)
        #expect(model.groups.first?.participantLabel == "2 participants")
        service.setGroups([])
        model.refreshGroups()
        try await wait { model.isReady }
        #expect(model.notice == .noGroups)
        service.failListing(URLError(.notConnectedToInternet))
        model.refreshGroups()
        try await wait { model.isReady }
        #expect(model.statusText == "Could not load groups. Check the connection and try Refresh.")
    }

    @Test("Creating needs a name and sends it; success clears the draft and joins the group")
    func createNamedGroup() async throws {
        let service = FakeSyncPlayService()
        let model = SyncPlayModel()
        model.setService(service)
        model.newGroupName = "   "
        model.createGroup(itemIDs: [], position: 0)
        #expect(model.notice == .nameRequired)
        #expect(model.statusText == "Enter a name for the group.")
        #expect(service.created.isEmpty)
        model.newGroupName = "  Movie night "
        model.createGroup(itemIDs: [], position: 0)
        #expect(model.isJoining)
        try await wait { model.joinedGroup?.participants == ["Me"] }
        #expect(service.created == ["Movie night"])
        #expect(service.joined == ["created"])
        #expect(model.newGroupName.isEmpty)
        #expect(model.statusText == "You are in this group.")
        #expect(model.buttonLabel == "Idle · 1")
        #expect(model.buttonAccessibilityLabel == "SyncPlay · Movie night · Idle · 1")
    }

    @Test("A pending join shows the waiting state and can be cancelled")
    func cancelPendingJoin() async throws {
        let service = FakeSyncPlayService(groups: [movieNight])
        service.holdJoin()
        let model = SyncPlayModel()
        model.setService(service)
        model.refreshGroups()
        try await wait { model.isReady }
        model.selectedGroupID = movieNight.id
        #expect(model.selectedGroup == movieNight)
        model.joinSelectedGroup()
        #expect(model.isJoining)
        #expect(model.joinedGroup == nil)
        #expect(model.statusText == "Waiting for the server…")
        #expect(model.buttonLabel == "Joining…")
        #expect(model.buttonAccessibilityLabel == "SyncPlay · Joining…")
        model.cancelJoining()
        #expect(!model.isJoining)
        #expect(model.group == nil)
        try await wait { model.isReady }
        #expect(service.leaveCount == 1)
        #expect(service.joined.isEmpty)
    }

    @Test("A refused join leaves the group and says so")
    func failedJoin() async throws {
        let service = FakeSyncPlayService(groups: [movieNight])
        service.failJoining(URLError(.badServerResponse))
        let model = SyncPlayModel()
        model.setService(service)
        model.join(movieNight)
        try await wait { model.notice == .joinFailed }
        #expect(model.group == nil)
        #expect(!model.isJoining)
        #expect(model.statusText == "Could not join the group. Refresh and try again.")
    }

    @Test("Joined group details follow server state and participant notices")
    func groupDetails() async throws {
        let service = FakeSyncPlayService(groups: [movieNight])
        let model = SyncPlayModel()
        model.setService(service)
        model.join(movieNight)
        try await wait { model.joinedGroup != nil && !model.isWorking }
        #expect(model.buttonLabel == "Playing · 2")
        model.receive(.state(groupID: movieNight.id, state: "Waiting"))
        model.receive(.state(groupID: "another", state: "Paused"))
        #expect(model.joinedGroup?.stateLabel == "Waiting")
        service.setGroups([])
        model.receive(.participantJoined(groupID: movieNight.id, name: "Kai"))
        model.receive(.participantJoined(groupID: movieNight.id, name: "ada"))
        model.receive(.participantLeft(groupID: movieNight.id, name: "Lin"))
        #expect(model.joinedGroup?.participants == ["Ada", "Kai"])
        model.receive(
            .joined(SyncPlayGroup(id: movieNight.id, name: "", participants: ["Ada"]))
        )
        #expect(model.joinedGroup?.name == "Movie night")
        #expect(model.joinedGroup?.participants == ["Ada"])
        #expect(model.joinedGroup?.stateLabel == "Waiting")
        model.receive(.denied(groupID: movieNight.id))
        #expect(model.group == nil)
        #expect(model.notice == .joinFailed)
    }

    private func panel(_ model: SyncPlayModel, canCreate: Bool = true) -> SyncPlayPanel {
        SyncPlayPanel(model: model, canCreate: canCreate, onCreate: {}, onClose: {})
    }

    private func fittingSize(_ panel: SyncPlayPanel) -> CGSize {
        let view = NSHostingView(rootView: panel)
        view.layoutSubtreeIfNeeded()
        return view.fittingSize
    }

    @Test("With no groups the list says so and the status line only prompts, at full width")
    func noGroupsPanel() async throws {
        let service = FakeSyncPlayService()
        let model = SyncPlayModel()
        model.setService(service)
        model.refreshGroups()
        try await wait { model.isReady }
        #expect(model.emptyGroupsText == "No groups on this server yet.")
        #expect(model.headerStatusText == "Create a group to watch together.")
        #expect(fittingSize(panel(model, canCreate: false)).width == 340)
    }

    @Test("Group rows read members and state, and Join on a row joins that group")
    func rowJoinsItsGroup() async throws {
        let kids = SyncPlayGroup(id: "kids", name: "Kids room", participants: ["Jo"])
        let service = FakeSyncPlayService(groups: [kids, movieNight])
        let model = SyncPlayModel()
        model.setService(service)
        model.refreshGroups()
        try await wait { model.isReady }
        #expect(movieNight.rowDetail == "2 members · Playing")
        #expect(kids.rowDetail == "1 member")
        #expect(fittingSize(panel(model)).width == 340)
        try await wait { model.isReady }
        panel(model).join(movieNight)
        try await wait { model.joinedGroup != nil && !model.isWorking }
        #expect(service.joined == ["movie-night"])
        #expect(model.joinedGroup?.id == "movie-night")
    }

    @Test("In a group the panel shows its size, state colour and members at the same width")
    func inGroupPanel() async throws {
        let service = FakeSyncPlayService(groups: [movieNight])
        let model = SyncPlayModel()
        model.setService(service)
        model.join(movieNight)
        try await wait { model.joinedGroup != nil && !model.isWorking }
        #expect(model.joinedGroup?.memberCountLabel == "2 members")
        #expect(model.joinedGroup?.stateColor == NativeTheme.syncPlayPlaying)
        model.receive(.state(groupID: movieNight.id, state: "Waiting"))
        #expect(model.joinedGroup?.stateColor == NativeTheme.syncPlayWaiting)
        #expect(SyncPlayGroup.avatarFill(for: "Ada") == SyncPlayGroup.avatarFill(for: "Ada"))
        #expect(fittingSize(panel(model)).width == 340)
    }

    @Test("Group labels fall back for missing names and unknown states")
    func groupLabels() {
        let group = SyncPlayGroup(id: "id", name: " ", participants: ["Ada"], state: nil)
        #expect(group.displayName == "Unnamed group")
        #expect(group.participantLabel == "1 participant")
        #expect(group.stateLabel == "Connected")
    }
}
