//
//  GlassAgentDialShape.swift
//  Dayflow
//
//  Where things are on the dial of the agents page.
//

import SwiftUI

/// The day runs clockwise around the dial and starts at the top, after a small gap. Every lane
/// is a ring, the first one is the outermost.
struct AgentDialShape {
  let center: CGPoint
  let radius: CGFloat
  let hours: ClosedRange<Double>
  let lanes: Int

  /// Half of the gap at the top, in degrees.
  static let gap = 7.0
  /// Space for the hours around the dial.
  static let margin: CGFloat = 46

  init(size: CGSize, hours: ClosedRange<Double>, lanes: Int) {
    center = CGPoint(x: size.width / 2, y: size.height / 2)
    radius = max(60, min(size.width, size.height) / 2 - Self.margin)
    self.hours = hours
    self.lanes = max(lanes, 1)
  }

  /// The ring with the projects, around the text in the middle.
  var projectRadius: CGFloat { radius * 0.52 }
  var laneStep: CGFloat { min(30, (radius - projectRadius - 18) / CGFloat(lanes)) }
  var laneWidth: CGFloat { min(14, laneStep * 0.6) }

  func radius(ofLane lane: Int) -> CGFloat { radius - laneStep * (CGFloat(lane) + 0.5) }

  func angle(of hour: Double) -> Angle {
    let share = (hour - hours.lowerBound) / (hours.upperBound - hours.lowerBound)
    return .degrees(-90 + Self.gap + min(max(share, 0), 1) * (360 - 2 * Self.gap))
  }

  func point(at angle: Angle, radius: CGFloat) -> CGPoint {
    CGPoint(
      x: center.x + cos(angle.radians) * radius, y: center.y + sin(angle.radians) * radius)
  }

  func arc(_ range: ClosedRange<Double>, radius: CGFloat) -> Path {
    arc(from: angle(of: range.lowerBound), to: angle(of: range.upperBound), radius: radius)
  }

  func arc(from start: Angle, to end: Angle, radius: CGFloat) -> Path {
    Path {
      $0.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
    }
  }

  /// Slanted lines across a ring. They follow it, so they look the same all around the dial.
  func stripes(_ range: ClosedRange<Double>, radius: CGFloat) -> Path {
    let (start, end) = (angle(of: range.lowerBound), angle(of: range.upperBound))
    let (inner, outer) = (radius - laneWidth / 2 - 1, radius + laneWidth / 2 + 1)
    let slant = Angle.radians(laneWidth * 0.7 / radius)
    return Path { path in
      for turn in stride(from: start.radians, through: end.radians, by: 5 / radius) {
        path.move(to: point(at: .radians(turn), radius: inner))
        path.addLine(to: point(at: .radians(turn) + slant, radius: outer))
      }
    }
  }

  /// Full hours with a label. Close to the gap there is no room for one.
  var labeledHours: [Int] {
    let length = hours.upperBound - hours.lowerBound
    let step = length > 14 ? 2 : 1
    let free = length * 0.02
    // Every second hour means the even ones.
    let first = Int(((hours.lowerBound + free) / Double(step)).rounded(.up)) * step
    return stride(from: first, through: Int(hours.upperBound - free), by: step).map { $0 }
  }

  /// The session at a point. Short ones are easier to hit than they look.
  func session(at point: CGPoint, in sessions: [AgentDay.Session]) -> AgentDay.Session? {
    let (x, y) = (point.x - center.x, point.y - center.y)
    let distance = hypot(x, y)
    guard distance <= radius, distance >= radius - laneStep * CGFloat(lanes) else { return nil }
    let lane = Int((radius - distance) / laneStep)
    var degrees = atan2(y, x) * 180 / .pi + 90
    if degrees < 0 { degrees += 360 }
    let share = (degrees - Self.gap) / (360 - 2 * Self.gap)
    let hour = hours.lowerBound + share * (hours.upperBound - hours.lowerBound)
    let slack =
      6 / distance * 180 / .pi / (360 - 2 * Self.gap)
      * (hours.upperBound - hours.lowerBound)
    return
      sessions
      .filter { $0.lane == lane && hour >= $0.start - slack && hour <= $0.end + slack }
      .min { Self.distance(hour, $0) < Self.distance(hour, $1) }
  }

  private static func distance(_ hour: Double, _ session: AgentDay.Session) -> Double {
    max(session.start - hour, hour - session.end, 0)
  }
}
