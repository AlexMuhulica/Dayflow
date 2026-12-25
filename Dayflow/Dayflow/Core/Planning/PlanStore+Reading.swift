//
//  PlanStore+Reading.swift
//  Dayflow
//
//  What others want to know from the plan.
//

import Foundation

extension PlanStore {
  /// What is still ahead, earliest first.
  func upcoming(now: Date = Date()) -> [PlanBlock] {
    state.blocks.filter { $0.end > now }.sorted { $0.start < $1.start }
  }

  /// The user's events in the coming days, for questions about their time.
  func events(now: Date = Date()) -> [PlanBusyTime] {
    guard isOn, calendarAccess.access == .granted, let id = state.calendarID,
      let end = planner.calendar.date(byAdding: .day, value: DayPlanner.horizonDays, to: now)
    else { return [] }
    return calendarAccess.busyTimes(
      from: now, to: end, calendarID: id, ignoring: state.settings.ignoredCalendars
    ).sorted { $0.start < $1.start }
  }

  @discardableResult
  func startFocus(blockID: String, now: Date = Date()) -> Bool {
    guard let block = state.blocks.first(where: { $0.id == blockID }) else { return false }
    let left = Int(block.end.timeIntervalSince(max(now, block.start)) / 60)
    return LocalFlowSessionStore.shared.startSession(
      forTask: block.taskId, title: block.title, minutes: left >= 5 ? left : 25)
  }
}
