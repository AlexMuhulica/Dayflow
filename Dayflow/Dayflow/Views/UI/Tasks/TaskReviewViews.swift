//
//  TaskReviewViews.swift
//  Dayflow
//
//  The tasks in the review: a day on the Daily page, a week on the Weekly page. Only looking back,
//  everything there is to do about a task is in the Tasks tab.
//

import SwiftUI

/// The finished tasks of a day and the ones that got time.
struct TaskDaySection: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared
  /// yyyy-MM-dd
  let day: String

  var body: some View {
    let review = TaskDayReview(day: day, tasks: store.tasks)
    if !review.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        GlassBriefHeading(title: String(localized: "Tasks")) {
          Button("Open tasks") { TaskLayout.show(.board) }
            .buttonStyle(.plain)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.accent)
            .pointingHandCursor()
        }
        VStack(alignment: .leading, spacing: 0) {
          ForEach(review.finished) { task in
            TaskReviewRow(
              task: task, minutes: task.actualMinutes, isDone: true,
              results: Set(assist.results.keys))
          }
          if !review.finished.isEmpty, !review.worked.isEmpty {
            Divider().padding(.vertical, 6)
          }
          ForEach(review.worked) { task in
            TaskReviewRow(
              task: task, minutes: task.minutes(on: day), isDone: task.status == .done, results: [])
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .modifier(GlassBriefCard())
      }
    }
  }
}

struct TaskReviewRow: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let minutes: Int?
  let isDone: Bool
  /// Tasks Dayflow made something for.
  let results: Set<String>

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: isDone ? "checkmark.circle.fill" : "circle.dotted")
        .font(.system(size: 12))
        .foregroundColor(isDone ? theme.accent : theme.textMuted)
        .frame(width: 16)
        .accessibilityLabel(isDone ? String(localized: "Done") : String(localized: "Still open"))
      Text(task.title)
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(theme.textPrimary)
        .lineLimit(1)
      if task.isImportant {
        Image(systemName: "star.fill")
          .font(.system(size: 9))
          .foregroundColor(theme.accent)
          .help(String(localized: "Important"))
          .accessibilityLabel(String(localized: "Important"))
      }
      if isDone, task.wasHelped(by: results) {
        Label(
          task.finishedBy == .dayflow
            ? String(localized: "Done by Dayflow") : String(localized: "With Dayflow's help"),
          systemImage: "sparkles"
        )
        .font(.custom("Figtree", size: 11.5))
        .foregroundColor(theme.accent)
        .fixedSize()
      }
      Spacer(minLength: 12)
      if let minutes, minutes > 0 {
        Text(TaskFormat.minutes(minutes))
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.textSecondary)
          .monospacedDigit()
          .fixedSize()
      }
    }
    .padding(.vertical, 5)
  }
}
