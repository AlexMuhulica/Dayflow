//
//  GlassAgentSessions.swift
//  Dayflow
//
//  The sessions of a day as a list: what was asked, what came out, and who has to go on.
//

import SwiftUI

struct GlassAgentSessions: View {
  let sessions: [AgentSession]
  let isToday: Bool
  let color: (String) -> Color
  @Binding var selection: String?

  private var groups: [(title: String, sessions: [AgentSession])] {
    let waiting = sessions.filter { $0.status == .needsAnswer || $0.status == .failed }
    let working = sessions.filter { $0.status == .working }
    let others = sessions.filter { !waiting.contains($0) && !working.contains($0) }
    guard isToday, !waiting.isEmpty || !working.isEmpty else {
      return [(String(localized: "Sessions"), sessions)]
    }
    return [
      (String(localized: "Needs you"), waiting), (String(localized: "Working right now"), working),
      (String(localized: "Finished"), others),
    ]
    .filter { !$0.1.isEmpty }
  }

  var body: some View {
    ForEach(groups, id: \.title) { group in
      VStack(alignment: .leading, spacing: 8) {
        GlassBriefHeading(title: group.title)
        VStack(spacing: 0) {
          ForEach(group.sessions) { session in
            if session.id != group.sessions.first?.id { Divider().padding(.leading, 44) }
            GlassAgentSessionRow(
              session: session, isToday: isToday, color: color(session.project),
              isSelected: selection == session.id
            ) {
              selection = selection == session.id ? nil : session.id
            }
          }
        }
        .modifier(GlassBriefCard())
      }
    }
  }
}

private struct GlassAgentSessionRow: View {
  @Environment(\.dayflowTheme) private var theme
  let session: AgentSession
  let isToday: Bool
  let color: Color
  let isSelected: Bool
  let select: () -> Void
  @State private var isHovered = false

  var body: some View {
    Button(action: select) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        GlassAgentStatusSymbol(status: session.status).frame(width: 16)
        VStack(alignment: .leading, spacing: 5) {
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(session.title).font(.body.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            time.font(.callout).foregroundStyle(.secondary).monospacedDigit()
          }
          if let prompt = session.turns.last?.prompt {
            line(
              String(localized: "You"),
              prompt.split(whereSeparator: \.isNewline).joined(separator: " ")
            )
            .foregroundStyle(.secondary)
            .lineLimit(1)
          }
          if !session.gist.isEmpty {
            line(session.transcript.source == .claude ? "Claude" : "Codex", session.gist)
              .lineLimit(2)
          }
          HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(facts).lineLimit(1)
          }
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }
      .multilineTextAlignment(.leading)
      .padding(.vertical, 12)
      .padding(.horizontal, 16)
      .background(
        isSelected ? theme.accent.opacity(0.14) : .primary.opacity(isHovered ? 0.04 : 0)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .contextMenu { GlassAgentSessionActions(session: session) }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func line(_ speaker: String, _ text: String) -> some View {
    (Text(verbatim: speaker + "  ").fontWeight(.medium) + Text(verbatim: text)).font(.callout)
  }

  @ViewBuilder
  private var time: some View {
    if isToday {
      TimelineView(.everyMinute) { context in
        // The clocks of both can differ by a moment, and "in 0 seconds" would be odd.
        if context.date.timeIntervalSince(session.lastActivity) < 60 {
          Text("just now")
        } else {
          Text(
            session.lastActivity.formatted(
              .relative(presentation: .numeric, unitsStyle: .abbreviated)))
        }
      }
    } else {
      Text(session.lastActivity.formatted(date: .omitted, time: .shortened))
    }
  }

  private var facts: String {
    [
      agentProjectTitle(session.project),
      String(localized: "Messages: \(session.turns.count)"),
      session.worked < 60
        ? nil
        : String(
          localized: "Worked for \(LocalizedDuration.string(session.worked, style: .abbreviated))"),
      session.files.isEmpty ? nil : String(localized: "Files changed: \(session.files.count)"),
    ].compactMap { $0 }.joined(separator: " · ")
  }
}

struct GlassAgentStatusSymbol: View {
  let status: AgentSession.Status

  var body: some View {
    Image(systemName: symbol)
      .foregroundStyle(color)
      .symbolEffect(.pulse, isActive: status == .working)
      .help(status.title)
      .accessibilityLabel(status.title)
  }

  private var symbol: String {
    switch status {
    case .needsAnswer: "questionmark.bubble.fill"
    case .working: "ellipsis.circle.fill"
    case .failed: "exclamationmark.triangle.fill"
    case .interrupted: "stop.circle"
    case .done: "checkmark.circle.fill"
    }
  }

  private var color: Color {
    switch status {
    case .needsAnswer: .orange
    case .working: .blue
    case .failed: .red
    case .interrupted: .secondary
    case .done: .green
    }
  }
}

extension AgentSession.Status {
  var title: String {
    switch self {
    case .needsAnswer: String(localized: "Asks you something")
    case .working: String(localized: "Working")
    case .failed: String(localized: "Stopped with an error")
    case .interrupted: String(localized: "Interrupted")
    case .done: String(localized: "Finished")
    }
  }
}

/// What can be done with a session, in its context menu and in the inspector.
struct GlassAgentSessionActions: View {
  let session: AgentSession

  var body: some View {
    if let app = Self.codeApp(of: session.transcript) {
      Button("Go to \(app.name)", systemImage: "arrow.up.forward.app") {
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
      }
    } else {
      Button("Open session", systemImage: "arrow.up.forward.app") {
        AgentThreadOpener.open(
          source: session.transcript.source, sessionPath: session.transcript.path)
      }
    }
    if let folder = session.transcript.folder, FileManager.default.fileExists(atPath: folder) {
      Button("Show folder", systemImage: "folder") {
        NSWorkspace.shared.open(URL(fileURLWithPath: folder))
      }
    }
  }

  /// T3 Code has no links to its threads that work from outside, so it only comes to the front.
  private static func codeApp(of transcript: AgentTranscript) -> (name: String, url: URL)? {
    guard transcript.app == "t3-code",
      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.t3tools.t3code")
    else { return nil }
    return ("T3 Code", url)
  }
}

// MARK: - Text

func agentProjectTitle(_ project: String) -> String {
  project == "Other" ? String(localized: "Other") : project
}

func agentCost(_ dollars: Double) -> String {
  dollars.formatted(.currency(code: "USD").presentation(.narrow))
}
