//
//  WeekLayout.swift
//  Dayflow
//
//  Where things sit in the calendar: hours to points and back, and events side by side when they
//  overlap. A day always runs from midnight to midnight.
//

import Foundation

struct WeekLayout: Equatable {
  static let snapMinutes = 15

  var hourHeight: Double
  var calendar = Calendar.current

  var height: Double { 24 * hourHeight }

  /// By wall clock, like the hour lines.
  func position(of date: Date) -> Double {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 60 * hourHeight
  }

  /// Nil when the time isn't on that day.
  func frame(of time: DateInterval, on day: Date) -> (top: Double, height: Double)? {
    let start = calendar.startOfDay(for: day)
    guard let end = calendar.date(byAdding: .day, value: 1, to: start),
      time.start < end, time.end > start
    else { return nil }
    let top = time.start < start ? 0 : position(of: time.start)
    let bottom = time.end >= end ? height : position(of: time.end)
    return (top, max(bottom - top, hourHeight / 4))
  }

  /// The time at this height, on the nearest quarter hour.
  func date(at position: Double, on day: Date) -> Date? {
    let step = Double(Self.snapMinutes)
    let minutes = Int((position / hourHeight * 60 / step).rounded() * step)
    let latest = 24 * 60 - Self.snapMinutes
    let inside = min(max(minutes, 0), latest)
    return calendar.date(bySettingHour: inside / 60, minute: inside % 60, second: 0, of: day)
  }

  /// For each time its lane and how many lanes its group needs.
  static func lanes(_ times: [DateInterval]) -> [(lane: Int, count: Int)] {
    var result = Array(repeating: (lane: 0, count: 1), count: times.count)
    var group: [Int] = []
    var laneEnds: [Date] = []
    func close() {
      for index in group { result[index].count = laneEnds.count }
      group = []
      laneEnds = []
    }
    let order = times.indices.sorted {
      (times[$0].start, times[$1].end) < (times[$1].start, times[$0].end)
    }
    for index in order {
      let time = times[index]
      if laneEnds.allSatisfy({ $0 <= time.start }) { close() }
      if let free = laneEnds.firstIndex(where: { $0 <= time.start }) {
        laneEnds[free] = time.end
        result[index].lane = free
      } else {
        result[index].lane = laneEnds.count
        laneEnds.append(time.end)
      }
      group.append(index)
    }
    close()
    return result
  }
}

/// The days the calendar shows.
struct CalendarRange: Equatable {
  /// 1 or 7.
  var dayCount: Int
  /// A week starts with this day, too, so today never sits at the end of a week that is over.
  var first: Date
  var calendar = Calendar.current

  init(dayCount: Int, containing date: Date = Date(), calendar: Calendar = .current) {
    self.dayCount = dayCount
    self.calendar = calendar
    first = calendar.startOfDay(for: date)
  }

  var days: [Date] {
    (0..<dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
  }

  var end: Date { calendar.date(byAdding: .day, value: dayCount, to: first) ?? first }

  func moved(by steps: Int) -> CalendarRange {
    var new = self
    new.first = calendar.date(byAdding: .day, value: steps * dayCount, to: first) ?? first
    return new
  }

  func contains(_ date: Date) -> Bool { date >= first && date < end }

  var title: String {
    guard dayCount > 1, let last = days.last else {
      return first.formatted(Date.FormatStyle().weekday(.wide).day().month(.wide))
    }
    return (first..<last).formatted(Date.IntervalFormatStyle().day().month(.abbreviated).year())
  }
}

/// What the timeline recorded, to hold against the plan.
struct CalendarActual: Identifiable, Equatable, Sendable {
  var id: String
  var title: String
  var start: Date
  var end: Date
  /// Name of the timeline category.
  var category: String

  static func load(from start: Date, to end: Date) async -> [CalendarActual] {
    await Task.detached(priority: .userInitiated) {
      StorageManager.shared.fetchTimelineCardsByTimeRange(from: start, to: end).compactMap { card in
        guard let first = card.startTs, let last = card.endTs, last > first,
          !["idle", "system"].contains(card.category.lowercased())
        else { return nil }
        return CalendarActual(
          id: card.recordId.map(String.init) ?? card.id.uuidString, title: card.title,
          start: Date(timeIntervalSince1970: TimeInterval(first)),
          end: Date(timeIntervalSince1970: TimeInterval(last)), category: card.category)
      }
    }.value
  }
}
