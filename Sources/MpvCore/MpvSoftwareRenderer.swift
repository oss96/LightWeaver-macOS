import Foundation
import Libmpv

/// Renders decoded video into memory for headless verification. Close before destroying its client.
public final class MpvSoftwareRenderer {
    private var context: OpaquePointer?

    init(handle: OpaquePointer) throws {
        var context: OpaquePointer?
        let result = "sw".withCString { api in
            var parameters = [
                mpv_render_param(
                    type: MPV_RENDER_PARAM_API_TYPE,
                    data: UnsafeMutableRawPointer(mutating: api)
                ),
                mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
            ]
            return mpv_render_context_create(&context, handle, &parameters)
        }
        guard result >= 0 else { throw MpvError(code: result, context: "software render context") }
        self.context = context
        if let context { mpv_render_context_set_update_callback(context, { _ in }, nil) }
    }

    deinit { close() }

    public func close() {
        if let context { mpv_render_context_free(context) }
        context = nil
    }

    public func nextFrame(width: Int = 320, height: Int = 180) throws -> Data? {
        guard let context,
            mpv_render_context_update(context) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
        else { return nil }
        let stride = ((width * 4 + 63) / 64) * 64
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: stride * height, alignment: 64)
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: stride * height)
        var size = [Int32(width), Int32(height)]
        var lineStride = stride
        var timed: Int32 = 0
        let result = "rgb0".withCString { format in
            size.withUnsafeMutableBufferPointer { dimensions in
                withUnsafeMutablePointer(to: &lineStride) { stridePointer in
                    withUnsafeMutablePointer(to: &timed) { timingPointer in
                        var parameters = [
                            mpv_render_param(
                                type: MPV_RENDER_PARAM_SW_SIZE,
                                data: dimensions.baseAddress
                            ),
                            mpv_render_param(
                                type: MPV_RENDER_PARAM_SW_FORMAT,
                                data: UnsafeMutableRawPointer(mutating: format)
                            ),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: stridePointer),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: buffer),
                            mpv_render_param(
                                type: MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME,
                                data: timingPointer
                            ),
                            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                        ]
                        return mpv_render_context_render(context, &parameters)
                    }
                }
            }
        }
        guard result >= 0 else { throw MpvError(code: result, context: "software frame render") }
        mpv_render_context_report_swap(context)
        return Data(bytes: buffer, count: stride * height)
    }
}
