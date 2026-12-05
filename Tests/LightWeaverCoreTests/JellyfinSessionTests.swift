import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Jellyfin session URL construction")
struct JellyfinSessionTests {
    private func session(_ url: String = "http://media.lan:8096") -> JellyfinSession {
        guard let serverURL = JellyfinSession.normalize(url) else {
            fatalError("test fixture URL must normalize: \(url)")
        }
        return JellyfinSession(serverURL: serverURL, accessToken: "tok3n", userID: "abc123")
    }

    @Test("A bare host:port gains http and loses trailing slashes")
    func normalizeFillsInScheme() throws {
        #expect(JellyfinSession.normalize("192.168.1.10:8096")?.absoluteString
                    == "http://192.168.1.10:8096")
        #expect(JellyfinSession.normalize("  media.lan/  ")?.absoluteString == "http://media.lan")
        #expect(JellyfinSession.normalize("http://media.lan///")?.absoluteString
                    == "http://media.lan")
        // The scheme is lowercased; the host is left exactly as typed.
        #expect(JellyfinSession.normalize("HTTPS://Media.LAN")?.absoluteString
                    == "https://Media.LAN")
    }

    @Test("A path prefix survives normalization and every URL built from it")
    func normalizeKeepsPathPrefix() throws {
        let session = session("http://host/jellyfin/")
        #expect(session.serverURL.absoluteString == "http://host/jellyfin")
        #expect(session.streamURL(itemID: "item1").absoluteString
                    == "http://host/jellyfin/Videos/item1/stream?static=true")
    }

    @Test("Nothing usable normalizes to nil rather than to a URL that fails later")
    func normalizeRejectsJunk() {
        #expect(JellyfinSession.normalize("") == nil)
        #expect(JellyfinSession.normalize("   ") == nil)
        #expect(JellyfinSession.normalize("///") == nil)
    }

    @Test("The auth header carries the token, and the direct-play URL does not")
    func authorizationHeaderCarriesTheToken() {
        let session = session()
        #expect(session.authorizationHeader == "MediaBrowser Token=\"tok3n\"")
        #expect(!session.streamURL(itemID: "item1").absoluteString.contains("tok3n"))
    }

    @Test("The shareable URL embeds the token, because an external player cannot send it")
    func shareableURLEmbedsTheToken() {
        let url = session().shareableStreamURL(itemID: "item1").absoluteString
        #expect(url == "http://media.lan:8096/Videos/item1/stream?static=true&ApiKey=tok3n")
    }

    @Test("An original-quality download is the plain static stream")
    func downloadURLOriginal() {
        let url = session().downloadURL(itemID: "item1", mediaSourceID: "src9").absoluteString
        #expect(url == "http://media.lan:8096/Videos/item1/stream?static=true&mediaSourceId=src9")
    }

    @Test("A transcode tier names the container, the codecs and the width")
    func downloadURLTier() {
        let url = session().downloadURL(
            itemID: "item1",
            mediaSourceID: "src9",
            maxWidth: 1280,
            videoBitRate: 4_000_000,
            container: "mp4"
        ).absoluteString
        #expect(url == "http://media.lan:8096/Videos/item1/stream.mp4?static=false"
                    + "&videoCodec=h264&audioCodec=aac&maxWidth=1280&videoBitRate=4000000"
                    + "&mediaSourceId=src9")
    }

    @Test("A container without a width stays the static stream, extension and all omitted")
    func downloadURLIgnoresContainerWithoutWidth() {
        let url = session().downloadURL(itemID: "item1", container: "mkv").absoluteString
        #expect(url == "http://media.lan:8096/Videos/item1/stream?static=true")
    }

    @Test("Image URLs carry the size, the quality and the cache-busting tag")
    func imageURLs() {
        let session = session()
        #expect(session.primaryImageURL(itemID: "item1", tag: "t1").absoluteString
                    == "http://media.lan:8096/Items/item1/Images/Primary?maxWidth=300&quality=90&tag=t1")
        #expect(session.primaryImageURL(itemID: "item1", tag: nil, maxWidth: 480).absoluteString
                    == "http://media.lan:8096/Items/item1/Images/Primary?maxWidth=480&quality=90")
        #expect(session.backdropImageURL(itemID: "item1", tag: "b1").absoluteString
                    == "http://media.lan:8096/Items/item1/Images/Backdrop?maxWidth=1280&quality=80&tag=b1")
    }

    @Test("A trickplay tile URL addresses the sheet by bucket width and index")
    func trickplayTileURL() {
        let url = session().trickplayTileURL(
            itemID: "item1",
            width: 320,
            sheetIndex: 2,
            mediaSourceID: "src9"
        ).absoluteString
        #expect(url == "http://media.lan:8096/Videos/item1/Trickplay/320/2.jpg?mediaSourceId=src9")
    }

    @Test("A resolved playback source carries resume and addresses its trickplay sheets")
    func playbackSourceCarriesPlayerInputs() throws {
        let session = session()
        let trickplay = TrickplayInfo(
            mediaSourceID: "source-1",
            width: 320,
            height: 180,
            tileWidth: 5,
            tileHeight: 5,
            thumbnailCount: 100,
            intervalMs: 10_000
        )
        let source = JellyfinPlaybackSource(
            itemID: "item-1",
            streamURL: session.streamURL(itemID: "item-1"),
            session: session,
            resumePositionTicks: 125_000_000
        )
        let sidecars = JellyfinPlaybackSidecars(trickplay: trickplay)

        #expect(source.resumePositionSeconds == 12.5)
        let url = try #require(sidecars.trickplaySheetURL(
            itemID: source.itemID,
            session: source.session,
            index: 3
        ))
        #expect(url.path.hasSuffix("/Videos/item-1/Trickplay/320/3.jpg"))
        #expect(url.query?.contains("mediaSourceId=source-1") == true)
        #expect(sidecars.trickplaySheetURL(
            itemID: source.itemID,
            session: source.session,
            index: -1
        ) == nil)
    }

    @Test("Resolving a server path keeps its query; an absolute URL passes through")
    func resolveServerRelativePaths() {
        let session = session("http://host/jellyfin")
        #expect(session.resolve(path: "/videos/1/master.m3u8?api_key=x")?.absoluteString
                    == "http://host/jellyfin/videos/1/master.m3u8?api_key=x")
        #expect(session.resolve(path: "Subtitles/2/Stream.vtt")?.absoluteString
                    == "http://host/jellyfin/Subtitles/2/Stream.vtt")
        #expect(session.resolve(path: "https://cdn.example/sub.vtt")?.absoluteString
                    == "https://cdn.example/sub.vtt")
        #expect(session.resolve(path: "") == nil)
    }
}
