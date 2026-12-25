import XCTest

@testable import Dayflow

@MainActor
final class FlowStrictWallTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private let video = FlowStrictWall.App(bundleID: "video", name: "Video")
  private let editor = FlowStrictWall.App(bundleID: "editor", name: "Editor")

  private func makeWall() -> (FlowStrictWall, () -> Int) {
    let wall = FlowStrictWall()
    var checks = 0
    wall.onCheckNeeded = { checks += 1 }
    wall.onSwitchApps = { _, _ in }
    addTeardownBlock { @MainActor in wall.lower() }
    return (wall, { checks })
  }

  private func raise(_ wall: FlowStrictWall, at seconds: TimeInterval) {
    wall.raise(message: "Stop", goal: "Essay", app: video, now: start + seconds)
  }

  func testTheWayBackOpensOnlyAfterTheWait() {
    let (wall, _) = makeWall()
    raise(wall, at: 0)
    wall.backToWork(now: start + 3)
    XCTAssertTrue(wall.isUp)
    wall.backToWork(now: start + 5)
    XCTAssertFalse(wall.isUp)
    XCTAssertFalse(wall.isDown)
  }

  func testTheFrameStaysUntilACheckSeesWork() {
    let (wall, checks) = makeWall()
    raise(wall, at: 0)
    wall.backToWork(now: start + 5)
    wall.tick(now: start + 10)
    XCTAssertEqual(checks(), 0)
    wall.tick(now: start + 20)
    wall.tick(now: start + 21)
    XCTAssertEqual(checks(), 1)
    wall.tick(now: start + 50)
    XCTAssertEqual(checks(), 2)
    XCTAssertFalse(wall.isDown)
    XCTAssertTrue(wall.sawWork(app: editor))
    XCTAssertTrue(wall.isDown)
    XCTAssertFalse(wall.sawWork(app: editor))
  }

  func testDriftingAgainWaitsLongerUntilItWasQuietForAWhile() {
    let (wall, _) = makeWall()
    var holds: [Int] = []
    var now: TimeInterval = 0
    for _ in 0..<5 {
      raise(wall, at: now)
      guard case .up(let drift) = wall.stage else { return XCTFail("The wall is not up") }
      holds.append(drift.holdSeconds)
      wall.backToWork(now: start + now + 60)
      now += 90
    }
    XCTAssertEqual(holds, [5, 15, 30, 60, 60])
    wall.sawWork(app: editor)
    raise(wall, at: now + 16 * 60)
    guard case .up(let drift) = wall.stage else { return XCTFail("The wall is not up") }
    XCTAssertEqual(drift.round, 1)
  }

  func testAFalseAlarmOpensAtOnceAndDoesNotCount() {
    let (wall, _) = makeWall()
    raise(wall, at: 0)
    wall.wasWork()
    XCTAssertTrue(wall.isDown)
    raise(wall, at: 60)
    guard case .up(let drift) = wall.stage else { return XCTFail("The wall is not up") }
    XCTAssertEqual(drift.round, 1)
  }

  func testTheFrameGivesUpWhenNoCheckAnswers() {
    let (wall, _) = makeWall()
    raise(wall, at: 0)
    wall.backToWork(now: start + 5)
    wall.tick(now: start + 5 + FlowStrictWall.provingLimit)
    XCTAssertTrue(wall.isDown)
  }

  func testGoingBackSwitchesFromTheDistractionToTheLastWork() {
    let (wall, _) = makeWall()
    var switched: [String?] = []
    wall.onSwitchApps = { switched = [$0?.bundleID, $1?.bundleID] }
    wall.sawWork(app: editor)
    raise(wall, at: 0)
    wall.backToWork(now: start + 5)
    XCTAssertEqual(switched, ["video", "editor"])
  }

  func testAPreviewLeavesNoTrace() {
    let (wall, checks) = makeWall()
    wall.raise(message: "Stop", goal: nil, app: nil, isPreview: true, now: start)
    wall.backToWork(now: start + 5)
    XCTAssertTrue(wall.isDown)
    XCTAssertEqual(checks(), 0)
    raise(wall, at: 60)
    guard case .up(let drift) = wall.stage else { return XCTFail("The wall is not up") }
    XCTAssertEqual(drift.round, 1)
  }
}
