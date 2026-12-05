import Foundation

extension AppSettings {
    public func diagnosticChanges(from previous: Self) -> [DiagnosticSetting] {
        let comparisons: [(DiagnosticSetting, Bool)] = [
            (.diagnosticsRecording, diagnosticsRecording != previous.diagnosticsRecording),
            (.videoBufferMiB, videoBufferMiB != previous.videoBufferMiB),
            (.hardwareDecoding, hardwareDecoding != previous.hardwareDecoding),
            (.streamingQuality, streamingQuality != previous.streamingQuality),
            (.targetPeakOverride, targetPeakOverride != previous.targetPeakOverride),
            (.preferredAudioLanguage, preferredAudioLanguage != previous.preferredAudioLanguage),
            (.preferredSubtitleLanguage,
                preferredSubtitleLanguage != previous.preferredSubtitleLanguage),
            (.subtitleDefaultPreference,
                subtitleDefaultPreference != previous.subtitleDefaultPreference),
            (.stickySubtitles, stickySubtitles != previous.stickySubtitles),
            (.subtitleScale, subtitleScale != previous.subtitleScale),
            (.subtitleFontFamily, subtitleFontFamily != previous.subtitleFontFamily),
            (.subtitleFontSize, subtitleFontSize != previous.subtitleFontSize),
            (.subtitleTextColor, subtitleTextColor != previous.subtitleTextColor),
            (.subtitleBorderColor, subtitleBorderColor != previous.subtitleBorderColor),
            (.subtitleBorderSize, subtitleBorderSize != previous.subtitleBorderSize),
            (.subtitleShadowOffset, subtitleShadowOffset != previous.subtitleShadowOffset),
            (.subtitleBasePosition, subtitleBasePosition != previous.subtitleBasePosition),
            (.audioDevice, audioDevice != previous.audioDevice),
            (.volumeNormalization, volumeNormalization != previous.volumeNormalization),
            (.omdbApiKey, omdbApiKey != previous.omdbApiKey),
            (.autoSkipIntro, autoSkipIntro != previous.autoSkipIntro),
            (.autoSkipCredits, autoSkipCredits != previous.autoSkipCredits),
            (.skipForwardSeconds, skipForwardSeconds != previous.skipForwardSeconds),
            (.skipBackwardSeconds, skipBackwardSeconds != previous.skipBackwardSeconds),
            (.largeSkipSeconds, largeSkipSeconds != previous.largeSkipSeconds),
            (.autoPlayNextEpisode, autoPlayNextEpisode != previous.autoPlayNextEpisode),
            (.autoPlayCountdownSeconds,
                autoPlayCountdownSeconds != previous.autoPlayCountdownSeconds),
            (.transportAction, transportAction != previous.transportAction),
            (.keyBindings, keyBindings != previous.keyBindings),
            (.imageCacheMaxMb, imageCacheMaxMb != previous.imageCacheMaxMb),
        ]
        return comparisons.filter { $0.1 }.map { $0.0 }
    }
}
