//
//  AntigravityAgentDefinition.swift
//  Dayflow
//
//  The minimal agent every `agy` run started by Dayflow uses. agy's default agent sends its own
//  coding instructions, all tool definitions and the descriptions of the user's global skills with
//  every request: close to 40,000 tokens before Dayflow's prompt. This one sends only the tools a
//  run needs. It is a workspace agent in the run's temp folder, so the user's agy setup is untouched.
//

import Foundation

/// agy tool names. An unknown name can make agy hang, so only add ones that were tried.
enum AntigravityTool: String, Sendable {
  case readFile = "read_file"
  case searchWeb = "search_web"
  /// Needed to return an answer that follows `--json-schema`.
  case finish
}

enum AntigravityAgentDefinition {
  static let name = "dayflow"

  static func markdown(tools: [AntigravityTool]) -> String {
    var lines = [
      "---",
      "name: \(name)",
      "description: Runs one Dayflow request.",
      "excludeDefaultComponents: true",
      "mainAgent: true",
      "subagent: false",
    ]
    if !tools.isEmpty {
      lines.append("tools:")
      lines += tools.map { "  - \($0.rawValue)" }
    }
    lines += ["---", "", "Follow the user's request exactly and answer in the requested format.", ""]
    return lines.joined(separator: "\n")
  }

  static func install(in directory: URL, tools: [AntigravityTool]) throws {
    let folder = directory.appendingPathComponent(".agents/agents/\(name)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try markdown(tools: tools).write(
      to: folder.appendingPathComponent("agent.md"), atomically: true, encoding: .utf8)
  }
}
