import GRDB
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
final class TaskBoardTests: XCTestCase {
  /// Monday, 4 January 2027 is day 0.
  private func at(_ day: Int, _ hour: Int = 8) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour))!
  }
  private func day(_ offset: Int) -> String { TaskFormat.day(from: at(offset)) }

  private func makeStores(_ tasks: [SmartTask]) throws -> (PlanStore, SmartTaskStore) {
    let suite = "TaskBoardTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = SmartTaskStore(persistence: MemoryTasks(tasks), defaults: defaults)
    let plan = PlanStore(
      tasks: store, calendarAccess: FreeCalendar(), fileURL: nil, isFlowRunning: { false })
    return (plan, store)
  }

  private func task(_ id: String, _ stage: TaskStage = .inbox, due: Int? = nil) -> SmartTask {
    var task = SmartTask(id: id, title: id)
    task.stage = stage
    task.dueDay = due.map(day)
    return task
  }

  // MARK: - Stages

  func testTodayEndsAtMidnightAndLaterEndsWhenItIsDue() throws {
    let (_, store) = try makeStores([task("a")])
    store.move("a", to: .today, now: at(0))
    XCTAssertEqual(store.tasks[0].currentStage(now: at(0, 23)), .today)
    XCTAssertEqual(store.tasks[0].currentStage(now: at(1)), .week)
    XCTAssertTrue(store.tasks[0].isLeftOver(now: at(1)))

    let later = task("b", .later, due: 5)
    XCTAssertEqual(later.currentStage(now: at(0)), .later)
    XCTAssertEqual(later.currentStage(now: at(4)), .week)
  }

  func testOnlyDecidedAndPressingTasksArePlanned() async throws {
    let (plan, store) = try makeStores([
      task("inbox"), task("later", .later), task("week", .week), task("due", due: 1),
    ])
    await plan.turnOn(now: at(0))
    XCTAssertEqual(Set(plan.state.blocks.map(\.taskId)), ["week", "due"])

    plan.decide("inbox", .today, now: at(0))
    let block = try XCTUnwrap(plan.state.blocks.first { $0.taskId == "inbox" })
    XCTAssertTrue(Calendar.current.isDate(block.start, inSameDayAs: at(0)))

    plan.decide("inbox", .week, now: at(0))
    XCTAssertEqual(store.tasks.first { $0.id == "inbox" }?.stage, .week)
    let moved = try XCTUnwrap(plan.state.blocks.first { $0.taskId == "inbox" })
    XCTAssertFalse(Calendar.current.isDate(moved.start, inSameDayAs: at(0)))

    plan.decide("inbox", .later, now: at(0))
    XCTAssertFalse(plan.state.blocks.contains { $0.taskId == "inbox" })
  }

  func testATaskDueSoonCannotWaitForLater() throws {
    let (plan, store) = try makeStores([task("a", .week, due: 1)])
    XCTAssertEqual(plan.decide("a", .later, now: at(0)), .dueSoon("a"))
    XCTAssertEqual(store.tasks[0].stage, .week)
  }

  func testNotTodayTakesItOffTodayAndTodayBringsItBack() async throws {
    let (plan, store) = try makeStores([task("a")])
    await plan.turnOn(now: at(0))
    plan.decide("a", .today, now: at(0))
    plan.skipToday("a", now: at(0))
    XCTAssertEqual(store.tasks[0].stage, .week)
    XCTAssertFalse(
      plan.state.blocks.contains { Calendar.current.isDate($0.start, inSameDayAs: at(0)) })
    plan.decide("a", .today, now: at(0))
    XCTAssertTrue(
      plan.state.blocks.contains { Calendar.current.isDate($0.start, inSameDayAs: at(0)) })
  }

  func testChoosingATimeDecidesTheTask() async throws {
    var short = task("a")
    short.estimateMinutes = 60
    short.estimateSource = .manual
    let (plan, store) = try makeStores([short])
    await plan.turnOn(now: at(0))
    plan.place(taskID: "a", title: "a", start: at(2, 14), minutes: nil, now: at(0))
    XCTAssertEqual(plan.state.blocks.map(\.minutes), [60])
    XCTAssertEqual(store.tasks[0].stage, .week)
    XCTAssertEqual(plan.state.blocks.map(\.start), [at(2, 14)])
  }

  func testTheStageFollowsTheTimeInTheCalendar() async throws {
    let (plan, store) = try makeStores([task("a", .later)])
    await plan.turnOn(now: at(0))
    plan.place(taskID: "a", title: "a", start: at(0, 15), minutes: 60, now: at(0))
    XCTAssertEqual(store.tasks[0].currentStage(now: at(0)), .today)

    let block = try XCTUnwrap(plan.state.blocks.first)
    plan.move(block.id, to: at(3, 10), now: at(0))
    XCTAssertEqual(store.tasks[0].currentStage(now: at(0)), .week)
    XCTAssertEqual(plan.state.blocks.map(\.start), [at(3, 10)])
    XCTAssertTrue(plan.tooTight.isEmpty)
  }

  func testDecidingAcceptsASuggestion() throws {
    var found = task("a")
    found.status = .suggested
    let (plan, store) = try makeStores([found])
    XCTAssertEqual(store.unsorted(now: at(0)).map(\.id), ["a"])
    plan.decide("a", .week, now: at(0))
    XCTAssertEqual(store.tasks[0].status, .open)
    XCTAssertTrue(store.unsorted(now: at(0)).isEmpty)
  }

  // MARK: - Matrix

  func testTheMatrixFollowsDueDatesAndMoves() throws {
    let (_, store) = try makeStores([task("a", due: 2), task("b")])
    XCTAssertEqual(store.open(in: .handOff, now: at(0)).map(\.id), ["a"])
    XCTAssertEqual(store.open(in: .letGo, now: at(0)).map(\.id), ["b"])

    XCTAssertNil(store.move("b", to: .doNow, now: at(0)))
    XCTAssertEqual(store.open(in: .doNow, now: at(0)).map(\.id), ["b"])
    XCTAssertNil(store.move("b", to: .schedule, now: at(0)))
    XCTAssertEqual(store.open(in: .schedule, now: at(0)).map(\.id), ["b"])

    // The importance changes, but a close due date stays urgent.
    XCTAssertEqual(store.move("a", to: .schedule, now: at(0)), .dueSoon("a"))
    XCTAssertEqual(store.open(in: .doNow, now: at(0)).map(\.id), ["a"])
  }

  func testProposals() {
    XCTAssertEqual(task("a", due: 1).proposedStage(now: at(0)), .today)
    XCTAssertEqual(task("a", due: 6).proposedStage(now: at(0)), .week)
    XCTAssertEqual(task("a").proposedStage(now: at(0)), .later)
    var important = task("a")
    important.setImportant(true)
    XCTAssertEqual(important.proposedStage(now: at(0)), .week)
  }

  // MARK: - Typing a task

  private func parse(_ text: String) -> QuickTask {
    TaskQuickParser(now: at(0), projects: ["Bachelorarbeit"]).parse(text)
  }

  func testQuickEntryReadsTheEndOfTheLine() {
    XCTAssertEqual(
      parse("Kapitel 3 schreiben bis Freitag 2h ! #bachelorarbeit"),
      QuickTask(
        title: "Kapitel 3 schreiben", dueDay: day(4), minutes: 120, isImportant: true,
        project: "Bachelorarbeit"))
    XCTAssertEqual(
      parse("Call the office tomorrow 15 min"),
      QuickTask(title: "Call the office", dueDay: day(1), minutes: 15))
    XCTAssertEqual(parse("Mail an Anna heute"), QuickTask(title: "Mail an Anna", isToday: true))
    XCTAssertEqual(
      parse("Mail an Anna bis heute"), QuickTask(title: "Mail an Anna", dueDay: day(0)))
    XCTAssertEqual(
      parse("Lesen 1,5 Std. 14.2."), QuickTask(title: "Lesen", dueDay: "2027-02-14", minutes: 90))
    XCTAssertEqual(parse("Steuer 1.1.").dueDay, "2028-01-01")
    XCTAssertEqual(parse("Übung 1h30").minutes, 90)
  }

  func testQuickEntryLeavesTitlesAlone() {
    for title in [
      "Montag Meeting vorbereiten", "Laufen am Morgen", "Morgen", "Meeting next Friday",
      "Version 2.5 testen", "Abgabe 31.2.", "Lies 1984", "Top 10",
    ] {
      XCTAssertEqual(parse(title), QuickTask(title: title), title)
    }
  }

  func testQuickAddForTodayGoesToToday() throws {
    let (_, store) = try makeStores([])
    store.quickAdd("Mail an Anna heute", now: at(0))
    store.quickAdd("Buch lesen", now: at(0))
    XCTAssertNil(store.quickAdd("   ", now: at(0)))
    XCTAssertEqual(store.open(in: .today, now: at(0)).map(\.title), ["Mail an Anna"])
    XCTAssertEqual(store.open(in: .inbox, now: at(0)).map(\.title), ["Buch lesen"])
  }

  // MARK: - Database

  func testTasksFromTheOldTableKeepWorking() throws {
    let queue = try DatabaseQueue()
    try queue.write { db in
      try SmartTaskSchema.create(in: db)
      for column in [
        "stage", "stageDay", "markedUrgent", "project", "flowSeconds", "seenMinutes",
        "doneQuestion", "finishedBy", "news", "brief",
      ] {
        try db.execute(sql: "ALTER TABLE smart_tasks DROP COLUMN \(column)")
      }
      try db.execute(
        sql: """
              INSERT INTO smart_tasks (id, kind, status, source, title, notes, evidence, area,
                priority, estimateSource, trackedSeconds, createdAt)
              VALUES ('old', 'task', 'open', 'manual', 'Old', '', '', 'other', 'high', 'ai', 0,
                '2026-12-24 10:00:00.000')
          """)
      try SmartTaskSchema.create(in: db)
      var task = try XCTUnwrap(SmartTask.fetchOne(db, key: "old"))
      XCTAssertEqual(task.stage, .inbox)
      XCTAssertFalse(task.markedUrgent)
      XCTAssertNil(task.project)
      task.stage = .today
      task.stageDay = "2027-01-04"
      task.project = "P"
      XCTAssertEqual(task.seenMinutes, [:])
      task.seenMinutes = ["2027-01-04": 30]
      task.doneQuestion = TaskDoneQuestion(evidence: "Sent", day: "2027-01-04")
      try task.save(db)
      XCTAssertEqual(try SmartTask.fetchOne(db, key: "old"), task)
    }
  }
}
