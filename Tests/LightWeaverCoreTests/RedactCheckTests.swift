import Foundation
import Testing

@testable import LightWeaverCore

/// Redaction regression test suite matching the Windows RedactCheck tool.
///
/// Asserts both directions:
/// 1. Secrets vanish (API keys, session tokens, passwords, bearer headers, Emby headers)
/// 2. Diagnostic information survives intact (codecs, bitrates, URLs without secrets)
@Suite("RedactCheck — redaction regression gate")
struct RedactCheckTests {

    // MARK: - Secrets Vanish (Direction 1)

    @Test("Query parameters with various casing and separator styles are redacted")
    func queryParameterVariantsVanish() {
        let cases = [
            ("api_key=4a3b2c1d0e9f8a7b6c5d4e3f2a1b0c9d", "api_key=[REDACTED]"),
            ("apiKey=SecretToken12345", "apiKey=[REDACTED]"),
            ("api-key=another_secret_key", "api-key=[REDACTED]"),
            ("access_token=eyJhY2Nlc3NfdG9rZW4iOiJleGFtcGxlIn0", "access_token=[REDACTED]"),
            ("accessToken=jwt.token.here", "accessToken=[REDACTED]"),
            ("auth_token=auth123456789", "auth_token=[REDACTED]"),
            ("token=raw_token_xyz987", "token=[REDACTED]"),
            ("password=SuperSecretPassword!#1", "password=[REDACTED]"),
            ("pwd=shortpw", "pwd=[REDACTED]"),
            ("UserId=a1b2c3d4e5f60718293a4b5c6d7e8f90", "UserId=[REDACTED]"),
        ]

        for (input, expectedSubstring) in cases {
            let logLine = "2026-09-03 12:00:00 [HTTP] GET https://jellyfin.local/Items/100?\(input)&format=mp4"
            let redacted = LogRedactor.redact(logLine)
            if let secret = input.split(separator: "=").last {
                #expect(!redacted.contains(secret))
            }
            #expect(redacted.contains(expectedSubstring))
        }
    }

    @Test("Header values containing tokens and credentials vanish")
    func headersVanish() {
        let embyHeader = "X-Emby-Token: 0123456789abcdef0123456789abcdef"
        let mediaBrowserHeader = "X-MediaBrowser-Token: fedcba9876543210fedcba9876543210"
        let bearerHeader = "Authorization: Bearer my_jwt_oauth_bearer_token"
        let mediaBrowserAuth = """
        Authorization: MediaBrowser Client="LightWeaver", DeviceId="D1", Token="secret_token_123"
        """

        let redactedEmby = LogRedactor.redact(embyHeader)
        #expect(!redactedEmby.contains("0123456789abcdef0123456789abcdef"))
        #expect(redactedEmby.contains("X-Emby-Token=[REDACTED]"))

        let redactedMb = LogRedactor.redact(mediaBrowserHeader)
        #expect(!redactedMb.contains("fedcba9876543210fedcba9876543210"))
        #expect(redactedMb.contains("X-MediaBrowser-Token=[REDACTED]"))

        let redactedBearer = LogRedactor.redact(bearerHeader)
        #expect(!redactedBearer.contains("my_jwt_oauth_bearer_token"))
        #expect(redactedBearer.contains("Authorization: Bearer [REDACTED]"))

        let redactedAuth = LogRedactor.redact(mediaBrowserAuth)
        #expect(!redactedAuth.contains("secret_token_123"))
        #expect(redactedAuth.contains(#"Token="[REDACTED]""#))
    }

    @Test("JSON credential fields vanish")
    func jsonFieldsVanish() {
        let jsonPayload = """
        {
            "AccessToken": "raw_access_token_value_456",
            "ServerId": "srv-123",
            "Token": "session_token_xyz",
            "Password": "SuperSecretUserPassword",
            "ApiKey": "omdb_api_key_secret_888"
        }
        """
        let redacted = LogRedactor.redact(jsonPayload)

        #expect(!redacted.contains("raw_access_token_value_456"))
        #expect(!redacted.contains("session_token_xyz"))
        #expect(!redacted.contains("SuperSecretUserPassword"))
        #expect(!redacted.contains("omdb_api_key_secret_888"))
        #expect(redacted.contains(#""AccessToken": "[REDACTED]""#))
        #expect(redacted.contains(#""Token": "[REDACTED]""#))
        #expect(redacted.contains(#""Password": "[REDACTED]""#))
        #expect(redacted.contains(#""ApiKey": "[REDACTED]""#))
        #expect(redacted.contains(#""ServerId": "srv-123""#))
    }

    @Test("User profile directories vanish on macOS and Windows path formats")
    func userDirectoriesVanish() {
        let macLog = "Opening file: /Users/johndoe/Movies/LightWeaver/trailer.mkv"
        let redactedMac = LogRedactor.redact(macLog)
        #expect(!redactedMac.contains("johndoe"))
        #expect(redactedMac.contains("/Users/[REDACTED]/Movies/LightWeaver/trailer.mkv"))

        let winLog = #"Failed reading cache at C:\Users\AliceSmith\AppData\Local\index.json"#
        let redactedWin = LogRedactor.redact(winLog)
        #expect(!redactedWin.contains("AliceSmith"))
        #expect(redactedWin.contains(#"C:\Users\[REDACTED]\AppData\Local\index.json"#))
    }

    // MARK: - Diagnostics Survive (Direction 2)

    @Test("Video, audio, HDR, and mpv properties survive unaltered")
    func technicalDiagnosticsSurvive() {
        let diagnostics = [
            "Initializing mpv vo=gpu-next gpu-context=moltenvk hwdec=videotoolbox",
            "Video stream: 3840x2160 @ 23.976 fps, codec hevc, bitrate 24500000 bps",
            "HDR metadata: primaries=bt.2020, transfer=smpte2084, matrix=bt2020nc, sig-peak=4.93",
            "Audio stream: 6 channels, codec flac, sample_rate 48000 Hz, audio-channels=auto",
            "Dynamic audio normalization filter enabled: dynaudnorm=f=150:g=15",
            "EDR headroom measured 11.43x, wantsExtendedDynamicRangeContent = true",
            "Playback session reported: sessionID=b8d7f2a1, sourceID=ms-999, transcode=false",
            "HTTP Response 206 Partial Content: bytes 0-1048575/52428800",
            "HTTP Response 200 OK: Content-Type application/json",
            "Cache hit for key sha256_e3b0c44298fc1c149afbf4c8996fb924",
            "Dropped frames: 0, presentation errors: 0, dropped audio packets: 0",
        ]

        for line in diagnostics {
            let redacted = LogRedactor.redact(line)
            #expect(redacted == line, "Line should not be altered: \(line)")
        }
    }
}
