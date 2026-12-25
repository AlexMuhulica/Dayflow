//
//  DayflowGlass.swift
//  Dayflow
//
//  The materials of the glass look. Glass is for what floats above the content: navigation,
//  controls, popups. The content itself sits on the frosted window.
//

import AppKit
import SwiftUI

/// Liquid Glass in a shape, or a frosted material before macOS 26.
struct DayflowGlass<S: InsettableShape>: View {
  @Environment(\.dayflowTheme) private var theme
  let shape: S
  var tint: Color?

  var body: some View {
    if #available(macOS 26.0, *) {
      Color.clear.glassEffect(.regular.tint(tint), in: shape)
    } else {
      shape.fill(.regularMaterial)
        .overlay { if let tint { shape.fill(tint) } }
        .overlay(shape.strokeBorder(theme.popoverBorder, lineWidth: 0.75))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
  }
}

/// The desktop behind the window, blurred by the system.
private struct DayflowDesktopBlur: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .underWindowBackground
    view.blendingMode = .behindWindow
    view.state = .followsWindowActiveState
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The window's background: frosted, neutral, a little of the desktop shows through.
struct DayflowGlassWindowBackground: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    if reduceTransparency {
      theme.panelSolid
    } else {
      DayflowDesktopBlur().overlay(Rectangle().fill(theme.windowBackground))
    }
  }
}

/// A short message that floats over the content.
struct DayflowFloatingCapsule: ViewModifier {
  @Environment(\.dayflowTheme) private var theme

  func body(content: Content) -> some View {
    if theme.isGlass {
      content.background(DayflowGlass(shape: Capsule()))
    } else {
      content
        .background(Capsule().fill(theme.popoverFill))
        .overlay(Capsule().strokeBorder(theme.popoverBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }
  }
}
