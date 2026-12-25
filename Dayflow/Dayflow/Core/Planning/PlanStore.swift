//
//  PlanStore.swift
//  Dayflow
//
//  Keeps the plan up to date: follows tasks, calendar, and Flow, changes Dayflow's own blocks by
//  itself, and says what it changed. The user's hand always wins: a block they moved stays where
//  they put it, a block they deleted doesn't come back the same day.
//

import Combine
import EventKit
import Foundation

@MainActor
final class PlanStore: ObservableObject {
  static let shared = PlanStore()

  enum Problem: Equatable {
    case noAccess
    case calendarMissing
    case failed(String)
  }

  @Published private(set) var state: PlanState
  @Published private(set) var tooTight: [String] = []
  @Published private(set) var problem: Problem?
  @Published private(set) var isTurningOn = false

  /// Called with changes the user didn't make themselves.
  var onChange: ((PlanBatch) -> Void)?
  var onBlockStart: ((PlanBlock) -> Void)?

  private static let batchLimit = 5
  private static let refreshInterval: TimeInterval = 5 * 60

  let calendarAccess: PlanCalendar
  private let tasks: SmartTaskStore
  private let fileURL: URL?
  private let calendar: Calendar
  private let isFlowRunning: () -> Bool
  private var subscriptions: Set<AnyCancellable> = []
  private var timer: Timer?
  private var lastRefresh = Date.distantPast
  private var isHoldingBack = false
  private var lastMissedNews = Date.distantPast
  private var announced: Set<String> = []

  init(
    tasks: SmartTaskStore? = nil,
    calendarAccess: PlanCalendar? = nil,
    fileURL: URL? = PlanStore.defaultFile,
    calendar: Calendar = .current,
    isFlowRunning: (() -> Bool)? = nil
  ) {
    self.tasks = tasks ?? .shared
    self.calendarAccess = calendarAccess ?? EventKitPlanCalendar()
    self.fileURL = fileURL
    self.calendar = calendar
    self.isFlowRunning = isFlowRunning ?? { FlowSessionMirror.shared.isSessionOn }
    state =
      fileURL.flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode(PlanState.self, from: $0) } ?? PlanState()
  }

  private nonisolated static var defaultFile: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("Dayflow/day-plan.json")
  }

  var settings: PlanSettings { state.settings }
  var isOn: Bool { state.settings.isOn }
  var planner: DayPlanner { DayPlanner(settings: state.settings, calendar: calendar) }

  // MARK: - Following along

  func start() {
    guard timer == nil else { return }
    let changes: [AnyPublisher<Void, Never>] = [
      tasks.$tasks.map { _ in }.eraseToAnyPublisher(),
      FlowSessionMirror.shared.$snapshot.map(\.phase).removeDuplicates().map { _ in }
        .eraseToAnyPublisher(),
      NotificationCenter.default.publisher(for: .EKEventStoreChanged).map { _ in }
        .eraseToAnyPublisher(),
    ]
    // Waiting a moment turns a burst, like typing a title or a calendar sync, into one plan.
    Publishers.MergeMany(changes)
      .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
      .sink { [weak self] in self?.refresh() }
      .store(in: &subscriptions)
    let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    timer.tolerance = 10
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func tick(now: Date = Date()) {
    guard isOn else { return }
    if now.timeIntervalSince(lastRefresh) >= Self.refreshInterval { refresh(now: now) }
    guard !isFlowRunning() else { return }
    for block in state.blocks where block.start <= now && now < block.start + 180 {
      let key = "\(block.id)@\(block.start.timeIntervalSince1970)"
      if announced.insert(key).inserted { onBlockStart?(block) }
    }
  }

  // MARK: - On and off

  func turnOn(now: Date = Date()) async {
    guard !isTurningOn else { return }
    isTurningOn = true
    defer { isTurningOn = false }
    var hasAccess = calendarAccess.access == .granted
    if calendarAccess.access == .notAsked { hasAccess = await calendarAccess.requestAccess() }
    guard hasAccess else {
      problem = .noAccess
      return
    }
    do {
      let id = try calendarAccess.prepare(existingID: state.calendarID)
      if id != state.calendarID { state.written = [:] }
      state.calendarID = id
      state.settings.isOn = true
      refresh(now: now, tells: false)
    } catch {
      problem = .failed(error.localizedDescription)
    }
  }

  /// Takes everything that hasn't started off the calendar again.
  func turnOff(now: Date = Date()) {
    if let id = state.calendarID, calendarAccess.access == .granted {
      for block in state.blocks where block.start > now {
        if let event = state.written[block.id] {
          calendarAccess.remove(eventID: event.id, calendarID: id)
        }
      }
    }
    state.settings.isOn = false
    state.blocks = []
    state.written = [:]
    state.batches = []
    tooTight = []
    problem = nil
    save()
  }

  // MARK: - What the user decides

  func updateSettings(now: Date = Date(), _ edit: (inout PlanSettings) -> Void) {
    let wasOn = state.settings.isOn
    edit(&state.settings)
    state.settings.isOn = wasOn
    apply(now: now)
  }

  func setDayOff(_ day: String, _ isOff: Bool, now: Date = Date()) {
    updateSettings(now: now) {
      if isOff { $0.daysOff.insert(day) } else { $0.daysOff.remove(day) }
    }
  }

  /// Puts a block at a time the user chose. Planning leaves it there.
  func move(_ blockID: String, to start: Date, minutes: Int? = nil, now: Date = Date()) {
    guard let index = state.blocks.firstIndex(where: { $0.id == blockID }) else { return }
    let length = max(5, minutes ?? state.blocks[index].minutes)
    state.blocks[index].start = start
    state.blocks[index].end = start.addingTimeInterval(Double(length) * 60)
    state.blocks[index].isPinned = true
    apply(now: now)
  }

  /// Like `move`, for a task that may not be on the plan yet: takes its next block that hasn't
  /// started, or makes one.
  func place(taskID: String, title: String, start: Date, minutes: Int?, now: Date = Date()) {
    guard isOn else { return }
    // Only decided tasks are planned, and choosing a time is a decision.
    if let task = tasks.tasks.first(where: { $0.id == taskID }), !task.isPlannable(now: now) {
      tasks.move(taskID, to: .week, now: now)
    }
    let next = upcoming(now: now).first { $0.taskId == taskID && $0.start > now }
    var block =
      next ?? PlanBlock(taskId: taskID, title: title, start: start, end: start)
    if next == nil { state.blocks.append(block) }
    let planned =
      planTasks(now: now).first { $0.id == taskID }?.remainingMinutes
      ?? SmartTaskStore.defaultMinutes
    let length = minutes ?? (next == nil ? min(planned, 90) : block.minutes)
    state.excluded.remove(taskID)
    block.start = start
    block.end = start.addingTimeInterval(Double(max(5, length)) * 60)
    block.isPinned = true
    state.blocks = state.blocks.map { $0.id == block.id ? block : $0 }
    apply(now: now)
  }

  /// Several decisions at once, planned once at the end.
  func performTogether(now: Date = Date(), _ decisions: () -> Void) {
    isHoldingBack = true
    decisions()
    isHoldingBack = false
    apply(now: now)
  }

  /// Goes back to an earlier plan and its rules.
  func restore(_ earlier: PlanState, now: Date = Date()) {
    let wasOn = isOn
    state.settings = earlier.settings
    state.settings.isOn = wasOn
    state.skippedDays = earlier.skippedDays
    state.excluded = earlier.excluded
    if wasOn {
      state.blocks = earlier.blocks.filter { $0.end > now }
      state.batches = earlier.batches
    }
    apply(now: now)
  }

  /// Lets planning move the block again.
  func unpin(_ blockID: String, now: Date = Date()) {
    guard let index = state.blocks.firstIndex(where: { $0.id == blockID }) else { return }
    state.blocks[index].isPinned = false
    apply(now: now)
  }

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
      state.excluded.remove(taskID)
      state.skippedDays[taskID]?.remove(planner.dayString(now))
      apply(now: now)
    } else if wasToday {
      skipToday(taskID, now: now)
    } else {
      apply(now: now)
    }
    return nil
  }

  /// Leaves a task out for the rest of the day.
  func skipToday(_ taskID: String, now: Date = Date()) {
    if tasks.tasks.first(where: { $0.id == taskID })?.currentStage(now: now) == .today {
      tasks.move(taskID, to: .week, now: now)
    }
    skip(taskID, on: now)
    state.blocks.removeAll {
      $0.taskId == taskID && $0.start > now && calendar.isDate($0.start, inSameDayAs: now)
    }
    apply(now: now)
  }

  func setExcluded(_ taskID: String, _ isExcluded: Bool, now: Date = Date()) {
    if isExcluded {
      state.excluded.insert(taskID)
    } else {
      state.excluded.remove(taskID)
      state.skippedDays[taskID] = nil
    }
    apply(now: now)
  }

  /// The last change, while it can still be taken back.
  var undoableBatch: PlanBatch? { state.batches.last.flatMap { $0.before == nil ? nil : $0 } }

  /// Puts back what the last change moved. The restored times count as chosen by the user, or
  /// planning would make the same change again right away.
  func undo(now: Date = Date()) {
    guard let batch = undoableBatch, let before = batch.before else { return }
    let current = state.blocks
    let changed = Set(batch.changes.map(\.taskId))
    state.blocks.removeAll { changed.contains($0.taskId) }
    for var block in before where changed.contains(block.taskId) && block.end > now {
      if !current.contains(where: { $0.start == block.start && $0.end == block.end }) {
        block.isPinned = true
      }
      state.blocks.append(block)
    }
    // New time and time that is already over have nothing to go back to; they just go away.
    for change in batch.changes where change.from.map({ $0.end <= now }) ?? true {
      if let new = change.to { skip(change.taskId, on: new.start) }
    }
    state.batches.removeLast()
    for index in state.batches.indices { state.batches[index].before = nil }
    apply(now: now)
  }

  func dismissChanges() {
    state.batches = []
    save()
  }

  /// Keeps the user's decision even when planning has to wait, then plans with it.
  private func apply(now: Date) {
    guard !isHoldingBack else { return }
    save()
    refresh(now: now, tells: false)
  }

  func recordFocus(taskId: String, seconds: Int, now: Date = Date()) {
    guard isOn, seconds >= 300 else { return }
    state.lastFocus[taskId] = now
    save()
  }

  // MARK: - Planning

  /// Brings the plan in line with tasks, calendar, and rules. `tells` is false when the user is
  /// the one who caused it and sees the result anyway.
  func refresh(now: Date = Date(), tells: Bool = true) {
    // A session in progress shouldn't have the ground moved under it.
    guard isOn, !isFlowRunning() else { return }
    lastRefresh = now
    guard calendarAccess.access == .granted else {
      problem = .noAccess
      return
    }
    guard let calendarID = state.calendarID, calendarAccess.isAvailable(calendarID) else {
      problem = .calendarMissing
      return
    }
    problem = nil
    prune(now: now)
    adoptUserEdits(calendarID: calendarID, now: now)
    let open = planTasks(now: now)
    closePastBlocks(open: Set(open.map(\.id)), calendarID: calendarID, now: now)

    let before = state.blocks
    let end = calendar.date(byAdding: .day, value: DayPlanner.horizonDays + 1, to: now) ?? now
    let busy = calendarAccess.busyTimes(
      from: calendar.startOfDay(for: now), to: end, calendarID: calendarID,
      ignoring: state.settings.ignoredCalendars)
    let outcome = planner.plan(tasks: open, busy: busy, existing: before, now: now)
    state.blocks = outcome.blocks
    if tooTight != outcome.tooTight { tooTight = outcome.tooTight }
    writeEvents(calendarID: calendarID)

    // A finished task leaving the plan is no news.
    let openIDs = Set(open.map(\.id))
    let news = outcome.changes.filter { openIDs.contains($0.taskId) }
    if !news.isEmpty {
      for index in state.batches.indices { state.batches[index].before = nil }
      let batch = PlanBatch(date: now, changes: news, before: before)
      state.batches = (state.batches + [batch]).suffix(Self.batchLimit)
      if tells, isWorthTelling(batch, now: now) { onChange?(batch) }
    }
    save()
  }

  /// A day that goes differently than planned misses one block after the other. Being told
  /// about each of them would only nag.
  private func isWorthTelling(_ batch: PlanBatch, now: Date) -> Bool {
    guard batch.changes.allSatisfy({ $0.reason == .missed }) else { return true }
    guard now.timeIntervalSince(lastMissedNews) >= 2 * 3600 else { return false }
    lastMissedNews = now
    return true
  }

  private func planTasks(now: Date) -> [PlanTask] {
    let today = planner.dayString(now)
    return tasks.openTasks.filter { $0.isPlannable(now: now) && !state.excluded.contains($0.id) }
      .map { task in
        // Choosing a task for today is a deadline of its own.
        let isToday = task.currentStage(now: now) == .today
        return PlanTask(
          id: task.id, title: task.title, remainingMinutes: tasks.remainingMinutes(for: task),
          dueDay: isToday ? min(task.dueDay ?? today, today) : task.dueDay,
          priorityRank: task.rank(now: now), skippedDays: state.skippedDays[task.id] ?? [])
      }
  }

  private func prune(now: Date) {
    let today = planner.dayString(now)
    state.settings.daysOff = state.settings.daysOff.filter { $0 >= today }
    state.settings.pauses.removeAll { $0.end <= now }
    state.skippedDays = state.skippedDays.compactMapValues { days in
      let ahead = days.filter { $0 >= today }
      return ahead.isEmpty ? nil : ahead
    }
    state.lastFocus = state.lastFocus.filter { now.timeIntervalSince($0.value) < 7 * 86_400 }
    state.batches.removeAll { now.timeIntervalSince($0.date) > 86_400 }
  }

  /// Takes over what the user did to Dayflow's events in their calendar app.
  private func adoptUserEdits(calendarID: String, now: Date) {
    let events = calendarAccess.plannedEvents(
      from: now.addingTimeInterval(-7 * 86_400), to: now.addingTimeInterval(90 * 86_400),
      calendarID: calendarID)
    for block in state.blocks {
      guard let written = state.written[block.id] else { continue }
      // Syncing can give an event a new id; the link in it stays.
      let event =
        events.first { $0.id == written.id } ?? events.first { $0.blockID == block.id }
      guard let event else {
        guard block.end > now else { continue }
        state.blocks.removeAll { $0.id == block.id }
        state.written[block.id] = nil
        skip(block.taskId, on: max(now, block.start))
        continue
      }
      state.written[block.id]?.id = event.id
      guard event.start != written.start || event.end != written.end else { continue }
      state.written[block.id]?.start = event.start
      state.written[block.id]?.end = event.end
      if event.end <= now {
        // Moved into the past: that is when it was done.
        archive(block.id)
        skip(block.taskId, on: now)
      } else if let index = state.blocks.firstIndex(where: { $0.id == block.id }) {
        state.blocks[index].start = event.start
        state.blocks[index].end = event.end
        state.blocks[index].isPinned = true
      }
    }
  }

  /// Time that was used stays in the calendar as it was. Only what didn't happen is planned again.
  private func closePastBlocks(open: Set<String>, calendarID: String, now: Date) {
    for block in state.blocks where block.start <= now {
      let isOpen = open.contains(block.taskId)
      let wasWorkedOn = state.lastFocus[block.taskId].map { $0 > block.start } ?? false
      if block.end <= now {
        if !isOpen || wasWorkedOn { archive(block.id) }
      } else if !isOpen {
        // Finished early: the event ends now and the rest of the time is free again.
        if let event = state.written[block.id], now.timeIntervalSince(block.start) >= 300 {
          var short = block
          short.end = now
          _ = try? calendarAccess.save(short, eventID: event.id, calendarID: calendarID)
          archive(block.id)
        }
      }
    }
  }

  private func archive(_ blockID: String) {
    state.blocks.removeAll { $0.id == blockID }
    state.written[blockID] = nil
  }

  private func skip(_ taskID: String, on day: Date) {
    state.skippedDays[taskID, default: []].insert(planner.dayString(day))
  }

  private func writeEvents(calendarID: String) {
    let blockIDs = Set(state.blocks.map(\.id))
    for (blockID, event) in state.written where !blockIDs.contains(blockID) {
      calendarAccess.remove(eventID: event.id, calendarID: calendarID)
      state.written[blockID] = nil
    }
    for block in state.blocks {
      let old = state.written[block.id]
      if let old, old.start == block.start, old.end == block.end, old.title == block.title {
        continue
      }
      do {
        let id = try calendarAccess.save(block, eventID: old?.id, calendarID: calendarID)
        state.written[block.id] = PlanEvent(
          id: id, blockID: block.id, title: block.title, start: block.start, end: block.end)
      } catch {
        // Not marked as written, so the next round tries again.
        problem = .failed(error.localizedDescription)
      }
    }
  }

  private func save() {
    guard let fileURL else { return }
    do {
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: fileURL, options: .atomic)
    } catch {
      print("[Plan] Could not save: \(error)")
    }
  }
}
