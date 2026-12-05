import Foundation

/// Centralized application paths for LightWeaver on macOS.
///
/// Ports the Windows `AppPaths.cs` design:
/// - Application Support: `~/Library/Application Support/LightWeaver` (or `-Debug` in debug builds)
/// - Caches: `~/Library/Caches/LightWeaver` (or `-Debug` in debug builds)
/// - Downloads: `~/Library/Application Support/LightWeaver/downloads`
/// - Metadata cache: `~/Library/Caches/LightWeaver/metacache`
/// - External metadata cache: `~/Library/Caches/LightWeaver/externalcache`
/// - Image cache: `~/Library/Caches/LightWeaver/imagecache`
/// - Logs: `~/Library/Caches/LightWeaver/logs`
public struct AppPaths: Sendable {
    public let appSupportRoot: URL
    public let cachesRoot: URL

    public init(
        appSupportRoot: URL,
        cachesRoot: URL
    ) {
        self.appSupportRoot = appSupportRoot
        self.cachesRoot = cachesRoot
    }

    /// The default application paths for the running environment.
    public static let `default`: AppPaths = {
        #if DEBUG
        if let paths = verificationPaths(environment: ProcessInfo.processInfo.environment) {
            return paths
        }
        #endif
        let appName: String
        #if DEBUG
        appName = "LightWeaver-Debug"
        #else
        appName = "LightWeaver"
        #endif

        let fileManager = FileManager.default
        let appSupportFallback = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support")
        let appSupportDirs = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        let appSupportBase = appSupportDirs.first ?? appSupportFallback
        let appSupport = appSupportBase.appendingPathComponent(appName, isDirectory: true)

        let cachesFallback = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Caches")
        let cachesDirs = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
        let cachesBase = cachesDirs.first ?? cachesFallback
        let caches = cachesBase.appendingPathComponent(appName, isDirectory: true)

        return AppPaths(appSupportRoot: appSupport, cachesRoot: caches)
    }()

    static func verificationPaths(environment: [String: String]) -> AppPaths? {
        guard let path = environment["LIGHTWEAVER_TEST_STORAGE"], path.hasPrefix("/") else {
            return nil
        }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        return AppPaths(
            appSupportRoot: root.appendingPathComponent("support", isDirectory: true),
            cachesRoot: root.appendingPathComponent("caches", isDirectory: true)
        )
    }

    // MARK: - Subdirectories

    public var settingsFileURL: URL {
        appSupportRoot.appendingPathComponent("settings.json", isDirectory: false)
    }

    public var downloadsDirectory: URL {
        appSupportRoot.appendingPathComponent("downloads", isDirectory: true)
    }

    public var downloadsIndexURL: URL {
        downloadsDirectory.appendingPathComponent("index.json", isDirectory: false)
    }

    public var metadataCacheDirectory: URL {
        cachesRoot.appendingPathComponent("metacache", isDirectory: true)
    }

    public var externalCacheDirectory: URL {
        cachesRoot.appendingPathComponent("externalcache", isDirectory: true)
    }

    public var imageCacheDirectory: URL {
        cachesRoot.appendingPathComponent("imagecache", isDirectory: true)
    }

    public var logsDirectory: URL {
        cachesRoot.appendingPathComponent("logs", isDirectory: true)
    }

    /// Creates all necessary root and cache directories if they do not exist.
    public func ensureDirectoriesExist(fileManager: FileManager = .default) throws {
        let dirs = [
            appSupportRoot,
            cachesRoot,
            downloadsDirectory,
            metadataCacheDirectory,
            externalCacheDirectory,
            imageCacheDirectory,
            logsDirectory,
        ]
        for dir in dirs where !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
