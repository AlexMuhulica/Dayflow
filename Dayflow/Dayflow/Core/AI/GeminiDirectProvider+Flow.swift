//
//  GeminiDirectProvider+Flow.swift
//  Dayflow
//

import Foundation

extension GeminiDirectProvider {
  // MARK: - Flow Distraction Agent

  /// Fast thinking level keeps ~60s Flow checks responsive and well within the tick timeout.
  static let flowThinkingLevel = "low"
  static let flowMaxOutputTokens = 8192

  /// Builds the `generateContent` JSON body for one stateless Flow check.
  /// Leaves `responseMimeType` unset because timeline turns ask for two sequential JSON objects
  /// (the verdict followed by `{"timeline": [...]}`).
  func flowCheckRequestBody(
    briefing: String,
    history: [(role: String, content: String)],
    message: String,
    imageBase64: String?,
    includeThinkingConfig: Bool = true
  ) -> [String: Any] {
    var contents: [[String: Any]] = history.map { turn in
      [
        "role": turn.role == "assistant" ? "model" : "user",
        "parts": [["text": turn.content]],
      ]
    }

    var currentParts: [[String: Any]] = []
    if let imageBase64, !imageBase64.isEmpty {
      currentParts.append([
        "inlineData": [
          "mimeType": "image/jpeg",
          "data": imageBase64,
        ]
      ])
    }
    currentParts.append(["text": message])
    contents.append([
      "role": "user",
      "parts": currentParts,
    ])

    var generationConfig: [String: Any] = [
      "maxOutputTokens": Self.flowMaxOutputTokens
    ]
    if includeThinkingConfig {
      generationConfig["thinkingConfig"] = [
        "thinkingLevel": Self.flowThinkingLevel
      ]
    }

    var body: [String: Any] = [
      "contents": contents,
      "generationConfig": generationConfig,
    ]
    let trimmedBriefing = briefing.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedBriefing.isEmpty {
      body["systemInstruction"] = [
        "parts": [["text": trimmedBriefing]]
      ]
    }
    return body
  }

  /// Concatenates the model's visible text parts, skipping internal `thought` parts emitted by
  /// thinking-capable Gemini models.
  static func extractFlowReplyText(from json: [String: Any]) -> String? {
    guard let candidates = json["candidates"] as? [[String: Any]],
      let firstCandidate = candidates.first,
      let content = firstCandidate["content"] as? [String: Any],
      let parts = content["parts"] as? [[String: Any]]
    else {
      return nil
    }

    var text = ""
    for part in parts {
      if (part["thought"] as? Bool) == true { continue }
      if let partText = part["text"] as? String {
        text += partText
      }
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// Runs one stateless Flow screen check using the user's configured Gemini model chain.
  func flowCheck(
    briefing: String,
    history: [(role: String, content: String)],
    message: String,
    imageBase64: String?,
    timeout: TimeInterval
  ) async throws -> String {
    var modelState = ModelRunState(models: modelsToTry)
    var includeThinkingConfig = true
    var retriedWithoutThinking = false
    let maxAttempts = 2
    var attempt = 0
    var lastError: Error?

    while attempt < maxAttempts {
      let activeModel = modelState.current
      let requestBody = flowCheckRequestBody(
        briefing: briefing,
        history: history,
        message: message,
        imageBase64: imageBase64,
        includeThinkingConfig: includeThinkingConfig
      )

      do {
        let urlWithKey = endpointForModel(activeModel) + "?key=\(apiKey)"
        guard let url = URL(string: urlWithKey) else {
          throw NSError(
            domain: "GeminiError", code: 9,
            userInfo: [NSLocalizedDescriptionKey: "Invalid Gemini endpoint URL"])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = timeout
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let requestStart = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
          throw NSError(
            domain: "GeminiError", code: 9,
            userInfo: [NSLocalizedDescriptionKey: "Non-HTTP response"])
        }
        logCallDuration(
          operation: "flowCheck",
          duration: Date().timeIntervalSince(requestStart),
          status: httpResponse.statusCode
        )

        if httpResponse.statusCode >= 400 {
          noteModelRefused(activeModel, status: httpResponse.statusCode, body: data)
          var errorMessage = "HTTP \(httpResponse.statusCode) error"
          if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = json["error"] as? [String: Any],
            let message = error["message"] as? String
          {
            errorMessage = message
          }
          throw NSError(
            domain: "GeminiError", code: httpResponse.statusCode,
            userInfo: [
              NSLocalizedDescriptionKey:
                "Gemini check failed (\(httpResponse.statusCode)): \(errorMessage)"
            ])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let reply = Self.extractFlowReplyText(from: json)
        else {
          throw NSError(
            domain: "GeminiError", code: 7,
            userInfo: [NSLocalizedDescriptionKey: "Failed to parse Gemini Flow response"])
        }

        return reply
      } catch {
        lastError = error
        let nsError = error as NSError

        if includeThinkingConfig, !retriedWithoutThinking,
          nsError.domain == "GeminiError", nsError.code == 400,
          shouldRetryDashboardWithoutThinkingConfig(error)
        {
          includeThinkingConfig = false
          retriedWithoutThinking = true
          continue
        }

        if nsError.domain == "GeminiError",
          Self.capacityErrorCodes.contains(nsError.code),
          let transition = modelState.advance()
        {
          let reason = fallbackReason(for: nsError.code)
          retriedWithoutThinking = false
          Task { @MainActor in
            AnalyticsService.shared.capture(
              "llm_model_fallback",
              [
                "provider": "gemini",
                "operation": "flow_check",
                "from_model": transition.from.rawValue,
                "to_model": transition.to.rawValue,
                "reason": reason,
              ])
          }
          continue
        }

        let strategy = classifyError(error)
        if strategy == .noRetry || attempt >= maxAttempts - 1 {
          throw error
        }
        attempt += 1
      }
    }

    throw lastError
      ?? NSError(
        domain: "GeminiError", code: 999,
        userInfo: [NSLocalizedDescriptionKey: "Gemini Flow check failed"])
  }
}
