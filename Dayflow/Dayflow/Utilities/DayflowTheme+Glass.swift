//
//  DayflowTheme+Glass.swift
//  Dayflow
//
//  The palettes of the glass look: the system's label colors on a neutral frosted window.
//  Dayflow's orange is only for what is selected and for the one main action.
//

import SwiftUI

extension DayflowTheme {
  static let glassLight = DayflowTheme.light.glass(
    GlassTones(
      ink: Color(nsColor: .labelColor), inkSoft: Color(nsColor: .secondaryLabelColor),
      inkFaint: Color(nsColor: .secondaryLabelColor),
      inkFaintest: Color(nsColor: .tertiaryLabelColor),
      accent: Color(hex: "F0722F"), accentText: Color(hex: "D2541A"),
      card: Color.white.opacity(0.75), recess: Color.black.opacity(0.055),
      hairline: Color.black.opacity(0.08), solid: Color(hex: "F6F6F7"),
      window: Color(hex: "F6F6F7").opacity(0.86)))

  static let glassDark = DayflowTheme.dark.glass(
    GlassTones(
      ink: Color(nsColor: .labelColor), inkSoft: Color(nsColor: .secondaryLabelColor),
      inkFaint: Color(nsColor: .secondaryLabelColor),
      inkFaintest: Color(nsColor: .tertiaryLabelColor),
      accent: Color(hex: "FF8A4C"), accentText: Color(hex: "FF9A66"),
      card: Color.white.opacity(0.07), recess: Color.white.opacity(0.08),
      hairline: Color.white.opacity(0.1), solid: Color(hex: "1E1E20"),
      window: Color(hex: "1E1E20").opacity(0.8)))

  private struct GlassTones {
    let ink, inkSoft, inkFaint, inkFaintest: Color
    let accent, accentText: Color
    /// Raised above the page, sunk into it, and the line between things.
    let card, recess, hairline: Color
    /// What the page looks like when nothing may shine through.
    let solid: Color
    /// Laid over the blurred desktop.
    let window: Color
  }

  /// Everything not named here keeps its classic value, above all the colors of charts.
  private func glass(_ tones: GlassTones) -> DayflowTheme {
    var theme = self
    theme.isGlass = true

    theme.windowBackground = AnyShapeStyle(tones.window)
    theme.panelFill = AnyShapeStyle(Color.clear)
    theme.panelBorder = .clear
    theme.panelShadow = .clear
    theme.panelInnerGlow = .clear
    theme.panelSolid = tones.solid

    theme.textPrimary = tones.ink
    theme.textSecondary = tones.inkSoft
    theme.textTertiary = tones.inkFaint
    theme.textMuted = tones.inkFaintest
    theme.accent = tones.accent
    theme.accentText = tones.accentText

    theme.controlFill = isDark ? Color.white.opacity(0.18) : Color.white
    theme.controlBorder = .clear
    theme.controlInnerGlow = .clear
    theme.controlText = tones.ink
    theme.segmentTrackFill = tones.recess
    theme.segmentTrackBorder = .clear
    theme.segmentInactiveText = tones.inkSoft
    theme.editButtonFill = tones.recess
    theme.editButtonBorder = .clear
    theme.editButtonInnerGlow = .clear

    theme.chipFill = tones.recess
    theme.chipBorder = .clear
    theme.chipText = tones.ink
    theme.hourLabel = tones.inkFaint
    theme.hourLabelFuture = tones.inkFaintest
    theme.hourLine = tones.hairline

    theme.cardFill = tones.card
    theme.cardBorder = tones.hairline
    theme.cardInnerGlow = .clear
    theme.cardTitle = tones.ink
    theme.cardTime = tones.inkFaint
    theme.cardFailedFill = tones.accent.opacity(0.12)
    theme.pausedCardGradient = Self.flat(tones.recess)
    theme.pausedCardText = tones.inkSoft

    theme.rightPanelFill = .clear
    theme.rightPanelBorder = .clear
    theme.rightPanelShadow = .clear
    theme.rightPanelDivider = tones.hairline
    theme.targetsFill = .clear
    theme.targetsBorder = .clear
    theme.targetsTrackFill = tones.recess
    theme.targetsTrackBorder = .clear
    theme.targetsBubbleFill = tones.solid
    theme.targetsBubbleBorder = tones.hairline
    theme.summaryCardFill = tones.card
    theme.summaryCardBorder = tones.hairline
    theme.summaryCardShadow = .clear
    theme.summaryCardInnerGlow = .clear
    theme.summaryValue = tones.ink
    theme.donutRingBackground = .clear
    theme.donutCenterFill = .clear
    theme.donutShadow = .clear

    theme.secondaryButtonFill = tones.recess
    theme.secondaryButtonBorder = .clear
    theme.secondaryButtonText = tones.ink
    // The same as the app's accent color. Darker than the text accent, so white text on it stays readable.
    theme.primaryButtonFill = Color(hex: isDark ? "E96A2C" : "E5601A")
    theme.primaryButtonBorder = .clear
    theme.primaryButtonInnerGlow = .clear

    theme.popoverFill = tones.solid
    theme.popoverBorder = tones.hairline
    theme.sheetOverlay = Color.black.opacity(isDark ? 0.45 : 0.25)
    theme.sheetCardFill = tones.card
    theme.sheetCardBorder = tones.hairline
    theme.sheetPanelFill = tones.card
    theme.sheetPanelBorder = tones.hairline
    theme.sheetInnerBoxFill = tones.recess
    theme.sheetInnerBoxBorder = .clear

    theme.dailyGridFill = tones.card
    theme.dailyGridBorder = tones.hairline
    theme.dailyTotalsFill = .clear
    theme.dailyEmptyCell = tones.recess
    theme.dailyDistractionTrack = tones.recess
    theme.dailyDistractionTrackBorder = .clear
    theme.standupCardGradient = Self.flat(tones.card)
    theme.standupCardBorder = tones.hairline
    theme.standupBlockersFill = .clear
    theme.standupBlockersBorder = .clear

    theme.inputFill = isDark ? Color.white.opacity(0.07) : Color.white.opacity(0.85)
    theme.inputBorder = tones.hairline
    theme.chatBackground = AnyShapeStyle(Color.clear)
    theme.chatSoftAccentFill = tones.accent.opacity(0.14)
    theme.chatSoftAccentBorder = .clear
    theme.chatSidePanelFill = tones.solid
    theme.chatSidePanelHeaderFill = .clear
    theme.chatCodeFill = tones.recess
    return theme
  }

  private static func flat(_ color: Color) -> LinearGradient {
    LinearGradient(colors: [color], startPoint: .top, endPoint: .bottom)
  }
}
