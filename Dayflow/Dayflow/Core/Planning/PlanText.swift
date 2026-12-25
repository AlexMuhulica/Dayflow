//
//  PlanText.swift
//  Dayflow
//
//  How Dayflow talks about the plan.
//

import Foundation

enum PlanText {
  static func day(_ date: Date, now: Date = Date()) -> String {
    let calendar = Calendar.current
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
      ).day ?? 0
    switch days {
    case 0: return String(localized: "today")
    case 1: return String(localized: "tomorrow")
    default:
      return date.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated))
    }
  }

  static func time(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
  }

  /// From minutes after midnight.
  static func clock(_ minutes: Int) -> String {
    let start = Calendar.current.startOfDay(for: Date())
    return time(
      Calendar.current.date(
        bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: start)
        ?? start)
  }

  static func span(_ start: Date, _ end: Date) -> String { "\(time(start))–\(time(end))" }

  /// One sentence: what changed and why.
  static func sentence(_ change: PlanChange, now: Date = Date()) -> String {
    let title = change.title
    guard let to = change.to else {
      if case .conflict(let event) = change.reason {
        return String(localized: "“\(title)” gave way to “\(event)” and has no new time yet.")
      }
      return String(localized: "“\(title)” is off the plan for now.")
    }
    let new = "\(day(to.start, now: now)) \(span(to.start, to.end))"
    guard change.from != nil else { return String(localized: "“\(title)” is planned: \(new).") }
    let moved = String(localized: "“\(title)” moves to \(new).")
    switch change.reason {
    case .conflict(let event):
      return moved + " " + String(localized: "“\(event)” took the old time.")
    case .missed: return moved + " " + String(localized: "You didn't get to it before.")
    case .dayOff: return moved + " " + String(localized: "The old time stays free.")
    case .moreUrgent:
      return moved + " " + String(localized: "Something more urgent needed the time.")
    case .new, .notNeeded: return moved
    }
  }

  static func title(_ batch: PlanBatch) -> String {
    let count = batch.changes.count
    if batch.changes.allSatisfy({ $0.from == nil }) {
      return count == 1
        ? String(localized: "I planned 1 focus block")
        : String(localized: "I planned \(count) focus blocks")
    }
    return count == 1
      ? String(localized: "I changed your plan")
      : String(localized: "I changed your plan in \(count) places")
  }

  /// For a notification: the most important changes, the rest as a number.
  static func summary(_ batch: PlanBatch, now: Date = Date()) -> String {
    let sorted = batch.changes.sorted {
      ($0.from == nil ? 1 : 0, $0.to?.start ?? .distantPast)
        < ($1.from == nil ? 1 : 0, $1.to?.start ?? .distantPast)
    }
    var text = sorted.prefix(2).map { sentence($0, now: now) }.joined(separator: " ")
    let rest = sorted.count - 2
    if rest > 0 { text += " " + String(localized: "And \(rest) more.") }
    return text
  }
}
