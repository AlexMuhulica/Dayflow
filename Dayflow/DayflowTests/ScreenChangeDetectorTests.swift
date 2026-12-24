import CoreGraphics
import XCTest

@testable import Dayflow

final class ScreenChangeDetectorTests: XCTestCase {
  /// A gray screen with dark boxes drawn in top-left coordinates.
  private func screen(width: Int = 1280, height: Int = 800, _ boxes: [CGRect] = []) -> CGImage {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(gray: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(gray: 0.1, alpha: 1)
    for box in boxes {
      context.fill(
        CGRect(
          x: box.minX, y: CGFloat(height) - box.maxY, width: box.width, height: box.height))
    }
    return context.makeImage()!
  }

  func testRepeatedScreensAreUnchangedAndNewContentIsNot() {
    var detector = ScreenChangeDetector()
    XCTAssertFalse(detector.isUnchanged(screen()))
    XCTAssertTrue(detector.isUnchanged(screen()))
    let line = CGRect(x: 100, y: 400, width: 300, height: 14)
    XCTAssertFalse(detector.isUnchanged(screen([line])), "one new line of text")
    XCTAssertTrue(detector.isUnchanged(screen([line])))
    XCTAssertFalse(detector.isUnchanged(screen()), "the line is gone again")
  }

  func testMenuBarClockAndCursorAreIgnored() {
    var detector = ScreenChangeDetector()
    XCTAssertFalse(detector.isUnchanged(screen()))
    XCTAssertTrue(
      detector.isUnchanged(
        screen([
          CGRect(x: 1180, y: 6, width: 80, height: 16), CGRect(x: 500, y: 500, width: 2, height: 18),
        ])))
  }

  func testSlowChangesAddUp() {
    var detector = ScreenChangeDetector()
    XCTAssertFalse(detector.isUnchanged(screen()))
    let results = (1...6).map { step in
      detector.isUnchanged(
        screen([CGRect(x: 96, y: 416, width: CGFloat(step * 16), height: 24)]))
    }
    XCTAssertTrue(results.contains(false))
  }

  func testAnotherDisplayCountsAsAChange() {
    var detector = ScreenChangeDetector()
    XCTAssertFalse(detector.isUnchanged(screen()))
    XCTAssertFalse(detector.isUnchanged(screen(width: 1920, height: 1080)))
  }

  func testFrameLabelsNameTheUnchangedStretch() {
    let formatter = DateFormatter()
    formatter.dateFormat = "h:mm a"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    let url = URL(fileURLWithPath: "/tmp/a.jpg")
    let still = OneStepTimelineFrames.Frame(
      capturedAt: 9 * 3600, url: url, unchangedThrough: 9 * 3600 + 240)
    XCTAssertEqual(still.label(formatter), "9:00 AM, unchanged through 9:04 AM")

    let frames = OneStepTimelineFrames(
      directory: url, frames: [still], sampledAt: stride(from: 0, through: 240, by: 60).map { 9 * 3600 + $0 })
    XCTAssertEqual(frames.windowEnd - frames.windowStart, 300)
    XCTAssertTrue(frames.isOneFramePerMinute)
    XCTAssertFalse(frames.unchangedNote.isEmpty)
  }
}
