import Testing
@testable import GitMobile

@Suite("App tabs")
struct AppTabTests {
    @Test("The app exposes Home, Inbox, and Search")
    func exposesAppTabs() {
        #expect(AppTab.allCases == [.home, .inbox, .search])
        #expect(AppTab.defaultTab == .home)
    }

    @Test("Each tab has stable native presentation metadata")
    func presentsTabs() {
        #expect(AppTab.home.title == "Home")
        #expect(AppTab.home.systemImage == "house.fill")
        #expect(AppTab.inbox.title == "Inbox")
        #expect(AppTab.inbox.systemImage == "tray.fill")
        #expect(AppTab.search.title == "Search")
        #expect(AppTab.search.systemImage == "magnifyingglass")
    }
}
