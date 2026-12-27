//
//  AgentTranscript.swift
//  Dayflow
//
//  One conversation with a coding agent: what was asked, and what came out of it.
//

import Foundation

struct AgentTranscript: Equatable, Sendable {
  enum Outcome: Sendable {
    /// The agent is working, or it was closed in the middle.
    case open
    case answered
    /// It can only go on after an answer.
    case question
    case interrupted
    case failed
  }

  /// A message of the person and everything the agent did because of it.
  struct Turn: Equatable, Sendable, Identifiable {
    let askedAt: Date
    let prompt: String
    /// The last thing the agent said, as Markdown.
    var reply = ""
    var outcome = Outcome.open
    /// When the agent worked on it. Usually one stretch.
    var stretches: [ClosedRange<Date>]
    var files: [String] = []

    var id: Date { askedAt }
    var lastActivity: Date { stretches.last?.upperBound ?? askedAt }
    var worked: TimeInterval {
      stretches.reduce(0) { $0 + $1.upperBound.timeIntervalSince($1.lowerBound) }
    }
  }

  let path: String
  let source: AgentThreadSource
  var title: String?
  var folder: String?
  var branch: String?
  /// The app the session was started in, like "t3-code" or "cli".
  var app: String?
  /// A copy of another conversation, which starts with all of its messages.
  var isFork = false
  /// Conversations that an agent has with a helper of its own.
  var isHelper = false
  var turns: [Turn] = []

  var id: String { URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent }

  var displayTitle: String {
    if let title, !title.isEmpty { return title }
    let line = turns.first?.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    return line.isEmpty ? String(localized: "Session without a title") : line
  }

  /// The folder's name, or "Other" for folders that apps make up for a single conversation.
  var project: String {
    guard let folder else { return "Other" }
    var parts = folder.split(separator: "/").map(String.init)
    if let index = parts.firstIndex(of: "worktrees"), index > 0 {
      // "Shop/.claude/worktrees/fix" is a copy of Shop, "~/.t3/worktrees/Shop/fix" as well.
      if parts[index - 1] == ".claude" {
        parts = Array(parts.prefix(index - 1))
      } else if parts.count > index + 1 {
        return parts[index + 1]
      }
    }
    if parts.contains("scratch") || folder == NSHomeDirectory() { return "Other" }
    return parts.last ?? "Other"
  }

  /// Runs that a program started, most of them Dayflow's own.
  var isAutomatic: Bool {
    if isHelper { return true }
    let folder = folder ?? ""
    return folder.contains("/Application Support/Dayflow") || folder.contains("/var/folders/")
      || folder.hasPrefix("/tmp/") || folder.hasPrefix("/private/tmp/")
      || turns.first?.prompt.contains(AgentsRecapPrompt.runMarker) == true
  }
}

// MARK: - Texts

extension AgentTranscript {
  /// What the person wrote, without the parts that apps add around it. Empty for messages that
  /// come from a program.
  static func userText(_ raw: String) -> String {
    var text = raw
    if text.hasPrefix("This session is being continued from a previous conversation")
      || text.hasPrefix("# AGENTS.md instructions") || text.hasPrefix("Caveat: The messages below")
    {
      return ""
    }
    // T3 Code puts the earlier conversation in front when another model takes over, and
    // instructions in side chats.
    if text.hasPrefix("Context handoff (") || text.hasPrefix("You are in a side chat"),
      let mark = text.range(of: "\nUser message:\n", options: .backwards)
    {
      text = String(text[mark.upperBound...])
    }
    // Comments on quotes of the answer are written by the person, the quotes are not.
    let comments = text.contains("<assistant_citations>") ? comments(in: text) : []
    text = text.replacing(#/<(\w+[_-][\w-]*)(?: [^>]*)?>.*?</\1>/#.dotMatchesNewlines(), with: "")
    let withoutPictures = text.replacing(#/\[(?:Attached image|Image|File)[ :][^\]]*\]/#, with: "")
    let hasPicture = withoutPictures != text
    text = withoutPictures.replacing(#/\[assistant-quote-\d+\]/#, with: "")
      .replacing(#/[ \t]{2,}/#, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    text = ([text] + comments).filter { !$0.isEmpty }.joined(separator: "\n")
    if text == "Tool loaded." { return "" }
    return text.isEmpty && hasPicture ? String(localized: "A picture") : String(text.prefix(1500))
  }

  private static func comments(in text: String) -> [String] {
    text.matches(of: #/"comment": ("(?:[^"\\]|\\.)*")/#).compactMap {
      try? JSONDecoder().decode(String.self, from: Data($0.output.1.utf8))
    }
    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
  }

  /// Whether an answer ends with a question to the person.
  static func asks(_ reply: String) -> Bool { paragraphs(reply).last?.contains("?") ?? false }

  /// The part of an answer that says the most in two lines: its question, or how it begins.
  static func gist(of reply: String, isQuestion: Bool) -> String {
    let all = paragraphs(reply)
    let isText = { (part: String) in !part.hasPrefix("#") && !part.hasPrefix("|") }
    let part = isQuestion ? all.last : (all.first(where: isText) ?? all.first)
    return plain(part ?? "")
  }

  private static func paragraphs(_ text: String) -> [String] {
    text.split(separator: #/\n\s*\n/#)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && !$0.hasPrefix("```") }
  }

  static func markdown(_ text: String) -> AttributedString {
    (try? AttributedString(
      markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(text)
  }

  private static func plain(_ text: String) -> String {
    String(markdown(text).characters).split(whereSeparator: \.isNewline)
      .map { $0.replacing(#/^\s*(?:[-*#>]+|\d+\.)(?:\s+|$)/#, with: "") }
      .filter { !$0.isEmpty }.joined(separator: " ")
  }
}
