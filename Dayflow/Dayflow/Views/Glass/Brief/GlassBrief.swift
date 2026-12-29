//
//  GlassBrief.swift
//  Dayflow
//
//  The Daily brief as a part of the Daily page in the glass look: what to read and what got done,
//  below the standup. The tasks it finds are in the Tasks tab with all the others. Older days show
//  the brief they had.
//

import SwiftUI

struct GlassBrief: View {
  /// yyyy-MM-dd
  let day: String
  @ObservedObject private var store = DailyBriefStore.shared
  @State private var pastBrief: DailyBrief?
  @State private var loadedDay: String?

  private var isToday: Bool { day == DailyBriefStore.todayDayString() }

  private var brief: DailyBrief? {
    let brief = isToday ? store.brief : pastBrief
    return brief?.day == day ? brief : nil
  }

  var body: some View {
    // Without a brief nothing may be left, an empty stack would still get the page's spacing.
    if store.isFeatureEnabled, isToday || brief != nil || loadedDay != day {
      VStack(alignment: .leading, spacing: 32) {
        if let brief { GlassBriefReading(brief: brief, isToday: isToday) }
        if isToday { status }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .task(id: day) { await load() }
      .onAppear { setOpen(true) }
      .onChange(of: isToday) { setOpen(isToday) }
      .onDisappear { setOpen(false) }
    }
  }

  /// Without a brief it says why, and with one only when writing it again failed.
  @ViewBuilder
  private var status: some View {
    switch store.runState {
    case .running:
      if brief == nil {
        message(
          String(localized: "Dayflow is writing your brief. This usually takes a few minutes."),
          isBusy: true)
      }
    case .failed(let problem):
      message(problem, canRetry: true)
    case .idle:
      if brief == nil {
        message(
          String(
            localized:
              "Dayflow writes your brief in the morning, once there is enough of the days before."),
          canRetry: true)
      } else {
        Button("Write the brief again", systemImage: "arrow.clockwise") { store.retry() }
          .buttonStyle(.borderless)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func message(_ text: String, isBusy: Bool = false, canRetry: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      GlassBriefHeading(title: String(localized: "Today's brief"))
      HStack(spacing: 12) {
        if isBusy { ProgressView().controlSize(.small) }
        Text(text)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        if canRetry {
          Button("Write now") { store.retry() }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .disabled(store.isRunning)
        }
      }
      .font(.body)
      .padding(16)
      .modifier(GlassBriefCard())
    }
  }

  private func load() async {
    guard !isToday else { return }
    let day = day
    let brief = await Task.detached { DailyBriefStore.loadBrief(for: day) }.value
    guard !Task.isCancelled else { return }
    pastBrief = brief
    loadedDay = day
  }

  /// Seeing today's brief on the page counts as opening it.
  private func setOpen(_ isOpen: Bool) {
    if isOpen, isToday, !store.isPresented {
      store.present(source: "daily_page", inPage: true)
    } else if !isOpen, store.isPresented {
      store.dismiss()
    }
  }
}

// MARK: - Shared pieces

/// Looks like the page's other headings.
struct GlassBriefHeading<Trailing: View>: View {
  @Environment(\.dayflowTheme) private var theme
  let title: String
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(spacing: 12) {
      Text(title)
        .font(.custom("InstrumentSerif-Regular", size: 22))
        .foregroundStyle(theme.textSecondary)
      Spacer(minLength: 0)
      trailing
    }
  }
}

extension GlassBriefHeading where Trailing == EmptyView {
  init(title: String) {
    self.init(title: title) { EmptyView() }
  }
}

struct GlassBriefCard: ViewModifier {
  @Environment(\.dayflowTheme) private var theme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: DayflowCorner.card(4), style: .continuous)
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(shape.fill(theme.dailyGridFill))
      .clipShape(shape)
      .overlay(shape.stroke(theme.dailyGridBorder, lineWidth: 0.75).allowsHitTesting(false))
  }
}

/// A button that appears over a card with the pointer. The card's context menu has it too.
struct GlassBriefHideButton: ViewModifier {
  var isEnabled = true
  /// Rows can have a button at their end, so there it stands next to the content.
  var isRow = false
  let hide: () -> Void
  @State private var isHovered = false

  func body(content: Content) -> some View {
    layout(content)
      .onHover { over in withAnimation(.easeOut(duration: 0.12)) { isHovered = over } }
      .contextMenu {
        if isEnabled { Button("Hide", systemImage: "eye.slash", action: remove) }
      }
  }

  @ViewBuilder
  private func layout(_ content: Content) -> some View {
    if isRow {
      HStack(spacing: 10) {
        content
        if isEnabled {
          Button("Hide", systemImage: "xmark", action: remove)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Hide")
            .opacity(isHovered ? 1 : 0)
        }
      }
      .contentShape(Rectangle())
    } else {
      content.overlay(alignment: .topTrailing) {
        if isEnabled, isHovered {
          Button("Hide", systemImage: "xmark", action: remove)
            .labelStyle(.iconOnly)
            .buttonStyle(GlassFloatingButtonStyle())
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .help("Hide")
            .padding(8)
            .transition(.opacity)
        }
      }
    }
  }

  private func remove() {
    withAnimation(.easeOut(duration: 0.2)) { hide() }
  }
}
