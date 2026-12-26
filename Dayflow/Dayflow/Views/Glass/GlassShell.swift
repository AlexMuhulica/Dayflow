//
//  GlassShell.swift
//  Dayflow
//
//  The main window in the glass look: sidebar, page, toolbar and inspector from the system.
//

import AppKit
import SwiftUI

extension MainView {
  var glassShell: some View {
    GlassSplit {
      GlassSidebar(selection: $selectedIcon)
    } page: {
      glassPage
        // The minimums keep a page with much text from making the window taller than the screen.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
  }

  private var glassPage: some View {
    ZStack {
      switch selectedIcon {
      case .timeline: glassTimeline
      case .chat: ChatPanelView()
      case .agents: AgentPlaybackView()
      default: EmptyView()
      }
      glassPageWithoutInspector.modifier(GlassSteadySidebar())
    }
    .navigationTitle(selectedIcon.displayName)
    .onChange(of: selectedIcon == .flow, initial: true) { _, isFlow in
      DayflowDesignStore.shared.showsDarkPage = isFlow
    }
    .toolbarBackground(selectedIcon == .flow ? .hidden : .automatic, for: .windowToolbar)
  }

  private var glassPageWithoutInspector: some View {
    ZStack {
      switch selectedIcon {
      case .today: TodayView()
      case .tasks: TasksView()
      case .timeline, .chat, .agents, .flow: Color.clear.allowsHitTesting(false)
      case .daily: DailyView(selectedDate: $selectedDate)
      case .weekly: WeeklyView()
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
  }
}

private struct GlassSplit<Sidebar: View, Page: View>: View {
  @ViewBuilder let sidebar: Sidebar
  @ViewBuilder let page: Page
  @State private var state = GlassSidebarState(width: GlassColumnWidth(210))

  var body: some View {
    NavigationSplitView {
      sidebar
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: { width in
          if width >= 180 { state.width.width = width }
        }
        .background(SidebarObserver { state.isShown = $0 })
    } detail: {
      page.environment(\.glassSidebar, state)
    }
  }
}

/// Tells when the sidebar starts to slide. The split view's own binding only changes once it
/// has arrived.
private struct SidebarObserver: NSViewRepresentable {
  let onChange: (Bool) -> Void

  func makeNSView(context: Context) -> ObserverView { ObserverView() }
  func updateNSView(_ view: ObserverView, context: Context) { view.onChange = onChange }

  final class ObserverView: NSView {
    var onChange: ((Bool) -> Void)?
    private var observation: NSKeyValueObservation?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window != nil, observation == nil else { return }
      var ancestor = superview
      while let view = ancestor {
        if let controller = (view as? NSSplitView)?.delegate as? NSSplitViewController {
          let sidebar = controller.splitViewItems.first { $0.behavior == .sidebar }
          observation = sidebar?.observe(\.isCollapsed) { [weak self] item, _ in
            MainActor.assumeIsolated { self?.onChange?(!item.isCollapsed) }
          }
          // The window may open with the sidebar hidden.
          DispatchQueue.main.async { [weak self] in
            if let sidebar { self?.onChange?(!sidebar.isCollapsed) }
          }
          return
        }
        ancestor = view.superview
      }
    }
  }
}
