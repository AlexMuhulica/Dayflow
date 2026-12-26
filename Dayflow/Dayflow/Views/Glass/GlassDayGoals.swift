//
//  GlassDayGoals.swift
//  Dayflow
//
//  The goals of the day at the top of the timeline's inspector, in the glass look.
//

import SwiftUI

struct GlassDayGoals: View {
  @Environment(\.dayflowTheme) private var theme
  let focusTarget: TimeInterval
  let focusCategories: [TargetCategoryProgress]
  let distractionLimit: TimeInterval
  let distracted: TimeInterval
  /// Skipped for today.
  let isOff: Bool
  let edit: () -> Void

  private var focused: TimeInterval { focusCategories.reduce(0) { $0 + $1.duration } }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Today’s targets").font(.title3.weight(.semibold)).foregroundStyle(theme.textPrimary)
        Spacer()
        if !isOff {
          Button("Edit goals", systemImage: "pencil", action: edit)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Edit goals")
        }
      }
      if isOff {
        Button("Set goals", action: edit)
          .buttonStyle(GlassContentButtonStyle())
      } else {
        row(
          "Focus", done: focused, of: focusTarget,
          parts: focusCategories.map { ($0.color, $0.duration) })
        row(
          "Distraction budget", done: distracted, of: distractionLimit,
          parts: [(distracted > distractionLimit ? .red : .orange, distracted)])
      }
    }
    .padding(.horizontal, 18)
    .padding(.top, 16)
    .padding(.bottom, 14)
  }

  private func row(
    _ title: LocalizedStringKey, done: TimeInterval, of goal: TimeInterval,
    parts: [(color: Color, time: TimeInterval)]
  ) -> some View {
    VStack(spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(title)
        Spacer()
        Text("\(text(done)) of \(text(goal))")
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      .font(.callout)
      GeometryReader { geo in
        let total = max(goal, done, 1)
        HStack(spacing: 1) {
          ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            Rectangle().fill(part.color).frame(width: geo.size.width * part.time / total)
          }
          Spacer(minLength: 0)
        }
      }
      .frame(height: 6)
      .background(.quaternary)
      .clipShape(Capsule())
      .animation(.easeOut(duration: 0.4), value: done)
    }
    .accessibilityElement(children: .combine)
  }

  private func text(_ time: TimeInterval) -> String {
    LocalizedDuration.string(time, style: .abbreviated)
  }
}
