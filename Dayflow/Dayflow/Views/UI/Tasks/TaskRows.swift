//
//  TaskRows.swift
//  Dayflow
//
//  The rows and small pieces of the Tasks tab.
//

import SwiftUI

enum TaskFormat {
  static let durations = [15, 30, 45, 60, 90, 120, 180, 240, 360, 480]

  static func minutes(_ minutes: Int) -> String {
    guard minutes >= 60 else { return String(localized: "\(minutes) min") }
    let rest = minutes % 60
    return rest == 0
      ? String(localized: "\(minutes / 60) hr")
      : String(localized: "\(minutes / 60) hr \(rest) min")
  }

  static func factor(_ factor: Double) -> String {
    let number = factor.formatted(.number.precision(.fractionLength(1)))
    return "\(number)×"
  }

  private static let dayParser: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }()

  static func date(fromDay day: String) -> Date? { dayParser.date(from: day) }
  static func day(from date: Date) -> String { dayParser.string(from: date) }

  static func due(_ day: String, now: Date = Date()) -> (text: String, isOverdue: Bool) {
    guard let date = date(fromDay: day) else { return (day, false) }
    let calendar = Calendar.current
    let days =
      calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
    switch days {
    case ..<0: return (String(localized: "overdue"), true)
    case 0: return (String(localized: "today"), false)
    case 1: return (String(localized: "tomorrow"), false)
    default:
      let style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
      return (date.formatted(style), false)
    }
  }
}

struct TaskCardBackground: ViewModifier {
  @Environment(\.dayflowTheme) private var theme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    content
      .background(shape.fill(theme.cardFill))
      .overlay(shape.strokeBorder(theme.cardBorder.opacity(0.6), lineWidth: 1))
  }
}

struct TaskPillLabel: View {
  @Environment(\.dayflowTheme) private var theme
  let text: String
  var icon: String?
  var isBusy = false
  var isPrimary = false

  var body: some View {
    HStack(spacing: 6) {
      if isBusy {
        ProgressView().controlSize(.mini)
      } else if let icon {
        Image(systemName: icon).font(.system(size: 11, weight: .medium))
      }
      Text(text).font(.custom("Figtree", size: 13).weight(.medium))
    }
    .foregroundColor(isPrimary ? theme.primaryButtonText : theme.secondaryButtonText)
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(Capsule().fill(isPrimary ? theme.primaryButtonFill : theme.secondaryButtonFill))
    .overlay(
      Capsule().strokeBorder(
        isPrimary ? theme.primaryButtonBorder : theme.secondaryButtonBorder, lineWidth: 1)
    )
    .contentShape(Capsule())
  }
}

/// Due date, time, and kind of work on one line.
private struct TaskMetaLine: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let plannedMinutes: Int?
  var hint: Int?

  var body: some View {
    HStack(spacing: 12) {
      if let day = task.dueDay {
        let due = TaskFormat.due(day)
        Label(due.text, systemImage: "calendar")
          .foregroundColor(due.isOverdue ? .red : theme.textSecondary)
      }
      if let plannedMinutes {
        Label(TaskFormat.minutes(plannedMinutes), systemImage: "clock")
          .help(estimateHelp)
      }
      if let hint {
        Text("more like \(TaskFormat.minutes(hint)) from experience")
          .foregroundColor(theme.accent)
      }
      if task.area != .other { Text(task.area.displayName) }
      if task.priority == .high {
        Text("Important").foregroundColor(theme.accent)
      }
      if task.trackedSeconds >= 60 {
        Text("\(TaskFormat.minutes(task.trackedSeconds / 60)) in Flow")
      }
    }
    .labelStyle(.titleAndIcon)
    .lineLimit(1)
    .font(.custom("Figtree", size: 12))
    .foregroundColor(theme.textSecondary)
  }

  private var estimateHelp: String {
    guard let estimate = task.estimateMinutes, let plannedMinutes else { return "" }
    if task.estimateSource == .manual { return String(localized: "Set by you") }
    return estimate == plannedMinutes
      ? String(localized: "Estimated")
      : String(
        localized: "The estimate was \(TaskFormat.minutes(estimate)), adjusted to your past times")
  }
}

struct TaskSuggestionRow: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let plannedMinutes: Int?
  let onAccept: () -> Void
  let onDismiss: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      VStack(alignment: .leading, spacing: 5) {
        Text(task.title)
          .font(.custom("Figtree", size: 14).weight(.medium))
          .foregroundColor(theme.textPrimary)
        if !task.evidence.isEmpty {
          Text(task.evidence)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.textSecondary)
        }
        TaskMetaLine(task: task, plannedMinutes: plannedMinutes)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 8) {
        if task.suggestedAssist != nil { TaskAssistButton(task: task) }
        Button(action: onAccept) { TaskPillLabel(text: String(localized: "Accept"), icon: "plus") }
          .buttonStyle(.plain)
          .pointingHandCursor()
        TaskIconButton(
          icon: "xmark", label: String(localized: "Dismiss suggestion"), action: onDismiss)
      }
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }
}

struct TaskIconButton: View {
  @Environment(\.dayflowTheme) private var theme
  let icon: String
  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(theme.textMuted)
        .frame(width: 26, height: 26)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
    .help(label)
    .accessibilityLabel(label)
  }
}

struct TaskRow: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  @ObservedObject private var flow = FlowSessionMirror.shared
  let task: SmartTask
  let isExpanded: Bool
  let onToggleExpanded: () -> Void
  let onComplete: () -> Void

  private static let defaultFocusMinutes = 45

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        Button(action: onComplete) {
          Image(systemName: "circle")
            .font(.system(size: 16))
            .foregroundColor(theme.textMuted)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .accessibilityLabel("Complete \(task.title)")

        Button(action: onToggleExpanded) {
          VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
              .font(.custom("Figtree", size: 14).weight(.medium))
              .foregroundColor(theme.textPrimary)
              .multilineTextAlignment(.leading)
            TaskMetaLine(
              task: task, plannedMinutes: store.plannedMinutes(for: task),
              hint: store.experienceHint(for: task))
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()

        TaskAssistButton(task: task)

        Button(action: startFocus) {
          TaskPillLabel(text: String(localized: "Focus"), icon: "play.fill")
        }
        .buttonStyle(.plain)
        .disabled(flow.isSessionOn)
        .opacity(flow.isSessionOn ? 0.4 : 1)
        .pointingHandCursor()
        .help(
          flow.isSessionOn
            ? String(localized: "A Flow session is already running")
            : String(localized: "Starts a Flow session and tracks the time for this task"))
      }

      TaskAssistStatusLine(taskId: task.id)

      if isExpanded { TaskEditor(task: task) }
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }

  private func startFocus() {
    let planned = store.plannedMinutes(for: task) ?? Self.defaultFocusMinutes
    let left = planned - task.trackedSeconds / 60
    let started = LocalFlowSessionStore.shared.startSession(
      forTask: task.id, title: task.title, minutes: left >= 5 ? left : 25)
    if started { NotificationCenter.default.post(name: .navigateToFlow, object: nil) }
  }
}

private struct TaskEditor: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  let task: SmartTask

  @State private var title: String
  @State private var notes: String

  init(task: SmartTask) {
    self.task = task
    _title = State(initialValue: task.title)
    _notes = State(initialValue: task.notes)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      TextField("Title", text: $title)
      TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...8)

      HStack(spacing: 14) {
        Picker("Time", selection: estimate) {
          Text("Not set").tag(Int?.none)
          ForEach(estimateChoices, id: \.self) { minutes in
            Text(TaskFormat.minutes(minutes)).tag(Int?.some(minutes))
          }
        }
        Picker("Type", selection: area) {
          ForEach(SmartTaskArea.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        Picker("Priority", selection: priority) {
          Text("High").tag(SmartTaskPriority.high)
          Text("Normal").tag(SmartTaskPriority.normal)
          Text("Low").tag(SmartTaskPriority.low)
        }
      }
      .fixedSize()

      HStack(spacing: 10) {
        Toggle("Due", isOn: hasDue)
        if task.dueDay != nil {
          DatePicker("Due on", selection: due, displayedComponents: .date).labelsHidden()
        }
        Spacer()
        Button("Delete", role: .destructive) { store.delete(task.id) }
      }
    }
    .font(.custom("Figtree", size: 13))
    .textFieldStyle(.roundedBorder)
    .controlSize(.small)
    .padding(.leading, 34)
    .onChange(of: title) { _, new in
      let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { store.change(task.id) { $0.title = trimmed } }
    }
    .onChange(of: notes) { _, new in store.change(task.id) { $0.notes = new } }
  }

  /// The usual steps plus the current value, so the picker can always show it.
  private var estimateChoices: [Int] {
    Array(Set(TaskFormat.durations + [store.plannedMinutes(for: task)].compactMap { $0 })).sorted()
  }

  private var estimate: Binding<Int?> {
    Binding(
      get: { store.plannedMinutes(for: task) },
      set: { store.setEstimate($0, for: task.id) })
  }

  private var area: Binding<SmartTaskArea> {
    Binding(get: { task.area }, set: { new in store.change(task.id) { $0.area = new } })
  }

  private var priority: Binding<SmartTaskPriority> {
    Binding(get: { task.priority }, set: { new in store.change(task.id) { $0.priority = new } })
  }

  private var hasDue: Binding<Bool> {
    Binding(
      get: { task.dueDay != nil },
      set: { on in store.change(task.id) { $0.dueDay = on ? TaskFormat.day(from: Date()) : nil } })
  }

  private var due: Binding<Date> {
    Binding(
      get: { task.dueDay.flatMap(TaskFormat.date(fromDay:)) ?? Date() },
      set: { new in store.change(task.id) { $0.dueDay = TaskFormat.day(from: new) } })
  }
}

/// Asked once after finishing a task. The answer teaches the estimates.
struct TaskDurationQuestion: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  /// Nil when the user doesn't know.
  let onAnswer: (Int?) -> Void

  private var choices: [Int] {
    let own = [task.actualMinutes, task.plannedMinutes].compactMap { $0 }
    return Array(Set(own + [15, 30, 60, 120, 240])).sorted()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("How long did “\(task.title)” take?")
        .font(.custom("Figtree", size: 13.5).weight(.medium))
        .foregroundColor(theme.textPrimary)
      if let tracked = task.actualMinutes {
        Text("Tracked in Flow: \(TaskFormat.minutes(tracked))")
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.textSecondary)
      }
      HStack(spacing: 8) {
        ForEach(choices, id: \.self) { minutes in
          Button {
            onAnswer(minutes)
          } label: {
            TaskPillLabel(
              text: TaskFormat.minutes(minutes), isPrimary: minutes == task.actualMinutes)
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
        }
        Button(
          task.actualMinutes == nil
            ? String(localized: "Not sure") : String(localized: "Looks right")
        ) { onAnswer(nil) }
        .buttonStyle(.plain)
        .font(.custom("Figtree", size: 13))
        .foregroundColor(theme.textSecondary)
        .pointingHandCursor()
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .modifier(TaskCardBackground())
  }
}

struct DoneTaskRow: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared
  let task: SmartTask

  var body: some View {
    HStack(spacing: 12) {
      Button {
        store.reopen(task.id)
      } label: {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 16))
          .foregroundColor(theme.accent)
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
      .help(String(localized: "Reopen"))
      .accessibilityLabel("Reopen \(task.title)")

      Text(task.title)
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(theme.textSecondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)

      if let result = assist.results[task.id] {
        TaskIconButton(icon: result.kind.icon, label: String(localized: "Show result")) {
          assist.presentedTaskID = task.id
        }
      }

      Menu(timeText) {
        ForEach(TaskFormat.durations, id: \.self) { minutes in
          Button(TaskFormat.minutes(minutes)) { store.reportDuration(minutes, for: task.id) }
        }
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .font(.custom("Figtree", size: 12))

      TaskIconButton(icon: "trash", label: String(localized: "Delete")) { store.delete(task.id) }
    }
    .padding(.horizontal, 14)
  }

  private var timeText: String {
    switch (task.actualMinutes, task.plannedMinutes) {
    case (let actual?, let planned?):
      return String(
        localized: "\(TaskFormat.minutes(actual)), planned \(TaskFormat.minutes(planned))")
    case (let actual?, nil): return TaskFormat.minutes(actual)
    default: return String(localized: "Add duration")
    }
  }
}

struct NoteRow: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  let note: SmartTask

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(note.title)
          .font(.custom("Figtree", size: 13.5).weight(.medium))
          .foregroundColor(theme.textPrimary)
        if !note.notes.isEmpty {
          Text(note.notes)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.textSecondary)
        }
      }
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)

      TaskIconButton(icon: "arrow.up.circle", label: String(localized: "Turn into a task")) {
        store.change(note.id) { $0.kind = .task }
      }
      TaskIconButton(icon: "trash", label: String(localized: "Delete")) { store.delete(note.id) }
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }
}
