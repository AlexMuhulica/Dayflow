//
//  DayflowMenu.swift
//  Dayflow
//
//  A list of choices in Dayflow's own look, for everything that would otherwise be a system menu.
//  The glass look uses the system's menus.
//

import SwiftUI

struct DayflowMenuItem {
  var title: String
  var icon: String?
  var isSelected = false
  let action: () -> Void
}

struct DayflowMenuSection {
  var title: String?
  var items: [DayflowMenuItem]
}

/// Opens its choices under any label.
struct DayflowMenu<Label: View>: View {
  let sections: () -> [DayflowMenuSection]
  @ViewBuilder let label: () -> Label
  @Environment(\.dayflowTheme) private var theme
  @State private var isOpen = false

  init(
    sections: @escaping () -> [DayflowMenuSection], @ViewBuilder label: @escaping () -> Label
  ) {
    self.sections = sections
    self.label = label
  }

  init(items: @escaping () -> [DayflowMenuItem], @ViewBuilder label: @escaping () -> Label) {
    self.init(sections: { [DayflowMenuSection(items: items())] }, label: label)
  }

  var body: some View {
    if theme.isGlass {
      GlassMenu(sections: sections, label: label)
    } else {
      Button {
        isOpen = true
      } label: {
        label()
      }
      .buttonStyle(DayflowPressScaleButtonStyle())
      .pointingHandCursor()
      .dayflowPopup(isPresented: $isOpen) { DayflowMenuList(sections: sections()) }
    }
  }
}

struct DayflowMenuList: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.dismissDayflowPopup) private var dismiss
  let sections: [DayflowMenuSection]

  @State private var highlighted: Int?
  @FocusState private var hasFocus: Bool

  private static let rowHeight: CGFloat = 28
  private static let maxRows = 11

  private var items: [DayflowMenuItem] { sections.flatMap(\.items) }

  var body: some View {
    Group {
      if items.count > Self.maxRows {
        ScrollViewReader { reader in
          ScrollView { list }
            .frame(height: Self.rowHeight * CGFloat(Self.maxRows))
            .onAppear {
              if let selected = items.firstIndex(where: \.isSelected) {
                reader.scrollTo(selected, anchor: .center)
              }
            }
            .onChange(of: highlighted) { _, new in if let new { reader.scrollTo(new) } }
        }
      } else {
        list
      }
    }
    .frame(minWidth: 150)
    .dayflowPopupSurface()
    .focusable()
    .focusEffectDisabled()
    .focused($hasFocus)
    .onKeyPress(.downArrow) { move(by: 1) }
    .onKeyPress(.upArrow) { move(by: -1) }
    .onKeyPress(.return) { chooseHighlighted() }
    .onKeyPress(.space) { chooseHighlighted() }
    .onAppear { DispatchQueue.main.async { hasFocus = true } }
  }

  private var list: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
        if index > 0 {
          Rectangle().fill(theme.popoverBorder.opacity(0.7)).frame(height: 1)
            .padding(.horizontal, 6).padding(.vertical, 5)
        }
        if let title = section.title {
          Text(title)
            .font(.custom("Figtree", size: 11.5).weight(.semibold))
            .foregroundColor(theme.textMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        let first = sections[..<index].reduce(0) { $0 + $1.items.count }
        ForEach(Array(section.items.enumerated()), id: \.offset) { offset, item in
          row(item, at: first + offset).id(first + offset)
        }
      }
    }
    .padding(5)
  }

  private func row(_ item: DayflowMenuItem, at index: Int) -> some View {
    Button {
      choose(item)
    } label: {
      HStack(spacing: 8) {
        if let icon = item.icon {
          Image(systemName: icon).font(.system(size: 11, weight: .medium)).frame(width: 16)
            .foregroundColor(theme.textMuted)
        }
        Text(item.title).lineLimit(1).frame(maxWidth: 260, alignment: .leading).fixedSize()
        Spacer(minLength: 16)
        Image(systemName: "checkmark")
          .font(.system(size: 10, weight: .bold))
          .foregroundColor(theme.accent)
          .opacity(item.isSelected ? 1 : 0)
      }
      .font(.custom("Figtree", size: 13).weight(item.isSelected ? .semibold : .regular))
      .foregroundColor(theme.textPrimary)
      .padding(.horizontal, 8)
      .frame(height: Self.rowHeight)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(theme.accent.opacity(highlighted == index ? 0.18 : 0))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
    .onHover { inside in
      if inside { highlighted = index } else if highlighted == index { highlighted = nil }
    }
    .accessibilityAddTraits(item.isSelected ? .isSelected : [])
  }

  private func choose(_ item: DayflowMenuItem) {
    dismiss()
    item.action()
  }

  private func chooseHighlighted() -> KeyPress.Result {
    guard let highlighted, items.indices.contains(highlighted) else { return .ignored }
    choose(items[highlighted])
    return .handled
  }

  private func move(by step: Int) -> KeyPress.Result {
    guard !items.isEmpty else { return .ignored }
    let start = highlighted ?? items.firstIndex(where: \.isSelected)
    highlighted = start.map { min(max($0 + step, 0), items.count - 1) } ?? 0
    return .handled
  }
}

struct DayflowOption<Value: Hashable> {
  let value: Value
  let title: String
  var icon: String?
}

/// One value out of several, shown in a capsule.
struct DayflowDropdown<Value: Hashable>: View {
  /// What the value is, for the tooltip and VoiceOver.
  let title: String
  var icon: String?
  @Binding var selection: Value
  let options: [DayflowOption<Value>]

  var body: some View {
    let current = options.first { $0.value == selection }
    DayflowMenu {
      options.map { option in
        DayflowMenuItem(
          title: option.title, icon: option.icon, isSelected: option.value == selection
        ) { selection = option.value }
      }
    } label: {
      DayflowCapsuleLabel(text: current?.title ?? title, icon: icon, showsChevron: true)
    }
    .help(title)
    .accessibilityLabel(title)
    .accessibilityValue(current?.title ?? "")
  }
}
