//
//  DayflowTheme+Glass.swift
//  Dayflow
//
//  The palettes of the glass look: neutral greys and hairlines on frosted glass, with
//  Dayflow's orange kept for what is selected and for the main action.
//

import SwiftUI

extension DayflowTheme {
  static let glassLight = DayflowTheme.light.glass(
    GlassTones(
      ink: Color(hex: "1D1D1F"), inkSoft: Color(hex: "55555A"), inkFaint: Color(hex: "6E6E73"),
      inkFaintest: Color(hex: "86868B"),
      accent: Color(hex: "F0722F"), accentText: Color(hex: "D9591A"),
      fill: Color.white.opacity(0.62), recess: Color.black.opacity(0.055),
      hairline: Color.black.opacity(0.08), solid: Color(hex: "F7F5F6"),
      windowBackground: AnyShapeStyle(
        LinearGradient(
          stops: [
            .init(color: Color(hex: "B9D3FB"), location: 0),
            .init(color: Color(hex: "D9CFF7"), location: 0.42),
            .init(color: Color(hex: "FFD0B4"), location: 1),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)),
      panel: Color.white.opacity(0.72), panelBorder: Color.white.opacity(0.85)))

  static let glassDark = DayflowTheme.dark.glass(
    GlassTones(
      ink: Color.white.opacity(0.95), inkSoft: Color.white.opacity(0.72),
      inkFaint: Color.white.opacity(0.6), inkFaintest: Color.white.opacity(0.48),
      accent: Color(hex: "FF8A4C"), accentText: Color(hex: "FF9A66"),
      fill: Color.white.opacity(0.09), recess: Color.black.opacity(0.24),
      hairline: Color.white.opacity(0.13), solid: Color(hex: "262733"),
      windowBackground: AnyShapeStyle(
        LinearGradient(
          stops: [
            .init(color: Color(hex: "1E2A45"), location: 0),
            .init(color: Color(hex: "29264A"), location: 0.5),
            .init(color: Color(hex: "452B45"), location: 1),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)),
      panel: Color(hex: "181A28").opacity(0.55), panelBorder: Color.white.opacity(0.12)))

  private struct GlassTones {
    let ink, inkSoft, inkFaint, inkFaintest: Color
    let accent, accentText: Color
    /// Raised above the panel, sunk into it, and the line around both.
    let fill, recess, hairline: Color
    /// What the panel looks like when nothing may shine through.
    let solid: Color
    let windowBackground: AnyShapeStyle
    let panel, panelBorder: Color
  }

  /// Everything not named here keeps its classic value, above all the colors of charts.
  private func glass(_ tones: GlassTones) -> DayflowTheme {
    var theme = self
    theme.isGlass = true

    theme.windowBackground = tones.windowBackground
    theme.panelFill = AnyShapeStyle(tones.panel)
    theme.panelBorder = tones.panelBorder
    theme.panelShadow = Color.black.opacity(isDark ? 0.3 : 0.1)
    theme.panelInnerGlow = .clear
    theme.panelSolid = tones.solid

    theme.sidebarSelectedFill = Self.flat(tones.accent.opacity(isDark ? 0.24 : 0.15))
    theme.sidebarSelectedBorder = .clear
    theme.sidebarSelectedShadow = .clear
    theme.sidebarLabel = tones.inkSoft
    theme.sidebarLabelActive = tones.accentText
    theme.sidebarIcon = tones.inkSoft
    theme.sidebarIconActive = tones.accentText

    theme.textPrimary = tones.ink
    theme.textSecondary = tones.inkSoft
    theme.textTertiary = tones.inkFaint
    theme.textMuted = tones.inkFaintest
    theme.accent = tones.accent
    theme.accentText = tones.accentText

    theme.controlFill = isDark ? Color.white.opacity(0.2) : Color.white.opacity(0.95)
    theme.controlBorder = isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.05)
    theme.controlText = tones.ink
    theme.segmentTrackFill = tones.recess
    theme.segmentTrackBorder = .clear
    theme.segmentInactiveText = tones.inkSoft
    theme.editButtonFill = tones.recess
    theme.editButtonBorder = .clear

    theme.chipFill = tones.fill
    theme.chipBorder = tones.hairline
    theme.chipText = tones.ink
    theme.hourLabel = tones.inkFaint
    theme.hourLabelFuture = tones.inkFaint.opacity(0.6)
    theme.hourLine = tones.hairline

    theme.cardFill = isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.85)
    theme.cardBorder = tones.hairline
    theme.cardTitle = tones.ink
    theme.cardTime = tones.inkFaint

    theme.rightPanelFill = isDark ? Color.white.opacity(0.05) : Color.white.opacity(0.5)
    theme.rightPanelBorder = tones.panelBorder.opacity(isDark ? 0.7 : 1)
    theme.rightPanelShadow = Color.black.opacity(isDark ? 0 : 0.05)
    theme.rightPanelDivider = tones.hairline
    theme.targetsFill = tones.fill
    theme.targetsBorder = tones.hairline
    theme.summaryCardFill = tones.fill
    theme.summaryCardBorder = tones.hairline
    theme.summaryCardShadow = .clear
    theme.summaryValue = tones.accentText

    theme.secondaryButtonFill = tones.recess
    theme.secondaryButtonBorder = .clear
    theme.secondaryButtonText = tones.ink
    // Darker than the accent, so white text on it stays readable.
    theme.primaryButtonFill = Color(hex: isDark ? "DD5F26" : "E5601A")
    theme.primaryButtonBorder = Color.white.opacity(0.3)

    theme.popoverFill = isDark ? tones.solid.opacity(0.55) : Color.white.opacity(0.55)
    theme.popoverBorder = tones.hairline
    theme.sheetCardFill = tones.fill
    theme.sheetCardBorder = tones.hairline
    theme.sheetPanelFill = tones.fill
    theme.sheetPanelBorder = tones.hairline
    theme.sheetInnerBoxFill = tones.recess
    theme.sheetInnerBoxBorder = .clear

    theme.dailyGridFill = tones.fill
    theme.dailyGridBorder = tones.hairline
    theme.dailyTotalsFill = tones.recess
    theme.dailyDistractionTrack = tones.recess
    theme.dailyDistractionTrackBorder = .clear
    theme.standupCardGradient = Self.flat(tones.fill)
    theme.standupCardBorder = tones.hairline
    theme.standupBlockersFill = tones.recess
    theme.standupBlockersBorder = .clear

    theme.inputFill = isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.75)
    theme.inputBorder = tones.hairline
    theme.chatSoftAccentFill = tones.accent.opacity(0.14)
    theme.chatSoftAccentBorder = tones.accent.opacity(0.25)
    theme.chatSidePanelFill = tones.solid
    theme.chatSidePanelHeaderFill = tones.recess
    theme.chatCodeFill = tones.recess
    return theme
  }

  private static func flat(_ color: Color) -> LinearGradient {
    LinearGradient(colors: [color], startPoint: .top, endPoint: .bottom)
  }
}
