//
//  SmartTaskStore.swift
//  Dayflow
//
//  The list behind the Tasks tab: brain dumps, suggestions from the timeline, and what
//  finished tasks teach about estimates.
//

import Combine
import Foundation

@MainActor
final class SmartTaskStore: ObservableObject {
  static let shared = SmartTaskStore()

  enum Activity: Equatable {
    case idle
    case organizing
    case detecting
  }

  @Published private(set) var tasks: [SmartTask] = []
  @Published private(set) var learner = TaskEstimateLearner()
  @Published private(set) var activity: Activity = .idle
  @Published var errorMessage: String?
  /// What the last action did, e.g. how many items a brain dump became.
  @Published private(set) var resultMessage: String?
  /// The last brain dump, while it can still be taken back.
  @Published private(set) var undoableDump: BrainDump?

  /// The unsent brain dump. Kept across launches so nothing typed is lost.
  @Published var draft: String {
    didSet { defaults.set(draft, forKey: Self.draftKey) }
  }

  /// For a task nobody estimated.
  static let defaultMinutes = 45

  private static let draftKey = "smartTasksDraft"
  private static let detectedDayKey = "smartTasksDetectedDay"
  private static let attemptedDayKey = "smartTasksDetectionAttemptedDay"
  private static let matchedDayKey = "smartTasksMatchedDay"
  private static let tracksTimeKey = "smartTasksTracksTime"

  private let persistence: SmartTaskPersisting
  private let intelligence: TaskIntelligence
  private let defaults: UserDefaults
  private let recentActivity: @Sendable (_ isBrief: Bool) async -> TaskActivity

  init(
    persistence: SmartTaskPersisting = StorageManager.shared,
    intelligence: TaskIntelligence = TaskIntelligence(),
    defaults: UserDefaults = .standard,
    recentActivity: @escaping @Sendable (_ isBrief: Bool) async -> TaskActivity =
      TaskActivity.recent
  ) {
    self.recentActivity = recentActivity
    self.persistence = persistence
    self.intelligence = intelligence
    self.defaults = defaults
    draft = defaults.string(forKey: Self.draftKey) ?? ""
    tasks = persistence.loadTasks()
    relearn()
  }

  // MARK: - Lists

  var suggestions: [SmartTask] {
    tasks.filter { $0.status == .suggested }.sorted { $0.createdAt > $1.createdAt }
  }

  /// Due first, then by how much it matters, then oldest first.
  var openTasks: [SmartTask] {
    let now = Date()
    return tasks.filter { $0.kind == .task && $0.status == .open }.sorted { a, b in
      let dueA = a.dueDay ?? "9999"
      let dueB = b.dueDay ?? "9999"
      if dueA != dueB { return dueA < dueB }
      let rankA = a.rank(now: now)
      let rankB = b.rank(now: now)
      if rankA != rankB { return rankA < rankB }
      return a.createdAt < b.createdAt
    }
  }

  var notes: [SmartTask] {
    tasks.filter { $0.kind == .note && $0.status == .open }.sorted { $0.createdAt > $1.createdAt }
  }

  var doneTasks: [SmartTask] {
    tasks.filter { $0.kind == .task && $0.status == .done }
      .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
  }

  // MARK: - Planning numbers

  /// The time to plan for. Dayflow's own estimates are corrected by experience; a time the
  /// user set stays as they set it (see `experienceHint`).
  func plannedMinutes(for task: SmartTask) -> Int? {
    if task.status == .done { return task.plannedMinutes ?? task.estimateMinutes }
    guard let estimate = task.estimateMinutes else { return nil }
    switch task.estimateSource {
    case .manual: return estimate
    case .ai: return learner.corrected(minutes: estimate, area: task.area, source: .ai)
    }
  }

  /// For a time the user set: what experience says instead, when that is clearly different.
  func experienceHint(for task: SmartTask) -> Int? {
    guard task.status != .done, task.estimateSource == .manual,
      let estimate = task.estimateMinutes
    else { return nil }
    let corrected = learner.corrected(minutes: estimate, area: task.area, source: .manual)
    return abs(corrected - estimate) >= max(5, estimate / 5) ? corrected : nil
  }

  /// What experience shows for Dayflow's estimates, for kinds of work with enough finished tasks.
  var learnedFactors: [(area: SmartTaskArea, factor: Double, count: Int)] {
    SmartTaskArea.allCases.compactMap { area in
      let count = learner.sampleCount(area: area, source: .ai)
      let factor = learner.factor(area: area, source: .ai)
      return count >= 3 && abs(factor - 1) >= 0.1 ? (area, factor, count) : nil
    }
  }

  func relearn() {
    learner = TaskEstimateLearner(samples: tasks.compactMap(TaskEstimateSample.init(task:)))
  }

  // MARK: - Brain dump

  func organizeDraft() async {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, activity == .idle else { return }
    begin(.organizing)
    defer { activity = .idle }

    let dump = BrainDump(text: text)
    persistence.save(dump)
    do {
      let found = try await intelligence.organize(
        dump: text, existingTitles: knownTitles, projects: projects)
      let added = insertNew(
        found.map { task in
          var task = task
          task.dumpId = dump.id
          return task
        })
      guard !added.isEmpty else {
        resultMessage = String(localized: "Nothing new found. Your text is still in the box.")
        return
      }
      // Anything typed while the model was working stays in the field.
      if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text {
        draft = ""
      } else if let range = draft.range(of: text) {
        draft.removeSubrange(range)
      }
      undoableDump = dump
      let noteCount = added.filter { $0.kind == .note }.count
      resultMessage = Self.summary(tasks: added.count - noteCount, notes: noteCount)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  /// Puts the text of the last brain dump back and removes what came out of it.
  func undoLastDump() {
    guard let dump = undoableDump else { return }
    remove(ids: tasks.filter { $0.dumpId == dump.id }.map(\.id))
    draft = draft.isEmpty ? dump.text : dump.text + "\n" + draft
    undoableDump = nil
    resultMessage = nil
  }

  /// Adds the draft as one task, without a model.
  func addDraftAsTask() {
    if quickAdd(draft) != nil { draft = "" }
  }

  /// "Write chapter 3 by Friday 2h !" becomes a task right away, without a model.
  @discardableResult
  func quickAdd(_ text: String, now: Date = Date()) -> SmartTask? {
    let parsed = TaskQuickParser(now: now, projects: projects).parse(text)
    guard !parsed.title.isEmpty else { return nil }
    var task = parsed.task
    task.createdAt = now
    update(task)
    if parsed.isToday { move(task.id, to: .today, now: now) }
    return task
  }

  static func summary(tasks: Int, notes: Int) -> String {
    let taskText = tasks == 1 ? String(localized: "1 task") : String(localized: "\(tasks) tasks")
    let noteText = notes == 1 ? String(localized: "1 note") : String(localized: "\(notes) notes")
    if notes == 0 { return String(localized: "Added \(taskText)") }
    if tasks == 0 { return String(localized: "Added \(noteText)") }
    return String(localized: "Added \(taskText) and \(noteText)")
  }

  // MARK: - Suggestions from the timeline

  /// Looks through yesterday and today now, because the user asked.
  func detectFromTimeline() async {
    guard activity == .idle else { return }
    begin(.detecting)
    defer { activity = .idle }

    let recent = await recentActivity(false)
    guard !recent.text.isEmpty else {
      resultMessage = String(localized: "There is no activity from yesterday or today yet.")
      return
    }
    do {
      let found = try await intelligence.detect(
        activity: recent.text, existingTitles: knownTitles,
        openTasks: tracksTime ? trackableTasks : [], projects: projects)
      let added = insertNew(found.suggestions)
      let matched = record(found.work, cards: recent.cards)
      defaults.set(Self.today, forKey: Self.detectedDayKey)
      defaults.set(Self.today, forKey: Self.matchedDayKey)
      resultMessage = Self.detectionSummary(suggestions: added.count, matched: matched)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  static func detectionSummary(suggestions: Int, matched: Int) -> String {
    let new =
      suggestions == 0
      ? String(localized: "No new open tasks found.")
      : (suggestions == 1
        ? String(localized: "1 new suggestion")
        : String(localized: "\(suggestions) new suggestions"))
    guard matched > 0 else { return new }
    return new + " · "
      + (matched == 1
        ? String(localized: "Time recorded for 1 task")
        : String(localized: "Time recorded for \(matched) tasks"))
  }

  /// Whether work on tasks is recognized on the timeline.
  var tracksTime: Bool {
    get { defaults.object(forKey: Self.tracksTimeKey) as? Bool ?? true }
    set {
      objectWillChange.send()
      defaults.set(newValue, forKey: Self.tracksTimeKey)
    }
  }

  private func matchFromTimeline() async {
    guard activity == .idle else { return }
    begin(.detecting)
    defer { activity = .idle }
    let recent = await recentActivity(true)
    guard !recent.text.isEmpty,
      let work = try? await intelligence.match(activity: recent.text, openTasks: trackableTasks)
    else { return }
    record(work, cards: recent.cards)
    defaults.set(Self.today, forKey: Self.matchedDayKey)
  }

  /// Once a day in the background, for when the Daily brief didn't already bring tasks. The
  /// brief covers Claude, Codex, and Gemini; this covers every other provider and the days the
  /// brief is off or its task part failed. When the brief did bring them, what is left is
  /// matching yesterday's work to the open tasks.
  func detectDailyIfNeeded(briefStillPending: Bool) {
    let today = Self.today
    guard !briefStillPending, activity == .idle,
      defaults.string(forKey: Self.attemptedDayKey) != today
    else { return }
    let hasSuggestions = defaults.string(forKey: Self.detectedDayKey) == today
    if hasSuggestions {
      guard tracksTime, !trackableTasks.isEmpty,
        defaults.string(forKey: Self.matchedDayKey) != today
      else { return }
    }
    defaults.set(today, forKey: Self.attemptedDayKey)
    Task {
      if hasSuggestions { await matchFromTimeline() } else { await detectFromTimeline() }
      // Nobody asked for this run, so it shouldn't leave a message behind.
      errorMessage = nil
      resultMessage = nil
    }
  }

  /// The tasks the Daily brief found this morning.
  func importDocket(_ items: [DailyBriefDocketItem]) {
    insertNew(items.map(Self.suggestion(from:)))
    defaults.set(Self.today, forKey: Self.detectedDayKey)
  }

  static func suggestion(from item: DailyBriefDocketItem) -> SmartTask {
    var task = SmartTask(title: item.title)
    task.status = .suggested
    task.source = .tracking
    task.evidence = item.detail ?? ""
    task.dueDay = item.due.flatMap(TaskIntelligence.validDay)
    task.area = item.area.flatMap(SmartTaskArea.init(rawValue:)) ?? .other
    task.assist = item.assist.flatMap(TaskAssistKind.init(rawValue:))
    task.estimateMinutes = item.estimateMinutes.flatMap { $0 > 0 ? $0 : nil }
    return task
  }

  /// Keeps a suggestion without deciding when to do it.
  func accept(_ id: String) {
    change(id) { $0.status = .open }
  }

  func dismiss(_ id: String) {
    change(id) { $0.status = .dismissed }
  }

  // MARK: - Editing

  /// False when an open task with this title exists already.
  func add(_ task: SmartTask) -> Bool { !insertNew([task]).isEmpty }

  /// Puts earlier versions of tasks back and removes ones that were added since.
  func restore(_ earlier: [SmartTask], removing added: [String]) {
    remove(ids: added)
    // Focus time counted in the meantime really happened.
    for var task in earlier {
      if let current = tasks.first(where: { $0.id == task.id }) {
        task.trackedSeconds = current.trackedSeconds
        task.flowSeconds = current.flowSeconds
        task.seenMinutes = current.seenMinutes
      }
      update(task)
    }
    relearn()
  }

  func complete(_ id: String, now: Date = Date()) {
    guard let task = tasks.first(where: { $0.id == id }), task.status != .done else { return }
    let planned = plannedMinutes(for: task)
    change(id) {
      $0.status = .done
      $0.completedAt = now
      $0.plannedMinutes = planned
    }
    relearn()
  }

  func reopen(_ id: String) {
    change(id) {
      $0.status = .open
      $0.completedAt = nil
      $0.plannedMinutes = nil
      $0.reportedMinutes = nil
    }
    relearn()
  }

  func reportDuration(_ minutes: Int?, for id: String) {
    change(id) { $0.reportedMinutes = minutes }
    relearn()
  }

  func setEstimate(_ minutes: Int?, for id: String) {
    change(id) {
      $0.estimateMinutes = minutes
      $0.estimateSource = .manual
    }
  }

  func change(_ id: String, _ edit: (inout SmartTask) -> Void) {
    guard var task = tasks.first(where: { $0.id == id }) else { return }
    edit(&task)
    update(task)
  }

  func delete(_ id: String) {
    remove(ids: [id])
    relearn()
  }

  /// Focused time from a Flow session that was started for this task.
  func recordFocus(taskId: String, seconds: Int, completed: Bool) {
    let day = Self.today
    change(taskId) {
      $0.trackedSeconds += max(0, seconds)
      $0.flowSeconds[day, default: 0] += max(0, seconds)
    }
    if completed { complete(taskId) }
  }

  // MARK: - Helpers

  private func begin(_ newActivity: Activity) {
    activity = newActivity
    errorMessage = nil
    resultMessage = nil
    undoableDump = nil
  }

  private func update(_ task: SmartTask) {
    if let index = tasks.firstIndex(where: { $0.id == task.id }) {
      tasks[index] = task
    } else {
      tasks.append(task)
    }
    persistence.save([task])
  }

  private func remove(ids: [String]) {
    guard !ids.isEmpty else { return }
    tasks.removeAll { ids.contains($0.id) }
    persistence.delete(taskIds: ids)
  }

  /// Adds what isn't known yet. Finished tasks may come back; open and rejected ones may not.
  @discardableResult
  private func insertNew(_ found: [SmartTask]) -> [SmartTask] {
    var known = Set(tasks.filter { $0.status != .done }.map { SmartTask.fingerprint($0.title) })
    let new = found.filter { known.insert(SmartTask.fingerprint($0.title)).inserted }
    tasks.append(contentsOf: new)
    if !new.isEmpty { persistence.save(new) }
    return new
  }

  /// For the prompt: newest first, including what was finished lately.
  private var knownTitles: [String] {
    let recently = Date().addingTimeInterval(-14 * 86_400)
    return
      tasks
      .filter { $0.status != .done || ($0.completedAt ?? .distantPast) > recently }
      .sorted { $0.createdAt > $1.createdAt }
      .map(\.title)
  }

  private nonisolated static var today: String { Date().getDayInfoFor4AMBoundary().dayString }
}
