import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Diagnostic log store")
struct DiagnosticLogStoreTests {
    @Test("Logging appends entries up to max capacity and drops oldest")
    func ringBufferCapacity() {
        let store = DiagnosticLogStore(maxCapacity: 5)
        for index in 1...10 {
            store.log("Message \(index)", level: .info, category: "Test")
        }

        #expect(store.count == 5)
        let entries = store.entries()
        #expect(entries.count == 5)
        #expect(entries.first?.message == "Message 6")
        #expect(entries.last?.message == "Message 10")
    }

    @Test("Filtering by minimum level respects severity hierarchy")
    func levelFiltering() {
        let store = DiagnosticLogStore(maxCapacity: 10)
        store.recording = .verbose
        store.log("Debug trace", level: .debug, category: "Mpv")
        store.log("Info normal", level: .info, category: "App")
        store.log("Warning alert", level: .warning, category: "Network")
        store.log("Fatal failure", level: .error, category: "Audio")

        let all = store.entries()
        #expect(all.count == 4)

        let infoAndAbove = store.entries(minimumLevel: .info)
        #expect(infoAndAbove.count == 3)
        #expect(!infoAndAbove.contains { $0.level == .debug })

        let warnAndAbove = store.entries(minimumLevel: .warning)
        #expect(warnAndAbove.count == 2)
        #expect(warnAndAbove.map(\.level) == [.warning, .error])

        let errorOnly = store.entries(minimumLevel: .error)
        #expect(errorOnly.count == 1)
        #expect(errorOnly.first?.message == "Fatal failure")
    }

    @Test("Searching by text matches message or category")
    func textSearch() {
        let store = DiagnosticLogStore(maxCapacity: 10)
        store.log("Connecting to server", level: .info, category: "Jellyfin")
        store.log("Shader compiled", level: .info, category: "MoltenVK")
        store.log("User disconnected", level: .warning, category: "Auth")

        let jellyfinMatches = store.entries(searchText: "jellyfin")
        #expect(jellyfinMatches.count == 1)
        #expect(jellyfinMatches.first?.category == "Jellyfin")

        let compileMatches = store.entries(searchText: "compile")
        #expect(compileMatches.count == 1)
        #expect(compileMatches.first?.message == "Shader compiled")

        let emptyMatches = store.entries(searchText: "nonexistent")
        #expect(emptyMatches.isEmpty)
    }

    @Test("Clear empties the store")
    func clearingStore() {
        let store = DiagnosticLogStore(maxCapacity: 10)
        store.log("Msg 1", level: .info, category: "General")
        #expect(store.count == 1)

        store.clear()
        #expect(store.isEmpty)
        #expect(store.entries().isEmpty)
    }

    @Test("Export redacted text produces formatted output with credentials removed")
    func exportRedactedText() {
        let store = DiagnosticLogStore(maxCapacity: 10)
        store.log(
            "Authenticated session with token=secret_token_abc and /Users/admin/LightWeaver",
            level: .info,
            category: "Auth"
        )

        let exported = store.exportRedactedText()
        #expect(exported.contains("# LightWeaver Diagnostic Log Export"))
        #expect(exported.contains(
            "# Redacts recognized credentials, auth tokens, and home-directory usernames"
        ))
        #expect(!exported.contains("secret_token_abc"))
        #expect(!exported.contains("admin"))
        #expect(exported.contains("token=[REDACTED]"))
        #expect(exported.contains("/Users/[REDACTED]/LightWeaver"))
        #expect(!exported.contains("local paths)"))
    }
}
