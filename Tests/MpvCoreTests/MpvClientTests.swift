import Testing
@testable import MpvCore

@Suite("MpvClient core tests")
struct MpvClientTests {
    @Test("MpvClient creates and initializes cleanly")
    func createAndInitialize() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        let idle = client.getPropertyFlag(name: "idle-active")
        #expect(idle)

        client.terminateDestroy()
    }

    @Test("MpvClient sets and reads properties")
    func propertiesGetSet() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        try client.setPropertyDouble(name: "volume", value: 75.0)
        let vol = client.getPropertyDouble(name: "volume")
        #expect(vol != nil)
        if let vol {
            #expect(abs(vol - 75.0) < 0.01)
        }

        try client.setPropertyFlag(name: "pause", value: true)
        let pause = client.getPropertyFlag(name: "pause")
        #expect(pause == true)

        client.terminateDestroy()
    }

    @Test("MpvClient observes property changes")
    func observeProperty() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        try client.observeProperty(id: 42, name: "volume", format: .double)
        try client.setPropertyDouble(name: "volume", value: 50.0)

        var received = false
        for _ in 0..<10 {
            let event = client.waitEvent(timeout: 0.1)
            if case let .propertyChange(change) = event.payload {
                if change.id == 42 && change.name == "volume" {
                    received = true
                    break
                }
            }
        }
        #expect(received)

        client.terminateDestroy()
    }
}
