import Foundation

public struct SyncPlayClock: Sendable {
    public private(set) var offset: TimeInterval = 0
    public private(set) var roundTrip: TimeInterval = .infinity
    public private(set) var isSynchronized = false

    public init() {}

    public mutating func sample(
        sent: Date,
        received: Date,
        serverReceived: Date,
        serverSent: Date
    ) {
        let delay = received.timeIntervalSince(sent) - serverSent.timeIntervalSince(serverReceived)
        guard delay.isFinite, delay >= -0.001, serverSent >= serverReceived,
            received >= sent, delay < roundTrip
        else { return }
        offset =
            (serverReceived.timeIntervalSince(sent) + serverSent.timeIntervalSince(received)) / 2
        roundTrip = max(0, delay)
        isSynchronized = true
    }

    public func serverTime(at local: Date = Date()) -> Date {
        local.addingTimeInterval(offset)
    }

    public func delay(until serverDate: Date, at local: Date = Date()) -> Duration {
        .seconds(max(0, serverDate.timeIntervalSince(serverTime(at: local))))
    }
}
