import LightWeaverPlayer

extension PlayerOsdModel {
    public var videoTracks: [MpvTrack] {
        tracks.filter { $0.type == "video" }
    }

    public var audioTracks: [MpvTrack] {
        tracks.filter { $0.type == "audio" }
    }

    public var subtitleTracks: [MpvTrack] {
        tracks.filter { $0.type == "sub" }
    }

    public var hasSubtitleSelected: Bool {
        subtitleTracks.contains { $0.isSelected }
    }

    public var displayedPosition: Double {
        isScrubbing ? scrubPosition : timePos
    }

    public var progressFraction: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, displayedPosition / duration))
    }

    public var currentChapter: MpvChapter? {
        chapters.last { $0.timeSeconds <= displayedPosition }
    }
}
