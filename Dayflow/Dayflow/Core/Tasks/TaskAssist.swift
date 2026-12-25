//
//  TaskAssist.swift
//  Dayflow
//
//  What Dayflow can do for a task, and what came out of it. Dayflow only prepares: an email is
//  sent, and an agent is started, when the user clicks the button for it.
//

import Foundation
import GRDB

enum TaskAssistKind: String, Codable, CaseIterable, Sendable {
  /// Write an email that the user can send.
  case email
  /// Collect information from the web, with sources.
  case research
  /// Outline, checklist, or first draft the user continues from.
  case prepare
  /// Write the brief for a coding agent and start it.
  case code
  /// Only the user can do this one.
  case none

  static let offered: [TaskAssistKind] = [.email, .research, .prepare, .code]

  var actionTitle: String {
    switch self {
    case .email: return String(localized: "Write email")
    case .research: return String(localized: "Research it")
    case .prepare: return String(localized: "Prepare it")
    case .code: return String(localized: "Hand to agent")
    case .none: return ""
    }
  }

  var icon: String {
    switch self {
    case .email: return "envelope"
    case .research: return "globe"
    case .prepare: return "doc.text"
    case .code: return "chevron.left.forwardslash.chevron.right"
    case .none: return "hand.raised"
    }
  }
}

extension SmartTask {
  /// The kind of help to offer first. Tasks from before this was detected, and ones typed by
  /// hand, go by the kind of work.
  var suggestedAssist: TaskAssistKind? {
    guard kind == .task else { return nil }
    if let assist { return assist == .none ? nil : assist }
    switch area {
    case .communication: return .email
    case .coding: return .code
    case .study, .writing, .creative: return .prepare
    case .research, .admin: return .research
    case .other: return nil
    }
  }
}

struct TaskResultSource: Codable, Equatable, Hashable, Sendable {
  var title: String
  var url: String

  /// Only web links are opened; anything else a model returns stays text.
  var link: URL? {
    guard let url = URL(string: url), let scheme = url.scheme?.lowercased(),
      ["http", "https"].contains(scheme), url.host != nil
    else { return nil }
    return url
  }
}

/// The latest result for a task. A new run replaces it.
struct TaskResult: Codable, Identifiable, Equatable, Sendable {
  enum Status: String, Codable, Sendable {
    case working
    case ready
    case sending
    case sent
    case handedOver
    case failed
  }

  var taskId: String
  var kind: TaskAssistKind
  var status: Status = .working
  /// One or two sentences for the list and the notification.
  var summary: String = ""
  /// The email text, the research note, the outline, or the agent brief.
  var body: String = ""
  /// Things to check or decide before using it.
  var openPoints: [String] = []
  var sources: [TaskResultSource] = []

  // Email
  var sender: String = ""
  /// As typed: addresses separated by commas.
  var recipients: String = ""
  var subject: String = ""

  var errorMessage: String?
  var updatedAt: Date = Date()

  var id: String { taskId }

  var recipientAddresses: [String] {
    recipients.split(whereSeparator: { ",;\n".contains($0) })
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }

  /// Why the email can't be sent yet. Nil when it can.
  var sendProblem: String? {
    guard kind == .email, status == .ready else { return String(localized: "There is no draft.") }
    if recipientAddresses.isEmpty { return String(localized: "Add a recipient.") }
    if let bad = recipientAddresses.first(where: { !MailMessage.isAddress($0) }) {
      return String(localized: "“\(bad)” is not an email address.")
    }
    if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return String(localized: "Add a subject.")
    }
    if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return String(localized: "The email is empty.")
    }
    return nil
  }
}

extension TaskResult: FetchableRecord, PersistableRecord {
  static let databaseTableName = "task_results"
}

enum TaskResultSchema {
  static func create(in db: Database) throws {
    try db.execute(
      sql: """
            CREATE TABLE IF NOT EXISTS task_results (
                taskId TEXT NOT NULL PRIMARY KEY,
                kind TEXT NOT NULL,
                status TEXT NOT NULL,
                summary TEXT NOT NULL,
                body TEXT NOT NULL,
                openPoints TEXT NOT NULL,
                sources TEXT NOT NULL,
                sender TEXT NOT NULL,
                recipients TEXT NOT NULL,
                subject TEXT NOT NULL,
                errorMessage TEXT,
                updatedAt DATETIME NOT NULL
            );
        """)
  }
}

protocol TaskResultPersisting {
  func loadTaskResults() -> [TaskResult]
  func save(_ result: TaskResult)
  func deleteTaskResult(taskId: String)
}

extension StorageManager: TaskResultPersisting {
  func loadTaskResults() -> [TaskResult] {
    (try? timedRead("loadTaskResults") { db in try TaskResult.fetchAll(db) }) ?? []
  }

  func save(_ result: TaskResult) {
    do {
      try timedWrite("saveTaskResult") { db in try result.save(db) }
    } catch {
      print("[Tasks] Could not save the result: \(error)")
    }
  }

  func deleteTaskResult(taskId: String) {
    _ = try? timedWrite("deleteTaskResult") { db in try TaskResult.deleteOne(db, key: taskId) }
  }
}
