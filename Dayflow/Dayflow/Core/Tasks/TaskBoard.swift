//
//  TaskBoard.swift
//  Dayflow
//
//  When the user wants to deal with a task, and how much it matters. The board, the matrix, the
//  week, and the planner all read the same answers, so moving a task in one of them moves it
//  everywhere.
//

import Foundation

enum TaskStage: String, Codable, CaseIterable, Sendable {
  /// Not decided yet. Isn't planned.
  case inbox
  /// Kept, but not now. Isn't planned.
  case later
  case week
  /// Holds for the day it was chosen on.
  case today

  var displayName: String {
    switch self {
    case .inbox: return String(localized: "Inbox")
    case .later: return String(localized: "Later")
    case .week: return String(localized: "This week")
    case .today: return String(localized: "Today")
    }
  }

  var icon: String {
    switch self {
    case .inbox: return "tray"
    case .later: return "clock.arrow.circlepath"
    case .week: return "calendar"
    case .today: return "sun.max"
    }
  }

  /// The answers to "when?".
  static let choices: [TaskStage] = [.today, .week, .later]
}

/// The Eisenhower matrix, named by what to do instead of by its axes.
enum TaskQuadrant: Int, CaseIterable, Sendable {
  case doNow
  case schedule
  case handOff
  case letGo

  init(isImportant: Bool, isUrgent: Bool) {
    switch (isImportant, isUrgent) {
    case (true, true): self = .doNow
    case (true, false): self = .schedule
    case (false, true): self = .handOff
    case (false, false): self = .letGo
    }
  }

  var isImportant: Bool { self == .doNow || self == .schedule }
  var isUrgent: Bool { self == .doNow || self == .handOff }

  var title: String {
    switch self {
    case .doNow: return String(localized: "Do it now")
    case .schedule: return String(localized: "Set time aside")
    case .handOff: return String(localized: "Get it off the table")
    case .letGo: return String(localized: "Later or never")
    }
  }

  var subtitle: String {
    switch self {
    case .doNow: return String(localized: "Important and urgent")
    case .schedule: return String(localized: "Important, not urgent")
    case .handOff: return String(localized: "Urgent, not important. Dayflow can help.")
    case .letGo: return String(localized: "Neither important nor urgent")
    }
  }
}

extension SmartTask {
  /// This close to its due date, a task is urgent whatever anyone marked.
  static let urgentDays = 3
  /// This close to its due date, a task can't wait for later.
  static let pressingDays = 1

  /// Days until it is due, negative when overdue.
  func daysLeft(now: Date = Date()) -> Int? {
    guard let due = dueDay.flatMap(TaskFormat.date(fromDay:)) else { return nil }
    let calendar = Calendar.current
    return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: due).day
  }

  func isPressing(now: Date = Date()) -> Bool {
    daysLeft(now: now).map { $0 <= Self.pressingDays } ?? false
  }

  /// Where the task stands now. "Today" is over at midnight, and a task that is about to be due
  /// doesn't stay hidden under "Later".
  func currentStage(now: Date = Date()) -> TaskStage {
    switch stage {
    case .today: return stageDay == TaskFormat.day(from: now) ? .today : .week
    case .later: return isPressing(now: now) ? .week : .later
    case .inbox, .week: return stage
    }
  }

  /// It was meant for an earlier day and is still open.
  func isLeftOver(now: Date = Date()) -> Bool {
    stage == .today && status == .open && currentStage(now: now) == .week
  }

  /// Focus time is only planned for what the user decided to do, and for what is about to be due.
  func isPlannable(now: Date = Date()) -> Bool {
    kind == .task && status == .open
      && ([.today, .week].contains(currentStage(now: now)) || isPressing(now: now))
  }

  var isImportant: Bool { priority == .high }

  func isUrgentByDate(now: Date = Date()) -> Bool {
    daysLeft(now: now).map { $0 <= Self.urgentDays } ?? false
  }

  func isUrgent(now: Date = Date()) -> Bool { markedUrgent || isUrgentByDate(now: now) }

  func quadrant(now: Date = Date()) -> TaskQuadrant {
    TaskQuadrant(isImportant: isImportant, isUrgent: isUrgent(now: now))
  }

  /// Smaller comes first when the due date doesn't decide.
  func rank(now: Date = Date()) -> Int {
    priority == .low && !isUrgent(now: now) ? 4 : quadrant(now: now).rawValue
  }

  /// What to offer first for a task that isn't sorted yet.
  func proposedStage(now: Date = Date()) -> TaskStage {
    if isPressing(now: now) { return .today }
    // A suggestion comes with a time that was read from the record.
    if status == .suggested, stage != .inbox { return stage }
    if isImportant || isUrgent(now: now) { return .week }
    return daysLeft(now: now).map { $0 <= 7 } ?? false ? .week : .later
  }
}

/// What a board or matrix can say about a move that isn't possible.
enum TaskMoveProblem: Equatable {
  case dueSoon(String)

  var message: String {
    switch self {
    case .dueSoon(let title):
      return String(
        localized: "“\(title)” is due soon, so it stays here. Change the due date to move it.")
    }
  }
}

// MARK: - Store

extension SmartTaskStore {
  /// What waits for a decision: suggestions and new tasks, newest first.
  func unsorted(now: Date = Date()) -> [SmartTask] {
    (suggestions + openTasks.filter { $0.currentStage(now: now) == .inbox })
      .sorted { $0.createdAt > $1.createdAt }
  }

  func open(in stage: TaskStage, now: Date = Date()) -> [SmartTask] {
    openTasks.filter { $0.currentStage(now: now) == stage }
  }

  func open(in quadrant: TaskQuadrant, now: Date = Date()) -> [SmartTask] {
    openTasks.filter { $0.quadrant(now: now) == quadrant }
  }

  /// All projects in use, by name.
  var projects: [String] {
    let used = tasks.filter { $0.status == .open || $0.status == .done }.compactMap(\.project)
    return Set(used).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  /// Focused work that is left. Longer than planned and still open means it needs more time;
  /// nobody knows how much.
  func remainingMinutes(for task: SmartTask) -> Int {
    let planned = plannedMinutes(for: task) ?? Self.defaultMinutes
    let left = planned - task.workedMinutes
    return left > 0 ? max(15, left) : 30
  }

  /// Also accepts a suggestion. Use `PlanStore.decide` from the interface, so the plan follows.
  func move(_ id: String, to stage: TaskStage, now: Date = Date()) {
    change(id) {
      if $0.status == .suggested { $0.status = .open }
      $0.stage = stage
      $0.stageDay = stage == .today ? TaskFormat.day(from: now) : nil
    }
  }

  /// Returns why it couldn't be done completely, if so.
  func move(_ id: String, to quadrant: TaskQuadrant, now: Date = Date()) -> TaskMoveProblem? {
    guard let task = tasks.first(where: { $0.id == id }) else { return nil }
    change(id) {
      $0.setImportant(quadrant.isImportant)
      $0.markedUrgent = quadrant.isUrgent && !$0.isUrgentByDate(now: now)
    }
    return !quadrant.isUrgent && task.isUrgentByDate(now: now) ? .dueSoon(task.title) : nil
  }
}

extension SmartTask {
  /// "Low" stays what it was; it is unimportant already.
  mutating func setImportant(_ isImportant: Bool) {
    if isImportant { priority = .high } else if priority == .high { priority = .normal }
  }
}
