import SwiftUI
import XCTest

@testable import Dayflow

@MainActor
final class DayflowDesignTests: XCTestCase {
  private let suite = "DayflowDesignTests"
  private var defaults: UserDefaults!

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
    defaults.set(true, forKey: "didOnboard")
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
    // A store writes the flag that shapes and fonts read; put the app's own choice back.
    _ = DayflowDesignStore()
  }

  func testGlassIsTheDefaultAfterOnboarding() {
    XCTAssertEqual(DayflowDesign.stored(in: defaults), .glass)
  }

  func testOnboardingStaysClassic() {
    defaults.set(false, forKey: "didOnboard")
    defaults.set(DayflowDesign.glass.rawValue, forKey: DayflowDesign.storageKey)
    XCTAssertEqual(DayflowDesign.stored(in: defaults), .classic)
  }

  func testSelectingADesignIsRememberedAndReachesShapesAndFonts() {
    let store = DayflowDesignStore(defaults: defaults)
    store.select(.classic)
    XCTAssertFalse(DayflowDesignStore.isGlass)
    XCTAssertEqual(RoundedRectangle(cornerRadius: 8).cornerSize.width, 8)
    XCTAssertEqual(DayflowDesign.stored(in: defaults), .classic)

    store.select(.glass)
    XCTAssertTrue(DayflowDesignStore.isGlass)
    XCTAssertGreaterThan(RoundedRectangle(cornerRadius: 8).cornerSize.width, 8)
    XCTAssertEqual(DayflowDesign.stored(in: defaults), .glass)
  }

  func testTheClassicLookKeepsItsCornersAndFonts() {
    let store = DayflowDesignStore(defaults: defaults)
    store.select(.classic)
    for radius: CGFloat in [0, 2, 4, 8, 14, 24, 200] {
      XCTAssertEqual(DayflowCorner.radius(radius), radius)
      XCTAssertEqual(DayflowCorner.card(radius), radius)
    }
    XCTAssertEqual(
      Font.dayflow("Figtree", size: 13), Font.custom("Figtree", size: 13, relativeTo: .body))
  }

  func testGlassSetsEverythingInTheSystemFont() {
    let store = DayflowDesignStore(defaults: defaults)
    store.select(.glass)
    XCTAssertEqual(
      Font.dayflow("Figtree-Medium", size: 14), Font.system(size: 13, weight: .medium))
    XCTAssertEqual(
      Font.dayflow("InstrumentSerif-Regular", size: 26), Font.system(size: 17, weight: .bold))
  }

  func testTypeSizesStayInOrder() {
    let sizes = stride(from: CGFloat(8), through: 60, by: 0.5)
    let text = sizes.map(DayflowType.text)
    XCTAssertEqual(text, text.sorted())
    let titles = sizes.map(DayflowType.title)
    XCTAssertEqual(titles, titles.sorted())
  }

  func testOnlyTheClassicLookKeepsTheSystemBlue() {
    let store = DayflowDesignStore(defaults: defaults)
    store.select(.glass)
    XCTAssertNil(store.tint)
    store.select(.classic)
    // An accent color picked in System Settings wins in both looks.
    defaults.set(5, forKey: "AppleAccentColor")
    XCTAssertNil(store.tint)
  }

  func testACategoryCountsTowardsOneGoalOrNone() {
    let work = TimelineCategory(name: "Work", colorHex: "#111111", order: 0)
    let videos = TimelineCategory(name: "Videos", colorHex: "#222222", order: 1)
    var plan = DayGoalPlan(
      day: "2026-12-25", focusTargetMinutes: 60, distractionLimitMinutes: 30,
      // The same category from before it was deleted and added again.
      focusCategories: [
        DayGoalCategorySnapshot(categoryID: "old", name: " work", colorHex: "#111111", sortOrder: 0)
      ],
      distractionCategories: [], isSkipped: false, createdAt: 0, updatedAt: 0)

    plan = GlassDayGoalSheet.plan(plan, assigning: videos, to: .focus)
    XCTAssertEqual(plan.focusCategories.map(\.name), [" work", "Videos"])

    plan = GlassDayGoalSheet.plan(plan, assigning: work, to: .distraction)
    XCTAssertEqual(plan.focusCategories.map(\.name), ["Videos"])
    XCTAssertEqual(plan.focusCategories.map(\.sortOrder), [0])
    XCTAssertEqual(plan.distractionCategories.map(\.name), ["Work"])

    plan = GlassDayGoalSheet.plan(plan, assigning: work, to: nil)
    XCTAssertTrue(plan.distractionCategories.isEmpty)
  }

  func testBiggerCornersStayBigger() {
    let radii = stride(from: CGFloat(1), through: 28, by: 1).map {
      DayflowCorner.radius($0, isGlass: true)
    }
    XCTAssertEqual(radii, radii.sorted())
    // Capsules are written as very large radii.
    XCTAssertEqual(DayflowCorner.radius(200, isGlass: true), 200)
  }

  func testGlassPalettesKeepTheirAppearance() {
    XCTAssertTrue(DayflowTheme.glassDark.isDark)
    XCTAssertFalse(DayflowTheme.glassLight.isDark)
    XCTAssertTrue(DayflowTheme.glassLight.isGlass && DayflowTheme.glassDark.isGlass)
    XCTAssertFalse(DayflowTheme.light.isGlass || DayflowTheme.dark.isGlass)
  }
}
