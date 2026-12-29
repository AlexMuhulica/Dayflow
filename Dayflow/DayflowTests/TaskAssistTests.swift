import XCTest

@testable import Dayflow

private final class MemoryPersistence: SmartTaskPersisting, TaskResultPersisting {
  var tasks: [SmartTask] = []
  var results: [String: TaskResult] = [:]
  func loadTasks() -> [SmartTask] { tasks }
  func save(_ tasks: [SmartTask]) {}
  func delete(taskIds: [String]) {}
  func save(_ dump: BrainDump) {}
  func loadTaskResults() -> [TaskResult] { Array(results.values) }
  func save(_ result: TaskResult) { results[result.taskId] = result }
  func deleteTaskResult(taskId: String) { results[taskId] = nil }
}

private actor ScriptedAssist: TaskAssistGenerating {
  nonisolated let canSearchWeb = true
  private var answers: [String]
  private(set) var calls: [(prompt: String, webSearch: Bool)] = []
  init(_ answers: [String]) { self.answers = answers }
  func json(prompt: String, schema: [String: Any], webSearch: Bool) async throws -> Data {
    calls.append((prompt, webSearch))
    guard !answers.isEmpty else { throw URLError(.timedOut) }
    return Data(answers.removeFirst().utf8)
  }
}

private actor FakeMail: MailSending {
  private(set) var sent: [MailMessage] = []
  private let fails: Bool
  init(fails: Bool = false) { self.fails = fails }
  func senders() async throws -> [String] { ["me@example.com"] }
  func send(_ message: MailMessage) async throws {
    if fails { throw AppleMailSender.Failure.notAllowed }
    sent.append(message)
  }
  private(set) var drafts: [MailMessage] = []
  func openDraft(_ message: MailMessage) async throws { drafts.append(message) }
}

@MainActor
final class TaskAssistTests: XCTestCase {
  private let email = """
    {"summary": "Done", "body": "Hello Anna", "open_points": ["Check the date"],
     "recipients": "anna@example.com", "subject": "Exam"}
    """

  private func makeStore(
    answers: [String], mail: FakeMail = FakeMail(), persistence: MemoryPersistence = .init(),
    isInFront: Bool = false
  ) throws -> (TaskAssistStore, SmartTaskStore, ScriptedAssist, MemoryPersistence) {
    let suite = "TaskAssistTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    if persistence.tasks.isEmpty {
      persistence.tasks = [SmartTask(id: "t1", title: "Reply to Anna", area: .communication)]
    }
    let tasks = SmartTaskStore(persistence: persistence, defaults: defaults)
    let generator = ScriptedAssist(answers)
    let store = TaskAssistStore(
      tasks: tasks, persistence: persistence, generator: generator, mail: mail,
      recentCards: { [] }, isInFront: { isInFront })
    return (store, tasks, generator, persistence)
  }

  private func waitUntilDone(_ store: TaskAssistStore) async throws {
    for _ in 0..<400 where store.isWorking(on: "t1") {
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    XCTAssertFalse(store.isWorking(on: "t1"))
  }

  func testAnEmailIsOnlySentWhenTheUserSendsIt() async throws {
    let mail = FakeMail()
    let (store, tasks, generator, _) = try makeStore(answers: [email], mail: mail)
    store.start(.email, for: "t1")
    try await waitUntilDone(store)

    var draft = try XCTUnwrap(store.results["t1"])
    XCTAssertEqual(draft.status, .ready)
    XCTAssertEqual(draft.openPoints, ["Check the date"])
    let beforeSending = await mail.sent
    XCTAssertTrue(beforeSending.isEmpty)
    let calls = await generator.calls
    XCTAssertEqual(calls.map(\.webSearch), [false])

    draft.body = "Hello Anna, see you"
    draft.sender = "me@example.com"
    await store.send(draft)
    await store.send(draft)
    let sent = await mail.sent
    XCTAssertEqual(
      sent,
      [
        MailMessage(
          sender: "me@example.com", recipients: ["anna@example.com"], subject: "Exam",
          body: "Hello Anna, see you")
      ])
    XCTAssertEqual(store.results["t1"]?.status, .sent)
    XCTAssertEqual(tasks.doneTasks.map(\.id), ["t1"])
  }

  func testAFinishedEmailOpensAsADraftAndAsksWhetherItWasSent() async throws {
    let mail = FakeMail()
    let (store, tasks, _, _) = try makeStore(answers: [email], mail: mail, isInFront: true)
    store.start(.email, for: "t1")
    try await waitUntilDone(store)
    for _ in 0..<200 where tasks.doneQuestions.isEmpty {
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    let drafts = await mail.drafts
    XCTAssertEqual(drafts.map(\.subject), ["Exam"])
    let sent = await mail.sent
    XCTAssertTrue(sent.isEmpty, "only the user sends")
    XCTAssertEqual(tasks.openTasks.map(\.id), ["t1"])
    XCTAssertEqual(tasks.doneQuestions.map(\.id), ["t1"])
  }

  func testABriefThatCameWithTheTaskIsUsedAsItIs() async throws {
    let (store, tasks, generator, _) = try makeStore(answers: [])
    tasks.change("t1") { $0.brief = "Fix the login" }
    store.start(.code, for: "t1")
    XCTAssertEqual(store.results["t1"]?.status, .ready)
    XCTAssertEqual(store.results["t1"]?.body, "Fix the login")
    let calls = await generator.calls
    XCTAssertTrue(calls.isEmpty)
  }

  func testAFailedSendKeepsTheDraft() async throws {
    let (store, tasks, _, _) = try makeStore(answers: [email], mail: FakeMail(fails: true))
    store.start(.email, for: "t1")
    try await waitUntilDone(store)
    await store.send(try XCTUnwrap(store.results["t1"]))
    XCTAssertEqual(store.results["t1"]?.status, .ready)
    XCTAssertEqual(store.results["t1"]?.body, "Hello Anna")
    XCTAssertNotNil(store.results["t1"]?.errorMessage)
    XCTAssertEqual(tasks.openTasks.count, 1)
  }

  func testDraftsWithoutAProperAddressCannotBeSent() {
    var draft = TaskResult(taskId: "t", kind: .email, status: .ready, body: "Hi", subject: "Hi")
    XCTAssertNotNil(draft.sendProblem)
    draft.recipients = "anna@example.com; [address]"
    XCTAssertNotNil(draft.sendProblem)
    draft.recipients = "anna@example.com; b.c+d@uni.example.org"
    XCTAssertNil(draft.sendProblem)
    draft.status = .sent
    XCTAssertNotNil(draft.sendProblem)
  }

  func testAChangeKeepsTheOldVersionWhenItFails() async throws {
    let (store, _, generator, _) = try makeStore(answers: [email])
    store.start(.email, for: "t1")
    try await waitUntilDone(store)
    store.start(.email, for: "t1", instruction: "shorter")
    try await waitUntilDone(store)
    XCTAssertEqual(store.results["t1"]?.status, .ready)
    XCTAssertEqual(store.results["t1"]?.body, "Hello Anna")
    XCTAssertNotNil(store.results["t1"]?.errorMessage)
    let prompt = await generator.calls.last?.prompt ?? ""
    XCTAssertTrue(prompt.contains("shorter") && prompt.contains("Hello Anna"))
  }

  func testInterruptedWorkIsNotShownAsRunning() throws {
    let persistence = MemoryPersistence()
    persistence.tasks = [SmartTask(id: "t1", title: "A"), SmartTask(id: "t2", title: "B")]
    persistence.results = [
      "t1": TaskResult(taskId: "t1", kind: .research, status: .working),
      "t2": TaskResult(taskId: "t2", kind: .email, status: .sending, body: "Hi"),
    ]
    let (store, tasks, _, _) = try makeStore(answers: [], persistence: persistence)
    XCTAssertEqual(store.results["t1"]?.status, .failed)
    XCTAssertEqual(store.results["t2"]?.status, .ready)
    XCTAssertNotNil(store.results["t2"]?.errorMessage)

    tasks.delete("t2")
    XCTAssertNil(store.results["t2"])
    XCTAssertNil(persistence.results["t2"])
    XCTAssertNotNil(store.results["t1"])
  }

  func testResearchKeepsOnlyWebSources() throws {
    let answer = """
      {"summary": "", "body": "Text", "open_points": [], "sources": [
        {"title": "Good", "url": "https://example.com/a"}, {"title": "Bad", "url": "file:///etc"},
        {"title": "Worse", "url": "javascript:alert(1)"}]}
      """
    let result = try TaskAssistPrompt.apply(
      Data(answer.utf8), to: TaskResult(taskId: "t", kind: .research))
    XCTAssertEqual(result.sources.map(\.title), ["Good"])
    XCTAssertThrowsError(
      try TaskAssistPrompt.apply(Data(#"{"body": " "}"#.utf8), to: result))
  }

  func testOnlyMatchingCardsBecomeMaterial() {
    func card(_ title: String, _ start: Int) -> TimelineCard {
      TimelineCard(
        recordId: Int64(start), batchId: nil, startTimestamp: "", endTimestamp: "",
        category: "Work",
        subcategory: "", title: title, summary: "", detailedSummary: "", day: "2026-12-25",
        distractions: nil, videoSummaryURL: nil, otherVideoSummaryURLs: nil, appSites: nil)
    }
    let cards = [card("Videos", 1), card("ILIAS Prüfung iSAQB", 2), card("Einkaufen", 3)]
    let task = SmartTask(title: "Antwort zur iSAQB-Prüfung absenden")
    XCTAssertEqual(
      TaskAssistPrompt.relevantCards(for: task, in: cards).map(\.title), ["ILIAS Prüfung iSAQB"])
  }

  func testHelpFollowsTheDetectedKindThenTheArea() {
    var task = SmartTask(title: "Call the office", area: .communication)
    XCTAssertEqual(task.suggestedAssist, .email)
    task.assist = TaskAssistKind.none
    XCTAssertNil(task.suggestedAssist)
    task.assist = .research
    XCTAssertEqual(task.suggestedAssist, .research)
  }

  func testMailAndHandoffTextsAreArgumentsNotCode() {
    let message = MailMessage(
      sender: "", recipients: ["a@example.com"], subject: "\" & do shell script \"id",
      body: "tell me")
    XCTAssertFalse(AppleMailSender.composeScript.contains(message.subject))
    XCTAssertEqual(
      AppleMailSender.arguments(for: message, mode: "send"),
      ["send", "", message.subject, "tell me", "a@example.com"])
    XCTAssertEqual(T3ThreadStarter.arguments(folder: "/p", title: "-x").last, "-")
  }
}
