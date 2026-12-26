//
//  GlassAgentDial.swift
//  Dayflow
//
//  The day of the agents as a dial: one arc per session, the projects around the middle.
//

import SwiftUI

struct GlassAgentDial: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let day: AgentDay
  let color: (String) -> Color
  let highlightsWaiting: Bool
  /// The current time, if the dial shows today.
  let currentHour: Double?
  @Binding var selection: String?
  @State private var hovered: String?

  private var focused: AgentDay.Session? {
    (hovered ?? selection).flatMap { id in day.sessions.first { $0.id == id } }
  }

  var body: some View {
    GeometryReader { geo in
      let shape = AgentDialShape(size: geo.size, hours: day.hours, lanes: day.lanes)
      ZStack {
        Canvas { context, _ in draw(in: context, shape) }
          .contentShape(Rectangle())
          .onContinuousHover { phase in
            if case .active(let point) = phase {
              hovered = shape.session(at: point, in: day.sessions)?.id
            } else {
              hovered = nil
            }
          }
          .gesture(
            SpatialTapGesture().onEnded { tap in
              let id = shape.session(at: tap.location, in: day.sessions)?.id
              selection = id == selection ? nil : id
            }
          )
          .pointingHandCursor(enabled: hovered != nil)
          .accessibilityChildren { sessionList }
        middle
          .frame(width: shape.projectRadius * 1.5)
          .position(shape.center)
          .allowsHitTesting(false)
      }
    }
  }

  // MARK: Middle

  private var middle: some View {
    VStack(spacing: 6) {
      if let session = focused {
        HStack(spacing: 6) {
          Circle().fill(color(session.project)).frame(width: 8, height: 8)
          Text(agentProjectTitle(session.project)).lineLimit(1)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        Text(session.title ?? String(localized: "Session without a title"))
          .font(.title3.weight(.semibold))
          .lineLimit(3)
          .multilineTextAlignment(.center)
        Text(agentTimeRange(session)).font(.callout).monospacedDigit()
        Text(LocalizedDuration.string(session.duration, style: .abbreviated))
          .font(.callout)
          .foregroundStyle(.secondary)
      } else {
        Text("Agents active").font(.callout).foregroundStyle(.secondary)
        Text(LocalizedDuration.string(day.duration, style: .abbreviated))
          .font(.system(size: 40, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
        if day.cost > 0 {
          Text(agentCost(day.cost)).font(.title3).foregroundStyle(.secondary).monospacedDigit()
        }
      }
    }
    .foregroundStyle(theme.textPrimary)
    .transition(.opacity)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: focused?.id)
  }

  private var sessionList: some View {
    ForEach(day.sessions) { session in
      Button {
        selection = session.id
      } label: {
        Text(
          "\(session.title ?? agentProjectTitle(session.project)), \(agentTimeRange(session))")
      }
    }
  }

  // MARK: Drawing

  private func draw(in context: GraphicsContext, _ shape: AgentDialShape) {
    for lane in 0..<shape.lanes {
      context.stroke(
        shape.arc(day.hours, radius: shape.radius(ofLane: lane)),
        with: .color(theme.textPrimary.opacity(0.06)),
        style: StrokeStyle(lineWidth: shape.laneWidth, lineCap: .round))
    }
    drawHours(in: context, shape)
    drawProjects(in: context, shape)
    for session in day.sessions {
      var layer = context
      if let focused, focused.id != session.id { layer.opacity = 0.25 }
      // Dimmed as a whole, otherwise overlapping parts would show.
      layer.drawLayer { draw(session, in: $0, shape) }
    }
  }

  private func drawHours(in context: GraphicsContext, _ shape: AgentDialShape) {
    for hour in shape.labeledHours {
      let angle = shape.angle(of: Double(hour))
      var tick = Path()
      tick.move(to: shape.point(at: angle, radius: shape.radius + 5))
      tick.addLine(to: shape.point(at: angle, radius: shape.radius + 10))
      context.stroke(
        tick, with: .color(theme.textPrimary.opacity(0.25)),
        style: StrokeStyle(lineWidth: 1, lineCap: .round))
      context.draw(
        Text(agentClock(Double(hour))).font(.caption).monospacedDigit()
          .foregroundStyle(theme.textSecondary),
        at: shape.point(at: angle, radius: shape.radius + 29))
    }
    if let currentHour, day.hours.contains(currentHour) {
      let angle = shape.angle(of: currentHour)
      var line = Path()
      line.move(to: shape.point(at: angle, radius: shape.projectRadius + 14))
      line.addLine(to: shape.point(at: angle, radius: shape.radius + 5))
      context.stroke(
        line, with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }
  }

  /// How the time is shared between the projects.
  private func drawProjects(in context: GraphicsContext, _ shape: AgentDialShape) {
    guard day.duration > 0 else { return }
    let gap = day.projects.count > 1 ? 1.5 : 0
    var start = -90.0
    for project in day.projects {
      let length = project.duration / day.duration * 360
      defer { start += length }
      guard length > gap * 2 else { continue }
      var layer = context
      if let focused, focused.project != project.name { layer.opacity = 0.25 }
      layer.stroke(
        shape.arc(
          from: .degrees(start + gap), to: .degrees(start + length - gap),
          radius: shape.projectRadius),
        with: .color(color(project.name)), style: StrokeStyle(lineWidth: 5))
    }
  }

  private func draw(
    _ session: AgentDay.Session, in context: GraphicsContext, _ shape: AgentDialShape
  ) {
    let radius = shape.radius(ofLane: session.lane)
    let color = color(session.project)
    if session.stretches.count > 1 {
      context.stroke(
        shape.arc(session.start...session.end, radius: radius), with: .color(color.opacity(0.4)),
        style: StrokeStyle(lineWidth: 1.5))
    }
    for stretch in session.stretches {
      // The round ends are part of the time, so they start a little further inside.
      let (from, to) = (shape.angle(of: stretch.lowerBound), shape.angle(of: stretch.upperBound))
      let cap = min(shape.laneWidth / 2 / radius, (to - from).radians / 2 - 0.0005)
      let outline =
        shape
        .arc(from: from + .radians(max(cap, 0)), to: to - .radians(max(cap, 0)), radius: radius)
        .strokedPath(StrokeStyle(lineWidth: shape.laneWidth, lineCap: .round))
      let waits = highlightsWaiting ? session.waits.filter { $0.overlaps(stretch) } : []
      guard !waits.isEmpty else {
        context.fill(outline, with: .color(color))
        continue
      }
      var inside = context
      inside.clip(to: outline)
      let ring = StrokeStyle(lineWidth: shape.laneWidth + 2)
      var waiting = Path()
      for wait in waits { waiting.addPath(shape.arc(wait, radius: radius).strokedPath(ring)) }
      var busy = inside
      busy.clip(to: waiting, options: .inverse)
      busy.fill(outline, with: .color(color))
      inside.fill(waiting, with: .color(color.opacity(0.25)))
      for wait in waits {
        inside.stroke(shape.stripes(wait, radius: radius), with: .color(color), lineWidth: 1.5)
      }
    }
  }
}

// MARK: - Text

func agentProjectTitle(_ project: String) -> String {
  project == "Other" ? String(localized: "Other") : project
}

func agentCost(_ dollars: Double) -> String {
  dollars.formatted(.currency(code: "USD").presentation(.narrow))
}

/// Hours after midnight count on, so 25 is one in the morning.
func agentClock(_ hour: Double) -> String {
  let minutes = Int((hour * 60).rounded())
  // Any day without a clock change will do.
  let noon = Date(timeIntervalSince1970: 43_200)
  let date = Calendar.current.date(
    bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: noon)
  return date?.formatted(date: .omitted, time: .shortened) ?? ""
}

func agentTimeRange(_ session: AgentDay.Session) -> String {
  "\(agentClock(session.start)) – \(agentClock(session.end))"
}
