import Foundation
import LightWeaverCore
import Observation

public struct MediaItemRoute: Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// A cast or crew member's page.
public struct PersonRoute: Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct HomeSectionRoute: Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct LibraryRoute: Hashable, Sendable {
    public let id: String
    public let title: String
    public let collectionType: String?

    public init(id: String, title: String, collectionType: String? = nil) {
        self.id = id
        self.title = title
        self.collectionType = collectionType
    }
}

public enum ApplicationRoute: Hashable, Sendable {
    case home
    case libraries
    case library(LibraryRoute)
    case search(query: String)
    case advancedSearch(query: String)
    case downloads
    case settings
    case profile
    case mediaItem(MediaItemRoute)
    case person(PersonRoute)
    case section(HomeSectionRoute)
    case stream(StreamURLRequest)
    case localPlayback(LocalPlaybackRoute)

    var diagnosticScreen: DiagnosticScreen {
        switch self {
        case .home: .home
        case .libraries: .libraries
        case .library: .library
        case .search: .search
        case .advancedSearch: .advancedSearch
        case .downloads: .downloads
        case .settings: .settings
        case .profile: .profile
        case .mediaItem: .details
        case .person: .person
        case .section: .section
        case .stream, .localPlayback: .stream
        }
    }

    public var title: String {
        switch self {
        case .home:
            "Home"
        case .libraries:
            "Libraries"
        case .library(let library):
            library.title
        case .search(let query):
            query.isEmpty ? "Search" : "Search for \"\(query)\""
        case .advancedSearch:
            "Advanced Search"
        case .downloads:
            "Downloads"
        case .settings:
            "Settings"
        case .profile:
            "Profile"
        case .mediaItem(let item):
            item.title
        case .person(let person):
            person.name
        case .section(let section):
            section.title
        case .stream(let request):
            request.displayName
        case .localPlayback(let route):
            route.title
        }
    }
}

extension ApplicationRoute {
    /// The page an item opens: a person's own page for cast and crew, the detail page
    /// otherwise.
    public static func opening(_ item: MediaItem) -> ApplicationRoute {
        if item.type == .person { return .person(PersonRoute(id: item.id, name: item.name)) }
        return .mediaItem(MediaItemRoute(id: item.id, title: item.name))
    }
}

public struct ApplicationNavigationFrame: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let route: ApplicationRoute

    public init(id: UUID = UUID(), route: ApplicationRoute) {
        self.id = id
        self.route = route
    }
}

@MainActor
@Observable
public final class ApplicationNavigationModel {
    public private(set) var currentFrame: ApplicationNavigationFrame
    public private(set) var backStack: [ApplicationNavigationFrame] = []
    public private(set) var forwardStack: [ApplicationNavigationFrame] = []
    public var searchText = ""
    public var isSearchFieldFocused = false
    @ObservationIgnored private var scrollOffsets: [UUID: CGPoint] = [:]
    @ObservationIgnored private var frameValues: [UUID: [String: Any]] = [:]
    private let diagnostics: DiagnosticLogStore

    public init(initialRoute: ApplicationRoute = .home,
                diagnostics: DiagnosticLogStore = .shared) {
        self.diagnostics = diagnostics
        currentFrame = ApplicationNavigationFrame(route: initialRoute)
        diagnostics.record(initialRoute.diagnosticScreen, .screen, .shown)
    }

    public var canGoBack: Bool {
        !backStack.isEmpty
    }

    public var canGoForward: Bool {
        !forwardStack.isEmpty
    }

    /// The frames kept mounted: the current page and its nearest Back and Forward neighbours.
    /// Older pages are rebuilt from their route and remembered scroll offset when revisited.
    public var liveFrames: [ApplicationNavigationFrame] {
        [backStack.last, currentFrame, forwardStack.last].compactMap(\.self)
    }

    public func scrollOffset(for frameID: UUID) -> CGPoint? {
        scrollOffsets[frameID]
    }

    public func recordScrollOffset(_ offset: CGPoint, for frameID: UUID) {
        scrollOffsets[frameID] = offset
    }

    /// Page state a rebuilt frame starts from, kept for as long as the frame is in history.
    public func frameValue<Value>(_ key: String, for frameID: UUID) -> Value? {
        frameValues[frameID]?[key] as? Value
    }

    /// The values stored under `key` for every frame still kept.
    public func frameValues<Value>(_ key: String) -> [Value] {
        frameValues.values.compactMap { $0[key] as? Value }
    }

    public func setFrameValue(_ value: some Any, _ key: String, for frameID: UUID) {
        frameValues[frameID, default: [:]][key] = value
    }

    public func navigate(to route: ApplicationRoute) {
        guard route != currentFrame.route else { return }
        backStack.append(currentFrame)
        currentFrame = ApplicationNavigationFrame(route: route)
        diagnostics.record(route.diagnosticScreen, .screen, .open)
        for frame in forwardStack {
            scrollOffsets[frame.id] = nil
            frameValues[frame.id] = nil
        }
        forwardStack.removeAll()
    }

    public func goBack() {
        guard let frame = backStack.popLast() else { return }
        forwardStack.append(currentFrame)
        currentFrame = frame
        diagnostics.record(frame.route.diagnosticScreen, .screen, .back)
    }

    public func goForward() {
        guard let frame = forwardStack.popLast() else { return }
        backStack.append(currentFrame)
        currentFrame = frame
        diagnostics.record(frame.route.diagnosticScreen, .screen, .forward)
    }

    public func submitSearch() {
        diagnostics.record(.search, .textField, .submit)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        searchText = query
        navigate(to: .search(query: query))
    }

    public func focusSearchField() {
        diagnostics.record(.search, .textField, .focus)
        isSearchFieldFocused = true
    }

    public func showAdvancedSearch() {
        navigate(
            to: .advancedSearch(
                query: searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        )
    }
}
