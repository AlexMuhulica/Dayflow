import SwiftUI
import XCTest

@testable import Dayflow

/// The week view leaves out a card that is equal to the one already shown, so everything a card
/// shows has to count.
@MainActor
final class WeekTimelineCardTests: XCTestCase {
  func testCardWithTheSameContentIsEqual() {
    XCTAssertEqual(card(), card())
  }

  func testEveryVisibleChangeCounts() {
    XCTAssertNotEqual(card(), card(title: "Other"))
    XCTAssertNotEqual(card(), card(effectiveHeight: 90))
    XCTAssertNotEqual(card(), card(accent: .blue))
    XCTAssertNotEqual(card(), card(isSelected: true))
    XCTAssertNotEqual(card(), card(isHovered: true))
    XCTAssertNotEqual(card(), card(showsIcons: false))
    XCTAssertNotEqual(card(), card(host: "example.org"))
    XCTAssertNotEqual(card(), card(statusLine: "Retrying"))
    XCTAssertNotEqual(card(), card(waitingTitle: "Waiting"))
    XCTAssertNotEqual(card(), card(isRetryActive: true))
  }

  private func card(
    title: String = "Writing", effectiveHeight: CGFloat = 40, accent: Color = .red,
    isSelected: Bool = false, isHovered: Bool = false, showsIcons: Bool = true,
    host: String? = nil, statusLine: String? = nil, waitingTitle: String? = nil,
    isRetryActive: Bool = false
  ) -> WeekTimelineActivityCard {
    WeekTimelineActivityCard(
      cardId: "1", title: title, hoverTimeLabel: "9:00 - 9:30", height: 40,
      effectiveHeight: effectiveHeight, durationMinutes: 30,
      palette: WeekTimelineCardPalette(accent: accent, fill: .white, border: .gray, title: .black),
      isSelected: isSelected, isHovered: isHovered, showTimelineAppIcons: showsIcons,
      faviconPrimaryRaw: nil, faviconSecondaryRaw: nil, faviconPrimaryHost: host,
      faviconSecondaryHost: nil, statusLine: statusLine, failureCount: 0,
      waitingTitle: waitingTitle, isRetryActive: isRetryActive, onHoverChanged: { _ in },
      onTap: {})
  }
}
