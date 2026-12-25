//
//  WeekLayout.swift
//  Dayflow
//
//  Where things sit in the week view: hours to points and back, and events side by side when
//  they overlap.
//

import Foundation

struct WeekLayout: Equatable {
  static let snapMinutes = 15

  /// Full hours, e.g. 8 and 19.
  var firstHour: Int
  var lastHour: Int
  var hourHeight: Double
  var calendar = Calendar.current

  /// The working hours, stretched to show everything that is outside of them.
  init(
    settings: PlanSettings, times: [DateInterval], hourHeight: Double,
    calendar: Calendar = .current
  ) {
    self.hourHeight = hourHeight
    self.calendar = calendar
    var first = settings.dayStart / 60
    var last = (settings.dayEnd + 59) / 60
    for time in times {
      let start = calendar.component(.hour, from: time.start)
      first = min(first, start)
      if calendar.isDate(time.start, inSameDayAs: time.end) {
        let end = calendar.dateComponents([.hour, .minute], from: time.end)
        last = max(last, (end.hour ?? 0) + ((end.minute ?? 0) > 0 ? 1 : 0))
      } else {
        last = 24
      }
    }
    firstHour = min(max(first, 0), 23)
    lastHour = min(max(last, firstHour + 1), 24)
  }

  var height: Double { Double(lastHour - firstHour) * hourHeight }

  /// By wall clock, like the hour lines.
  func position(of date: Date) -> Double {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let minutes = Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0) - firstHour * 60)
    return min(max(minutes / 60 * hourHeight, 0), height)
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

  /// The time under the pointer, on a quarter hour.
  func date(at position: Double, on day: Date) -> Date? {
    let raw = Double(firstHour * 60) + position / hourHeight * 60
    let step = Double(Self.snapMinutes)
    let latest = lastHour * 60 - Self.snapMinutes
    let minutes = min(max(Int((raw / step).rounded(.down) * step), firstHour * 60), latest)
    return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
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
