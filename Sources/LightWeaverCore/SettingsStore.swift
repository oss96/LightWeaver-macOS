import Foundation
import os

public enum SettingsPersistenceFailure: Equatable, Sendable {
    case unreadable
    case readDenied
    case unwritable
}

public struct SettingsLoadResult: Sendable {
    public let settings: AppSettings
    public let failure: SettingsPersistenceFailure?

    public init(settings: AppSettings, failure: SettingsPersistenceFailure? = nil) {
        self.settings = settings
        self.failure = failure
    }
}

public final class SettingsStore: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "settings")

    public static let `default`: SettingsStore = {
        #if DEBUG
        if let paths = AppPaths.verificationPaths(
            environment: ProcessInfo.processInfo.environment
        ) {
            return SettingsStore(fileURL: paths.settingsFileURL)
        }
        #endif
        return SettingsStore(fileURL: AppPaths.default.settingsFileURL, legacyDefaults: .standard)
    }()

    public let fileURL: URL
    private let legacyDefaults: UserDefaults?
    private let readDeniedByPermissions = OSAllocatedUnfairLock(initialState: false)

    public init(fileURL: URL, legacyDefaults: UserDefaults? = nil) {
        self.fileURL = fileURL
        self.legacyDefaults = legacyDefaults
    }

    public func load() -> SettingsLoadResult {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return loadLegacy()
        } catch {
            let denied = Self.isPermissionDenied(error)
            if denied {
                readDeniedByPermissions.withLock { $0 = true }
            }
            Self.logger.error(
                "Settings read failed: code \((error as NSError).code, privacy: .public)"
            )
            return SettingsLoadResult(
                settings: AppSettings(),
                failure: denied ? .readDenied : .unreadable
            )
        }
        do {
            return SettingsLoadResult(settings: try Self.decode(data))
        } catch {
            Self.logger.error(
                "Settings decode failed: code \((error as NSError).code, privacy: .public)"
            )
            return SettingsLoadResult(settings: AppSettings(), failure: .unreadable)
        }
    }

    public func save(_ settings: AppSettings) -> SettingsPersistenceFailure? {
        if readDeniedByPermissions.withLock({ $0 }) {
            Self.logger.error(
                "not overwriting settings: the file could not be read (permissions)"
            )
            return .readDenied
        }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            return nil
        } catch {
            Self.logger.error(
                "Settings write failed: code \((error as NSError).code, privacy: .public)"
            )
            return .unwritable
        }
    }

    private func loadLegacy() -> SettingsLoadResult {
        guard let data = legacyDefaults?.data(forKey: AppSettings.legacyUserDefaultsKey) else {
            return SettingsLoadResult(settings: AppSettings())
        }
        do {
            return SettingsLoadResult(settings: try Self.decode(data))
        } catch {
            Self.logger.error(
                "Legacy settings decode failed: code \((error as NSError).code, privacy: .public)"
            )
            return SettingsLoadResult(settings: AppSettings(), failure: .unreadable)
        }
    }

    private static func decode(_ data: Data) throws -> AppSettings {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        return try decoder.decode(AppSettings.self, from: data)
    }

    private static func isPermissionDenied(_ error: any Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == CocoaError.fileReadNoPermission.rawValue {
            return true
        }
        let posix = nsError.domain == NSPOSIXErrorDomain
            ? nsError
            : nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        return posix?.domain == NSPOSIXErrorDomain
            && (posix?.code == Int(EACCES) || posix?.code == Int(EPERM))
    }
}
