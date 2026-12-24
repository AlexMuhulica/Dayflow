import GRDB
import XCTest

@testable import Dayflow

private final class MemoryTaskPersistence: SmartTaskPersisting {
  var tasks: [String: SmartTask] = [:]
  var dumps: [BrainDump] = []
  func loadTasks() -> [SmartTask] { Array(tasks.values) }
  func save(_ new: [SmartTask]) { for task in new { tasks[task.id] = task } }
  func delete(taskIds: [String]) { taskIds.forEach { tasks[$0] = nil } }
  func save(_ dump: BrainDump) { dumps.append(dump) }
}

private actor ScriptedGenerator: TaskTextGenerating {
  private var answers: [String]
  private(set) var prompts: [String] = []
  init(_ answers: [String]) { self.answers = answers }
  func text(for prompt: String) async throws -> String {
    prompts.append(prompt)
    return answers.isEmpty ? "" : answers.removeFirst()
  }
}

@MainActor
final class SmartTaskTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func makeStore(_ answers: [String] = []) throws
    -> (store: SmartTaskStore, persistence: MemoryTaskPersistence, generator: ScriptedGenerator)
  {
    let suite = "SmartTaskTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let persistence = MemoryTaskPersistence()
    let generator = ScriptedGenerator(answers)
    let store = SmartTaskStore(
      persistence: persistence, intelligence: TaskIntelligence(generator: generator),
      defaults: defaults)
    return (store, persistence, generator)
  }

  private func sample(
    _ estimate: Int, _ actual: Int, area: SmartTaskArea = .coding,
    source: SmartTaskEstimateSource = .ai, daysAgo: Double = 0
  ) -> TaskEstimateSample {
    TaskEstimateSample(
      area: area, source: source, estimatedMinutes: estimate, actualMinutes: actual,
      completedAt: now.addingTimeInterval(-daysAgo * 86_400))
  }

  // MARK: Learning

  func testWithoutExperienceEstimatesStayAsTheyAre() {
    let learner = TaskEstimateLearner(now: now)
    XCTAssertEqual(learner.factor(area: .coding, source: .ai), 1, accuracy: 0.0001)
    XCTAssertEqual(learner.corrected(minutes: 37, area: .coding, source: .ai), 37)
  }

  func testRepeatedOverrunsRaiseEstimatesGradually() {
    let one = TaskEstimateLearner(samples: [sample(30, 60)], now: now)
    let many = TaskEstimateLearner(
      samples: Array(repeating: sample(30, 60), count: 20), now: now)
    let early = one.factor(area: .coding, source: .ai)
    let late = many.factor(area: .coding, source: .ai)
    XCTAssertGreaterThan(early, 1)
    XCTAssertLessThan(early, 1.5)
    XCTAssertEqual(late, 2, accuracy: 0.1)
    XCTAssertEqual(many.corrected(minutes: 60, area: .coding, source: .ai), 115, accuracy: 5)
  }

  func testAreasAndEstimateSourcesAreLearnedSeparately() {
    let learner = TaskEstimateLearner(
      samples: Array(repeating: sample(30, 60, area: .coding), count: 10)
        + Array(repeating: sample(60, 30, area: .admin), count: 10), now: now)
    XCTAssertGreaterThan(learner.factor(area: .coding, source: .ai), 1.5)
    XCTAssertLessThan(learner.factor(area: .admin, source: .ai), 0.75)
    XCTAssertEqual(learner.factor(area: .coding, source: .manual), 1, accuracy: 0.0001)
  }

  func testRecentTasksCountMoreAndOutliersAreLimited() {
    let learner = TaskEstimateLearner(
      samples: Array(repeating: sample(30, 60, daysAgo: 0), count: 5)
        + Array(repeating: sample(60, 30, daysAgo: 365), count: 5), now: now)
    XCTAssertGreaterThan(learner.factor(area: .coding, source: .ai), 1.3)
    let outlier = TaskEstimateLearner(samples: [sample(5, 5_000)], now: now)
    XCTAssertLessThan(outlier.factor(area: .coding, source: .ai), 2)
  }

  func testFinishedTasksTeachNewEstimatesButKeepTheirOriginalNumber() throws {
    let (store, _, _) = try makeStore()
    let items = (0..<8).map { index in
      DailyBriefDocketItem(title: "Task \(index)", estimateMinutes: 30, area: "coding")
    }
    store.importDocket(items)
    for task in store.suggestions.prefix(7) {
      store.accept(task.id)
      store.complete(task.id)
      store.reportDuration(60, for: task.id)
    }
    let last = try XCTUnwrap(store.suggestions.first)
    XCTAssertEqual(last.estimateMinutes, 30)
    XCTAssertGreaterThan(try XCTUnwrap(store.plannedMinutes(for: last)), 45)

    // A time the user set is never changed, only commented on.
    store.setEstimate(30, for: last.id)
    let manual = try XCTUnwrap(store.suggestions.first)
    XCTAssertEqual(store.plannedMinutes(for: manual), 30)
    XCTAssertNil(store.experienceHint(for: manual))
  }

  // MARK: Brain dump

  private let dumpAnswer = """
    Hier ist das Ergebnis:
    ```json
    {"items": [
      {"kind": "task", "title": "Steuer abgeben", "area": "admin", "priority": "high",
       "due": "2027-01-15", "estimate_minutes": "90"},
      {"kind": "note", "title": "Idee: App für {Rezepte}", "estimate_minutes": 20, "due": "bald"},
      {"kind": "task", "title": "  "}
    ]}
    ```
    """

  func testBrainDumpBecomesTasksAndNotesAndCanBeUndone() async throws {
    let (store, persistence, _) = try makeStore([dumpAnswer])
    store.draft = "steuer bis 15.1., idee rezepte app"
    await store.organizeDraft()

    XCTAssertEqual(store.openTasks.map(\.title), ["Steuer abgeben"])
    XCTAssertEqual(store.openTasks.first?.estimateMinutes, 90)
    XCTAssertEqual(store.openTasks.first?.dueDay, "2027-01-15")
    XCTAssertEqual(store.notes.map(\.title), ["Idee: App für {Rezepte}"])
    XCTAssertNil(store.notes.first?.estimateMinutes)
    XCTAssertNil(store.notes.first?.dueDay)
    XCTAssertEqual(store.draft, "")
    XCTAssertEqual(persistence.dumps.count, 1)

    store.undoLastDump()
    XCTAssertTrue(store.tasks.isEmpty)
    XCTAssertTrue(persistence.tasks.isEmpty)
    XCTAssertEqual(store.draft, "steuer bis 15.1., idee rezepte app")
  }

  func testUnreadableAnswersAreRetriedOnceAndKeepTheDraft() async throws {
    let (retried, _, generator) = try makeStore(["Sorry!", dumpAnswer])
    retried.draft = "x"
    await retried.organizeDraft()
    XCTAssertEqual(retried.openTasks.count, 1)
    let count = await generator.prompts.count
    XCTAssertEqual(count, 2)

    let (failed, _, _) = try makeStore(["nope", "nope"])
    failed.draft = "wichtig"
    await failed.organizeDraft()
    XCTAssertEqual(failed.draft, "wichtig")
    XCTAssertNotNil(failed.errorMessage)
    XCTAssertEqual(failed.activity, .idle)
  }

  // MARK: Suggestions

  func testRejectedSuggestionsDoNotComeBack() throws {
    let (store, _, _) = try makeStore()
    store.importDocket([DailyBriefDocketItem(title: "Reply to Anna")])
    store.dismiss(try XCTUnwrap(store.suggestions.first).id)
    store.importDocket([
      DailyBriefDocketItem(title: "reply to anna!"), DailyBriefDocketItem(title: "Book train"),
    ])
    XCTAssertEqual(store.suggestions.map(\.title), ["Book train"])
  }

  // MARK: Storage

  func testTaskSurvivesTheDatabase() throws {
    let queue = try DatabaseQueue()
    var task = SmartTask(title: "Write")
    task.area = .writing
    task.dueDay = "2027-02-01"
    task.estimateMinutes = 40
    task.trackedSeconds = 125
    task.createdAt = now
    let loaded = try queue.write { db -> SmartTask? in
      try SmartTaskSchema.create(in: db)
      try SmartTaskSchema.create(in: db)
      try task.save(db)
      return try SmartTask.fetchOne(db, key: task.id)
    }
    XCTAssertEqual(loaded, task)
    XCTAssertEqual(loaded?.actualMinutes, 2)
  }

  // MARK: Flow

  func testFlowSessionForATaskReportsItsFocusTime() throws {
    FlowAgentSettings.shared.agentEnabled = false
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString).json")
    defer {
      FlowSessionMirror.shared.apply(.idle)
      FlowAgentSettings.shared.agentEnabled = true
      try? FileManager.default.removeItem(at: file)
    }
    let flow = LocalFlowSessionStore(fileURL: file)
    flow.addTask("Unrelated goal")
    flow.alwaysOn = true
    var finished: (id: String, seconds: Int, completed: Bool)?
    flow.onLinkedSessionFinished = { finished = ($0, $1, $2) }

    // After the unrelated goal was added, which is what keeps it out of the session.
    let start = Date().addingTimeInterval(1)
    XCTAssertTrue(flow.startSession(forTask: "t1", title: "Essay", minutes: 30, now: start))
    XCTAssertFalse(flow.startSession(forTask: "t2", title: "Other", minutes: 30, now: start))
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.goals, ["Essay"])
    XCTAssertEqual(FlowSessionMirror.shared.snapshot.sessionEndsAt,
      Int(start.timeIntervalSince1970) + 30 * 60)

    flow.endSession(now: start.addingTimeInterval(1_200))
    XCTAssertEqual(finished?.id, "t1")
    XCTAssertEqual(finished?.seconds, 1_200)
    XCTAssertEqual(finished?.completed, false)
    XCTAssertEqual(flow.tasks.map(\.title), ["Unrelated goal"])
  }
}
