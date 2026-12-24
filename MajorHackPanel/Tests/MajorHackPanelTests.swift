import XCTest
@testable import MajorHackPanel

final class MajorHackPanelTests: XCTestCase {
    func testAll108AgentsAreUnique() {
        XCTAssertEqual(AgentRegistry.allDefaults.count, 108)
        let ids = Set(AgentRegistry.allDefaults.map { $0.id })
        XCTAssertEqual(ids.count, 108)
    }

    func testDefaultModelIsUpdated() {
        XCTAssertEqual(AgentRegistry.defaultModel, "gemini-3.5-flash-lite")
        XCTAssertFalse(AgentRegistry.allDefaults.contains { $0.model == "gemini-2.5-flash" })
    }

    func testThemePresetsContainCyberRedAndDarkMinimal() {
        XCTAssertTrue(MajorTheme.presets.contains { $0.id == "cyber_red" })
        XCTAssertTrue(MajorTheme.presets.contains { $0.id == "dark_minimal" })
    }
}
