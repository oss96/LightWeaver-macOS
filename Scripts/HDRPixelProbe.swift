import AppKit
import Foundation
import ScreenCaptureKit

struct PixelStatistics: Codable {
    let pixelCount: Int
    let maximumComponent: Float
    let meanLuminance: Double
    let medianLuminance: Float
    let extendedRangeFraction: Double

    static func measure(_ image: CGImage, region: CGRect) throws -> Self {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
            throw ProbeFailure.colorConversion
        }
        let width = image.width
        let height = image.height
        var pixels = [Float](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGBitmapInfo.floatComponents.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        try pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 32, bytesPerRow: width * 16,
                space: colorSpace, bitmapInfo: bitmapInfo
            ) else { throw ProbeFailure.colorConversion }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let left = Int(region.minX * Double(width))
        let top = Int(region.minY * Double(height))
        let right = min(width, Int(ceil(region.maxX * Double(width))))
        let bottom = min(height, Int(ceil(region.maxY * Double(height))))
        var luminances: [Float] = []
        var maximum: Float = 0
        var extended = 0
        for row in top..<bottom {
            for column in left..<right {
                let offset = (row * width + column) * 4
                let alpha = pixels[offset + 3]
                guard alpha > 0.99 else { continue }
                let red = pixels[offset] / alpha
                let green = pixels[offset + 1] / alpha
                let blue = pixels[offset + 2] / alpha
                guard red.isFinite, green.isFinite, blue.isFinite else { continue }
                let component = max(red, green, blue)
                maximum = max(maximum, component)
                if component > 1.05 { extended += 1 }
                luminances.append(0.2126 * red + 0.7152 * green + 0.0722 * blue)
            }
        }
        guard !luminances.isEmpty else { throw ProbeFailure.noPixels }
        luminances.sort()
        return Self(
            pixelCount: luminances.count,
            maximumComponent: maximum,
            meanLuminance: luminances.reduce(0) { $0 + Double($1) } / Double(luminances.count),
            medianLuminance: luminances[luminances.count / 2],
            extendedRangeFraction: Double(extended) / Double(luminances.count)
        )
    }
}

enum ProbeFailure: String, Error {
    case arguments = "usage: probe-hdr.sh PID [x y width height] [--canonical] [--assert-hdr|--assert-sdr]"
    case noWindow = "No visible window belongs to the specified process."
    case colorConversion = "Floating-point linear color conversion failed."
    case noPixels = "The selected region has no opaque finite pixels."
    case hdrMissing = "The selected video region has no measurable extended-range pixels."
    case sdrExtended = "The selected SDR region exceeds reference white."
    case selfTest = "The synthetic floating-point pixel verification failed."
}

struct DisplayMeasurement: Codable {
    let displayID: UInt32
    let currentHeadroom: Double
    let potentialHeadroom: Double
    let maximumHeadroom: Double
}

struct ProbeReport: Codable {
    let processID: Int32
    let windowID: UInt32
    let captureSpace: String
    let captureBitsPerComponent: Int
    let captureFloatComponents: Bool
    let capturePreset: String
    let displays: [DisplayMeasurement]
    let region: [Double]
    let pixels: PixelStatistics
}

@main
@MainActor
struct HDRPixelProbe {
    static func main() async {
        _ = NSApplication.shared
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            if arguments == ["--self-test"] {
                try selfTest()
                print("Floating-point pixel probe self-test passed.")
                return
            }
            guard let first = arguments.first, let pid = Int32(first), pid > 0 else {
                throw ProbeFailure.arguments
            }
            let flags = arguments.dropFirst().filter { $0.hasPrefix("--") }
            guard flags.allSatisfy({ ["--canonical", "--assert-hdr", "--assert-sdr"].contains($0) }),
                  Set(flags).count == flags.count,
                  flags.filter({ $0.hasPrefix("--assert-") }).count <= 1 else {
                throw ProbeFailure.arguments
            }
            let numbers = arguments.dropFirst().filter { !$0.hasPrefix("--") }
            let values = numbers.compactMap(Double.init)
            guard numbers.isEmpty || (numbers.count == 4 && values.count == 4),
                  values.allSatisfy(\.isFinite) else { throw ProbeFailure.arguments }
            let region = values.isEmpty
                ? CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
                : CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
            guard region.minX >= 0, region.minY >= 0,
                  region.maxX <= 1, region.maxY <= 1,
                  region.width > 0, region.height > 0 else { throw ProbeFailure.arguments }
            let content = try await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true
            )
            guard let window = content.windows
                .filter({ $0.owningApplication?.processID == pid && $0.windowLayer == 0 })
                .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            else { throw ProbeFailure.noWindow }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let canonical = flags.contains("--canonical")
            let configuration = SCStreamConfiguration(preset: canonical
                ? .captureHDRScreenshotCanonicalDisplay : .captureHDRScreenshotLocalDisplay)
            configuration.width = Int(filter.contentRect.width * Double(filter.pointPixelScale))
            configuration.height = Int(filter.contentRect.height * Double(filter.pointPixelScale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration
            )
            let statistics = try PixelStatistics.measure(image, region: region)
            let displays = NSScreen.screens.compactMap { screen -> DisplayMeasurement? in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    as? NSNumber,
                    let display = content.displays.first(where: { $0.displayID == number.uint32Value }),
                    display.frame.intersects(window.frame)
                else { return nil }
                return DisplayMeasurement(
                    displayID: display.displayID,
                    currentHeadroom: screen.maximumExtendedDynamicRangeColorComponentValue,
                    potentialHeadroom: screen.maximumPotentialExtendedDynamicRangeColorComponentValue,
                    maximumHeadroom: screen.maximumReferenceExtendedDynamicRangeColorComponentValue
                )
            }
            let report = ProbeReport(
                processID: pid, windowID: window.windowID,
                captureSpace: image.colorSpace?.name as String? ?? "unknown",
                captureBitsPerComponent: image.bitsPerComponent,
                captureFloatComponents: image.bitmapInfo.contains(.floatComponents),
                capturePreset: canonical ? "canonicalHDRDisplay" : "localDisplay",
                displays: displays,
                region: [region.minX, region.minY, region.width, region.height],
                pixels: statistics
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
            if arguments.contains("--assert-hdr") && statistics.extendedRangeFraction < 0.001 {
                throw ProbeFailure.hdrMissing
            }
            if arguments.contains("--assert-sdr") && statistics.maximumComponent > 1.05 {
                throw ProbeFailure.sdrExtended
            }
        } catch {
            let message = (error as? ProbeFailure)?.rawValue
                ?? "ScreenCaptureKit failed with code \((error as NSError).code)."
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }

    static func selfTest() throws {
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
            throw ProbeFailure.colorConversion
        }
        var pixels: [Float] = [0.5, 0.5, 0.5, 1, 2, 2, 2, 1]
        let image = try pixels.withUnsafeMutableBytes { bytes -> CGImage in
            guard let context = CGContext(
                data: bytes.baseAddress, width: 2, height: 1,
                bitsPerComponent: 32, bytesPerRow: 32, space: space,
                bitmapInfo: CGBitmapInfo.floatComponents.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue
                    | CGImageAlphaInfo.premultipliedLast.rawValue
            ), let image = context.makeImage() else { throw ProbeFailure.colorConversion }
            return image
        }
        let statistics = try PixelStatistics.measure(
            image, region: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        guard abs(statistics.maximumComponent - 2) < 0.01,
              abs(statistics.meanLuminance - 1.25) < 0.01,
              statistics.extendedRangeFraction == 0.5 else { throw ProbeFailure.selfTest }
    }
}
