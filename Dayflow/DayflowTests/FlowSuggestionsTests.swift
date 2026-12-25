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

@MainActor
private final class FreeCalendar: PlanCalendar {
  var access = PlanCalendarAccess.granted
  func requestAccess() async -> Bool { true }
  func prepare(existingID: String?) throws -> String { "dayflow" }
  func isAvailable(_ calendarID: String) -> Bool { true }
  func otherCalendars(than calendarID: String?) -> [PlanCalendarInfo] { [] }
  func busyTimes(from: Date, to: Date, calendarID: String, ignoring: Set<String>)
    -> [PlanBusyTime]
  { [] }
  private var events: [String: PlanEvent] = [:]
  func plannedEvents(from: Date, to: Date, calendarID: String) -> [PlanEvent] {
    Array(events.values)
  }
  func save(_ block: PlanBlock, eventID: String?, calendarID: String) throws -> String {
    let id = eventID ?? block.id
    events[id] = PlanEvent(
      id: id, blockID: block.id, title: block.title, start: block.start, end: block.end)
    return id
  }
  func remove(eventID: String, calendarID: String) { events[eventID] = nil }
}

@MainActor
final class FlowSuggestionsTests: XCTestCase {
  /// Monday, 4 January 2027.
  private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4, hour: hour, minute: minute))!
  }

  private func task(
    _ id: String, _ stage: TaskStage = .inbox, due: String? = nil,
    status: SmartTaskStatus = .open
  ) -> SmartTask {
    var task = SmartTask(id: id, title: id)
    task.stage = stage
    task.stageDay = stage == .today ? "2027-01-04" : nil
    task.dueDay = due
    task.status = status
    task.estimateMinutes = 60
    return task
  }

  private func makeStores(_ tasks: [SmartTask]) throws -> (PlanStore, SmartTaskStore) {
    let suite = "FlowSuggestionsTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = SmartTaskStore(persistence: MemoryTasks(tasks), defaults: defaults)
    let plan = PlanStore(
      tasks: store, calendarAccess: FreeCalendar(), fileURL: nil, isFlowRunning: { false })
    return (plan, store)
  }

  private func makeFlow() -> LocalFlowSessionStore {
    FlowAgentSettings.shared.agentEnabled = false
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("flow-\(UUID().uuidString).json")
    addTeardownBlock { @MainActor in
      FlowSessionMirror.shared.apply(.idle)
      FlowAgentSettings.shared.agentEnabled = true
      try? FileManager.default.removeItem(at: file)
    }
    return LocalFlowSessionStore(fileURL: file)
  }

  // MARK: What is suggested

  func testWhatIsClosestComesFirstAndAFindKeepsItsPlace() throws {
    let (plan, store) = try makeStores([
      task("inbox"), task("week", .week), task("later", .later), task("today", .today),
      task("due", .week, due: "2027-01-05"), task("found", status: .suggested),
    ])
    let all = FlowSuggestion.current(tasks: store, plan: plan, now: at(9))
    XCTAssertEqual(all.map(\.taskID), ["due", "today", "week", "found"])
    XCTAssertEqual(
      all.map(\.reason), [.due(day: "2027-01-05"), .chosenForToday, .thisWeek, .found])

    let rest = FlowSuggestion.current(
      tasks: store, plan: plan, goals: ["due", "today", "found"], now: at(9))
    XCTAssertEqual(rest.map(\.taskID), ["week", "inbox"], "Later is left alone")
  }

  func testTheCalendarPlanLeadsWithTheTimeThatIsLeft() async throws {
    let (plan, store) = try makeStores([task("other", .week), task("essay", .week)])
    await plan.turnOn(now: at(8))
    plan.place(taskID: "essay", title: "essay", start: at(14), minutes: 60, now: at(8))
    plan.place(taskID: "other", title: "other", start: at(16), minutes: 60, now: at(8))

    let before = FlowSuggestion.current(tasks: store, plan: plan, now: at(13))
    XCTAssertEqual(before.first?.reason, .planned(at: at(14)))
    XCTAssertEqual(before.first?.minutes, 60)

    let during = FlowSuggestion.current(tasks: store, plan: plan, now: at(14, 20))
    XCTAssertEqual(during.map(\.taskID), ["essay", "other"])
    XCTAssertEqual(during.first?.reason, .running(until: at(15)))
    XCTAssertEqual(during.first?.minutes, 40)
  }

  func testPickingAFindMakesItATaskForToday() throws {
    let (plan, store) = try makeStores([task("found", status: .suggested), task("week", .week)])
    for suggestion in FlowSuggestion.current(tasks: store, plan: plan, now: at(9)) {
      suggestion.settle(in: store, plan: plan, now: at(9))
    }
    XCTAssertEqual(store.tasks.first { $0.id == "found" }?.status, .open)
    XCTAssertEqual(store.tasks.first { $0.id == "found" }?.currentStage(now: at(9)), .today)
    XCTAssertEqual(store.tasks.first { $0.id == "week" }?.currentStage(now: at(9)), .week)
  }

  // MARK: Tasks as goals

  func testATaskAsTheOnlyGoalGetsTheTime() {
    let flow = makeFlow()
    var finished: [(id: String, seconds: Int, completed: Bool)] = []
    flow.onLinkedSessionFinished = { finished.append(($0, $1, $2)) }
    flow.addGoal(forTask: "t1", title: "Essay")
    flow.addGoal(forTask: "t1", title: "Essay")
    XCTAssertEqual(flow.tasks.count, 1)
    XCTAssertFalse(flow.sharesTimeAmongGoals)

    flow.durationMinutes = 45
    flow.startSession(now: at(9))
    XCTAssertEqual(flow.activeLinkedTaskID, "t1")
    XCTAssertEqual(
      FlowSessionMirror.shared.snapshot.sessionEndsAt, Int(at(9, 45).timeIntervalSince1970))
    flow.endSession(now: at(9, 30))
    XCTAssertEqual(finished.map(\.id), ["t1"])
    XCTAssertEqual(finished.map(\.seconds), [1_800])
    XCTAssertTrue(flow.tasks.isEmpty)
  }

  func testSeveralGoalsShareTheTimeSoOnlyWhatIsDoneIsReported() {
    let flow = makeFlow()
    var finished: [(id: String, seconds: Int, completed: Bool)] = []
    flow.onLinkedSessionFinished = { finished.append(($0, $1, $2)) }
    flow.addTask("My own goal")
    flow.addGoal(forTask: "t1", title: "Essay")
    flow.addGoal(forTask: "t2", title: "Slides")
    XCTAssertTrue(flow.sharesTimeAmongGoals)

    flow.startSession(now: at(9))
    XCTAssertEqual(
      FlowSessionMirror.shared.snapshot.goals, ["My own goal", "Essay", "Slides"])
    flow.toggleTask(flow.tasks[1].id)
    XCTAssertTrue(finished.isEmpty)
    flow.endSession(now: at(10))
    XCTAssertEqual(finished.map(\.id), ["t1"])
    XCTAssertEqual(finished.map(\.seconds), [0])
    XCTAssertEqual(finished.map(\.completed), [true])
    XCTAssertEqual(flow.tasks.map(\.title), ["My own goal"])
  }

  func testGoalsFollowTheTasksTab() {
    let flow = makeFlow()
    var finished: [String] = []
    flow.onLinkedSessionFinished = { id, _, completed in if completed { finished.append(id) } }
    flow.addTask("My own goal")
    for id in ["t1", "t2", "t3"] { flow.addGoal(forTask: id, title: id) }

    flow.followTasks(["t1": "New name", "t2": "t2"])
    XCTAssertEqual(flow.tasks.map(\.title), ["My own goal", "New name", "t2"])

    flow.toggleTask(flow.tasks[2].id)
    XCTAssertEqual(finished, ["t2"])
    XCTAssertEqual(flow.tasks.map(\.title), ["My own goal", "New name"])
  }
}
