//
//  TaskCalendarView.swift
//  Dayflow
//
//  The calendar of the Tasks tab: the user's events, the focus time planned around them, and a
//  narrow strip with what really happened.
//

import EventKit
import SwiftUI

struct TaskCalendarView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  let actions: TaskActions

  @AppStorage("calendarDayCount") private var dayCount = 7
  @AppStorage("calendarShowsTasks") private var showsTasks = true
  @AppStorage("calendarShowsActual") private var showsActual = true
  @State private var range = CalendarRange(dayCount: 7)

  static let hourHeight = 52.0
  private static let sideWidth: CGFloat = 200

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
    plan = actions.plan
  }

  var body: some View {
    if plan.isOn {
      VStack(alignment: .leading, spacing: 12) {
        CalendarHeader(
          range: $range, dayCount: $dayCount, showsTasks: $showsTasks, showsActual: $showsActual,
          plan: plan)
        if let batch = plan.state.batches.last, batch.changes.contains(where: { $0.from != nil }) {
          PlanChangesCard(batch: batch, plan: plan)
        }
        HStack(alignment: .top, spacing: 14) {
          if showsTasks {
            CalendarTaskList(actions: actions).frame(width: Self.sideWidth)
              .transition(.move(edge: .leading).combined(with: .opacity))
          }
          CalendarPage(
            range: range, showsActual: showsActual, actions: actions, onShowDay: show)
        }
      }
      .onAppear {
        if range.dayCount != dayCount { range = CalendarRange(dayCount: dayCount) }
      }
      .onChange(of: dayCount) { _, new in
        let today = Date()
        range = CalendarRange(
          dayCount: new, containing: range.contains(today) ? today : range.first)
      }
    } else {
      ScrollView {
        PlanSection(plan: plan, tasks: store)
          .frame(maxWidth: 760)
          .frame(maxWidth: .infinity)
      }
    }
  }

  private func show(_ day: Date) {
    dayCount = 1
    range = CalendarRange(dayCount: 1, containing: day)
  }
}

// MARK: - Header

private struct CalendarHeader: View {
  @Environment(\.dayflowTheme) private var theme
  @Binding var range: CalendarRange
  @Binding var dayCount: Int
  @Binding var showsTasks: Bool
  @Binding var showsActual: Bool
  let plan: PlanStore
  @State private var showsSettings = false

  var body: some View {
    HStack(spacing: 10) {
      TaskIconButton(
        icon: "sidebar.left", label: String(localized: "Tasks without a time"),
        tint: showsTasks ? theme.accent : nil
      ) { withAnimation(.snappy(duration: 0.24)) { showsTasks.toggle() } }
      HStack(spacing: 2) {
        TaskIconButton(icon: "chevron.left", label: String(localized: "Back")) { move(-1) }
        Button("Today") {
          withAnimation(.snappy(duration: 0.24)) { range = CalendarRange(dayCount: dayCount) }
        }
        .buttonStyle(DayflowPillButtonStyle())
        TaskIconButton(icon: "chevron.right", label: String(localized: "Forward")) { move(1) }
      }
      Text(range.title)
        .font(
          theme.isGlass
            ? .system(size: 15, weight: .semibold) : .custom("InstrumentSerif-Regular", size: 22)
        )
        .foregroundColor(theme.textPrimary)
        .lineLimit(1)
        .contentTransition(.numericText())
      Spacer(minLength: 8)
      TaskIconButton(
        icon: "clock.arrow.circlepath", label: String(localized: "Show what really happened"),
        tint: showsActual ? theme.accent : nil
      ) { withAnimation(.easeOut(duration: 0.18)) { showsActual.toggle() } }
      TaskIconButton(
        icon: "slider.horizontal.3", label: String(localized: "Work hours and days off")
      ) { showsSettings = true }
      .dayflowPopup(isPresented: $showsSettings) { PlanSettingsView(plan: plan) }
      DayflowSegments(
        selection: $dayCount,
        options: [
          DayflowOption(value: 1, title: String(localized: "Day")),
          DayflowOption(value: 7, title: String(localized: "Week")),
        ])
    }
  }

  private func move(_ steps: Int) {
    withAnimation(.snappy(duration: 0.24)) { range = range.moved(by: steps) }
  }
}

// MARK: - Tasks without a time

private struct CalendarTaskList: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  let actions: TaskActions

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
    plan = actions.plan
  }

  var body: some View {
    let planned = Set(plan.upcoming().map(\.taskId))
    let open = actions.shown(store.openTasks.filter { !planned.contains($0.id) })
    ScrollView(showsIndicators: false) {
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
}

// MARK: - Days

struct CalendarPage: View {
  let range: CalendarRange
  let showsActual: Bool
  let actions: TaskActions
  let onShowDay: (Date) -> Void

  @ObservedObject private var plan: PlanStore
  @State private var events: [PlanShownEvent] = []
  @State private var past: [PlanEvent] = []
  @State private var actuals: [CalendarActual] = []
  @State private var drag = CalendarDrag()

  private static let hourWidth = 48.0
  private static let shortestDay = 92.0

  init(
    range: CalendarRange, showsActual: Bool = true, actions: TaskActions,
    onShowDay: @escaping (Date) -> Void
  ) {
    self.range = range
    self.showsActual = showsActual
    self.actions = actions
    self.onShowDay = onShowDay
    plan = actions.plan
  }

  var body: some View {
    page
      .onAppear { loadEvents() }
      .onChange(of: range) { loadEvents() }
      .onChange(of: plan.state) { loadEvents() }
      .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
        loadEvents()
      }
      .task(id: range) { await loadActuals() }
      .onReceive(NotificationCenter.default.publisher(for: .timelineDataUpdated)) { _ in
        Task { await loadActuals() }
      }
  }

  @ViewBuilder
  private var page: some View {
    let days = range.days
    let blocks = actions.plan.upcoming()
    let layout = WeekLayout(hourHeight: TaskCalendarView.hourHeight)
    let entries = CalendarEntry.arrange(
      events: events, pauses: actions.plan.settings.pauses, past: past, blocks: blocks,
      doneTitles: Set(actions.store.doneTasks.map { SmartTask.fingerprint($0.title) }),
      days: days, layout: layout)
    GeometryReader { page in
      let width = max(
        Self.shortestDay, (page.size.width - Self.hourWidth) / Double(max(1, days.count)))
      let geometry = CalendarGeometry(layout: layout, days: days, columnWidth: width)
      ScrollView(.horizontal, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: Self.hourWidth, height: 1)
            ForEach(days, id: \.self) { day in
              CalendarDayHeader(
                day: day, plan: actions.plan, minutes: minutes(on: day, blocks),
                allDay: allDay(on: day), onShowDay: onShowDay
              )
              .frame(width: width)
            }
          }
          .padding(.bottom, 8)
          ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
              HStack(alignment: .top, spacing: 0) {
                CalendarHours(layout: layout).frame(width: Self.hourWidth)
                CalendarGrid(
                  geometry: geometry, entries: entries, actuals: showsActual ? actuals : [],
                  openTimes: days.map { actions.plan.planner.openTimes(on: $0) }, drag: drag,
                  actions: actions)
              }
              .padding(.vertical, 8)
            }
            .onAppear {
              scroll.scrollTo(CalendarHours.anchor(firstHour), anchor: .top)
            }
          }
        }
        .frame(height: page.size.height)
      }
    }
  }

  private func loadEvents() {
    let newEvents = plan.shownEvents(from: range.first, to: range.end)
    let newPast = plan.pastBlocks(from: range.first, to: range.end)
    if newEvents != events { events = newEvents }
    if newPast != past { past = newPast }
  }

  private func loadActuals() async {
    let shown = range
    let new =
      shown.first < Date() ? await CalendarActual.load(from: shown.first, to: shown.end) : []
    if shown == range, new != actuals { actuals = new }
  }

  /// Where the day begins to matter: an hour before now, or the start of work.
  private var firstHour: Int {
    let start = actions.plan.settings.dayStart / 60
    guard range.contains(Date()) else { return start }
    let now = Calendar.current.component(.hour, from: Date()) - 1
    return max(0, range.dayCount == 1 ? now : min(start, now))
  }

  private func minutes(on day: Date, _ blocks: [PlanBlock]) -> Int {
    blocks.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
      .reduce(0) { $0 + $1.minutes }
  }

  private func allDay(on day: Date) -> [PlanShownEvent] {
    guard let next = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return [] }
    return events.filter { $0.isAllDay && $0.start < next && $0.end > day }
  }
}

private struct CalendarDayHeader: View {
  @Environment(\.dayflowTheme) private var theme
  let day: Date
  let plan: PlanStore
  let minutes: Int
  let allDay: [PlanShownEvent]
  let onShowDay: (Date) -> Void

  private var isToday: Bool { Calendar.current.isDateInToday(day) }
  private var isOff: Bool { plan.settings.daysOff.contains(TaskFormat.day(from: day)) }

  var body: some View {
    VStack(spacing: 4) {
      DayflowMenu(items: choices) { label }
      ForEach(allDay.prefix(2)) { event in
        Text(event.title)
          .font(.custom("Figtree", size: 10.5).weight(.medium))
          .foregroundColor(theme.textPrimary)
          .lineLimit(1)
          .padding(.horizontal, 6)
          .frame(maxWidth: .infinity, minHeight: 17, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
              .fill((event.color ?? theme.textMuted).opacity(theme.isDark ? 0.3 : 0.2))
          )
          .padding(.horizontal, 3)
          .help(event.title)
      }
      if allDay.count > 2 {
        Text("+\(allDay.count - 2)")
          .font(.custom("Figtree", size: 10.5))
          .foregroundColor(theme.textMuted)
          .help(allDay.dropFirst(2).map(\.title).joined(separator: "\n"))
      }
    }
  }

  private var label: some View {
    VStack(spacing: 2) {
      Text(day.formatted(Date.FormatStyle().weekday(.abbreviated).day()))
        .font(.custom("Figtree", size: 13).weight(isToday ? .bold : .medium))
        .foregroundColor(isToday ? theme.accent : theme.textPrimary)
      Text(isOff ? String(localized: "Day off") : minutes > 0 ? TaskFormat.minutes(minutes) : " ")
        .font(.custom("Figtree", size: 11))
        .foregroundColor(theme.textMuted)
    }
    .lineLimit(1)
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
  }

  private func choices() -> [DayflowMenuItem] {
    [
      DayflowMenuItem(title: String(localized: "Show this day"), icon: "calendar.day.timeline.left")
      { onShowDay(day) },
      DayflowMenuItem(
        title: isOff
          ? String(localized: "Work on this day") : String(localized: "Take this day off"),
        icon: isOff ? "briefcase" : "cup.and.saucer"
      ) { plan.setDayOff(TaskFormat.day(from: day), !isOff) },
    ]
  }
}
