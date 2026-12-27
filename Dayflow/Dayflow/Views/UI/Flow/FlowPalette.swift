//
//  FlowPalette.swift
//  Dayflow
//
//  The colors of the Flow tab, which lies on a picture of its own: night over it in the dark
//  appearance, haze in the light one. The classic look is always dark here.
//

import SwiftUI

struct FlowPalette {
  let isDark: Bool

  /// Lies over the blurred picture.
  var veil: Color {
    isDark
      ? Color(red: 28 / 255, green: 44 / 255, blue: 54 / 255).opacity(0.62)
      : Color(hex: "FBF6F1").opacity(0.66)
  }

  /// Brightens the glass of the cards, which the picture would otherwise turn gray.
  var cardTint: Color { isDark ? .clear : .white.opacity(0.34) }

  // Text and symbols. Dark text needs more weight than white to read as well when it is faded.
  var ink: Color { isDark ? .white : Color(hex: "2B2623") }
  func ink(_ opacity: Double) -> Color {
    ink.opacity(isDark ? opacity : min(1, 0.32 + opacity * 0.68))
  }

  /// Areas that hold content, like fields and rows.
  func well(_ opacity: Double) -> Color {
    isDark ? .black.opacity(opacity) : .white.opacity(min(1, 0.22 + opacity * 1.4))
  }
  var goalRow: Color { isDark ? raised(0.08) : well(0.18) }
  /// Areas that stand out from the card, like buttons and tags.
  func raised(_ opacity: Double) -> Color {
    isDark ? .white.opacity(opacity) : .black.opacity(opacity * 0.55)
  }
  func line(_ opacity: Double) -> Color {
    isDark ? .white.opacity(opacity) : .black.opacity(opacity * 0.6)
  }

  /// Fills. The text on them is white in both appearances.
  let peach = Color(hex: "FF9F6F")
  let coral = Color(hex: "FF7B6B")

  // The same colors for text and symbols, deep enough for a light ground.
  var peachInk: Color { isDark ? peach : Color(hex: "B4511A") }
  var coralInk: Color { isDark ? coral : Color(hex: "C23A2B") }
  var mintInk: Color { Color(hex: isDark ? "7CE0B8" : "14734E") }
  var skyInk: Color { Color(hex: isDark ? "89C4FF" : "1F66AD") }
}

extension DayflowTheme {
  var flow: FlowPalette { FlowPalette(isDark: isDark || !isGlass) }
}
