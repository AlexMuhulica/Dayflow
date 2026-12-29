//
//  DayOverview.swift
//  Dayflow
//
//  The day in two sentences, for the top of the Today tab and the morning notification. Put
//  together from what is already known, so it costs no AI run.
//

import Foundation

struct DayOverview: Equatable {
  var blocks: [PlanBlock] = []
  /// Titles of tasks due today or earlier.
  var due: [String] = []
  /// Results that wait for the user.
  var waiting = 0
  /// Tasks for today that Dayflow could take part of the work off.
  var offers: [SmartTask] = []
  /// New suggestions from the timeline.
  var suggestions = 0
  /// Everything in the inbox, suggestions included.
  var unsorted = 0
  /// Tasks chosen for today.
  var chosen = 0
  var isDayOff = false

  @MainActor
  static func current(
    tasks: SmartTaskStore, plan: PlanStore, assist: TaskAssistStore, now: Date = Date()
  ) -> DayOverview {
    let today = TaskFormat.day(from: now)
    let blocks = blocks(of: plan, now: now)
    let todaysTasks = todaysTasks(in: tasks, blocks: blocks, now: now)
    return DayOverview(
      blocks: blocks,
      due: todaysTasks.filter { $0.dueDay.map { $0 <= today } ?? false }.map(\.title),
      waiting: assist.waiting.filter { result in
        tasks.tasks.contains { $0.id == result.taskId && $0.status == .open }
      }.count,
      offers: offers(among: todaysTasks, results: assist.results),
      suggestions: tasks.suggestions.count, unsorted: tasks.unsorted(now: now).count,
      chosen: todaysTasks.count,
      isDayOff: plan.isOn && plan.settings.daysOff.contains(today))
  }

  @MainActor
  static func blocks(of plan: PlanStore, now: Date) -> [PlanBlock] {
    guard plan.isOn else { return [] }
    return plan.upcoming(now: now).filter { Calendar.current.isDate($0.start, inSameDayAs: now) }
  }

  /// What really is up today: chosen for today, planned for today, or due. In the order of the
  /// plan, then by how much it matters.
  @MainActor
  static func todaysTasks(in tasks: SmartTaskStore, blocks: [PlanBlock], now: Date = Date())
    -> [SmartTask]
  {
    var starts: [String: Date] = [:]
    for block in blocks {
      starts[block.taskId] = min(starts[block.taskId] ?? block.start, block.start)
    }
    let today = tasks.openTasks.filter {
      starts[$0.id] != nil || $0.currentStage(now: now) == .today
        || ($0.daysLeft(now: now).map { $0 <= 0 } ?? false)
    }
    // Sorting keeps the order of `openTasks` for equal times.
    return today.enumerated().sorted { a, b in
      let (first, second) = (starts[a.element.id], starts[b.element.id])
      if first != second { return first ?? .distantFuture < second ?? .distantFuture }
      return a.offset < b.offset
    }.map(\.element)
  }

  /// Only where somebody judged that help fits; guessing by the kind of work would offer
  /// something for everything.
  static func offers(among tasks: [SmartTask], results: [String: TaskResult]) -> [SmartTask] {
    tasks.filter { task in
      guard let assist = task.assist, assist != .none else { return false }
      return results[task.id] == nil
    }
  }

  static func greeting(name: String, now: Date = Date()) -> String {
    let hour = Calendar.current.component(.hour, from: now)
    switch hour {
    case 4..<11: return String(localized: "Good morning, \(name)")
    case 18..<24, 0..<4: return String(localized: "Good evening, \(name)")
    default: return String(localized: "Hello, \(name)")
    }
  }

  var sentences: [String] {
    var parts: [String] = []
    if isDayOff { parts.append(String(localized: "Today is your day off.")) }
    if let first = blocks.first {
      let start = PlanText.time(first.start)
      parts.append(
        blocks.count == 1
          ? String(localized: "One focus block today: “\(first.title)” at \(start).")
          : String(
            localized: "\(blocks.count) focus blocks today, next “\(first.title)” at \(start)."))
    }
    if blocks.isEmpty, chosen > 0 {
      parts.append(
        chosen == 1
          ? String(localized: "You chose 1 task for today.")
          : String(localized: "You chose \(chosen) tasks for today."))
    }
    if due.count == 1 {
      parts.append(String(localized: "“\(due[0])” is due."))
    } else if due.count > 1 {
      parts.append(String(localized: "\(due.count) tasks are due."))
    }
    if waiting == 1 {
      parts.append(String(localized: "One result is waiting for you."))
    } else if waiting > 1 {
      parts.append(String(localized: "\(waiting) results are waiting for you."))
    }
    if offers.count == 1 {
      parts.append(String(localized: "I can take something off your hands: “\(offers[0].title)”."))
    } else if offers.count > 1 {
      parts.append(String(localized: "I can help with \(offers.count) tasks."))
    }
    if parts.isEmpty, suggestions > 0 {
      parts.append(
        suggestions == 1
          ? String(localized: "I found something that may be a task.")
          : String(localized: "I found \(suggestions) things that may be tasks."))
    }
    return parts
  }
}

/// One notification a day, when work begins and there is something to say.
@MainActor
final class MorningOverview {
  static let shared = MorningOverview()

  static let enabledKey = "assistantMorningOverview"
  private static let sentDayKey = "assistantMorningOverviewDay"
  /// Someone who opens the Mac in the afternoon doesn't need the morning anymore.
  private static let window = 3 * 60

  private var timer: Timer?

  func start() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.check() }
    }
    timer.tolerance = 15
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func check(now: Date = Date()) {
    let defaults = UserDefaults.standard
    let settings = PlanStore.shared.settings
    guard defaults.object(forKey: Self.enabledKey) as? Bool ?? true,
      Self.isTime(now, settings: settings, lastDay: defaults.string(forKey: Self.sentDayKey)),
      !FlowSessionMirror.shared.isSessionOn
    else { return }
    defaults.set(TaskFormat.day(from: now), forKey: Self.sentDayKey)
    let overview = DayOverview.current(
      tasks: .shared, plan: .shared, assist: .shared, now: now)
    NotificationService.shared.notifyMorning(overview, now: now)
  }

  static func isTime(_ now: Date, settings: PlanSettings, lastDay: String?) -> Bool {
    let parts = Calendar.current.dateComponents([.hour, .minute, .weekday], from: now)
    let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    let day = TaskFormat.day(from: now)
    return lastDay != day && settings.workdays.contains(parts.weekday ?? 0)
      && !settings.daysOff.contains(day)
      && (settings.dayStart - 15..<settings.dayStart + window).contains(minute)
  }
}
