//
//  PlanModels.swift
//  Dayflow
//
//  Focus time Dayflow plans for tasks, and the rules the user sets for it.
//

import Foundation

/// A stretch of focus time for one task. Dayflow writes it into its own calendar.
struct PlanBlock: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var taskId: String
  var title: String
  var start: Date
  var end: Date
  /// The user chose this time, so planning leaves it alone.
  var isPinned = false

  var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
}

/// One-off time that stays free, e.g. an afternoon off.
struct PlanPause: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var start: Date
  var end: Date
}

struct PlanSettings: Codable, Equatable, Sendable {
  var isOn = false
  /// `Calendar` weekday numbers, 1 is Sunday.
  var workdays: Set<Int> = [2, 3, 4, 5, 6]
  /// Minutes after midnight.
  var dayStart = 9 * 60
  var dayEnd = 18 * 60
  var hasBreak = true
  var breakStart = 12 * 60 + 30
  var breakMinutes = 45
  /// At most this much planned focus time per day. A full day of it is not realistic.
  var maxFocusMinutes = 4 * 60
  /// yyyy-MM-dd
  var daysOff: Set<String> = []
  var pauses: [PlanPause] = []
  /// Calendars whose events don't block time.
  var ignoredCalendars: Set<String> = []
}

/// What the planner needs to know about a task.
struct PlanTask: Equatable, Sendable {
  var id: String
  var title: String
  var remainingMinutes: Int
  /// yyyy-MM-dd
  var dueDay: String?
  var priorityRank = 1
  /// Days (yyyy-MM-dd) the user doesn't want it on.
  var skippedDays: Set<String> = []
}

struct PlanBusyTime: Equatable, Sendable {
  var title: String
  var start: Date
  var end: Date
}

struct PlanChange: Codable, Identifiable, Equatable, Sendable {
  enum Reason: Codable, Equatable, Sendable {
    case new
    /// An event with this title is now at that time.
    case conflict(String)
    /// The time passed and the task is still open.
    case missed
    case dayOff
    case moreUrgent
    /// Done, deleted, or shorter than planned.
    case notNeeded
  }

  var id: String = UUID().uuidString
  var taskId: String
  var title: String
  var from: DateInterval?
  var to: DateInterval?
  var reason: Reason
}

/// Changes made in one go, so they can be told and taken back together.
struct PlanBatch: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var date: Date
  var changes: [PlanChange]
  /// The plan before, while the batch can still be undone.
  var before: [PlanBlock]?
}

/// The calendar event of a block as Dayflow last wrote it. A difference to the calendar means
/// the user moved it.
struct PlanEvent: Codable, Equatable, Sendable {
  var id: String
  var blockID: String?
  var title: String
  var start: Date
  var end: Date
}

struct PlanState: Codable, Equatable, Sendable {
  var settings = PlanSettings()
  var blocks: [PlanBlock] = []
  /// By block id.
  var written: [String: PlanEvent] = [:]
  var calendarID: String?
  var batches: [PlanBatch] = []
  /// By task id: days (yyyy-MM-dd) the user took it off the plan.
  var skippedDays: [String: Set<String>] = [:]
  /// Tasks that are never planned.
  var excluded: Set<String> = []
  /// When each task was last worked on in Flow.
  var lastFocus: [String: Date] = [:]
}
