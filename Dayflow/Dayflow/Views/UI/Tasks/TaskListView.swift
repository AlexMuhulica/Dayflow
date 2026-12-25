//
//  TaskListView.swift
//  Dayflow
//
//  Everything below each other, with all actions in reach, and what is finished.
//

import SwiftUI

struct TaskListView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  let actions: TaskActions

  @State private var expandedID: String?
  @State private var showsDone = false

  private static let doneLimit = 50
  private static let stages: [TaskStage] = [.today, .week, .later, .inbox]

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        let groups = Self.stages.map { ($0, actions.shown(store.open(in: $0))) }
          .filter { !$0.1.isEmpty }
        if groups.isEmpty {
          Text(
            actions.filter.isActive
              ? String(localized: "Nothing here matches.") : String(localized: "Nothing open.")
          )
          .font(.custom("Figtree", size: 13.5))
          .foregroundColor(theme.textMuted)
        }
        ForEach(groups, id: \.0) { stage, tasks in
          VStack(alignment: .leading, spacing: 10) {
            TaskSectionTitle(title: stage.displayName, count: tasks.count)
            ForEach(tasks) { row($0) }
          }
        }
        if !done.isEmpty { doneSection }
      }
      .frame(maxWidth: 760)
      .frame(maxWidth: .infinity)
      .padding(.bottom, 30)
    }
  }

  private func row(_ task: SmartTask) -> some View {
    TaskRow(
      task: task, isExpanded: expandedID == task.id, actions: actions,
      onToggleExpanded: {
        withAnimation(.easeOut(duration: 0.18)) {
          expandedID = expandedID == task.id ? nil : task.id
        }
      })
  }

  private var done: [SmartTask] { actions.shown(store.doneTasks) }

  private var doneSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button {
        withAnimation(.easeOut(duration: 0.18)) { showsDone.toggle() }
      } label: {
        HStack(spacing: 6) {
          TaskSectionTitle(title: String(localized: "Finished tasks"), count: done.count)
          Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .rotationEffect(.degrees(showsDone ? 90 : 0))
            .foregroundColor(theme.textMuted)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()

      ForEach(store.learnedFactors, id: \.area) { learned in
        Text(
          "\(learned.area.displayName) takes you \(TaskFormat.factor(learned.factor)) as long as estimated. New estimates take that into account."
        )
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
      }

      if showsDone {
        ForEach(done.prefix(Self.doneLimit)) { DoneTaskRow(task: $0, store: store) }
      }
    }
  }
}

struct TaskSectionTitle: View {
  @Environment(\.dayflowTheme) private var theme
  let title: String
  let count: Int

  var body: some View {
    HStack(spacing: 6) {
      Text(title).foregroundColor(theme.textPrimary)
      Text("\(count)").foregroundColor(theme.textMuted).monospacedDigit()
    }
    .font(.custom("Figtree", size: 14).weight(.semibold))
  }
}
