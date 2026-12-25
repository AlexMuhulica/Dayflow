import XCTest

@testable import Dayflow

@MainActor
final class LocalFlowSessionStoreTests: XCTestCase {
  private var tempDir: URL!
  private var stateFileURL: URL!

  override func setUp() async throws {
    tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LocalFlowStoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    stateFileURL = tempDir.appendingPathComponent("local-flow-state.json")
    // Disable actual background agent ticks during unit tests.
    FlowAgentSettings.shared.agentEnabled = false
  }

  override func tearDown() async throws {
    FlowSessionMirror.shared.apply(.idle)
    FlowAgentSettings.shared.agentEnabled = true
    try? FileManager.default.removeItem(at: tempDir)
  }

  func testTaskLifecycleAndFlowCompletionEvent() {
    let store = LocalFlowSessionStore(fileURL: stateFileURL)
    store.start()

    store.addTask("Write Flow UI")
    store.addTask("Ship Gemini support")
    XCTAssertEqual(store.tasks.count, 2)
    XCTAssertEqual(store.openTasks.count, 2)

    let firstId = store.tasks[0].id
    store.startSession(now: Date(timeIntervalSince1970: 1_000))
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.phase, .active)
    XCTAssertEqual(
      FlowSessionMirror.shared.snapshot.goals, ["Write Flow UI", "Ship Gemini support"])

    // Simulate agent marking first task completed.
    store.sendEvent("tasksCompleted", payload: ["ids": [firstId]])
    XCTAssertTrue(store.tasks[0].isCompleted)
    XCTAssertTrue(store.tasks[0].completedByFlow)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.goals, ["Ship Gemini support"])

    store.endSession(now: Date(timeIntervalSince1970: 2_800))
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.phase, .ended)
    XCTAssertEqual(store.history.count, 1)
    XCTAssertEqual(store.history[0].completedGoals, ["Write Flow UI"])
    XCTAssertEqual(store.history[0].focusedSeconds, 1_800)
    XCTAssertEqual(store.history[0].focusPercentage, 100)
  }

  func testBreakAndResumeAdjustsSessionDeadlineAndMetrics() {
    let store = LocalFlowSessionStore(fileURL: stateFileURL)
    store.start()
    store.durationMinutes = 30
    store.alwaysOn = false

    let start = Date(timeIntervalSince1970: 10_000)
    store.startSession(now: start)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.sessionEndsAt, 11_800)

    // Take a 10-minute break at t+600s.
    let breakStart = Date(timeIntervalSince1970: 10_600)
    store.startBreak(minutes: 10, now: breakStart)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.phase, .onBreak)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.sessionEndsAt, 12_400)

    // Resume early after 4 minutes (240s) -> 360s trimmed back off deadline.
    let resumeAt = Date(timeIntervalSince1970: 10_840)
    store.resumeFromBreak(now: resumeAt)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.phase, .active)
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.sessionEndsAt, 12_040)

    store.endSession(now: Date(timeIntervalSince1970: 11_440))
    XCTAssertEqual(store.history.count, 1)
    XCTAssertEqual(store.history[0].breakSeconds, 240)
    XCTAssertEqual(store.history[0].focusedSeconds, 1_200)
  }

  func testPersistenceAcrossReload() {
    let store1 = LocalFlowSessionStore(fileURL: stateFileURL)
    store1.alertStyle = .feisty
    store1.durationMinutes = 45
    store1.addTask("Persisted goal")

    let store2 = LocalFlowSessionStore(fileURL: stateFileURL)
    XCTAssertEqual(store2.alertStyle, .feisty)
    XCTAssertEqual(store2.durationMinutes, 45)
    XCTAssertEqual(store2.tasks.map(\.title), ["Persisted goal"])
  }

  /// Each launch reads the file once, so the sessions have to survive that more than once.
  func testHistorySurvivesLoading() throws {
    let store = LocalFlowSessionStore(fileURL: stateFileURL)
    store.start()
    store.alertStyle = .feisty
    store.addTask("Write the report")
    store.startSession(now: Date(timeIntervalSince1970: 1_000))
    store.endSession(now: Date(timeIntervalSince1970: 2_800))
    XCTAssertEqual(store.history.count, 1)

    let before = try Data(contentsOf: stateFileURL)
    XCTAssertEqual(LocalFlowSessionStore(fileURL: stateFileURL).history.count, 1)
    XCTAssertEqual(try Data(contentsOf: stateFileURL), before)
    XCTAssertEqual(LocalFlowSessionStore(fileURL: stateFileURL).history.count, 1)
  }

  func testTestsStayAwayFromTheUsersFlowFiles() {
    let temporary = FileManager.default.temporaryDirectory.path
    XCTAssertTrue(FlowStorage.directory.path.hasPrefix(temporary))
    XCTAssertTrue(FlowSessionTimeline.shared.fileURL.path.hasPrefix(temporary))
  }
}
