//
//  AntigravityUsageStore.swift
//  Dayflow
//
//  Tracks token and request usage made specifically by Dayflow through the
//  Antigravity CLI (`agy -p`), broken down by feature (Timeline, Flow, Chat,
//  Recap) and time window (last 5 hours, today, last 7 days).
//

import Combine
import Foundation

enum AntigravityUsageSource: String, Codable, CaseIterable, Sendable {
  case timeline
  case flow
  case dailyBrief
  case chat
  case recap
  case tasks
  case other

  var displayName: String {
    switch self {
    case .timeline: return "Timeline"
    case .flow: return "Flow"
    case .dailyBrief: return "Daily Brief"
    case .chat: return "Chat"
    case .recap: return "Daily Recap"
    case .tasks: return String(localized: "Tasks")
    case .other: return String(localized: "Other")
    }
  }
}

struct AntigravityUsageEntry: Codable, Identifiable, Equatable, Sendable {
  var id: String = UUID().uuidString
  var timestamp: Date
  var source: AntigravityUsageSource
  var model: String
  var inputTokens: Int
  var cacheReadTokens: Int
  var outputTokens: Int
  var thinkingTokens: Int
  var totalTokens: Int
  var durationSeconds: Double
}

struct AntigravityUsageSummary: Equatable, Sendable {
  var calls: Int = 0
  var inputTokens: Int = 0
  var cacheReadTokens: Int = 0
  var outputTokens: Int = 0
  var thinkingTokens: Int = 0
  var totalTokens: Int = 0

  /// agy counts cached input separately: `inputTokens` holds only what was new.
  var cacheHitPercentage: Int {
    let input = inputTokens + cacheReadTokens
    guard input > 0 else { return 0 }
    return Int((Double(cacheReadTokens) / Double(input) * 100).rounded())
  }
}

final class AntigravityUsageStore: ObservableObject, @unchecked Sendable {
  static let shared = AntigravityUsageStore()

  @Published private(set) var entries: [AntigravityUsageEntry] = []

  private let lock = NSLock()
  private let fileURL: URL
  private static let retentionDays = 30
  private static let maxEntries = 5_000

  init(fileURL: URL? = nil) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let base =
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory
      let dir = base.appendingPathComponent("Dayflow", isDirectory: true)
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      self.fileURL = dir.appendingPathComponent("antigravity-usage.json")
    }
    let loaded = Self.loadEntries(from: self.fileURL)
    self.entries = loaded
  }

  func record(_ entry: AntigravityUsageEntry) {
    lock.lock()
    var updated = Self.pruned(entries + [entry], now: entry.timestamp)
    if updated.count > Self.maxEntries {
      updated.removeFirst(updated.count - Self.maxEntries)
    }
    Self.saveEntries(updated, to: fileURL)
    let snapshot = updated
    lock.unlock()

    if Thread.isMainThread {
      self.entries = snapshot
    } else {
      DispatchQueue.main.async {
        self.entries = snapshot
      }
    }
  }

  func clear() {
    lock.lock()
    Self.saveEntries([], to: fileURL)
    lock.unlock()

    if Thread.isMainThread {
      self.entries = []
    } else {
      DispatchQueue.main.async {
        self.entries = []
      }
    }
  }

  func summary(since cutoff: Date, source: AntigravityUsageSource? = nil) -> AntigravityUsageSummary
  {
    lock.lock()
    let snapshot = entries
    lock.unlock()
    return Self.aggregate(snapshot, since: cutoff, source: source)
  }

  func summaryLast5Hours(now: Date = Date()) -> AntigravityUsageSummary {
    summary(since: now.addingTimeInterval(-5 * 3600))
  }

  func summaryToday(now: Date = Date(), calendar: Calendar = .current) -> AntigravityUsageSummary {
    summary(since: calendar.startOfDay(for: now))
  }

  func summaryLast7Days(now: Date = Date()) -> AntigravityUsageSummary {
    summary(since: now.addingTimeInterval(-7 * 24 * 3600))
  }

  func breakdown(since cutoff: Date) -> [(
    source: AntigravityUsageSource, summary: AntigravityUsageSummary
  )] {
    lock.lock()
    let snapshot = entries
    lock.unlock()
    return AntigravityUsageSource.allCases.compactMap { source in
      let s = Self.aggregate(snapshot, since: cutoff, source: source)
      return s.calls > 0 ? (source, s) : nil
    }
  }

  /// Queries `agy usage` for the account-wide remaining Gemini quota lines.
  static func fetchAccountQuotaLines() async -> [String] {
    guard let binary = AntigravityCLIProvider.executablePath() else { return [] }
    return await Task.detached(priority: .utility) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: binary)
      process.arguments = ["usage"]
      process.standardInput = FileHandle.nullDevice
      let outPipe = Pipe()
      process.standardOutput = outPipe
      process.standardError = FileHandle.nullDevice
      var env = ProcessInfo.processInfo.environment
      let home = FileManager.default.homeDirectoryForCurrentUser.path
      env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
      process.environment = env

      do {
        try process.run()
        let deadline = Date().addingTimeInterval(15)
        while process.isRunning && Date() < deadline {
          Thread.sleep(forTimeInterval: 0.1)
        }
        if process.isRunning {
          process.terminate()
          return []
        }
        process.waitUntilExit()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let raw = String(data: data, encoding: .utf8) ?? ""
        return Self.parseQuotaLines(from: raw)
      } catch {
        return []
      }
    }.value
  }

  /// Strips spinner carriage-returns / ANSI codes and keeps the Gemini quota rows.
  static func parseQuotaLines(from rawOutput: String) -> [String] {
    let cleaned = rawOutput.replacingOccurrences(
      of: #"\u{001B}\[[0-9;]*[A-Za-z]"#,
      with: "",
      options: .regularExpression
    )
    let lines = cleaned.components(separatedBy: .newlines).compactMap { rawLine -> String? in
      // Spinner frames use '\r' to overwrite earlier fragments on the same line.
      let lastSegment = rawLine.split(separator: "\r").last.map(String.init) ?? rawLine
      let trimmed = lastSegment.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return nil }
      if trimmed.hasPrefix("Gemini Models") {
        // Normalize excess internal spaces for clean UI rendering.
        return trimmed.replacingOccurrences(
          of: #"\s{2,}"#, with: "  ·  ", options: .regularExpression)
      }
      return nil
    }
    return lines
  }

  static func formatTokenCount(_ count: Int) -> String {
    if count >= 1_000_000 {
      return String(format: "%.1fM", Double(count) / 1_000_000)
    }
    if count >= 1_000 {
      return String(format: "%.1fk", Double(count) / 1_000)
    }
    return "\(count)"
  }

  // MARK: - Private

  private static func aggregate(
    _ entries: [AntigravityUsageEntry],
    since cutoff: Date,
    source: AntigravityUsageSource?
  ) -> AntigravityUsageSummary {
    var result = AntigravityUsageSummary()
    for entry in entries {
      guard entry.timestamp >= cutoff else { continue }
      if let source, entry.source != source { continue }
      result.calls += 1
      result.inputTokens += entry.inputTokens
      result.cacheReadTokens += entry.cacheReadTokens
      result.outputTokens += entry.outputTokens
      result.thinkingTokens += entry.thinkingTokens
      result.totalTokens += entry.totalTokens
    }
    return result
  }

  private static func pruned(_ entries: [AntigravityUsageEntry], now: Date)
    -> [AntigravityUsageEntry]
  {
    let cutoff = now.addingTimeInterval(TimeInterval(-retentionDays * 24 * 3600))
    return entries.filter { $0.timestamp >= cutoff }
  }

  private static func loadEntries(from url: URL) -> [AntigravityUsageEntry] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return (try? decoder.decode([AntigravityUsageEntry].self, from: data)) ?? []
  }

  private static func saveEntries(_ entries: [AntigravityUsageEntry], to url: URL) {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    guard let data = try? encoder.encode(entries) else { return }
    try? data.write(to: url, options: .atomic)
  }
}
