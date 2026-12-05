import Foundation
import Libmpv

/// Data format for options and properties in libmpv.
public enum MpvFormat: UInt32, Sendable {
    case none = 0
    case string = 1
    case osdString = 2
    case flag = 3
    case int64 = 4
    case double = 5
    case node = 6
    case nodeArray = 7
    case nodeMap = 8
    case byteArray = 9

    var cFormat: mpv_format {
        mpv_format(rawValue)
    }

    init(cFormat: mpv_format) {
        self = MpvFormat(rawValue: cFormat.rawValue) ?? .none
    }
}

/// Events returned by `mpv_wait_event`.
public enum MpvEventId: UInt32, Sendable {
    case none = 0
    case shutdown = 1
    case logMessage = 2
    case getPropertyReply = 3
    case setPropertyReply = 4
    case commandReply = 5
    case startFile = 6
    case endFile = 7
    case fileLoaded = 8
    case clientMessage = 16
    case videoReconfig = 17
    case audioReconfig = 18
    case seek = 20
    case playbackRestart = 21
    case propertyChange = 22
    case queueOverflow = 24
    case hook = 25
    case unknown = 999

    init(cEventId: mpv_event_id) {
        self = MpvEventId(rawValue: cEventId.rawValue) ?? .unknown
    }
}

/// Reason why playback of a file ended.
public enum MpvEndFileReason: UInt32, Sendable {
    case eof = 0
    case stop = 2
    case quit = 3
    case error = 4
    case redirect = 5
    case unknown = 999

    init(cReason: mpv_end_file_reason) {
        self = MpvEndFileReason(rawValue: cReason.rawValue) ?? .unknown
    }
}

/// Error returned by libmpv client API.
public struct MpvError: Error, CustomStringConvertible, Equatable, Sendable {
    public let code: Int32
    public let message: String

    public init(code: Int32, context: String? = nil) {
        self.code = code
        let rawStr = mpv_error_string(code)
        let desc = rawStr.map { String(cString: $0) } ?? "unknown error (\(code))"
        if let context {
            self.message = "\(context): \(desc)"
        } else {
            self.message = desc
        }
    }

    public var description: String { message }

    public static let success = MpvError(code: MPV_ERROR_SUCCESS.rawValue)

    /// Codes the app layer constructs errors with. Only `MpvCore` may import `Libmpv`, so
    /// the handful of codes that describe a *client-side* failure are surfaced here rather
    /// than leaking the C enum across the module boundary.
    public enum Code {
        /// No video output could be initialized — what the embedding ladder reports when
        /// every rung has failed.
        public static let videoOutputInitFailed = MPV_ERROR_VO_INIT_FAILED.rawValue
        public static let audioOutputInitFailed = MPV_ERROR_AO_INIT_FAILED.rawValue
        public static let uninitialized = MPV_ERROR_UNINITIALIZED.rawValue
        public static let unsupported = MPV_ERROR_UNSUPPORTED.rawValue
    }
}

/// Typed property value payload.
public enum MpvPropertyValue: Sendable, Equatable {
    case none
    case string(String)
    case flag(Bool)
    case double(Double)
    case int64(Int64)

    public var stringValue: String? {
        if case let .string(val) = self { return val }
        return nil
    }

    public var boolValue: Bool {
        if case let .flag(val) = self { return val }
        return false
    }

    public var doubleValue: Double? {
        if case let .double(val) = self { return val }
        return nil
    }

    public var int64Value: Int64? {
        if case let .int64(val) = self { return val }
        return nil
    }
}

/// Property change payload returned in `MpvEvent.propertyChange`.
public struct MpvPropertyChange: Sendable {
    public let id: UInt64
    public let name: String
    public let format: MpvFormat
    public let value: MpvPropertyValue

    public init(
        id: UInt64,
        name: String,
        format: MpvFormat,
        value: MpvPropertyValue = .none
    ) {
        self.id = id
        self.name = name
        self.format = format
        self.value = value
    }
}

/// Log message payload from mpv.
public struct MpvLogMessage: Sendable {
    public let prefix: String
    public let level: String
    public let text: String

    public init(prefix: String, level: String, text: String) {
        self.prefix = prefix
        self.level = level
        self.text = text
    }
}

/// End file notification payload.
public struct MpvEndFile: Sendable {
    public let reason: MpvEndFileReason
    public let errorCode: Int32
    public let playlistEntryId: Int64

    public init(reason: MpvEndFileReason, errorCode: Int32, playlistEntryId: Int64) {
        self.reason = reason
        self.errorCode = errorCode
        self.playlistEntryId = playlistEntryId
    }
}

/// Safe Swift representation of `mpv_event`.
public enum MpvEventPayload: Sendable {
    case none
    case shutdown
    case logMessage(MpvLogMessage)
    case fileLoaded
    case playbackRestart
    case audioReconfig
    case videoReconfig
    case propertyChange(MpvPropertyChange)
    case endFile(MpvEndFile)
    case seek
    case queueOverflow
    case other(MpvEventId)
}

public struct MpvEvent: Sendable {
    public let id: MpvEventId
    public let error: Int32
    public let replyUserdata: UInt64
    public let payload: MpvEventPayload

    public init(
        id: MpvEventId,
        error: Int32 = 0,
        replyUserdata: UInt64 = 0,
        payload: MpvEventPayload = .none
    ) {
        self.id = id
        self.error = error
        self.replyUserdata = replyUserdata
        self.payload = payload
    }
}
