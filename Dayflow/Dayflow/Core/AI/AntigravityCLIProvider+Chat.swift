//
//  AntigravityCLIProvider+Chat.swift
//  Dayflow
//
//  Dashboard chat through `agy -p`. The run itself is read only; timeline data
//  comes from Dayflow's own chat tools (see TextToolCallProtocol).
//

import Foundation

extension AntigravityCLIProvider {
  private static let chatMaxToolRounds = 6

  func generateDashboardChatStreaming(
    systemInstruction: String,
    prompt: String,
    history: [DashboardChatTurn]
  ) -> AsyncThrowingStream<ChatStreamEvent, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        var conversationId: String?
        defer {
          // The next message sends the whole history again, so nothing resumes this one.
          if let conversationId { Self.cleanupConversation(id: conversationId) }
        }
        do {
          // Only its tool code is used, which reads the local database. No key, no request.
          let tools = GeminiDirectProvider(apiKey: "")
          var message = Self.chatPrompt(
            systemInstruction: systemInstruction, prompt: prompt, history: history,
            toolInstructions: TextToolCallProtocol.instructions(
              declarations: tools.dashboardToolDeclarations()))

          for _ in 0..<Self.chatMaxToolRounds {
            let result = try await self.runTurn(
              prompt: message,
              conversationId: conversationId,
              timeoutSeconds: 180,
              cleanupAfterRun: false,
              usageSource: .chat
            )
            conversationId = result.conversationId ?? conversationId
            try self.validateResult(result)

            let calls = TextToolCallProtocol.calls(in: result.response)
            guard !calls.isEmpty, conversationId != nil else {
              let reply = result.response.trimmingCharacters(in: .whitespacesAndNewlines)
              if !reply.isEmpty {
                continuation.yield(.textDelta(reply))
              }
              continuation.yield(.complete(text: reply))
              continuation.finish()
              return
            }

            var results: [(call: TextToolCallProtocol.Call, response: [String: Any])] = []
            for call in calls {
              let functionCall = GeminiDirectProvider.DashboardFunctionCall(
                name: call.name, args: call.args)
              continuation.yield(
                .toolStart(command: tools.describeDashboardFunctionCall(functionCall)))
              let response = tools.executeDashboardFunction(functionCall)
              continuation.yield(
                .toolEnd(
                  output: response["summary"] as? String ?? "Tool finished.",
                  exitCode: response["error"] == nil ? 0 : 1))
              results.append((call, response))
            }
            message = TextToolCallProtocol.resultMessage(results)
          }

          throw NSError(
            domain: "AntigravityCLI", code: 901,
            userInfo: [
              NSLocalizedDescriptionKey:
                "The assistant exceeded the maximum tool-call rounds. Please try a narrower query."
            ])
        } catch {
          continuation.yield(.error(error.localizedDescription))
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  static func chatPrompt(
    systemInstruction: String,
    prompt: String,
    history: [DashboardChatTurn],
    toolInstructions: String
  ) -> String {
    var parts: [String] = []
    let system = systemInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
    if !system.isEmpty { parts.append(system) }
    parts.append(toolInstructions)
    if !history.isEmpty {
      let transcript = history.map { "\($0.role.promptLabel): \($0.content)" }
        .joined(separator: "\n\n")
      parts.append("Conversation so far:\n\(transcript)")
    }
    if !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      history.last?.content != prompt
    {
      parts.append("User: \(prompt)")
    }
    return parts.joined(separator: "\n\n")
  }
}
