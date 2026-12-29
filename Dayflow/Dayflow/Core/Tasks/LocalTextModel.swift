//
//  LocalTextModel.swift
//  Dayflow
//
//  A text model that runs on this Mac, in Ollama or LM Studio. What someone did all day says a lot
//  about them, so the work on their tasks stays here whenever a good enough model is installed.
//

import Foundation

struct LocalTextModel: Equatable, Sendable {
  enum Failure: LocalizedError {
    case notInstalled
    case noAnswer

    var errorDescription: String? {
      switch self {
      case .notInstalled:
        return String(
          localized:
            "There is no suitable model on this Mac. Install Gemma 4 12B in Ollama, or let the same AI as Dayflow do it."
        )
      case .noAnswer: return String(localized: "The model on this Mac did not answer.")
      }
    }
  }

  var name: String
  var engine: LocalEngine

  /// Families that read a record well enough, best first. Compared without punctuation, because
  /// Ollama and LM Studio spell the names differently.
  private static let families = ["gemma4", "qwen35", "qwen36", "gemma3", "qwen3", "mistralsmall"]
  /// In billions of parameters. Smaller ones match work to the wrong tasks.
  private static let sizes = 8.0...40.0
  /// The largest share of memory the model may take.
  private static let memoryShare = 0.55

  // MARK: - Finding one

  /// Only asks servers on this Mac, never an address from the settings.
  static func find() async -> LocalTextModel? {
    let memory = Double(ProcessInfo.processInfo.physicalMemory)
    if let data = try? await get(.ollama, "/api/tags"),
      let answer = try? JSONDecoder().decode(OllamaModels.self, from: data),
      let name = best(answer.models.map(\.candidate), memory: memory)
    {
      return LocalTextModel(name: name, engine: .ollama)
    }
    if let data = try? await get(.lmstudio, "/v1/models"),
      let answer = try? JSONDecoder().decode(StudioModels.self, from: data),
      let name = best(answer.data.map { Candidate(name: $0.id) }, memory: memory)
    {
      return LocalTextModel(name: name, engine: .lmstudio)
    }
    return nil
  }

  struct Candidate: Equatable {
    var name: String
    var bytes: Double?
    var billions: Double?
  }

  static func best(_ models: [Candidate], memory: Double) -> String? {
    models.compactMap { model -> (rank: Int, billions: Double, name: String)? in
      let plain = model.name.lowercased().filter { $0.isLetter || $0.isNumber }
      guard let rank = families.firstIndex(where: plain.contains), !plain.contains("embed"),
        let billions = model.billions ?? size(in: model.name), sizes.contains(billions)
      else { return nil }
      // Four bits per parameter and some room for the text.
      let bytes = model.bytes ?? billions * 0.7e9
      guard bytes <= memory * memoryShare else { return nil }
      return (rank, billions, model.name)
    }
    .min { ($0.rank, -$0.billions) < ($1.rank, -$1.billions) }?.name
  }

  /// "gemma4:12b" and "qwen3.5-9b" carry their size in the name.
  private static func size(in name: String) -> Double? {
    guard
      let match = name.lowercased().range(
        of: #"(?<![a-z0-9.])\d+(\.\d+)?b(?![a-z0-9])"#, options: .regularExpression)
    else { return nil }
    return Double(name[match].dropLast())
  }

  private struct OllamaModels: Decodable {
    struct Model: Decodable {
      struct Details: Decodable { var parameter_size: String? }
      var name: String
      var size: Double?
      var details: Details?

      var candidate: Candidate {
        Candidate(
          name: name, bytes: size,
          billions: details?.parameter_size.flatMap { Double($0.dropLast()) })
      }
    }
    var models: [Model]
  }

  private struct StudioModels: Decodable {
    struct Model: Decodable { var id: String }
    var data: [Model]
  }

  // MARK: - Asking it

  func answer(to prompt: String) async throws -> String {
    switch engine {
    case .ollama:
      struct Answer: Decodable { var response: String }
      let data = try await Self.post(
        .ollama, "/api/generate",
        [
          "model": name, "prompt": prompt, "format": "json", "stream": false, "think": false,
          // Its memory is free again right after the work.
          "keep_alive": "20s", "options": ["num_ctx": 12_288, "temperature": 0.2],
        ])
      return try JSONDecoder().decode(Answer.self, from: data).response
    case .lmstudio, .custom:
      struct Answer: Decodable {
        struct Choice: Decodable {
          struct Message: Decodable { var content: String? }
          var message: Message
        }
        var choices: [Choice]
      }
      let data = try await Self.post(
        .lmstudio, "/v1/chat/completions",
        [
          "model": name, "temperature": 0.2, "stream": false, "ttl": 60,
          "messages": [["role": "user", "content": prompt]],
        ])
      guard
        let text = try JSONDecoder().decode(Answer.self, from: data).choices.first?.message
          .content
      else { throw Failure.noAnswer }
      return text
    }
  }

  // MARK: - Network

  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [:]
    configuration.timeoutIntervalForRequest = 420
    configuration.timeoutIntervalForResource = 420
    return URLSession(configuration: configuration)
  }()

  private static func get(_ engine: LocalEngine, _ path: String) async throws -> Data {
    guard let url = URL(string: engine.defaultBaseURL + path) else { throw Failure.noAnswer }
    return try await load(URLRequest(url: url, timeoutInterval: 2))
  }

  private static func post(_ engine: LocalEngine, _ path: String, _ body: [String: Any])
    async throws -> Data
  {
    guard let url = URL(string: engine.defaultBaseURL + path) else { throw Failure.noAnswer }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return try await load(request)
  }

  private static func load(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.noAnswer }
    return data
  }
}

/// Who finds, estimates, and matches tasks.
enum TaskFinder: String, CaseIterable, Sendable {
  /// This Mac when it can, otherwise the AI that makes the timeline and knows all of it anyway.
  case automatic
  case onThisMac
  case sameAsDayflow

  static let storageKey = "taskFinder"

  static var current: TaskFinder {
    get { UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init) ?? .automatic }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: storageKey) }
  }

  var title: String {
    switch self {
    case .automatic: return String(localized: "On this Mac if possible")
    case .onThisMac: return String(localized: "Only on this Mac")
    case .sameAsDayflow: return String(localized: "Same AI as Dayflow")
    }
  }

  /// The model that would do the work right now. Nil when it isn't a local one.
  func localModel() async -> LocalTextModel? {
    self == .sameAsDayflow ? nil : await LocalTextModel.find()
  }
}

/// Sends a prompt to whoever the user picked for their tasks.
struct TaskTextModel: TaskTextGenerating {
  func text(for prompt: String) async throws -> String {
    let finder = TaskFinder.current
    if let local = await finder.localModel() {
      do { return try await local.answer(to: prompt) } catch {
        guard finder == .automatic, !(error is CancellationError) else { throw error }
      }
    } else if finder == .onThisMac {
      throw LocalTextModel.Failure.notInstalled
    }
    return try await LLMService.shared.generateIsolatedText(prompt: prompt, usageSource: .tasks)
  }
}
