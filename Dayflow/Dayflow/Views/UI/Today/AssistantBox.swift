//
//  AssistantBox.swift
//  Dayflow
//
//  The input line of the Today tab and the short conversation above it.
//

import SwiftUI

struct AssistantBox: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var assistant: AssistantStore

  private var hasDraft: Bool {
    !assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ForEach(assistant.messages) { message in
        if message.isUser { question(message) } else { answer(message) }
      }
      if assistant.isThinking {
        HStack(spacing: 8) {
          ProgressView().controlSize(.mini)
          Text("One moment…")
          Button("Cancel") { assistant.cancel() }
            .buttonStyle(.plain)
            .foregroundColor(theme.accent)
            .pointingHandCursor()
        }
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
      }
      input
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }

  private var input: some View {
    HStack(alignment: .bottom, spacing: 10) {
      TextField(
        "", text: $assistant.draft,
        prompt: Text("“I'm off on Friday” or “Move the essay to tomorrow at 10”")
          .foregroundColor(theme.textMuted),
        axis: .vertical
      )
      .textFieldStyle(.plain)
      .font(.custom("Figtree", size: 14))
      .foregroundColor(theme.textPrimary)
      .lineLimit(1...6)
      .onSubmit { assistant.sendDraft() }
      .accessibilityLabel(String(localized: "Tell Dayflow what should change"))
      .padding(.vertical, 5)
      if !assistant.messages.isEmpty, !assistant.isThinking {
        TaskIconButton(icon: "eraser", label: String(localized: "Clear the conversation")) {
          assistant.clear()
        }
      }
      if theme.isGlass {
        GlassSendButton { assistant.sendDraft() }
          .disabled(!hasDraft || assistant.isThinking)
      } else {
        Button {
          assistant.sendDraft()
        } label: {
          Image(systemName: "arrow.up")
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(theme.primaryButtonText)
            .frame(width: 28, height: 28)
            .background(Circle().fill(theme.primaryButtonFill))
        }
        .buttonStyle(.plain)
        .disabled(!hasDraft || assistant.isThinking)
        .opacity(hasDraft && !assistant.isThinking ? 1 : 0.4)
        .pointingHandCursor()
        .accessibilityLabel(String(localized: "Send"))
      }
    }
  }

  private func question(_ message: AssistantMessage) -> some View {
    Text(message.text)
      .font(.custom("Figtree", size: 13.5))
      .foregroundColor(theme.textSecondary)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func answer(_ message: AssistantMessage) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      if !message.text.isEmpty {
        Text(message.text)
          .font(.custom("Figtree", size: 14))
          .foregroundColor(message.isError ? .red : theme.textPrimary)
          .textSelection(.enabled)
      }
      ForEach(Array(message.done.enumerated()), id: \.offset) { _, line in
        Text(line)
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.textSecondary)
      }
      if message.canUndo {
        Button("Undo") { withAnimation(.easeOut(duration: 0.18)) { assistant.undo() } }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.accent)
          .pointingHandCursor()
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, 12)
    .overlay(alignment: .leading) {
      Capsule().fill(message.isError ? Color.red : theme.accent).frame(width: 2)
    }
  }
}
