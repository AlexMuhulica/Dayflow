//
//  AssistantStore.swift
//  Dayflow
//
//  The line in the Today tab: takes a sentence, lets a model turn it into actions, carries them
//  out, and can take them back. What it lists as done comes from the app, not from the model.
//

import Combine
import Foundation

struct AssistantMessage: Identifiable, Equatable {
  let id = UUID()
  var isUser: Bool
  var text: String
  /// What was really done, one line each.
  var done: [String] = []
  var isError = false
  var canUndo = false
}

@MainActor
final class AssistantStore: ObservableObject {
  static let shared = AssistantStore()

  @Published private(set) var messages: [AssistantMessage] = []
  @Published private(set) var isThinking = false
  @Published var draft = ""

  private struct Snapshot {
    var plan: PlanState
    var tasks: [SmartTask]
    var added: [String] = []
    /// Tasks these actions touched. Everything else may have changed since for other reasons.
    var touched: Set<String> = []
  }

  private static let historyLimit = 6
  private static let messageLimit = 20

  private let tasks: SmartTaskStore
  private let plan: PlanStore
  private let assist: TaskAssistStore
  private let generator: TaskAssistGenerating
  private let startFocus: (SmartTask, Int) -> Bool
  private var undoable: Snapshot?
  private var run: Task<Void, Never>?

  init(
    tasks: SmartTaskStore? = nil, plan: PlanStore? = nil, assist: TaskAssistStore? = nil,
    generator: TaskAssistGenerating = SelectedProviderTaskGenerator(),
    startFocus: ((SmartTask, Int) -> Bool)? = nil
  ) {
    self.tasks = tasks ?? .shared
    self.plan = plan ?? .shared
    self.assist = assist ?? .shared
    self.generator = generator
    self.startFocus =
      startFocus ?? {
        LocalFlowSessionStore.shared.startSession(forTask: $0.id, title: $0.title, minutes: $1)
      }
  }

  func sendDraft() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !isThinking else { return }
    draft = ""
    run = Task { await send(text) }
  }

  func cancel() {
    run?.cancel()
    run = nil
    isThinking = false
    if let last = messages.last, last.isUser {
      messages.removeLast()
      if draft.isEmpty { draft = last.text }
    }
  }

  func clear() {
    messages = []
    undoable = nil
  }

  func send(_ text: String, now: Date = Date()) async {
    let history = messages.suffix(Self.historyLimit).filter { !$0.isError }
      .map { (isUser: $0.isUser, text: ([$0.text] + $0.done).joined(separator: " ")) }
    append(AssistantMessage(isUser: true, text: text))
    isThinking = true
    let open = tasks.openTasks
    let named = open.enumerated().map { index, task in
      (name: "t\(index + 1)", task: task, minutes: tasks.plannedMinutes(for: task))
    }
    let prompt = AssistantPrompt.build(
      message: text,
      context: .init(
        userName: DailyBriefGenerator.userName(), tasks: named, blocks: plan.upcoming(now: now),
        settings: plan.settings, events: plan.events(now: now), history: history, now: now))
    let answer: AssistantAnswer
    do {
      let data = try await generator.json(
        prompt: prompt, schema: AssistantAnswer.schema, webSearch: false)
      answer = try AssistantAnswer.parse(
        data,
        taskIDs: Dictionary(uniqueKeysWithValues: named.map { ($0.name, $0.task.id) }), now: now)
    } catch {
      guard !Task.isCancelled else { return }
      isThinking = false
      append(AssistantMessage(isUser: false, text: error.localizedDescription, isError: true))
      return
    }
    guard !Task.isCancelled else { return }
    isThinking = false
    carryOut(answer, now: now)
  }

  // MARK: - Doing it

  private func carryOut(_ answer: AssistantAnswer, now: Date) {
    var snapshot = Snapshot(plan: plan.state, tasks: tasks.tasks)
    var done: [String] = []
    var failed = answer.unusable
    var canUndo = false
    // Planning once at the end keeps one sentence from becoming several plans.
    plan.performTogether(now: now) {
      for action in answer.actions {
        if let line = perform(action, snapshot: &snapshot, now: now) {
          done.append(line)
          switch action {
          case .help, .startFocus: break
          default: canUndo = true
          }
        } else {
          failed += 1
        }
      }
    }
    if failed > 0 {
      done.append(
        failed == 1
          ? String(localized: "One thing didn't work. Please say it differently.")
          : String(localized: "\(failed) things didn't work. Please say them differently."))
    }
    for index in messages.indices { messages[index].canUndo = false }
    undoable = canUndo ? snapshot : nil
    var reply = answer.reply
    if reply.isEmpty, done.isEmpty { reply = String(localized: "I have nothing to change there.") }
    append(AssistantMessage(isUser: false, text: reply, done: done, canUndo: canUndo))
  }

  /// Returns what happened, or nil when it couldn't be done.
  private func perform(_ action: AssistantAction, snapshot: inout Snapshot, now: Date) -> String? {
    func title(_ id: String) -> String? { tasks.tasks.first { $0.id == id }?.title }
    func dayText(_ day: String) -> String {
      TaskFormat.date(fromDay: day).map { PlanText.day($0, now: now) } ?? day
    }
    switch action {
    case .dayOff(let day):
      plan.setDayOff(day, true, now: now)
      return String(localized: "Day off: \(dayText(day))")
    case .workDay(let day):
      plan.setDayOff(day, false, now: now)
      return String(localized: "Working again: \(dayText(day))")
    case .keepFree(let from, let to):
      plan.updateSettings(now: now) { $0.pauses.append(PlanPause(start: from, end: to)) }
      let end =
        Calendar.current.isDate(from, inSameDayAs: to)
        ? PlanText.time(to) : "\(PlanText.day(to, now: now)) \(PlanText.time(to))"
      return String(
        localized: "Kept free: \(PlanText.day(from, now: now)) \(PlanText.time(from))–\(end)")
    case .workHours(let start, let end):
      plan.updateSettings(now: now) {
        $0.dayStart = start
        $0.dayEnd = end
      }
      return String(localized: "Work hours: \(PlanText.clock(start))–\(PlanText.clock(end))")
    case .workdays(let days):
      plan.updateSettings(now: now) { $0.workdays = days }
      let names = days.sorted().map { Calendar.current.shortWeekdaySymbols[$0 - 1] }
      return String(localized: "Workdays: \(names.joined(separator: ", "))")
    case .focusLimit(let minutes):
      plan.updateSettings(now: now) { $0.maxFocusMinutes = minutes }
      return String(localized: "At most \(TaskFormat.minutes(minutes)) of focus time per day")
    case .place(let id, let start, let minutes):
      guard let title = title(id), plan.isOn else { return nil }
      snapshot.touched.insert(id)
      plan.place(taskID: id, title: title, start: start, minutes: minutes, now: now)
      return String(
        localized: "“\(title)” planned: \(PlanText.day(start, now: now)) \(PlanText.time(start))")
    case .decide(let id, let stage):
      guard let title = title(id) else { return nil }
      snapshot.touched.insert(id)
      if let problem = plan.decide(id, stage, now: now) { return problem.message }
      return String(localized: "“\(title)” is now under “\(stage.displayName)”")
    case .notToday(let id):
      guard let title = title(id) else { return nil }
      snapshot.touched.insert(id)
      plan.skipToday(id, now: now)
      return String(localized: "“\(title)” not today")
    case .neverPlan(let id):
      guard let title = title(id) else { return nil }
      plan.setExcluded(id, true, now: now)
      return String(localized: "“\(title)” is no longer planned")
    case .planAgain(let id):
      guard let task = tasks.tasks.first(where: { $0.id == id }) else { return nil }
      let title = task.title
      snapshot.touched.insert(id)
      if !task.isPlannable(now: now) { plan.decide(id, .week, now: now) }
      plan.setExcluded(id, false, now: now)
      return String(localized: "“\(title)” is planned again")
    case .add(let task):
      guard tasks.add(task) else { return nil }
      snapshot.added.append(task.id)
      return String(localized: "New task: “\(task.title)”")
    case .edit(let id, let newTitle, let due, let minutes, let priority):
      guard let title = title(id) else { return nil }
      snapshot.touched.insert(id)
      if let minutes { tasks.setEstimate(minutes, for: id) }
      tasks.change(id) {
        if let newTitle { $0.title = newTitle }
        if let due { $0.dueDay = due.isEmpty ? nil : due }
        if let priority { $0.priority = priority }
      }
      return String(localized: "Changed: “\(newTitle ?? title)”")
    case .complete(let id):
      guard let title = title(id) else { return nil }
      snapshot.touched.insert(id)
      tasks.complete(id, now: now)
      return String(localized: "Done: “\(title)”")
    case .help(let id, let kind):
      guard let title = title(id), !assist.isWorking(on: id) else { return nil }
      assist.start(kind, for: id)
      return String(localized: "Working on “\(title)”")
    case .startFocus(let id):
      guard let task = tasks.tasks.first(where: { $0.id == id }) else { return nil }
      let left = (tasks.plannedMinutes(for: task) ?? 45) - task.trackedSeconds / 60
      guard startFocus(task, left >= 5 ? left : 25) else { return nil }
      return String(localized: "Focus session started: “\(task.title)”")
    }
  }

  // MARK: - Taking it back

  func undo(now: Date = Date()) {
    guard let snapshot = undoable else { return }
    undoable = nil
    tasks.restore(
      snapshot.tasks.filter { snapshot.touched.contains($0.id) }, removing: snapshot.added)
    plan.restore(snapshot.plan, now: now)
    for index in messages.indices { messages[index].canUndo = false }
    append(
      AssistantMessage(isUser: false, text: String(localized: "Everything is back as it was.")))
  }

  private func append(_ message: AssistantMessage) {
    messages = (messages + [message]).suffix(Self.messageLimit)
  }
}
