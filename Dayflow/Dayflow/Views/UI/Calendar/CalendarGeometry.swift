//
//  CalendarGeometry.swift
//  Dayflow
//
//  Turns the pointer into days and times, and holds what is being dragged. The dragged time lives
//  outside of the views, so moving the pointer only draws the preview and not the whole week.
//

import AppKit
import SwiftUI

struct CalendarGeometry: Equatable {
  static let space = "calendar"

  var layout: WeekLayout
  var days: [Date]
  var columnWidth: Double

  func dayIndex(at x: Double) -> Int {
    min(max(Int(x / max(1, columnWidth)), 0), max(0, days.count - 1))
  }

  /// A block of this length, held `grab` points below its top.
  func moved(minutes: Int, to point: CGPoint, grab: Double) -> DateInterval? {
    guard !days.isEmpty else { return nil }
    let length = Double(minutes) * 60
    // It stays inside of the day the pointer is on.
    let latest = layout.height - Double(minutes) / 60 * layout.hourHeight
    let top = min(max(point.y - grab, 0), max(0, latest))
    return layout.date(at: top, on: days[dayIndex(at: point.x)])
      .map { DateInterval(start: $0, duration: length) }
  }

  func resized(_ time: DateInterval, end y: Double) -> DateInterval {
    let shortest = time.start.addingTimeInterval(Double(DayPlanner.smallestBlock) * 60)
    return DateInterval(start: time.start, end: max(shortest, date(at: y, on: time.start)))
  }

  func resized(_ time: DateInterval, start y: Double) -> DateInterval {
    let latest = time.end.addingTimeInterval(-Double(DayPlanner.smallestBlock) * 60)
    return DateInterval(start: min(latest, date(at: y, on: time.start)), end: time.end)
  }

  /// Time marked with the pointer, upwards or downwards.
  func marked(from start: CGPoint, to end: CGPoint) -> DateInterval? {
    guard !days.isEmpty else { return nil }
    let day = days[dayIndex(at: start.x)]
    let first = date(at: min(start.y, end.y), on: day)
    let last = date(at: max(start.y, end.y), on: day)
    let shortest = Double(DayPlanner.smallestBlock) * 60
    return DateInterval(start: first, duration: max(shortest, last.timeIntervalSince(first)))
  }

  /// Also the midnight at the end of the day, which `WeekLayout.date` leaves out.
  private func date(at y: Double, on day: Date) -> Date {
    let quarter = layout.hourHeight / 4
    if y > layout.height - quarter / 2,
      let next = layout.calendar.date(
        byAdding: .day, value: 1, to: layout.calendar.startOfDay(for: day))
    {
      return next
    }
    return layout.date(at: y, on: day) ?? day
  }
}

@MainActor
final class CalendarDrag: ObservableObject {
  struct Preview: Equatable {
    var title: String
    var time: DateInterval
  }

  @Published private(set) var preview: Preview?
  /// The block that is moved or resized. Nil for a new one.
  private(set) var blockID: String?
  /// The marked time stays while the user says what it is for.
  @Published var isAsking = false
  /// The block the user put down last. It is already where it belongs, so it doesn't glide there.
  private(set) var placedID: String?

  func show(_ time: DateInterval?, title: String = "", blockID: String? = nil) {
    guard let time else { return }
    let new = Preview(title: title, time: time)
    guard new != preview else { return }
    if preview != nil {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    self.blockID = blockID
    if isAsking { isAsking = false }
    preview = new
  }

  func end() {
    placedID = blockID
    blockID = nil
    if preview != nil { preview = nil }
    if isAsking { isAsking = false }
  }
}

/// The block that is being dragged stays where it was, pale, until it is put down.
struct CalendarDragDimming: ViewModifier {
  @ObservedObject var drag: CalendarDrag
  let blockID: String

  func body(content: Content) -> some View {
    content.opacity(drag.preview != nil && drag.blockID == blockID ? 0.35 : 1)
  }
}
