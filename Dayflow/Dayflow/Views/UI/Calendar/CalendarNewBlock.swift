//
//  CalendarNewBlock.swift
//  Dayflow
//
//  What should happen in the marked time: a new task, one that has no time yet, or nothing.
//

import SwiftUI

struct CalendarNewBlock: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.dismissDayflowPopup) private var dismiss
  let time: DateInterval
  let actions: TaskActions
  @State private var text = ""
  @FocusState private var isFocused: Bool

  private static let limit = 6

  private var minutes: Int { Int(time.duration / 60) }

  /// Tasks without a time, the ones that fit what was typed.
  private var tasks: [SmartTask] {
    let planned = Set(actions.plan.upcoming().map(\.taskId))
    let filter = TaskFilter(text: text)
    return Array(
      actions.store.openTasks.filter { !planned.contains($0.id) && filter.matches($0) }
        .prefix(Self.limit))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "\(PlanText.day(time.start).localizedCapitalized), \(PlanText.span(time.start, time.end))"
      )
      .font(.custom("Figtree", size: 12))
      .foregroundColor(theme.textMuted)
      DayflowTextField(title: "What do you want to do?", text: $text)
        .focused($isFocused)
        .onSubmit(add)
      if !tasks.isEmpty {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(tasks) { task in
            CalendarTaskChoice(task: task) {
              actions.place(task, at: time.start, minutes: minutes)
              dismiss()
            }
          }
        }
      }
      HStack {
        Button {
          keepFree()
        } label: {
          TaskPillLabel(text: String(localized: "Keep free"), icon: "cup.and.saucer")
        }
        Spacer()
        Button(action: add) {
          TaskPillLabel(text: String(localized: "Add"), isPrimary: true)
        }
        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        .opacity(text.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
    .padding(14)
    .frame(width: 300)
    .dayflowPopupSurface()
    .onAppear { isFocused = true }
  }

  private func add() {
    guard let task = actions.store.quickAdd(text) else { return }
    if task.estimateMinutes == nil { actions.store.setEstimate(minutes, for: task.id) }
    actions.place(task, at: time.start, minutes: minutes)
    dismiss()
  }

  private func keepFree() {
    actions.plan.updateSettings { $0.pauses.append(PlanPause(start: time.start, end: time.end)) }
    dismiss()
  }
}

private struct CalendarTaskChoice: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let onPick: () -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: onPick) {
      Text(task.title)
        .font(.custom("Figtree", size: 13))
        .foregroundColor(theme.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(theme.accent.opacity(isHovering ? 0.14 : 0))
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
    .onHover { isHovering = $0 }
  }
}
