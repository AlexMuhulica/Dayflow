import XCTest

@testable import Dayflow

final class DayPlannerTests: XCTestCase {
  private var calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
  }()
  private var settings = PlanSettings()

  /// Monday, 4 January 2027 is day 0.
  private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
  }
  private var planner: DayPlanner { DayPlanner(settings: settings, calendar: calendar) }
  private func task(_ id: String, _ minutes: Int, due: String? = nil, rank: Int = 1) -> PlanTask {
    PlanTask(id: id, title: id, remainingMinutes: minutes, dueDay: due, priorityRank: rank)
  }
  private func times(_ outcome: DayPlanner.Outcome, _ id: String) -> [DateInterval] {
    outcome.blocks.filter { $0.taskId == id }.map { DateInterval(start: $0.start, end: $0.end) }
  }

  func testPlansAroundEventsBreaksAndTheDailyLimit() {
    settings.maxFocusMinutes = 180
    let lecture = PlanBusyTime(title: "Lecture", start: at(0, 9, 30), end: at(0, 11))
    let outcome = planner.plan(
      tasks: [task("thesis", 240)], busy: [lecture], existing: [], now: at(0, 8))
    XCTAssertEqual(outcome.blocks.reduce(0) { $0 + $1.minutes }, 240)
    XCTAssertTrue(outcome.tooTight.isEmpty)
    let lunch = DateInterval(start: at(0, 12, 30), end: at(0, 13, 15))
    for block in outcome.blocks {
      XCTAssertTrue(block.end <= lecture.start || block.start >= lecture.end)
      XCTAssertTrue(block.end <= lunch.start || block.start >= lunch.end || block.start > at(1, 0))
      XCTAssertGreaterThanOrEqual(block.minutes, 30)
      XCTAssertLessThanOrEqual(block.minutes, 120)
    }
    let monday = outcome.blocks.filter { $0.start < at(1, 0) }
    XCTAssertLessThanOrEqual(monday.reduce(0) { $0 + $1.minutes }, 180)
    for (a, b) in zip(outcome.blocks, outcome.blocks.dropFirst()) {
      XCTAssertGreaterThanOrEqual(b.start, a.end.addingTimeInterval(600))
    }
  }

  func testAPlanThatStillFitsStaysAsItIs() {
    let tasks = [task("a", 60), task("b", 60)]
    let first = planner.plan(tasks: tasks, busy: [], existing: [], now: at(0, 8))
    let again = planner.plan(
      tasks: tasks + [task("c", 30, rank: 0)], busy: [], existing: first.blocks, now: at(0, 8, 30))
    XCTAssertEqual(times(first, "a"), times(again, "a"))
    XCTAssertEqual(times(first, "b"), times(again, "b"))
    XCTAssertEqual(again.changes.map(\.reason), [.new])
    let unchanged = planner.plan(
      tasks: tasks, busy: [], existing: first.blocks, now: at(0, 8, 40))
    XCTAssertTrue(unchanged.changes.isEmpty)
  }

  func testANewEventMovesOnlyTheBlockItHits() throws {
    let tasks = [task("a", 60), task("b", 60)]
    let first = planner.plan(tasks: tasks, busy: [], existing: [], now: at(0, 8))
    let dentist = PlanBusyTime(title: "Dentist", start: at(0, 9), end: at(0, 10))
    let second = planner.plan(tasks: tasks, busy: [dentist], existing: first.blocks, now: at(0, 8))
    XCTAssertEqual(times(first, "b"), times(second, "b"))
    let change = try XCTUnwrap(second.changes.first)
    XCTAssertEqual(second.changes.count, 1)
    XCTAssertEqual(change.reason, .conflict("Dentist"))
    XCTAssertNotNil(change.to)
    XCTAssertEqual(second.blocks.first { $0.taskId == "a" }?.id, first.blocks.first?.id)
  }

  func testAMissedBlockIsPlannedAgain() {
    let first = planner.plan(tasks: [task("a", 60)], busy: [], existing: [], now: at(0, 8))
    let later = planner.plan(
      tasks: [task("a", 60)], busy: [], existing: first.blocks, now: at(0, 13, 30))
    XCTAssertEqual(later.changes.map(\.reason), [.missed])
    XCTAssertGreaterThan(later.blocks[0].start, at(0, 13, 30))
  }

  /// Every minute of a running block used to come back as a new block of one minute.
  func testAPassingBlockLeavesNoCrumbs() {
    settings.maxFocusMinutes = 90
    let tasks = [task("a", 240), task("b", 50), task("c", 5)]
    var blocks = planner.plan(tasks: tasks, busy: [], existing: [], now: at(0, 8)).blocks
    for minute in stride(from: 0, to: 10 * 60, by: 5) {
      let now = at(0, 8).addingTimeInterval(Double(minute) * 60)
      blocks = planner.plan(tasks: tasks, busy: [], existing: blocks, now: now).blocks
      XCTAssertTrue(blocks.allSatisfy { $0.minutes >= 15 }, "\(now)")
      XCTAssertLessThanOrEqual(blocks.count, 7, "\(now)")
    }
  }

  func testShortWorkStaysInOnePieceAndStartsOnAQuarterHour() {
    settings.maxFocusMinutes = 480
    let events = [
      PlanBusyTime(title: "Talk", start: at(0, 9, 40), end: at(0, 10)),
      PlanBusyTime(title: "Call", start: at(0, 10, 40), end: at(0, 11, 5)),
    ]
    let outcome = planner.plan(
      tasks: [task("a", 80), task("b", 170)], busy: events, existing: [], now: at(0, 8))
    XCTAssertEqual(times(outcome, "a"), [DateInterval(start: at(0, 13, 15), duration: 90 * 60)])
    XCTAssertTrue(outcome.blocks.allSatisfy { $0.minutes >= 45 })
    for block in outcome.blocks {
      XCTAssertEqual(calendar.component(.minute, from: block.start) % 15, 0)
    }
  }

  func testPressingWorkIsSplitWhenItWouldBeLateOtherwise() {
    let event = PlanBusyTime(title: "Talk", start: at(0, 9, 45), end: at(0, 17))
    let outcome = planner.plan(
      tasks: [task("a", 75, due: "2027-01-04")], busy: [event], existing: [], now: at(0, 8))
    XCTAssertEqual(times(outcome, "a").map(\.duration), [45 * 60, 30 * 60])
    XCTAssertTrue(outcome.tooTight.isEmpty)
  }

  func testCrumbsOfAnEarlierVersionAreCleanedUp() {
    let crumbs = (0..<20).map { index in
      PlanBlock(
        taskId: "a", title: "a", start: at(0, 9, index * 2), end: at(0, 9, index * 2 + 1))
    }
    let outcome = planner.plan(tasks: [task("a", 60)], busy: [], existing: crumbs, now: at(0, 8))
    XCTAssertEqual(outcome.blocks.map(\.minutes), [60])
  }

  func testADeadlinePushesLessUrgentWorkBack() {
    settings.maxFocusMinutes = 90
    let first = planner.plan(tasks: [task("later", 90)], busy: [], existing: [], now: at(0, 8))
    let second = planner.plan(
      tasks: [task("later", 90), task("today", 90, due: "2027-01-04")], busy: [],
      existing: first.blocks, now: at(0, 8))
    XCTAssertTrue(second.tooTight.isEmpty)
    XCTAssertLessThan(times(second, "today")[0].start, at(1, 0))
    XCTAssertGreaterThan(times(second, "later")[0].start, at(1, 0))
    XCTAssertTrue(second.changes.contains { $0.reason == .moreUrgent })
  }

  func testChosenTimesStayEvenAgainstEvents() {
    var block = PlanBlock(taskId: "a", title: "a", start: at(0, 20), end: at(0, 21))
    block.isPinned = true
    let party = PlanBusyTime(title: "Party", start: at(0, 19), end: at(0, 23))
    let outcome = planner.plan(
      tasks: [task("a", 60)], busy: [party], existing: [block], now: at(0, 8))
    XCTAssertEqual(outcome.blocks, [block])
    XCTAssertTrue(outcome.changes.isEmpty)
  }

  func testDaysOffPausesAndWeekendsStayFree() {
    settings.daysOff = ["2027-01-04"]
    settings.pauses = [PlanPause(start: at(1, 9), end: at(1, 14))]
    let outcome = planner.plan(tasks: [task("a", 60)], busy: [], existing: [], now: at(0, 8))
    XCTAssertGreaterThanOrEqual(outcome.blocks[0].start, at(1, 14))
    let friday = planner.plan(tasks: [task("a", 60)], busy: [], existing: [], now: at(4, 17, 50))
    XCTAssertGreaterThanOrEqual(friday.blocks[0].start, at(7, 9))
  }

  func testImpossibleDeadlinesAreReportedAndStillPlanned() {
    let outcome = planner.plan(
      tasks: [task("a", 600, due: "2027-01-04")], busy: [], existing: [], now: at(0, 15))
    XCTAssertEqual(outcome.tooTight, ["a"])
    XCTAssertEqual(outcome.blocks.reduce(0) { $0 + $1.minutes }, 600)
  }

  func testFinishedAndSkippedTasksLeaveThePlan() {
    let first = planner.plan(tasks: [task("a", 60)], busy: [], existing: [], now: at(0, 8))
    let done = planner.plan(tasks: [], busy: [], existing: first.blocks, now: at(0, 8))
    XCTAssertTrue(done.blocks.isEmpty)
    XCTAssertEqual(done.changes.map(\.reason), [.notNeeded])
    var skipped = task("a", 60)
    skipped.skippedDays = ["2027-01-04"]
    let moved = planner.plan(tasks: [skipped], busy: [], existing: [], now: at(0, 8))
    XCTAssertGreaterThanOrEqual(moved.blocks[0].start, at(1, 9))
  }

  func testTheRunningBlockIsNotTouched() {
    let block = PlanBlock(taskId: "a", title: "a", start: at(0, 9), end: at(0, 10))
    let event = PlanBusyTime(title: "Call", start: at(0, 9, 30), end: at(0, 9, 45))
    let outcome = planner.plan(
      tasks: [task("a", 30)], busy: [event], existing: [block], now: at(0, 9, 30))
    XCTAssertEqual(outcome.blocks, [block])
  }
}
