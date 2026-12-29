//
//  CalendarEntry.swift
//  Dayflow
//
//  What the calendar shows on a day: the user's events, planned focus time, time kept free, and
//  focus time that is over.
//

import SwiftUI

struct CalendarEntry: Identifiable, Equatable {
  enum Kind: Equatable {
    case event(PlanShownEvent)
    case pause(PlanPause)
    case past(isDone: Bool)
    case block(PlanBlock)
  }

  var id: String
  var kind: Kind
  var title: String
  var time: DateInterval
  var dayIndex = 0
  var lane = 0
  var laneCount = 1

  var block: PlanBlock? {
    if case .block(let block) = kind { return block }
    return nil
  }

  /// Everything on these days with its place. Something over midnight is on both days.
  static func arrange(
    events: [PlanShownEvent], pauses: [PlanPause], past: [PlanEvent], blocks: [PlanBlock],
    doneTitles: Set<String>, days: [Date], layout: WeekLayout
  ) -> [CalendarEntry] {
    func time(_ start: Date, _ end: Date) -> DateInterval {
      DateInterval(start: start, end: max(start, end))
    }
    let all: [CalendarEntry] =
      events.filter { !$0.isAllDay }.map {
        CalendarEntry(id: $0.id, kind: .event($0), title: $0.title, time: time($0.start, $0.end))
      }
      + pauses.map {
        CalendarEntry(
          id: $0.id, kind: .pause($0), title: String(localized: "Kept free"),
          time: time($0.start, $0.end))
      }
      + past.map {
        CalendarEntry(
          id: $0.id, kind: .past(isDone: doneTitles.contains(SmartTask.fingerprint($0.title))),
          title: $0.title, time: time($0.start, $0.end))
      }
      + blocks.map {
        CalendarEntry(id: $0.id, kind: .block($0), title: $0.title, time: time($0.start, $0.end))
      }
    return days.enumerated().flatMap { index, day in
      var here = all.filter { layout.frame(of: $0.time, on: day) != nil }
      for (position, lane) in WeekLayout.lanes(here.map(\.time)).enumerated() {
        here[position].dayIndex = index
        here[position].lane = lane.lane
        here[position].laneCount = lane.count
        if index > 0, here[position].time.start < day { here[position].id += "-\(index)" }
      }
      return here
    }
  }
}

/// How an entry looks. What can be done with it is up to `CalendarBlockView`.
struct CalendarEntryLabel: View {
  @Environment(\.dayflowTheme) private var theme
  let entry: CalendarEntry
  let height: Double
  /// Leaves room for the circle that finishes the task.
  var inset: CGFloat = 0

  private var color: Color {
    switch entry.kind {
    case .event(let event): return event.color ?? theme.textMuted
    case .pause: return theme.textMuted
    case .past, .block: return theme.accent
    }
  }

  private var fill: Color {
    switch entry.kind {
    case .event: return color.opacity(theme.isDark ? 0.28 : 0.18)
    case .pause: return color.opacity(0.12)
    case .past: return color.opacity(0.1)
    case .block: return color.opacity(theme.isDark ? 0.34 : 0.24)
    }
  }

  private var isOver: Bool {
    if case .past = entry.kind { return true }
    return entry.time.end < Date()
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    VStack(alignment: .leading, spacing: 1) {
      title
        .font(.custom("Figtree", size: 11.5).weight(.medium))
        .foregroundColor(theme.textPrimary)
        .lineLimit(max(1, Int((height - 18) / 14)))
        .padding(.leading, inset)
      if height >= 38 {
        HStack(spacing: 3) {
          if entry.block?.isPinned == true {
            Image(systemName: "pin.fill").font(.system(size: 7.5))
          }
          Text(PlanText.span(entry.time.start, entry.time.end)).monospacedDigit()
        }
        .font(.custom("Figtree", size: 10.5))
        .foregroundColor(theme.textSecondary)
        .lineLimit(1)
      }
    }
    .padding(.leading, 9)
    .padding(.trailing, 4)
    .padding(.vertical, height < 22 ? 0 : 4)
    .frame(
      maxWidth: .infinity, maxHeight: .infinity, alignment: height < 22 ? .leading : .topLeading
    )
    .background(fill)
    .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
    .clipShape(shape)
    .contentShape(shape)
    .opacity(isOver ? 0.6 : 1)
  }

  private var title: Text {
    guard case .past(let isDone) = entry.kind, isDone else { return Text(entry.title) }
    return Text("\(Image(systemName: "checkmark")) \(entry.title)")
  }
}
