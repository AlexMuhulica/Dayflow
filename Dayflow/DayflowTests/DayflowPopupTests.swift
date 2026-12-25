import XCTest

@testable import Dayflow

final class DayflowPopupTests: XCTestCase {
  private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
  private let size = CGSize(width: 200, height: 300)

  private func frame(_ control: CGRect, _ edge: DayflowPopupEdge) -> CGRect {
    DayflowPopupPlacement.frame(size: size, control: control, screen: screen, edge: edge, gap: 6)
  }

  func testOpensUnderTheControlOrAboveItAtTheBottomOfTheScreen() {
    let high = frame(CGRect(x: 100, y: 600, width: 80, height: 28), .bottom)
    XCTAssertEqual(high, CGRect(x: 100, y: 294, width: 200, height: 300))

    let low = frame(CGRect(x: 100, y: 100, width: 80, height: 28), .bottom)
    XCTAssertEqual(low.minY, 134)
  }

  func testOpensNextToACardAndSwitchesSidesAtTheScreenEdge() {
    let left = frame(CGRect(x: 100, y: 500, width: 180, height: 100), .trailing)
    XCTAssertEqual(left.minX, 286)
    XCTAssertEqual(left.maxY, 600)

    let right = frame(CGRect(x: 800, y: 500, width: 180, height: 100), .trailing)
    XCTAssertEqual(right.maxX, 794)
  }

  func testStaysOnTheScreen() {
    let corner = frame(CGRect(x: 950, y: 600, width: 40, height: 28), .bottom)
    XCTAssertEqual(corner.maxX, screen.maxX)

    let bottom = frame(CGRect(x: 100, y: 20, width: 180, height: 60), .trailing)
    XCTAssertEqual(bottom.minY, screen.minY)

    let tall = DayflowPopupPlacement.frame(
      size: CGSize(width: 200, height: 900), control: CGRect(x: 0, y: 400, width: 10, height: 10),
      screen: screen, edge: .bottom, gap: 6)
    XCTAssertEqual(tall.maxY, screen.maxY)
  }
}
