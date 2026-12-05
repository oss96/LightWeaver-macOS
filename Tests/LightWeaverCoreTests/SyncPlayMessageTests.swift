import Foundation
import Testing

@testable import LightWeaverCore

@Suite("SyncPlay wire messages and server clock")
struct SyncPlayMessageTests {
    @Test("The server Type field decodes group queues and unrelated remote commands are ignored")
    func wireQueue() throws {
        let message = try SyncPlayMessage.decode(
            Data(
                """
                {"MessageType":"SyncPlayGroupUpdate","Data":{"GroupId":"group","Type":"PlayQueue",
                "Data":{"Playlist":[{"ItemId":"movie","PlaylistItemId":"entry"}],
                "PlayingItemIndex":0,
                "StartPositionTicks":12000000,"IsPlaying":true,
                "LastUpdate":"2026-10-07T12:00:00.1234567Z"}}}
                """.utf8
            )
        )
        guard case .queue(let group, let queue) = message else {
            Issue.record("The server group update did not decode")
            return
        }
        #expect(group == "group")
        #expect(queue.current?.playlistItemID == "entry")
        #expect(queue.startPositionTicks == 12_000_000)
        #expect(
            try SyncPlayMessage.decode(
                Data(
                    """
                    {"MessageType":"Play","Data":{"ItemIds":["arbitrary-remote-play"]}}
                    """.utf8
                )
            ) == nil
        )
        #expect(
            try SyncPlayMessage.decode(
                Data(
                    """
                    {"MessageType":"GeneralCommand","Data":{"Name":"PlayPause"}}
                    """.utf8
                )
            ) == nil
        )
    }

    @Test("Commands require a supported operation and complete identity and timestamps")
    func rejectsMalformedCommand() throws {
        for data in [
            "{\"MessageType\":\"SyncPlayCommand\",\"Data\":{\"Command\":\"Unpause\"}}",
            "{\"MessageType\":\"SyncPlayCommand\",\"Data\":{\"Command\":\"Play\"}}",
        ] {
            #expect(throws: (any Error).self) { try SyncPlayMessage.decode(Data(data.utf8)) }
        }
    }

    @Test("Group joins, state changes and participant notices decode for the panel")
    func groupDetails() throws {
        func update(_ type: String, _ payload: String) throws -> SyncPlayMessage? {
            try SyncPlayMessage.decode(
                Data(
                    """
                    {"MessageType":"SyncPlayGroupUpdate","Data":{"GroupId":"group",
                    "Type":"\(type)","Data":\(payload)}}
                    """.utf8
                )
            )
        }
        let joined = try update(
            "GroupJoined",
            """
            {"GroupId":"group","GroupName":"Movie night","State":"Waiting",
            "Participants":["Ada","Lin"],"LastUpdatedAt":"2026-10-07T12:00:00Z"}
            """
        )
        guard case .joined(let group) = joined else {
            Issue.record("GroupJoined did not decode")
            return
        }
        #expect(
            group
                == SyncPlayGroup(
                    id: "group",
                    name: "Movie night",
                    participants: ["Ada", "Lin"],
                    state: "Waiting"
                )
        )
        guard case .state("group", "Playing") = try update(
            "StateUpdate", #"{"State":"Playing","Reason":"Unpause"}"#
        ) else {
            Issue.record("StateUpdate did not decode")
            return
        }
        guard case .participantJoined("group", "Ada") = try update("UserJoined", #""Ada""#),
            case .participantLeft("group", "Lin") = try update("UserLeft", #""Lin""#)
        else {
            Issue.record("Participant notices did not decode")
            return
        }
        #expect(try update("UserJoined", #""""#) == nil)
    }

    @Test("UTC four timestamp sampling keeps the least delayed sample and rejects invalid timing")
    func clockOffset() {
        var clock = SyncPlayClock()
        let sent = Date(timeIntervalSince1970: 100)
        clock.sample(
            sent: sent,
            received: sent.addingTimeInterval(0.4),
            serverReceived: sent.addingTimeInterval(5.1),
            serverSent: sent.addingTimeInterval(5.2)
        )
        #expect(abs(clock.offset - 4.95) < 0.0001)
        clock.sample(
            sent: sent,
            received: sent.addingTimeInterval(0.12),
            serverReceived: sent.addingTimeInterval(5.05),
            serverSent: sent.addingTimeInterval(5.07)
        )
        #expect(abs(clock.offset - 5) < 0.0001)
        #expect(abs(clock.roundTrip - 0.1) < 0.0001)
        clock.sample(
            sent: sent,
            received: sent.addingTimeInterval(-1),
            serverReceived: sent,
            serverSent: sent
        )
        #expect(abs(clock.offset - 5) < 0.0001)
        #expect(clock.isSynchronized)
        #expect(clock.delay(until: sent.addingTimeInterval(7), at: sent) == .seconds(2))
    }
}
