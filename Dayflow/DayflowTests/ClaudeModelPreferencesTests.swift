import XCTest

@testable import Dayflow

final class ClaudeModelPreferencesTests: XCTestCase {
  private var defaults: UserDefaults!
  private let suite = "ClaudeModelPreferencesTests"

  override func setUp() {
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suite)
  }

  func testDefaultsNeverUseTheMostExpensiveModel() {
    for feature in ClaudeFeature.allCases {
      let choice = ClaudeModelPreferences.choice(for: feature, in: defaults)
      XCTAssertEqual(choice, feature.defaultChoice)
      XCTAssertNotEqual(choice.model, .opus)
      XCTAssertNotEqual(choice.effort, .high)
    }
  }

  func testWhatRunsAllDayUsesHaiku() {
    XCTAssertEqual(ClaudeFeature.timeline.defaultChoice.model, .haiku)
    XCTAssertEqual(ClaudeFeature.flow.defaultChoice.model, .haiku)
  }

  func testAChoiceOnlyChangesItsOwnFeature() {
    let choice = ClaudeModelChoice(model: .opus, effort: .high)
    ClaudeModelPreferences.set(choice, for: .chat, in: defaults)
    XCTAssertEqual(ClaudeModelPreferences.choice(for: .chat, in: defaults), choice)
    XCTAssertEqual(
      ClaudeModelPreferences.choice(for: .dailyRecap, in: defaults),
      ClaudeFeature.dailyRecap.defaultChoice)
  }

  func testGoingBackToTheDefaultStoresNothing() {
    ClaudeModelPreferences.set(
      ClaudeModelChoice(model: .opus, effort: .low), for: .chat, in: defaults)
    XCTAssertNotNil(defaults.data(forKey: ClaudeModelPreferences.storageKey))
    ClaudeModelPreferences.set(ClaudeFeature.chat.defaultChoice, for: .chat, in: defaults)
    XCTAssertNil(defaults.data(forKey: ClaudeModelPreferences.storageKey))
  }

  func testAnUnknownModelFallsBackWithoutLosingTheOthers() {
    let json =
      #"{"chat":{"model":"tomorrow","effort":"low"},"flow":{"model":"sonnet","effort":"low"}}"#
    defaults.set(Data(json.utf8), forKey: ClaudeModelPreferences.storageKey)
    XCTAssertEqual(
      ClaudeModelPreferences.choice(for: .chat, in: defaults), ClaudeFeature.chat.defaultChoice)
    XCTAssertEqual(
      ClaudeModelPreferences.choice(for: .flow, in: defaults),
      ClaudeModelChoice(model: .sonnet, effort: .low))
  }

  func testOldRecapsKeepTheirModelName() {
    func label(_ model: String?) -> String {
      var metadata = DailyStandupGenerationMetadata(provider: .claude)
      metadata.modelOrTool = model
      return metadata.displayLabel
    }
    XCTAssertEqual(label("opus"), "Claude Opus")
    XCTAssertEqual(label(nil), "Claude Opus")
    XCTAssertEqual(label("sonnet"), "Claude Sonnet")
  }
}
