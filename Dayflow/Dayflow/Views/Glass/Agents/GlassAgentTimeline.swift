//
//  GlassAgentTimeline.swift
//  Dayflow
//
//  When each agent worked, one line per session.
//

import SwiftUI

struct GlassAgentTimeline: View {
  let sessions: [AgentSession]
  /// Nil on earlier days.
  let now: Date?
  let color: (String) -> Color
  @Binding var selection: String?

  private static let titleWidth: CGFloat = 200
  private static let rowHeight: CGFloat = 30

  private var rows: [AgentSession] { sessions.sorted { $0.start < $1.start } }

  /// Whole hours around everything there is, and never less than four.
  private var span: ClosedRange<Date> {
    let stretches = sessions.flatMap(\.stretches)
    let first = stretches.map(\.lowerBound).min() ?? .now
    let last = max(stretches.map(\.upperBound).max() ?? first, now ?? first)
    let calendar = Calendar.current
    let end = calendar.dateInterval(of: .hour, for: last)?.end ?? last
    let start = calendar.dateInterval(of: .hour, for: first)?.start ?? first
    return min(start, end.addingTimeInterval(-4 * 3600))...end
  }

  var body: some View {
    let span = span
    VStack(alignment: .leading, spacing: 0) {
      ForEach(rows) { session in
        Button {
          selection = selection == session.id ? nil : session.id
        } label: {
          HStack(spacing: 16) {
            Text(session.title)
              .font(.callout.weight(selection == session.id ? .semibold : .regular))
              .lineLimit(1)
              .frame(width: Self.titleWidth, alignment: .leading)
            bars(session, span)
          }
          .frame(height: Self.rowHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(selection == nil || selection == session.id ? 1 : 0.45)
        .help(session.title)
      }
      hours(span).padding(.leading, Self.titleWidth + 16)
    }
    .padding(.horizontal, 16)
    .padding(.top, 10)
    .padding(.bottom, 12)
    .modifier(GlassBriefCard())
  }

  private func bars(_ session: AgentSession, _ span: ClosedRange<Date>) -> some View {
    Canvas { context, size in
      let position = { (date: Date) in Self.share(of: date, in: span) * size.width }
      let middle = size.height / 2
      // The line shows that these belong together, the pauses between them are the person's.
      if let first = session.stretches.first, let last = session.stretches.last {
        let line = CGRect(
          x: position(first.lowerBound), y: middle - 1,
          width: position(last.upperBound) - position(first.lowerBound), height: 2)
        context.fill(Path(line), with: .color(color(session.project).opacity(0.35)))
      }
      for stretch in session.stretches {
        let start = position(stretch.lowerBound)
        let bar = CGRect(
          x: start, y: middle - 6, width: max(4, position(stretch.upperBound) - start), height: 12)
        context.fill(
          Path(roundedRect: bar, cornerRadius: min(4, bar.width / 2)),
          with: .color(color(session.project)))
      }
      if let now {
        let line = CGRect(x: position(now) - 0.75, y: 0, width: 1.5, height: size.height)
        context.fill(Path(line), with: .color(.orange))
      }
    }
    .accessibilityHidden(true)
  }

  private func hours(_ span: ClosedRange<Date>) -> some View {
    GeometryReader { geo in
      let count = Int(span.upperBound.timeIntervalSince(span.lowerBound) / 3600)
      let step = max(1, Int((Double(count) * 56 / max(geo.size.width, 1)).rounded(.up)))
      ForEach(Array(stride(from: 0, through: count, by: step)), id: \.self) { hour in
        let date = span.lowerBound.addingTimeInterval(Double(hour) * 3600)
        let x = Self.share(of: date, in: span) * geo.size.width
        Text(date.formatted(date: .omitted, time: .shortened))
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .fixedSize()
          // The outer ones would stick out of the card.
          .position(x: min(max(x, 14), geo.size.width - 14), y: 10)
      }
    }
    .frame(height: 20)
  }

  private static func share(of date: Date, in span: ClosedRange<Date>) -> CGFloat {
    let length = span.upperBound.timeIntervalSince(span.lowerBound)
    return min(max(date.timeIntervalSince(span.lowerBound) / length, 0), 1)
  }
}
