import GRDB
import XCTest

@testable import Dayflow

final class LLMCallArchiveTests: XCTestCase {
  func testOnlyTheTextsOfOldCallsGo() throws {
    let queue = try DatabaseQueue()
    let text = String(repeating: "x", count: 100_000)
    try queue.write { db in
      try db.execute(
        sql: """
              CREATE TABLE llm_calls (id INTEGER PRIMARY KEY, created_at DATETIME, status TEXT,
                request_headers TEXT, request_body TEXT, response_headers TEXT, response_body TEXT)
          """)
      for (index, date) in (0..<450).map({
        ($0, $0 < 400 ? "2027-01-01 10:00:00" : "2027-01-18 10:00:00")
      }) {
        try db.execute(
          sql: "INSERT INTO llm_calls VALUES (?, ?, 'success', NULL, ?, NULL, 'answer')",
          arguments: [index, date, text])
      }
    }
    let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-20T12:00:00Z"))
    XCTAssertEqual(try LLMCallArchive.removeOldTexts(in: queue, now: now), 400)
    XCTAssertEqual(try LLMCallArchive.removeOldTexts(in: queue, now: now), 0)
    let (rows, texts) = try queue.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM llm_calls WHERE status = 'success'"),
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM llm_calls WHERE request_body IS NOT NULL")
      )
    }
    XCTAssertEqual(rows, 450)
    XCTAssertEqual(texts, 50)
    XCTAssertTrue(try LLMCallArchive.compactIfWorthIt(queue))
    XCTAssertFalse(try LLMCallArchive.compactIfWorthIt(queue))
  }
}
