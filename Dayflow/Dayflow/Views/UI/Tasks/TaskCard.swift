//
//  TaskCard.swift
//  Dayflow
//
//  A task on the board or in the matrix. It can be dragged; everything dragging does is also in
//  its menu.
//

import SwiftUI

struct TaskCard: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var flow = LocalFlowSessionStore.shared
  let task: SmartTask
  let actions: TaskActions
  /// The matrix says when a task is planned to happen; on the board the column does.
  var showsStage = false

  @State private var isHovering = false
  @State private var showsDetail = false

  private var isRunning: Bool { flow.activeLinkedTaskID == task.id }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      main
      // Only where somebody judged that help fits. For everything else the menu has it.
      if let assist = task.assist, assist != .none { TaskAssistButton(task: task) }
      TaskAssistStatusLine(taskId: task.id, indent: 0, isCompact: true)
    }
    .padding(10)
    .modifier(TaskCardBackground())
    .onHover { isHovering = $0 }
    .contextMenu { TaskMenuItems(task: task, actions: actions) { showsDetail = true } }
    .dayflowPopup(isPresented: $showsDetail, edge: .trailing) {
      TaskDetail(taskID: task.id, actions: actions)
    }
    .draggable(task.id)
  }

  private var main: some View {
    HStack(alignment: .top, spacing: 8) {
      Button {
        actions.complete(task.id)
      } label: {
        Image(systemName: isHovering ? "checkmark.circle" : "circle")
          .font(.system(size: 14))
          .foregroundColor(theme.textMuted)
          .frame(width: 18, height: 18)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
      .accessibilityLabel("Complete \(task.title)")

      Button {
        showsDetail = true
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          Text(task.title)
            .font(.custom("Figtree", size: 13).weight(.medium))
            .foregroundColor(theme.textPrimary)
            .multilineTextAlignment(.leading)
            .lineLimit(4)
          TaskFacts(
            task: task, store: actions.store, slot: slot, isRunning: isRunning,
            showsStage: showsStage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
  }

  private var slot: PlanBlock? {
    actions.plan.isOn ? actions.plan.upcoming().first { $0.taskId == task.id } : nil
  }
}

/// Due date, time, project, and what is going on, wrapped to as many lines as it takes.
struct TaskFacts: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let store: SmartTaskStore
  var slot: PlanBlock?
  var isRunning = false
  var showsStage = false

  var body: some View {
    ChatFlowLayout(spacing: 8, rowSpacing: 4) {
      if isRunning {
        Label("In Flow now", systemImage: "flame.fill").foregroundColor(theme.accent)
      }
      if task.openDoneQuestion != nil {
        Label("Done already?", systemImage: "questionmark.circle").foregroundColor(theme.accent)
      }
      if task.isImportant {
        Label("Important", systemImage: "star.fill")
          .labelStyle(.iconOnly)
          .foregroundColor(theme.accent)
          .help(String(localized: "Important"))
      }
      if let day = task.dueDay {
        let due = TaskFormat.due(day)
        Label(due.text, systemImage: "flag")
          .foregroundColor(due.isOverdue ? .red : theme.textSecondary)
          .help(String(localized: "Due"))
      }
      if let slot {
        Label(
          "\(PlanText.day(slot.start)) \(PlanText.time(slot.start))", systemImage: "calendar"
        )
        .help(String(localized: "Planned in your calendar"))
      }
      if let planned = store.plannedMinutes(for: task) {
        Label(
          task.workedMinutes > 0
            ? String(
              localized:
                "\(TaskFormat.minutes(task.workedMinutes)) of \(TaskFormat.minutes(planned))")
            : TaskFormat.minutes(planned),
          systemImage: "clock"
        )
        .help(timeHelp)
      } else if task.workedMinutes > 0 {
        Label(TaskFormat.minutes(task.workedMinutes), systemImage: "clock").help(timeHelp)
      }
      if showsStage, slot == nil, task.currentStage() != .inbox {
        Label(task.currentStage().displayName, systemImage: task.currentStage().icon)
      }
      if task.isLeftOver() { Text("Left over").foregroundColor(theme.accent) }
      if let project = task.project { Text("#\(project)") }
    }
    .labelStyle(TightLabelStyle())
    .lineLimit(2)
    .font(.custom("Figtree", size: 11.5))
    .foregroundColor(theme.textSecondary)
  }
}

extension TaskFacts {
  private var timeHelp: String {
    guard task.workedMinutes > 0 else { return String(localized: "Estimated") }
    let flow = task.trackedSeconds / 60
    let seen = task.workedMinutes - flow
    if seen <= 0 { return String(localized: "Recorded in Flow") }
    if flow <= 0 { return String(localized: "Recognized on your timeline") }
    return String(
      localized:
        "\(TaskFormat.minutes(flow)) in Flow, \(TaskFormat.minutes(seen)) recognized on your timeline"
    )
  }
}

private struct TightLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 3) {
      configuration.icon.font(.system(size: 9.5))
      configuration.title
    }
  }
}

/// Everything that can be done with a task without opening it.
struct TaskMenuItems: View {
  let task: SmartTask
  let actions: TaskActions
  let onEdit: () -> Void

  var body: some View {
    Button("Start focus session") { actions.startFocus(task) }
      .disabled(FlowSessionMirror.shared.isSessionOn)
    Button("Edit…", action: onEdit)
    TaskHelpMenu(task: task)
    Divider()
    ForEach(TaskStage.choices, id: \.self) { stage in
      Button {
        actions.decide(task.id, stage)
      } label: {
        Label(stage.displayName, systemImage: stage.icon)
      }
      .disabled(task.currentStage() == stage)
    }
    Divider()
    Button(task.isImportant ? String(localized: "Not important") : String(localized: "Important")) {
      actions.store.change(task.id) { $0.setImportant(!task.isImportant) }
    }
    Button("Done") { actions.complete(task.id) }
    Button("Remove") { actions.drop(task) }
  }
}

/// What opens behind a card.
struct TaskDetail: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.dismissDayflowPopup) private var dismiss
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var assist = TaskAssistStore.shared
  @ObservedObject private var flow = FlowSessionMirror.shared
  let taskID: String
  let actions: TaskActions

  init(taskID: String, actions: TaskActions) {
    self.taskID = taskID
    self.actions = actions
    store = actions.store
  }

  var body: some View {
    if let task = store.tasks.first(where: { $0.id == taskID }) {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .top, spacing: 8) {
          TaskTitleField(task: task, store: store, size: 16).padding(.top, 3)
          TaskIconButton(icon: "xmark", label: String(localized: "Close")) { dismiss() }
        }
        TaskEditor(task: task, actions: actions)
        if !task.evidence.isEmpty {
          Text(task.evidence)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let question = task.openDoneQuestion {
          TaskDoneQuestionView(task: task, question: question, actions: actions)
        }
        TaskAssistStatusLine(taskId: task.id, indent: 0)
        HStack(spacing: 8) {
          Button {
            dismiss()
            actions.startFocus(task)
          } label: {
            TaskPillLabel(text: String(localized: "Focus"), icon: "play.fill", isPrimary: true)
          }
          .buttonStyle(.plain)
          .disabled(flow.isSessionOn)
          .opacity(flow.isSessionOn ? 0.4 : 1)
          .pointingHandCursor()
          TaskAssistButton(task: task)
          Spacer()
          Button {
            dismiss()
            actions.complete(task.id)
          } label: {
            TaskPillLabel(text: String(localized: "Done"), icon: "checkmark")
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
        }
      }
      .padding(16)
      .frame(width: 440)
      .dayflowPopupSurface()
      // The result opens as a sheet on the page behind this.
      .onChange(of: assist.presentedTaskID) { _, new in if new != nil { dismiss() } }
    }
  }
}
