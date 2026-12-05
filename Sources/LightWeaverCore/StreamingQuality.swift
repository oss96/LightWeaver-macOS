import Foundation

public struct StreamingQuality: Equatable, Sendable {
    public static let bitratePresets = [0, 10, 20, 40, 80]

    public let maxBitrateMbps: Int
    public let forceTranscoding: Bool

    public init(maxBitrateMbps: Int = 0, forceTranscoding: Bool = false) {
        self.maxBitrateMbps = max(0, maxBitrateMbps)
        self.forceTranscoding = forceTranscoding
    }

    public var bitrateLabel: String {
        maxBitrateMbps == 0 ? "Automatic / Unlimited" : "\(maxBitrateMbps) Mbps"
    }

    public var maxBitrateBps: Int {
        let (bits, overflow) = maxBitrateMbps.multipliedReportingOverflow(by: 1_000_000)
        return overflow ? Int.max : bits
    }
}

extension AppSettings {
    public var streamingQuality: StreamingQuality {
        get {
            StreamingQuality(
                maxBitrateMbps: maxStreamingBitrateMbps,
                forceTranscoding: forceTranscoding
            )
        }
        set {
            maxStreamingBitrateMbps = newValue.maxBitrateMbps
            forceTranscoding = newValue.forceTranscoding
        }
    }
}
