import AppKit
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Player embedding configuration")
struct PlayerEmbeddingTests {
    @Test("Embedded mpv initializes with its script loaders disabled")
    func noBuiltinScripts() throws {
        let client = try MpvClient.create()
        defer { client.terminateDestroy() }
        for option in PlayerEmbeddingOptions.options(for: .gpuNextMoltenVK).options {
            if ["vo", "gpu-api", "gpu-context"].contains(option.name) { continue }
            try client.setOptionString(name: option.name, value: option.value)
        }
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let loaders = [
            "osc", "ytdl", "load-scripts", "load-stats-overlay", "load-console",
            "load-auto-profiles", "load-select", "load-positioning", "load-commands",
            "load-context-menu",
        ]
        for loader in loaders {
            #expect(client.getPropertyString(name: "options/\(loader)") == "no")
        }
    }

    @Test("The ladder starts on the embedding context and degrades within Vulkan")
    func attemptOrderIsTheLadder() {
        // Order is the decision, not a preference: the first rung is the only one verified on
        // screen, and each step down trades a capability rather than the display path.
        #expect(
            PlayerEmbeddingMode.attemptOrder == [.gpuNextMoltenVK, .gpuNextAuto, .gpuVulkan]
        )
        #expect(PlayerEmbeddingMode.attemptOrder.count == PlayerEmbeddingMode.allCases.count)
    }

    @Test("Every rung reaches EDR, because every rung is Vulkan")
    func everyRungSupportsEDR() {
        // D2's original fallback was SDR-only by design. This ladder degrades less: the
        // capability that is actually lost lower down is libplacebo's newer passes.
        for mode in PlayerEmbeddingMode.allCases {
            #expect(mode.supportsExtendedDynamicRange, "\(mode) must keep HDR")
        }
        #expect(PlayerEmbeddingMode.gpuNextMoltenVK.supportsLibplaceboPasses)
        #expect(PlayerEmbeddingMode.gpuNextAuto.supportsLibplaceboPasses)
        #expect(!PlayerEmbeddingMode.gpuVulkan.supportsLibplaceboPasses)
    }

    @Test("The gpu-next path selects gpu-next over Vulkan, on the embedding context")
    func gpuNextOptionsSelectVulkan() {
        let options = PlayerEmbeddingOptions.options(for: .gpuNextMoltenVK).options
        #expect(options.contains { $0 == ("vo", "gpu-next") })
        #expect(options.contains { $0 == ("gpu-api", "vulkan") })
        // `moltenvk` attaches to the CAMetalLayer passed as --wid. `macvk` does not: measured,
        // mpv then opens its own window and presents there, leaving the app's window empty.
        #expect(options.contains { $0 == ("gpu-context", "moltenvk") })
        #expect(!options.contains { $0 == ("gpu-context", "macvk") })
    }

    @Test("Every rung is Vulkan, and none asks for a backend the dylib lacks")
    func everyRungIsVulkan() {
        for mode in PlayerEmbeddingMode.allCases {
            let options = PlayerEmbeddingOptions.options(for: mode).options
            #expect(options.contains { $0 == ("gpu-api", "vulkan") }, "\(mode)")
            // The vendored libmpv offers only `auto,vulkan`; asking for anything else is
            // rejected at set-option time and the rung cannot start at all.
            #expect(!options.contains { $0.name == "gpu-api" && $0.value != "vulkan" })
        }
    }

    @Test("The lower rungs pick their own context and the older pipeline")
    func lowerRungsDegradeWithinVulkan() {
        let auto = PlayerEmbeddingOptions.options(for: .gpuNextAuto).options
        #expect(auto.contains { $0 == ("vo", "gpu-next") })
        #expect(auto.contains { $0 == ("gpu-context", "auto") })

        let older = PlayerEmbeddingOptions.options(for: .gpuVulkan).options
        #expect(older.contains { $0 == ("vo", "gpu") })
    }

    @Test("Both paths suppress mpv's own OSC, config, and key bindings")
    func bothPathsSuppressMpvChrome() {
        for mode in PlayerEmbeddingMode.allCases {
            let options = PlayerEmbeddingOptions.options(for: mode).options
            #expect(options.contains { $0 == ("osc", "no") }, "\(mode) must not draw mpv's OSC")
            #expect(options.contains { $0 == ("config", "no") }, "\(mode) must ignore user config")
            #expect(
                options.contains { $0 == ("input-default-bindings", "no") },
                "\(mode) must not bind keys behind the SwiftUI OSD"
            )
            #expect(
                options.contains { $0 == ("input-vo-keyboard", "no") },
                "\(mode) must not take keyboard input from VO"
            )
        }
    }

    @Test("Both paths include volume-max 200, keep-open yes, and subtitle letterbox margins")
    func bothPathsIncludeSharedVolumeAndSubtitleMargins() {
        for mode in PlayerEmbeddingMode.allCases {
            let options = PlayerEmbeddingOptions.options(for: mode).options
            #expect(options.contains { $0 == ("volume-max", "200") })
            #expect(options.contains { $0 == ("keep-open", "yes") })
            #expect(options.contains { $0 == ("sub-use-margins", "yes") })
            #expect(options.contains { $0 == ("sub-ass-force-margins", "yes") })
        }
    }

    @Test("Every rung requests the AO's real channel layout rather than the safe subset")
    func everyRungRequestsFullChannelLayout() {
        // D7 is a default, not a preference: no setting gates it, so it holds for every rung
        // and for every AppSettings value.
        for mode in PlayerEmbeddingMode.allCases {
            let options = PlayerEmbeddingOptions.options(for: mode).options
            #expect(options.contains { $0 == ("audio-channels", "auto") }, "\(mode)")
            #expect(
                !options.contains { $0.name == "audio-channels" && $0.value != "auto" },
                "\(mode)"
            )
        }
    }

    @Test("Settings options wire hardware decoding and subtitle scale on every rung")
    func settingsOptionsWiring() {
        var settings = AppSettings()
        settings.hardwareDecoding = false
        settings.subtitleScale = 1.5

        // Path-independent settings reach every rung. The path-*dependent* one — inverse tone
        // mapping, a libplacebo pass — is covered separately.
        for mode in PlayerEmbeddingMode.allCases {
            let opts = PlayerEmbeddingOptions.options(for: mode, settings: settings).options
            #expect(opts.contains { $0 == ("hwdec", "no") }, "\(mode)")
            #expect(opts.contains { $0 == ("sub-scale", "1.5") }, "\(mode)")
        }
    }

    @Test("Host view preparation installs layer with dark opaque background (white flash fix)")
    @MainActor
    func hostViewPreparationInstallsDarkBackground() {
        let orchestrator = PlayerEmbeddingOrchestrator()
        let view = AppKit.NSView(frame: .init(x: 0, y: 0, width: 640, height: 480))
        orchestrator.prepareHostView(view)

        #expect(view.wantsLayer)
        let expectedBg = PlayerEmbeddingOrchestrator.hostSurfaceBackgroundColor
        #expect(view.layer?.backgroundColor == expectedBg)
    }
}
