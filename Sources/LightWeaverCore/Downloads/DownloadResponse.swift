import Foundation

enum DownloadResponse {
    static func ensureParentDirectoryExists(for path: String) throws {
        let fileManager = FileManager()
        let parentDir = URL(fileURLWithPath: path).deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
    }

    static func totalBytes(
        http: HTTPURLResponse,
        existingOffset: Int64,
        isPartial: Bool
    ) -> Int64 {
        if isPartial, let contentRange = http.value(forHTTPHeaderField: "Content-Range") {
            if let totalStr = contentRange.split(separator: "/").last,
               let total = Int64(totalStr) {
                return total
            }
        }
        if let contentLengthStr = http.value(forHTTPHeaderField: "Content-Length"),
           let length = Int64(contentLengthStr) {
            return isPartial ? (existingOffset + length) : length
        }
        return 0
    }

    static func validate(_ response: HTTPURLResponse, offset: Int64) throws -> Bool {
        if response.statusCode == 200 { return false }
        let range = response.value(forHTTPHeaderField: "Content-Range") ?? ""
        if response.statusCode == 416, offset > 0, range == "bytes */\(offset)" {
            return true
        }
        if response.statusCode == 206 {
            let parts = range.split(separator: " ")
            if parts.count == 2, parts[0] == "bytes" {
                let boundsAndTotal = parts[1].split(separator: "/")
                if boundsAndTotal.count == 2 {
                    let bounds = boundsAndTotal[0].split(separator: "-")
                    if bounds.count == 2, let start = Int64(bounds[0]),
                       let end = Int64(bounds[1]), let total = Int64(boundsAndTotal[1]),
                       start == offset, end >= start, end < total {
                        return false
                    }
                }
            }
        }
        throw URLError(.badServerResponse)
    }
}
