import XCTest

@testable import Dayflow

@MainActor
final class AgentDayTests: XCTestCase {
  private var folder: URL!
  private var defaults: UserDefaults!
  private let suite = "AgentDayTests"

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
  }

  override func tearDownWithError() throws {
    defaults.removePersistentDomain(forName: suite)
    try FileManager.default.removeItem(at: folder)
  }

  private let dayFile = """
    {"providers":[{"id":"claude","name":"Claude Code"}],
     "donut":[{"category":"seo","hours":2},{"category":"research","hours":3}],
     "labels":{"research":"Shop","seo":"Other"},
     "codeTotals":[{"category":"research","add":12,"del":4}],
     "code":{"start":9,"end":26,"add":[12,0],"del":[4,0]},
     "tokens":{"cost":{"priced":false},
      "byProvider":{"claude":{"tok":900,"cost":2,"models":["claude-opus-5-6"]},
       "openai":{"tok":0,"cost":0,"models":[]}},
      "byCategory":[{"category":"research","byProvider":{"claude":{"tok":700,"cost":1.5}}}]},
     "meta":{"dayStart":9,"dayEnd":26}}
    """

  private func decoded() throws -> AgentDay {
    try JSONDecoder().decode(AgentDay.self, from: Data(dayFile.utf8))
  }

  func testTotals() throws {
    let day = try decoded()
    XCTAssertEqual(day.projects.map(\.name), ["Shop", "Other"])
    XCTAssertEqual(day.projects[0].tokens, 700)
    XCTAssertEqual(day.providers.map(\.id), ["claude"])
    XCTAssertEqual(day.tokens, 900)
    XCTAssertFalse(day.knowsAllPrices)
    XCTAssertEqual(day.linesAdded, 12)
  }

  func testModelNames() {
    XCTAssertEqual(AgentDay.modelName("claude-opus-5-6"), "Opus 5.6")
    XCTAssertEqual(AgentDay.modelName("claude-haiku-4-5-20251001"), "Haiku 4.5")
    XCTAssertEqual(AgentDay.modelName("gpt-5.2-codex"), "GPT 5.2 Codex")
    XCTAssertEqual(AgentDay.modelName("deepseek-v4-flash"), "Deepseek V4 Flash")
  }

  func testStoreStartsTheDayAtFourAndGoesNoFurtherThanToday() async throws {
    let night = try XCTUnwrap(
      Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 2)))
    try Data(dayFile.utf8).write(to: folder.appendingPathComponent("day-2026-03-10.json"))
    try Data(#"{"days":["2026-03-09","2026-03-10"],"projectColorOrder":["Blog","Shop"]}"#.utf8)
      .write(to: folder.appendingPathComponent("days.json"))
    let store = AgentDayStore(folder: folder, defaults: defaults, now: { night })
    await store.load()
    XCTAssertEqual(store.key, "2026-03-10")
    XCTAssertEqual(store.day?.projects.count, 2)
    XCTAssertTrue(store.canGoBack)
    XCTAssertEqual(store.colorIndex(of: "Shop"), 1)

    store.move(by: 1)
    XCTAssertTrue(store.isToday)
    store.move(by: -1)
    XCTAssertEqual(store.key, "2026-03-09")
    XCTAssertFalse(store.canGoBack)
    await store.load()
    XCTAssertNil(store.day)
    XCTAssertFalse(store.isUnreadable)
  }

  func testBrokenFileIsReportedOnlyWithoutAnEarlierVersion() async throws {
    let file = folder.appendingPathComponent("day-2026-03-10.json")
    let noon = try XCTUnwrap(
      Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
    try Data("{".utf8).write(to: file)
    let store = AgentDayStore(folder: folder, defaults: defaults, now: { noon })
    await store.load()
    XCTAssertTrue(store.isUnreadable)
    try Data(dayFile.utf8).write(to: file)
    await store.load()
    XCTAssertFalse(store.isUnreadable)
    // Half written while a new version is saved.
    try Data("{".utf8).write(to: file)
    await store.load()
    XCTAssertFalse(store.isUnreadable)
    XCTAssertNotNil(store.day)
  }

  func testChosenColorStays() {
    let store = AgentDayStore(folder: folder, defaults: defaults)
    store.setColor(3, of: "Shop")
    XCTAssertEqual(
      AgentDayStore(folder: folder, defaults: defaults).colorIndex(of: "Shop"), 3)
    XCTAssertNil(store.colorIndex(of: "Other"))
  }
}
