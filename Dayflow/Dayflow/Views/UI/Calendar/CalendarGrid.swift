//
//  CalendarGrid.swift
//  Dayflow
//
//  The days of the calendar with their hours. Everything in it can be moved with the pointer, and
//  empty time can be marked for something new.
//

import SwiftUI
import UniformTypeIdentifiers

struct CalendarGrid: View {
  @Environment(\.dayflowTheme) private var theme
  let geometry: CalendarGeometry
  let entries: [CalendarEntry]
  let actuals: [CalendarActual]
  /// Working time per day, everything else is shaded.
  let openTimes: [[DateInterval]]
  let drag: CalendarDrag
  let actions: TaskActions

  /// Next to the plan in the week, a column of its own on a single day.
  static let stripWidth = 5.0
  private var actualWidth: Double {
    guard !actuals.isEmpty else { return 0 }
    return geometry.days.count == 1 ? geometry.columnWidth * 0.42 : Self.stripWidth + 3
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      CalendarLines(geometry: geometry, openTimes: openTimes)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, coordinateSpace: .named(CalendarGeometry.space), perform: addHour)
        .gesture(marking)
      ForEach(actuals) { actual in
        ForEach(geometry.days.indices, id: \.self) { index in actualView(actual, index) }
      }
      ForEach(entries) { entryView($0) }
      CalendarNowLine(geometry: geometry)
      CalendarPreview(geometry: geometry, drag: drag, actions: actions)
    }
    .frame(
      width: geometry.columnWidth * Double(geometry.days.count), height: geometry.layout.height,
      alignment: .topLeading
    )
    .coordinateSpace(.named(CalendarGeometry.space))
    .onDrop(
      of: [.plainText], delegate: CalendarDrop(geometry: geometry, drag: drag, actions: actions))
  }

  // MARK: - Entries

  @ViewBuilder
  private func entryView(_ entry: CalendarEntry) -> some View {
    if let frame = geometry.layout.frame(of: entry.time, on: geometry.days[entry.dayIndex]) {
      let lane = (geometry.columnWidth - 5 - actualWidth) / Double(entry.laneCount)
      let height = max(0, frame.height - 2)
      let x = geometry.columnWidth * Double(entry.dayIndex) + 3 + lane * Double(entry.lane)
      Group {
        if let block = entry.block {
          CalendarBlockView(
            entry: entry, block: block, height: height, geometry: geometry, drag: drag,
            actions: actions)
        } else {
          CalendarEntryLabel(entry: entry, height: height)
            .help("\(entry.title)\n\(PlanText.span(entry.time.start, entry.time.end))")
            .contextMenu { if case .pause(let pause) = entry.kind { pauseMenu(pause) } }
        }
      }
      .frame(width: max(0, lane - 2), height: height, alignment: .top)
      .offset(x: x, y: frame.top + 1)
      // Blocks that Dayflow moves glide to their new time.
      .animation(
        entry.id == drag.placedID ? nil : .snappy(duration: 0.3),
        value: CGPoint(x: x, y: frame.top)
      )
      .transition(.opacity)
    }
  }

  private func pauseMenu(_ pause: PlanPause) -> some View {
    Button("Remove") {
      actions.plan.updateSettings { $0.pauses.removeAll { $0.id == pause.id } }
    }
  }

  @ViewBuilder
  private func actualView(_ actual: CalendarActual, _ index: Int) -> some View {
    let time = DateInterval(start: actual.start, end: actual.end)
    if let frame = geometry.layout.frame(of: time, on: geometry.days[index]) {
      let isSingleDay = geometry.days.count == 1
      let height = max(2, geometry.layout.hourHeight * time.duration / 3600 - 1)
      CalendarActualView(actual: actual, height: height, showsTitle: isSingleDay)
        .frame(width: isSingleDay ? actualWidth - 6 : Self.stripWidth, height: height)
        .offset(
          x: geometry.columnWidth * Double(index + 1) - actualWidth + (isSingleDay ? 4 : 1),
          y: frame.top + 0.5)
    }
  }

  // MARK: - New

  private var marking: some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(CalendarGeometry.space))
      .onChanged { drag.show(geometry.marked(from: $0.startLocation, to: $0.location)) }
      .onEnded { _ in ask() }
  }

  private func addHour(at point: CGPoint) {
    let step = geometry.layout.hourHeight / 4
    let start = CGPoint(x: point.x, y: (point.y / step).rounded(.down) * step)
    drag.show(
      geometry.marked(
        from: start, to: CGPoint(x: point.x, y: start.y + geometry.layout.hourHeight)))
    ask()
  }

  private func ask() {
    guard let time = drag.preview?.time else { return }
    if time.start > Date() {
      drag.isAsking = true
    } else {
      drag.end()
      actions.notify(TaskNotice(text: String(localized: "That time is already over.")))
    }
  }
}

/// Hours, days, and what isn't working time, drawn in one go.
private struct CalendarLines: View {
  @Environment(\.dayflowTheme) private var theme
  let geometry: CalendarGeometry
  let openTimes: [[DateInterval]]

  var body: some View {
    let shade = theme.segmentTrackFill.opacity(0.6)
    let line = theme.hourLine
    let base = theme.isDark ? Color.black.opacity(0.12) : Color.white.opacity(0.001)
    Canvas { context, size in
      for (index, open) in openTimes.enumerated() where index < geometry.days.count {
        let x = geometry.columnWidth * Double(index)
        var from = 0.0
        let frames = open.compactMap { geometry.layout.frame(of: $0, on: geometry.days[index]) }
        for frame in frames + [(top: size.height, height: 0)] {
          let closed = CGRect(
            x: x, y: from, width: geometry.columnWidth, height: max(0, frame.top - from))
          context.fill(Path(closed), with: .color(shade))
          from = max(from, frame.top + frame.height)
        }
      }
      context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
      var lines = Path()
      for hour in 0...24 {
        let y = Double(hour) * geometry.layout.hourHeight
        lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
      }
      for index in 0...geometry.days.count {
        let x = geometry.columnWidth * Double(index)
        lines.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height))
      }
      context.fill(lines, with: .color(line))
    }
    .accessibilityHidden(true)
  }
}

struct CalendarHours: View {
  @Environment(\.dayflowTheme) private var theme
  let layout: WeekLayout

  static func anchor(_ hour: Int) -> String { "hour-\(hour)" }

  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<24, id: \.self) { hour in
        Text(hour == 0 ? "" : PlanText.clock(hour * 60))
          .font(.custom("Figtree", size: 10.5))
          .foregroundColor(theme.textMuted)
          .monospacedDigit()
          .lineLimit(1)
          .offset(y: -6)
          .frame(maxWidth: .infinity, alignment: .topTrailing)
          .frame(height: layout.hourHeight, alignment: .top)
          .id(Self.anchor(hour))
      }
    }
    .padding(.trailing, 8)
  }
}

private struct CalendarNowLine: View {
  let geometry: CalendarGeometry

  var body: some View {
    let now = Date()
    if let index = geometry.days.firstIndex(where: { Calendar.current.isDate($0, inSameDayAs: now) }
    ) {
      HStack(spacing: 0) {
        Circle().frame(width: 7, height: 7)
        Rectangle().frame(height: 1)
      }
      .foregroundColor(.red)
      .frame(width: geometry.columnWidth + 3)
      .offset(
        x: geometry.columnWidth * Double(index) - 3, y: geometry.layout.position(of: now) - 3.5
      )
      .allowsHitTesting(false)
    }
  }
}

/// The time that is dragged or marked right now, and the question what it is for.
private struct CalendarPreview: View {
  @Environment(\.dayflowTheme) private var theme
  let geometry: CalendarGeometry
  @ObservedObject var drag: CalendarDrag
  let actions: TaskActions

  var body: some View {
    if let preview = drag.preview,
      let index = geometry.days.firstIndex(where: {
        Calendar.current.isDate($0, inSameDayAs: preview.time.start)
      }), let frame = geometry.layout.frame(of: preview.time, on: geometry.days[index])
    {
      let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
      VStack(alignment: .leading, spacing: 1) {
        if !preview.title.isEmpty, frame.height >= 34 {
          Text(preview.title).lineLimit(max(1, Int((frame.height - 20) / 14)))
        }
        Text(PlanText.span(preview.time.start, preview.time.end)).monospacedDigit().lineLimit(1)
      }
      .font(.custom("Figtree", size: 11.5).weight(.semibold))
      .foregroundColor(.white)
      .padding(.horizontal, 8)
      .padding(.vertical, frame.height < 22 ? 0 : 4)
      .frame(
        width: max(0, geometry.columnWidth - 6), height: max(0, frame.height - 2),
        alignment: frame.height < 22 ? .leading : .topLeading
      )
      .background(shape.fill(theme.accent.opacity(0.92)))
      .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
      .dayflowPopup(isPresented: $drag.isAsking, edge: .trailing) {
        CalendarNewBlock(time: preview.time, actions: actions)
      }
      .offset(x: geometry.columnWidth * Double(index) + 3, y: frame.top + 1)
      .animation(.snappy(duration: 0.12), value: preview)
      .allowsHitTesting(false)
      .onChange(of: drag.isAsking) { _, isAsking in if !isAsking { drag.end() } }
    }
  }
}

private struct CalendarActualView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var categories = CategoryStore.shared
  let actual: CalendarActual
  let height: Double
  let showsTitle: Bool

  private var color: Color {
    categories.categories.first { $0.name.caseInsensitiveCompare(actual.category) == .orderedSame }
      .flatMap { NSColor(hex: $0.colorHex) }.map { Color(nsColor: $0) } ?? theme.textMuted
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: showsTitle ? 5 : 2, style: .continuous)
    ZStack(alignment: .topLeading) {
      shape.fill(color.opacity(showsTitle ? 0.2 : 0.75))
      if showsTitle, height >= 13 {
        Text(actual.title)
          .font(.custom("Figtree", size: 11))
          .foregroundColor(theme.textSecondary)
          .lineLimit(max(1, Int((height - 4) / 14)))
          .padding(.leading, 9)
          .padding(.trailing, 4)
          .padding(.top, height < 20 ? 0 : 3)
      }
    }
    .overlay(alignment: .leading) {
      if showsTitle { Rectangle().fill(color.opacity(0.8)).frame(width: 3) }
    }
    .clipShape(shape)
    .help("\(actual.title)\n\(PlanText.span(actual.start, actual.end))")
  }
}

/// A task from the list next to the calendar.
private struct CalendarDrop: DropDelegate {
  let geometry: CalendarGeometry
  let drag: CalendarDrag
  let actions: TaskActions

  private func minutes(_ task: SmartTask?) -> Int {
    guard let task else { return 45 }
    return min(90, actions.store.remainingMinutes(for: task))
  }

  func dropEntered(info: DropInfo) {
    load(info) { task in
      guard let task, drag.preview != nil else { return }
      show(info, title: task.title, minutes: minutes(task))
    }
    show(info, title: "", minutes: minutes(nil))
  }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    let old = drag.preview
    show(
      info, title: old?.title ?? "",
      minutes: old.map { Int($0.time.duration / 60) } ?? minutes(nil))
    return DropProposal(operation: .move)
  }

  func dropExited(info: DropInfo) { drag.end() }

  func performDrop(info: DropInfo) -> Bool {
    let start = drag.preview?.time.start
    drag.end()
    guard let start else { return false }
    load(info) { task in if let task { actions.place(task, at: start) } }
    return true
  }

  private func show(_ info: DropInfo, title: String, minutes: Int) {
    drag.show(geometry.moved(minutes: minutes, to: info.location, grab: 10), title: title)
  }

  private func load(_ info: DropInfo, _ done: @escaping @MainActor (SmartTask?) -> Void) {
    guard let provider = info.itemProviders(for: [.plainText]).first else { return }
    _ = provider.loadObject(ofClass: NSString.self) { text, _ in
      let id = text as? String
      DispatchQueue.main.async { done(actions.store.tasks.first { $0.id == id }) }
    }
  }
}
