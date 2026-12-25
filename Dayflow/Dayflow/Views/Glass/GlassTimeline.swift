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
      .inspector(isPresented: glassInspectorPresented) {
        GeometryReader { geo in
          switch timelineMode {
          case .day: dayTimelineInspectorContent(geo: geo)
          case .week: weekTimelineInspectorContent(geo: geo)
          }
        }
        .inspectorColumnWidth(min: 340, ideal: 358, max: 420)
      }
      .navigationTitle(timelineTitleText)
      .navigationSubtitle(timelineTrackedMinutesParts.bold + timelineTrackedMinutesParts.rest)
      .toolbar { glassTimelineToolbar }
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

  @ToolbarContentBuilder
  private var glassTimelineToolbar: some ToolbarContent {
    GlassPeriodToolbar(
      canGoForward: canNavigateTimelineForward,
      previous: { navigateTimeline(to: previousTimelineDate(), method: "prev") },
      next: { navigateTimeline(to: nextTimelineDate(), method: "next") })
    ToolbarItem(placement: .principal) {
      Picker(
        "View", selection: Binding(get: { timelineMode }, set: { setTimelineMode($0) })
      ) {
        ForEach(TimelineMode.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
    }
    ToolbarItemGroup(placement: .primaryAction) {
      if shouldShowTodayButton {
        Button("Today") { navigateTimeline(to: timelineDisplayDate(from: Date()), method: "today") }
      }
      Button("Go to a day", systemImage: "calendar") { showTimelineCalendarPopover.toggle() }
        .help("Go to a day")
        .popover(isPresented: $showTimelineCalendarPopover, arrowEdge: .bottom) {
          TimelineCalendarPopover(
            isPresented: $showTimelineCalendarPopover, selectedDate: selectedDate,
            canSelectFutureDates: false, highlightsSelectedWeek: timelineMode == .week
          ) { date in
            navigateTimeline(to: date, method: "picker")
            showTimelineCalendarPopover = false
          }
        }
      if dailyBrief.isFeatureEnabled {
        Button("Open today's brief", systemImage: "sun.horizon") {
          dailyBrief.present(source: "manual")
        }
        .help("Open today's brief")
      }
      GlassTimelineMenu(copyState: copyTimelineState, copy: copyTimelineToClipboard) {
        showCategoryEditor = true
      }
    }
    GlassToolbarGap()
    ToolbarItem(placement: .primaryAction) { GlassRecordingButton() }
    GlassToolbarGap()
    ToolbarItem(placement: .primaryAction) {
      Button("Inspector", systemImage: "sidebar.trailing") {
        withAnimation { glassInspectorPresented.wrappedValue.toggle() }
      }
      .help("Show or hide the summary")
      .disabled(timelineMode == .week && selectedActivity == nil)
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
