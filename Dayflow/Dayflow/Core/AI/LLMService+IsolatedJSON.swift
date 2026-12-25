//
//  LLMService+IsolatedJSON.swift
//  Dayflow
//
//  One prompt in, one JSON object out, for work on a task. Like generateIsolatedText, the run
//  can't act: no shell, no files, no connectors. The only tool it may get is the provider's
//  web search. A new provider only needs a case here.
//

import Foundation

extension LLMProviderID {
  /// Whether a run through this provider can look something up on the web.
  var canSearchWeb: Bool {
    switch self {
    case .claude, .chatGPT, .gemini: return true
    case .dayflow, .openAICompatible, .local: return false
    }
  }
}

extension LLMService {
  /// - Parameter provider: Nil uses the provider picked for Dayflow.
  func generateIsolatedJSON(
    prompt: String, schema: [String: Any], webSearch: Bool, provider: LLMProviderID?,
    usageSource: AntigravityUsageSource
  ) async throws -> Data {
    let provider = try provider ?? LLMProviderRoutingStore.load().primary
    let schemaText = DailyBriefGenerator.jsonString(schema)
    let timeout: TimeInterval = 420
    let tooLong = String(localized: "The AI model took too long. Please try again.")

    switch provider {
    case .claude:
      return try await Task.detached {
        try DailyBriefGenerator.runStructuredClaude(
          prompt: prompt,
          options: ClaudeCLIStructuredOutputOptions(
            tools: webSearch ? "WebSearch" : "", jsonSchema: schemaText, name: "dayflow-task",
            allowedTools: webSearch ? ["WebSearch"] : [],
            settingSources: ""),
          workingDirectory: FileManager.default.temporaryDirectory,
          timeoutSeconds: timeout, tooLongMessage: tooLong,
          choice: ClaudeModelPreferences.choice(for: .taskWork)
        ).json
      }.value

    case .chatGPT:
      return try await Task.detached {
        try DailyBriefGenerator.runStructuredCodex(
          prompt: prompt, schema: Self.object(schemaText),
          workingDirectory: FileManager.default.temporaryDirectory,
          timeoutSeconds: timeout, tooLongMessage: tooLong,
          webSearch: webSearch ? "live" : "disabled"
        ).json
      }.value

    case .gemini where GeminiTransportPreferences.usesAntigravityCLI():
      return try await antigravityJSON(
        prompt: prompt, schema: schemaText, webSearch: webSearch, timeout: timeout,
        usageSource: usageSource)

    case .gemini:
      return try await Task.detached {
        try DailyBriefGenerator.runStructuredGemini(
          prompt: prompt, schema: Self.object(schemaText), timeoutSeconds: timeout,
          tooLongMessage: tooLong, tools: webSearch ? [["google_search": [String: Any]()]] : []
        ).json
      }.value

    case .dayflow, .openAICompatible, .local:
      let answer = try await generateText(
        prompt: prompt + "\n\nYou can't search the web. Return only one JSON object that matches "
          + "this JSON Schema, without any text around it:\n" + schemaText)
      return try Self.json(in: Self.removingThinking(from: answer))
    }
  }

  private func antigravityJSON(
    prompt: String, schema: String, webSearch: Bool, timeout: TimeInterval,
    usageSource: AntigravityUsageSource
  ) async throws -> Data {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("dayflow-task-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let schemaURL = folder.appendingPathComponent("schema.json")
    try schema.write(to: schemaURL, atomically: true, encoding: .utf8)

    let provider = AntigravityCLIProvider.shared
    let run = try await provider.runTurn(
      prompt: prompt, workingDirectory: folder, jsonSchemaPath: schemaURL.path,
      timeoutSeconds: timeout, cleanupAfterRun: true, usageSource: usageSource,
      tools: webSearch ? [.searchWeb] : [])
    try provider.validateResult(run)
    return try run.structuredOutputData ?? Self.json(in: run.response)
  }

  private static func json(in answer: String) throws -> Data {
    guard let data = DailyBriefGenerator.jsonObjectData(in: answer, runner: ChatCLIProcessRunner())
    else { throw TaskIntelligence.Failure.unreadableAnswer }
    return data
  }

  /// A dictionary can't cross into a detached task, its text can.
  private static func object(_ json: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
  }
}
