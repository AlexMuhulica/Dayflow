//
//  TaskTracking.swift
//  Dayflow
//
//  Which recorded activity belongs to which task. The model only names the entries; how long they
//  were is read from the timeline.
//

import Foundation

/// The part of the record that nobody looked at yet.
struct TaskActivity: Sendable {
  struct Card: Equatable, Sendable {
    /// yyyy-MM-dd
    var day: String
    /// Only the time that wasn't counted before.
    var minutes: Int
    /// What the prompt shows of it, to check quotes against.
    var text = ""
  }

  var text = ""
  /// By the card's id, the number the text shows in brackets.
  var cards: [Int64: Card] = [:]
  /// The end of the last entry. The next look starts here.
  var end: Date?

  var minutes: Int { cards.values.reduce(0) { $0 + $1.minutes } }

  private static let summaryLength = 600
  /// After a long break the older entries are left out.
  private static let maxCards = 40

  /// - Parameter date: The end of what was looked at before. Nil starts with yesterday.
  static func since(_ date: Date?, now: Date = Date()) async -> TaskActivity {
    await Task.detached(priority: .utility) {
      let yesterday = now.getDayInfoFor4AMBoundary().startOfDay.addingTimeInterval(-86_400)
      let start = max(date ?? yesterday, yesterday)
      let idle = Set(
        CategoryPersistence.loadPersistedCategories().filter(\.isIdle).map { $0.name.lowercased() })
      let cards = StorageManager.shared.fetchTimelineCardsByTimeRange(from: start, to: now)
        .filter { !(idle.union(["idle", "system"]).contains($0.category.lowercased())) }
      return TaskActivity(cards: cards, after: date)
    }.value
  }

  init(text: String = "", cards: [Int64: Card] = [:], end: Date? = nil) {
    self.text = text
    self.cards = cards
    self.end = end
  }

  init(cards list: [TimelineCard], after date: Date?) {
    var lines: [String] = []
    for card in list.suffix(Self.maxCards) {
      guard let id = card.recordId, let start = card.startTs, let end = card.endTs else { continue }
      // The timeline rewrites its last entries as it goes on; what was counted stays counted.
      let first = max(start, date.map { Int($0.timeIntervalSince1970) } ?? start)
      guard end - first >= 120 else { continue }
      let summary = card.summary.replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.summaryLength)
      let content = "\(card.title) — \(summary)"
      if lines.isEmpty || cards.values.allSatisfy({ $0.day != card.day }) {
        lines.append("## \(card.day)")
      }
      lines.append(
        "[\(id)] \(card.startTimestamp)–\(card.endTimestamp) · \(card.category) · \(content)")
      cards[id] = Card(day: card.day, minutes: (end - first) / 60, text: content)
      self.end = max(self.end ?? .distantPast, Date(timeIntervalSince1970: TimeInterval(end)))
    }
    text = lines.joined(separator: "\n")
  }

  /// Whether these words really are in the entry. Words left out with "…" are fine.
  func proves(_ quote: String, in card: Int64) -> Bool {
    guard let text = cards[card].map({ Self.plain($0.text) }) else { return false }
    let parts = quote.replacingOccurrences(of: "...", with: "…").split(separator: "…")
      .map { Self.plain(String($0)) }.filter { !$0.isEmpty }
    guard parts.reduce(0, { $0 + $1.split(separator: " ").count }) >= 2 else { return false }
    return parts.allSatisfy(text.contains)
  }

  private static func plain(_ text: String) -> String { SmartTask.fingerprint(text) }
}

/// "Is this done?", asked once per day of work.
struct TaskDoneQuestion: Codable, Equatable, Sendable {
  var evidence: String
  /// The last day of work it is about (yyyy-MM-dd).
  var day: String
  /// The user said "not yet".
  var isAnswered = false
}

// MARK: - Time

extension SmartTask {
  /// Flow time, plus what the timeline shows beyond it. Both see the same hour of a Flow session,
  /// so it counts once.
  var workedMinutes: Int {
    let beyondFlow = seenMinutes.reduce(0) { total, entry in
      total + max(0, entry.value - (flowSeconds[entry.key] ?? 0) / 60)
    }
    return trackedSeconds / 60 + beyondFlow
  }

  /// The question to show, if there is one.
  var openDoneQuestion: TaskDoneQuestion? {
    status == .open ? doneQuestion.flatMap { $0.isAnswered ? nil : $0 } : nil
  }
}
