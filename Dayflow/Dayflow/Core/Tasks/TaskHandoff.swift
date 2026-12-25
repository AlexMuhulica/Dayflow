//
//  TaskHandoff.swift
//  Dayflow
//
//  Gives a coding brief to an agent: a new thread in T3 Code, or the Claude or ChatGPT app with
//  the brief on the clipboard. The agent works under the rules set in that app.
//

import AppKit

enum TaskHandoffTarget: String, CaseIterable, Identifiable, Sendable {
  case t3
  case claude
  case codex

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .t3: return "T3 Code"
    case .claude: return "Claude"
    case .codex: return "Codex"
    }
  }

  @MainActor
  static var installed: [TaskHandoffTarget] {
    allCases.filter { target in
      switch target {
      case .t3: return T3ThreadStarter.commandPath != nil
      case .claude: return DailyBriefAgent.claude.isInstalled
      case .codex: return DailyBriefAgent.chatgpt.isInstalled
      }
    }
  }
}

enum T3ThreadStarter {
  struct Failure: LocalizedError {
    let detail: String
    var errorDescription: String? {
      String(
        localized:
          "T3 Code could not start the task. Is it open, and is the folder a project there? \(detail)"
      )
    }
  }

  static let bundleIdentifier = "com.t3tools.t3code"

  static var commandPath: String? {
    let home = NSHomeDirectory()
    return ["\(home)/.t3/bin/t3", "/opt/homebrew/bin/t3", "/usr/local/bin/t3"]
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func arguments(folder: String, title: String) -> [String] {
    // "-" reads the brief from standard input, so its text can't be taken for an option.
    ["thread", "start", "--title=\(title)", "--json", folder, "-"]
  }

  static func start(brief: String, title: String, folder: String) async throws {
    guard let commandPath else { throw Failure(detail: "") }
    let result = try await CommandRunner.run(
      commandPath, arguments(folder: folder, title: title), input: brief)
    guard result.exitCode == 0 else {
      let message = result.error.isEmpty ? result.output : result.error
      throw Failure(detail: String(message.suffix(300)))
    }
  }

  @MainActor
  static func openApp() {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: .init())
  }
}
