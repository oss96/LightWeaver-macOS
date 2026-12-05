import Foundation

public enum VideoBufferPreset: String, CaseIterable, Sendable {
    case recommended
    case lessMemory
    case moreReadAhead
    case custom

    public var title: String {
        switch self {
        case .recommended: "Recommended"
        case .lessMemory: "Less memory"
        case .moreReadAhead: "More read-ahead"
        case .custom: "Custom"
        }
    }

    public var mebibytes: Int? {
        switch self {
        case .recommended: 128
        case .lessMemory: 32
        case .moreReadAhead: 512
        case .custom: nil
        }
    }
}

public enum VideoBuffer {
    public static let defaultMiB = 128
    public static let allowedMiB = 32...1024

    public static func normalize(_ value: Int) -> Int {
        min(allowedMiB.upperBound, max(allowedMiB.lowerBound, value))
    }

    public static func bytes(for mebibytes: Int) -> Int64 {
        Int64(normalize(mebibytes)) * 1_048_576
    }

    public static func customMiB(from text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(text), allowedMiB.contains(value) else { return nil }
        return value
    }

    public static func preset(for mebibytes: Int) -> VideoBufferPreset {
        VideoBufferPreset.allCases.first { $0.mebibytes == mebibytes } ?? .custom
    }
}
