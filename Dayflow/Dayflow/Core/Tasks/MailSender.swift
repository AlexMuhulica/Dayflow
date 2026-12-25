//
//  MailSender.swift
//  Dayflow
//
//  Sends an email the user approved, through Apple Mail and the accounts set up there. Texts are
//  passed to the script as arguments, never pasted into it, so nothing in an email can run.
//

import Foundation

struct MailMessage: Equatable, Sendable {
  /// Empty uses Mail's default account.
  var sender: String
  var recipients: [String]
  var subject: String
  var body: String

  static func isAddress(_ text: String) -> Bool {
    text.range(of: #"^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;".]{2,}$"#, options: .regularExpression)
      != nil
  }
}

protocol MailSending: Sendable {
  /// The addresses the user can send from.
  func senders() async throws -> [String]
  func send(_ message: MailMessage) async throws
  /// Opens the message as a draft window in Mail, for attachments or formatting.
  func openDraft(_ message: MailMessage) async throws
}

struct AppleMailSender: MailSending {
  enum Failure: LocalizedError {
    case notAllowed
    case failed(String)

    var errorDescription: String? {
      switch self {
      case .notAllowed:
        return String(
          localized:
            "Dayflow isn't allowed to use Mail. Turn it on in System Settings > Privacy & Security > Automation."
        )
      case .failed(let detail):
        return String(localized: "Mail could not do this: \(detail)")
      }
    }
  }

  static let composeScript = """
    on run argv
      set {theMode, theSender, theSubject, theBody} to items 1 thru 4 of argv
      tell application "Mail"
        set theMessage to make new outgoing message with properties {subject:theSubject, content:theBody, visible:(theMode is "draft")}
        if theSender is not "" then set sender of theMessage to theSender
        repeat with i from 5 to (count of argv)
          set theAddress to item i of argv
          tell theMessage to make new to recipient at end of to recipients with properties {address:theAddress}
        end repeat
        if theMode is "draft" then
          activate
        else if not (send theMessage) then
          error "The message was not sent."
        end if
      end tell
    end run
    """

  static let sendersScript = """
    tell application "Mail"
      set theAddresses to {}
      repeat with theAccount in accounts
        if enabled of theAccount then set theAddresses to theAddresses & (email addresses of theAccount)
      end repeat
    end tell
    set AppleScript's text item delimiters to linefeed
    return theAddresses as text
    """

  func senders() async throws -> [String] {
    var seen = Set<String>()
    return try await Self.run(Self.sendersScript, [])
      .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { MailMessage.isAddress($0) && seen.insert($0.lowercased()).inserted }
  }

  func send(_ message: MailMessage) async throws {
    _ = try await Self.run(Self.composeScript, Self.arguments(for: message, mode: "send"))
  }

  func openDraft(_ message: MailMessage) async throws {
    _ = try await Self.run(Self.composeScript, Self.arguments(for: message, mode: "draft"))
  }

  static func arguments(for message: MailMessage, mode: String) -> [String] {
    [mode, message.sender, message.subject, message.body] + message.recipients
  }

  private static func run(_ script: String, _ arguments: [String]) async throws -> String {
    let result = try await CommandRunner.run(
      "/usr/bin/osascript", ["-e", script, "--"] + arguments)
    guard result.exitCode == 0 else {
      // -1743: the user said no to "Dayflow wants to control Mail".
      if result.error.contains("-1743") { throw Failure.notAllowed }
      throw Failure.failed(String(result.error.suffix(300)))
    }
    return result.output
  }
}

/// Runs a program directly, without a shell.
enum CommandRunner {
  struct Result: Sendable {
    let exitCode: Int32
    let output: String
    let error: String
  }

  static func run(_ path: String, _ arguments: [String], input: String? = nil) async throws
    -> Result
  {
    try await Task.detached(priority: .userInitiated) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = arguments
      // Files instead of pipes: a full pipe would block a program that prints a lot.
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("dayflow-run-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      func file(_ name: String, _ text: String = "") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
      }
      let output = try file("out")
      let error = try file("err")
      process.standardInput = try FileHandle(forReadingFrom: file("in", input ?? ""))
      process.standardOutput = try FileHandle(forWritingTo: output)
      process.standardError = try FileHandle(forWritingTo: error)
      try process.run()
      process.waitUntilExit()
      func text(_ url: URL) -> String {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
          .trimmingCharacters(in: .whitespacesAndNewlines)
      }
      return Result(exitCode: process.terminationStatus, output: text(output), error: text(error))
    }.value
  }
}
