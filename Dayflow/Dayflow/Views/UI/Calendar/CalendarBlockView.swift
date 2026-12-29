//
//  CalendarBlockView.swift
//  Dayflow
//
//  Planned time in the calendar: drag it, pull its edges, click it for the task behind it, or
//  finish the task right here.
//

import SwiftUI

struct CalendarBlockView: View {
  @Environment(\.dayflowTheme) private var theme
  let entry: CalendarEntry
  let block: PlanBlock
  let height: Double
  let geometry: CalendarGeometry
  let drag: CalendarDrag
  let actions: TaskActions

  @State private var showsDetail = false
  @State private var isHovering = false

  private static let lengths = [15, 30, 45, 60, 90, 120, 180]
  private static let handle = 6.0

  var body: some View {
    CalendarEntryLabel(entry: entry, height: height, inset: height >= 22 ? 16 : 0)
      .overlay(alignment: .topLeading) { if height >= 22 { doneButton } }
      .modifier(CalendarDragDimming(drag: drag, blockID: block.id))
      .onHover { isHovering = $0 }
      .onTapGesture { showsDetail = true }
      .gesture(moving)
      .overlay(alignment: .top) { if height >= 40 { edge(.top) } }
      .overlay(alignment: .bottom) { edge(.bottom) }
      .contextMenu { menu }
      .dayflowPopup(isPresented: $showsDetail, edge: .trailing) {
        TaskDetail(taskID: block.taskId, actions: actions)
      }
      .help("\(entry.title)\n\(PlanText.span(block.start, block.end))")
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(entry.title), \(PlanText.span(block.start, block.end))")
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { showsDetail = true }
  }

  private var doneButton: some View {
    Button {
      actions.complete(block.taskId)
    } label: {
      Image(systemName: isHovering ? "checkmark.circle" : "circle")
        .font(.system(size: 11))
        .foregroundColor(theme.textSecondary)
        .frame(width: 17, height: 17)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
    .padding(.leading, 6)
    .padding(.top, 2.5)
    .accessibilityLabel("Complete \(entry.title)")
  }

  // MARK: - Dragging

  private var time: DateInterval { DateInterval(start: block.start, end: block.end) }

  private var moving: some Gesture {
    DragGesture(minimumDistance: 3, coordinateSpace: .named(CalendarGeometry.space))
      .onChanged { value in
        let top = geometry.layout.position(of: block.start)
        drag.show(
          geometry.moved(
            minutes: block.minutes, to: value.location, grab: value.startLocation.y - top),
          title: entry.title, blockID: block.id)
      }
      .onEnded { _ in put() }
  }

  private func edge(_ edge: VerticalEdge) -> some View {
    Color.clear
      .frame(height: Self.handle)
      .contentShape(Rectangle())
      .resizeCursor()
      .gesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .named(CalendarGeometry.space))
          .onChanged { value in
            let new =
              edge == .top
              ? geometry.resized(time, start: value.location.y)
              : geometry.resized(time, end: value.location.y)
            drag.show(new, title: entry.title, blockID: block.id)
          }
          .onEnded { _ in put() })
  }

  private func put() {
    let new = drag.preview?.time
    drag.end()
    guard let new, new != time else { return }
    actions.move(block, to: new)
  }

  // MARK: - Menu

  @ViewBuilder
  private var menu: some View {
    Button("Start focus session") {
      if actions.plan.startFocus(blockID: block.id) {
        NotificationCenter.default.post(name: .navigateToFlow, object: nil)
      }
    }
    .disabled(FlowSessionMirror.shared.isSessionOn)
    if let task = actions.store.tasks.first(where: { $0.id == block.taskId }) {
      TaskHelpMenu(task: task)
    }
    Menu("Length") {
      ForEach(Self.lengths, id: \.self) { minutes in
        Button(TaskFormat.minutes(minutes)) {
          actions.move(
            block, to: DateInterval(start: block.start, duration: Double(minutes) * 60))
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

extension View {
  @ViewBuilder
  fileprivate func resizeCursor() -> some View {
    if #available(macOS 15.0, *) {
      pointerStyle(.rowResize)
    } else {
      onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
    }
  }
}

extension TaskActions {
  /// Moves a block and offers the way back. Planning around it follows by itself.
  func move(_ block: PlanBlock, to time: DateInterval) {
    let isRunning = block.start <= Date() && time.start == block.start
    guard time.end > Date(), isRunning || time.start > Date() else {
      notify(TaskNotice(text: String(localized: "That time is already over.")))
      return
    }
    changePlan(of: block.taskId, title: block.title, to: time) {
      plan.move(block.id, to: time.start, minutes: Int(time.duration / 60))
    }
  }

  /// Gives a task its time.
  func place(_ task: SmartTask, at start: Date, minutes: Int? = nil) {
    guard start > Date() else {
      notify(TaskNotice(text: String(localized: "That time is already over.")))
      return
    }
    let length = Double(minutes ?? DayPlanner.smallestBlock) * 60
    changePlan(of: task.id, title: task.title, to: DateInterval(start: start, duration: length)) {
      plan.place(taskID: task.id, title: task.title, start: start, minutes: minutes)
    }
  }

  private func changePlan(
    of taskID: String, title: String, to time: DateInterval, _ change: () -> Void
  ) {
    let earlier = plan.state
    let when = "\(PlanText.day(time.start)) \(PlanText.time(time.start))"
    let task = store.tasks.filter { $0.id == taskID }
    change()
    notify(
      TaskNotice(text: String(localized: "“\(title)” → \(when)")) {
        store.restore(task, removing: [])
        plan.restore(earlier)
      })
  }
}
