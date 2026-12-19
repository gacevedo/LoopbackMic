import Testing
@testable import LoopbackMic

@Suite struct AppCatalogTests {
    private func app(_ id: String, _ name: String) -> AppEntry { AppEntry(bundleID: id, name: name) }

    @Test func listedAppsAreLeftOut() {
        let result = AppCatalog.addCandidates(
            listed: ["a"], suggestions: [app("a", "A"), app("b", "B")], running: [app("c", "C")])
        #expect(result.map(\.bundleID) == ["b", "c"])
    }

    @Test func duplicatesKeepTheFirstEntry() {
        let result = AppCatalog.addCandidates(
            listed: [], suggestions: [app("z", "Zoom")], running: [app("z", "zoom.us"), app("z", "Other")])
        #expect(result == [app("z", "Zoom")])
    }

    @Test func sortedByNameIgnoringCase() {
        let result = AppCatalog.addCandidates(
            listed: [], suggestions: [], running: [app("1", "safari"), app("2", "Arc"), app("3", "Music")])
        #expect(result.map(\.name) == ["Arc", "Music", "safari"])
    }

    @Test func emptyInputs() {
        #expect(AppCatalog.addCandidates(listed: ["a"], suggestions: [], running: []).isEmpty)
    }
}
