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
    guard let end = planner.calendar.date(byAdding: .day, value: DayPlanner.horizonDays, to: now)
    else { return [] }
    return events(from: now, to: end)
  }

  func events(from start: Date, to end: Date) -> [PlanBusyTime] {
    guard isOn, calendarAccess.access == .granted, let id = state.calendarID else { return [] }
    return calendarAccess.busyTimes(
      from: start, to: end, calendarID: id, ignoring: state.settings.ignoredCalendars
    ).sorted { $0.start < $1.start }
  }

  /// The user's events for looking at them, also all-day ones and those that don't block time.
  func shownEvents(from start: Date, to end: Date) -> [PlanShownEvent] {
    guard isOn, calendarAccess.access == .granted, let id = state.calendarID else { return [] }
    return calendarAccess.shownEvents(from: start, to: end, calendarID: id)
      .sorted { $0.start < $1.start }
  }

  /// Planned time that is over and no longer part of the plan.
  func pastBlocks(from start: Date, to end: Date, now: Date = Date()) -> [PlanEvent] {
    guard isOn, start < now, calendarAccess.access == .granted, let id = state.calendarID
    else { return [] }
    let planned = Set(state.blocks.map(\.id))
    return calendarAccess.plannedEvents(from: start, to: min(end, now), calendarID: id)
      .filter { event in event.end <= now && !(event.blockID.map(planned.contains) ?? false) }
  }

  @discardableResult
  func startFocus(blockID: String, now: Date = Date()) -> Bool {
    guard let block = state.blocks.first(where: { $0.id == blockID }) else { return false }
    return LocalFlowSessionStore.shared.startSession(
      forTask: block.taskId, title: block.title, minutes: focusMinutes(of: block, now: now))
  }

  /// What is left of a planned time. With next to nothing left, a short session of its own.
  func focusMinutes(of block: PlanBlock, now: Date = Date()) -> Int {
    let left = Int(block.end.timeIntervalSince(max(now, block.start)) / 60)
    return left >= 5 ? left : 25
  }
}
