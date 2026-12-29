import XCTest

@testable import Dayflow

/// What the Daily page reads from a brief, today's or an older one.
final class DailyBriefPageTests: XCTestCase {
  private func brief(_ handoffs: [DailyBriefHandoff]) -> DailyBrief {
    var brief = DailyBrief(
      day: "2026-01-02", sourceDay: "2026-01-01", generatedAt: Date(timeIntervalSince1970: 0),
      content: DailyBriefContent(order: ["docket"]))
    brief.userState.handoffs = handoffs
    return brief
  }

  private func handoff(_ change: (inout DailyBriefHandoff) -> Void = { _ in }) -> DailyBriefHandoff
  {
    var entry = DailyBriefHandoff(
      title: "Task", dismissed: false, agent: DailyBriefAgent.claude.rawValue, method: .run)
    change(&entry)
    return entry
  }

  func testStatusFollowsTheHandoff() {
    XCTAssertEqual(brief([]).docketStatus(for: "Task"), .new)
    XCTAssertEqual(brief([handoff()]).docketStatus(for: "Task"), .inProgress(agent: .claude))
    XCTAssertEqual(
      brief([handoff { $0.finishedAt = Date() }]).docketStatus(for: "Task"), .ready(agent: .claude))
    XCTAssertEqual(
      brief([handoff { $0.failed = true }]).docketStatus(for: "Task"), .failed(agent: .claude))
    XCTAssertEqual(
      brief([handoff { $0.reviewed = true }]).docketStatus(for: "Task"), .reviewed(agent: .claude))
  }

  func testTheLatestHandoffCounts() {
    let entries = [handoff { $0.failed = true }, handoff { $0.dismissed = true }]
    XCTAssertEqual(brief(entries).docketStatus(for: "Task"), .dismissed)
    XCTAssertEqual(brief(entries).docketStatus(for: "Another task"), .new)
  }

  func testTheEditedPromptReplacesTheWrittenOne() {
    let item = DailyBriefDocketItem(title: "Task", prompt: "Written")
    var brief = brief([])
    XCTAssertEqual(brief.docketPrompt(for: item), "Written")
    brief.userState.promptEdits["Task"] = "Edited"
    XCTAssertEqual(brief.docketPrompt(for: item), "Edited")
  }

  /// A saved message must not come back as something the user wrote.
  func testPlaceholdersAreKnownInBothLanguages() {
    XCTAssertTrue(DailyStandupPlaceholder.contains(DailyStandupPlaceholder.notGeneratedMessage))
    XCTAssertTrue(
      DailyStandupPlaceholder.contains(
        "Today's daily recap will be generated tomorrow morning."))
    XCTAssertFalse(DailyStandupPlaceholder.contains("Finished the redesign"))
  }
}
