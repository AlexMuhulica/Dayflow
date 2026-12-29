//
//  TaskReview.swift
//  Dayflow
//
//  What became of the tasks in a day or a week: what came in, what got done, what is left. Counted
//  from the list itself, so it costs no AI run.
//

import Foundation

extension SmartTask {
  /// Work on one day (yyyy-MM-dd). Flow and the timeline see the same hour, so it counts once.
  func minutes(on day: String) -> Int {
    max((flowSeconds[day] ?? 0) / 60, seenMinutes[day] ?? 0)
  }

  /// The day it was finished on. Like everywhere in Dayflow, a day ends at four in the morning.
  var completedDay: String? {
    status == .done ? completedAt.map { $0.getDayInfoFor4AMBoundary().dayString } : nil
  }

  /// Suggestions nobody accepted and what was turned down never were tasks.
  fileprivate var counts: Bool { kind == .task && (status == .open || status == .done) }

  /// Whether Dayflow had a hand in it.
  func wasHelped(by results: Set<String>) -> Bool { finishedBy == .dayflow || results.contains(id) }
}

struct TaskDayReview: Equatable {
  /// Finished on this day, important ones first.
  var finished: [SmartTask] = []
  /// Worked on and still open, or finished on another day; the longest first.
  var worked: [SmartTask] = []

  var isEmpty: Bool { finished.isEmpty && worked.isEmpty }

  init(day: String, tasks: [SmartTask]) {
    let tasks = tasks.filter(\.counts)
    finished = tasks.filter { $0.completedDay == day }.sorted(by: SmartTask.reviewOrder)
    worked = tasks.filter { $0.completedDay != day && $0.minutes(on: day) > 0 }
      .sorted { $0.minutes(on: day) > $1.minutes(on: day) }
  }
}

struct TaskWeekReview: Equatable {
  struct Day: Equatable, Identifiable {
    /// yyyy-MM-dd
    var id: String
    var date: Date
    var added = 0
    var finished = 0
  }

  var days: [Day] = []
  /// Important ones first, then the longest.
  var finished: [SmartTask] = []
  var added = 0
  /// Open when the week ended, or now.
  var open: [SmartTask] = []
  /// Of the finished ones, how many Dayflow did or prepared.
  var helped = 0
  /// Work on tasks in this week.
  var minutes = 0

  var importantFinished: Int { finished.filter(\.isImportant).count }
  var isEmpty: Bool { finished.isEmpty && added == 0 && minutes == 0 }

  /// Meant for this week and not done: due by its end, or decided for today or this week.
  var leftOver: [SmartTask] = []

  init(
    from start: Date, to end: Date, tasks all: [SmartTask], results: Set<String> = [],
    now: Date = Date(), calendar: Calendar = .current
  ) {
    let tasks = all.filter(\.counts)
    var days: [Day] = []
    var date = start
    while date < end, days.count < 7 {
      days.append(Day(id: date.getDayInfoFor4AMBoundary().dayString, date: date))
      guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
      date = next
    }
    let week = start..<end
    for task in tasks {
      if week.contains(task.createdAt) {
        added += 1
        let day = task.createdAt.getDayInfoFor4AMBoundary().dayString
        if let index = days.firstIndex(where: { $0.id == day }) { days[index].added += 1 }
      }
      if let day = task.completedDay, let index = days.firstIndex(where: { $0.id == day }) {
        days[index].finished += 1
        finished.append(task)
      }
      minutes += days.reduce(0) { $0 + task.minutes(on: $1.id) }
    }
    self.days = days
    finished.sort(by: SmartTask.reviewOrder)
    helped = finished.filter { $0.wasHelped(by: results) }.count
    open = tasks.filter {
      $0.createdAt < end && ($0.status == .open || ($0.completedAt ?? .distantPast) >= end)
    }
    let lastDay = days.last?.id ?? ""
    let isOver = end <= now
    leftOver = open.filter { task in
      // What was decided back then isn't kept, so older weeks go by the due date alone.
      task.dueDay.map { $0 <= lastDay } ?? false
        || (!isOver && [.today, .week].contains(task.currentStage(now: now)))
    }.sorted {
      ($0.isImportant ? 0 : 1, $0.dueDay ?? "9999") < ($1.isImportant ? 0 : 1, $1.dueDay ?? "9999")
    }
  }

  /// One sentence for the top.
  var summary: String {
    let difference = finished.count - added
    if finished.isEmpty { return String(localized: "Nothing was finished in this week.") }
    if difference > 0 {
      return String(localized: "You finished \(difference) more than came in.")
    }
    return difference == 0
      ? String(localized: "You finished as many as came in.")
      : String(localized: "\(-difference) more came in than you finished.")
  }
}

extension SmartTask {
  fileprivate static func reviewOrder(_ a: SmartTask, _ b: SmartTask) -> Bool {
    if a.isImportant != b.isImportant { return a.isImportant }
    return a.actualMinutes ?? 0 > b.actualMinutes ?? 0
  }
}
