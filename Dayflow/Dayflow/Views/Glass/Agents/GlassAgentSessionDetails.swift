//
//  GlassAgentSessionDetails.swift
//  Dayflow
//
//  One session in the inspector: every message of the day with what came out of it.
//

import SwiftUI

struct GlassAgentSessionDetails: View {
  let session: AgentSession
  let close: () -> Void
  /// Long conversations have hundreds of messages.
  @State private var limit = 20

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top) {
        Text(session.title)
          .font(.title3.weight(.semibold))
          .lineLimit(4)
          .textSelection(.enabled)
        Spacer(minLength: 8)
        Button("Close", systemImage: "xmark", action: close)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .help("Close")
      }
      HStack(spacing: 6) {
        GlassAgentStatusSymbol(status: session.status)
        Text(session.status.title)
      }
      .font(.callout)
      Text(place).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
      HStack(spacing: 8) { GlassAgentSessionActions(session: session) }
        .labelStyle(.titleOnly)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }
    Divider()
    LazyVStack(alignment: .leading, spacing: 18) {
      Text("Messages").font(.title3.weight(.semibold))
      ForEach(session.turns.suffix(limit).reversed()) { GlassAgentTurn(turn: $0) }
      if session.turns.count > limit {
        Button("Show earlier messages") { limit += 40 }.buttonStyle(.borderless)
      }
    }
    if !session.files.isEmpty {
      Divider()
      files
    }
  }

  private var place: String {
    [
      agentProjectTitle(session.project), session.transcript.source.displayName,
      session.transcript.branch,
    ].compactMap { $0 }.joined(separator: " · ")
  }

  private var files: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Changed files").font(.title3.weight(.semibold))
      ForEach(session.files.suffix(12), id: \.self) { file in
        Button {
          NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)])
        } label: {
          Label(URL(fileURLWithPath: file).lastPathComponent, systemImage: "doc").lineLimit(1)
        }
        .buttonStyle(.plain)
        .font(.callout)
        .help(file)
      }
      if session.files.count > 12 {
        Text("and \(session.files.count - 12) more").font(.callout).foregroundStyle(.secondary)
      }
    }
  }
}

private struct GlassAgentTurn: View {
  let turn: AgentTranscript.Turn
  @State private var isOpen = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(turn.askedAt.formatted(date: .omitted, time: .shortened))
        if turn.worked >= 60 {
          Text(verbatim: "·")
          Text(LocalizedDuration.string(turn.worked, style: .abbreviated))
        }
        if let outcome {
          Text(verbatim: "·")
          Text(outcome)
        }
      }
      .font(.caption)
      .monospacedDigit()
      .foregroundStyle(.secondary)
      Text(turn.prompt)
        .font(.callout.weight(.semibold))
        .lineLimit(isOpen ? nil : 3)
      if !turn.reply.isEmpty {
        if isOpen {
          Text(AgentTranscript.markdown(turn.reply)).font(.callout).textSelection(.enabled)
        } else {
          Text(AgentTranscript.gist(of: turn.reply, isQuestion: turn.outcome == .question))
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(3)
        }
        Button(isOpen ? "Show less" : "Show whole answer") { isOpen.toggle() }
          .buttonStyle(.borderless)
          .font(.callout)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
  }

  private var outcome: String? {
    switch turn.outcome {
    case .failed: AgentSession.Status.failed.title
    case .interrupted: AgentSession.Status.interrupted.title
    case .open, .answered, .question: nil
    }
  }
}
