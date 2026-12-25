//
//  TasksView.swift
//  Dayflow
//
//  The Tasks tab: one list of tasks, seen the way that fits the moment. The inbox sorts, the
//  board and the matrix decide, the week shows when it happens, the list has everything.
//

import SwiftUI

struct TasksView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  private let plan: PlanStore

  @AppStorage private var layout: TaskLayout
  @State private var filter = TaskFilter()
  @State private var notice: TaskNotice?
  /// The task that was just finished, while the page asks how long it took.
  @State private var askDurationID: String?

  private static let noticeSeconds = 6.0

  init(store: SmartTaskStore? = nil, plan: PlanStore? = nil, defaults: UserDefaults = .standard) {
    self.store = store ?? .shared
    self.plan = plan ?? .shared
    _layout = AppStorage(wrappedValue: .inbox, TaskLayout.storageKey, store: defaults)
  }

  private var actions: TaskActions {
    TaskActions(
      store: store, plan: plan, filter: filter,
      notify: { new in withAnimation(.easeOut(duration: 0.18)) { notice = new } },
      didComplete: { askDurationID = $0 })
  }

  var body: some View {
    // "Today" ends at midnight, also in a window that stays open.
    TimelineView(.everyMinute) { _ in
      VStack(alignment: .leading, spacing: 16) {
        header
        if layout != .inbox { TaskQuickAdd(store: store) }
        if let task = store.doneTasks.first(where: { $0.id == askDurationID }) {
          TaskDurationQuestion(task: task) { minutes in
            if let minutes { store.reportDuration(minutes, for: task.id) }
            withAnimation(.easeOut(duration: 0.18)) { askDurationID = nil }
          }
        }
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding(.horizontal, 28)
      .padding(.top, 26)
    }
    .overlay(alignment: .bottom) { noticeBar }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .taskResultSheet()
  }

  @ViewBuilder
  private var content: some View {
    switch layout {
    case .inbox: TaskInboxView(actions: actions)
    case .board: TaskBoardView(actions: actions).padding(.bottom, 20)
    case .matrix: TaskMatrixView(actions: actions).padding(.bottom, 20)
    case .week: TaskWeekView(actions: actions).padding(.bottom, 20)
    case .list: TaskListView(actions: actions)
    }
  }

  // MARK: - Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("Tasks")
          .font(.custom("InstrumentSerif-Regular", size: 40))
          .foregroundColor(theme.textPrimary)
        Spacer()
        TaskAssistProviderMenu(store: store)
      }
      HStack(spacing: 12) {
        tabs
        Spacer(minLength: 8)
        if !store.projects.isEmpty { projectMenu }
        searchField
      }
    }
  }

  private var tabs: some View {
    HStack(spacing: 2) {
      ForEach(TaskLayout.allCases) { item in
        Button {
          layout = item
        } label: {
          HStack(spacing: 5) {
            Image(systemName: item.icon).font(.system(size: 11, weight: .medium))
            Text(item.title)
            if item == .inbox, waiting > 0 { Text("\(waiting)").monospacedDigit() }
          }
          .font(.custom("Figtree", size: 13).weight(.medium))
          .foregroundColor(layout == item ? theme.primaryButtonText : theme.segmentInactiveText)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(Capsule().fill(layout == item ? theme.primaryButtonFill : .clear))
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .accessibilityAddTraits(layout == item ? .isSelected : [])
      }
    }
    .padding(3)
    .background(Capsule().fill(theme.segmentTrackFill))
    .overlay(Capsule().strokeBorder(theme.segmentTrackBorder, lineWidth: 0.75))
    .fixedSize()
  }

  /// Tasks that need an answer.
  private var waiting: Int { store.unsorted().count + store.doneQuestions.count }

  private var projectMenu: some View {
    Menu {
      Picker("Project", selection: $filter.project) {
        Text("All projects").tag(String?.none)
        ForEach(store.projects, id: \.self) { Text($0).tag(String?.some($0)) }
      }
      .pickerStyle(.inline)
    } label: {
      Text(filter.project ?? String(localized: "All projects")).lineLimit(1)
    }
    .menuStyle(.borderlessButton)
    .frame(maxWidth: 150)
    .fixedSize()
    .font(.custom("Figtree", size: 12.5))
  }

  private var searchField: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundColor(theme.textMuted)
      TextField("Search", text: $filter.text)
        .textFieldStyle(.plain)
        .font(.custom("Figtree", size: 13))
        .foregroundColor(theme.textPrimary)
      if !filter.text.isEmpty {
        Button {
          filter.text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundColor(theme.textMuted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .frame(minWidth: 90, maxWidth: 170)
    .background(Capsule().fill(theme.cardFill))
    .overlay(Capsule().strokeBorder(theme.cardBorder.opacity(0.6), lineWidth: 1))
  }

  // MARK: - Notice

  @ViewBuilder
  private var noticeBar: some View {
    if let notice {
      HStack(spacing: 12) {
        Text(notice.text)
          .foregroundColor(theme.textPrimary)
          .lineLimit(2)
        if let undo = notice.undo {
          Button("Undo") {
            undo()
            withAnimation(.easeOut(duration: 0.18)) { self.notice = nil }
          }
          .buttonStyle(.plain)
          .foregroundColor(theme.accent)
          .pointingHandCursor()
        }
      }
      .font(.custom("Figtree", size: 13).weight(.medium))
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(Capsule().fill(theme.popoverFill))
      .overlay(Capsule().strokeBorder(theme.popoverBorder, lineWidth: 1))
      .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
      .padding(.bottom, 24)
      .transition(.opacity)
      .task(id: notice.id) {
        guard (try? await Task.sleep(for: .seconds(Self.noticeSeconds))) != nil else { return }
        withAnimation(.easeOut(duration: 0.18)) { self.notice = nil }
      }
    }
  }
}

/// One line, one task, no AI. Shows what it understood before Return is pressed.
struct TaskQuickAdd: View {
  @Environment(\.dayflowTheme) private var theme
  let store: SmartTaskStore
  @State private var text = ""

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "plus").font(.system(size: 12, weight: .medium))
        .foregroundColor(theme.textMuted)
      TextField(text: $text) {
        Text("New task, e.g. “Write chapter 3 by Friday 2h !”").foregroundColor(theme.textMuted)
      }
      .textFieldStyle(.plain)
      .font(.custom("Figtree", size: 14))
      .foregroundColor(theme.textPrimary)
      .onSubmit { if store.quickAdd(text) != nil { text = "" } }
      HStack(spacing: 6) {
        ForEach(understood, id: \.self) { fact in
          Text(fact)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(theme.accent.opacity(0.15)))
        }
      }
      .font(.custom("Figtree", size: 12).weight(.medium))
      .foregroundColor(theme.accent)
      .lineLimit(1)
      .fixedSize()
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .modifier(TaskCardBackground())
  }

  private var understood: [String] {
    guard !text.isEmpty else { return [] }
    let quick = TaskQuickParser(projects: store.projects).parse(text)
    var facts: [String] = []
    if quick.isToday { facts.append(TaskStage.today.displayName) }
    if let day = quick.dueDay {
      facts.append(String(localized: "Due \(TaskFormat.due(day).text)"))
    }
    if let minutes = quick.minutes { facts.append(TaskFormat.minutes(minutes)) }
    if quick.isImportant { facts.append(String(localized: "Important")) }
    if let project = quick.project { facts.append("#\(project)") }
    return facts
  }
}
