//
//  AgentDay.swift
//  Dayflow
//
//  The tokens, their price and the code of one day, as AgentPlayback counted them.
//

import Foundation

struct AgentDay: Equatable {
  struct Project: Identifiable, Equatable {
    let name: String
    let duration: TimeInterval
    let tokens: Int
    let cost: Double
    let linesAdded: Int
    let linesRemoved: Int

    var id: String { name }
  }

  struct Provider: Identifiable, Equatable {
    let id: String
    let name: String
    let tokens: Int
    let cost: Double
    let models: [String]
  }

  struct CodeStep: Identifiable, Equatable {
    let hour: Double
    let added: Int
    let removed: Int

    var id: Double { hour }
  }

  /// The hours in which there was something.
  let hours: ClosedRange<Double>
  let projects: [Project]
  let providers: [Provider]
  let code: [CodeStep]
  /// False when the prices of some models are not known, so the cost is too low.
  let knowsAllPrices: Bool

  var tokens: Int { providers.reduce(0) { $0 + $1.tokens } }
  var cost: Double { providers.reduce(0) { $0 + $1.cost } }
  var linesAdded: Int { projects.reduce(0) { $0 + $1.linesAdded } }
  var linesRemoved: Int { projects.reduce(0) { $0 + $1.linesRemoved } }
}

/// The days there are, and the order in which projects get their colors.
struct AgentDayIndex: Decodable, Equatable {
  var days: [String] = []
  /// Older days are still being read.
  var isPartial = false
  var projectOrder: [String] = []
  var revision: Double?

  private enum Keys: String, CodingKey {
    case days, partial, projectColorOrder, revision
  }

  init() {}

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: Keys.self)
    days = try values.decode([String].self, forKey: .days)
    isPartial = try values.decodeIfPresent(Bool.self, forKey: .partial) ?? false
    projectOrder = try values.decodeIfPresent([String].self, forKey: .projectColorOrder) ?? []
    revision = try values.decodeIfPresent(Double.self, forKey: .revision)
  }
}

// MARK: - Reading

extension AgentDay: Decodable {
  /// The file as AgentPlayback writes it. It groups projects in slots, `labels` has their names.
  private struct File: Decodable {
    struct Share: Decodable {
      let category: String
      let hours: Double
    }
    struct Lines: Decodable {
      let category: String
      let add: Int
      let del: Int
    }
    struct Code: Decodable {
      let start: Double
      let end: Double
      let add: [Int]
      let del: [Int]
    }
    struct Amount: Decodable {
      let tok: Int
      let cost: Double
      let models: [String]?
    }
    struct Row: Decodable {
      let category: String
      let byProvider: [String: Amount]
    }
    struct Cost: Decodable { let priced: Bool? }
    struct Tokens: Decodable {
      let cost: Cost?
      let byProvider: [String: Amount]
      let byCategory: [Row]
    }
    struct Provider: Decodable {
      let id: String
      let name: String
    }
    struct Meta: Decodable {
      let dayStart: Double
      let dayEnd: Double
    }

    let donut: [Share]
    let labels: [String: String]
    let codeTotals: [Lines]?
    let code: Code?
    let tokens: Tokens
    let providers: [Provider]?
    let meta: Meta
  }

  init(from decoder: Decoder) throws {
    let file = try File(from: decoder)
    let name = { (slot: String) in file.labels[slot] ?? "Other" }

    hours = file.meta.dayStart...max(file.meta.dayEnd, file.meta.dayStart + 1)
    projects = file.donut.map { share in
      let amounts = file.tokens.byCategory.first { $0.category == share.category }?.byProvider
      let lines = file.codeTotals?.first { $0.category == share.category }
      return Project(
        name: name(share.category), duration: share.hours * 3600,
        tokens: amounts?.values.reduce(0) { $0 + $1.tok } ?? 0,
        cost: amounts?.values.reduce(0) { $0 + $1.cost } ?? 0,
        linesAdded: lines?.add ?? 0, linesRemoved: lines?.del ?? 0)
    }
    .sorted { ($0.duration, $1.name) > ($1.duration, $0.name) }
    providers = file.tokens.byProvider.filter { $0.value.tok > 0 }.map { id, amount in
      Provider(
        id: id, name: file.providers?.first { $0.id == id }?.name ?? id.capitalized,
        tokens: amount.tok, cost: amount.cost, models: (amount.models ?? []).map(Self.modelName))
    }
    .sorted { ($0.tokens, $1.id) > ($1.tokens, $0.id) }
    if let code = file.code, !code.add.isEmpty {
      let step = (code.end - code.start) / Double(code.add.count)
      self.code = zip(code.add, code.del).enumerated().map { index, lines in
        CodeStep(
          hour: code.start + (Double(index) + 0.5) * step, added: lines.0, removed: lines.1)
      }
    } else {
      code = []
    }
    knowsAllPrices = file.tokens.cost?.priced ?? true
  }

  /// "claude-opus-5-6" becomes "Opus 5.6" and "gpt-5.2-codex" "GPT 5.2 Codex".
  static func modelName(_ id: String) -> String {
    var words: [String] = []
    var numbers: [String] = []
    for part in id.split(separator: "-").map(String.init) where part != "claude" {
      if part.count <= 2, Int(part) != nil {
        numbers.append(part)
      } else if part.count == 8, Int(part) != nil {
        continue  // the date of the release
      } else {
        if !numbers.isEmpty { words.append(numbers.joined(separator: ".")) }
        numbers = []
        words.append(part == "gpt" ? "GPT" : part.prefix(1).uppercased() + part.dropFirst())
      }
    }
    if !numbers.isEmpty { words.append(numbers.joined(separator: ".")) }
    return words.joined(separator: " ")
  }
}
