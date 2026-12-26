//
//  GlassTimeline.swift
//  Dayflow
//
//  The timeline in the glass look. Everything that acts on the day is in the toolbar, details
//  are in the system's inspector.
//

import SwiftUI

extension MainView {
  var glassTimeline: some View {
    timelineContent
      .padding(.horizontal, 12)
      .padding(.top, 8)
      .overlay(alignment: .bottom) { glassReviewButton }
      .modifier(
        GlassSteadyWidth(
          isColumnShown: glassInspectorPresented.wrappedValue, column: glassInspectorWidth,
          edge: .leading)
      )
      .modifier(GlassSteadySidebar())
      .inspector(isPresented: glassInspectorPresented) {
        GeometryReader { geo in
          switch timelineMode {
          case .day: dayTimelineInspectorContent(geo: geo)
          case .week: weekTimelineInspectorContent(geo: geo)
          }
        }
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: { width in
          if width >= 340 { glassInspectorWidth.width = width }
        }
        .inspectorColumnWidth(min: 340, ideal: 358, max: 420)
      }
      .navigationTitle(timelineTitleText)
      .navigationSubtitle(timelineTrackedMinutesParts.bold + timelineTrackedMinutesParts.rest)
      .modifier(glassTimelineBar)
  }

  private var glassInspectorPresented: Binding<Bool> {
    Binding(
      get: {
        timelineMode == .week
          ? isWeekTimelineInspectorVisible : showsGlassInspector || selectedActivity != nil
      },
      set: { shown in
        if timelineMode == .day { showsGlassInspector = shown }
        if !shown, selectedActivity != nil { clearTimelineSelection() }
      })
  }

  @ViewBuilder
  private var glassReviewButton: some View {
    if timelineMode == .day, cardsToReviewPromptCount > 0 {
      Button("Review cards", systemImage: "rectangle.stack") { showTimelineReview = true }
        .buttonStyle(GlassFloatingButtonStyle())
        .padding(.bottom, 16)
        .transition(.opacity)
    }
  }

  private var glassTimelineBar: GlassTimelineBar {
    let actions = glassTimelineActions
    actions.previous = { navigateTimeline(to: previousTimelineDate(), method: "prev") }
    actions.next = { navigateTimeline(to: nextTimelineDate(), method: "next") }
    actions.today = { navigateTimeline(to: timelineDisplayDate(from: Date()), method: "today") }
    actions.go = { navigateTimeline(to: $0, method: "picker") }
    actions.setMode = { setTimelineMode($0) }
    actions.openBrief = { dailyBrief.present(source: "manual") }
    actions.copy = { copyTimelineToClipboard() }
    actions.editCategories = { showCategoryEditor = true }
    actions.toggleInspector = { withAnimation { glassInspectorPresented.wrappedValue.toggle() } }
    return GlassTimelineBar(
      mode: timelineMode, date: selectedDate, canGoForward: canNavigateTimelineForward,
      showsToday: shouldShowTodayButton, showsBrief: dailyBrief.isFeatureEnabled,
      copyState: copyTimelineState,
      canToggleInspector: timelineMode == .day || selectedActivity != nil, actions: actions)
  }
}

/// What the toolbar's buttons do. An object, so that the toolbar can tell that nothing changed.
@MainActor
final class GlassTimelineActions {
  var previous: () -> Void = {}
  var next: () -> Void = {}
  var today: () -> Void = {}
  var go: (Date) -> Void = { _ in }
  var setMode: (TimelineMode) -> Void = { _ in }
  var openBrief: () -> Void = {}
  var copy: () -> Void = {}
  var editCategories: () -> Void = {}
  var toggleInspector: () -> Void = {}
}

/// The toolbar only gets plain values. With closures it would be new for SwiftUI after every
/// change of the main view, and laying out a toolbar takes longer than a frame.
private struct GlassTimelineBar: ViewModifier {
  let mode: TimelineMode
  let date: Date
  let canGoForward: Bool
  let showsToday: Bool
  let showsBrief: Bool
  let copyState: TimelineCopyState
  let canToggleInspector: Bool
  let actions: GlassTimelineActions
  @State private var showsCalendar = false

  func body(content: Content) -> some View {
    content.toolbar { items }
  }

  @ToolbarContentBuilder
  private var items: some ToolbarContent {
    GlassPeriodToolbar(
      canGoForward: canGoForward, previous: { actions.previous() }, next: { actions.next() })
    ToolbarItem(placement: .principal) {
      Picker("View", selection: Binding(get: { mode }, set: { actions.setMode($0) })) {
        ForEach(TimelineMode.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
    }
    ToolbarItemGroup(placement: .primaryAction) {
      if showsToday {
        Button("Today") { actions.today() }
      }
      Button("Go to a day", systemImage: "calendar") { showsCalendar.toggle() }
        .help("Go to a day")
        .popover(isPresented: $showsCalendar, arrowEdge: .bottom) {
          TimelineCalendarPopover(
            isPresented: $showsCalendar, selectedDate: date,
            canSelectFutureDates: false, highlightsSelectedWeek: mode == .week
          ) { date in
            actions.go(date)
            showsCalendar = false
          }
        }
      if showsBrief {
        Button("Open today's brief", systemImage: "sun.horizon") { actions.openBrief() }
          .help("Open today's brief")
      }
      GlassTimelineMenu(copyState: copyState, copy: { actions.copy() }) { actions.editCategories() }
    }
    GlassToolbarGap()
    ToolbarItem(placement: .primaryAction) { GlassRecordingButton() }
    GlassToolbarGap()
    ToolbarItem(placement: .primaryAction) {
      Button("Inspector", systemImage: "sidebar.trailing") { actions.toggleInspector() }
        .help("Show or hide the summary")
        .disabled(!canToggleInspector)
    }
  }
}

/// What is needed less often than the rest of the toolbar.
private struct GlassTimelineMenu: View {
  @ObservedObject private var shield = PrivacyShield.shared
  let copyState: TimelineCopyState
  let copy: () -> Void
  let editCategories: () -> Void

  var body: some View {
    Menu {
      Button("Copy timeline", systemImage: "doc.on.doc", action: copy)
      Button("Edit categories…", systemImage: "tag", action: editCategories)
      Divider()
      Toggle(
        isOn: Binding(get: { shield.showsOn }, set: { _ in shield.toggleTapped() })
      ) {
        Label("Privacy shield", systemImage: "shield.lefthalf.filled")
      }
    } label: {
      Label("More", systemImage: copyState == .copied ? "checkmark" : "ellipsis")
        .contentTransition(.symbolEffect(.replace))
    }
    .menuIndicator(.hidden)
    .help("More")
  }
}
