//
//  AntigravityPermissions.swift
//  Dayflow
//
//  What an `agy` run started by Dayflow may touch. Prompts contain text from the
//  user's screen and from the web, so a run must not be able to act on
//  instructions hidden in that text. Dayflow's agent already leaves the acting tools
//  out; these rules hold even if a tool is offered anyway. They are passed per run
//  with `--settings`; the user's own agy settings stay as they are.
//

import Foundation

enum AntigravityPermissions {
  /// Deny rules in agy's `action(target)` syntax. A deny rule beats every allow rule,
  /// including ones in the user's global settings.
  static func denyRules(home: String = NSHomeDirectory()) -> [String] {
    [
      "command(*)",
      "mcp(*)",
      "read_url(*)",
      "execute_url(*)",
      "read_file(\(home))",
      "write_file(*)",
    ]
  }

  /// The inline JSON for `agy --settings`.
  static func settingsJSON(home: String = NSHomeDirectory()) -> String {
    let settings: [String: Any] = [
      "toolPermission": "request-review",
      "permissions": ["allow": [String](), "deny": denyRules(home: home)],
    ]
    guard
      let data = try? JSONSerialization.data(
        withJSONObject: settings, options: [.sortedKeys, .withoutEscapingSlashes]),
      let text = String(data: data, encoding: .utf8)
    else {
      // Never reached for plain strings. If it were, agy rejects this and the run fails closed.
      return "invalid"
    }
    return text
  }
}
