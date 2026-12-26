//
//  DayflowControls.swift
//  Dayflow
//
//  The small controls of the app in one look: glass capsules like in the timeline header.
//

import SwiftUI

/// The peach glass of the timeline header, for whatever is switched on.
struct DayflowGlassCapsule: View {
  @Environment(\.dayflowTheme) private var theme

  var body: some View {
    let shape = Capsule(style: .continuous)
    shape.fill(theme.controlFill)
      .overlay(InnerGlow(shape: shape, color: theme.controlInnerGlow, radius: 3))
      .overlay(shape.strokeBorder(theme.controlBorder, lineWidth: 0.75))
  }
}

struct DayflowCapsuleBackground: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  var isOn = false

  func body(content: Content) -> some View {
    if theme.isGlass { content.modifier(GlassCapsule(isOn: isOn)) } else { classic(content) }
  }

  private func classic(_ content: Content) -> some View {
    content.background {
      if isOn {
        DayflowGlassCapsule()
      } else {
        Capsule(style: .continuous).fill(theme.secondaryButtonFill)
          .overlay(
            Capsule(style: .continuous).strokeBorder(
              theme.secondaryButtonBorder.opacity(0.8), lineWidth: 0.75))
      }
    }
    .contentShape(Capsule(style: .continuous))
  }
}

struct DayflowCapsuleLabel: View {
  @Environment(\.dayflowTheme) private var theme
  let text: String
  var icon: String?
  var isOn = false
  var showsChevron = false

  static let height: CGFloat = 28

  var body: some View {
    HStack(spacing: 5) {
      if let icon { Image(systemName: icon).font(.system(size: 10.5, weight: .medium)) }
      Text(text).lineLimit(1)
      if showsChevron {
        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).opacity(0.6)
          .padding(.leading, 1)
      }
    }
    .font(.custom("Figtree", size: 12.5).weight(.medium))
    .foregroundColor(isOn ? theme.controlText : theme.secondaryButtonText)
    .padding(.horizontal, 11)
    .frame(height: Self.height)
    .modifier(DayflowCapsuleBackground(isOn: isOn))
  }
}

/// On or off, as a capsule that lights up.
struct DayflowChipToggleStyle: ToggleStyle {
  var icon: String?

  func makeBody(configuration: Configuration) -> some View {
    Button {
      withAnimation(.easeOut(duration: 0.14)) { configuration.isOn.toggle() }
    } label: {
      Chip(icon: icon, isOn: configuration.isOn) { configuration.label }
    }
    .buttonStyle(DayflowPressScaleButtonStyle())
    .pointingHandCursor()
    .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
  }

  private struct Chip<Label: View>: View {
    @Environment(\.dayflowTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let icon: String?
    let isOn: Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
      HStack(spacing: 5) {
        if let icon {
          Image(systemName: isOn ? "\(icon).fill" : icon)
            .font(.system(size: 10.5, weight: .medium))
        }
        label().lineLimit(1)
      }
      .font(.custom("Figtree", size: 12.5).weight(.medium))
      .foregroundColor(isOn ? theme.controlText : theme.secondaryButtonText)
      .padding(.horizontal, 11)
      .frame(height: DayflowCapsuleLabel.height)
      .modifier(DayflowCapsuleBackground(isOn: isOn))
      .opacity(isEnabled ? 1 : 0.6)
    }
  }
}

/// The Day/Week switch of the timeline for any set of choices.
struct DayflowSegments<Value: Hashable>: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var namespace
  @Binding var selection: Value
  let options: [DayflowOption<Value>]

  var body: some View {
    if theme.isGlass {
      Picker("", selection: $selection) {
        ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .controlSize(.large)
      .fixedSize()
    } else {
      classic
    }
  }

  private var classic: some View {
    HStack(spacing: 0) {
      ForEach(options, id: \.value) { option in
        let isSelected = option.value == selection
        Button {
          selection = option.value
        } label: {
          HStack(spacing: 5) {
            if let icon = option.icon {
              Image(systemName: icon).font(.system(size: 11, weight: .medium))
            }
            Text(option.title).lineLimit(1).monospacedDigit()
          }
          .font(.custom("Figtree", size: 12.5).weight(.medium))
          .foregroundColor(isSelected ? theme.controlText : theme.segmentInactiveText)
          .padding(.horizontal, 13)
          .frame(height: 30)
          .background {
            if isSelected {
              DayflowGlassCapsule().padding(1)
                .matchedGeometryEffect(id: "selected", in: namespace)
            }
          }
          .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .background(Capsule(style: .continuous).fill(theme.segmentTrackFill))
    .overlay(
      Capsule(style: .continuous).strokeBorder(theme.segmentTrackBorder, lineWidth: 0.75)
        .allowsHitTesting(false)
    )
    .fixedSize()
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
  }
}

/// A button that is a capsule; the filled one is the main action.
struct DayflowPillButtonStyle: PrimitiveButtonStyle {
  var isPrimary = false

  func makeBody(configuration: Configuration) -> some View {
    if DayflowDesignStore.isGlass {
      Button(configuration).buttonStyle(GlassContentButtonStyle(isPrimary: isPrimary))
    } else {
      Button(configuration).buttonStyle(ClassicPillButtonStyle(isPrimary: isPrimary))
    }
  }
}

private struct ClassicPillButtonStyle: ButtonStyle {
  let isPrimary: Bool

  func makeBody(configuration: Configuration) -> some View {
    Pill(isPrimary: isPrimary) { configuration.label }
      .dayflowPressScale(configuration.isPressed)
      .pointingHandCursor()
  }

  private struct Pill<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let isPrimary: Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
      label()
        .lineLimit(1)
        .modifier(DayflowPill(isPrimary: isPrimary))
        .opacity(isEnabled ? 1 : 0.4)
    }
  }
}

struct DayflowPill: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let isPrimary: Bool

  func body(content: Content) -> some View {
    if theme.isGlass {
      content
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(height: DayflowCapsuleLabel.height)
        .modifier(GlassCapsule(isPrimary: isPrimary))
    } else {
      classic(content)
    }
  }

  private func classic(_ content: Content) -> some View {
    content
      .font(.custom("Figtree", size: 13).weight(.medium))
      .foregroundColor(isPrimary ? theme.primaryButtonText : theme.secondaryButtonText)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background {
        Capsule().fill(isPrimary ? theme.primaryButtonFill : theme.secondaryButtonFill)
          .overlay {
            if isPrimary {
              InnerGlow(shape: Capsule(), color: theme.primaryButtonInnerGlow, radius: 3)
            }
          }
          .overlay(
            Capsule().strokeBorder(
              isPrimary ? theme.primaryButtonBorder : theme.secondaryButtonBorder, lineWidth: 1))
      }
      .contentShape(Capsule())
  }
}

/// A text field in the look of the chat's input.
struct DayflowTextField: View {
  @Environment(\.dayflowTheme) private var theme
  @FocusState private var isFocused: Bool
  let title: LocalizedStringKey
  @Binding var text: String
  /// Shown while it is empty; the title when not set.
  var prompt: Text?
  var axis: Axis = .horizontal

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    TextField(
      title, text: $text,
      prompt: (prompt ?? Text(title)).foregroundColor(theme.textMuted), axis: axis
    )
    .labelsHidden()
    .textFieldStyle(.plain)
    .focused($isFocused)
    .font(.custom("Figtree", size: 13))
    .foregroundColor(theme.textPrimary)
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(shape.fill(theme.inputFill))
    .overlay(
      shape.strokeBorder(isFocused ? theme.accent : theme.inputBorder, lineWidth: 1)
    )
    .contentShape(shape)
    .onTapGesture { isFocused = true }
    .animation(.easeOut(duration: 0.14), value: isFocused)
  }
}

/// A day, picked in the calendar of the timeline.
struct DayflowDateField: View {
  @Environment(\.dayflowTheme) private var theme
  /// Shown while there is no day.
  let title: String
  var icon = "calendar"
  let date: Date?
  /// Nil when the day can't be taken away.
  var onClear: (() -> Void)?
  let onSelect: (Date) -> Void
  @State private var isOpen = false

  var body: some View {
    HStack(spacing: 5) {
      Button {
        isOpen = true
      } label: {
        HStack(spacing: 5) {
          Image(systemName: icon).font(.system(size: 10.5, weight: .medium))
          Text(date.map(Self.text) ?? title).lineLimit(1)
        }
        .padding(.leading, 11)
        .padding(.trailing, showsClear ? 0 : 11)
        .frame(height: DayflowCapsuleLabel.height)
        .contentShape(Rectangle())
      }
      .help(title)
      .accessibilityLabel(title)
      .accessibilityValue(date.map(Self.text) ?? "")
      if showsClear, let onClear {
        Button(action: onClear) {
          Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).opacity(0.6)
            .padding(.trailing, 10)
            .frame(height: DayflowCapsuleLabel.height)
            .contentShape(Rectangle())
        }
        .help(String(localized: "Remove the date"))
        .accessibilityLabel("Remove the date")
      }
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
    .font(.custom("Figtree", size: 12.5).weight(.medium))
    .foregroundColor(theme.secondaryButtonText)
    .modifier(DayflowCapsuleBackground())
    .dayflowPopup(isPresented: $isOpen) {
      TimelineCalendarPopover(
        isPresented: $isOpen, selectedDate: date ?? Date(), canSelectFutureDates: true,
        highlightsSelectedWeek: false
      ) {
        isOpen = false
        onSelect($0)
      }
      .dayflowPopupSurface(cornerRadius: 8)
    }
  }

  private var showsClear: Bool { date != nil && onClear != nil }

  private static func text(_ date: Date) -> String {
    date.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated))
  }
}
