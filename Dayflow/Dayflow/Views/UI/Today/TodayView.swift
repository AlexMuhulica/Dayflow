//
//  TodayView.swift
//  Dayflow
//
//  The Today tab: what is really up today and nothing else. The tasks are the same ones as in the
//  Tasks tab, with the same buttons, next to the day as a calendar. What Dayflow did by itself is
//  at the top, with a way back.
//

import SwiftUI

struct TodayView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var tasks: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  @ObservedObject private var assist: TaskAssistStore
  @ObservedObject private var assistant: AssistantStore

  @State private var notice: TaskNotice?
  @State private var expandedID: String?
  /// The task that was just finished, while the page asks how long it took.
  @State private var askDurationID: String?

  private static let calendarWidth: CGFloat = 340
  /// Narrower pages show the plan as a list below the tasks.
  private static let widthForCalendar: CGFloat = 900
  private static let proposalLimit = 3

  init(
    tasks: SmartTaskStore? = nil, plan: PlanStore? = nil, assist: TaskAssistStore? = nil,
    assistant: AssistantStore? = nil
  ) {
    self.tasks = tasks ?? .shared
    self.plan = plan ?? .shared
    self.assist = assist ?? .shared
    self.assistant = assistant ?? .shared
  }

  private var actions: TaskActions {
    TaskActions(
      store: tasks, plan: plan,
      notify: { new in withAnimation(.easeOut(duration: 0.18)) { notice = new } },
      didComplete: { askDurationID = $0 })
  }

  var body: some View {
    GeometryReader { page in
      let showsCalendar = plan.isOn && page.size.width >= Self.widthForCalendar
      // Times and "today" go stale in a window that stays open.
      TimelineView(.everyMinute) { context in
        // The calendar lies over the page, so the page keeps the whole width under the toolbar.
        ScrollView(showsIndicators: false) {
          content(now: context.date, showsCalendar: showsCalendar)
            .padding(.horizontal, 32)
            .padding(.vertical, 30)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.trailing, showsCalendar ? Self.calendarWidth + 20 : 0)
        }
        .glassScrollEdge()
        .overlay(alignment: .topTrailing) {
          if showsCalendar {
            CalendarPage(
              range: CalendarRange(dayCount: 1, containing: context.date), showsActual: false,
              actions: actions, onShowDay: { _ in TaskLayout.show(.week) }
            )
            .frame(width: Self.calendarWidth)
            .padding(.top, 20)
            .padding(.trailing, 20)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .taskNotice($notice)
    .glassToolbar {
      ToolbarItem(placement: .primaryAction) { TaskAssistProviderMenu(store: tasks) }
    }
    .taskResultSheet()
  }

  private func content(now: Date, showsCalendar: Bool) -> some View {
    let overview = DayOverview.current(tasks: tasks, plan: plan, assist: assist, now: now)
    let today = DayOverview.todaysTasks(in: tasks, blocks: overview.blocks, now: now)
    let shown = Set(today.map(\.id))
    return VStack(alignment: .leading, spacing: 28) {
      header(overview, now: now)
      AssistantBox(assistant: assistant)
      if let task = tasks.doneTasks.first(where: { $0.id == askDurationID }) {
        TaskDurationQuestion(task: task) { minutes in
          if let minutes { tasks.reportDuration(minutes, for: task.id) }
          withAnimation(.easeOut(duration: 0.18)) { askDurationID = nil }
        }
      }
      let waiting = results.filter { !shown.contains($0.id) }
      if !waiting.isEmpty { resultsSection(waiting) }
      todaySection(today)
      if !tasks.doneQuestions.isEmpty { questions }
      TaskNewsCard(store: tasks)
      if plan.isOn, !showsCalendar {
        PlanSection(plan: plan, tasks: tasks)
      } else if PlanSection.hasNews(plan) {
        PlanSection(plan: plan, tasks: tasks, showsBlocks: false)
      }
      if overview.unsorted > 0 { inboxLink(overview.unsorted) }
      doneSection(now: now)
    }
  }

  private func header(_ overview: DayOverview, now: Date) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(DayOverview.greeting(name: DailyBriefGenerator.userName(), now: now))
          .font(.custom("InstrumentSerif-Regular", size: 40))
          .foregroundColor(theme.textPrimary)
        Spacer()
        if !theme.isGlass { TaskAssistProviderMenu(store: tasks) }
      }
      Text(
        overview.sentences.isEmpty
          ? String(localized: "Nothing is waiting for you right now.")
          : overview.sentences.joined(separator: " ")
      )
      .font(.custom("Figtree", size: 14.5))
      .foregroundColor(theme.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  // MARK: - Answers

  private var questions: some View {
    VStack(alignment: .leading, spacing: 10) {
      TaskSectionTitle(
        title: String(localized: "Done already?"), count: tasks.doneQuestions.count)
      ForEach(tasks.doneQuestions) { task in
        if let question = task.openDoneQuestion {
          TaskDoneQuestionCard(task: task, question: question, actions: actions)
        }
      }
    }
  }

  /// Tasks Dayflow works on or has something ready for, newest first.
  private var results: [SmartTask] {
    assist.results.values
      .filter { [.working, .ready, .sending, .failed].contains($0.status) }
      .sorted { $0.updatedAt > $1.updatedAt }
      .compactMap { result in
        tasks.tasks.first { $0.id == result.taskId && $0.status == .open }
      }
  }

  private func resultsSection(_ waiting: [SmartTask]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      TaskSectionTitle(title: String(localized: "Waiting for your OK"), count: waiting.count)
      ForEach(waiting) { task in
        VStack(alignment: .leading, spacing: 8) {
          Text(task.title)
            .font(.custom("Figtree", size: 14).weight(.medium))
            .foregroundColor(theme.textPrimary)
          TaskAssistStatusLine(taskId: task.id, assist: assist, indent: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(TaskCardBackground())
      }
    }
  }

  // MARK: - Today

  private func todaySection(_ today: [SmartTask]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      TaskSectionTitle(title: String(localized: "Today"), count: today.count)
      if today.isEmpty { proposals }
      ForEach(today) { task in
        TaskRow(
          task: task, isExpanded: expandedID == task.id, actions: actions,
          onToggleExpanded: {
            withAnimation(.easeOut(duration: 0.18)) {
              expandedID = expandedID == task.id ? nil : task.id
            }
          })
      }
    }
  }

  /// A free day isn't filled by itself, but it's easy to pull something in.
  @ViewBuilder
  private var proposals: some View {
    let next = tasks.open(in: .week).prefix(Self.proposalLimit)
    Text(
      next.isEmpty
        ? String(localized: "Nothing has to happen today.")
        : String(localized: "Nothing has to happen today. If you like, this comes next:")
    )
    .font(.custom("Figtree", size: 13.5))
    .foregroundColor(theme.textMuted)
    ForEach(next) { task in
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(task.title)
            .font(.custom("Figtree", size: 14).weight(.medium))
            .foregroundColor(theme.textPrimary)
          TaskFacts(task: task, store: tasks)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Button {
          actions.decide(task.id, .today)
        } label: {
          TaskPillLabel(text: String(localized: "Do it today"), icon: "sun.max")
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .fixedSize()
      }
      .padding(14)
      .modifier(TaskCardBackground())
    }
  }

  @ViewBuilder
  private func doneSection(now: Date) -> some View {
    let done = tasks.doneTasks.filter {
      $0.completedAt.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false
    }
    if !done.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        TaskSectionTitle(title: String(localized: "Done today"), count: done.count)
        ForEach(done) { DoneTaskRow(task: $0, store: tasks) }
      }
    }
  }

  private func inboxLink(_ count: Int) -> some View {
    Button {
      TaskLayout.show(.inbox)
    } label: {
      HStack(spacing: 6) {
        Text(
          count == 1
            ? String(localized: "1 task to sort") : String(localized: "\(count) tasks to sort"))
        Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold))
      }
      .font(.custom("Figtree", size: 13))
      .foregroundColor(theme.accent)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
  }
}
