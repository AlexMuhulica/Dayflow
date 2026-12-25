//
//  GlassControls.swift
//  Dayflow
//
//  The controls of the glass look. Liquid Glass is only for what floats: the toolbar and the
//  buttons over scrolling content. Buttons inside the content are the system's bordered ones.
//

import SwiftUI

/// How a button inside the content looks.
struct GlassContentButtonStyle: PrimitiveButtonStyle {
  var isPrimary = false

  func makeBody(configuration: Configuration) -> some View {
    Group {
      if isPrimary {
        Button(configuration).buttonStyle(.borderedProminent)
      } else {
        Button(configuration).buttonStyle(.bordered)
      }
    }
    .buttonBorderShape(.capsule)
    .controlSize(.large)
  }
}

/// How a button that floats over the content looks: real glass, which reacts to the pointer.
struct GlassFloatingButtonStyle: PrimitiveButtonStyle {
  var isPrimary = false

  func makeBody(configuration: Configuration) -> some View {
    Group {
      if #available(macOS 26.0, *) {
        if isPrimary {
          Button(configuration).buttonStyle(.glassProminent)
        } else {
          Button(configuration).buttonStyle(.glass)
        }
      } else {
        Button(configuration).buttonStyle(GlassContentButtonStyle(isPrimary: isPrimary))
      }
    }
    .buttonBorderShape(.capsule)
    .controlSize(.large)
  }
}

/// The same capsule for labels that can't be a bordered button, like those of menus.
struct GlassCapsule: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  var isPrimary = false
  var isOn = false
  @State private var isHovered = false

  func body(content: Content) -> some View {
    content
      .foregroundStyle(
        isPrimary
          ? AnyShapeStyle(.white) : AnyShapeStyle(isOn ? theme.accentText : theme.textPrimary)
      )
      .background {
        Capsule().fill(fill)
          .overlay(Capsule().fill(.primary.opacity(isHovered ? 0.05 : 0)))
      }
      .contentShape(Capsule())
      .onHover { isHovered = $0 }
  }

  private var fill: Color {
    if isPrimary { return theme.primaryButtonFill }
    return isOn ? theme.accent.opacity(theme.isDark ? 0.28 : 0.16) : theme.secondaryButtonFill
  }
}

extension View {
  /// Several pieces of glass next to each other share one sampling region and melt into each
  /// other when they move.
  @ViewBuilder
  func glassGroup(spacing: CGFloat = 12) -> some View {
    if #available(macOS 26.0, *) {
      GlassEffectContainer(spacing: spacing) { self }
    } else {
      self
    }
  }

  /// Content that scrolls under the toolbar fades out instead of touching the controls.
  @ViewBuilder
  func glassScrollEdge() -> some View {
    if #available(macOS 26.0, *) {
      scrollEdgeEffectStyle(.soft, for: .top)
    } else {
      self
    }
  }

  /// A toolbar that only the glass look has.
  func glassToolbar<Items: ToolbarContent>(@ToolbarContentBuilder _ items: () -> Items)
    -> some View
  {
    modifier(GlassToolbar(items: items()))
  }
}

private struct GlassToolbar<Items: ToolbarContent>: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let items: Items

  func body(content: Content) -> some View {
    if theme.isGlass { content.toolbar { items } } else { content }
  }
}

/// In the glass look the toolbar names the day or week that a page shows.
struct GlassPageTitle: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let title: String

  func body(content: Content) -> some View {
    if theme.isGlass { content.navigationTitle(title) } else { content }
  }
}

/// Splits a toolbar into separate pieces of glass.
struct GlassToolbarGap: ToolbarContent {
  var placement: ToolbarItemPlacement = .primaryAction

  var body: some ToolbarContent {
    if #available(macOS 26.0, *) {
      ToolbarSpacer(.fixed, placement: placement)
    }
  }
}

/// The system's menu with Dayflow's list of choices.
struct GlassMenu<Label: View>: View {
  let sections: () -> [DayflowMenuSection]
  @ViewBuilder let label: () -> Label

  var body: some View {
    Menu {
      GlassMenuItems(sections: sections())
    } label: {
      label()
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
  }
}

struct GlassMenuItems: View {
  let sections: [DayflowMenuSection]

  var body: some View {
    ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
      Section(section.title ?? "") {
        ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
          if section.items.contains(where: \.isSelected) {
            // A menu shows a toggle that is on with a checkmark.
            Toggle(isOn: Binding(get: { item.isSelected }, set: { _ in item.action() })) {
              text(item)
            }
          } else {
            Button(action: item.action) { text(item) }
          }
        }
      }
    }
  }

  @ViewBuilder
  private func text(_ item: DayflowMenuItem) -> some View {
    if let icon = item.icon {
      Label(item.title, systemImage: icon)
    } else {
      Text(item.title)
    }
  }
}

/// A button as wide as the card it is on.
struct GlassWideButton: View {
  let title: String
  var systemImage: String?
  var isPrimary = false
  var isBusy = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if isBusy {
          ProgressView().controlSize(.small)
        } else if let systemImage {
          Image(systemName: systemImage)
        }
        Text(title).lineLimit(1).minimumScaleFactor(0.85)
      }
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(GlassContentButtonStyle(isPrimary: isPrimary))
  }
}
