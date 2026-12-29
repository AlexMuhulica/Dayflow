//
//  LLMCallArchive.swift
//  Dayflow
//
//  Every AI call is logged with its whole text, for looking into problems. That text describes
//  what the user did, and over months it becomes most of the database, so it goes after two weeks.
//  When the call was, how long it took, and whether it worked stays.
//

import Foundation
import GRDB

enum LLMCallArchive {
  static let keptDays = 14

  private static let batchSize = 200
  /// Rewriting the file takes a moment, so it has to be worth it.
  private static let leastFreeShare = 0.3
  private static let leastFreeBytes = 20_000_000

  /// Removes the texts of old calls in small steps, so other writes get their turn.
  /// - Returns: How many calls lost their text.
  @discardableResult
  static func removeOldTexts(in database: some DatabaseWriter, now: Date = Date()) throws -> Int {
    let limit = now.addingTimeInterval(-Double(keptDays) * 86_400)
    var total = 0
    while true {
      let count = try database.write { db in
        try db.execute(
          sql: """
                UPDATE llm_calls
                SET request_body = NULL, response_body = NULL, request_headers = NULL,
                    response_headers = NULL
                WHERE id IN (
                  SELECT id FROM llm_calls
                  WHERE datetime(created_at) < datetime(?, 'unixepoch')
                    AND (request_body IS NOT NULL OR response_body IS NOT NULL
                      OR request_headers IS NOT NULL OR response_headers IS NOT NULL)
                  LIMIT ?
                )
            """, arguments: [limit.timeIntervalSince1970, batchSize])
        return db.changesCount
      }
      guard count > 0 else { return total }
      total += count
    }
  }

  /// Gives free space inside the file back to the disk when there is a lot of it.
  @discardableResult
  static func compactIfWorthIt(_ database: some DatabaseWriter) throws -> Bool {
    let (free, pages, size) = try database.read { db in
      (
        try Int.fetchOne(db, sql: "PRAGMA freelist_count") ?? 0,
        try Int.fetchOne(db, sql: "PRAGMA page_count") ?? 0,
        try Int.fetchOne(db, sql: "PRAGMA page_size") ?? 0
      )
    }
    guard pages > 0, free * size >= leastFreeBytes,
      Double(free) / Double(pages) >= leastFreeShare
    else { return false }
    try database.vacuum()
    return true
  }
}
