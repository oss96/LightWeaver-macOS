import Foundation
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Page-load error toast")
struct PageFailureToastTests {
    private let toasts: ToastCenter

    init() {
        toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
    }

    @Test("Retry reloads the page that failed while it is still shown")
    func retryReloadsItsPage() async throws {
        let home = ApplicationNavigationFrame(route: .home)
        var reloaded: [ApplicationRoute] = []
        PageFailureToast(toasts: toasts).report(
            "Couldn’t load Home.", on: home, current: { home }, reload: { reloaded.append($0) }
        )
        let toast = try #require(toasts.toasts.first)
        toasts.performAction(toast.id)
        for _ in 0..<20 where reloaded.isEmpty { await Task.yield() }
        #expect(reloaded == [.home])
    }

    @Test("Retry from a page that was left reloads nothing")
    func staleRetryIsIgnored() async throws {
        let home = ApplicationNavigationFrame(route: .home)
        var current = home
        var reloaded: [ApplicationRoute] = []
        PageFailureToast(toasts: toasts).report(
            "Couldn’t load Home.", on: home, current: { current }, reload: { reloaded.append($0) }
        )
        let retry = try #require(toasts.toasts.first?.action)
        current = ApplicationNavigationFrame(route: .libraries)
        retry.perform()
        for _ in 0..<20 { await Task.yield() }
        #expect(reloaded.isEmpty)
    }

    @Test("A Retry pressed just before leaving the page, or the account, reloads nothing")
    func retryRacingNavigationIsIgnored() async throws {
        let home = ApplicationNavigationFrame(route: .home)
        var current = home
        var reloaded: [ApplicationRoute] = []
        let page = PageFailureToast(toasts: toasts)
        page.report(
            "Couldn’t load Home.", on: home, current: { current }, reload: { reloaded.append($0) }
        )
        toasts.performAction(try #require(toasts.toasts.first).id)
        current = ApplicationNavigationFrame(route: .downloads)
        page.clear()
        for _ in 0..<20 { await Task.yield() }
        current = home
        page.report(
            "Couldn’t load Home.", on: home, current: { current }, reload: { reloaded.append($0) }
        )
        toasts.performAction(try #require(toasts.toasts.first).id)
        page.clear()
        for _ in 0..<20 { await Task.yield() }
        #expect(reloaded.isEmpty)
    }

    @Test("A page that loads, or a library page, clears the toast")
    func clearsWhenNoToastBelongs() {
        let home = ApplicationNavigationFrame(route: .home)
        let report = PageFailureToast(toasts: toasts)
        report.report("Couldn’t load Home.", on: home, current: { home }, reload: { _ in })
        #expect(toasts.toasts.count == 1)
        let libraries = ApplicationNavigationFrame(route: .libraries)
        report.report(nil, on: libraries, current: { libraries }, reload: { _ in })
        #expect(toasts.toasts.isEmpty)
        report.report("Couldn’t load Home.", on: home, current: { home }, reload: { _ in })
        report.report("Offline", on: libraries, current: { libraries }, reload: { _ in })
        #expect(toasts.toasts.isEmpty)
    }
}
