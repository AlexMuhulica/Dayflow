//
//  TaskBoardView.swift
//  Dayflow
//
//  Columns by when: moving a card is deciding when to do it, and the calendar plan follows.
//

import SwiftUI

struct TaskBoardView: View {
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  let actions: TaskActions

  private static let columnWidth: CGFloat = 188
  private static let spacing: CGFloat = 12
  private static let doneDays = 7

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
    plan = actions.plan
  }

  var body: some View {
    // With nothing to sort, the board doesn't need a column for it.
    let inbox = actions.shown(store.open(in: .inbox))
    let count = CGFloat(inbox.isEmpty ? 4 : 5)
    GeometryReader { page in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: Self.spacing) {
          if !inbox.isEmpty { column(.inbox, inbox) }
          column(.later, actions.shown(store.open(in: .later)))
          column(.week, actions.shown(store.open(in: .week)))
          column(.today, actions.shown(store.open(in: .today)), load: todayLoad)
          doneColumn
        }
        .frame(
          width: max(page.size.width, count * (Self.columnWidth + Self.spacing) - Self.spacing),
          height: page.size.height)
      }
      .scrollClipDisabled(DayflowDesignStore.isGlass)
    }
  }

  private var todayLoad: TaskLoad {
    let minutes = store.open(in: .today).reduce(0) { $0 + store.remainingMinutes(for: $1) }
    return TaskLoad(minutes: minutes, limit: plan.settings.maxFocusMinutes)
  }

  private func column(_ stage: TaskStage, _ tasks: [SmartTask], load: TaskLoad? = nil) -> some View
  {
    BoardColumn(
      title: stage.displayName, icon: stage.icon, count: tasks.count, load: load,
      hint: hint(stage),
      onDrop: { id in
        if store.tasks.first(where: { $0.id == id })?.status == .done { store.reopen(id) }
        actions.decide(id, stage)
      }
    ) {
      ForEach(tasks) { TaskCard(task: $0, actions: actions) }
    }
  }

  private func hint(_ stage: TaskStage) -> String {
    switch stage {
    case .inbox: return ""
    case .later: return String(localized: "Good ideas that can wait.")
    case .week: return String(localized: "Drag here what should get done in the next days.")
    case .today: return String(localized: "Drag here what you want to do today.")
    }
  }

  private var doneColumn: some View {
    let since = Date().addingTimeInterval(-Double(Self.doneDays) * 86_400)
    let done = actions.shown(store.doneTasks.filter { ($0.completedAt ?? .distantPast) > since })
    return BoardColumn(
      title: String(localized: "Done"), icon: "checkmark", count: done.count, load: nil,
      hint: String(localized: "Finished in the last 7 days."),
      onDrop: { actions.complete($0) }
    ) {
      ForEach(done) { task in BoardDoneRow(task: task) { store.reopen(task.id) } }
    }
  }
}

/// How much focused work is in a day, next to how much fits.
struct TaskLoad: Equatable {
  var minutes: Int
  var limit: Int

  var isTooMuch: Bool { minutes > limit }

  var text: String {
    let amounts = String(
      localized: "\(TaskFormat.minutes(minutes)) of \(TaskFormat.minutes(limit))")
    return isTooMuch ? String(localized: "Too much: \(amounts)") : amounts
  }
}

private struct BoardColumn<Content: View>: View {
  @Environment(\.dayflowTheme) private var theme
  let title: String
  let icon: String
  let count: Int
  let load: TaskLoad?
  let hint: String
  let onDrop: (String) -> Void
  @ViewBuilder let content: () -> Content

  @State private var isTargeted = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
          Image(systemName: icon).font(.system(size: 11, weight: .medium))
          Text(title).lineLimit(1)
          Text("\(count)").foregroundColor(theme.textMuted).monospacedDigit()
        }
        .font(.custom("Figtree", size: 13.5).weight(.semibold))
        .foregroundColor(theme.textPrimary)
        if let load, load.minutes > 0 { TaskLoadBar(load: load) }
      }
      .padding(.horizontal, 4)

      ScrollView(showsIndicators: false) {
        LazyVStack(alignment: .leading, spacing: 8) {
          content()
          if count == 0 {
            Text(hint)
              .font(.custom("Figtree", size: 12))
              .foregroundColor(theme.textMuted)
              .padding(.horizontal, 4)
          }
        }
        .padding(.bottom, 8)
      }
      .frame(maxHeight: .infinity)
    }
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(shape.fill(theme.segmentTrackFill.opacity(0.5)))
    .overlay(
      shape.strokeBorder(
        isTargeted ? theme.accent : theme.cardBorder.opacity(0.35), lineWidth: isTargeted ? 2 : 1)
    )
    .contentShape(shape)
    .taskDropTarget(isTargeted: $isTargeted, onDrop: onDrop)
  }
}

struct TaskLoadBar: View {
  @Environment(\.dayflowTheme) private var theme
  let load: TaskLoad

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      GeometryReader { bar in
        Capsule().fill(theme.cardBorder.opacity(0.35))
        Capsule()
          .fill(load.isTooMuch ? Color.red.opacity(0.8) : theme.accent)
          .frame(width: bar.size.width * min(1, Double(load.minutes) / Double(max(1, load.limit))))
      }
      .frame(height: 4)
      Text(load.text)
        .font(.custom("Figtree", size: 11.5))
        .foregroundColor(load.isTooMuch ? .red : theme.textSecondary)
        .lineLimit(1)
        .help(String(localized: "Work planned for today, and the focus time that fits into a day"))
    }
    .accessibilityElement(children: .combine)
  }
}

private struct BoardDoneRow: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let onReopen: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Button(action: onReopen) {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 14))
          .foregroundColor(theme.accent)
          .frame(width: 18, height: 18)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
      .help(String(localized: "Reopen"))
      .accessibilityLabel("Reopen \(task.title)")
      Text(task.title)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
        .lineLimit(3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 4)
    .contentShape(Rectangle())
    .draggable(task.id)
  }
}

extension View {
  /// Takes one dragged task by its id.
  func taskDropTarget(isTargeted: Binding<Bool>, onDrop: @escaping (String) -> Void) -> some View {
    dropDestination(for: String.self) { ids, _ in
      guard let id = ids.first else { return false }
      onDrop(id)
      return true
    } isTargeted: {
      isTargeted.wrappedValue = $0
    }
  }
}
