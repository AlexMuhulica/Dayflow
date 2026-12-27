//
//  AgentTranscriptReader.swift
//  Dayflow
//
//  Reads the logs that Claude Code and Codex keep of every conversation. They only grow, and get
//  hundreds of megabytes long because of pictures, so a reader goes on where it stopped and only
//  decodes the lines it needs.
//

import Foundation

struct AgentTranscriptReader: Sendable {
  private(set) var transcript: AgentTranscript
  private var offset: UInt64 = 0
  /// Longer texts of the same message come in several lines.
  private var messageID: String?
  /// Waits for the answer to a question the agent asked with a tool.
  private var hasOpenQuestion = false

  /// Without any sign of life for this long, the agent was not working anymore.
  private static let longestSilence: TimeInterval = 30 * 60

  init(path: String, source: AgentThreadSource) {
    transcript = AgentTranscript(path: path, source: source)
  }

  /// Takes in what was added to the file.
  mutating func read() throws {
    let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: transcript.path))
    defer { try? file.close() }
    if try file.seekToEnd() < offset {
      self = AgentTranscriptReader(path: transcript.path, source: transcript.source)
    }
    try file.seek(toOffset: offset)

    var rest = Data()
    while true {
      let isAtEnd: Bool = try autoreleasepool {
        guard let chunk = try file.read(upToCount: 4 << 20), !chunk.isEmpty else { return true }
        // Only the new part can have the end of a line, and `split` would look at every byte.
        var searched = rest.count
        rest.append(chunk)
        var start = 0
        while let end = rest.lineEnd(from: searched) {
          take(rest[start..<end])
          start = end + 1
          searched = start
        }
        offset += UInt64(start)
        rest = Data(rest[start...])
        return false
      }
      if isAtEnd { return }
    }
  }

  private mutating func take(_ line: Data) {
    switch transcript.source {
    case .claude: takeClaude(line)
    case .codex: takeCodex(line)
    }
  }

  // MARK: Turns

  private mutating func ask(_ prompt: String, at date: Date) {
    hasOpenQuestion = false
    messageID = nil
    transcript.turns.append(.init(askedAt: date, prompt: prompt, stretches: [date...date]))
  }

  /// The agent did something. After an answer only its own words count, not late results.
  private mutating func work(at date: Date, reopens: Bool = false) {
    guard let index = transcript.turns.indices.last else { return }
    let turn = transcript.turns[index]
    let isOpen = turn.outcome == .open
    guard isOpen || reopens, date >= turn.lastActivity else { return }
    transcript.turns[index].outcome = .open
    if date.timeIntervalSince(turn.lastActivity) <= (isOpen ? Self.longestSilence : 60) {
      let start = turn.stretches.last?.lowerBound ?? date
      transcript.turns[index].stretches[turn.stretches.count - 1] = start...date
    } else {
      transcript.turns[index].stretches.append(date...date)
    }
  }

  private mutating func say(_ text: String, message: String?) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let index = transcript.turns.indices.last, !text.isEmpty else { return }
    let isSameMessage = message != nil && message == messageID
    let reply = isSameMessage ? transcript.turns[index].reply + "\n\n" + text : text
    transcript.turns[index].reply = String(reply.prefix(8000))
    messageID = message
  }

  private mutating func finish(_ outcome: AgentTranscript.Outcome) {
    guard let index = transcript.turns.indices.last else { return }
    let isQuestion =
      outcome == .answered && AgentTranscript.asks(transcript.turns[index].reply)
    transcript.turns[index].outcome = isQuestion ? .question : outcome
  }

  // MARK: Claude Code

  private struct ClaudeLine: Decodable {
    struct Message: Decodable {
      let id: String?
      let content: Content?
      let stop_reason: String?
    }
    struct Block: Decodable {
      struct Input: Decodable {
        struct Question: Decodable { let question: String? }
        let file_path: String?
        let questions: [Question]?

        private enum Keys: String, CodingKey { case file_path, questions }
        init(from decoder: Decoder) throws {
          // Every tool has its own input, so nothing in here can be relied on.
          let values = try? decoder.container(keyedBy: Keys.self)
          file_path = try? values?.decode(String.self, forKey: .file_path)
          questions = try? values?.decode([Question].self, forKey: .questions)
        }
      }
      let type: String
      let text: String?
      let name: String?
      let input: Input?
    }
    enum Content: Decodable {
      case text(String)
      case blocks([Block])

      init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let text = try? value.decode(String.self) {
          self = .text(text)
        } else {
          self = .blocks(try value.decode([Block].self))
        }
      }
      var blocks: [Block] { if case .blocks(let blocks) = self { blocks } else { [] } }
      var text: String {
        switch self {
        case .text(let text): text
        case .blocks(let blocks): blocks.compactMap(\.text).joined(separator: "\n\n")
        }
      }
    }
    struct Origin: Decodable { let via: String? }

    let type: String
    let isSidechain: Bool?
    let isMeta: Bool?
    let isCompactSummary: Bool?
    let isApiErrorMessage: Bool?
    let promptSource: String?
    let cwd: String?
    let gitBranch: String?
    let entrypoint: String?
    let message: Message?
    let customTitle: String?
    let aiTitle: String?
    let sessions: [Origin]?
  }

  private mutating func takeClaude(_ line: Data) {
    let isUser = line.has(#""type":"user""#)
    if isUser, line.has(#""tool_use_id""#) {
      // The result of a tool. These lines are the big ones, and only their time matters.
      guard !line.has(#""isSidechain":true"#), let date = line.date else { return }
      if hasOpenQuestion {
        hasOpenQuestion = false
        work(at: date, reopens: true)
      } else {
        work(at: date)
      }
      return
    }
    guard
      isUser || line.has(#""type":"assistant""#) || line.has(#""type":"custom-title""#)
        || line.has(#""type":"ai-title""#) || line.has(#""type":"derived-from""#),
      let entry = try? JSONDecoder().decode(ClaudeLine.self, from: line)
    else { return }

    switch entry.type {
    case "custom-title": transcript.title = entry.customTitle
    case "ai-title": if transcript.title == nil { transcript.title = entry.aiTitle }
    case "derived-from":
      if entry.sessions?.contains(where: { $0.via == "fork" }) == true { transcript.isFork = true }
    case "user", "assistant":
      guard entry.isSidechain != true, let date = line.date, let message = entry.message else {
        return
      }
      if let folder = entry.cwd, transcript.folder == nil { transcript.folder = folder }
      if let branch = entry.gitBranch, branch != "HEAD" { transcript.branch = branch }
      transcript.app = entry.entrypoint ?? transcript.app
      if entry.type == "user" {
        takePrompt(entry, message, at: date)
      } else {
        takeAnswer(entry, message, at: date)
      }
    default: return
    }
  }

  private mutating func takePrompt(
    _ entry: ClaudeLine, _ message: ClaudeLine.Message, at date: Date
  ) {
    let raw = message.content?.text ?? ""
    if raw.hasPrefix("[Request interrupted by user") { return finish(.interrupted) }
    let isPerson =
      entry.isMeta != true && entry.isCompactSummary != true && entry.promptSource != "system"
    let text = isPerson ? AgentTranscript.userText(raw) : ""
    if text.isEmpty { work(at: date) } else { ask(text, at: date) }
  }

  private mutating func takeAnswer(
    _ entry: ClaudeLine, _ message: ClaudeLine.Message, at date: Date
  ) {
    work(at: date, reopens: true)
    say(message.content?.text ?? "", message: message.id)
    if entry.isApiErrorMessage == true { return finish(.failed) }
    for block in message.content?.blocks ?? [] where block.type == "tool_use" {
      if let file = block.input?.file_path, ["Edit", "Write", "MultiEdit"].contains(block.name),
        let index = transcript.turns.indices.last, !transcript.turns[index].files.contains(file)
      {
        transcript.turns[index].files.append(file)
      }
      if block.name == "AskUserQuestion" || block.name == "ExitPlanMode" {
        say(block.input?.questions?.first?.question ?? "", message: nil)
        finish(.question)
        hasOpenQuestion = true
      }
    }
    if let reason = message.stop_reason, reason != "tool_use", reason != "pause_turn" {
      finish(.answered)
    }
  }

  // MARK: Codex

  private struct CodexLine: Decodable {
    struct Payload: Decodable {
      struct Part: Decodable { let text: String? }
      struct Problem: Decodable { let message: String? }
      let type: String?
      let role: String?
      let content: [Part]?
      let cwd: String?
      let error: Problem?
      let isHelper: Bool

      private enum Keys: String, CodingKey { case type, role, content, cwd, error, source }
      init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        type = try? values.decode(String.self, forKey: .type)
        role = try? values.decode(String.self, forKey: .role)
        content = try? values.decode([Part].self, forKey: .content)
        cwd = try? values.decode(String.self, forKey: .cwd)
        error = try? values.decode(Problem.self, forKey: .error)
        // It is a word like "cli", or an object that names the agent it works for.
        isHelper =
          values.contains(.source) && (try? values.decode(String.self, forKey: .source)) == nil
          && (try? values.decodeNil(forKey: .source)) != true
      }
    }
    let type: String
    let payload: Payload?
  }

  private mutating func takeCodex(_ line: Data) {
    guard let date = line.date else { return }
    guard
      line.has(#""session_meta""#) || line.has(#""type":"message""#)
        || line.has(#""task_complete""#)
        || line.has(#""turn_aborted""#),
      let entry = try? JSONDecoder().decode(CodexLine.self, from: line), let payload = entry.payload
    else { return work(at: date) }

    switch (entry.type, payload.type) {
    case ("session_meta", _):
      transcript.folder = transcript.folder ?? payload.cwd
      transcript.isHelper = transcript.isHelper || payload.isHelper
    case ("response_item", "message"):
      let raw = (payload.content ?? []).compactMap(\.text).joined(separator: "\n\n")
      if payload.role == "user" {
        let text = AgentTranscript.userText(raw)
        if !text.isEmpty { ask(text, at: date) }
      } else if payload.role == "assistant" {
        work(at: date, reopens: true)
        say(raw, message: nil)
      }
    case ("event_msg", "task_complete"):
      work(at: date)
      if let problem = payload.error?.message { say(problem, message: nil) }
      finish(payload.error == nil ? .answered : .failed)
    case ("event_msg", "turn_aborted"): finish(.interrupted)
    default: work(at: date)
    }
  }
}

// MARK: - Bytes

extension Data {
  /// Only for data that starts at index 0.
  fileprivate func lineEnd(from start: Int) -> Int? {
    withUnsafeBytes { bytes in
      guard start < bytes.count, let base = bytes.baseAddress,
        let found = memchr(base + start, 0x0A, bytes.count - start)
      else { return nil }
      return base.distance(to: UnsafeRawPointer(found))
    }
  }

  fileprivate func position(of text: StaticString) -> Int? {
    withUnsafeBytes { bytes in
      guard let base = bytes.baseAddress,
        let found = memmem(base, bytes.count, text.utf8Start, text.utf8CodeUnitCount)
      else { return nil }
      return base.distance(to: UnsafeRawPointer(found))
    }
  }

  fileprivate func has(_ text: StaticString) -> Bool { position(of: text) != nil }

  /// The time of a line. Quotes inside of texts are escaped, so this can't be found in a message.
  fileprivate var date: Date? {
    let key: StaticString = #""timestamp":""#
    guard let position = position(of: key) else { return nil }
    let text = dropFirst(position + key.utf8CodeUnitCount).prefix(40).prefix { $0 != 0x22 }
    guard let text = String(data: text, encoding: .utf8) else { return nil }
    return
      (try? Date(
        text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)))
      ?? (try? Date(text, strategy: .iso8601))
  }
}
