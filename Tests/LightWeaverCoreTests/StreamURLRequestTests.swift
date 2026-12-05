import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Stream URL request")
struct StreamURLRequestTests {
    @Test("Absolute http and https addresses are accepted with surrounding whitespace trimmed")
    func acceptsAbsoluteHTTP() throws {
        let https = try StreamURLRequest(parsing: "  https://cdn.example.com/media/clip.mkv\n")
        #expect(https.url.absoluteString == "https://cdn.example.com/media/clip.mkv")

        let http = try StreamURLRequest(parsing: "HTTP://cdn.example.com:8080/live.m3u8")
        #expect(http.url.host == "cdn.example.com")
        #expect(http.url.port == 8080)
    }

    @Test("Empty input is its own error so the page can prompt for a URL")
    func rejectsEmpty() {
        #expect(throws: StreamURLValidationError.empty) {
            try StreamURLRequest(parsing: "   ")
        }
    }

    @Test("Anything that is not an absolute http(s) URL is rejected", arguments: [
        "cdn.example.com/clip.mkv",
        "/Volumes/Media/clip.mkv",
        "file:///Volumes/Media/clip.mkv",
        "ftp://cdn.example.com/clip.mkv",
        "rtsp://cdn.example.com/stream",
        "https://",
        "https:///path-without-host",
        "not a url at all",
    ])
    func rejectsNonHTTP(text: String) {
        #expect(throws: StreamURLValidationError.notAbsoluteHTTPURL) {
            try StreamURLRequest(parsing: text)
        }
    }

    @Test("The display name is host and path only")
    func displayNameIsHostAndPath() throws {
        let request = try StreamURLRequest(
            parsing: "https://user:secret@cdn.example.com:8443/media/clip.mkv?token=abc#t=30"
        )
        #expect(request.displayName == "cdn.example.com/media/clip.mkv")
        #expect(!request.displayName.contains("user"))
        #expect(!request.displayName.contains("secret"))
        #expect(!request.displayName.contains("token"))
        #expect(!request.displayName.contains("abc"))
        #expect(!request.displayName.contains("t=30"))
        #expect(!request.displayName.contains("8443"))
    }

    @Test("The played URL keeps every part the server needs")
    func urlKeepsCredentialsAndQuery() throws {
        let request = try StreamURLRequest(
            parsing: "https://user:secret@cdn.example.com/media/clip.mkv?token=abc#t=30"
        )
        #expect(request.url.user == "user")
        #expect(request.url.password == "secret")
        #expect(request.url.query == "token=abc")
        #expect(request.url.fragment == "t=30")
    }

    @Test("A bare host or a root path shows the host alone")
    func displayNameForRoot() throws {
        let bare = try StreamURLRequest(parsing: "https://cdn.example.com")
        let root = try StreamURLRequest(parsing: "https://cdn.example.com/")
        #expect(bare.displayName == "cdn.example.com")
        #expect(root.displayName == "cdn.example.com")
        #expect(
            try StreamURLRequest(parsing: "https://cdn.example.com/media/").displayName
                == "cdn.example.com/media"
        )
    }
}
