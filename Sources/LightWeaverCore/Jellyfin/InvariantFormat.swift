import Foundation

/// Locale-independent number and byte formatting for user-visible strings.
///
/// The invariant these exist to hold: a decimal the user reads must not follow the OS
/// locale. A German system renders `7.5` as `7,5` through any localized formatter, and the
/// Windows client's media-info panel and download picker both pin the invariant culture for
/// exactly that reason. `String(format:)` with no locale argument is already non-localized,
/// so these helpers only add the trailing-zero trimming that C#'s `0.#` patterns do.
enum InvariantFormat {
    /// Fixed decimals, zeros kept — C# `0.00`.
    static func fixed(_ value: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", value)
    }

    /// Up to `digits` decimals, trailing zeros dropped — C# `0.#`, `0.##`, `0.###`.
    static func upTo(_ value: Double, _ digits: Int) -> String {
        var text = String(format: "%.\(digits)f", value)
        guard text.contains(".") else { return text }
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    /// Binary-prefix byte size, matching the Windows download picker's labels exactly so a
    /// size quoted in one client is recognisable in the other. Negative sizes render empty:
    /// the server sends no size at all for some sources, and an unknown size is better shown
    /// as nothing than as `-1 B`.
    static func bytes(_ bytes: Int) -> String {
        let kb = 1024.0
        let mb = kb * 1024
        let gb = mb * 1024
        switch bytes {
        case ..<0:
            return ""
        case ..<1024:
            return "\(bytes) B"
        case ..<(1024 * 1024):
            return "\(upTo(Double(bytes) / kb, 1)) KB"
        case ..<(1024 * 1024 * 1024):
            return "\(upTo(Double(bytes) / mb, 1)) MB"
        default:
            return "\(upTo(Double(bytes) / gb, 2)) GB"
        }
    }
}
