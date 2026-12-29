//
//  PlanCalendar.swift
//  Dayflow
//
//  The Mac's calendar as the planner sees it. Dayflow only ever writes to its own calendar and
//  only touches events it made; everything else is read to find free time.
//

import AppKit
import EventKit
import Foundation
import SwiftUI

enum PlanCalendarAccess: Equatable {
  case notAsked
  case granted
  case denied
}

struct PlanCalendarInfo: Identifiable, Equatable {
  var id: String
  var name: String
  var account: String
}

/// One of the user's own events, the way their calendar app shows it.
struct PlanShownEvent: Identifiable, Equatable {
  var id: String
  var title: String
  var start: Date
  var end: Date
  var isAllDay = false
  /// The color of its calendar. Nil when there is none.
  var color: Color?
}

@MainActor
protocol PlanCalendar: AnyObject {
  var access: PlanCalendarAccess { get }
  func requestAccess() async -> Bool
  /// Finds or creates Dayflow's calendar and returns its id.
  func prepare(existingID: String?) throws -> String
  func isAvailable(_ calendarID: String) -> Bool
  func otherCalendars(than calendarID: String?) -> [PlanCalendarInfo]
  func busyTimes(from: Date, to: Date, calendarID: String, ignoring: Set<String>) -> [PlanBusyTime]
  /// Everything that isn't from Dayflow, also what doesn't block time.
  func shownEvents(from: Date, to: Date, calendarID: String) -> [PlanShownEvent]
  func plannedEvents(from: Date, to: Date, calendarID: String) -> [PlanEvent]
  /// Returns the id of the event.
  func save(_ block: PlanBlock, eventID: String?, calendarID: String) throws -> String
  func remove(eventID: String, calendarID: String)
}

extension PlanCalendar {
  func shownEvents(from: Date, to: Date, calendarID: String) -> [PlanShownEvent] {
    busyTimes(from: from, to: to, calendarID: calendarID, ignoring: []).map {
      PlanShownEvent(
        id: "\($0.title)-\($0.start.timeIntervalSince1970)", title: $0.title, start: $0.start,
        end: $0.end)
    }
  }
}

@MainActor
final class EventKitPlanCalendar: PlanCalendar {
  enum Failure: LocalizedError {
    case noPlaceForCalendar

    var errorDescription: String? {
      String(localized: "Dayflow could not create its calendar. Check the accounts in Calendar.")
    }
  }

  private static let title = "Dayflow"
  private static let linkPrefix = "dayflow://plan/"

  private let store = EKEventStore()

  var access: PlanCalendarAccess {
    switch EKEventStore.authorizationStatus(for: .event) {
    case .fullAccess: return .granted
    case .notDetermined: return .notAsked
    default: return .denied
    }
  }

  func requestAccess() async -> Bool {
    let granted = (try? await store.requestFullAccessToEvents()) ?? false
    // The store was made before there was access and still believes it can't see anything.
    if granted { store.reset() }
    return granted
  }

  func prepare(existingID: String?) throws -> String {
    if let existingID, isAvailable(existingID) { return existingID }
    if let known = store.calendars(for: .event).first(where: {
      $0.title == Self.title && $0.allowsContentModifications && !$0.isSubscribed
    }) {
      return known.calendarIdentifier
    }
    // iCloud first, so the plan is on the phone too. Some accounts, like Google's, don't let
    // apps create calendars; then the next one is tried.
    let sources = store.sources.sorted { rank($0) < rank($1) }
    for source in sources where rank(source) < 9 {
      let calendar = EKCalendar(for: .event, eventStore: store)
      calendar.title = Self.title
      calendar.source = source
      calendar.cgColor = NSColor(red: 0.97, green: 0.45, blue: 0.2, alpha: 1).cgColor
      do {
        try store.saveCalendar(calendar, commit: true)
        return calendar.calendarIdentifier
      } catch {
        store.reset()
      }
    }
    throw Failure.noPlaceForCalendar
  }

  private func rank(_ source: EKSource) -> Int {
    switch source.sourceType {
    case .calDAV: return source.title.localizedCaseInsensitiveContains("icloud") ? 0 : 2
    case .local: return 1
    case .exchange: return 3
    default: return 9
    }
  }

  func isAvailable(_ calendarID: String) -> Bool {
    store.calendar(withIdentifier: calendarID) != nil
  }

  func otherCalendars(than calendarID: String?) -> [PlanCalendarInfo] {
    store.calendars(for: .event)
      .filter { $0.calendarIdentifier != calendarID && $0.type != .birthday }
      .map {
        PlanCalendarInfo(
          id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "")
      }
      .sorted { ($0.account, $0.name) < ($1.account, $1.name) }
  }

  func busyTimes(from: Date, to: Date, calendarID: String, ignoring: Set<String>)
    -> [PlanBusyTime]
  {
    let calendars = store.calendars(for: .event).filter {
      !ignoring.contains($0.calendarIdentifier) && $0.type != .birthday
    }
    return events(from: from, to: to, in: calendars).compactMap { event in
      guard !event.isAllDay, event.availability != .free, isOn(event, besides: calendarID)
      else { return nil }
      return PlanBusyTime(
        title: event.title ?? String(localized: "Event"), start: event.startDate,
        end: event.endDate)
    }
  }

  func shownEvents(from: Date, to: Date, calendarID: String) -> [PlanShownEvent] {
    let calendars = store.calendars(for: .event).filter { $0.type != .birthday }
    return events(from: from, to: to, in: calendars).compactMap { event in
      guard isOn(event, besides: calendarID) else { return nil }
      // Every occurrence of a repeating event has the same identifier.
      let id = "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)"
      return PlanShownEvent(
        id: id, title: event.title ?? String(localized: "Event"), start: event.startDate,
        end: event.endDate, isAllDay: event.isAllDay,
        color: event.calendar?.cgColor.map { Color(cgColor: $0) })
    }
  }

  /// Whether an event takes place and isn't one of Dayflow's own.
  private func isOn(_ event: EKEvent, besides calendarID: String) -> Bool {
    event.status != .canceled
      && (blockID(of: event) == nil || event.calendar?.calendarIdentifier != calendarID)
      && event.attendees?.contains(where: {
        $0.isCurrentUser && $0.participantStatus == .declined
      }) != true
  }

  func plannedEvents(from: Date, to: Date, calendarID: String) -> [PlanEvent] {
    guard let calendar = store.calendar(withIdentifier: calendarID) else { return [] }
    return events(from: from, to: to, in: [calendar]).compactMap { event in
      guard let id = event.eventIdentifier else { return nil }
      return PlanEvent(
        id: id, blockID: blockID(of: event), title: event.title ?? "", start: event.startDate,
        end: event.endDate)
    }
  }

  func save(_ block: PlanBlock, eventID: String?, calendarID: String) throws -> String {
    guard let calendar = store.calendar(withIdentifier: calendarID) else {
      throw Failure.noPlaceForCalendar
    }
    let event = eventID.flatMap { own($0, calendarID: calendarID) } ?? EKEvent(eventStore: store)
    event.calendar = calendar
    event.title = block.title
    event.startDate = block.start
    event.endDate = block.end
    event.url = URL(string: Self.linkPrefix + block.id)
    event.notes = String(
      localized:
        "Planned by Dayflow. If you move this, Dayflow keeps your time. If you delete it, Dayflow leaves the task alone for today."
    )
    try store.save(event, span: .thisEvent, commit: true)
    return event.eventIdentifier ?? ""
  }

  func remove(eventID: String, calendarID: String) {
    guard let event = own(eventID, calendarID: calendarID) else { return }
    try? store.remove(event, span: .thisEvent, commit: true)
  }

  /// An event Dayflow made. The check keeps a wrong id from ever reaching someone else's event.
  private func own(_ eventID: String, calendarID: String) -> EKEvent? {
    guard let event = store.event(withIdentifier: eventID),
      event.calendar?.calendarIdentifier == calendarID, blockID(of: event) != nil
    else { return nil }
    return event
  }

  private func blockID(of event: EKEvent) -> String? {
    guard let link = event.url?.absoluteString, link.hasPrefix(Self.linkPrefix) else { return nil }
    return String(link.dropFirst(Self.linkPrefix.count))
  }

  private func events(from: Date, to: Date, in calendars: [EKCalendar]) -> [EKEvent] {
    // An empty list would mean "all calendars" to EventKit.
    guard !calendars.isEmpty else { return [] }
    return store.events(
      matching: store.predicateForEvents(withStart: from, end: to, calendars: calendars))
  }
}
