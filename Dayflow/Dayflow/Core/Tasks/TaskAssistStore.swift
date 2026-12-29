//
//  TaskAssistStore.swift
//  Dayflow
//
//  Runs the work Dayflow does for a task and keeps the results. Everything here starts with a
//  click: a run, sending an email, and handing a brief to an agent.
//

import AppKit
import Combine
import Foundation

protocol TaskAssistGenerating: Sendable {
  var canSearchWeb: Bool { get }
  func json(prompt: String, schema: [String: Any], webSearch: Bool) async throws -> Data
}

/// Which AI works on tasks. Separate from the timeline's, so the many small timeline runs and
/// the few larger task runs can use different subscriptions.
enum TaskAssistPreferences {
  private static let providerKey = "taskAssistProvider"
  static let choices: [LLMProviderID] = [.claude, .chatGPT, .gemini]

  /// Nil means the same as Dayflow.
  static var provider: LLMProviderID? {
    get { UserDefaults.standard.string(forKey: providerKey).flatMap(LLMProviderID.init(rawValue:)) }
    set { UserDefaults.standard.set(newValue?.rawValue, forKey: providerKey) }
  }
}

struct SelectedProviderTaskGenerator: TaskAssistGenerating {
  var canSearchWeb: Bool {
    let provider = TaskAssistPreferences.provider ?? (try? LLMProviderRoutingStore.load())?.primary
    return provider?.canSearchWeb ?? false
  }

  func json(prompt: String, schema: [String: Any], webSearch: Bool) async throws -> Data {
    try await LLMService.shared.generateIsolatedJSON(
      prompt: prompt, schema: schema, webSearch: webSearch,
      provider: TaskAssistPreferences.provider, usageSource: .tasks)
  }
}

@MainActor
final class TaskAssistStore: ObservableObject {
  static let shared = TaskAssistStore()

  @Published private(set) var results: [String: TaskResult] = [:]
  /// The task whose result the Tasks tab shows in a sheet.
  @Published var presentedTaskID: String?
  /// Addresses the user can send from, once Mail was asked.
  @Published private(set) var mailSenders: [String] = []

  /// Called when a run ends, with the task's title.
  var onFinished: ((TaskResult, String) -> Void)?

  private let tasks: SmartTaskStore
  private let persistence: TaskResultPersisting
  private let generator: TaskAssistGenerating
  private let mail: MailSending
  private let recentCards: @Sendable () -> [TimelineCard]
  private let isInFront: () -> Bool
  private var taskWatcher: AnyCancellable?
  private var runs: [String: (id: UUID, work: Task<Void, Never>)] = [:]

  private nonisolated static let contextDays = 7
  private static let lastSenderKey = "taskAssistLastSender"

  init(
    tasks: SmartTaskStore? = nil,
    persistence: TaskResultPersisting = StorageManager.shared,
    generator: TaskAssistGenerating = SelectedProviderTaskGenerator(),
    mail: MailSending = AppleMailSender(),
    recentCards: @escaping @Sendable () -> [TimelineCard] = TaskAssistStore.cardsOfLastDays,
    isInFront: @escaping () -> Bool = { NSApp.isActive }
  ) {
    self.tasks = tasks ?? .shared
    self.persistence = persistence
    self.generator = generator
    self.mail = mail
    self.recentCards = recentCards
    self.isInFront = isInFront
    for var result in persistence.loadTaskResults() {
      // Whatever was going on when Dayflow last quit didn't finish, or nobody knows if it did.
      switch result.status {
      case .working:
        result.status = .failed
        result.errorMessage = String(localized: "Dayflow was closed before this was finished.")
        persistence.save(result)
      case .sending:
        result.status = .ready
        result.errorMessage = String(
          localized:
            "Dayflow was closed while sending. Check your sent mail before you send this again.")
        persistence.save(result)
      default: break
      }
      results[result.taskId] = result
    }
    // A deleted task takes its result with it. Only what disappears while running counts: a
    // list that failed to load must not wipe the results.
    taskWatcher = self.tasks.$tasks
      .map { Set($0.map(\.id)) }
      .scan((known: Set<String>(), removed: Set<String>())) { ($1, $0.known.subtracting($1)) }
      .sink { [weak self] change in
        for id in change.removed where self?.results[id] != nil { self?.discard(id) }
      }
  }

  // MARK: - Runs

  /// Results the user should look at.
  var waiting: [TaskResult] {
    results.values.filter { $0.status == .ready }.sorted { $0.updatedAt > $1.updatedAt }
  }

  func isWorking(on taskId: String) -> Bool { results[taskId]?.status == .working }

  /// Starts working on a task. With an instruction, an existing result of the same kind is
  /// changed instead of made again.
  func start(_ kind: TaskAssistKind, for taskId: String, instruction: String = "") {
    guard kind != .none, let task = tasks.tasks.first(where: { $0.id == taskId }) else { return }
    let old = results[taskId]
    guard old?.status != .working, old?.status != .sending else { return }
    if task.status == .suggested { tasks.accept(taskId) }

    let instruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    let previous = instruction.isEmpty || old?.kind != kind ? nil : old
    var result = previous ?? TaskResult(taskId: taskId, kind: kind)
    if kind == .code, previous == nil, let brief = task.brief, !brief.isEmpty {
      // The brief came with the task, so nobody has to write it again.
      result.body = brief
      result.status = .ready
      set(result)
      presentedTaskID = taskId
      return
    }
    result.status = .working
    result.errorMessage = nil
    set(result)

    let runID = UUID()
    let generator = generator
    let recentCards = recentCards
    let webSearch = kind == .research && generator.canSearchWeb
    let work = Task { [weak self] in
      let outcome: Result<TaskResult, Error>
      do {
        let activity = await Task.detached(priority: .userInitiated) {
          DailyBriefGenerator.activityLines(
            of: TaskAssistPrompt.relevantCards(for: task, in: recentCards()))
        }.value
        let prompt = TaskAssistPrompt.build(
          task: task, kind: kind,
          context: .init(
            userName: DailyBriefGenerator.userName(), activity: activity, instruction: instruction,
            previous: previous))
        let data = try await generator.json(
          prompt: prompt, schema: TaskAssistPrompt.schema(for: kind), webSearch: webSearch)
        outcome = .success(try TaskAssistPrompt.apply(data, to: result))
      } catch {
        outcome = .failure(error)
      }
      self?.finish(taskId: taskId, runID: runID, previous: previous, outcome: outcome)
    }
    runs[taskId] = (runID, work)
  }

  private func finish(
    taskId: String, runID: UUID, previous: TaskResult?, outcome: Result<TaskResult, Error>
  ) {
    // A cancelled or replaced run, or a task that was deleted meanwhile, has nothing to report.
    guard runs[taskId]?.id == runID else { return }
    runs[taskId] = nil
    guard let task = tasks.tasks.first(where: { $0.id == taskId }) else {
      discard(taskId)
      return
    }
    var result: TaskResult
    switch outcome {
    case .success(let made):
      result = made
      result.status = .ready
      if result.kind == .email, result.sender.isEmpty {
        result.sender = UserDefaults.standard.string(forKey: Self.lastSenderKey) ?? ""
      }
    case .failure(let error):
      // A failed change leaves the version that was there.
      result = previous ?? results[taskId] ?? TaskResult(taskId: taskId, kind: .prepare)
      result.status = previous == nil ? .failed : .ready
      result.errorMessage = error.localizedDescription
    }
    set(result)
    if result.status == .ready, previous == nil, isInFront() {
      // Somebody is waiting for it: an email opens as a draft in Mail, everything else here.
      if result.kind == .email, Self.opensDrafts {
        let draft = result
        Task { await openDraftInMail(draft) }
      } else if presentedTaskID == nil {
        presentedTaskID = taskId
      }
    }
    onFinished?(result, task.title)
  }

  private static let opensDraftsKey = "taskAssistOpensDrafts"

  /// Whether a finished email opens in Mail right away. It is never sent from there by itself.
  static var opensDrafts: Bool {
    get { UserDefaults.standard.object(forKey: opensDraftsKey) as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: opensDraftsKey) }
  }

  func cancel(_ taskId: String) {
    guard let run = runs.removeValue(forKey: taskId) else { return }
    run.work.cancel()
    guard var result = results[taskId] else { return }
    if result.body.isEmpty {
      discard(taskId)
    } else {
      result.status = .ready
      set(result)
    }
  }

  func discard(_ taskId: String) {
    runs.removeValue(forKey: taskId)?.work.cancel()
    results[taskId] = nil
    persistence.deleteTaskResult(taskId: taskId)
    if presentedTaskID == taskId { presentedTaskID = nil }
  }

  /// Keeps the user's own edits to a draft or note.
  func saveEdits(_ draft: TaskResult) {
    guard var result = results[draft.taskId], result.status == .ready, result.kind == draft.kind
    else { return }
    (result.sender, result.recipients) = (draft.sender, draft.recipients)
    (result.subject, result.body) = (draft.subject, draft.body)
    if result != results[draft.taskId] { set(result) }
  }

  private func set(_ result: TaskResult) {
    var result = result
    result.updatedAt = Date()
    results[result.taskId] = result
    persistence.save(result)
  }

  // MARK: - Email

  func loadMailSenders() async {
    guard mailSenders.isEmpty else { return }
    do { mailSenders = try await mail.senders() } catch {
      // Sending still works with Mail's default account, or explains what is missing.
      print("[Tasks] Could not read Mail's accounts: \(error.localizedDescription)")
    }
  }

  /// Sends the draft exactly as the sheet showed it when the user clicked Send. Nothing else
  /// calls this.
  func send(_ approved: TaskResult) async {
    let taskId = approved.taskId
    guard results[taskId]?.status == .ready, approved.sendProblem == nil else { return }
    var result = approved
    result.status = .sending
    result.errorMessage = nil
    set(result)
    do {
      try await mail.send(Self.message(from: result))
      result.status = .sent
      UserDefaults.standard.set(result.sender, forKey: Self.lastSenderKey)
      set(result)
      tasks.complete(taskId, by: .dayflow)
    } catch {
      result.status = .ready
      result.errorMessage = error.localizedDescription
      set(result)
    }
  }

  func openDraftInMail(_ result: TaskResult) async {
    let taskId = result.taskId
    guard result.kind == .email else { return }
    do {
      try await mail.openDraft(Self.message(from: result))
      // Mail doesn't say whether it was sent, so that is asked.
      tasks.change(taskId) {
        $0.doneQuestion = TaskDoneQuestion(
          evidence: String(localized: "The draft is open in Mail. Did you send it?"),
          day: TaskFormat.day(from: Date()))
      }
    } catch {
      guard var current = results[taskId] else { return }
      current.errorMessage = error.localizedDescription
      set(current)
    }
  }

  private static func message(from result: TaskResult) -> MailMessage {
    MailMessage(
      sender: result.sender, recipients: result.recipientAddresses, subject: result.subject,
      body: result.body)
  }

  // MARK: - Handing over

  func handOver(_ result: TaskResult, to target: TaskHandoffTarget, folder: String?) async {
    let taskId = result.taskId
    guard result.kind == .code, results[taskId]?.status == .ready,
      let task = tasks.tasks.first(where: { $0.id == taskId })
    else { return }
    do {
      switch target {
      case .t3:
        guard let folder else { return }
        try await T3ThreadStarter.start(brief: result.body, title: task.title, folder: folder)
        T3ThreadStarter.openApp()
      case .claude, .codex:
        let agent: DailyBriefAgent = target == .claude ? .claude : .chatgpt
        DailyBriefHandoffRunner.paste(
          prompt: result.body, agent: agent, link: agent.threadLink(thread: nil, folder: folder))
      }
      guard var current = results[taskId] else { return }
      current.status = .handedOver
      current.errorMessage = nil
      set(current)
    } catch {
      guard var current = results[taskId] else { return }
      current.errorMessage = error.localizedDescription
      set(current)
    }
  }

  nonisolated static func cardsOfLastDays() -> [TimelineCard] {
    let now = Date()
    let first = Calendar.current.date(byAdding: .day, value: -contextDays, to: now) ?? now
    return StorageManager.shared.fetchTimelineCards(
      fromDay: first.getDayInfoFor4AMBoundary().dayString,
      throughDay: now.getDayInfoFor4AMBoundary().dayString)
  }
}
