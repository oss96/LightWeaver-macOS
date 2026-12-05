import Testing

@testable import MpvCore

@Suite("libmpv linkage")
struct MpvLibraryTests {
    /// The dylib smoke test. If `Libmpv.framework` failed to embed, resolve, or sign, this
    /// is where it surfaces — before any playback code exists to blame.
    @Test("Linked libmpv reports a usable client API version")
    func clientAPIVersionIsUsable() {
        let version = MpvLibrary.clientAPIVersion

        // mpv 0.41 ships MPV_CLIENT_API_VERSION 2.5. Anything below major 2 predates the
        // render API that the OpenGL fallback path (D2) depends on.
        #expect(version.major >= 2)
        #expect(MpvLibrary.clientAPIVersionDescription == "\(version.major).\(version.minor)")
    }
}

/// What the *vendored* libmpv can actually do, as opposed to what mpv can do in general.
///
/// These exist because a spike that linked Homebrew mpv proved a capability the shipping
/// dylib does not have, and nothing caught the difference until the code path ran.
@Suite("Vendored libmpv capabilities")
struct VendoredLibmpvCapabilityTests {
    private func acceptsGPUAPI(_ value: String) throws -> Bool {
        let client = try MpvClient.create()
        defer { client.terminateDestroy() }
        do {
            try client.setOptionString(name: "gpu-api", value: value)
            return true
        } catch {
            return false
        }
    }

    @Test("Vulkan is available — the primary path depends on it")
    func vulkanIsAvailable() throws {
        #expect(try acceptsGPUAPI("vulkan"))
        #expect(try acceptsGPUAPI("auto"))
    }

    @Test("OpenGL is not available, so the render-API fallback cannot use it")
    func openGLIsNotAvailable() throws {
        // MoltenVK-only build: macOS OpenGL is deprecated and MPVKit does not compile the
        // backend. This is the constraint that makes D2's fallback inoperable as specified.
        #expect(try !acceptsGPUAPI("opengl"))
    }

    @Test("vo=libmpv is available, so a host-driven render path is still possible")
    func renderAPIVideoOutputIsAvailable() throws {
        let client = try MpvClient.create()
        defer { client.terminateDestroy() }
        // The escape route if D2's fallback is respecified: presentation in the host's hands,
        // over Vulkan rather than OpenGL.
        try client.setOptionString(name: "vo", value: "libmpv")
        try client.setOptionString(name: "gpu-api", value: "vulkan")
        try client.initialize()
    }
}
