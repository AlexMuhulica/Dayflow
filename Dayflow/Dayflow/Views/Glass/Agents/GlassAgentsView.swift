//
//  GlassAgentsView.swift
//  Dayflow
//
//  The agents page in the glass look: what your agents did, and which of them need you.
//  AgentPlayback counts the tokens and the code, its own page can be shown instead.
//

import SwiftUI

struct GlassAgentsView: View {
  @ObservedObject private var host = AgentPlaybackHost.shared
  @ObservedObject private var store = AgentDayStore.shared
  @ObservedObject private var sessionStore = AgentSessionStore.shared
  @Binding var showsOriginalPage: Bool
  @AppStorage("glassShowsAgentsInspector") private var showsInspector = true
  @State private var selection: String?
  @State private var showsCalendar = false
  @State private var isRefreshing = false
  @State private var inspectorWidth = GlassColumnWidth(340)

  var body: some View {
    page
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .modifier(
        GlassSteadyWidth(isColumnShown: showsInspector, column: inspectorWidth, edge: .leading)
      )
      .modifier(GlassSteadySidebar())
      .inspector(isPresented: $showsInspector) {
        inspector
          .onGeometryChange(for: CGFloat.self) {
            $0.size.width
          } action: { width in
            if width >= 300 { inspectorWidth.width = width }
          }
          .inspectorColumnWidth(min: 300, ideal: 340, max: 420)
      }
      .navigationTitle(title)
      .navigationSubtitle(subtitle)
      .toolbar { toolbar }
      .background(WindowReader { host.dashboardWindow = $0 })
      .task(id: host.origin) { await store.follow(server: host.origin) }
      .task(id: store.key) { await sessionStore.follow(day: day) }
      .onChange(of: store.key) { selection = nil }
      .onChange(of: selection) { if selection != nil { withAnimation { showsInspector = true } } }
  }

  /// From 4 in the morning to 4 in the morning, like in the timeline.
  private var day: Range<Date> {
    let calendar = Calendar.current
    let noon = store.date
    let start = calendar.date(bySettingHour: 4, minute: 0, second: 0, of: noon) ?? noon
    return start..<(calendar.date(byAdding: .day, value: 1, to: start) ?? noon)
  }

  private var isLoaded: Bool { sessionStore.loadedDay == day.lowerBound }
  private var sessions: [AgentSession] { isLoaded ? sessionStore.sessions : [] }

  // MARK: Page

  @ViewBuilder
  private var page: some View {
    if !sessions.isEmpty {
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          GlassAgentSessions(
            sessions: sessions, isToday: store.isToday, color: store.color(of:),
            selection: $selection)
          VStack(alignment: .leading, spacing: 8) {
            GlassBriefHeading(title: String(localized: "Course of the day"))
            TimelineView(.everyMinute) { context in
              GlassAgentTimeline(
                sessions: sessions, now: store.isToday ? context.date : nil,
                color: store.color(of:), selection: $selection)
            }
          }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 32)
      }
      .glassScrollEdge()
    } else if !isLoaded {
      VStack(spacing: 12) {
        ProgressView().controlSize(.small)
        Text("Reading the sessions of your agents…").foregroundStyle(.secondary)
      }
    } else {
      ContentUnavailableView(
        "No agents on this day", systemImage: "cpu",
        description: Text("Sessions with Claude Code and Codex on this Mac show up here."))
    }
  }

  // MARK: Inspector

  @ViewBuilder
  private var inspector: some View {
    if !sessions.isEmpty {
      GlassAgentInspector(
        sessions: sessions, day: store.loadedKey == store.key ? store.day : nil,
        session: sessions.first { $0.id == selection }, store: store, host: host
      ) { selection = nil }
    } else {
      Color.clear
    }
  }

  // MARK: Toolbar

  private var title: String {
    let day = store.date.formatted(.dateTime.day().month(.abbreviated))
    return store.isToday
      ? String(localized: "Today, \(day)")
      : store.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
  }

  private var subtitle: String {
    let count = { (status: AgentSession.Status) in sessions.count { $0.status == status } }
    let parts = [
      count(.needsAnswer) > 0 ? String(localized: "Waiting for you: \(count(.needsAnswer))") : nil,
      count(.working) > 0 ? String(localized: "Working: \(count(.working))") : nil,
    ].compactMap { $0 }
    if !parts.isEmpty { return parts.joined(separator: " · ") }
    return sessions.isEmpty ? "" : String(localized: "Agent sessions: \(sessions.count)")
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .navigation) {
      Button("Previous", systemImage: "chevron.left") { store.move(by: -1) }
        .help("Previous")
        .disabled(!store.canGoBack)
      Button("Next", systemImage: "chevron.right") { store.move(by: 1) }
        .help("Next")
        .disabled(store.isToday)
    }
    ToolbarItemGroup(placement: .primaryAction) {
      if !store.isToday {
        Button("Today") { store.go(to: .now.addingTimeInterval(-4 * 3600)) }
      }
      Button("Go to a day", systemImage: "calendar") { showsCalendar.toggle() }
        .help("Go to a day")
        .popover(isPresented: $showsCalendar, arrowEdge: .bottom) {
          TimelineCalendarPopover(
            isPresented: $showsCalendar, selectedDate: store.date,
            canSelectFutureDates: false, highlightsSelectedWeek: false
          ) { date in
            store.go(to: date)
            showsCalendar = false
          }
        }
      Menu {
        Button("Count tokens again", systemImage: "arrow.clockwise") { refresh() }
          .disabled(!host.isReady || isRefreshing)
        Button("Show AgentPlayback's page", systemImage: "opticaldisc") {
          showsOriginalPage = true
        }
      } label: {
        Label("More", systemImage: "ellipsis")
      }
      .menuIndicator(.hidden)
      .help("More")
    }
    GlassToolbarGap()
    ToolbarItem(placement: .primaryAction) {
      Button("Inspector", systemImage: "sidebar.trailing") {
        withAnimation { showsInspector.toggle() }
      }
      .help("Show or hide the summary")
    }
  }

  private func refresh() {
    guard let server = host.origin else { return }
    isRefreshing = true
    Task {
      await store.refresh(server: server)
      isRefreshing = false
    }
  }
}

/// The host stops the server when the page's window is out of sight.
private struct WindowReader: NSViewRepresentable {
  let found: (NSWindow?) -> Void

  func makeNSView(context: Context) -> ReaderView { ReaderView() }
  func updateNSView(_ view: ReaderView, context: Context) { view.found = found }

  final class ReaderView: NSView {
    var found: ((NSWindow?) -> Void)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let window { found?(window) }
    }
  }
}
