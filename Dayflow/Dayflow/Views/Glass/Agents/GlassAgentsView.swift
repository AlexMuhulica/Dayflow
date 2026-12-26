//
//  GlassAgentsView.swift
//  Dayflow
//
//  The agents page in the glass look: the day as a dial, its numbers in the inspector.
//  AgentPlayback reads the sessions, its own page can be shown instead.
//

import SwiftUI

struct GlassAgentsView: View {
  @ObservedObject private var host = AgentPlaybackHost.shared
  @ObservedObject private var store = AgentDayStore.shared
  @Binding var showsOriginalPage: Bool
  @AppStorage("glassShowsAgentsInspector") private var showsInspector = true
  @AppStorage("agentsHighlightsWaiting") private var highlightsWaiting = true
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
      .onChange(of: store.key) { selection = nil }
  }

  // MARK: Page

  @ViewBuilder
  private var page: some View {
    if let day = store.day, !day.sessions.isEmpty {
      TimelineView(.everyMinute) { context in
        GlassAgentDial(
          day: day, color: store.color(of:), highlightsWaiting: highlightsWaiting,
          currentHour: store.isToday ? hour(of: context.date) : nil, selection: $selection)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(maxWidth: 860, maxHeight: 860)
      .safeAreaInset(edge: .bottom, spacing: 0) { footer(day) }
    } else if store.isUnreadable {
      ContentUnavailableView {
        Label("This day can't be shown", systemImage: "exclamationmark.triangle")
      } description: {
        Text("AgentPlayback may have changed how it stores its data.")
      } actions: {
        Button("Show AgentPlayback's page") { showsOriginalPage = true }
      }
    } else if store.isToday, let error = host.error {
      ContentUnavailableView {
        Label("We couldn’t start Agents", systemImage: "exclamationmark.triangle")
      } description: {
        Text(error).textSelection(.enabled)
      } actions: {
        Button("Try again") { host.start() }
        Link("Install Node.js", destination: URL(string: "https://nodejs.org/en/download")!)
      }
    } else if store.loadedKey != store.key || (store.day == nil && isReading) {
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

  /// Today is read when the server starts, older days one after the other afterwards.
  private var isReading: Bool {
    guard host.error == nil else { return false }
    return store.isToday ? !host.isReady : store.index.isPartial
  }

  private func footer(_ day: AgentDay) -> some View {
    HStack(spacing: 16) {
      if day.waiting > 0, highlightsWaiting {
        legend("Working", isWaiting: false)
        legend("Waiting for you", isWaiting: true)
      }
    }
    .font(.caption)
    .foregroundStyle(.secondary)
    .frame(height: 16)
    .padding(.bottom, 14)
  }

  private func legend(_ title: LocalizedStringKey, isWaiting: Bool) -> some View {
    HStack(spacing: 6) {
      Canvas { context, size in
        let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4)
        context.fill(shape, with: .color(.secondary.opacity(isWaiting ? 0.25 : 1)))
        if isWaiting {
          context.clip(to: shape)
          for x in stride(from: -size.height, to: size.width, by: 5) {
            var line = Path()
            line.move(to: CGPoint(x: x, y: size.height))
            line.addLine(to: CGPoint(x: x + size.height, y: 0))
            context.stroke(line, with: .color(.secondary), lineWidth: 1.5)
          }
        }
      }
      .frame(width: 22, height: 8)
      Text(title)
    }
  }

  // MARK: Inspector

  @ViewBuilder
  private var inspector: some View {
    if let day = store.day, !day.sessions.isEmpty {
      GlassAgentInspector(
        day: day, session: day.sessions.first { $0.id == selection }, store: store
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
    if store.isToday, host.error == nil, !host.isReady {
      return String(localized: "Looking for new sessions…")
    }
    if store.index.isPartial, host.isReady { return String(localized: "Reading older days…") }
    guard let day = store.day, !day.sessions.isEmpty else { return "" }
    return String(localized: "Agent sessions: \(day.sessions.count)")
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
        Button("Look for new sessions", systemImage: "arrow.clockwise") { refresh() }
          .disabled(!host.isReady || isRefreshing)
        Toggle("Highlight waiting", systemImage: "hourglass", isOn: $highlightsWaiting)
        Divider()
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

  /// Hours since the midnight before 4 in the morning, like in the sessions.
  private func hour(of date: Date) -> Double {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    return hour < 4 ? hour + 24 : hour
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
