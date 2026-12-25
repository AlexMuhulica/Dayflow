//
//  GlassChat.swift
//  Dayflow
//
//  The input of the chat in the glass look: one piece of glass that floats over the messages.
//

import SwiftUI

/// The surface of the chat's input.
struct ChatComposerSurface: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let border: Color
  let isFocused: Bool

  func body(content: Content) -> some View {
    if theme.isGlass {
      content.background(DayflowGlass(shape: RoundedRectangle(cornerRadius: 18)))
    } else {
      content
        .background(
          RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(theme.inputFill)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(border, lineWidth: isFocused ? 1.2 : 1)
        )
        .shadow(color: theme.summaryCardShadow, radius: 14, x: 0, y: 6)
    }
  }
}

struct GlassSendButton: View {
  let action: () -> Void

  var body: some View {
    Button("Send", systemImage: "arrow.up", action: action)
      .labelStyle(.iconOnly)
      .buttonStyle(.borderedProminent)
      .buttonBorderShape(.circle)
      .controlSize(.large)
      .fontWeight(.semibold)
      .help("Send")
  }
}

extension ChatView {
  /// Which AI answers. One that isn't set up can't be picked.
  var glassProviderMenu: some View {
    Menu {
      ForEach(DashboardChatProvider.allCases, id: \.self) { provider in
        Toggle(
          isOn: Binding(
            get: { provider == selectedProvider }, set: { _ in handleProviderSelection(provider) })
        ) { Text(name(provider)) }
        .disabled(!isProviderAvailable(provider))
      }
    } label: {
      Label(name(selectedProvider), systemImage: "sparkles")
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .fixedSize()
    .help(providerToggleHelpText)
  }

  private func name(_ provider: DashboardChatProvider) -> String {
    switch provider {
    case .gemini: return String(localized: "Gemini")
    case .codex: return String(localized: "Codex")
    case .claude: return String(localized: "Claude")
    }
  }
}
