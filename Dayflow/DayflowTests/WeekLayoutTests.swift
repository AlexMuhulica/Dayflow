import XCTest

@testable import Dayflow

final class WeekLayoutTests: XCTestCase {
  /// Monday, 4 January 2027 is day 0.
  private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
    Calendar.current.date(
      from: DateComponents(year: 2027, month: 1, day: 4 + day, hour: hour, minute: minute))!
  }

  private func layout(_ times: [DateInterval] = []) -> WeekLayout {
    WeekLayout(settings: PlanSettings(), times: times, hourHeight: 40)
  }

  func testShowsWorkHoursAndStretchesForEarlyAndLateEvents() {
    XCTAssertEqual(layout().firstHour, 9)
    XCTAssertEqual(layout().lastHour, 18)
    let wide = layout([
      DateInterval(start: at(7, 30), end: at(8)), DateInterval(start: at(20), end: at(20, 15)),
    ])
    XCTAssertEqual(wide.firstHour, 7)
    XCTAssertEqual(wide.lastHour, 21)
    XCTAssertEqual(layout([DateInterval(start: at(22), end: at(1, day: 1))]).lastHour, 24)
  }

  func testPositionAndTimeMatch() {
    XCTAssertEqual(layout().position(of: at(10, 30)), 60)
    XCTAssertEqual(layout().date(at: 60, on: at(0)), at(10, 30))
    XCTAssertEqual(layout().date(at: 69, on: at(0)), at(10, 30))
    XCTAssertEqual(layout().date(at: -20, on: at(0)), at(9))
    XCTAssertEqual(layout().date(at: 9999, on: at(0)), at(17, 45))
  }

  func testAnEventOverMidnightIsCutAtBothDays() throws {
    let night = DateInterval(start: at(17), end: at(11, day: 1))
    let first = try XCTUnwrap(layout().frame(of: night, on: at(0)))
    XCTAssertEqual(first.top, 320)
    XCTAssertEqual(first.height, 40)
    let second = try XCTUnwrap(layout().frame(of: night, on: at(0, day: 1)))
    XCTAssertEqual(second.top, 0)
    XCTAssertEqual(second.height, 80)
    XCTAssertNil(layout().frame(of: night, on: at(0, day: 2)))
  }

  func testOverlappingTimesShareTheWidth() {
    let lanes = WeekLayout.lanes([
      DateInterval(start: at(9), end: at(11)), DateInterval(start: at(10), end: at(12)),
      DateInterval(start: at(11), end: at(13)), DateInterval(start: at(14), end: at(15)),
    ])
    XCTAssertEqual(lanes.map(\.lane), [0, 1, 0, 0])
    XCTAssertEqual(lanes.map(\.count), [2, 2, 2, 1])
  }
}
