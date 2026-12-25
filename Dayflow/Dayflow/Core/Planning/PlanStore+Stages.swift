//
//  PlanStore+Stages.swift
//  Dayflow
//
//  "When do you want to do it?" and the times in the calendar are two sides of the same
//  decision. This keeps them in step, whichever side the user changed.
//

import Foundation

extension PlanStore {
  /// The user decided when to do a task. "Today" makes room for it today, and taking it off
  /// today clears today's time. Works without a plan, too.
  /// Returns why it stays where it is, if so.
  @discardableResult
  func decide(_ taskID: String, _ stage: TaskStage, now: Date = Date()) -> TaskMoveProblem? {
    guard let task = tasks.tasks.first(where: { $0.id == taskID }) else { return nil }
    if stage == .later, task.isPressing(now: now) {
      if task.status == .suggested { tasks.move(taskID, to: .week, now: now) }
      return .dueSoon(task.title)
    }
    let wasToday = task.currentStage(now: now) == .today
    tasks.move(taskID, to: stage, now: now)
    guard isOn else { return nil }
    if stage == .today {
      // Whatever kept it off the plan before, this is newer.
      setExcluded(taskID, false, now: now)
    } else if wasToday {
      skipToday(taskID, now: now)
    } else {
      apply(now: now)
    }
    return nil
  }

  /// The user chose a time. The task is on for today exactly when one of its times is, and it
  /// can't stay undecided.
  func followTime(of taskID: String, now: Date) {
    guard let task = tasks.tasks.first(where: { $0.id == taskID }) else { return }
    let isToday = upcoming(now: now).contains {
      $0.taskId == taskID && planner.calendar.isDate($0.start, inSameDayAs: now)
    }
    let stage = task.currentStage(now: now)
    if isToday, stage != .today {
      tasks.move(taskID, to: .today, now: now)
    } else if !isToday, stage != .week {
      tasks.move(taskID, to: .week, now: now)
    }
  }
}
