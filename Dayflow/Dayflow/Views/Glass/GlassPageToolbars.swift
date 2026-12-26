//
//  GlassPageToolbars.swift
//  Dayflow
//
//  What the pages put into the window's toolbar in the glass look.
//

import SwiftUI

/// Back and forward through days or weeks, at the leading edge like in Calendar.
struct GlassPeriodToolbar: ToolbarContent {
  let canGoForward: Bool
  let previous: () -> Void
  let next: () -> Void

  var body: some ToolbarContent {
    ToolbarItemGroup(placement: .navigation) {
      Button("Previous", systemImage: "chevron.left", action: previous)
        .help("Previous")
      Button("Next", systemImage: "chevron.right", action: next)
        .help("Next")
        .disabled(!canGoForward)
    }
  }
}

extension DailyView {
  @ToolbarContentBuilder
  var glassDailyToolbar: some ToolbarContent {
    GlassPeriodToolbar(
      canGoForward: canNavigateForward(from: selectedDate),
      previous: { shiftDate(by: -1) }, next: { shiftDate(by: 1) })
    ToolbarItemGroup(placement: .primaryAction) {
      if hasPersistedStandupEntry {
        Button(action: copyStandupUpdateToClipboard) {
          Label(
            "Copy standup update",
            systemImage: standupCopyState == .copied ? "checkmark" : "doc.on.doc"
          )
          .contentTransition(.symbolEffect(.replace))
        }
        .help("Copy standup update")
      }
      Button(action: regenerateStandupFromTimeline) {
        if standupRegenerateState == .regenerating {
          ProgressView().controlSize(.small)
        } else {
          Label(regenerateButtonLabel, systemImage: glassRegenerateSymbol)
            .contentTransition(.symbolEffect(.replace))
        }
      }
      .disabled(!canRegenerateStandup)
      .help(regenerateButtonHelpText)
      Button("Daily recap provider", systemImage: "sparkles") {
        if !isShowingProviderPicker { refreshProviderAvailability() }
        isShowingProviderPicker.toggle()
      }
      .help("Daily recap provider: \(dailyRecapProvider.selectionLabel)")
      .disabled(standupRegenerateState == .regenerating)
      .popover(isPresented: $isShowingProviderPicker, arrowEdge: .bottom) {
        dailyProviderPicker(scale: 1)
          .padding(16)
          .frame(width: 312)
          .resolveDayflowTheme()
      }
    }
  }

  private var glassRegenerateSymbol: String {
    switch standupRegenerateState {
    case .regenerated: return "checkmark"
    case .noData: return "exclamationmark.circle"
    default: return "arrow.clockwise"
    }
  }
}

extension ChatView {
  @ToolbarContentBuilder
  var glassChatToolbar: some ToolbarContent {
    if isUnlocked {
      ToolbarItem(placement: .primaryAction) {
        Button("New chat", systemImage: "square.and.pencil") { resetConversation() }
          .help("Start a new chat (this one is saved in history)")
          .disabled(chatService.messages.isEmpty)
      }
      GlassToolbarGap()
      ToolbarItemGroup(placement: .primaryAction) {
        ForEach([GlassChatPanel.history, .memory, .debug]) { panel in
          Toggle(isOn: isShown(panel)) { Label(panel.title, systemImage: panel.symbol) }
            .help(panel.title)
        }
      }
    }
  }

  /// The three side panels share the one inspector.
  var glassChatPanel: Binding<Bool> {
    Binding(
      get: { showHistoryPanel || showMemoryPanel || chatService.showDebugPanel },
      set: { if !$0 { show(nil) } })
  }

  @ViewBuilder
  var glassChatInspector: some View {
    if showHistoryPanel {
      historyPanel
    } else if showMemoryPanel {
      memoryPanel
    } else if chatService.showDebugPanel {
      debugPanel
    }
  }

  private func isShown(_ panel: GlassChatPanel) -> Binding<Bool> {
    Binding(
      get: {
        switch panel {
        case .history: return showHistoryPanel
        case .memory: return showMemoryPanel
        case .debug: return chatService.showDebugPanel
        }
      },
      set: { show($0 ? panel : nil) })
  }

  private func show(_ panel: GlassChatPanel?) {
    showHistoryPanel = panel == .history
    showMemoryPanel = panel == .memory
    chatService.showDebugPanel = panel == .debug
    switch panel {
    case .history: chatService.refreshConversationList()
    case .memory:
      syncMemoryFromStoreIfNeeded()
      AnalyticsService.shared.capture("chat_memory_panel_opened")
    default: break
    }
  }
}

private enum GlassChatPanel: Identifiable {
  case history, memory, debug

  var id: Self { self }

  var title: String {
    switch self {
    case .history: return String(localized: "History")
    case .memory: return String(localized: "Memory")
    case .debug: return String(localized: "Debug Log")
    }
  }

  var symbol: String {
    switch self {
    case .history: return "clock.arrow.circlepath"
    case .memory: return "brain.head.profile"
    case .debug: return "ladybug"
    }
  }
}
