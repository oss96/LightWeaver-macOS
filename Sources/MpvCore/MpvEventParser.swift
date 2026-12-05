import Foundation
import Libmpv

enum MpvEventParser {
    static func parse(rawEvent: UnsafePointer<mpv_event>) -> MpvEvent {
        let event = rawEvent.pointee
        let eventId = MpvEventId(cEventId: event.event_id)
        let replyUserdata = event.reply_userdata
        let errorCode = event.error

        switch eventId {
        case .none, .shutdown, .fileLoaded, .playbackRestart, .seek:
            return parseLifecycleEvent(
                eventId: eventId,
                errorCode: errorCode,
                replyUserdata: replyUserdata
            )
        case .audioReconfig, .videoReconfig, .queueOverflow:
            return parseSystemEvent(
                eventId: eventId,
                errorCode: errorCode,
                replyUserdata: replyUserdata
            )
        case .logMessage:
            return parseLogMessage(event: event, errorCode: errorCode, replyUserdata: replyUserdata)
        case .endFile:
            return parseEndFile(event: event, errorCode: errorCode, replyUserdata: replyUserdata)
        case .propertyChange:
            return parsePropertyChange(
                event: event,
                errorCode: errorCode,
                replyUserdata: replyUserdata
            )
        default:
            return MpvEvent(
                id: eventId,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .other(eventId)
            )
        }
    }

    private static func parseLifecycleEvent(
        eventId: MpvEventId,
        errorCode: Int32,
        replyUserdata: UInt64
    ) -> MpvEvent {
        switch eventId {
        case .none:
            return MpvEvent(id: .none, error: errorCode, replyUserdata: replyUserdata)
        case .shutdown:
            return MpvEvent(
                id: .shutdown,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .shutdown
            )
        case .fileLoaded:
            return MpvEvent(
                id: .fileLoaded,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .fileLoaded
            )
        case .playbackRestart:
            return MpvEvent(
                id: .playbackRestart,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .playbackRestart
            )
        case .seek:
            return MpvEvent(
                id: .seek,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .seek
            )
        default:
            return MpvEvent(id: eventId, error: errorCode, replyUserdata: replyUserdata)
        }
    }

    private static func parseSystemEvent(
        eventId: MpvEventId,
        errorCode: Int32,
        replyUserdata: UInt64
    ) -> MpvEvent {
        switch eventId {
        case .audioReconfig:
            return MpvEvent(
                id: .audioReconfig,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .audioReconfig
            )
        case .videoReconfig:
            return MpvEvent(
                id: .videoReconfig,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .videoReconfig
            )
        case .queueOverflow:
            return MpvEvent(
                id: .queueOverflow,
                error: errorCode,
                replyUserdata: replyUserdata,
                payload: .queueOverflow
            )
        default:
            return MpvEvent(id: eventId, error: errorCode, replyUserdata: replyUserdata)
        }
    }

    private static func parseLogMessage(
        event: mpv_event,
        errorCode: Int32,
        replyUserdata: UInt64
    ) -> MpvEvent {
        guard let dataPtr = event.data else {
            return MpvEvent(id: .logMessage, error: errorCode, replyUserdata: replyUserdata)
        }
        let msg = dataPtr.assumingMemoryBound(to: mpv_event_log_message.self).pointee
        let prefix = msg.prefix != nil ? String(cString: msg.prefix) : ""
        let level = msg.level != nil ? String(cString: msg.level) : ""
        let text = msg.text != nil ? String(cString: msg.text) : ""
        return MpvEvent(
            id: .logMessage,
            error: errorCode,
            replyUserdata: replyUserdata,
            payload: .logMessage(MpvLogMessage(prefix: prefix, level: level, text: text))
        )
    }

    private static func parseEndFile(
        event: mpv_event,
        errorCode: Int32,
        replyUserdata: UInt64
    ) -> MpvEvent {
        guard let dataPtr = event.data else {
            return MpvEvent(id: .endFile, error: errorCode, replyUserdata: replyUserdata)
        }
        let endFile = dataPtr.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        return MpvEvent(
            id: .endFile,
            error: errorCode,
            replyUserdata: replyUserdata,
            payload: .endFile(MpvEndFile(
                reason: MpvEndFileReason(cReason: endFile.reason),
                errorCode: endFile.error,
                playlistEntryId: endFile.playlist_entry_id
            ))
        )
    }

    private static func parsePropertyChange(
        event: mpv_event,
        errorCode: Int32,
        replyUserdata: UInt64
    ) -> MpvEvent {
        guard let dataPtr = event.data else {
            return MpvEvent(id: .propertyChange, error: errorCode, replyUserdata: replyUserdata)
        }
        let prop = dataPtr.assumingMemoryBound(to: mpv_event_property.self).pointee
        let propName = prop.name != nil ? String(cString: prop.name) : ""
        let format = MpvFormat(cFormat: prop.format)
        let value = parsePropertyValue(format: format, dataPtr: prop.data)

        let change = MpvPropertyChange(
            id: replyUserdata,
            name: propName,
            format: format,
            value: value
        )
        return MpvEvent(
            id: .propertyChange,
            error: errorCode,
            replyUserdata: replyUserdata,
            payload: .propertyChange(change)
        )
    }

    private static func parsePropertyValue(
        format: MpvFormat,
        dataPtr: UnsafeMutableRawPointer?
    ) -> MpvPropertyValue {
        guard let dataPtr else { return .none }
        switch format {
        case .string, .osdString:
            let strPtr = dataPtr.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee
            if let strPtr {
                return .string(String(cString: strPtr))
            }
            return .none
        case .flag:
            let flag = dataPtr.assumingMemoryBound(to: Int32.self).pointee
            return .flag(flag != 0)
        case .double:
            let val = dataPtr.assumingMemoryBound(to: Double.self).pointee
            return .double(val)
        case .int64:
            let val = dataPtr.assumingMemoryBound(to: Int64.self).pointee
            return .int64(val)
        default:
            return .none
        }
    }
}
