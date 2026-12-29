import XCTest

@testable import Dayflow

private final class MemoryPersistence: SmartTaskPersisting, TaskResultPersisting {
  var tasks: [SmartTask]
  init(_ tasks: [SmartTask]) { self.tasks = tasks }
  func loadTasks() -> [SmartTask] { tasks }
  func save(_ tasks: [SmartTask]) {}
  func delete(taskIds: [String]) {}
  func save(_ dump: BrainDump) {}
  func loadTaskResults() -> [TaskResult] { [] }
  func save(_ result: TaskResult) {}
  func deleteTaskResult(taskId: String) {}
}

private actor ScriptedAnswers: TaskAssistGenerating {
  nonisolated let canSearchWeb = false
  private var answers: [String]
  private(set) var prompts: [String] = []
  init(_ answers: [String]) { self.answers = answers }
  func json(prompt: String, schema: [String: Any], webSearch: Bool) async throws -> Data {
    prompts.append(prompt)
    guard !answers.isEmpty else { throw URLError(.timedOut) }
    return Data(answers.removeFirst().utf8)
  }
}

@MainActor
private final class OpenCalendar: PlanCalendar {
  var access = PlanCalendarAccess.granted
  var events: [String: PlanEvent] = [:]
  private var nextID = 0
  func requestAccess() async -> Bool { true }
  func prepare(existingID: String?) throws -> String { "dayflow" }
  func isAvailable(_ calendarID: String) -> Bool { true }
  func otherCalendars(than calendarID: String?) -> [PlanCalendarInfo] { [] }
  func busyTimes(from: Date, to: Date, calendarID: String, ignoring: Set<String>)
    -> [PlanBusyTime]
  { [] }
  func plannedEvents(from: Date, to: Date, calendarID: String) -> [PlanEvent] {
    Array(events.values)
  }
  func save(_ block: PlanBlock, eventID: String?, calendarID: String) throws -> String {
    nextID += 1
    let id = eventID ?? "event\(nextID)"
    events[id] = PlanEvent(
      id: id, blockID: block.id, title: block.title, start: block.start, end: block.end)
    return id
  }
  func remove(eventID: String, calendarID: String) { events[eventID] = nil }
}

@MainActor
final class AssistantStoreTests: XCTestCase {
  private let calendar = OpenCalendar()

  /// Monday, 4 January 2027 is day 0.
  private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
  }

  private func makeStore(_ answers: [String]) async throws
    -> (AssistantStore, SmartTaskStore, PlanStore, ScriptedAnswers)
  {
    let suite = "AssistantStoreTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let list = ["Essay", "Taxes"].enumerated().map { index, title in
      var task = SmartTask(id: title, title: title)
      task.estimateMinutes = 60
      task.estimateSource = .manual
      task.createdAt = at(-1, 8, index)
      return task
    }
    let persistence = MemoryPersistence(list)
    let tasks = SmartTaskStore(persistence: persistence, defaults: defaults)
    let plan = PlanStore(
      tasks: tasks, calendarAccess: calendar, fileURL: nil, isFlowRunning: { false })
    await plan.turnOn(now: at(0, 8))
    let generator = ScriptedAnswers(answers)
    let assist = TaskAssistStore(
      tasks: tasks, persistence: persistence, generator: generator, recentCards: { [] })
    let store = AssistantStore(
      tasks: tasks, plan: plan, assist: assist, generator: generator, startFocus: { _, _ in true })
    return (store, tasks, plan, generator)
  }

  func testADayOffClearsTheDayAndUndoBringsItBack() async throws {
    let (store, _, plan, _) = try await makeStore([
      #"{"reply": "Enjoy it.", "actions": [{"type": "day_off", "day": "2027-01-04"}]}"#
    ])
    let before = plan.state.blocks
    await store.send("Today I'm off", now: at(0, 8))
    XCTAssertTrue(plan.state.blocks.allSatisfy { $0.start > at(1, 0) })
    let answer = try XCTUnwrap(store.messages.last)
    XCTAssertEqual(answer.text, "Enjoy it.")
    XCTAssertEqual(answer.done.count, 1)
    XCTAssertTrue(answer.canUndo)

    store.undo(now: at(0, 8, 1))
    XCTAssertEqual(plan.state.blocks.map(\.start), before.map(\.start))
    XCTAssertTrue(plan.settings.daysOff.isEmpty)
    XCTAssertEqual(Set(calendar.events.values.map(\.start)), Set(before.map(\.start)))
    XCTAssertFalse(store.messages.contains { $0.canUndo })
  }

  func testSeveralActionsInOneSentence() async throws {
    let (store, tasks, plan, _) = try await makeStore([
      """
      {"reply": "", "actions": [
        {"type": "plan_at", "task": "t1", "start": "2027-01-05 10:00", "minutes": 0},
        {"type": "add_task", "title": "Call the bank", "day": "2027-01-08", "minutes": 15,
         "priority": "high", "kind": "none"},
        {"type": "edit_task", "task": "t2", "title": "", "day": "2027-01-06", "minutes": 0}]}
      """
    ])
    await store.send("…", now: at(0, 8))
    XCTAssertEqual(
      plan.state.blocks.filter { $0.taskId == "Essay" }.map(\.start), [at(1, 10)])
    XCTAssertEqual(tasks.tasks.first { $0.id == "Taxes" }?.dueDay, "2027-01-06")
    XCTAssertEqual(tasks.tasks.first { $0.id == "Taxes" }?.title, "Taxes")
    XCTAssertEqual(tasks.tasks.first { $0.id == "Taxes" }?.estimateMinutes, 60)
    let added = try XCTUnwrap(tasks.tasks.first { $0.title == "Call the bank" })
    XCTAssertTrue(plan.state.blocks.contains { $0.taskId == added.id })
    XCTAssertEqual(store.messages.last?.done.count, 3)

    store.undo(now: at(0, 8, 1))
    XCTAssertEqual(tasks.tasks.count, 2)
    XCTAssertNil(tasks.tasks.first { $0.id == "Taxes" }?.dueDay)
    XCTAssertFalse(plan.state.blocks.contains { $0.taskId == added.id })
  }

  func testNonsenseIsReportedAndDoesNothing() async throws {
    let (store, tasks, plan, _) = try await makeStore([
      """
      {"reply": "Done", "actions": [
        {"type": "send_email", "task": "t1"}, {"type": "complete_task", "task": "t99"},
        {"type": "work_hours", "start": "18:00", "end": "09:00"},
        {"type": "plan_at", "task": "t1", "start": "2020-01-01 10:00"}]}
      """
    ])
    let state = plan.state
    await store.send("…", now: at(0, 8))
    XCTAssertEqual(plan.state.blocks, state.blocks)
    XCTAssertEqual(plan.settings, state.settings)
    XCTAssertEqual(tasks.openTasks.count, 2)
    XCTAssertEqual(store.messages.last?.done.count, 1)
    XCTAssertEqual(store.messages.last?.canUndo, false)
  }

  func testAQuestionIsAnsweredWithTheConversationSoFar() async throws {
    let (store, _, _, generator) = try await makeStore([
      #"{"reply": "The essay.", "actions": []}"#, #"{"reply": "At nine.", "actions": []}"#,
    ])
    await store.send("What is first?", now: at(0, 8))
    await store.send("When?", now: at(0, 8))
    let prompts = await generator.prompts
    XCTAssertTrue(prompts[0].contains("t1: Essay, 60 min"))
    XCTAssertTrue(prompts[1].contains("They: What is first?\nYou: The essay."))
    XCTAssertEqual(store.messages.last?.text, "At nine.")
    await store.send("And now?", now: at(0, 8))
    XCTAssertEqual(store.messages.last?.isError, true)
    XCTAssertFalse(store.isThinking)
  }

  func testMorningComesOnceOnWorkdays() {
    let settings = PlanSettings()
    XCTAssertTrue(MorningOverview.isTime(at(0, 9), settings: settings, lastDay: "2027-01-03"))
    XCTAssertFalse(MorningOverview.isTime(at(0, 9), settings: settings, lastDay: "2027-01-04"))
    XCTAssertFalse(MorningOverview.isTime(at(0, 7), settings: settings, lastDay: nil))
    XCTAssertFalse(MorningOverview.isTime(at(0, 14), settings: settings, lastDay: nil))
    XCTAssertFalse(MorningOverview.isTime(at(5, 9), settings: settings, lastDay: nil))
  }

  func testOffersOnlyWhereHelpWasJudgedToFit() async throws {
    let (_, tasks, _, _) = try await makeStore([])
    XCTAssertTrue(DayOverview.offers(among: tasks.openTasks, results: [:]).isEmpty)
    tasks.change("Essay") { $0.assist = .prepare }
    tasks.change("Taxes") { $0.assist = TaskAssistKind.none }
    XCTAssertEqual(DayOverview.offers(among: tasks.openTasks, results: [:]).map(\.id), ["Essay"])
    let result = TaskResult(taskId: "Essay", kind: .prepare)
    XCTAssertTrue(DayOverview.offers(among: tasks.openTasks, results: ["Essay": result]).isEmpty)
  }
}
