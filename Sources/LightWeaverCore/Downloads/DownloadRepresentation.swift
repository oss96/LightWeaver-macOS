import Foundation

enum DownloadRepresentation {
    static func strongEntityTag(_ value: String?) -> String? {
        guard let value, value.count >= 2, value.first == "\"", value.last == "\"",
              value.dropFirst().dropLast().utf8.allSatisfy({ byte in
                  byte == 0x21 || (0x23...0x7E).contains(byte) || byte >= 0x80
              })
        else { return nil }
        return value
    }
}
