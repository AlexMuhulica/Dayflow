//
//  AntigravityCLIProvider.swift
//  Dayflow
//
//  Runs Gemini workloads (Timeline cards, Flow screen watching, Dashboard Chat,
//  and Daily Recaps) through the official Google Antigravity CLI (`agy -p`) so
//  users with an Antigravity / Google AI subscription can use models like
//  Gemini 4 Helium without hitting Gemini API key rate limits.
//

import Foundation
import os

// MARK: - Preferences

enum GeminiTransportMode: String, Codable, CaseIterable {
  case antigravityCLI = "antigravity_cli"
  case apiKey = "api_key"

  var displayName: String {
    switch self {
    case .antigravityCLI: return "Antigravity CLI (Subscription)"
    case .apiKey: return "Gemini API Key"
    }
  }
}

enum AntigravityModel: String, Codable, CaseIterable {
  case heliumHigh = "gemini-helium-high"
  case heliumMedium = "gemini-helium-medium"
  case heliumLow = "gemini-helium-low"
  case neonMedium = "gemini-4-neon-medium"
  case neonHigh = "gemini-4-neon-high"
  case carbonMedium = "gemini-4-carbon-medium"
  case hydrogenMedium = "gemini-4-hydrogen-medium"

  var displayName: String {
    switch self {
    case .heliumHigh: return "Gemini 4 Helium (High)"
    case .heliumMedium: return "Gemini 4 Helium (Medium)"
    case .heliumLow: return "Gemini 4 Helium (Low)"
    case .neonMedium: return "Gemini 4 Neon (Medium)"
    case .neonHigh: return "Gemini 4 Neon (High)"
    case .carbonMedium: return "Gemini 4 Carbon (Medium)"
    case .hydrogenMedium: return "Gemini 4 Hydrogen (Medium)"
    }
  }

  var shortLabel: String {
    switch self {
    case .heliumHigh: return "4 Helium (High)"
    case .heliumMedium: return "4 Helium (Medium)"
    case .heliumLow: return "4 Helium (Low)"
    case .neonMedium: return "4 Neon (Medium)"
    case .neonHigh: return "4 Neon (High)"
    case .carbonMedium: return "4 Carbon (Medium)"
    case .hydrogenMedium: return "4 Hydrogen (Medium)"
    }
  }

  /// The same model with little thinking, for the frequent calls: Flow checks and timeline
  /// batches. In side-by-side runs the timeline cards were as detailed as with medium.
  var lightModelID: String {
    switch self {
    case .heliumHigh, .heliumMedium, .heliumLow:
      return AntigravityModel.heliumLow.rawValue
    case .neonHigh, .neonMedium:
      return "gemini-4-neon-low"
    case .carbonMedium:
      return "gemini-4-carbon-low"
    case .hydrogenMedium:
      return "gemini-4-hydrogen-low"
    }
  }
}

enum GeminiTransportPreferences {
  static let modeKey = "geminiTransportMode_v1"
  static let modelKey = "antigravitySelectedModel_v1"

  static func loadMode(defaults: UserDefaults = .standard) -> GeminiTransportMode {
    if let raw = defaults.string(forKey: modeKey),
      let mode = GeminiTransportMode(rawValue: raw)
    {
      return mode
    }
    return AntigravityCLIProvider.isInstalled() ? .antigravityCLI : .apiKey
  }

  static func saveMode(_ mode: GeminiTransportMode, defaults: UserDefaults = .standard) {
    defaults.set(mode.rawValue, forKey: modeKey)
  }

  static func loadModel(defaults: UserDefaults = .standard) -> AntigravityModel {
    if let raw = defaults.string(forKey: modelKey),
      let model = AntigravityModel(rawValue: raw)
    {
      return model
    }
    return .heliumMedium
  }

  static func saveModel(_ model: AntigravityModel, defaults: UserDefaults = .standard) {
    defaults.set(model.rawValue, forKey: modelKey)
  }

  /// True when Gemini should run via the Antigravity CLI instead of an API key. A missing `agy`
  /// surfaces as an error: falling back would spend the API key the user opted out of.
  static func usesAntigravityCLI(defaults: UserDefaults = .standard) -> Bool {
    loadMode(defaults: defaults) == .antigravityCLI
  }
}

// MARK: - Process Result & Envelope

struct AntigravityRunResult: Sendable {
  let conversationId: String?
  let response: String
  let structuredOutputData: Data?
  let rawStdout: String
  let stderr: String
  let exitCode: Int32
  let startedAt: Date
  let finishedAt: Date
  let usage: AntigravityJSONEnvelope.Usage?
  let durationSeconds: Double?
}

struct AntigravityJSONEnvelope: Decodable, Sendable {
  struct Usage: Decodable, Sendable, Equatable {
    let input_tokens: Int?
    let output_tokens: Int?
    let thinking_tokens: Int?
    let cache_read_tokens: Int?
    let total_tokens: Int?

    func subtracting(_ earlier: Usage) -> Usage {
      func rest(_ field: KeyPath<Usage, Int?>) -> Int? {
        self[keyPath: field].map { max(0, $0 - (earlier[keyPath: field] ?? 0)) }
      }
      return Usage(
        input_tokens: rest(\.input_tokens), output_tokens: rest(\.output_tokens),
        thinking_tokens: rest(\.thinking_tokens), cache_read_tokens: rest(\.cache_read_tokens),
        total_tokens: rest(\.total_tokens))
    }
  }

  let conversation_id: String?
  let status: String?
  let response: String?
  let error: String?
  let duration_seconds: Double?
  let usage: Usage?
}

// MARK: - Provider

final class AntigravityCLIProvider: TimelineOutputSupporting, @unchecked Sendable {
  static let shared = AntigravityCLIProvider()

  private static let executableLock = NSLock()
  private static var cachedExecutablePath: String?
  private static var hasCheckedExecutable = false

  private static let timelineFrameMaxHeight = 1080
  private static let timelineMaxAttempts = 3

  /// Resolves the `agy` CLI binary path across standard macOS user/Homebrew locations and login shell.
  static func executablePath(refresh: Bool = false) -> String? {
    executableLock.lock()
    let cached = cachedExecutablePath
    let hasChecked = hasCheckedExecutable
    executableLock.unlock()
    if let cached, !refresh { return cached }

    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser.path
    let candidates = [
      "\(home)/.local/bin/agy",
      "/opt/homebrew/bin/agy",
      "/usr/local/bin/agy",
      "\(home)/.antigravity/bin/agy",
    ]

    var resolved = candidates.first(where: { fm.isExecutableFile(atPath: $0) })
    // `agy` replaces its own binary when it updates, so a miss is looked up again each time. Only
    // the slow login-shell lookup is limited to once.
    if resolved == nil, refresh || !hasChecked {
      let shell = LoginShellRunner.run("command -v agy", timeout: 5)
      let path = shell.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
      if shell.exitCode == 0, !path.isEmpty, fm.isExecutableFile(atPath: path) {
        resolved = path
      }
    }

    executableLock.lock()
    cachedExecutablePath = resolved
    hasCheckedExecutable = true
    executableLock.unlock()
    return resolved
  }

  static func isInstalled(refresh: Bool = false) -> Bool {
    executablePath(refresh: refresh) != nil
  }

  /// Builds CLI arguments for a single non-interactive `agy` turn.
  static func buildArguments(
    prompt: String,
    model: String,
    conversationId: String? = nil,
    additionalDirectories: [String] = [],
    jsonSchemaPath: String? = nil,
    timeoutSeconds: TimeInterval = 180
  ) -> [String] {
    var args: [String] = [
      "-p", prompt,
      "--model", model,
      "--output-format", "json",
      "--disable-slash-commands",
      "--agent", AntigravityAgentDefinition.name,
      "--settings", AntigravityPermissions.settingsJSON(),
      "--print-timeout", "\(max(10, Int(timeoutSeconds.rounded())))s",
    ]
    if let jsonSchemaPath, !jsonSchemaPath.isEmpty {
      args.append(contentsOf: ["--json-schema", jsonSchemaPath])
    }
    if let conversationId, !conversationId.isEmpty {
      args.append(contentsOf: ["--conversation", conversationId])
    }
    for dir in additionalDirectories where !dir.isEmpty {
      args.append(contentsOf: ["--add-dir", dir])
    }
    return args
  }

  /// Extracts `structured_output` as UTF-8 JSON data when `agy -p --json-schema` included it.
  static func extractStructuredOutputData(from stdout: String) -> Data? {
    let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let candidates: [String] =
      [trimmed] + trimmed.split(separator: "\n").reversed().map {
        $0.trimmingCharacters(in: .whitespacesAndNewlines)
      }
    for candidate in candidates {
      guard candidate.hasPrefix("{"), candidate.hasSuffix("}"),
        let data = candidate.data(using: .utf8),
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let structured = object["structured_output"],
        !(structured is NSNull),
        JSONSerialization.isValidJSONObject(structured),
        let encoded = try? JSONSerialization.data(withJSONObject: structured)
      else { continue }
      return encoded
    }
    return nil
  }

  /// Parses the JSON output produced by `agy -p --output-format json`.
  /// Tolerates leading/trailing non-JSON log lines if the CLI emitted notices.
  static func parseEnvelope(from stdout: String) -> AntigravityJSONEnvelope? {
    let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let decoder = JSONDecoder()

    if let data = trimmed.data(using: .utf8),
      let envelope = try? decoder.decode(AntigravityJSONEnvelope.self, from: data)
    {
      return envelope
    }

    // Fallback: scan lines from the end for the final JSON object.
    for line in trimmed.split(separator: "\n").reversed() {
      let candidate = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard candidate.hasPrefix("{"), candidate.hasSuffix("}"),
        let data = candidate.data(using: .utf8),
        let envelope = try? decoder.decode(AntigravityJSONEnvelope.self, from: data)
      else { continue }
      return envelope
    }
    return nil
  }

  /// Synchronous blocking turn for callers like DailyBriefGenerator that run on detached queues.
  func runTurnBlocking(
    prompt: String,
    model: String? = nil,
    workingDirectory: URL? = nil,
    additionalDirectories: [String] = [],
    conversationId: String? = nil,
    jsonSchemaPath: String? = nil,
    timeoutSeconds: TimeInterval = 180,
    cleanupAfterRun: Bool = false,
    usageSource: AntigravityUsageSource = .other,
    tools: [AntigravityTool] = []
  ) throws -> AntigravityRunResult {
    guard let binary = Self.executablePath() else {
      throw NSError(
        domain: "AntigravityCLI",
        code: -1,
        userInfo: [
          NSLocalizedDescriptionKey:
            "Antigravity CLI (agy) was not found. Install it or switch Gemini to API Key mode in Settings."
        ]
      )
    }

    let chosenModel = model ?? GeminiTransportPreferences.loadModel().rawValue
    let tempWorkDir: URL?
    let resolvedWorkDir: URL
    if let workingDirectory {
      tempWorkDir = nil
      resolvedWorkDir = workingDirectory
    } else {
      let created = FileManager.default.temporaryDirectory
        .resolvingSymlinksInPath()
        .appendingPathComponent("DayflowAgy-\(UUID().uuidString)", isDirectory: true)
      try? FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
      tempWorkDir = created
      resolvedWorkDir = created
    }
    defer {
      if let tempWorkDir {
        try? FileManager.default.removeItem(at: tempWorkDir)
      }
    }

    try AntigravityAgentDefinition.install(
      in: resolvedWorkDir, tools: jsonSchemaPath == nil ? tools : tools + [.finish])

    let args = Self.buildArguments(
      prompt: prompt,
      model: chosenModel,
      conversationId: conversationId,
      additionalDirectories: additionalDirectories,
      jsonSchemaPath: jsonSchemaPath,
      timeoutSeconds: timeoutSeconds
    )

    let result = try Self.executeProcess(
      executable: binary,
      arguments: args,
      workingDirectory: resolvedWorkDir,
      timeoutSeconds: timeoutSeconds + 15
    )

    recordUsageIfSuccessful(
      result, model: chosenModel, source: usageSource, resumed: conversationId)
    if cleanupAfterRun, let cid = result.conversationId {
      Self.cleanupConversation(id: cid)
    }
    return result
  }

  /// Runs a single blocking `agy` turn on a background queue.
  func runTurn(
    prompt: String,
    model: String? = nil,
    workingDirectory: URL? = nil,
    additionalDirectories: [String] = [],
    conversationId: String? = nil,
    jsonSchemaPath: String? = nil,
    timeoutSeconds: TimeInterval = 180,
    cleanupAfterRun: Bool = false,
    usageSource: AntigravityUsageSource = .other,
    tools: [AntigravityTool] = []
  ) async throws -> AntigravityRunResult {
    let task = Task.detached(priority: .utility) { () -> AntigravityRunResult in
      try self.runTurnBlocking(
        prompt: prompt,
        model: model,
        workingDirectory: workingDirectory,
        additionalDirectories: additionalDirectories,
        conversationId: conversationId,
        jsonSchemaPath: jsonSchemaPath,
        timeoutSeconds: timeoutSeconds,
        cleanupAfterRun: cleanupAfterRun,
        usageSource: usageSource,
        tools: tools
      )
    }

    return try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      task.cancel()
    }
  }

  private func recordUsageIfSuccessful(
    _ result: AntigravityRunResult,
    model: String,
    source: AntigravityUsageSource,
    resumed: String?
  ) {
    guard result.exitCode == 0 else { return }
    let u = Self.usageOfThisTurn(result, resumed: resumed)
    let inputTokens = u?.input_tokens ?? 0
    let cacheReadTokens = u?.cache_read_tokens ?? 0
    let outputTokens = u?.output_tokens ?? 0
    let thinkingTokens = u?.thinking_tokens ?? 0
    let totalTokens = u?.total_tokens ?? (inputTokens + outputTokens)
    let duration = result.finishedAt.timeIntervalSince(result.startedAt)
    AntigravityUsageStore.shared.record(
      AntigravityUsageEntry(
        timestamp: result.finishedAt,
        source: source,
        model: model,
        inputTokens: inputTokens,
        cacheReadTokens: cacheReadTokens,
        outputTokens: outputTokens,
        thinkingTokens: thinkingTokens,
        totalTokens: totalTokens,
        durationSeconds: duration
      )
    )
  }

  /// Conversation totals after the last turn, for conversations that may be resumed.
  private static let conversationTotals = OSAllocatedUnfairLock(
    initialState: [String: AntigravityJSONEnvelope.Usage]())

  /// agy reports totals for the whole conversation, so a resumed turn costs the difference.
  private static func usageOfThisTurn(
    _ result: AntigravityRunResult, resumed: String?
  ) -> AntigravityJSONEnvelope.Usage? {
    guard let total = result.usage else { return nil }
    let previous = conversationTotals.withLock { totals in
      let previous = resumed.flatMap { totals[$0] }
      if let id = result.conversationId { totals[id] = total }
      return previous
    }
    return previous.map(total.subtracting) ?? total
  }

  /// Deletes a temporary `agy` conversation in the background so Dayflow does not
  /// clutter the user's Antigravity history.
  static func cleanupConversation(id: String) {
    conversationTotals.withLock { $0[id] = nil }
    guard !id.isEmpty, let binary = executablePath() else { return }
    Task.detached(priority: .background) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: binary)
      process.arguments = ["conversations", "clean", "-y", id]
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      process.environment = processEnvironment()
      try? process.run()
      process.waitUntilExit()
    }
  }

  // MARK: - Text Generation (Daily Recaps & General)

  func generateText(
    prompt: String,
    model: String? = nil,
    timeoutSeconds: TimeInterval = 180,
    usageSource: AntigravityUsageSource = .other
  ) async throws -> (text: String, log: LLMCall) {
    let result = try await runTurn(
      prompt: prompt,
      model: model,
      timeoutSeconds: timeoutSeconds,
      cleanupAfterRun: true,
      usageSource: usageSource
    )
    try validateResult(result)
    let log = LLMCall(
      timestamp: result.startedAt,
      latency: result.finishedAt.timeIntervalSince(result.startedAt),
      input: prompt,
      output: result.response
    )
    return (result.response.trimmingCharacters(in: .whitespacesAndNewlines), log)
  }

  // MARK: - One-Step Timeline Generation

  /// One frame per minute for longer batches, never fewer than a standard batch gets.
  static func timelineFrameCount(for screenshots: [Screenshot]) -> Int {
    let times = screenshots.map(\.capturedAt)
    let minutes = ((times.max() ?? 0) - (times.min() ?? 0)) / 60
    return min(30, max(ClaudeTranscriptionInputBuilder.maximumFrameCount, minutes))
  }

  /// Generates timeline cards directly from a batch of screenshots using `agy -p`.
  func generateTimeline(
    screenshots: [Screenshot],
    context: ActivityGenerationContext,
    batchId: Int64?
  ) async throws -> (
    cards: [ActivityCardData], observations: [Observation], rewriteSpan: Range<Int>?, log: LLMCall
  ) {
    guard !screenshots.isEmpty else {
      throw NSError(
        domain: "AntigravityCLI",
        code: -96,
        userInfo: [NSLocalizedDescriptionKey: "No screenshots to generate a timeline from"]
      )
    }

    let callStart = Date()
    let model = GeminiTransportPreferences.loadModel().lightModelID
    let frames = try await OneStepTimelineFrames.write(
      screenshots,
      maxHeight: Self.timelineFrameMaxHeight,
      directoryPrefix: "Dayflow-agy-timeline",
      maxFrames: Self.timelineFrameCount(for: screenshots)
    )
    defer { frames.cleanup() }

    let window = Observation(
      id: nil,
      batchId: batchId ?? -1,
      startTs: frames.windowStart,
      endTs: frames.windowEnd,
      observation: "",
      metadata: nil,
      llmModel: model,
      createdAt: Date()
    )
    let plan = makeClaudeCardGenerationPlan(
      observations: [window],
      context: ActivityGenerationContext(
        batchObservations: [window],
        existingCards: context.existingCards,
        currentTime: context.currentTime,
        categories: context.categories,
        hasPreviousCardWithinFiveMinutes: context.hasPreviousCardWithinFiveMinutes
      )
    )
    let previousCards = plan.context.existingCards
    let accessibilityLog = await OneStepTimelineAccessibilityLog.load(
      windowStart: frames.windowStart,
      windowEnd: frames.windowEnd,
      batchId: batchId
    )
    let basePrompt = buildTimelinePrompt(
      frames: frames,
      previousCards: previousCards,
      categories: context.categories,
      accessibilityLog: accessibilityLog
    )

    var currentPrompt = basePrompt
    var lastError: Error?

    for attempt in 1...Self.timelineMaxAttempts {
      do {
        let run = try await runTurn(
          prompt: currentPrompt,
          model: model,
          workingDirectory: frames.directory,
          additionalDirectories: [frames.directory.path],
          timeoutSeconds: 240,
          cleanupAfterRun: true,
          usageSource: .timeline,
          tools: [.readFile]
        )
        try validateResult(run)

        let rawCards = try Self.parseTimelineCards(from: run.response)
        let cards = ClaudeOutputValidator.snappingOuterEdges(
          normalizeCards(rawCards, descriptors: context.categories),
          existingCards: previousCards,
          observations: [window]
        )
        do {
          try ClaudeOutputValidator.validateActivityCards(
            cards, existingCards: previousCards, observations: [window])
        } catch {
          let detail = error.localizedDescription
          lastError = NSError(
            domain: "AntigravityCLI", code: -93, userInfo: [NSLocalizedDescriptionKey: detail])
          currentPrompt =
            basePrompt + "\n\nPREVIOUS ATTEMPT FAILED - FIX THE FOLLOWING:\n" + detail
            + "\n\nThe cards together must cover the previous cards' time and the new window, "
            + formatTimestampForPrompt(frames.windowStart) + " to "
            + formatTimestampForPrompt(frames.windowEnd)
            + ", with no gaps and no overlaps. Every card except the last must be 10 to 60 "
            + "minutes long. Return JSON only."
          print("[AntigravityCLI] generate_timeline validation failed (attempt \(attempt)): \(detail)")
          continue
        }

        let observations = OneStepTimelineObservations.make(
          from: cards,
          windowStart: frames.windowStart,
          windowEnd: frames.windowEnd,
          batchId: batchId,
          model: model
        )
        let llmCall = LLMCall(
          timestamp: callStart,
          latency: run.finishedAt.timeIntervalSince(callStart),
          input: currentPrompt,
          output: run.response
        )
        return (cards, observations, plan.rewriteSpan, llmCall)
      } catch {
        if error is CancellationError || Task.isCancelled { throw error }
        lastError = error
        currentPrompt = basePrompt
        print(
          "[AntigravityCLI] generate_timeline attempt \(attempt) failed: \(error.localizedDescription)"
        )
      }
    }

    throw lastError
      ?? NSError(
        domain: "AntigravityCLI",
        code: -95,
        userInfo: [NSLocalizedDescriptionKey: "No timeline cards returned by Antigravity CLI."]
      )
  }

  // MARK: - Two-Step Fallback Helpers

  func transcribeScreenshots(
    _ screenshots: [Screenshot],
    batchStartTime: Date,
    batchId: Int64?
  ) async throws -> (observations: [Observation], log: LLMCall) {
    // Delegate to one-step timeline and return its derived observations so the two-step
    // fallback path never breaks if invoked.
    let result = try await generateTimeline(
      screenshots: screenshots,
      context: ActivityGenerationContext(
        batchObservations: [],
        existingCards: [],
        currentTime: Date(),
        categories: [],
        hasPreviousCardWithinFiveMinutes: false
      ),
      batchId: batchId
    )
    return (result.observations, result.log)
  }

  func generateActivityCards(
    observations: [Observation],
    context: ActivityGenerationContext,
    batchId: Int64?
  ) async throws -> (cards: [ActivityCardData], log: LLMCall) {
    let obsText = observations.map { obs in
      "\(formatTimestampForPrompt(obs.startTs)) - \(formatTimestampForPrompt(obs.endTs)): \(obs.observation)"
    }.joined(separator: "\n")

    let previousCardsData = try? JSONEncoder().encode(context.existingCards)
    let previousCardsJSON = previousCardsData.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    let prompt = """
      Turn these screen activity observations into Dayflow timeline cards.
      \(categoriesSection(from: context.categories))
      Previous cards: \(previousCardsJSON)
      Observations:
      \(obsText)

      \(CodexTimelinePrompt.outputBlock)
      """
    let (raw, log) = try await generateText(
      prompt: prompt, timeoutSeconds: 180, usageSource: .timeline)
    let cards = normalizeCards(
      try Self.parseTimelineCards(from: raw), descriptors: context.categories)
    return (cards, log)
  }

  // MARK: - Private Helpers

  func validateResult(_ result: AntigravityRunResult) throws {
    guard result.exitCode == 0 else {
      let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
      let fallback = result.rawStdout.trimmingCharacters(in: .whitespacesAndNewlines)
      let message =
        !detail.isEmpty
        ? detail
        : (!fallback.isEmpty ? String(fallback.prefix(400)) : "agy exited with \(result.exitCode)")
      throw NSError(
        domain: "AntigravityCLI",
        code: Int(result.exitCode),
        userInfo: [NSLocalizedDescriptionKey: "Antigravity CLI failed: \(message)"]
      )
    }
  }

  private func buildTimelinePrompt(
    frames: OneStepTimelineFrames,
    previousCards: [ActivityCardData],
    categories: [LLMCategoryDescriptor],
    accessibilityLog: String?
  ) -> String {
    let userName = NSFullUserName()
      .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let perMinute = frames.isOneFramePerMinute

    var prompt = ClaudeTimelinePrompt.template
      .replacingOccurrences(
        of: ClaudeTimelinePrompt.categoriesPlaceholder, with: categoriesSection(from: categories)
      )
      .replacingOccurrences(
        of: ClaudeTimelinePrompt.languagePlaceholder,
        with: LLMOutputLanguagePreferences.languageInstruction(forJSON: true) ?? ""
      )
    if userName.isEmpty {
      prompt = prompt.replacingOccurrences(
        of: ClaudeTimelinePrompt.nameGiven, with: ClaudeTimelinePrompt.nameMissing)
    }
    if !perMinute {
      prompt = prompt.replacingOccurrences(
        of: ClaudeTimelinePrompt.perMinuteFrames, with: ClaudeTimelinePrompt.irregularFrames)
    }

    let previousCardsData = try? JSONEncoder().encode(previousCards)
    let previousCardsJSON = previousCardsData.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"

    let labelFormatter = DateFormatter()
    labelFormatter.dateFormat = perMinute ? "h:mm a" : "h:mm:ss a"
    labelFormatter.locale = Locale(identifier: "en_US_POSIX")
    labelFormatter.timeZone = TimeZone.current
    let frameLines: String = frames.frames.enumerated().map { index, frame -> String in
      "Image " + String(index + 1) + " (" + frame.label(labelFormatter) + "): " + frame.url.path
    }.joined(separator: "\n")

    var text =
      CodexTimelinePrompt.system + "\n\n"
      + prompt.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
      + CodexTimelinePrompt.additionalRules + "\n\nINPUTS:\n"
    if !userName.isEmpty {
      text += "User: " + userName + "\n"
    }
    text += "Previous cards: " + previousCardsJSON + "\n"
    text +=
      "New screenshots: read each local JPEG file listed below in order (covering "
      + formatTimestampForPrompt(frames.windowStart) + " to "
      + formatTimestampForPrompt(frames.windowEnd)
      + ") using your file-reading tool. Do not run shell commands or inspect any other files:\n"
    text += frameLines + "\n" + frames.unchangedNote + "\n"
    text += CodexTimelinePrompt.outputBlock
    if let accessibilityLog {
      text += ClaudeTimelinePrompt.accessibilityLogSection(accessibilityLog)
    }
    return text
  }

  /// Parses `ActivityCardData` from a model reply that may wrap cards in `{"cards":[...]}`,
  /// a raw JSON array, or markdown code fences.
  static func parseTimelineCards(from output: String) throws -> [ActivityCardData] {
    let cleaned = output
      .replacingOccurrences(of: "```json", with: "")
      .replacingOccurrences(of: "```", with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)

    guard let data = cleaned.data(using: .utf8) else {
      throw NSError(
        domain: "AntigravityCLI", code: -31,
        userInfo: [NSLocalizedDescriptionKey: "Empty Antigravity CLI response"])
    }

    let decoder = JSONDecoder()

    if let envelope = try? decoder.decode(AgentCLICardsEnvelope.self, from: data) {
      let cards = envelope.cards.compactMap { item -> ActivityCardData? in
        guard let start = item.normalizedStart, let end = item.normalizedEnd else { return nil }
        return ActivityCardData(
          startTime: start,
          endTime: end,
          category: item.category,
          subcategory: item.subcategory,
          title: item.title,
          summary: item.summary,
          detailedSummary: item.detailedSummary ?? item.summary,
          distractions: item.distractions,
          appSites: item.appSites
        )
      }
      if !cards.isEmpty { return cards }
    }

    if let array = try? decoder.decode([ActivityCardData].self, from: data), !array.isEmpty {
      return array
    }

    // Extract outermost JSON object or array if surrounded by prose.
    if let firstBrace = cleaned.firstIndex(of: "{"), let lastBrace = cleaned.lastIndex(of: "}"),
      firstBrace < lastBrace,
      let sliceData = String(cleaned[firstBrace...lastBrace]).data(using: .utf8),
      let envelope = try? decoder.decode(AgentCLICardsEnvelope.self, from: sliceData)
    {
      let cards = envelope.cards.compactMap { item -> ActivityCardData? in
        guard let start = item.normalizedStart, let end = item.normalizedEnd else { return nil }
        return ActivityCardData(
          startTime: start,
          endTime: end,
          category: item.category,
          subcategory: item.subcategory,
          title: item.title,
          summary: item.summary,
          detailedSummary: item.detailedSummary ?? item.summary,
          distractions: item.distractions,
          appSites: item.appSites
        )
      }
      if !cards.isEmpty { return cards }
    }

    if let firstBracket = cleaned.firstIndex(of: "["),
      let lastBracket = cleaned.lastIndex(of: "]"),
      firstBracket < lastBracket,
      let sliceData = String(cleaned[firstBracket...lastBracket]).data(using: .utf8),
      let array = try? decoder.decode([ActivityCardData].self, from: sliceData),
      !array.isEmpty
    {
      return array
    }

    throw NSError(
      domain: "AntigravityCLI",
      code: -32,
      userInfo: [
        NSLocalizedDescriptionKey:
          "Could not parse timeline cards JSON from Antigravity CLI response."
      ]
    )
  }

  private static func processEnvironment() -> [String: String] {
    var env = ProcessInfo.processInfo.environment
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let extraPaths = [
      "\(home)/.local/bin",
      "/opt/homebrew/bin",
      "/usr/local/bin",
      "/usr/bin",
      "/bin",
      "/usr/sbin",
      "/sbin",
    ]
    let current = env["PATH"] ?? ""
    env["PATH"] = (extraPaths + [current]).filter { !$0.isEmpty }.joined(separator: ":")
    return env
  }

  private static func executeProcess(
    executable: String,
    arguments: [String],
    workingDirectory: URL,
    timeoutSeconds: TimeInterval
  ) throws -> AntigravityRunResult {
    let startedAt = Date()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.currentDirectoryURL = workingDirectory
    process.environment = processEnvironment()
    process.standardInput = FileHandle.nullDevice

    let stdoutPipe = Pipe()
    let stderrPipe = Pipe()
    process.standardOutput = stdoutPipe
    process.standardError = stderrPipe

    var stdoutData = Data()
    var stderrData = Data()
    let readGroup = DispatchGroup()

    readGroup.enter()
    DispatchQueue.global(qos: .utility).async {
      stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
      readGroup.leave()
    }
    readGroup.enter()
    DispatchQueue.global(qos: .utility).async {
      stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
      readGroup.leave()
    }

    try process.run()

    let deadline = Date().addingTimeInterval(timeoutSeconds)
    var timedOut = false
    while process.isRunning {
      if Task.isCancelled {
        process.terminate()
        throw CancellationError()
      }
      if Date() >= deadline {
        timedOut = true
        process.terminate()
        break
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
    process.waitUntilExit()
    readGroup.wait()

    let finishedAt = Date()
    let rawStdout = String(data: stdoutData, encoding: .utf8) ?? ""
    let stderrText = String(data: stderrData, encoding: .utf8) ?? ""

    if timedOut {
      throw NSError(
        domain: "AntigravityCLI",
        code: -2,
        userInfo: [
          NSLocalizedDescriptionKey: "Antigravity CLI timed out after \(Int(timeoutSeconds))s"
        ]
      )
    }

    if let envelope = parseEnvelope(from: rawStdout) {
      let structuredData = extractStructuredOutputData(from: rawStdout)
      if let err = envelope.error, !err.isEmpty, (envelope.response ?? "").isEmpty,
        structuredData == nil
      {
        return AntigravityRunResult(
          conversationId: envelope.conversation_id,
          response: "",
          structuredOutputData: nil,
          rawStdout: rawStdout,
          stderr: err,
          exitCode: process.terminationStatus == 0 ? 1 : process.terminationStatus,
          startedAt: startedAt,
          finishedAt: finishedAt,
          usage: envelope.usage,
          durationSeconds: envelope.duration_seconds
        )
      }
      return AntigravityRunResult(
        conversationId: envelope.conversation_id,
        response: envelope.response ?? rawStdout,
        structuredOutputData: structuredData,
        rawStdout: rawStdout,
        stderr: stderrText,
        exitCode: process.terminationStatus,
        startedAt: startedAt,
        finishedAt: finishedAt,
        usage: envelope.usage,
        durationSeconds: envelope.duration_seconds
      )
    }

    return AntigravityRunResult(
      conversationId: nil,
      response: rawStdout,
      structuredOutputData: nil,
      rawStdout: rawStdout,
      stderr: stderrText,
      exitCode: process.terminationStatus,
      startedAt: startedAt,
      finishedAt: finishedAt,
      usage: nil,
      durationSeconds: nil
    )
  }
}
