//
//  WeekDayColumn.swift
//  Dayflow
//
//  One day of the week view.
//

import SwiftUI
import UniformTypeIdentifiers

/// What is being dragged: a task, or one of its planned times.
enum WeekDrag {
  private static let blockPrefix = "dayflow-block:"

  static func text(for block: PlanBlock) -> String { blockPrefix + block.id }

  static func blockID(in text: String) -> String? {
    text.hasPrefix(blockPrefix) ? String(text.dropFirst(blockPrefix.count)) : nil
  }
}

struct WeekDayHeader: View {
  @Environment(\.dayflowTheme) private var theme
  let day: Date
  @ObservedObject var plan: PlanStore
  let minutes: Int

  private var isToday: Bool { Calendar.current.isDateInToday(day) }
  private var isOff: Bool { plan.settings.daysOff.contains(TaskFormat.day(from: day)) }

  var body: some View {
    DayflowMenu {
      [
        DayflowMenuItem(
          title: isOff
            ? String(localized: "Work on this day") : String(localized: "Take this day off"),
          icon: isOff ? "briefcase" : "cup.and.saucer"
        ) { plan.setDayOff(TaskFormat.day(from: day), !isOff) }
      ]
    } label: {
      VStack(spacing: 2) {
        Text(day.formatted(Date.FormatStyle().weekday(.abbreviated).day()))
          .font(.custom("Figtree", size: 13).weight(isToday ? .bold : .medium))
          .foregroundColor(isToday ? theme.accent : theme.textPrimary)
        Text(
          isOff
            ? String(localized: "Day off") : minutes > 0 ? TaskFormat.minutes(minutes) : " "
        )
        .font(.custom("Figtree", size: 11))
        .foregroundColor(theme.textMuted)
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
  }
}

struct WeekHours: View {
  @Environment(\.dayflowTheme) private var theme
  let layout: WeekLayout

  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.clear.frame(height: layout.height)
      ForEach(layout.firstHour...layout.lastHour, id: \.self) { hour in
        Text(PlanText.clock(hour * 60))
          .font(.custom("Figtree", size: 10.5))
          .foregroundColor(theme.textMuted)
          .monospacedDigit()
          .lineLimit(1)
          .frame(height: 12)
          .offset(y: Double(hour - layout.firstHour) * layout.hourHeight - 6)
      }
    }
    .padding(.trailing, 8)
  }
}

struct WeekDayColumn: View {
  @Environment(\.dayflowTheme) private var theme
  let day: Date
  let layout: WeekLayout
  let items: [WeekItem]
  let isFree: Bool
  let actions: TaskActions

  /// Where the dragged task would start.
  @State private var target: Date?

  var body: some View {
    GeometryReader { column in
      ZStack(alignment: .topLeading) {
        Rectangle().fill(isFree ? theme.segmentTrackFill.opacity(0.6) : .clear)
        ForEach(layout.firstHour...layout.lastHour, id: \.self) { hour in
          Rectangle().fill(theme.hourLine).frame(height: 0.5)
            .offset(y: Double(hour - layout.firstHour) * layout.hourHeight)
        }
        Rectangle().fill(theme.hourLine).frame(width: 0.5)

        ForEach(items) { item in
          if let frame = layout.frame(of: item.time, on: day) {
            let width = (column.size.width - 5) / CGFloat(item.laneCount)
            WeekItemView(item: item, height: frame.height, actions: actions)
              .frame(width: max(0, width - 2), height: max(0, frame.height - 2), alignment: .top)
              .offset(x: 3 + width * CGFloat(item.lane), y: frame.top + 1)
          }
        }

        if Calendar.current.isDateInToday(day) { nowLine }
        if let target { targetLine(target) }
      }
      .contentShape(Rectangle())
      .onDrop(
        of: [.plainText],
        delegate: WeekDrop(day: day, layout: layout, target: $target, onDrop: place))
    }
    .frame(height: layout.height)
  }

  @ViewBuilder
  private var nowLine: some View {
    let hour = Calendar.current.component(.hour, from: Date())
    if (layout.firstHour..<layout.lastHour).contains(hour) {
      Rectangle().fill(Color.red).frame(height: 1)
        .offset(y: layout.position(of: Date()))
        .allowsHitTesting(false)
    }
  }

  private func targetLine(_ date: Date) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Capsule().fill(theme.accent).frame(height: 2)
      Text(PlanText.time(date))
        .font(.custom("Figtree", size: 11).weight(.semibold))
        .foregroundColor(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(theme.accent))
    }
    .offset(y: layout.position(of: date))
    .allowsHitTesting(false)
  }

  private func place(_ text: String, at start: Date) {
    guard start > Date() else {
      actions.notify(TaskNotice(text: String(localized: "That time is already over.")))
      return
    }
    withAnimation(.easeOut(duration: 0.18)) {
      if let blockID = WeekDrag.blockID(in: text) {
        actions.plan.move(blockID, to: start)
      } else if let task = actions.store.tasks.first(where: { $0.id == text }) {
        actions.plan.place(taskID: task.id, title: task.title, start: start, minutes: nil)
      }
    }
  }
}

private struct WeekDrop: DropDelegate {
  let day: Date
  let layout: WeekLayout
  @Binding var target: Date?
  let onDrop: (String, Date) -> Void

  func dropEntered(info: DropInfo) { target = date(info) }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    let new = date(info)
    if new != target { target = new }
    return DropProposal(operation: .move)
  }

  func dropExited(info: DropInfo) { target = nil }

  func performDrop(info: DropInfo) -> Bool {
    target = nil
    guard let start = date(info), let provider = info.itemProviders(for: [.plainText]).first
    else { return false }
    _ = provider.loadObject(ofClass: NSString.self) { text, _ in
      guard let text = text as? String else { return }
      DispatchQueue.main.async { onDrop(text, start) }
    }
    return true
  }

  private func date(_ info: DropInfo) -> Date? { layout.date(at: info.location.y, on: day) }
}

private struct WeekItemView: View {
  @Environment(\.dayflowTheme) private var theme
  let item: WeekItem
  let height: Double
  let actions: TaskActions
  @State private var showsDetail = false

  private static let lengths = [30, 45, 60, 90, 120, 180]

  var body: some View {
    switch item.kind {
    case .event:
      label.background(shape.fill(theme.textMuted.opacity(0.22)))
        .help("\(item.title)\n\(PlanText.span(item.start, item.end))")
    case .past:
      label.background(shape.fill(theme.accent.opacity(0.1))).opacity(0.7)
    case .block(let block):
      Button {
        showsDetail = true
      } label: {
        label
          .background(shape.fill(theme.accent.opacity(0.24)))
          .overlay(alignment: .leading) {
            Rectangle().fill(theme.accent).frame(width: 3)
          }
          .clipShape(shape)
          .contentShape(shape)
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
      .help("\(item.title)\n\(PlanText.span(item.start, item.end))")
      .contextMenu { menu(block) }
      .dayflowPopup(isPresented: $showsDetail, edge: .trailing) {
        TaskDetail(taskID: block.taskId, actions: actions)
      }
      .draggable(WeekDrag.text(for: block))
    }
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 5, style: .continuous) }

  private var isPinned: Bool {
    if case .block(let block) = item.kind { return block.isPinned }
    return false
  }

  private var label: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(item.title)
        .font(.custom("Figtree", size: 11).weight(.medium))
        .foregroundColor(theme.textPrimary)
        .lineLimit(max(1, Int((height - 20) / 13)))
      if height >= 36 {
        HStack(spacing: 3) {
          if isPinned { Image(systemName: "pin.fill").font(.system(size: 7.5)) }
          Text(PlanText.time(item.start))
        }
        .font(.custom("Figtree", size: 10))
        .foregroundColor(theme.textSecondary)
        .lineLimit(1)
      }
    }
    .padding(.leading, 7)
    .padding(.trailing, 3)
    .padding(.vertical, height < 20 ? 0 : 3)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  @ViewBuilder
  private func menu(_ block: PlanBlock) -> some View {
    Button("Start focus session") {
      if actions.plan.startFocus(blockID: block.id) {
        NotificationCenter.default.post(name: .navigateToFlow, object: nil)
      }
    }
    .disabled(FlowSessionMirror.shared.isSessionOn)
    Menu("Length") {
      ForEach(Self.lengths, id: \.self) { minutes in
        Button(TaskFormat.minutes(minutes)) {
          actions.plan.move(block.id, to: block.start, minutes: minutes)
        }
      }
    }
    Divider()
    if block.isPinned {
      Button("Let Dayflow move it again") { actions.plan.unpin(block.id) }
    }
    if Calendar.current.isDateInToday(block.start) {
      Button("Not today") { actions.plan.skipToday(block.taskId) }
    }
    Button("Never plan this task") { actions.plan.setExcluded(block.taskId, true) }
    Divider()
    Button("Done") { actions.complete(block.taskId) }
  }
}
