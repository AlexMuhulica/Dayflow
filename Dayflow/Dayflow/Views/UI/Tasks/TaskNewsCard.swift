//
//  TaskNewsCard.swift
//  Dayflow
//
//  What Dayflow did with the tasks by itself: put in new ones, ticked off finished ones. Each line
//  can be taken back.
//

import SwiftUI

struct TaskNewsCard: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var store: SmartTaskStore

  private static let limit = 5

  var body: some View {
    let news = store.news()
    if !news.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Label("Dayflow kept your list up to date", systemImage: "sparkles")
            .font(.custom("Figtree", size: 13.5).weight(.semibold))
            .foregroundColor(theme.textPrimary)
          Spacer()
          Button("Got it") { change { for task in news { store.acknowledgeNews(task.id) } } }
            .buttonStyle(.plain)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.accent)
            .pointingHandCursor()
        }
        .padding(.bottom, 6)
        ForEach(news.prefix(Self.limit)) { row($0) }
        if news.count > Self.limit {
          Text("And \(news.count - Self.limit) more.")
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.textSecondary)
            .padding(.top, 4)
        }
      }
      .padding(14)
      .modifier(TaskCardBackground())
      .transition(.opacity)
    }
  }

  private func row(_ task: SmartTask) -> some View {
    let isDone = task.news == .finished
    let evidence = isDone ? task.doneQuestion?.evidence ?? "" : task.evidence
    return HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: isDone ? "checkmark.circle.fill" : "plus.circle")
        .font(.system(size: 12))
        .foregroundColor(isDone ? theme.accent : theme.textSecondary)
        .frame(width: 16)
      VStack(alignment: .leading, spacing: 2) {
        Text(
          isDone
            ? String(localized: "Ticked off: \(task.title)")
            : String(localized: "New: \(task.title)")
        )
        .font(.custom("Figtree", size: 13).weight(.medium))
        .foregroundColor(theme.textPrimary)
        if !evidence.isEmpty {
          Text(evidence)
            .font(.custom("Figtree", size: 12))
            .foregroundColor(theme.textSecondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      Button(isDone ? String(localized: "Not done") : String(localized: "Not a task")) {
        change { store.undoNews(task.id) }
      }
      .buttonStyle(.plain)
      .font(.custom("Figtree", size: 12.5))
      .foregroundColor(theme.accent)
      .pointingHandCursor()
    }
    .padding(.vertical, 5)
  }

  private func change(_ edit: () -> Void) {
    withAnimation(.easeOut(duration: 0.18), edit)
  }
}
