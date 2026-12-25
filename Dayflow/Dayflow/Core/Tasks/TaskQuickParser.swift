//
//  TaskQuickParser.swift
//  Dayflow
//
//  Reads "Write chapter 3 by Friday 2h !" as a task with a due date, a time, and a priority.
//  Only words at the end count, so a title like "Prepare Monday's meeting" stays as it is.
//  German and English, no AI.
//

import Foundation

struct QuickTask: Equatable {
  var title: String
  var dueDay: String?
  var minutes: Int?
  var isImportant = false
  var isToday = false
  var project: String?

  var task: SmartTask {
    var task = SmartTask(title: title)
    task.dueDay = dueDay
    task.estimateMinutes = minutes
    task.estimateSource = .manual
    task.priority = isImportant ? .high : .normal
    task.project = project
    return task
  }
}

struct TaskQuickParser {
  var now = Date()
  var calendar = Calendar.current
  /// Projects in use, so "#thesis" finds "Thesis".
  var projects: [String] = []

  private static let weekdays: [String: Int] = [
    "sonntag": 1, "montag": 2, "dienstag": 3, "mittwoch": 4, "donnerstag": 5, "freitag": 6,
    "samstag": 7, "sonnabend": 7, "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
    "thursday": 5, "friday": 6, "saturday": 7,
  ]
  private static let beforeDay: Set<String> = [
    "bis", "am", "zum", "by", "on", "due", "until", "fällig",
  ]
  /// "heute Morgen" is a time of day, "next Friday" is ambiguous. Better to leave them alone.
  private static let blockers: Set<String> = [
    "heute", "gestern", "am", "diesen", "nächsten", "nächster", "next", "this", "jeden", "every",
  ]

  func parse(_ text: String) -> QuickTask {
    var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
    var result = QuickTask(title: "")
    if let index = words.firstIndex(where: { $0.hasPrefix("#") && $0.count > 1 }) {
      let name = String(words.remove(at: index).dropFirst())
      result.project =
        projects.first { SmartTask.fingerprint($0) == SmartTask.fingerprint(name) } ?? name
    }
    while words.count > 1, takeLast(&words, into: &result) {}
    result.title = words.joined(separator: " ")
    return result
  }

  private func takeLast(_ words: inout [String], into result: inout QuickTask) -> Bool {
    guard let last = words.last?.lowercased() else { return false }
    if last == "!", !result.isImportant {
      result.isImportant = true
      words.removeLast()
      return true
    }
    if result.minutes == nil {
      if let minutes = Self.minutes(last) {
        result.minutes = minutes
        words.removeLast()
        return true
      }
      // "2 h" in two words. The title needs at least one more.
      if words.count > 2, let minutes = Self.minutes(words[words.count - 2] + last) {
        result.minutes = minutes
        words.removeLast(2)
        return true
      }
    }
    guard result.dueDay == nil, !result.isToday, let offset = days(until: last) else {
      return false
    }
    let previous = words.count > 1 ? words[words.count - 2].lowercased() : ""
    if ["morgen"].contains(last), Self.blockers.contains(previous) { return false }
    if Self.weekdays[last] != nil, Self.blockers.subtracting(["am"]).contains(previous) {
      return false
    }
    words.removeLast()
    var hadPreposition = false
    while words.count > 1, Self.beforeDay.contains(words[words.count - 1].lowercased()) {
      words.removeLast()
      hadPreposition = true
    }
    // "today" says when to do it, "by today" when it is due.
    if offset == 0, !hadPreposition, ["heute", "today"].contains(last) {
      result.isToday = true
    } else if let date = calendar.date(byAdding: .day, value: offset, to: now) {
      result.dueDay = TaskFormat.day(from: date)
    }
    return true
  }

  static func minutes(_ word: String) -> Int? {
    let text = word.lowercased().replacingOccurrences(of: ",", with: ".")
    if let match = text.wholeMatch(of: /(\d{1,2})h(\d{2})/),
      let hours = Int(match.1), let rest = Int(match.2), rest < 60
    {
      return hours * 60 + rest
    }
    guard let match = text.wholeMatch(of: /(\d{1,3}(?:\.\d+)?)([a-z]+)\.?/),
      let number = Double(match.1), number > 0
    else { return nil }
    switch match.2 {
    case "h", "hr", "hrs", "hour", "hours", "std", "stunde", "stunden":
      return number <= 100 ? Int((number * 60).rounded()) : nil
    case "m", "min", "mins", "minute", "minutes", "minuten":
      return number >= 1 ? Int(number.rounded()) : nil
    default: return nil
    }
  }

  /// Days from today to the day the word names. Never negative, a date without a year is the
  /// next one.
  private func days(until word: String) -> Int? {
    switch word {
    case "heute", "today": return 0
    case "morgen", "tomorrow": return 1
    case "übermorgen": return 2
    default: break
    }
    if let weekday = Self.weekdays[word] {
      let offset = (weekday - calendar.component(.weekday, from: now) + 7) % 7
      return offset == 0 ? 7 : offset
    }
    guard let date = date(word) else { return nil }
    let start = calendar.startOfDay(for: now)
    return calendar.dateComponents([.day], from: start, to: date).day.flatMap { $0 < 0 ? nil : $0 }
  }

  private func date(_ word: String) -> Date? {
    if TaskIntelligence.validDay(word) != nil { return TaskFormat.date(fromDay: word) }
    guard let match = word.wholeMatch(of: /(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})?/),
      let day = Int(match.1), let month = Int(match.2)
    else { return nil }
    let thisYear = calendar.component(.year, from: now)
    func make(_ year: Int) -> Date? {
      let parts = DateComponents(year: year, month: month, day: day)
      guard let date = calendar.date(from: parts),
        calendar.component(.day, from: date) == day,
        calendar.component(.month, from: date) == month
      else { return nil }
      return date
    }
    if let year = match.3.flatMap({ Int($0) }) { return make(year < 100 ? 2000 + year : year) }
    guard let date = make(thisYear) else { return nil }
    return date < calendar.startOfDay(for: now) ? make(thisYear + 1) : date
  }
}
