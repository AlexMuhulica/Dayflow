import XCTest

@testable import Dayflow

final class AntigravityCLIProviderTests: XCTestCase {
  func testBuildArgumentsIncludesModelConversationAndDirs() {
    let args = AntigravityCLIProvider.buildArguments(
      prompt: "Analyze screenshots",
      model: AntigravityModel.heliumMedium.rawValue,
      conversationId: "conv-123",
      additionalDirectories: ["/tmp/shots"],
      timeoutSeconds: 120
    )

    XCTAssertEqual(args[0], "-p")
    XCTAssertEqual(args[1], "Analyze screenshots")
    XCTAssertTrue(args.contains("--model"))
    XCTAssertTrue(args.contains("gemini-helium-medium"))
    XCTAssertTrue(args.contains("--output-format"))
    XCTAssertTrue(args.contains("json"))
    XCTAssertTrue(args.contains("--conversation"))
    XCTAssertTrue(args.contains("conv-123"))
    XCTAssertTrue(args.contains("--add-dir"))
    XCTAssertTrue(args.contains("/tmp/shots"))
    XCTAssertTrue(args.contains("120s"))
  }

  func testParseEnvelopeHandlesPureJSONAndLeadingNoise() {
    let raw = """
      some startup notice
      {"conversation_id":"abc-123","status":"SUCCESS","response":"{\\"ok\\":true}\\n"}
      """
    let envelope = AntigravityCLIProvider.parseEnvelope(from: raw)
    XCTAssertEqual(envelope?.conversation_id, "abc-123")
    XCTAssertEqual(envelope?.status, "SUCCESS")
    XCTAssertEqual(envelope?.response, "{\"ok\":true}\n")
  }

  func testParseTimelineCardsSupportsFencedEnvelopeAndArray() throws {
    let fenced = """
      ```json
      {
        "cards": [
          {
            "startTime": "10:00 AM",
            "endTime": "10:25 AM",
            "category": "Work",
            "subcategory": "Coding",
            "title": "Build Antigravity CLI support",
            "summary": "Implemented agy provider for Dayflow.",
            "detailedSummary": "Wired agy CLI across timeline and Flow."
          }
        ]
      }
      ```
      """
    let cards = try AntigravityCLIProvider.parseTimelineCards(from: fenced)
    XCTAssertEqual(cards.count, 1)
    XCTAssertEqual(cards[0].title, "Build Antigravity CLI support")
    XCTAssertEqual(cards[0].startTime, "10:00 AM")
    XCTAssertEqual(cards[0].endTime, "10:25 AM")
  }

  func testFlowModelMapsHeliumVariantsToFastLowModel() {
    XCTAssertEqual(AntigravityModel.heliumHigh.lightModelID, "gemini-helium-low")
    XCTAssertEqual(AntigravityModel.heliumMedium.lightModelID, "gemini-helium-low")
    XCTAssertEqual(AntigravityModel.heliumLow.lightModelID, "gemini-helium-low")
  }

  func testParseEnvelopeDecodesTokenUsage() {
    let raw = """
      {"conversation_id":"c1","status":"SUCCESS","response":"ok","duration_seconds":4.2,"usage":{"input_tokens":40000,"output_tokens":200,"thinking_tokens":120,"cache_read_tokens":34000,"total_tokens":40200}}
      """
    let env = AntigravityCLIProvider.parseEnvelope(from: raw)
    XCTAssertEqual(env?.usage?.input_tokens, 40_000)
    XCTAssertEqual(env?.usage?.cache_read_tokens, 34_000)
    XCTAssertEqual(env?.usage?.output_tokens, 200)
    XCTAssertEqual(env?.usage?.thinking_tokens, 120)
    XCTAssertEqual(env?.usage?.total_tokens, 40_200)
  }

  func testUsageStoreAggregatesWindowsBreakdownAndPersists() throws {
    let tmpDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("AgyUsageTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let fileURL = tmpDir.appendingPathComponent("usage.json")

    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let store = AntigravityUsageStore(fileURL: fileURL)

    // Entry 1: Flow, 1 hour ago
    store.record(
      AntigravityUsageEntry(
        timestamp: now.addingTimeInterval(-3600),
        source: .flow,
        model: "gemini-helium-low",
        inputTokens: 40_000,
        cacheReadTokens: 34_000,
        outputTokens: 200,
        thinkingTokens: 100,
        totalTokens: 40_200,
        durationSeconds: 8
      ))

    // Entry 2: Timeline, 10 hours ago (outside 5h window, inside 7d)
    store.record(
      AntigravityUsageEntry(
        timestamp: now.addingTimeInterval(-10 * 3600),
        source: .timeline,
        model: "gemini-helium-medium",
        inputTokens: 60_000,
        cacheReadTokens: 10_000,
        outputTokens: 1_500,
        thinkingTokens: 500,
        totalTokens: 61_500,
        durationSeconds: 18
      ))

    let last5h = store.summaryLast5Hours(now: now)
    XCTAssertEqual(last5h.calls, 1)
    XCTAssertEqual(last5h.inputTokens, 40_000)
    XCTAssertEqual(last5h.cacheHitPercentage, 46)

    let last7d = store.summaryLast7Days(now: now)
    XCTAssertEqual(last7d.calls, 2)
    XCTAssertEqual(last7d.totalTokens, 101_700)

    let breakdown = store.breakdown(since: now.addingTimeInterval(-7 * 24 * 3600))
    XCTAssertEqual(breakdown.count, 2)

    // Verify reload from disk
    let reloaded = AntigravityUsageStore(fileURL: fileURL)
    XCTAssertEqual(reloaded.entries.count, 2)
  }

  func testParseQuotaLinesExtractsGeminiRows() {
    let raw = "\r⠋ Fetching usage...\rQuota:\nGemini Models          Weekly Limit Remaining     97%   2026-12-27\nGemini Models          Five Hour Limit Remaining  65%   2026-12-20\nClaude and GPT models  Weekly Limit Remaining     100%\n"
    let lines = AntigravityUsageStore.parseQuotaLines(from: raw)
    XCTAssertEqual(lines.count, 2)
    XCTAssertTrue(lines[0].contains("97%"))
    XCTAssertTrue(lines[1].contains("65%"))
  }

  func testBuildArgumentsIncludesJSONSchemaAndExtractsStructuredOutput() throws {
    let args = AntigravityCLIProvider.buildArguments(
      prompt: "Build brief",
      model: AntigravityModel.heliumMedium.rawValue,
      jsonSchemaPath: "/tmp/schema.json",
      timeoutSeconds: 300
    )
    XCTAssertTrue(args.contains("--json-schema"))
    XCTAssertTrue(args.contains("/tmp/schema.json"))

    let raw = """
      {"conversation_id":"c2","status":"SUCCESS","response":"{\\"order\\":[\\"completed_yesterday\\"]}","structured_output":{"order":["completed_yesterday"]}}
      """
    let structuredData = try XCTUnwrap(AntigravityCLIProvider.extractStructuredOutputData(from: raw))
    let decoded = try JSONSerialization.jsonObject(with: structuredData) as? [String: Any]
    XCTAssertEqual(decoded?["order"] as? [String], ["completed_yesterday"])
  }

  func testEveryRunUsesTheSlimAgent() throws {
    let args = AntigravityCLIProvider.buildArguments(prompt: "x", model: "m")
    let flag = try XCTUnwrap(args.firstIndex(of: "--agent"))
    XCTAssertEqual(args[flag + 1], AntigravityAgentDefinition.name)

    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("AgyAgentTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try AntigravityAgentDefinition.install(in: folder, tools: [.readFile, .finish])
    let text = try String(
      contentsOf: folder.appendingPathComponent(".agents/agents/dayflow/agent.md"), encoding: .utf8)
    XCTAssertTrue(text.contains("excludeDefaultComponents: true"))
    XCTAssertTrue(text.contains("tools:\n  - read_file\n  - finish\n---"))
    XCTAssertFalse(AntigravityAgentDefinition.markdown(tools: []).contains("tools:"))
  }

  func testResumedTurnsCountOnlyTheirOwnTokens() {
    func usage(_ input: Int, _ output: Int, _ cached: Int) -> AntigravityJSONEnvelope.Usage {
      .init(
        input_tokens: input, output_tokens: output, thinking_tokens: 0, cache_read_tokens: cached,
        total_tokens: input + output)
    }
    XCTAssertEqual(
      usage(45_969, 633, 113_690).subtracting(usage(38_598, 22, 0)), usage(7_371, 611, 113_690))
  }

  func testOnlyTheChosenModeDecidesBetweenCLIAndAPIKey() throws {
    let suite = "AntigravityCLIProviderTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    GeminiTransportPreferences.saveMode(.antigravityCLI, defaults: defaults)
    XCTAssertTrue(GeminiTransportPreferences.usesAntigravityCLI(defaults: defaults))
    GeminiTransportPreferences.saveMode(.apiKey, defaults: defaults)
    XCTAssertFalse(GeminiTransportPreferences.usesAntigravityCLI(defaults: defaults))
  }

  func testLongerBatchesGetOneFramePerMinute() {
    func batch(minutes: Int) -> [Screenshot] {
      (0...(minutes * 3)).map {
        Screenshot(
          id: Int64($0), capturedAt: 1_800_000_000 + $0 * 20, filePath: "", fileSize: nil,
          idleSecondsAtCapture: nil, isDeleted: false)
      }
    }
    XCTAssertEqual(AntigravityCLIProvider.timelineFrameCount(for: batch(minutes: 6)), 15)
    XCTAssertEqual(AntigravityCLIProvider.timelineFrameCount(for: batch(minutes: 30)), 30)
    XCTAssertEqual(AntigravityCLIProvider.timelineFrameCount(for: batch(minutes: 90)), 30)
  }

  func testAntigravityRunsCannotActOnTheMac() {
    let args = AntigravityCLIProvider.buildArguments(prompt: "x", model: "m")
    XCTAssertFalse(args.contains("--dangerously-skip-permissions"))
    XCTAssertTrue(args.contains("--settings"))

    let denied = AntigravityPermissions.denyRules(home: "/Users/me")
    for rule in ["command(*)", "mcp(*)", "write_file(*)", "read_url(*)", "read_file(/Users/me)"] {
      XCTAssertTrue(denied.contains(rule), rule)
    }
  }

  func testToolCallsAreReadFromPlainText() {
    let answer = """
      ```dayflow_tool
      {"name": "fetchTimeline", "args": {"date": "2026-12-23"}}
      ```
      """
    let calls = TextToolCallProtocol.calls(in: answer)
    XCTAssertEqual(calls.map(\.name), ["fetchTimeline"])
    XCTAssertEqual(calls.first?.args["date"] as? String, "2026-12-23")
    XCTAssertTrue(TextToolCallProtocol.calls(in: "A normal answer.").isEmpty)
  }
}
