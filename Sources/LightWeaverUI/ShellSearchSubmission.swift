import LightWeaverCore

public enum ShellSearchSubmission: Hashable, Sendable {
    case search(query: String)
    case stream(StreamURLRequest)

    public init(text: String) {
        if let request = try? StreamURLRequest(parsing: text) {
            self = .stream(request)
        } else {
            self = .search(query: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
