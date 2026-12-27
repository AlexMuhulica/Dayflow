import XCTest

@testable import Dayflow

final class AgentSessionTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: folder.appending(path: "claude/shop"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: folder.appending(path: "codex/2026/03/10"), withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

  // MARK: Helpers

  /// A time on 10 March 2026.
  private func time(_ clock: String) throws -> Date {
    try Date("2026-03-10T\(clock)Z", strategy: .iso8601)
  }

  private func day() throws -> Range<Date> {
    try time("04:00:00")..<time("04:00:00").addingTimeInterval(86_400)
  }

  private func user(_ clock: String, _ text: String, _ more: String = "") throws -> String {
    let text = String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    return
      #"{"type":"user","message":{"role":"user","content":\#(text)},"timestamp":"2026-03-10T\#(clock).000Z","cwd":"/Users/me/Shop"\#(more)}"#
  }

  private func claude(
    _ clock: String, _ text: String, stop: String = "end_turn", id: String = "m",
    tool: String? = nil
  ) throws -> String {
    let text = String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    let tool = tool.map { "," + $0 } ?? ""
    return
      #"{"message":{"id":"\#(id)","content":[{"type":"text","text":\#(text)}\#(tool)],"stop_reason":"\#(stop)"},"type":"assistant","timestamp":"2026-03-10T\#(clock).500Z"}"#
  }

  private func result(_ clock: String) -> String {
    #"{"type":"user","message":{"content":[{"tool_use_id":"t","type":"tool_result","content":"ok"}]},"timestamp":"2026-03-10T\#(clock).000Z"}"#
  }

  private func read(
    _ lines: [String], source: AgentThreadSource = .claude, name: String = "a"
  ) throws -> AgentTranscript {
    let file = folder.appending(path: "claude/shop/\(name).jsonl")
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
    var reader = AgentTranscriptReader(path: file.path, source: source)
    try reader.read()
    return reader.transcript
  }

  private func session(_ transcript: AgentTranscript, at clock: String) throws -> AgentSession {
    try XCTUnwrap(AgentSession(transcript, on: day(), now: time(clock)))
  }

  // MARK: Claude Code

  func testConversation() throws {
    let transcript = try read([
      #"{"type":"ai-title","aiTitle":"Made up"}"#,
      user("10:00:00", "Fix the login"),
      claude(
        "10:01:00", "I look at it", stop: "tool_use", id: "m1",
        tool: #"{"type":"tool_use","name":"Edit","input":{"file_path":"/Users/me/Shop/a.swift"}}"#),
      result("10:09:00"),
      claude("10:10:00", "**Fixed.** It was the date.", id: "m2"),
      #"{"type":"custom-title","customTitle":"Login"}"#,
    ])
    XCTAssertEqual(transcript.title, "Login")
    XCTAssertEqual(transcript.project, "Shop")
    let turn = try XCTUnwrap(transcript.turns.first)
    XCTAssertEqual(transcript.turns.count, 1)
    XCTAssertEqual(turn.prompt, "Fix the login")
    XCTAssertEqual(turn.reply, "**Fixed.** It was the date.")
    XCTAssertEqual(turn.files, ["/Users/me/Shop/a.swift"])
    XCTAssertEqual(turn.worked, 600.5, accuracy: 0.01)
    let session = try session(transcript, at: "11:00:00")
    XCTAssertEqual(session.status, .done)
    XCTAssertEqual(session.gist, "Fixed. It was the date.")
  }

  func testStatus() throws {
    let working = try read([
      user("10:00:00", "Go"), claude("10:01:00", "Reading", stop: "tool_use"),
    ])
    XCTAssertEqual(try session(working, at: "10:05:00").status, .working)
    XCTAssertEqual(try session(working, at: "12:00:00").status, .interrupted)

    let asking = try read([
      user("10:00:00", "Go"), claude("10:01:00", "There are two ways.\n\nWhich one do you want?"),
    ])
    XCTAssertEqual(try session(asking, at: "12:00:00").status, .needsAnswer)
    XCTAssertEqual(try session(asking, at: "12:00:00").gist, "Which one do you want?")
    let tomorrow = try time("12:00:00").addingTimeInterval(86_400)
    XCTAssertEqual(AgentSession(asking, on: try day(), now: tomorrow)?.status, .done)

    let failed = try read([
      user("10:00:00", "Go"),
      #"{"type":"assistant","isApiErrorMessage":true,"message":{"content":[{"type":"text","text":"API Error"}],"stop_reason":"stop_sequence"},"timestamp":"2026-03-10T10:01:00.000Z"}"#,
    ])
    XCTAssertEqual(try session(failed, at: "10:02:00").status, .failed)
    let stopped = try read([
      user("10:00:00", "Go"), user("10:01:00", "[Request interrupted by user]"),
    ])
    XCTAssertEqual(try session(stopped, at: "10:02:00").status, .interrupted)
  }

  func testQuestionToolWaitsForItsAnswer() throws {
    let question = try claude(
      "10:01:00", "", stop: "tool_use",
      tool:
        #"{"type":"tool_use","name":"AskUserQuestion","input":{"questions":[{"question":"Red or blue?"}]}}"#
    )
    let asked = try read([user("10:00:00", "Go"), question])
    XCTAssertEqual(asked.turns.first?.outcome, .question)
    XCTAssertEqual(asked.turns.first?.reply, "Red or blue?")
    let answered = try read([user("10:00:00", "Go"), question, result("10:30:00")])
    XCTAssertEqual(answered.turns.first?.outcome, .open)
    // Nobody worked while it waited.
    XCTAssertEqual(answered.turns.first?.worked ?? 0, 60.5, accuracy: 0.01)
  }

  func testMessagesFromProgramsAreNoQuestions() throws {
    let transcript = try read([
      user("10:00:00", "Go"), claude("10:01:00", "Done."),
      user("10:02:00", "<task-notification>x</task-notification>", #","promptSource":"system""#),
      user("10:03:00", "Summary of before", #","isCompactSummary":true"#),
      user("10:04:00", "A hint", #","isMeta":true"#),
    ])
    XCTAssertEqual(transcript.turns.map(\.prompt), ["Go"])
    XCTAssertEqual(transcript.turns.first?.outcome, .answered)
  }

  func testOnlyNewLinesAreRead() throws {
    let file = folder.appending(path: "claude/shop/b.jsonl")
    let start = try user("10:00:00", "One") + "\n"
    let rest = try user("10:05:00", "Two") + "\n"
    try Data((start + rest.prefix(30)).utf8).write(to: file)
    var reader = AgentTranscriptReader(path: file.path, source: .claude)
    try reader.read()
    XCTAssertEqual(reader.transcript.turns.map(\.prompt), ["One"])
    try Data((start + rest).utf8).write(to: file)
    try reader.read()
    try reader.read()
    XCTAssertEqual(reader.transcript.turns.map(\.prompt), ["One", "Two"])
  }

  func testCopiedConversationsKeepOnlyTheirOwnMessages() throws {
    let first = try user("10:00:00", "One")
    let original = try read([first], name: "a")
    let copy = try read(
      [
        #"{"type":"derived-from","sessions":[{"type":"claude_code_session","id":"a","via":"fork"}]}"#,
        first, user("11:00:00", "Two"),
      ], name: "b")
    let sessions = AgentSession.sessions(
      from: [copy, original], on: try day(), now: try time("12:00:00"))
    XCTAssertEqual(sessions.map { $0.turns.map(\.prompt) }, [["Two"], ["One"]])
  }

  // MARK: Texts

  func testUserText() {
    let clean = AgentTranscript.userText
    XCTAssertEqual(
      clean("Context handoff (full_thread_summary):\nold\n\nUser message:\nCheck the thesis"),
      "Check the thesis")
    XCTAssertEqual(
      clean("Look [Image: a.png; ref=x] here\n\n<t3_context version=\"1\">\nx\n</t3_context>"),
      "Look here")
    XCTAssertEqual(clean("[Image: a.png; ref=x]"), String(localized: "A picture"))
    XCTAssertEqual(
      clean(
        #"[assistant-quote-1]\#n<assistant_citations>\#n{"text": "quote", "comment": "Why \"so\"?"}\#n</assistant_citations>"#
      ), #"Why "so"?"#)
    XCTAssertEqual(clean("Use <b>bold</b> text"), "Use <b>bold</b> text")
    XCTAssertEqual(clean("Tool loaded."), "")
  }

  func testProjectNames() {
    var transcript = AgentTranscript(path: "/a.jsonl", source: .claude)
    let project = { (folder: String) in
      transcript.folder = folder
      return transcript.project
    }
    XCTAssertEqual(project("/Users/me/Code/Shop"), "Shop")
    XCTAssertEqual(project("/Users/me/Code/Shop/.claude/worktrees/fix"), "Shop")
    XCTAssertEqual(project("/Users/me/.t3/worktrees/Shop/fix"), "Shop")
    XCTAssertEqual(project("/Users/me/.t3/scratch/2026-12-25-a-page"), "Other")
  }

  // MARK: Library

  func testLibraryReadsBothAgentsAndLeavesOutDayflow() async throws {
    let claudeFile = folder.appending(path: "claude/shop/a.jsonl")
    try Data(user("10:00:00", "From Claude").appending("\n").utf8).write(to: claudeFile)
    try Data(
      (user("10:00:00", "From Dayflow").replacing(
        "/Users/me/Shop", with: "/Users/me/Library/Application Support/Dayflow/chatcli") + "\n")
        .utf8
    ).write(to: folder.appending(path: "claude/shop/d.jsonl"))
    let codex = [
      #"{"timestamp":"2026-03-10T09:00:00.000Z","type":"session_meta","payload":{"cwd":"/Users/me/Blog","source":"cli"}}"#,
      #"{"timestamp":"2026-03-10T09:00:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"From Codex"}]}}"#,
      #"{"timestamp":"2026-03-10T09:05:00.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Written."}]}}"#,
      #"{"timestamp":"2026-03-10T09:05:01.000Z","type":"event_msg","payload":{"type":"task_complete","error":null}}"#,
    ]
    try Data((codex.joined(separator: "\n") + "\n").utf8).write(
      to: folder.appending(path: "codex/2026/03/10/rollout-a.jsonl"))

    let library = AgentTranscriptLibrary(
      claudeFolder: folder.appending(path: "claude"), codexFolder: folder.appending(path: "codex"))
    // The files are from now, so the day has to go on until then.
    let days = try time("04:00:00")..<Date.now.addingTimeInterval(3600)
    let files = await library.transcripts(on: days)
    XCTAssertEqual(files.count, 3)
    let sessions = AgentSession.sessions(from: files, on: days, now: try time("12:00:00"))
    XCTAssertEqual(sessions.map(\.title), ["From Claude", "From Codex"])
    XCTAssertEqual(sessions.last?.status, .done)
    XCTAssertEqual(sessions.last?.project, "Blog")
    XCTAssertEqual(sessions.last?.gist, "Written.")
  }
}
