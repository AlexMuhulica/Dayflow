//
//  LLMService+IsolatedText.swift
//  Dayflow
//
//  One prompt in, one answer out, with whichever provider the user picked. CLI providers
//  run with their own tools (shell, files, connectors) switched off, because these prompts
//  carry text from the screen or from notes. A new provider only needs a case here to work
//  with everything built on it (tasks, brain dump).
//

import Foundation

extension LLMService {
  func generateIsolatedText(prompt: String, usageSource: AntigravityUsageSource) async throws
    -> String
  {
    let text: String
    switch try LLMProviderRoutingStore.load().primary {
    case .claude:
      text = try await ClaudeProvider().generateText(prompt: prompt, model: "sonnet").text
    case .chatGPT:
      text = try await Self.isolatedCodexText(prompt: prompt)
    case .gemini where GeminiTransportPreferences.usesAntigravityCLI():
      text = try await AntigravityCLIProvider.shared.generateText(
        prompt: prompt, usageSource: usageSource
      ).text
    case .gemini, .dayflow, .openAICompatible, .local:
      // Plain API calls. They have no tools to switch off.
      text = try await generateText(prompt: prompt)
    }
    return Self.removingThinking(from: text)
  }

  private static func isolatedCodexText(prompt: String) async throws -> String {
    var model = "gpt-6-luna"
    while true {
      let activeModel = model
      let run = try await Task.detached {
        try ChatCLIProcessRunner().run(
          tool: .codex,
          prompt: prompt,
          workingDirectory: ChatCLIConfigManager.shared.workingDirectory,
          model: activeModel,
          reasoningEffort: "medium",
          codexConfigOverrides: DailyBriefGenerator.codexExtrasConfigOverrides,
          codexOptions: CodexCLIExecutionOptions(
            webSearch: "disabled", sandbox: "read-only", ignoreRules: true),
          timeoutSeconds: 180
        )
      }.value
      if run.exitCode == 0 { return run.stdout }

      let error = NSError(
        domain: "CodexProvider", code: Int(run.exitCode),
        userInfo: [NSLocalizedDescriptionKey: run.failureMessage(toolName: "Codex CLI")])
      guard
        let fallback = CodexProvider.availabilityFallback(
          for: activeModel, error: error, stderr: run.stderr)
      else { throw error }
      CodexProvider.recordModelFallback(from: activeModel, to: fallback, operation: "isolated_text")
      model = fallback
    }
  }

  /// Claude and Codex put their reasoning in front of the answer between these markers.
  static func removingThinking(from text: String) -> String {
    guard let start = text.range(of: "---THINKING---"),
      let end = text.range(of: "---END_THINKING---"), start.lowerBound < end.lowerBound
    else { return text }
    return String(text[..<start.lowerBound] + text[end.upperBound...])
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
