//
//  LocalFlowSessionStore.swift
//  Dayflow
//
//  Fully local, offline-capable Flow session manager. Owns goals, session
//  configuration, live distraction/focus intervals, and saved session history,
//  and drives FlowSessionMirror directly (including menu bar controls and
//  overlay actions) with no hosted web app or remote backend required.
//

import Combine
import Foundation

struct LocalFlowTask: Codable, Identifiable, Equatable {
  var id: String = UUID().uuidString
  var title: String
  var isCompleted: Bool = false
  var completedByFlow: Bool = false
  var createdAt: Date = Date()
  /// The Tasks tab entry this goal stands for.
  var linkedTaskID: String? = nil
}

struct LocalFlowDistractionInterval: Codable, Equatable {
  var startedAt: Date
  var endedAt: Date?
}

struct LocalFlowSessionRecord: Codable, Identifiable, Equatable {
  var id: String = UUID().uuidString
  var startedAt: Date
  var endedAt: Date
  var alertStyle: FlowAlertStyle
  var plannedMinutes: Int?
  var goals: [String]
  var completedGoals: [String]
  var focusedSeconds: Int
  var distractedSeconds: Int
  var breakSeconds: Int
  var distractionCount: Int
  var entries: [FlowSessionTimeline.Entry]
  var watchProblem: String?

  var totalWorkSeconds: Int { focusedSeconds + distractedSeconds }

  var focusPercentage: Int {
    guard totalWorkSeconds > 0 else { return 100 }
    return Int((Double(focusedSeconds) / Double(totalWorkSeconds) * 100).rounded())
  }
}

@MainActor
final class LocalFlowSessionStore: ObservableObject, FlowBridgeForwarding {
  static let shared = LocalFlowSessionStore()

  private struct PersistedState: Codable {
    var tasks: [LocalFlowTask] = []
    var alertStyle: FlowAlertStyle = .friendly
    var durationMinutes: Int = 60
    var alwaysOn: Bool = false
    var history: [LocalFlowSessionRecord] = []
    var activeDistractions: [LocalFlowDistractionInterval] = []
    var activeBreakSpans: [FlowSessionTimeline.Span] = []
    var activeSessionGoals: [String] = []
    var activeSessionStartedAt: Date?
    var activeLinkedTaskID: String?
    var activeSessionMinutes: Int?
  }

  @Published var tasks: [LocalFlowTask] = []
  @Published var alertStyle: FlowAlertStyle = .friendly { didSet { save() } }
  @Published var durationMinutes: Int = 60 { didSet { save() } }
  @Published var alwaysOn: Bool = false { didSet { save() } }
  @Published private(set) var history: [LocalFlowSessionRecord] = []
  @Published private(set) var lastCompletedSession: LocalFlowSessionRecord?

  /// Distraction intervals logged during the current session.
  @Published private(set) var activeDistractions: [LocalFlowDistractionInterval] = []
  /// Break intervals logged during the current session.
  private var activeBreakSpans: [FlowSessionTimeline.Span] = []
  private var activeSessionGoals: [String] = []
  private var activeSessionStartedAt: Date?
  /// The Tasks tab entry the running session belongs to.
  @Published private(set) var activeLinkedTaskID: String?
  /// The planned length, when it differs from the length picked in the Flow tab.
  private var activeSessionMinutes: Int?
  private var finalizingManually = false

  /// Called when a session with an entry of the Tasks tab ends, or when such a goal is checked
  /// off before one: task id, focused seconds, and whether the goal was checked off. The time
  /// only counts for a task that had the session to itself.
  var onLinkedSessionFinished: ((String, Int, Bool) -> Void)?

  private let fileURL: URL
  private let mirror: FlowSessionMirror
  private var cancellables: Set<AnyCancellable> = []
  private var started = false
  private var isLoading = false

  init(
    fileURL: URL? = nil,
    mirror: FlowSessionMirror = .shared
  ) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let dir = FlowStorage.directory
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      self.fileURL = dir.appendingPathComponent("local-flow-state.json")
    }
    self.mirror = mirror
    load()
  }

  /// Attaches this local store to FlowSessionMirror so menu bar controls,
  /// agent goal completions, distraction intervals, and natural timer expiry
  /// all work even when the Flow tab isn't open.
  func start() {
    guard !started else { return }
    started = true
    mirror.webBridge = self

    // Watch for natural session end or natural break expiry driven by FlowSessionMirror's deadline timer.
    mirror.$snapshot
      .removeDuplicates()
      .sink { [weak self] snapshot in
        self?.handleMirrorSnapshotChange(snapshot)
      }
      .store(in: &cancellables)
  }

  // MARK: - Tasks / Goals

  var openTasks: [LocalFlowTask] {
    tasks.filter { !$0.isCompleted }
  }

  /// The open goals of the running session. A session for one task leaves the other goals out,
  /// except those added while it runs.
  private var sessionTasks: [LocalFlowTask] {
    guard let linked = activeLinkedTaskID, let startedAt = activeSessionStartedAt else {
      return openTasks
    }
    return openTasks.filter { $0.linkedTaskID == linked || $0.createdAt > startedAt }
  }

  func addTask(_ rawTitle: String) {
    let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return }
    tasks.append(LocalFlowTask(title: title))
    if mirror.isSessionOn {
      activeSessionGoals.append(title)
      syncGoalsToMirror()
    }
    save()
  }

  /// Makes an entry of the Tasks tab a goal for the next session.
  func addGoal(forTask taskID: String, title: String) {
    guard !mirror.isSessionOn, !tasks.contains(where: { $0.linkedTaskID == taskID }) else { return }
    tasks.append(LocalFlowTask(title: title, linkedTaskID: taskID))
    save()
  }

  /// Keeps goals for the next session in step with the Tasks tab: `open` has the titles of all
  /// open tasks by id.
  func followTasks(_ open: [String: String]) {
    guard !mirror.isSessionOn else { return }
    var updated = tasks.filter { goal in goal.linkedTaskID.map { open[$0] != nil } ?? true }
    for index in updated.indices {
      if let title = updated[index].linkedTaskID.flatMap({ open[$0] }) {
        updated[index].title = title
      }
    }
    guard updated != tasks else { return }
    tasks = updated
    save()
  }

  func toggleTask(_ id: String) {
    guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
    if !mirror.isSessionOn, let linked = tasks[idx].linkedTaskID {
      // No session will report it, so the Tasks tab hears it now.
      tasks.remove(at: idx)
      save()
      onLinkedSessionFinished?(linked, 0, true)
      return
    }
    tasks[idx].isCompleted.toggle()
    if !tasks[idx].isCompleted {
      tasks[idx].completedByFlow = false
    }
    if mirror.isSessionOn {
      syncGoalsToMirror()
    }
    save()
  }

  func removeTask(_ id: String) {
    tasks.removeAll { $0.id == id }
    if mirror.isSessionOn {
      syncGoalsToMirror()
    }
    save()
  }

  func clearCompletedTasks() {
    tasks.removeAll { $0.isCompleted }
    save()
  }

  // MARK: - Session lifecycle

  /// Starts a session for one entry of the Tasks tab. False when a session is already running.
  @discardableResult
  func startSession(forTask taskID: String, title: String, minutes: Int, now: Date = Date())
    -> Bool
  {
    guard !mirror.isSessionOn else { return false }
    tasks.removeAll { $0.linkedTaskID == taskID }
    var goal = LocalFlowTask(title: title, linkedTaskID: taskID)
    goal.createdAt = now
    tasks.append(goal)
    startSession(now: now, linkedTaskID: taskID, minutes: minutes)
    return true
  }

  func startSession(now: Date = Date()) {
    // With a task as the only goal, all of the time is time for that task.
    let only = openTasks.count == 1 ? openTasks[0].linkedTaskID : nil
    startSession(now: now, linkedTaskID: only, minutes: nil)
  }

  /// Several goals share the time, and nobody knows how, so no task gets any of it.
  var sharesTimeAmongGoals: Bool {
    openTasks.count > 1 && openTasks.contains { $0.linkedTaskID != nil }
  }

  private func startSession(now: Date, linkedTaskID: String?, minutes: Int?) {
    start()
    lastCompletedSession = nil
    activeDistractions = []
    activeBreakSpans = []
    activeSessionStartedAt = now
    activeLinkedTaskID = linkedTaskID
    activeSessionMinutes = minutes
    activeSessionGoals = sessionTasks.map(\.title)

    let startedTs = Int(now.timeIntervalSince1970)
    // A session for one task has its own length, whatever the Flow tab is set to.
    let isOpenEnded = alwaysOn && minutes == nil
    let endsTs = isOpenEnded ? nil : startedTs + max(1, minutes ?? durationMinutes) * 60
    let goalTasks = sessionTasks.map { FlowGoalTask(id: $0.id, title: $0.title) }

    var snapshot = FlowNativeSnapshot()
    snapshot.phase = .active
    snapshot.alertStyle = alertStyle
    snapshot.alwaysOn = isOpenEnded
    snapshot.sessionStartedAt = startedTs
    snapshot.sessionEndsAt = endsTs
    snapshot.goals = goalTasks.map(\.title)
    snapshot.goalTasks = goalTasks

    save()
    mirror.apply(snapshot)
  }

  func startBreak(minutes: Int, now: Date = Date()) {
    guard mirror.snapshot.phase == .active else { return }
    closeOpenDistraction(at: now)
    activeBreakSpans.append(FlowSessionTimeline.Span(start: now, end: nil))

    let breakSeconds = max(1, minutes) * 60
    var snapshot = mirror.snapshot
    snapshot.phase = .onBreak
    snapshot.breakEndsAt = Int(now.timeIntervalSince1970) + breakSeconds
    // Push timed session end forward by the break length so breaks don't eat focus time.
    if let endsAt = snapshot.sessionEndsAt {
      snapshot.sessionEndsAt = endsAt + breakSeconds
    }

    save()
    mirror.apply(snapshot)
  }

  func resumeFromBreak(now: Date = Date()) {
    guard mirror.snapshot.phase == .onBreak else { return }
    // Trim any unused break time back off the session deadline.
    var snapshot = mirror.snapshot
    if let breakEndsAt = snapshot.breakEndsAt, let endsAt = snapshot.sessionEndsAt {
      let unusedSeconds = max(0, breakEndsAt - Int(now.timeIntervalSince1970))
      snapshot.sessionEndsAt = max(Int(now.timeIntervalSince1970) + 1, endsAt - unusedSeconds)
    }
    closeOpenBreak(at: now)
    snapshot.phase = .active
    snapshot.breakEndsAt = nil

    save()
    mirror.apply(snapshot)
  }

  func endSession(now: Date = Date()) {
    guard mirror.isSessionOn else { return }
    var snapshot = mirror.snapshot
    snapshot.phase = .ended
    snapshot.breakEndsAt = nil
    // Apply first so FlowSessionTimeline.finish() and FlowDistractionAgent.stop() run before we capture the record.
    finalizingManually = true
    mirror.apply(snapshot)
    finalizingManually = false
    finalizeSessionRecord(at: now)
  }

  func resetToIdle() {
    lastCompletedSession = nil
    var snapshot = FlowNativeSnapshot.idle
    snapshot.alertStyle = alertStyle
    snapshot.alwaysOn = alwaysOn
    mirror.apply(snapshot)
  }

  func deleteSessionRecord(_ id: String) {
    history.removeAll { $0.id == id }
    if lastCompletedSession?.id == id {
      lastCompletedSession = nil
    }
    save()
  }

  // MARK: - FlowBridgeForwarding (handles menu bar, overlay & agent callbacks)

  func sendEvent(_ event: String, payload: [String: Any]) {
    switch event {
    case "sessionControl":
      guard let action = payload["action"] as? String else { return }
      switch action {
      case "break":
        let minutes = payload["minutes"] as? Int ?? 5
        startBreak(minutes: minutes)
      case "resume":
        resumeFromBreak()
      case "end":
        endSession()
      case "start":
        if mirror.snapshot.phase == .ended {
          resetToIdle()
        }
      default:
        break
      }

    case "distractionSimulated":
      guard mirror.snapshot.phase == .active else { return }
      if activeDistractions.last?.endedAt != nil || activeDistractions.isEmpty {
        activeDistractions.append(LocalFlowDistractionInterval(startedAt: Date(), endedAt: nil))
        save()
      }

    case "distractionEnded":
      closeOpenDistraction(at: Date())
      save()

    case "overlayAction":
      if let action = payload["action"] as? String, action == "backToWork" {
        closeOpenDistraction(at: Date())
        save()
      }

    case "tasksCompleted":
      guard let ids = payload["ids"] as? [String], !ids.isEmpty else { return }
      let idSet = Set(ids)
      var changed = false
      for idx in tasks.indices where idSet.contains(tasks[idx].id) {
        if !tasks[idx].isCompleted {
          tasks[idx].isCompleted = true
          tasks[idx].completedByFlow = true
          changed = true
        }
      }
      if changed {
        syncGoalsToMirror()
        save()
      }

    default:
      break
    }
  }

  // MARK: - Live metrics

  func currentMetrics(at now: Date = Date()) -> (
    focusedSeconds: Int, distractedSeconds: Int, breakSeconds: Int, distractionCount: Int
  ) {
    let startedAt =
      activeSessionStartedAt
      ?? mirror.snapshot.sessionStartedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
      ?? now
    let totalElapsed = max(0, Int(now.timeIntervalSince(startedAt)))
    let breakSeconds = Self.totalDuration(of: activeBreakSpans, clampedTo: startedAt...now)
    let distractedSeconds = Self.totalDistractionDuration(
      of: activeDistractions, clampedTo: startedAt...now)
    let focusedSeconds = max(0, totalElapsed - breakSeconds - distractedSeconds)
    return (focusedSeconds, distractedSeconds, breakSeconds, activeDistractions.count)
  }

  // MARK: - Internal helpers

  private func handleMirrorSnapshotChange(_ snapshot: FlowNativeSnapshot) {
    // Natural timer end (driven by FlowSessionMirror.handleDeadline).
    if snapshot.phase == .ended, !finalizingManually, activeSessionStartedAt != nil,
      lastCompletedSession == nil
    {
      finalizeSessionRecord(at: Date())
    }
    // Natural break expiry (driven by FlowSessionMirror.handleDeadline).
    if snapshot.phase == .active, let lastBreak = activeBreakSpans.last, lastBreak.end == nil {
      closeOpenBreak(at: Date())
      FlowDistractionAgent.shared.resume()
      save()
    }
  }

  private func finalizeSessionRecord(at now: Date) {
    guard activeSessionStartedAt != nil else { return }
    closeOpenDistraction(at: now)
    closeOpenBreak(at: now)

    let startedAt =
      activeSessionStartedAt
      ?? mirror.snapshot.sessionStartedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
      ?? now
    let metrics = currentMetrics(at: now)

    let completedTitles = tasks.filter { $0.isCompleted && activeSessionGoals.contains($0.title) }
      .map(\.title)
    let entries = FlowSessionTimeline.shared.entries
    let watchProblem = FlowDistractionAgent.shared.watchProblem(sessionEnd: now)

    let record = LocalFlowSessionRecord(
      startedAt: startedAt,
      endedAt: max(startedAt, now),
      alertStyle: mirror.snapshot.alertStyle,
      plannedMinutes: mirror.snapshot.alwaysOn ? nil : activeSessionMinutes ?? durationMinutes,
      goals: activeSessionGoals,
      completedGoals: completedTitles,
      focusedSeconds: metrics.focusedSeconds,
      distractedSeconds: metrics.distractedSeconds,
      breakSeconds: metrics.breakSeconds,
      distractionCount: metrics.distractionCount,
      entries: entries,
      watchProblem: watchProblem
    )

    lastCompletedSession = record
    history.insert(record, at: 0)
    if history.count > 100 {
      history.removeLast(history.count - 100)
    }

    activeDistractions = []
    activeBreakSpans = []
    activeSessionGoals = []
    activeSessionStartedAt = nil
    activeSessionMinutes = nil
    if let linked = activeLinkedTaskID {
      let isCompleted = tasks.contains { $0.linkedTaskID == linked && $0.isCompleted }
      activeLinkedTaskID = nil
      // The Tasks tab owns this entry; Flow's own goal list goes back to what it was.
      tasks.removeAll { $0.linkedTaskID == linked }
      onLinkedSessionFinished?(linked, record.focusedSeconds, isCompleted)
    } else {
      let linked = tasks.filter { $0.linkedTaskID != nil }
      tasks.removeAll { $0.linkedTaskID != nil }
      for goal in linked where goal.isCompleted {
        if let id = goal.linkedTaskID { onLinkedSessionFinished?(id, 0, true) }
      }
    }
    save()
  }

  private func syncGoalsToMirror() {
    var snapshot = mirror.snapshot
    let open = sessionTasks.map { FlowGoalTask(id: $0.id, title: $0.title) }
    snapshot.goals = open.map(\.title)
    snapshot.goalTasks = open
    mirror.apply(snapshot)
  }

  private func closeOpenDistraction(at now: Date) {
    guard let idx = activeDistractions.indices.last, activeDistractions[idx].endedAt == nil else {
      return
    }
    activeDistractions[idx].endedAt = max(activeDistractions[idx].startedAt, now)
  }

  private func closeOpenBreak(at now: Date) {
    guard let idx = activeBreakSpans.indices.last, activeBreakSpans[idx].end == nil else { return }
    activeBreakSpans[idx].end = max(activeBreakSpans[idx].start, now)
  }

  private static func totalDuration(
    of spans: [FlowSessionTimeline.Span], clampedTo range: ClosedRange<Date>
  ) -> Int {
    var total: TimeInterval = 0
    for span in spans {
      let start = max(range.lowerBound, span.start)
      let end = min(range.upperBound, span.end ?? range.upperBound)
      if end > start { total += end.timeIntervalSince(start) }
    }
    return Int(total.rounded())
  }

  private static func totalDistractionDuration(
    of intervals: [LocalFlowDistractionInterval], clampedTo range: ClosedRange<Date>
  ) -> Int {
    var total: TimeInterval = 0
    for interval in intervals {
      let start = max(range.lowerBound, interval.startedAt)
      let end = min(range.upperBound, interval.endedAt ?? range.upperBound)
      if end > start { total += end.timeIntervalSince(start) }
    }
    return Int(total.rounded())
  }

  // MARK: - Persistence

  private func save() {
    // Loading sets the same properties whose changes save. Without this, the first of them
    // would write the half-loaded state over the history that hasn't been read back yet.
    guard !isLoading else { return }
    let state = PersistedState(
      tasks: tasks,
      alertStyle: alertStyle,
      durationMinutes: durationMinutes,
      alwaysOn: alwaysOn,
      history: history,
      activeDistractions: activeDistractions,
      activeBreakSpans: activeBreakSpans,
      activeSessionGoals: activeSessionGoals,
      activeSessionStartedAt: activeSessionStartedAt,
      activeLinkedTaskID: activeLinkedTaskID,
      activeSessionMinutes: activeSessionMinutes
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(state) else { return }
    try? data.write(to: fileURL, options: .atomic)
  }

  private func load() {
    guard let data = try? Data(contentsOf: fileURL) else { return }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let state = try? decoder.decode(PersistedState.self, from: data) else { return }
    isLoading = true
    defer { isLoading = false }
    tasks = state.tasks
    alertStyle = state.alertStyle
    durationMinutes = state.durationMinutes
    alwaysOn = state.alwaysOn
    history = state.history
    activeDistractions = state.activeDistractions
    activeBreakSpans = state.activeBreakSpans
    activeSessionGoals = state.activeSessionGoals
    activeSessionStartedAt = state.activeSessionStartedAt
    activeLinkedTaskID = state.activeLinkedTaskID
    activeSessionMinutes = state.activeSessionMinutes
  }
}
