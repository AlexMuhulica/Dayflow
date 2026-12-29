//
//  TaskScout.swift
//  Dayflow
//
//  Looks at the record every now and then: what is new to do, what was worked on, what is done.
//  Each entry is read once, so a look is short. On this Mac it waits until nobody is typing.
//

import Combine
import Foundation

@MainActor
final class TaskScout: ObservableObject {
  static let shared = TaskScout()

  @Published private(set) var isLooking = false
  /// What a look brought that the user asked for.
  @Published private(set) var message: String?
  @Published private(set) var errorMessage: String?

  /// Called with what happened without the user asking for it.
  var onChanges: ((SmartTaskStore.AutomaticChanges) -> Void)?

  private let store: SmartTaskStore
  private let intelligence: TaskIntelligence
  private let defaults: UserDefaults
  private let activity: @Sendable (_ since: Date?) async -> TaskActivity
  private var lastAttempt: Date?
  private var isAssessing = false
  /// Tried without success, so they aren't tried over and over.
  private var skipped: Set<String> = []
  private var watcher: AnyCancellable?

  private static let lookedUntilKey = "taskScoutLookedUntil"
  private static let lastAttemptKey = "taskScoutLastAttempt"
  /// Less than this isn't worth a run.
  private static let leastMinutes = 20

  init(
    store: SmartTaskStore? = nil, intelligence: TaskIntelligence = TaskIntelligence(),
    defaults: UserDefaults = .standard,
    activity: @escaping @Sendable (_ since: Date?) async -> TaskActivity = {
      await TaskActivity.since($0)
    }
  ) {
    self.store = store ?? .shared
    self.intelligence = intelligence
    self.defaults = defaults
    self.activity = activity
    lastAttempt = defaults.object(forKey: Self.lastAttemptKey) as? Date
  }

  private(set) var lookedUntil: Date? {
    get { defaults.object(forKey: Self.lookedUntilKey) as? Date }
    set { defaults.set(newValue, forKey: Self.lookedUntilKey) }
  }

  // MARK: - When

  struct Situation {
    var sinceLastAttempt: TimeInterval?
    var isLocal: Bool
    /// How long nobody touched the keyboard or mouse.
    var idleSeconds: TimeInterval
    var isSavingPower: Bool
    var isInFocusSession: Bool
  }

  static func isTime(_ now: Situation) -> Bool {
    let since = now.sinceLastAttempt ?? .infinity
    guard now.isLocal else { return since >= 2 * 3600 }
    // The model takes half a minute of the graphics chip and a lot of memory. That goes unnoticed
    // in a short break; without one it happens after three hours anyway.
    guard since >= 3600, !now.isSavingPower, !now.isInFocusSession else { return false }
    return now.idleSeconds >= 90 || since >= 3 * 3600
  }

  /// Called every few minutes.
  func tick(now: Date = Date()) {
    // The app also starts to host unit tests, and those must not spend anything.
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
      !isLooking, store.does(.finds)
    else { return }
    let since = lastAttempt.map { now.timeIntervalSince($0) }
    guard since ?? .infinity >= 3600 else { return }
    Task {
      let isLocal = await TaskFinder.current.localModel() != nil
      let situation = Situation(
        sinceLastAttempt: since, isLocal: isLocal,
        idleSeconds: Double(InputIdle.currentIdleSeconds() ?? 0),
        isSavingPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
        isInFocusSession: FlowSessionMirror.shared.isSessionOn)
      if Self.isTime(situation) { await look(isAsked: false) }
    }
  }

  /// Tasks typed by hand get their estimate and their time a few seconds later.
  func start() {
    guard watcher == nil else { return }
    watcher = store.$tasks
      .debounce(for: .seconds(6), scheduler: DispatchQueue.main)
      .sink { [weak self] _ in Task { await self?.assessNew() } }
  }

  // MARK: - Looking

  func look(isAsked: Bool, now: Date = Date()) async {
    guard !isLooking else { return }
    isLooking = true
    message = nil
    errorMessage = nil
    defer { isLooking = false }

    let recent = await activity(lookedUntil)
    guard recent.minutes >= (isAsked ? 1 : Self.leastMinutes), let end = recent.end else {
      if isAsked { message = nothingNew }
      return
    }
    lastAttempt = now
    defaults.set(now, forKey: Self.lastAttemptKey)
    let context = TaskScoutPrompt.Context(
      openTasks: store.does(.tracksTime) || store.does(.finishes)
        ? store.trackableTasks : store.openTasks,
      knownTitles: store.closedTitles, projects: store.projects,
      matchesWork: store.does(.tracksTime) || store.does(.finishes), now: now)
    do {
      let report = try await intelligence.look(at: recent, context)
      lookedUntil = end
      let changes = store.apply(report, cards: recent.cards, now: now)
      if isAsked { message = Self.summary(changes) } else { onChanges?(changes) }
    } catch {
      if isAsked { errorMessage = error.localizedDescription }
    }
  }

  private var nothingNew: String {
    guard let lookedUntil else {
      return String(localized: "There is no activity from yesterday or today yet.")
    }
    return String(localized: "Nothing new since \(PlanText.time(lookedUntil)).")
  }

  static func summary(_ changes: SmartTaskStore.AutomaticChanges) -> String {
    var parts: [String] = []
    let new = changes.planned.count + changes.suggested.count
    if new > 0 {
      parts.append(
        new == 1 ? String(localized: "1 new task") : String(localized: "\(new) new tasks"))
    }
    if !changes.finished.isEmpty {
      parts.append(
        changes.finished.count == 1
          ? String(localized: "1 ticked off")
          : String(localized: "\(changes.finished.count) ticked off"))
    }
    if changes.timed > 0 {
      parts.append(
        changes.timed == 1
          ? String(localized: "Time recorded for 1 task")
          : String(localized: "Time recorded for \(changes.timed) tasks"))
    }
    return parts.isEmpty
      ? String(localized: "No new open tasks found.") : parts.joined(separator: " · ")
  }

  // MARK: - Judging

  func assessNew(now: Date = Date()) async {
    let new = store.unassessed(now: now).filter { !skipped.contains($0.id) }
    guard !new.isEmpty, !isAssessing, store.does(.sorts) else { return }
    isAssessing = true
    defer { isAssessing = false }
    // Whatever comes of it, once is enough.
    skipped.formUnion(new.map(\.id))
    if let assessments = try? await intelligence.assess(new, now: now) {
      store.apply(assessments, now: now)
    }
  }
}
