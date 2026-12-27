//
//  AgentSessionStore.swift
//  Dayflow
//
//  The conversations with coding agents on one day.
//

import SwiftUI

/// The part of a conversation that took place on one day.
struct AgentSession: Equatable, Identifiable {
  enum Status: Equatable {
    case needsAnswer, working, failed, interrupted, done
  }

  let transcript: AgentTranscript
  let turns: [AgentTranscript.Turn]
  let status: Status

  var id: String { transcript.path }
  var title: String { transcript.displayTitle }
  var project: String { transcript.project }
  var start: Date { turns.first?.askedAt ?? .distantPast }
  var lastActivity: Date { turns.last?.lastActivity ?? .distantPast }
  var worked: TimeInterval { turns.reduce(0) { $0 + $1.worked } }
  var stretches: [ClosedRange<Date>] { turns.flatMap(\.stretches) }
  var files: [String] {
    var seen: Set<String> = []
    return turns.flatMap(\.files).filter { seen.insert($0).inserted }
  }

  /// What the agent said last, in a line or two.
  var gist: String {
    guard let turn = turns.last else { return "" }
    return AgentTranscript.gist(of: turn.reply, isQuestion: turn.outcome == .question)
  }

  /// Without a word for this long, the agent is no longer there. Some commands take a while.
  private static let longestSilence: TimeInterval = 15 * 60

  init?(_ transcript: AgentTranscript, on day: Range<Date>, now: Date) {
    let turns = transcript.turns.compactMap { turn -> AgentTranscript.Turn? in
      var turn = turn
      turn.stretches = turn.stretches.filter {
        $0.upperBound >= day.lowerBound && $0.lowerBound < day.upperBound
      }
      return turn.stretches.isEmpty ? nil : turn
    }
    guard let last = turns.last else { return nil }
    self.transcript = transcript
    self.turns = turns
    // Questions of an earlier day were answered or are no longer of interest.
    let isCurrent = day.contains(now) && last.id == transcript.turns.last?.id
    switch last.outcome {
    case .open where isCurrent && now.timeIntervalSince(last.lastActivity) < Self.longestSilence:
      status = .working
    // Older versions of Codex don't write down that they are done.
    case .open: status = transcript.source == .codex && !last.reply.isEmpty ? .done : .interrupted
    case .question: status = isCurrent ? .needsAnswer : .done
    case .failed: status = .failed
    case .interrupted: status = .interrupted
    case .answered: status = .done
    }
  }

  /// A copied conversation has the messages of the original, with their old times.
  static func sessions(
    from transcripts: [AgentTranscript], on day: Range<Date>, now: Date
  ) -> [AgentSession] {
    struct Key: Hashable {
      let date: Date
      let prompt: String
    }
    var seen: Set<Key> = []
    return transcripts.sorted { !$0.isFork && $1.isFork }.compactMap { transcript in
      guard !transcript.isAutomatic else { return nil }
      var own = transcript
      own.turns = transcript.turns.filter {
        seen.insert(Key(date: $0.askedAt, prompt: $0.prompt)).inserted
      }
      return AgentSession(own, on: day, now: now)
    }
    .sorted { $0.lastActivity > $1.lastActivity }
  }
}

/// Keeps what was read, so that only new lines are read again.
actor AgentTranscriptLibrary {
  private let claudeFolder: URL
  private let codexFolder: URL
  private var readers: [String: (reader: AgentTranscriptReader, modified: Date)] = [:]

  init(
    claudeFolder: URL = .homeDirectory.appending(path: ".claude/projects"),
    codexFolder: URL = .homeDirectory.appending(path: ".codex/sessions")
  ) {
    // Listing a folder does not follow links, and these are often links to a synced folder.
    self.claudeFolder = claudeFolder.resolvingSymlinksInPath()
    self.codexFolder = codexFolder.resolvingSymlinksInPath()
  }

  func transcripts(on day: Range<Date>) -> [AgentTranscript] {
    let files =
      claudeFiles().map { ($0, AgentThreadSource.claude) }
      + codexFiles().map { ($0, AgentThreadSource.codex) }
    return files.compactMap { file, source in
      let values = try? file.resourceValues(forKeys: [
        .contentModificationDateKey, .creationDateKey,
      ])
      guard let modified = values?.contentModificationDate, modified >= day.lowerBound,
        values?.creationDate ?? .distantPast < day.upperBound, !Task.isCancelled
      else { return nil }
      if let known = readers[file.path], known.modified == modified {
        return known.reader.transcript
      }
      var reader = readers[file.path]?.reader ?? .init(path: file.path, source: source)
      guard (try? reader.read()) != nil else { return nil }
      readers[file.path] = (reader, modified)
      return reader.transcript
    }
  }

  /// One folder for every project. The folders inside of them belong to helpers of an agent.
  private func claudeFiles() -> [URL] {
    let manager = FileManager.default
    let projects = try? manager.contentsOfDirectory(
      at: claudeFolder, includingPropertiesForKeys: nil)
    return (projects ?? []).flatMap {
      (try? manager.contentsOfDirectory(
        at: $0, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey])) ?? []
    }
    .filter { $0.pathExtension == "jsonl" }
  }

  private func codexFiles() -> [URL] {
    let files = FileManager.default.enumerator(
      at: codexFolder, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey])
    return (files?.allObjects as? [URL] ?? []).filter {
      $0.pathExtension == "jsonl" && $0.lastPathComponent.hasPrefix("rollout-")
    }
  }
}

@MainActor
final class AgentSessionStore: ObservableObject {
  static let shared = AgentSessionStore()

  @Published private(set) var sessions: [AgentSession] = []
  /// The start of the day that `sessions` belongs to; nil until something was read.
  @Published private(set) var loadedDay: Date?

  private let library: AgentTranscriptLibrary

  init(library: AgentTranscriptLibrary = AgentTranscriptLibrary()) { self.library = library }

  /// Runs while the page is open.
  func follow(day: Range<Date>) async {
    while !Task.isCancelled {
      let transcripts = await library.transcripts(on: day)
      guard !Task.isCancelled else { return }
      let sessions = AgentSession.sessions(from: transcripts, on: day, now: .now)
      if sessions != self.sessions { self.sessions = sessions }
      if loadedDay != day.lowerBound { loadedDay = day.lowerBound }
      try? await Task.sleep(for: .seconds(5))
    }
  }
}
