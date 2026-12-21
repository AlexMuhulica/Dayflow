import XCTest

@testable import Dayflow

final class GeminiFlowCheckTests: XCTestCase {
  func testRequestBodyMapsHistoryRolesAndInlineScreenshot() {
    let provider = GeminiDirectProvider(apiKey: "test-key")
    let body = provider.flowCheckRequestBody(
      briefing: "Watch the user's focus.",
      history: [
        (role: "user", content: "Check 1"),
        (role: "assistant", content: "{\"status\":\"on_task\",\"action\":\"none\"}"),
      ],
      message: "Check 2",
      imageBase64: "abc123",
      includeThinkingConfig: true
    )

    let systemInstruction = body["systemInstruction"] as? [String: Any]
    let systemParts = systemInstruction?["parts"] as? [[String: Any]]
    XCTAssertEqual(systemParts?.first?["text"] as? String, "Watch the user's focus.")

    let contents = body["contents"] as? [[String: Any]]
    XCTAssertEqual(contents?.count, 3)
    XCTAssertEqual(contents?[0]["role"] as? String, "user")
    XCTAssertEqual(contents?[1]["role"] as? String, "model")
    XCTAssertEqual(contents?[2]["role"] as? String, "user")

    let currentParts = contents?[2]["parts"] as? [[String: Any]]
    XCTAssertEqual(currentParts?.count, 2)
    let inlineData = currentParts?[0]["inlineData"] as? [String: String]
    XCTAssertEqual(inlineData?["mimeType"], "image/jpeg")
    XCTAssertEqual(inlineData?["data"], "abc123")
    XCTAssertEqual(currentParts?[1]["text"] as? String, "Check 2")

    let generationConfig = body["generationConfig"] as? [String: Any]
    XCTAssertEqual(generationConfig?["maxOutputTokens"] as? Int, 8192)
    XCTAssertNil(generationConfig?["responseMimeType"])
    let thinkingConfig = generationConfig?["thinkingConfig"] as? [String: String]
    XCTAssertEqual(thinkingConfig?["thinkingLevel"], "low")
  }

  func testRequestBodyOmitsOptionalFieldsWhenRequested() {
    let provider = GeminiDirectProvider(apiKey: "test-key")
    let body = provider.flowCheckRequestBody(
      briefing: "   ",
      history: [],
      message: "Check",
      imageBase64: nil,
      includeThinkingConfig: false
    )

    XCTAssertNil(body["systemInstruction"])
    let contents = body["contents"] as? [[String: Any]]
    let parts = contents?.first?["parts"] as? [[String: Any]]
    XCTAssertEqual(parts?.count, 1)
    XCTAssertEqual(parts?.first?["text"] as? String, "Check")

    let generationConfig = body["generationConfig"] as? [String: Any]
    XCTAssertNil(generationConfig?["thinkingConfig"])
  }

  func testExtractFlowReplyTextSkipsThoughtPartsAndJoinsText() {
    let json: [String: Any] = [
      "candidates": [
        [
          "content": [
            "parts": [
              ["thought": true, "text": "internal reasoning"],
              ["text": "{\"status\":\"off_task\","],
              ["text": "\"action\":\"none\"}"],
            ]
          ]
        ]
      ]
    ]

    XCTAssertEqual(
      GeminiDirectProvider.extractFlowReplyText(from: json),
      "{\"status\":\"off_task\",\"action\":\"none\"}"
    )
  }

  func testExtractFlowReplyTextReturnsNilWhenOnlyThoughtsOrEmpty() {
    let onlyThoughts: [String: Any] = [
      "candidates": [
        [
          "content": [
            "parts": [
              ["thought": true, "text": "internal reasoning"]
            ]
          ]
        ]
      ]
    ]

    XCTAssertNil(GeminiDirectProvider.extractFlowReplyText(from: onlyThoughts))
    XCTAssertNil(GeminiDirectProvider.extractFlowReplyText(from: [:]))
  }
}
