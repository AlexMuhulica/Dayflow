//
//  GlassShell.swift
//  Dayflow
//
//  The main window in the glass look: sidebar, page, toolbar and inspector from the system.
//

import SwiftUI

extension MainView {
  var glassShell: some View {
    NavigationSplitView {
      GlassSidebar(selection: $selectedIcon)
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
    } detail: {
      glassPage
        // The minimums keep a page with much text from making the window taller than the screen.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
  }

  @ViewBuilder
  private var glassPage: some View {
    ZStack {
      switch selectedIcon {
      case .today: TodayView()
      case .timeline: glassTimeline
      case .tasks: TasksView()
      case .flow: Color.clear
      case .daily: DailyView(selectedDate: $selectedDate)
      case .weekly: WeeklyView()
      case .chat: ChatPanelView()
      case .agents: AgentPlaybackView()
      case .bug: BugReportView()
      case .settings: SettingsView()
      }
      if flowAlive || selectedIcon == .flow {
        FlowView()
          .opacity(selectedIcon == .flow ? 1 : 0)
          .allowsHitTesting(selectedIcon == .flow)
          .accessibilityHidden(selectedIcon != .flow)
      }
    }
    .navigationTitle(selectedIcon.displayName)
    .onChange(of: selectedIcon == .flow, initial: true) { _, isFlow in
      DayflowDesignStore.shared.showsDarkPage = isFlow
    }
    .toolbarBackground(selectedIcon == .flow ? .hidden : .automatic, for: .windowToolbar)
  }
}
