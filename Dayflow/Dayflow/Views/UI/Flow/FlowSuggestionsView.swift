//
//  FlowSuggestionsView.swift
//  Dayflow
//
//  Tasks to pick for the next session, under the goals of the Flow tab.
//

import SwiftUI

struct FlowSuggestionsView: View {
  @ObservedObject private var tasks: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  @ObservedObject var flow: LocalFlowSessionStore
  @Environment(\.dayflowTheme) private var theme
  private var palette: FlowPalette { theme.flow }

  init(flow: LocalFlowSessionStore, tasks: SmartTaskStore? = nil, plan: PlanStore? = nil) {
    self.flow = flow
    self.tasks = tasks ?? .shared
    self.plan = plan ?? .shared
  }

  var body: some View {
    // Planned times begin and end while the tab is open.
    TimelineView(.everyMinute) { context in
      let suggestions = FlowSuggestion.current(
        tasks: tasks, plan: plan, goals: Set(flow.tasks.compactMap(\.linkedTaskID)),
        now: context.date)
      if !suggestions.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text("Suggested for now")
              .font(.custom("Figtree", size: 13).weight(.semibold))
              .foregroundColor(palette.ink(0.9))
            Spacer()
            Button("All tasks") {
              NotificationCenter.default.post(name: .navigateToTasks, object: nil)
            }
            .buttonStyle(.plain)
            .font(.custom("Figtree", size: 12))
            .foregroundColor(palette.ink(0.65))
            .pointingHandCursor()
          }
          VStack(spacing: 6) {
            ForEach(suggestions) { suggestion in
              FlowSuggestionRow(
                suggestion: suggestion, onAdd: { add(suggestion) }, onStart: { start(suggestion) })
            }
          }
        }
      }
    }
  }

  private func add(_ suggestion: FlowSuggestion) {
    withAnimation(.easeOut(duration: 0.18)) {
      flow.addGoal(forTask: suggestion.taskID, title: suggestion.title)
      suggestion.settle(in: tasks, plan: plan)
    }
  }

  private func start(_ suggestion: FlowSuggestion) {
    // The session comes first, so the plan doesn't put the same task right next to it.
    guard
      flow.startSession(
        forTask: suggestion.taskID, title: suggestion.title, minutes: suggestion.minutes)
    else { return }
    suggestion.settle(in: tasks, plan: plan)
  }
}

private struct FlowSuggestionRow: View {
  let suggestion: FlowSuggestion
  let onAdd: () -> Void
  let onStart: () -> Void
  @State private var isHovering = false

  @Environment(\.dayflowTheme) private var theme
  private var palette: FlowPalette { theme.flow }

  private var isNow: Bool {
    if case .running = suggestion.reason { return true }
    return false
  }

  var body: some View {
    HStack(spacing: 10) {
      Button(action: onAdd) {
        HStack(spacing: 10) {
          Image(systemName: isHovering ? "plus" : suggestion.icon)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(isNow || isHovering ? palette.peachInk : palette.ink(0.6))
            .frame(width: 16)
          VStack(alignment: .leading, spacing: 2) {
            Text(suggestion.title)
              .font(.custom("Figtree", size: 13.5))
              .foregroundColor(palette.ink)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
            Text(suggestion.reasonText)
              .font(.custom("Figtree", size: 11.5))
              .foregroundColor(isNow ? palette.peachInk : palette.ink(0.62))
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
      .help(String(localized: "Add as a goal for this session"))

      if DayflowDesignStore.isGlass {
        Button(TaskFormat.minutes(suggestion.minutes), systemImage: "play.fill", action: onStart)
          .buttonStyle(.bordered)
          .buttonBorderShape(.capsule)
          .fixedSize()
          .help(String(localized: "Start a session for only this task"))
          .accessibilityLabel("Start a session for only this task")
      } else {
        Button(action: onStart) {
          HStack(spacing: 5) {
            Image(systemName: "play.fill").font(.system(size: 9, weight: .semibold))
            Text(TaskFormat.minutes(suggestion.minutes))
              .font(.custom("Figtree", size: 12).weight(.medium))
          }
          .foregroundColor(isNow ? .white : palette.ink)
          .padding(.horizontal, 11)
          .frame(height: 28)
          .background(Capsule().fill(isNow ? palette.peach : palette.raised(0.14)))
          .overlay(Capsule().stroke(palette.line(0.22), lineWidth: 0.75))
          .contentShape(Capsule())
        }
        .buttonStyle(DayflowPressScaleButtonStyle())
        .pointingHandCursor()
        .fixedSize()
        .help(String(localized: "Start a session for only this task"))
        .accessibilityLabel("Start a session for only this task")
      }
    }
    .padding(.horizontal, 11)
    .padding(.vertical, 7)
    .background(
      RoundedRectangle(cornerRadius: 9)
        .fill(isNow ? palette.peach.opacity(0.14) : palette.well(isHovering ? 0.26 : 0.18))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 9)
        .stroke(isNow ? palette.peach.opacity(0.5) : palette.line(0.12), lineWidth: 0.75)
    )
    .onHover { isHovering = $0 }
  }
}
