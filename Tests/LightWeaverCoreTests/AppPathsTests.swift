import Foundation
@testable import LightWeaverCore
import Testing

@Suite("Application path isolation")
struct AppPathsTests {
    @Test func verificationPathsRequireExplicitAbsoluteDirectory() {
        #expect(AppPaths.verificationPaths(environment: [:]) == nil)
        #expect(AppPaths.verificationPaths(environment: ["LIGHTWEAVER_TEST_STORAGE": ""]) == nil)
        #expect(AppPaths.verificationPaths(environment: [
            "LIGHTWEAVER_TEST_STORAGE": "relative",
        ]) == nil)
    }

    @Test func verificationPathsKeepEveryFileInsideTheRequestedDirectory() throws {
        let root = "/tmp/lightweaver-verification-\(UUID().uuidString)"
        let paths = try #require(AppPaths.verificationPaths(environment: [
            "LIGHTWEAVER_TEST_STORAGE": root,
        ]))
        let urls = [
            paths.settingsFileURL,
            paths.downloadsIndexURL,
            paths.metadataCacheDirectory,
            paths.externalCacheDirectory,
            paths.imageCacheDirectory,
            paths.logsDirectory,
        ]
        for url in urls {
            #expect(url.path.hasPrefix(root + "/"))
        }
        #expect(paths.appSupportRoot.path != paths.cachesRoot.path)
    }
}
