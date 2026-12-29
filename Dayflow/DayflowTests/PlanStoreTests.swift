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
private final class FakeCalendar: PlanCalendar {
  var access = PlanCalendarAccess.notAsked
  var allowsAccess = true
  var exists = false
  var events: [String: PlanEvent] = [:]
  var busy: [PlanBusyTime] = []
  var writes = 0
  private var nextID = 0

  func requestAccess() async -> Bool {
    access = allowsAccess ? .granted : .denied
    return allowsAccess
  }
  func prepare(existingID: String?) throws -> String {
    exists = true
    return "dayflow"
  }
  func isAvailable(_ calendarID: String) -> Bool { exists }
  func otherCalendars(than calendarID: String?) -> [PlanCalendarInfo] { [] }
  func busyTimes(from: Date, to: Date, calendarID: String, ignoring: Set<String>)
    -> [PlanBusyTime]
  { busy }
  func plannedEvents(from: Date, to: Date, calendarID: String) -> [PlanEvent] {
    Array(events.values)
  }
  func save(_ block: PlanBlock, eventID: String?, calendarID: String) throws -> String {
    writes += 1
    nextID += 1
    let id = eventID ?? "event\(nextID)"
    events[id] = PlanEvent(
      id: id, blockID: block.id, title: block.title, start: block.start, end: block.end)
    return id
  }
  func remove(eventID: String, calendarID: String) { events[eventID] = nil }
}

@MainActor
final class PlanStoreTests: XCTestCase {
  private let access = FakeCalendar()
  private var isFlowRunning = false

  /// Monday, 4 January 2027 is day 0.
  private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
  }

  private func makeStore(_ tasks: [(String, Int)]) throws -> (PlanStore, SmartTaskStore) {
    let suite = "PlanStoreTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let list = tasks.map { id, minutes in
      var task = SmartTask(id: id, title: id)
      task.estimateMinutes = minutes
      task.estimateSource = .manual
      task.stage = .week
      return task
    }
    let taskStore = SmartTaskStore(persistence: MemoryTasks(list), defaults: defaults)
    let store = PlanStore(
      tasks: taskStore, calendarAccess: access, fileURL: nil,
      isFlowRunning: { [unowned self] in self.isFlowRunning })
    return (store, taskStore)
  }

  private func moveEvent(of block: PlanBlock, to start: Date) throws {
    let id = try XCTUnwrap(access.events.values.first { $0.blockID == block.id }?.id)
    access.events[id]?.start = start
    access.events[id]?.end = start.addingTimeInterval(Double(block.minutes) * 60)
  }

  func testNothingHappensUntilTurnedOnAndWithoutAccess() async throws {
    let (store, _) = try makeStore([("a", 60)])
    store.refresh(now: at(0, 8))
    XCTAssertTrue(access.events.isEmpty)
    access.allowsAccess = false
    await store.turnOn(now: at(0, 8))
    XCTAssertFalse(store.isOn)
    XCTAssertEqual(store.problem, .noAccess)
    XCTAssertTrue(access.events.isEmpty)
  }

  func testWritesOnceAndSettlesDown() async throws {
    let (store, _) = try makeStore([("a", 60), ("b", 60)])
    await store.turnOn(now: at(0, 8))
    XCTAssertEqual(access.events.count, 2)
    let writes = access.writes
    store.refresh(now: at(0, 8, 10))
    store.refresh(now: at(0, 8, 20))
    XCTAssertEqual(access.writes, writes)
    XCTAssertEqual(store.state.batches.count, 1)
  }

  func testANewEventMovesTheBlockAndTellsOnceAndUndoBringsItBack() async throws {
    let (store, _) = try makeStore([("a", 60)])
    var told: [PlanBatch] = []
    store.onChange = { told.append($0) }
    await store.turnOn(now: at(0, 8))
    XCTAssertTrue(told.isEmpty)
    let original = store.state.blocks[0]
    access.busy = [PlanBusyTime(title: "Dentist", start: original.start, end: original.end)]
    store.refresh(now: at(0, 8, 5))
    store.refresh(now: at(0, 8, 10))
    XCTAssertEqual(told.count, 1)
    XCTAssertEqual(told.first?.changes.first?.reason, .conflict("Dentist"))
    XCTAssertNotEqual(store.state.blocks[0].start, original.start)
    XCTAssertEqual(access.events.count, 1)

    store.undo(now: at(0, 8, 15))
    store.refresh(now: at(0, 8, 20))
    XCTAssertEqual(store.state.blocks.map(\.start), [original.start])
    XCTAssertEqual(access.events.values.map(\.start), [original.start])
    XCTAssertNil(store.undoableBatch)
    XCTAssertEqual(told.count, 1)
  }

  func testAMovedEventStaysWhereTheUserPutIt() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    try moveEvent(of: store.state.blocks[0], to: at(0, 20))
    store.refresh(now: at(0, 8, 5))
    store.refresh(now: at(0, 8, 10))
    XCTAssertEqual(store.state.blocks.map(\.start), [at(0, 20)])
    XCTAssertTrue(store.state.blocks[0].isPinned)
    XCTAssertEqual(access.events.values.map(\.start), [at(0, 20)])
  }

  func testResizingTheOnlyBlockChangesTheDurationInsteadOfAddingAnother() async throws {
    let (store, tasks) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    let block = store.state.blocks[0]
    store.move(block.id, to: block.start, minutes: 30, now: at(0, 8))
    XCTAssertEqual(store.state.blocks.map(\.minutes), [30])
    XCTAssertEqual(tasks.tasks[0].estimateMinutes, 30)
    store.move(block.id, to: at(1, 15), now: at(0, 8))
    XCTAssertEqual(store.state.blocks.map(\.start), [at(1, 15)])
    XCTAssertEqual(tasks.tasks[0].estimateMinutes, 30)
  }

  func testADeletedEventDoesNotComeBackThatDay() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    access.events = [:]
    store.refresh(now: at(0, 8, 5))
    XCTAssertGreaterThanOrEqual(store.state.blocks[0].start, at(1, 9))
    XCTAssertEqual(access.events.count, 1)
  }

  func testAMissingCalendarIsNotTakenForDeletedBlocks() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    let blocks = store.state.blocks
    access.exists = false
    access.events = [:]
    store.refresh(now: at(0, 8, 5))
    XCTAssertEqual(store.problem, .calendarMissing)
    XCTAssertEqual(store.state.blocks, blocks)
  }

  func testTheUsersOwnEventInDayflowsCalendarIsNeverRemoved() async throws {
    let (store, _) = try makeStore([("a", 60)])
    access.events["mine"] = PlanEvent(
      id: "mine", blockID: nil, title: "Mine", start: at(0, 15), end: at(0, 16))
    await store.turnOn(now: at(0, 8))
    store.refresh(now: at(0, 8, 5))
    store.turnOff(now: at(0, 8, 10))
    XCTAssertEqual(Array(access.events.keys), ["mine"])
  }

  func testWorkedTimeStaysAndOnlyTheRestIsPlannedAgain() async throws {
    let (store, tasks) = try makeStore([("a", 90)])
    await store.turnOn(now: at(0, 8))
    let first = store.state.blocks[0]
    tasks.recordFocus(taskId: "a", seconds: 3000, completed: false)
    store.recordFocus(taskId: "a", seconds: 3000, now: first.end.addingTimeInterval(-60))
    store.refresh(now: first.end.addingTimeInterval(60))
    // 40 minutes are left, planned in quarter hours.
    XCTAssertEqual(store.state.blocks.reduce(0) { $0 + $1.minutes }, 45)
    XCTAssertEqual(access.events.count, 2)
    XCTAssertTrue(access.events.values.contains { $0.start == first.start })
  }

  func testAFinishedTaskFreesItsTimeWithoutNews() async throws {
    let (store, tasks) = try makeStore([("a", 60), ("b", 60)])
    await store.turnOn(now: at(0, 8))
    var told = 0
    store.onChange = { _ in told += 1 }
    tasks.complete("b")
    store.refresh(now: at(0, 8, 5))
    XCTAssertEqual(store.state.blocks.map(\.taskId), ["a"])
    XCTAssertEqual(access.events.count, 1)
    XCTAssertEqual(told, 0)
  }

  func testNothingMovesDuringAFlowSession() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    let block = store.state.blocks[0]
    isFlowRunning = true
    access.busy = [PlanBusyTime(title: "Call", start: block.start, end: block.end)]
    store.refresh(now: at(0, 8, 5))
    XCTAssertEqual(store.state.blocks, [block])
    isFlowRunning = false
    store.refresh(now: at(0, 8, 10))
    XCTAssertNotEqual(store.state.blocks, [block])
  }

  func testDayOffSkipTodayAndExclusion() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    store.setDayOff("2027-01-04", true, now: at(0, 8))
    XCTAssertGreaterThanOrEqual(store.state.blocks[0].start, at(1, 9))
    store.setDayOff("2027-01-04", false, now: at(0, 8))
    store.move(store.state.blocks[0].id, to: at(0, 10), now: at(0, 8))
    XCTAssertEqual(store.state.blocks[0].start, at(0, 10))
    store.skipToday("a", now: at(0, 8))
    XCTAssertGreaterThanOrEqual(store.state.blocks[0].start, at(1, 9))
    store.setExcluded("a", true, now: at(0, 8))
    XCTAssertTrue(store.state.blocks.isEmpty)
    XCTAssertTrue(access.events.isEmpty)
  }

  func testABlockIsAnnouncedOnceWhenItStarts() async throws {
    let (store, _) = try makeStore([("a", 60)])
    await store.turnOn(now: at(0, 8))
    var announced: [String] = []
    store.onBlockStart = { announced.append($0.taskId) }
    let start = store.state.blocks[0].start
    store.tick(now: start.addingTimeInterval(-30))
    store.tick(now: start.addingTimeInterval(30))
    store.tick(now: start.addingTimeInterval(90))
    XCTAssertEqual(announced, ["a"])
  }
}
