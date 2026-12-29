import XCTest

@testable import Dayflow

final class TaskReviewTests: XCTestCase {
  /// Monday, 4 January 2027, four in the morning.
  private let monday = Calendar.current.date(
    from: DateComponents(year: 2027, month: 1, day: 4, hour: 4))!

  private func at(_ day: Int, _ hour: Int) -> Date {
    Calendar.current.date(byAdding: .hour, value: day * 24 + hour - 4, to: monday)!
  }

  private func task(_ title: String, created: Date, done: Date? = nil) -> SmartTask {
    var task = SmartTask(id: title, title: title)
    task.createdAt = created
    task.completedAt = done
    task.status = done == nil ? .open : .done
    return task
  }

  func testAWeekCountsWhatCameInWhatGotDoneAndWhatIsLeft() {
    var important = task("Thesis", created: at(-3, 10), done: at(1, 15))
    important.priority = .high
    important.seenMinutes = ["2027-01-04": 60, "2027-01-05": 30, "2026-12-30": 45]
    var sent = task("Mail", created: at(0, 9), done: at(0, 10))
    sent.finishedBy = .dayflow
    // Two in the night still belongs to Sunday.
    let late = task("Late", created: at(2, 9), done: at(7, 2))
    let after = task("After", created: at(2, 9), done: at(8, 9))
    var due = task("Due", created: at(3, 9))
    due.dueDay = "2027-01-10"
    var suggestion = task("Suggestion", created: at(3, 9))
    suggestion.status = .suggested

    let review = TaskWeekReview(
      from: monday, to: at(7, 4), tasks: [sent, late, important, after, due, suggestion],
      results: ["Late"], now: at(9, 12))
    XCTAssertEqual(review.finished.map(\.title).first, "Thesis")
    XCTAssertEqual(Set(review.finished.map(\.title)), ["Thesis", "Mail", "Late"])
    XCTAssertEqual(review.added, 4)
    XCTAssertEqual(review.importantFinished, 1)
    XCTAssertEqual(review.helped, 2)
    XCTAssertEqual(review.minutes, 90)
    XCTAssertEqual(Set(review.open.map(\.title)), ["After", "Due"])
    XCTAssertEqual(review.leftOver.map(\.title), ["Due"])
    XCTAssertEqual(review.days.map(\.finished), [1, 1, 0, 0, 0, 0, 1])
    XCTAssertEqual(review.days.map(\.added), [1, 0, 2, 1, 0, 0, 0])
  }

  func testADayShowsWhatWasFinishedAndWhatGotTime() {
    var worked = task("Worked", created: at(0, 9))
    worked.flowSeconds = ["2027-01-05": 1800]
    worked.seenMinutes = ["2027-01-05": 50]
    let done = task("Done", created: at(0, 9), done: at(1, 9))
    let review = TaskDayReview(day: "2027-01-05", tasks: [worked, done])
    XCTAssertEqual(review.finished.map(\.title), ["Done"])
    XCTAssertEqual(review.worked.map(\.title), ["Worked"])
    XCTAssertEqual(worked.minutes(on: "2027-01-05"), 50, "the same hour counts once")
    XCTAssertTrue(TaskDayReview(day: "2027-01-06", tasks: [worked, done]).isEmpty)
  }
}
