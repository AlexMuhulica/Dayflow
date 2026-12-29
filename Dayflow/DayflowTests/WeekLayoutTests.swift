import XCTest

@testable import Dayflow

final class WeekLayoutTests: XCTestCase {
  /// Monday, 4 January 2027 is day 0.
  private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
  }

  private let layout = WeekLayout(hourHeight: 40)
  private var geometry: CalendarGeometry {
    CalendarGeometry(layout: layout, days: [at(0), at(0, day: 1)], columnWidth: 100)
  }

  func testPositionAndTimeMatch() {
    XCTAssertEqual(layout.position(of: at(10, 30)), 420)
    XCTAssertEqual(layout.date(at: 420, on: at(0)), at(10, 30))
    XCTAssertEqual(layout.date(at: 424, on: at(0)), at(10, 30))
    XCTAssertEqual(layout.date(at: 426, on: at(0)), at(10, 45))
    XCTAssertEqual(layout.date(at: -20, on: at(0)), at(0))
    XCTAssertEqual(layout.date(at: 9999, on: at(0)), at(23, 45))
  }

  func testAnEventOverMidnightIsCutAtBothDays() throws {
    let night = DateInterval(start: at(17), end: at(11, day: 1))
    let first = try XCTUnwrap(layout.frame(of: night, on: at(0)))
    XCTAssertEqual(first.top, 680)
    XCTAssertEqual(first.height, 280)
    let second = try XCTUnwrap(layout.frame(of: night, on: at(0, day: 1)))
    XCTAssertEqual(second.top, 0)
    XCTAssertEqual(second.height, 440)
    XCTAssertNil(layout.frame(of: night, on: at(0, day: 2)))
  }

  func testOverlappingTimesShareTheWidth() {
    let lanes = WeekLayout.lanes([
      DateInterval(start: at(9), end: at(11)), DateInterval(start: at(10), end: at(12)),
      DateInterval(start: at(11), end: at(13)), DateInterval(start: at(14), end: at(15)),
    ])
    XCTAssertEqual(lanes.map(\.lane), [0, 1, 0, 0])
    XCTAssertEqual(lanes.map(\.count), [2, 2, 2, 1])
  }

  func testDraggingABlockSnapsAndStaysInsideTheDay() {
    // Held 10 points below its top, on the second day.
    let moved = geometry.moved(minutes: 60, to: CGPoint(x: 150, y: 412), grab: 10)
    XCTAssertEqual(moved, DateInterval(start: at(10, day: 1), duration: 3600))
    let late = geometry.moved(minutes: 60, to: CGPoint(x: 999, y: 5000), grab: 0)
    XCTAssertEqual(late, DateInterval(start: at(23, day: 1), duration: 3600))
  }

  func testResizingKeepsTheOtherEdgeAndAShortestLength() {
    let time = DateInterval(start: at(10), end: at(11))
    XCTAssertEqual(geometry.resized(time, end: 480).end, at(12))
    XCTAssertEqual(geometry.resized(time, end: 100), DateInterval(start: at(10), end: at(10, 15)))
    XCTAssertEqual(geometry.resized(time, end: 960).end, at(0, day: 1))
    XCTAssertEqual(geometry.resized(time, start: 380), DateInterval(start: at(9, 30), end: at(11)))
    XCTAssertEqual(geometry.resized(time, start: 900).start, at(10, 45))
  }

  func testMarkingTimeWorksInBothDirections() {
    let expected = DateInterval(start: at(9), end: at(10, 30))
    let top = CGPoint(x: 20, y: 360)
    let bottom = CGPoint(x: 180, y: 420)
    XCTAssertEqual(geometry.marked(from: top, to: bottom), expected)
    let up = geometry.marked(from: CGPoint(x: 20, y: 420), to: CGPoint(x: 20, y: 360))
    XCTAssertEqual(up, expected)
  }

  func testEntriesOverMidnightAppearOnBothDaysWithTheirOwnIds() {
    let night = PlanShownEvent(id: "night", title: "Night", start: at(23), end: at(1, day: 1))
    let holiday = PlanShownEvent(
      id: "off", title: "Off", start: at(0), end: at(0, day: 1), isAllDay: true)
    let entries = CalendarEntry.arrange(
      events: [night, holiday], pauses: [], past: [], blocks: [], doneTitles: [],
      days: geometry.days, layout: layout)
    XCTAssertEqual(entries.map(\.dayIndex), [0, 1])
    XCTAssertEqual(Set(entries.map(\.id)).count, 2)
  }
}
