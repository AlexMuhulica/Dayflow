//
//  GlassSheets.swift
//  Dayflow
//
//  What the classic look lays over the window opens as a sheet of the system in the glass look:
//  it covers the toolbar, has the right corners and closes with Escape.
//

import SwiftUI

extension MainView {
  func glassSheets<Content: View>(_ content: Content) -> some View {
    content
      .sheet(isPresented: inGlass($showCategoryEditor)) {
        GlassCategoryEditor()
          .environmentObject(categoryStore)
          .frame(width: 520, height: 540)
      }
      .sheet(isPresented: inGlass($showTimelineReview)) {
        TimelineReviewOverlay(isPresented: $showTimelineReview, selectedDate: selectedDate) {
          updateCardsToReviewCount()
          reviewSummaryRefreshToken &+= 1
        }
        .environmentObject(categoryStore)
        .frame(width: 720, height: 620)
      }
      .sheet(isPresented: inGlass($privacyShield.showUpgrade)) {
        PrivacyShieldUpgradeModal()
      }
      .sheet(
        isPresented: Binding(
          get: { theme.isGlass && dailyBrief.isPresented && goalFlowPresentation == nil },
          set: { if !$0, dailyBrief.isPresented { dailyBrief.dismiss() } })
      ) {
        DailyBriefOverlay()
          .frame(minWidth: 780, idealWidth: 940, minHeight: 520, idealHeight: 680)
      }
  }

  private func inGlass(_ isShown: Binding<Bool>) -> Binding<Bool> {
    Binding(
      get: { theme.isGlass && isShown.wrappedValue },
      set: { if theme.isGlass { isShown.wrappedValue = $0 } })
  }
}
