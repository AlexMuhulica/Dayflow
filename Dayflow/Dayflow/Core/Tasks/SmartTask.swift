//
//  SmartTask.swift
//  Dayflow
//
//  A task or note. Tasks come from the user, from a brain dump, or from what Dayflow
//  saw on the timeline; the last kind waits in the inbox until the user accepts it.
//

import Foundation
import GRDB

enum SmartTaskKind: String, Codable, Sendable {
  case task
  case note
}

enum SmartTaskStatus: String, Codable, Sendable {
  /// Found by Dayflow, not accepted yet.
  case suggested
  case open
  case done
  /// A rejected suggestion. Kept so the same thing isn't suggested again.
  case dismissed
}

enum SmartTaskSource: String, Codable, Sendable {
  case manual
  case brainDump
  case tracking
}

enum SmartTaskPriority: String, Codable, CaseIterable, Sendable {
  case high
  case normal
  case low
}

/// The kind of work, so estimates can be learned separately for each.
enum SmartTaskArea: String, Codable, CaseIterable, Sendable {
  case study
  case writing
  case coding
  case research
  case creative
  case communication
  case admin
  case other

  var displayName: String {
    switch self {
    case .study: return String(localized: "Studying")
    case .writing: return String(localized: "Writing")
    case .coding: return String(localized: "Coding")
    case .research: return String(localized: "Research")
    case .creative: return String(localized: "Creative")
    case .communication: return String(localized: "Communication")
    case .admin: return String(localized: "Admin")
    case .other: return String(localized: "Other")
    }
  }
}

/// Who finished a task when it wasn't the user.
enum TaskFinisher: String, Codable, Sendable {
  /// The timeline showed that it is done.
  case seen
  /// Dayflow did the work, e.g. sent the email the user approved.
  case dayflow
}

/// Something Dayflow did with a task by itself, until the user has seen it.
enum TaskNews: String, Codable, Sendable {
  case found
  case finished
}

enum SmartTaskEstimateSource: String, Codable, Sendable {
  case ai
  case manual
}

struct SmartTask: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var kind: SmartTaskKind = .task
  var status: SmartTaskStatus = .open
  var source: SmartTaskSource = .manual
  var title: String
  var notes: String = ""
  /// Why Dayflow suggested it: what it saw on the timeline.
  var evidence: String = ""
  var area: SmartTaskArea = .other
  var priority: SmartTaskPriority = .normal
  /// yyyy-MM-dd
  var dueDay: String?
  /// The untouched estimate from the model or the user. Learning compares this number with
  /// reality; the corrected one would feed its own correction back into itself.
  var estimateMinutes: Int?
  var estimateSource: SmartTaskEstimateSource = .ai
  /// What the app showed as the plan when the task was finished.
  var plannedMinutes: Int?
  /// Focused time from Flow sessions started for this task.
  var trackedSeconds: Int = 0
  /// The same time by day (yyyy-MM-dd), as far as it is known.
  var flowSeconds: [String: Int] = [:]
  /// Work on this task that the timeline shows, by day.
  var seenMinutes: [String: Int] = [:]
  var doneQuestion: TaskDoneQuestion?
  /// How long the user says it took. Wins over the tracked time.
  var reportedMinutes: Int?
  /// The brain dump it came from.
  var dumpId: String?
  var createdAt: Date = Date()
  var completedAt: Date?
  /// How Dayflow could help. Nil when nothing judged it yet.
  var assist: TaskAssistKind?
  /// When the user wants to do it. Read it with `currentStage`.
  var stage: TaskStage = .inbox
  /// yyyy-MM-dd, the day "today" was chosen for.
  var stageDay: String?
  /// Urgent because the user said so. A close due date makes it urgent as well.
  var markedUrgent = false
  /// What it belongs to, in the user's words.
  var project: String?
  /// Nil when the user finished it themselves.
  var finishedBy: TaskFinisher?
  var news: TaskNews?
  /// A ready brief for an agent that came with the task.
  var brief: String?

  /// The best known real duration, or nil when nobody measured it.
  var actualMinutes: Int? {
    if let reportedMinutes { return reportedMinutes }
    return workedMinutes > 0 ? workedMinutes : nil
  }

  /// Titles that differ only in case, accents, punctuation, or spacing are the same task.
  static func fingerprint(_ title: String) -> String {
    title
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }
}

/// The raw text of a brain dump, kept as typed.
struct BrainDump: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var text: String
  var createdAt: Date = Date()
}

// MARK: - Database

extension SmartTask: FetchableRecord, PersistableRecord {
  static let databaseTableName = "smart_tasks"
}

extension BrainDump: FetchableRecord, PersistableRecord {
  static let databaseTableName = "brain_dumps"
}

enum SmartTaskSchema {
  static func create(in db: Database) throws {
    try db.execute(
      sql: """
            CREATE TABLE IF NOT EXISTS smart_tasks (
                id TEXT NOT NULL PRIMARY KEY,
                kind TEXT NOT NULL,
                status TEXT NOT NULL,
                source TEXT NOT NULL,
                title TEXT NOT NULL,
                notes TEXT NOT NULL,
                evidence TEXT NOT NULL,
                area TEXT NOT NULL,
                priority TEXT NOT NULL,
                dueDay TEXT,
                estimateMinutes INTEGER,
                estimateSource TEXT NOT NULL,
                plannedMinutes INTEGER,
                trackedSeconds INTEGER NOT NULL DEFAULT 0,
                reportedMinutes INTEGER,
                dumpId TEXT,
                createdAt DATETIME NOT NULL,
                completedAt DATETIME
            );
            CREATE INDEX IF NOT EXISTS idx_smart_tasks_status ON smart_tasks(status, createdAt);

            CREATE TABLE IF NOT EXISTS brain_dumps (
                id TEXT NOT NULL PRIMARY KEY,
                text TEXT NOT NULL,
                createdAt DATETIME NOT NULL
            );
        """)
    let columns = try db.columns(in: "smart_tasks").map(\.name)
    if !columns.contains("assist") {
      try db.execute(sql: "ALTER TABLE smart_tasks ADD COLUMN assist TEXT")
    }
    if !columns.contains("stage") {
      try db.execute(
        sql: """
              ALTER TABLE smart_tasks ADD COLUMN stage TEXT NOT NULL DEFAULT 'inbox';
              ALTER TABLE smart_tasks ADD COLUMN stageDay TEXT;
              ALTER TABLE smart_tasks ADD COLUMN markedUrgent BOOLEAN NOT NULL DEFAULT 0;
              ALTER TABLE smart_tasks ADD COLUMN project TEXT;
          """)
    }
    if !columns.contains("seenMinutes") {
      try db.execute(
        sql: """
              ALTER TABLE smart_tasks ADD COLUMN flowSeconds TEXT NOT NULL DEFAULT '{}';
              ALTER TABLE smart_tasks ADD COLUMN seenMinutes TEXT NOT NULL DEFAULT '{}';
              ALTER TABLE smart_tasks ADD COLUMN doneQuestion TEXT;
          """)
    }
    if !columns.contains("news") {
      try db.execute(
        sql: """
              ALTER TABLE smart_tasks ADD COLUMN finishedBy TEXT;
              ALTER TABLE smart_tasks ADD COLUMN news TEXT;
              ALTER TABLE smart_tasks ADD COLUMN brief TEXT;
          """)
    }
    try TaskResultSchema.create(in: db)
  }
}

/// Where tasks are kept. Tests use their own.
protocol SmartTaskPersisting {
  func loadTasks() -> [SmartTask]
  func save(_ tasks: [SmartTask])
  func delete(taskIds: [String])
  func save(_ dump: BrainDump)
}

extension StorageManager: SmartTaskPersisting {
  func loadTasks() -> [SmartTask] {
    (try? timedRead("loadSmartTasks") { db in try SmartTask.fetchAll(db) }) ?? []
  }

  func save(_ tasks: [SmartTask]) {
    do {
      try timedWrite("saveSmartTasks") { db in
        for task in tasks { try task.save(db) }
      }
    } catch {
      print("[Tasks] Could not save: \(error)")
    }
  }

  func delete(taskIds: [String]) {
    _ = try? timedWrite("deleteSmartTasks") { db in try SmartTask.deleteAll(db, keys: taskIds) }
  }

  func save(_ dump: BrainDump) {
    try? timedWrite("saveBrainDump") { db in try dump.save(db) }
  }
}
