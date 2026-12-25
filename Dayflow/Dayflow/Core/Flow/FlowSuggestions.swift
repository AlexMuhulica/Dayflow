//
//  FlowSuggestions.swift
//  Dayflow
//
//  What a Flow session could be about right now. Put together from the calendar plan, the
//  tasks, and what Dayflow found on the timeline, so it costs no AI run.
//

import Foundation

struct FlowSuggestion: Identifiable, Equatable {
  enum Reason: Equatable {
    /// Its focus time in the calendar is going on.
    case running(until: Date)
    case planned(at: Date)
    case chosenForToday
    case due(day: String)
    case thisWeek
    case unsorted
    /// Dayflow found it on the timeline and nobody has said yet that it is a task.
    case found
  }

  let taskID: String
  let title: String
  let reason: Reason
  /// How long a session for only this would take.
  let minutes: Int

  var id: String { taskID }

  static let limit = 4

  /// `goals` are the tasks that already are goals of the session.
  @MainActor
  static func current(
    tasks: SmartTaskStore, plan: PlanStore, goals: Set<String> = [], now: Date = Date()
  ) -> [FlowSuggestion] {
    var used = goals
    var own: [FlowSuggestion] = []

    func add(_ task: SmartTask, _ reason: Reason, minutes: Int? = nil) {
      guard used.insert(task.id).inserted else { return }
      own.append(
        FlowSuggestion(
          taskID: task.id, title: task.title, reason: reason,
          minutes: minutes ?? tasks.remainingMinutes(for: task)))
    }

    let open = tasks.openTasks
    if plan.isOn {
      for block in plan.upcoming(now: now)
      where Calendar.current.isDate(block.start, inSameDayAs: now) {
        guard let task = open.first(where: { $0.id == block.taskId }) else { continue }
        add(
          task, block.start <= now ? .running(until: block.end) : .planned(at: block.start),
          minutes: plan.focusMinutes(of: block, now: now))
      }
    }
    for task in open where task.isPressing(now: now) || task.currentStage(now: now) == .today {
      if task.isPressing(now: now), let day = task.dueDay {
        add(task, .due(day: day))
      } else {
        add(task, .chosenForToday)
      }
    }
    for task in open where task.currentStage(now: now) == .week { add(task, .thisWeek) }
    for task in open where task.currentStage(now: now) == .inbox { add(task, .unsorted) }

    let found = tasks.suggestions.filter { !used.contains($0.id) }.map {
      FlowSuggestion(
        taskID: $0.id, title: $0.title, reason: .found, minutes: tasks.remainingMinutes(for: $0))
    }
    // One place stays free for a find; without it, a long list would hide them for good.
    let shown = own.prefix(found.isEmpty ? limit : limit - 1)
    return Array(shown + found.prefix(limit - shown.count))
  }

  /// Working on something now also answers when to do it.
  @MainActor
  func settle(in tasks: SmartTaskStore, plan: PlanStore, now: Date = Date()) {
    guard let task = tasks.tasks.first(where: { $0.id == taskID }),
      task.status == .suggested || task.currentStage(now: now) == .inbox
    else { return }
    _ = plan.decide(taskID, .today, now: now)
  }

  var reasonText: String {
    switch reason {
    case .running(let end):
      return String(localized: "Planned for now, until \(PlanText.time(end))")
    case .planned(let start): return String(localized: "Planned for \(PlanText.time(start))")
    case .chosenForToday: return String(localized: "Chosen for today")
    case .due(let day): return String(localized: "Due \(TaskFormat.due(day).text)")
    case .thisWeek: return TaskStage.week.displayName
    case .unsorted: return String(localized: "In your inbox")
    case .found: return String(localized: "Found by Dayflow")
    }
  }

  var icon: String {
    switch reason {
    case .running, .planned: return "calendar"
    case .chosenForToday: return TaskStage.today.icon
    case .due: return "flag"
    case .thisWeek: return TaskStage.week.icon
    case .unsorted: return TaskStage.inbox.icon
    case .found: return "sparkles"
    }
  }
}
