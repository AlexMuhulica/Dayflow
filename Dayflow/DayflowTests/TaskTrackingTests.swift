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
      1: .init(day: monday, minutes: 40, text: "Writing the form — The form was filled in"),
      2: .init(day: monday, minutes: 30, text: "Bank — An invoice is still open until Friday"),
      3: .init(day: tuesday, minutes: 60, text: "Pull request — The fix was merged into main"),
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
    let store = SmartTaskStore(
      persistence: MemoryTasks(list), intelligence: TaskIntelligence(generator: generator),
      defaults: defaults)
    return (store, generator, defaults)
  }

  func testTimeComesFromTheCardsAndIsShared() throws {
    let (store, _, _) = try makeStore()
    let work = [TaskWork(taskID: "a", cards: [1, 3, 99]), TaskWork(taskID: "b", cards: [1])]
    XCTAssertEqual(store.record(work, cards: cards), 2)
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.seenMinutes, [monday: 20, tuesday: 60])
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.workedMinutes, 20)
    XCTAssertEqual(store.record([TaskWork(taskID: "a", cards: [99])], cards: cards), 0)
    store.set(.tracksTime, false)
    XCTAssertEqual(store.record(work, cards: cards), 0)
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.workedMinutes, 20)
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
    let first = TaskWork(taskID: "a", cards: [1], finished: .maybe, evidence: "You sent it.")
    store.record([first], cards: cards)
    XCTAssertEqual(store.doneQuestions.map(\.id), ["a"])
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.status, .open)

    store.answerNotDone("a")
    store.record([first], cards: cards)
    XCTAssertTrue(store.doneQuestions.isEmpty)

    store.record([TaskWork(taskID: "a", cards: [3], finished: .maybe)], cards: cards)
    XCTAssertEqual(store.doneQuestions.map(\.id), ["a"])
    store.complete("a")
    XCTAssertTrue(store.doneQuestions.isEmpty)
  }

  // MARK: - The scout

  private func makeScout(
    _ store: SmartTaskStore, _ generator: ScriptedText, _ defaults: UserDefaults
  )
    -> TaskScout
  {
    let cards = cards
    return TaskScout(
      store: store, intelligence: TaskIntelligence(generator: generator), defaults: defaults,
      activity: { since in
        since == nil
          ? TaskActivity(text: "[1] …", cards: cards, end: Date(timeIntervalSince1970: 1_000_000))
          : TaskActivity()
      })
  }

  private let answer = """
    {"worked_on": [
      {"card": "3", "proof": "the fix was merged", "task": "t2", "finished": "yes", "evidence": "Merged."},
      {"card": 1, "proof": "about a photo", "task": "t1", "finished": "yes", "evidence": "Made up."},
      {"card": 1, "proof": "filled in", "task": "t7"}],
     "items": [
      {"card": 2, "proof": "invoice is still open", "title": "Pay the invoice", "evidence": "Open.",
       "sure": true, "when": "today", "estimate_minutes": 10, "area": "admin", "assist": "none"},
      {"card": 1, "proof": "form was", "title": "Read the form", "evidence": "", "sure": false,
       "when": "today"},
      {"card": 1, "proof": "never said this", "title": "Something else", "evidence": ""}]}
    """

  private let isDone = #"{"left": "", "done": "yes"}"#

  func testOneLookPlansSureTasksSuggestsOthersAndTicksOff() async throws {
    let (store, generator, defaults) = try makeStore([answer, isDone])
    let scout = makeScout(store, generator, defaults)
    var told: SmartTaskStore.AutomaticChanges?
    scout.onChanges = { told = $0 }
    await scout.look(isAsked: false)

    XCTAssertEqual(told?.planned, ["Pay the invoice"])
    XCTAssertEqual(told?.suggested, ["Read the form"])
    XCTAssertEqual(told?.finished, ["Task b"])
    let invoice = try XCTUnwrap(store.tasks.first { $0.title == "Pay the invoice" })
    XCTAssertEqual(invoice.stage, .today)
    let form = try XCTUnwrap(store.suggestions.first)
    XCTAssertEqual(form.stage, .week, "nobody asked for it, so it isn't urgent")
    let done = try XCTUnwrap(store.tasks.first { $0.id == "b" })
    XCTAssertEqual(done.finishedBy, .seen)
    XCTAssertEqual(done.seenMinutes, [tuesday: 60])
    XCTAssertEqual(store.tasks.first { $0.id == "a" }?.seenMinutes, [:], "the quote is made up")

    // The same entries aren't read again.
    await scout.look(isAsked: true)
    let prompts = await generator.prompts
    XCTAssertEqual(prompts.count, 2, "one look, and one question about the finished task")
    XCTAssertTrue(prompts[1].contains("Task b"))
    XCTAssertTrue(prompts[1].contains("The fix was merged into main"))
    XCTAssertNotNil(scout.message)
  }

  func testWhatDayflowDidCanBeTakenBack() async throws {
    let (store, generator, defaults) = try makeStore([answer, isDone])
    await makeScout(store, generator, defaults).look(isAsked: false)
    XCTAssertEqual(Set(store.news().map(\.title)), ["Pay the invoice", "Task b"])
    for task in store.news() { store.undoNews(task.id) }
    XCTAssertTrue(store.news().isEmpty)
    XCTAssertFalse(store.openTasks.contains { $0.title == "Pay the invoice" })
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.status, .open)

    // It isn't ticked off by itself a second time.
    store.apply(
      TaskScoutReport(work: [TaskWork(taskID: "b", cards: [3], finished: .yes)]), cards: cards)
    XCTAssertEqual(store.tasks.first { $0.id == "b" }?.status, .open)
  }

  func testAFinishedStepDoesNotFinishTheTask() async throws {
    let answers = [
      (#"{"left": "Chapter 2", "done": "no"}"#, []), (#"{"left": "", "done": "maybe"}"#, ["b"]),
      (#"{"left": "Chapter 2", "done": "yes"}"#, ["b"]), ("I don't know", ["b"]),
    ]
    for (reply, asksAbout) in answers {
      let (store, generator, defaults) = try makeStore([answer, reply])
      await makeScout(store, generator, defaults).look(isAsked: false)
      let task = try XCTUnwrap(store.tasks.first { $0.id == "b" })
      XCTAssertEqual(task.status, .open, reply)
      XCTAssertEqual(store.doneQuestions.map(\.id), asksAbout, reply)
      XCTAssertEqual(task.seenMinutes, [tuesday: 60], reply)
    }
  }

  func testSwitchedOffNothingHappensByItself() async throws {
    let (store, generator, defaults) = try makeStore([answer, isDone])
    store.set(.sorts, false)
    store.set(.finishes, false)
    await makeScout(store, generator, defaults).look(isAsked: true)
    XCTAssertEqual(Set(store.suggestions.map(\.title)), ["Pay the invoice", "Read the form"])
    XCTAssertEqual(store.doneQuestions.map(\.id), ["b"], "it asks instead")
  }

  func testAFailedLookReadsTheSameEntriesAgain() async throws {
    let (store, generator, defaults) = try makeStore(["I can't", "Still not", answer, isDone])
    let scout = makeScout(store, generator, defaults)
    await scout.look(isAsked: true)
    XCTAssertNil(scout.lookedUntil)
    XCTAssertNotNil(scout.errorMessage)
    await scout.look(isAsked: true)
    XCTAssertNotNil(scout.lookedUntil)
  }

  func testTheModelOnThisMacWaitsForABreak() {
    func isTime(_ hours: Double?, local: Bool = true, idle: Double = 0, focus: Bool = false) -> Bool
    {
      TaskScout.isTime(
        .init(
          sinceLastAttempt: hours.map { $0 * 3600 }, isLocal: local, idleSeconds: idle,
          isSavingPower: false, isInFocusSession: focus))
    }
    XCTAssertFalse(isTime(1.5))
    XCTAssertTrue(isTime(1.5, idle: 120))
    XCTAssertFalse(isTime(0.5, idle: 120))
    XCTAssertTrue(isTime(3.1))
    XCTAssertFalse(isTime(3.1, idle: 120, focus: true))
    XCTAssertFalse(isTime(1.5, local: false, idle: 120))
    XCTAssertTrue(isTime(2.5, local: false))
  }

  func testTypedTasksAreJudgedButWhatTheUserSetStays() async throws {
    let (store, _, defaults) = try makeStore()
    let a = try XCTUnwrap(store.quickAdd("Write to Anna")).id
    let b = try XCTUnwrap(store.quickAdd("Buy milk")).id
    store.change(b) {
      $0.estimateMinutes = 5
      $0.stage = .later
    }
    let names = store.unassessed().map(\.id)
    let entries = names.enumerated().map {
      #"{"task": "t\#($0.offset + 1)", "estimate_minutes": 20, "when": "today", "area": "communication", "assist": "email"}"#
    }
    let generator = ScriptedText(["{\"tasks\": [\(entries.joined(separator: ","))]}"])
    let scout = makeScout(store, generator, defaults)
    await scout.assessNew()
    await scout.assessNew()
    XCTAssertEqual(store.tasks.first { $0.id == a }?.stage, .week)
    XCTAssertEqual(store.tasks.first { $0.id == a }?.assist, .email)
    XCTAssertEqual(store.tasks.first { $0.id == b }?.estimateMinutes, 5)
    XCTAssertEqual(store.tasks.first { $0.id == b }?.stage, .later)
    let prompts = await generator.prompts
    XCTAssertEqual(prompts.count, 1)
  }

  func testTheLargestFittingModelOfTheBestFamilyIsUsed() {
    typealias Candidate = LocalTextModel.Candidate
    let memory = 16 * 1_073_741_824.0
    let installed = [
      Candidate(name: "llama3.2:latest", bytes: 2e9, billions: 3.2),
      Candidate(name: "gemma4:26b", bytes: 16e9, billions: 26),
      Candidate(name: "gemma4:12b", bytes: 8e9, billions: 12),
      Candidate(name: "qwen/qwen3.5-9b"),
    ]
    XCTAssertEqual(LocalTextModel.best(installed, memory: memory), "gemma4:12b")
    XCTAssertEqual(LocalTextModel.best([installed[3]], memory: memory), "qwen/qwen3.5-9b")
    XCTAssertNil(LocalTextModel.best([installed[0]], memory: memory))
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
