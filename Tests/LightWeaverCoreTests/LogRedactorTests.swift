import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Log redaction engine")
struct LogRedactorTests {
    @Test("Query parameters with API keys, tokens, and passwords are redacted")
    func queryParameterRedaction() {
        let raw = "GET https://jellyfin.local:8096/Items/42/PlaybackInfo"
            + "?api_key=secret_api_key_123"
            + "&UserId=abcdef01234567890123456789&password=mypassword HTTP/1.1"
        let redacted = LogRedactor.redact(raw)

        #expect(!redacted.contains("secret_api_key_123"))
        #expect(!redacted.contains("mypassword"))
        #expect(!redacted.contains("abcdef01234567890123456789"))
        #expect(redacted.contains("api_key=[REDACTED]"))
        #expect(redacted.contains("password=[REDACTED]"))
        #expect(redacted.contains("UserId=[REDACTED]"))
        #expect(redacted.contains("https://jellyfin.local:8096/Items/42/PlaybackInfo?"))
    }

    @Test(
        "Both token query spellings are redacted",
        arguments: ["ApiKey", "api_key"]
    )
    func tokenQuerySpellingsAreRedacted(name: String) {
        let raw = "Copied http://media.lan:8096/Videos/item1/stream?static=true&\(name)=tok3n"
        let redacted = LogRedactor.redact(raw)

        #expect(!redacted.contains("tok3n"))
        #expect(redacted.contains("\(name)=[REDACTED]"))
    }

    @Test("Credentials embedded in a URL authority are redacted")
    func urlUserInfoRedaction() {
        let raw = "loadFile requested: "
            + "https://viewer:s3cret@cdn.example.com/media/clip.mkv?sig=abc"
        let redacted = LogRedactor.redact(raw)

        #expect(!redacted.contains("viewer"))
        #expect(!redacted.contains("s3cret"))
        #expect(redacted.contains("https://[REDACTED]@cdn.example.com/media/clip.mkv"))
        let plain = "https://cdn.example.com/clip.mkv"
        #expect(LogRedactor.redact(plain) == plain)
    }

    @Test("X-Emby-Token and X-MediaBrowser-Token headers are redacted")
    func embyHeaderRedaction() {
        let raw1 = "X-Emby-Token: 9876543210abcdef"
        let raw2 = "X-MediaBrowser-Token: fedcba0123456789"

        let redacted1 = LogRedactor.redact(raw1)
        let redacted2 = LogRedactor.redact(raw2)

        #expect(!redacted1.contains("9876543210abcdef"))
        #expect(redacted1.contains("X-Emby-Token=[REDACTED]"))

        #expect(!redacted2.contains("fedcba0123456789"))
        #expect(redacted2.contains("X-MediaBrowser-Token=[REDACTED]"))
    }

    @Test("Authorization header MediaBrowser Token is redacted")
    func authHeaderRedaction() {
        let raw = #"Authorization: MediaBrowser Client="LightWeaver", Device="MacBookPro", "#
            + #"DeviceId="UUID-1234", Version="0.1.0", Token="session_secret_tok""#
        let redacted = LogRedactor.redact(raw)

        #expect(!redacted.contains("session_secret_tok"))
        #expect(redacted.contains(#"Token="[REDACTED]""#))
        #expect(redacted.contains(#"Client="LightWeaver""#))
        #expect(redacted.contains(#"DeviceId="UUID-1234""#))
    }

    @Test("Local macOS user directories in paths are redacted while file names survive")
    func localUserDirectoryRedaction() {
        let raw = "Loading local file from /Users/johndoe/Library/Caches/LightWeaver/trailer.mp4"
        let redacted = LogRedactor.redact(raw)

        #expect(!redacted.contains("johndoe"))
        #expect(redacted.contains("/Users/[REDACTED]/Library/Caches/LightWeaver/trailer.mp4"))
    }

    @Test("Safe diagnostics, error codes, and technical properties survive unaltered")
    func safeDiagnosticsSurvive() {
        let raw = "[2026-09-03 14:00:00] [INFO] [Player] "
            + "Target peak 1000 nits, colorspace bt2020nc, status 200 OK"
        let redacted = LogRedactor.redact(raw)

        #expect(redacted == raw)
    }
}
