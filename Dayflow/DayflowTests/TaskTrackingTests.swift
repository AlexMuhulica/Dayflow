import XCTest

@testable import Dayflow

private final class MemoryTasks: SmartTaskPersisting {
  var tasks: [SmartTask]
  init(_ tasks: [SmartTask]) { self.tasks = tasks }
  func loadTasks() -> [SmartTask] { tasks }
  func save(_ tasks: [SmartTask]) {}
  func delete(taskIds: [String]) {}
  func save(_ dump: BrainDump) {}
}

private actor ScriptedText: TaskTextGenerating {
  private var answers: [String]
  private(set) var prompts: [String] = []
  init(_ answers: [String]) { self.answers = answers }
  func text(for prompt: String) async throws -> String {
    prompts.append(prompt)
    return answers.isEmpty ? "" : answers.removeFirst()
  }
}

@MainActor
final class TaskTrackingTests: XCTestCase {
  private let monday = "2027-01-04"
  private let tuesday = "2027-01-05"

  private var cards: [Int64: TaskActivity.Card] {
    [
      1: .init(day: monday, minutes: 40), 2: .init(day: monday, minutes: 30),
      3: .init(day: tuesday, minutes: 60),
    ]
  }

  private func makeStore(_ answers: [String] = [], tasks: [String] = ["a", "b"]) throws
    -> (SmartTaskStore, ScriptedText, UserDefaults)
  {
    let suite = "TaskTrackingTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let list = tasks.enumerated().map { index, id in
      var task = SmartTask(id: id, title: "Task \(id)")
      task.createdAt = Date(timeIntervalSince1970: Double(index))
      return task
    }
    let generator = ScriptedText(answers)
    let cards = cards
    let store = SmartTaskStore(
      persistence: MemoryTasks(list), intelligence: TaskIntelligence(generator: generator),
      defaults: defaults,
      recentActivity: { _ in TaskActivity(text: "[cardId 1] …", cards: cards) })
    return (store, generator, defaults)
  }

  func testTimeComesFromTheCardsAndLookingAgainDoesNotAddUp() throws {
    let (store, _, _) = try makeStore()
    let work = [TaskWork(taskID: "a", cards: [1, 3, 99]), TaskWork(taskID: "b", cards: [1])]
    XCTAssertEqual(store.record(work, cards: cards), 2)
    XCTAssertEqual(store.record(work, cards: cards), 2)
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.seenMinutes, [monday: 20, tuesday: 60])
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.workedMinutes, 20)
    XCTAssertEqual(store.record([TaskWork(taskID: "a", cards: [99])], cards: cards), 0)
  }

  func testFlowTimeOnTheTimelineCountsOnce() {
    var task = SmartTask(title: "a")
    task.trackedSeconds = 90 * 60
    task.flowSeconds = [monday: 60 * 60]
    task.seenMinutes = [monday: 75, tuesday: 30]
    XCTAssertEqual(task.workedMinutes, 90 + 15 + 30)
    XCTAssertEqual(task.actualMinutes, 135)
  }

  func testAFinishedTaskIsAskedAboutOncePerDayOfWork() throws {
    let (store, _, _) = try makeStore()
    let first = TaskWork(taskID: "a", cards: [1], looksDone: true, evidence: "You sent it.")
    store.record([first], cards: cards)
    XCTAssertEqual(store.doneQuestions.map(\.id), ["a"])
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.status, .open)

    store.answerNotDone("a")
    store.record([first], cards: cards)
    XCTAssertTrue(store.doneQuestions.isEmpty)

    store.record([TaskWork(taskID: "a", cards: [3], looksDone: true)], cards: cards)
    XCTAssertEqual(store.doneQuestions.map(\.id), ["a"])
    store.complete("a")
    XCTAssertTrue(store.doneQuestions.isEmpty)
  }

  func testOneRunFindsNewTasksAndMatchesKnownOnes() async throws {
    let (store, generator, _) = try makeStore([
      """
      {"items": [{"kind": "task", "title": "Send the form", "evidence": "It is still open."}],
       "worked_on": [{"task": "t2", "cards": ["3"], "finished": true, "evidence": "Merged."},
                     {"task": "t7", "cards": [1]}, {"task": "t1", "cards": []}]}
      """
    ])
    await store.detectFromTimeline()
    XCTAssertEqual(store.suggestions.map(\.title), ["Send the form"])
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.seenMinutes, [tuesday: 60])
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.seenMinutes, [:])
    XCTAssertEqual(store.doneQuestions.map(\.id), ["b"])
    let prompts = await generator.prompts
    XCTAssertEqual(prompts.count, 1)
    XCTAssertTrue(prompts[0].contains("- t2: Task b"))
  }

  func testSwitchedOffItOnlyLooksForNewTasks() async throws {
    let (store, generator, _) = try makeStore([#"{"items": []}"#])
    store.tracksTime = false
    await store.detectFromTimeline()
    let prompts = await generator.prompts
    XCTAssertEqual(prompts.count, 1)
    XCTAssertFalse(prompts[0].contains("worked_on"))
  }

  func testAfterTheBriefOnlyTheWorkIsMatchedOnceADay() async throws {
    let (store, generator, _) = try makeStore([
      #"{"worked_on": [{"task": "t1", "cards": [2], "finished": false, "evidence": ""}]}"#
    ])
    store.importDocket([])
    store.detectDailyIfNeeded(briefStillPending: true)
    store.detectDailyIfNeeded(briefStillPending: false)
    for _ in 0..<100 where store.tasks.allSatisfy({ $0.seenMinutes.isEmpty }) {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.seenMinutes, [monday: 30])
    XCTAssertNil(store.resultMessage)
    store.detectDailyIfNeeded(briefStillPending: false)
    try await Task.sleep(nanoseconds: 50_000_000)
    let prompts = await generator.prompts
    XCTAssertEqual(prompts.count, 1)
    XCTAssertFalse(prompts[0].contains("\"items\""))
  }

  func testOnlyKnownProjectsAreTakenOver() {
    let answer = """
      {"items": [{"kind": "task", "title": "A", "project": "thesis"},
                 {"kind": "task", "title": "B", "project": "Something new"}]}
      """
    XCTAssertEqual(
      TaskIntelligence.parse(answer, projects: ["Thesis"])?.map(\.project), ["Thesis", nil])
  }
}
