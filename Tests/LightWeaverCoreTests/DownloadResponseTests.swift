import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Download response integrity")
struct DownloadResponseTests {
    private func response(_ status: Int, range: String) throws -> HTTPURLResponse {
        let url = try #require(URL(string: "https://example.invalid/video"))
        return try #require(HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Range": range]
        ))
    }

    @Test("416 only completes a partial file matching the server's exact length")
    func rangeNotSatisfiable() throws {
        #expect(try DownloadResponse.validate(response(416, range: "bytes */10"), offset: 10))
        for range in ["", "bytes */9", "bytes */11", "bytes */*"] {
            #expect(throws: URLError.self) {
                try DownloadResponse.validate(response(416, range: range), offset: 10)
            }
        }
    }

    @Test("206 requires the requested offset and consistent bounds")
    func partialResponse() throws {
        #expect(try !DownloadResponse.validate(response(206, range: "bytes 10-19/20"), offset: 10))
        for range in ["", "bytes 0-19/20", "bytes 10-9/20", "bytes 10-20/20"] {
            #expect(throws: URLError.self) {
                try DownloadResponse.validate(response(206, range: range), offset: 10)
            }
        }
    }
}
