import Foundation

/// Redacts known credential patterns and home-directory usernames from diagnostic text.
/// Media names, server addresses, and the remainder of file paths remain intact.
public enum LogRedactor: Sendable {
    private static func compileRegex(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [])
        } catch {
            preconditionFailure("Failed to compile regex '\(pattern)': \(error)")
        }
    }

    private static let tokenRegexes: [NSRegularExpression] = [
        // Query parameters: api_key=..., token=..., AccessToken=...
        compileRegex(
            #"(?i)(api[_-]?key|access[_-]?token|auth[_-]?token|token|password|pwd)=([^\s&"'>]+)"#
        ),
        // Headers: X-Emby-Token: ..., X-MediaBrowser-Token: ...
        compileRegex(
            #"(?i)(x-emby-token|x-mediabrowser-token)\s*[:=]\s*["']?([^\s,"'>]+)["']?"#
        ),
        // Authorization header with MediaBrowser Token="..."
        compileRegex(
            #"(?i)(Token\s*=\s*["'])([^"']+)(["'])"#
        ),
        // Authorization header with Bearer <token>
        compileRegex(
            #"(?i)(bearer\s+)([a-zA-Z0-9_~+./-]+=*)"#
        ),
        // JSON property patterns: "AccessToken": "...", "Token": "...", "Password": "..."
        compileRegex(
            #"(?i)("(?:AccessToken|Token|Password|ApiKey|api_key|access_token)")"#
                + #"\s*:\s*"((?:\\.|[^"\\])*)""#
        ),
        // Jellyfin User ID / UserId query or path segment
        compileRegex(
            #"(?i)(UserId=)([a-f0-9]{20,})"#
        ),
    ]

    private static let urlUserInfoRegex: NSRegularExpression = {
        compileRegex(#"(?i)(https?://)([^/\s@"'<>]+)@"#)
    }()

    private static let macUserPathRegex: NSRegularExpression = {
        compileRegex(#"/Users/([^/\s"'>]+)"#)
    }()

    private static let windowsUserPathRegex: NSRegularExpression = {
        compileRegex(#"(?i)([A-Z]:\\Users\\)([^\s\\"'><]+)"#)
    }()

    /// Redacts recognized credentials and usernames from `input`.
    public static func redact(_ input: String) -> String {
        guard !input.isEmpty else { return input }

        var result = input

        // 1. Redact query parameters & credentials (api_key=..., token=..., password=...)
        result = tokenRegexes[0].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1=[REDACTED]"
        )

        // 2. Redact X-Emby-Token and X-MediaBrowser-Token
        result = tokenRegexes[1].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1=[REDACTED]"
        )

        // 3. Redact Authorization MediaBrowser Token="..."
        result = tokenRegexes[2].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1[REDACTED]$3"
        )

        // 4. Redact Authorization Bearer <token>
        result = tokenRegexes[3].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1[REDACTED]"
        )

        // 5. Redact JSON fields: "AccessToken": "..." -> "AccessToken": "[REDACTED]"
        result = tokenRegexes[4].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: #"$1: "[REDACTED]""#
        )

        // 6. Redact UserId query: UserId=123... -> UserId=[REDACTED]
        result = tokenRegexes[5].stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1[REDACTED]"
        )

        result = urlUserInfoRegex.stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1[REDACTED]@"
        )

        // 7. Redact macOS username in paths: /Users/username/... -> /Users/[REDACTED]/...
        result = macUserPathRegex.stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "/Users/[REDACTED]"
        )

        // 8. Redact Windows username in paths: C:\Users\username\... -> C:\Users\[REDACTED]\...
        result = windowsUserPathRegex.stringByReplacingMatches(
            in: result,
            options: [],
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: "$1[REDACTED]"
        )

        return result
    }
}
