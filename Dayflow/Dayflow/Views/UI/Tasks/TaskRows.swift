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
      Text(text)
    }
    .modifier(DayflowPill(isPrimary: isPrimary))
  }
}

struct TaskIconButton: View {
  @Environment(\.dayflowTheme) private var theme
  let icon: String
  let label: String
  var tint: Color?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(tint ?? theme.textMuted)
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
  @ObservedObject private var flow = FlowSessionMirror.shared
  let task: SmartTask
  let isExpanded: Bool
  let actions: TaskActions
  let onToggleExpanded: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        Button {
          actions.complete(task.id)
        } label: {
          Image(systemName: "circle")
            .font(.system(size: 16))
            .foregroundColor(theme.textMuted)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .accessibilityLabel("Complete \(task.title)")

        VStack(alignment: .leading, spacing: 4) {
          if isExpanded { TaskTitleField(task: task, store: actions.store, size: 14) }
          Button(action: onToggleExpanded) {
            VStack(alignment: .leading, spacing: 4) {
              if !isExpanded {
                Text(task.title)
                  .font(.custom("Figtree", size: 14).weight(.medium))
                  .foregroundColor(theme.textPrimary)
                  .multilineTextAlignment(.leading)
              }
              let slot =
                actions.plan.isOn
                ? actions.plan.upcoming().first { $0.taskId == task.id } : nil
              // The editor below shows the rest.
              if !isExpanded {
                TaskFacts(task: task, store: actions.store, slot: slot)
              } else if let slot {
                Text("Planned for \(PlanText.day(slot.start)) \(PlanText.time(slot.start))")
                  .font(.custom("Figtree", size: 12))
                  .foregroundColor(theme.textSecondary)
              }
              if let hint = actions.store.experienceHint(for: task) {
                Text("more like \(TaskFormat.minutes(hint)) from experience")
                  .font(.custom("Figtree", size: 12))
                  .foregroundColor(theme.accent)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
        }

        TaskAssistButton(task: task)

        Button {
          actions.startFocus(task)
        } label: {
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

        TaskIconButton(
          icon: isExpanded ? "chevron.up" : "chevron.down",
          label: isExpanded ? String(localized: "Close") : String(localized: "Edit"),
          action: onToggleExpanded)
      }

      TaskAssistStatusLine(taskId: task.id)

      if isExpanded { TaskEditor(task: task, actions: actions).padding(.leading, 34) }
    }
    .padding(14)
    .modifier(TaskCardBackground())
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
        Text("Recorded: \(TaskFormat.minutes(tracked))")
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
  @ObservedObject private var assist = TaskAssistStore.shared
  let task: SmartTask
  let store: SmartTaskStore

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

      DayflowMenu {
        TaskFormat.durations.map { minutes in
          DayflowMenuItem(
            title: TaskFormat.minutes(minutes), isSelected: minutes == task.actualMinutes
          ) { store.reportDuration(minutes, for: task.id) }
        }
      } label: {
        HStack(spacing: 4) {
          Text(timeText)
          Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold))
        }
        .font(.custom("Figtree", size: 12))
        .foregroundColor(theme.textSecondary)
        .contentShape(Rectangle())
      }
      .fixedSize()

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
  let note: SmartTask
  let store: SmartTaskStore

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
