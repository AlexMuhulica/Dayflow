//
//  TaskWeekView.swift
//  Dayflow
//
//  The next seven days: the user's events, and the focus time Dayflow planned around them.
//  Dragging a task onto a time puts it there, in the calendar too.
//

import EventKit
import SwiftUI

struct TaskWeekView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  let actions: TaskActions

  @State private var events: [PlanBusyTime] = []
  @State private var past: [PlanEvent] = []

  private static let hourHeight = 46.0
  private static let hourWidth: CGFloat = 44
  private static let dayWidth: CGFloat = 92
  private static let sideWidth: CGFloat = 190

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
    plan = actions.plan
  }

  var body: some View {
    if plan.isOn {
      HStack(alignment: .top, spacing: 14) {
        side.frame(width: Self.sideWidth)
        VStack(alignment: .leading, spacing: 10) {
          if let batch = plan.state.batches.last, batch.changes.contains(where: { $0.from != nil })
          {
            PlanChangesCard(batch: batch, plan: plan)
          }
          week
        }
      }
      .onAppear(perform: load)
      .onChange(of: plan.state) { load() }
      .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in load() }
    } else {
      ScrollView {
        PlanSection(plan: plan, tasks: store)
          .frame(maxWidth: 760)
          .frame(maxWidth: .infinity)
      }
    }
  }

  private var days: [Date] {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    return (0..<DayPlanner.horizonDays).compactMap {
      calendar.date(byAdding: .day, value: $0, to: today)
    }
  }

  private func load() {
    guard let first = days.first, let last = days.last,
      let end = Calendar.current.date(byAdding: .day, value: 1, to: last)
    else { return }
    let newEvents = plan.events(from: first, to: end)
    let newPast = plan.pastBlocks(on: first)
    if newEvents != events { events = newEvents }
    if newPast != past { past = newPast }
  }

  // MARK: - Tasks without a time

  private var side: some View {
    let planned = Set(plan.upcoming().map(\.taskId))
    let open = actions.shown(store.openTasks.filter { !planned.contains($0.id) })
    return ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: 8) {
        TaskSectionTitle(title: String(localized: "Without a time"), count: open.count)
          .padding(.bottom, 2)
        Text(
          open.isEmpty
            ? String(localized: "Every open task has its time.")
            : String(localized: "Drag a task onto the time you want to do it.")
        )
        .font(.custom("Figtree", size: 12))
        .foregroundColor(theme.textMuted)
        .fixedSize(horizontal: false, vertical: true)
        ForEach(open) { TaskCard(task: $0, actions: actions, showsStage: true) }
      }
      .padding(.bottom, 20)
    }
  }

  // MARK: - Week

  private var week: some View {
    let blocks = plan.upcoming()
    let shown = days
    let layout = WeekLayout(
      settings: plan.settings,
      times: (events.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        + blocks.map { DateInterval(start: $0.start, end: $0.end) }
        + past.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) })
        .filter { time in shown.first.map { time.start >= $0 } ?? true },
      hourHeight: Self.hourHeight)
    return GeometryReader { page in
      let width = max(
        Self.dayWidth, (page.size.width - Self.hourWidth) / CGFloat(max(1, shown.count)))
      ScrollView(.horizontal, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 0) {
            Color.clear.frame(width: Self.hourWidth, height: 1)
            ForEach(shown, id: \.self) { day in
              WeekDayHeader(day: day, plan: plan, minutes: minutes(on: day, blocks))
                .frame(width: width)
            }
          }
          .padding(.bottom, 8)
          ScrollView(showsIndicators: false) {
            HStack(alignment: .top, spacing: 0) {
              WeekHours(layout: layout).frame(width: Self.hourWidth)
              ForEach(shown, id: \.self) { day in
                WeekDayColumn(
                  day: day, layout: layout, items: items(on: day, blocks, layout),
                  isFree: isFree(day), actions: actions
                )
                .frame(width: width)
              }
            }
            .padding(.vertical, 8)
          }
        }
        .frame(height: page.size.height)
      }
    }
  }

  private func isFree(_ day: Date) -> Bool {
    !plan.settings.workdays.contains(Calendar.current.component(.weekday, from: day))
      || plan.settings.daysOff.contains(TaskFormat.day(from: day))
  }

  private func minutes(on day: Date, _ blocks: [PlanBlock]) -> Int {
    blocks.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
      .reduce(0) { $0 + $1.minutes }
  }

  private func items(on day: Date, _ blocks: [PlanBlock], _ layout: WeekLayout) -> [WeekItem] {
    let all =
      events.map { WeekItem(kind: .event, title: $0.title, start: $0.start, end: $0.end) }
      + past.map { WeekItem(kind: .past, title: $0.title, start: $0.start, end: $0.end) }
      + blocks.map { WeekItem(kind: .block($0), title: $0.title, start: $0.start, end: $0.end) }
    var here = all.filter { $0.end >= $0.start && layout.frame(of: $0.time, on: day) != nil }
    for (index, lane) in WeekLayout.lanes(here.map(\.time)).enumerated() {
      here[index].lane = lane.lane
      here[index].laneCount = lane.count
    }
    return here
  }
}

struct WeekItem: Identifiable {
  enum Kind: Equatable {
    case event
    case past
    case block(PlanBlock)
  }

  var kind: Kind
  var title: String
  var start: Date
  var end: Date
  var lane = 0
  var laneCount = 1

  var time: DateInterval { DateInterval(start: start, end: end) }
  var id: String {
    if case .block(let block) = kind { return block.id }
    return "\(kind)-\(title)-\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)"
  }
}
