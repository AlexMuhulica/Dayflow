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

/// The window's background: Dayflow's colors on frosted glass.
struct DayflowGlassWindowBackground: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    ZStack {
      if !reduceTransparency { DayflowDesktopBlur() }
      GeometryReader { proxy in
        Rectangle().fill(theme.windowBackground)
          .frame(width: proxy.size.width, height: proxy.size.height)
      }
      .opacity(reduceTransparency ? 1 : (theme.isDark ? 0.72 : 0.78))
    }
  }
}

/// What floats over the bottom of the timeline: glass in the glass look, a small box otherwise.
struct TimelineFooterPill: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let fill: Color
  let stroke: Color
  /// The copy button sits on cards that would shine through in the dark.
  var blursInDark = true

  func body(content: Content) -> some View {
    if theme.isGlass {
      content.clipShape(Capsule()).background { DayflowGlass(shape: Capsule()) }
    } else {
      content
        .background(fill)
        .background {
          if theme.isDark, blursInDark {
            Rectangle().fill(.ultraThinMaterial)
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(stroke, lineWidth: 1))
    }
  }
}
