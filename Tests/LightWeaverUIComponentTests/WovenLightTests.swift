import AppKit
import Testing

@testable import LightWeaverUI

@Suite("Woven Light tokens")
struct WovenLightTests {
    @Test("Foundational colour values match the design source")
    func foundationalColors() {
        #expect(WovenLightPalette.storm0 == WovenLightColor(rgb: 0x07080D))
        #expect(WovenLightPalette.storm4 == WovenLightColor(rgb: 0x222741))
        #expect(WovenLightPalette.text1 == WovenLightColor(rgb: 0xE9EDF7))
        #expect(WovenLightPalette.text4 == WovenLightColor(rgb: 0x4A5068))
        #expect(
            WovenLightPalette.lightHaze
                == WovenLightColor(rgb: 0x8ECEEB, opacity: 0.34)
        )
        #expect(WovenLightPalette.scrim.opacity == 0.72)
    }

    @Test("Every gemstone has distinct core, lit, and translucent glow roles")
    func gemstoneTriads() {
        let gems = [
            WovenLightPalette.garnet,
            WovenLightPalette.sapphire,
            WovenLightPalette.emerald,
            WovenLightPalette.topaz,
            WovenLightPalette.ember,
        ]
        #expect(gems.allSatisfy { $0.core != $0.lit })
        #expect(gems.allSatisfy { $0.glow.opacity < 0.4 })
        #expect(WovenLightPalette.garnet.core == WovenLightColor(rgb: 0xA62339))
        #expect(WovenLightPalette.garnet.lit == WovenLightColor(rgb: 0xD14560))
    }

    @Test("Spacing, shape, and motion ladders stay ordered")
    func metricLadders() {
        #expect(WovenLightSpacing.all == [4, 8, 12, 16, 20, 24, 32, 40, 48, 64])
        #expect(WovenLightRadius.small == 8)
        #expect(WovenLightRadius.medium == 12)
        #expect(WovenLightRadius.large == 16)
        #expect(WovenLightRadius.extraLarge == 28)
        #expect(WovenLightMotion.glowInSeconds < WovenLightMotion.glowOutSeconds)
        #expect(
            [
                WovenLightMotion.instantSeconds,
                WovenLightMotion.glowInSeconds,
                WovenLightMotion.glowOutSeconds,
                WovenLightMotion.osdHideSeconds,
                WovenLightMotion.osdRestoreSeconds,
            ].allSatisfy { $0 <= 0.150 }
        )
    }

    @Test("The type ladder carries source sizes, line heights, and tracking")
    func typography() {
        #expect(WovenLightTypography.displayXL.postScriptName == "Marcellus-Regular")
        #expect(WovenLightTypography.displayXL.size == 56)
        #expect(WovenLightTypography.displayXL.lineHeight == 62)
        #expect(WovenLightTypography.displayXL.tracking == 1.68)
        #expect(WovenLightTypography.label.usesUppercase)
        #expect(WovenLightTypography.label.tracking == 1.125)
        #expect(WovenLightTypography.mono.postScriptName == "JetBrainsMono-Regular")
    }

    @MainActor
    @Test("Bundled font resources register with Core Text")
    func fontRegistration() {
        WovenLightFonts.register()
        #expect(NSFont(name: WovenLightFonts.display, size: 24) != nil)
        #expect(NSFont(name: WovenLightFonts.ui, size: 15) != nil)
        #expect(NSFont(name: WovenLightFonts.uiSemibold, size: 15) != nil)
        #expect(NSFont(name: WovenLightFonts.mono, size: 12.5) != nil)
    }

    @Test("Elevation and bloom remain within the HDR-safe glow budget")
    func effectBudget() {
        #expect(WovenLightEffects.elevation1.y == 2)
        #expect(WovenLightEffects.elevation2.radius == 24)
        #expect(WovenLightEffects.elevation3.radius == 28)
        #expect(WovenLightEffects.focus.color.opacity <= 0.55)
        #expect(WovenLightEffects.hover.color.opacity <= 0.55)
        #expect(WovenLightEffects.garnet.color.opacity <= 0.55)
    }
}
