//
//  ClaudeModelPreferences.swift
//  Dayflow
//
//  Which Claude model each part of Dayflow uses through the Claude CLI, and how long it may
//  think. The model names are the CLI's own aliases, so they always mean the latest version.
//

import Foundation

enum ClaudeModel: String, Codable, CaseIterable, Sendable {
  case haiku
  case sonnet
  case opus

  /// Product names, the same in every language.
  var title: String {
    switch self {
    case .haiku: return "Haiku"
    case .sonnet: return "Sonnet"
    case .opus: return "Opus"
    }
  }
}

enum ClaudeEffort: String, Codable, CaseIterable, Sendable {
  case low
  case medium
  case high

  var title: String {
    switch self {
    case .low: return String(localized: "Low effort")
    case .medium: return String(localized: "Medium effort")
    case .high: return String(localized: "High effort")
    }
  }
}

struct ClaudeModelChoice: Codable, Equatable, Sendable {
  var model: ClaudeModel
  var effort: ClaudeEffort
}

/// The parts of Dayflow that run through the Claude CLI. The raw values are stored.
enum ClaudeFeature: String, CaseIterable, Identifiable, Sendable {
  case timeline
  case flow
  case taskWork
  case taskSorting
  case chat
  case dailyRecap
  case dailyBrief
  case dailyBriefNews
  case agentsRecap

  var id: String { rawValue }

  /// Haiku for what runs all day long, Sonnet for the rest.
  var defaultChoice: ClaudeModelChoice {
    switch self {
    case .timeline, .dailyBriefNews: return ClaudeModelChoice(model: .haiku, effort: .medium)
    case .flow: return ClaudeModelChoice(model: .haiku, effort: .low)
    case .taskWork, .taskSorting, .chat, .dailyRecap, .dailyBrief, .agentsRecap:
      return ClaudeModelChoice(model: .sonnet, effort: .medium)
    }
  }

  var title: String {
    switch self {
    case .timeline: return String(localized: "Timeline")
    case .flow: return String(localized: "Flow")
    case .taskWork: return String(localized: "Working on tasks")
    case .taskSorting: return String(localized: "Finding and planning tasks")
    case .chat: return String(localized: "Chat")
    case .dailyRecap: return String(localized: "Daily recap")
    case .dailyBrief: return String(localized: "Daily brief")
    case .dailyBriefNews: return String(localized: "Daily brief: reading and news")
    case .agentsRecap: return String(localized: "Agents recap")
    }
  }

  var note: String? {
    switch self {
    case .timeline: return String(localized: "Runs all day while Dayflow records.")
    case .flow: return String(localized: "Runs every few moments during a session.")
    default: return nil
    }
  }
}

enum ClaudeModelPreferences {
  static let storageKey = "claudeModelChoices"

  static func choice(
    for feature: ClaudeFeature, in defaults: UserDefaults = .standard
  ) -> ClaudeModelChoice {
    stored(in: defaults)[feature.rawValue] ?? feature.defaultChoice
  }

  static func set(
    _ choice: ClaudeModelChoice, for feature: ClaudeFeature,
    in defaults: UserDefaults = .standard
  ) {
    var choices = stored(in: defaults)
    // Only what differs is stored, so a better default reaches everyone who never changed it.
    choices[feature.rawValue] = choice == feature.defaultChoice ? nil : choice
    guard !choices.isEmpty, let data = try? JSONEncoder().encode(choices) else {
      return reset(in: defaults)
    }
    defaults.set(data, forKey: storageKey)
  }

  static func reset(in defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: storageKey)
  }

  /// An entry this version can't read falls back to its default without losing the others.
  private static func stored(in defaults: UserDefaults) -> [String: ClaudeModelChoice] {
    guard let data = defaults.data(forKey: storageKey),
      let entries = try? JSONDecoder().decode([String: Entry].self, from: data)
    else { return [:] }
    return entries.compactMapValues(\.choice)
  }

  private struct Entry: Decodable {
    let choice: ClaudeModelChoice?
    init(from decoder: Decoder) throws { choice = try? ClaudeModelChoice(from: decoder) }
  }
}
