//
//  TodayView.swift
//  Dayflow
//
//  The Today tab: what the day looks like, a line to say what should be different, what waits
//  for an OK, the plan, and what Dayflow could take over. It offers; it starts nothing itself.
//

import SwiftUI

struct TodayView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var tasks: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  @ObservedObject private var assist: TaskAssistStore
  @ObservedObject private var assistant: AssistantStore

  init(
    tasks: SmartTaskStore? = nil, plan: PlanStore? = nil, assist: TaskAssistStore? = nil,
    assistant: AssistantStore? = nil
  ) {
    self.tasks = tasks ?? .shared
    self.plan = plan ?? .shared
    self.assist = assist ?? .shared
    self.assistant = assistant ?? .shared
  }

  var body: some View {
    // Times and "today" go stale in a window that stays open.
    TimelineView(.everyMinute) { context in
      let overview = DayOverview.current(
        tasks: tasks, plan: plan, assist: assist, now: context.date)
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          header(overview, now: context.date)
          AssistantBox(assistant: assistant)
          if !results.isEmpty { resultsSection }
          PlanSection(plan: plan, tasks: tasks)
          if !overview.offers.isEmpty { offersSection(overview.offers) }
          if overview.unsorted > 0 { inboxLink(overview.unsorted) }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 30)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .glassToolbar {
      ToolbarItem(placement: .primaryAction) { TaskAssistProviderMenu(store: tasks) }
    }
    .taskResultSheet()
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

  private func title(_ text: String) -> some View {
    Text(text)
      .font(.custom("Figtree", size: 14).weight(.semibold))
      .foregroundColor(theme.textPrimary)
  }

  // MARK: - Results

  /// Work in progress and everything that still needs a look, newest first.
  private var results: [(task: SmartTask, result: TaskResult)] {
    assist.results.values
      .filter { [.working, .ready, .sending, .failed].contains($0.status) }
      .sorted { $0.updatedAt > $1.updatedAt }
      .compactMap { result in
        tasks.tasks.first { $0.id == result.taskId && $0.status == .open }.map { ($0, result) }
      }
  }

  private var resultsSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      title(String(localized: "Waiting for your OK"))
      ForEach(results, id: \.task.id) { entry in
        VStack(alignment: .leading, spacing: 8) {
          Text(entry.task.title)
            .font(.custom("Figtree", size: 14).weight(.medium))
            .foregroundColor(theme.textPrimary)
          TaskAssistStatusLine(taskId: entry.task.id, assist: assist, indent: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(TaskCardBackground())
      }
    }
  }

  // MARK: - Offers

  private func offersSection(_ offers: [SmartTask]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      title(String(localized: "I can take this off your hands"))
      ForEach(offers) { task in
        HStack(alignment: .center, spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
              .font(.custom("Figtree", size: 14).weight(.medium))
              .foregroundColor(theme.textPrimary)
            Text(offerText(task))
              .font(.custom("Figtree", size: 12.5))
              .foregroundColor(theme.textSecondary)
          }
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          TaskAssistButton(task: task, assist: assist)
          TaskIconButton(icon: "xmark", label: String(localized: "I'll do this myself")) {
            withAnimation(.easeOut(duration: 0.18)) {
              tasks.change(task.id) { $0.assist = TaskAssistKind.none }
            }
          }
        }
        .padding(14)
        .modifier(TaskCardBackground())
      }
    }
  }

  private func offerText(_ task: SmartTask) -> String {
    let offer: String
    switch task.assist {
    case .email: offer = String(localized: "I write the email, you check and send it.")
    case .research: offer = String(localized: "I collect what you need to know, with sources.")
    case .code: offer = String(localized: "I write the brief, you pick the agent that does it.")
    default: offer = String(localized: "I make a start that you can continue from.")
    }
    return task.evidence.isEmpty ? offer : "\(task.evidence) \(offer)"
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
