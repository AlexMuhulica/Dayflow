//
//  FlowStrictWall.swift
//  Dayflow
//
//  The ultra strict style: a drift covers every screen until the user goes back to work, and a
//  frame stays around the screen until a check has seen that they did. This holds the state;
//  FlowStrictWallController shows it.
//
//  It must never trap anyone. "This was work" always works at once, the session can be ended
//  from the wall, and the wall goes away with the session. When checks can't run, the frame
//  gives up by itself.
//

import AppKit
import Foundation

@MainActor
final class FlowStrictWall: ObservableObject {
  static let shared = FlowStrictWall()

  struct App: Equatable {
    var bundleID: String
    var name: String
  }

  struct Drift: Equatable {
    var message: String
    var goal: String?
    /// What was in front when the drift was seen.
    var app: App?
    /// 1 for the first wall, more when the user keeps drifting.
    var round: Int
    var raisedAt: Date
    var isPreview = false

    /// How long the way back stays closed. Clicking the wall away in passing shouldn't pay off,
    /// and doing it again and again even less.
    var holdSeconds: Int { [5, 15, 30, 60][min(round, 4) - 1] }

    func secondsLeft(at now: Date) -> Int {
      max(0, Int((Double(holdSeconds) - now.timeIntervalSince(raisedAt)).rounded(.up)))
    }
  }

  enum Stage: Equatable {
    case down
    /// Every screen is covered.
    case up(Drift)
    /// The user says they are back. The frame stays until a check agrees.
    case proving(Drift, since: Date)
  }

  @Published private(set) var stage: Stage = .down

  /// Asks for a check of the screen now.
  var onCheckNeeded: () -> Void = { FlowDistractionAgent.shared.checkSoon() }
  /// Puts the distraction out of sight and work in front.
  var onSwitchApps: (App?, App?) -> Void = FlowStrictWall.switchApps

  static let firstCheckDelay: TimeInterval = 15
  static let checkInterval: TimeInterval = 30
  static let provingLimit: TimeInterval = 3 * 60
  /// After this long without a drift the next one starts at the short wait again.
  private static let forgiveAfter: TimeInterval = 15 * 60

  private var round = 0
  private var lastDriftAt: Date?
  private var lastWorkApp: App?
  private var nextCheckAt: Date?
  private var timer: Timer?

  var isUp: Bool {
    if case .up = stage { return true }
    return false
  }

  var isDown: Bool { stage == .down }

  // MARK: - What the checks say

  func raise(
    message: String, goal: String?, app: App?, isPreview: Bool = false, now: Date = Date()
  ) {
    guard !isUp else { return }
    if isPreview {
      stage = .up(
        Drift(message: message, goal: goal, app: nil, round: 1, raisedAt: now, isPreview: true))
      return
    }
    if let lastDriftAt, now.timeIntervalSince(lastDriftAt) > Self.forgiveAfter { round = 0 }
    round += 1
    lastDriftAt = now
    stopTimer()
    stage = .up(Drift(message: message, goal: goal, app: app, round: round, raisedAt: now))
  }

  /// A check saw work. Returns true when that ended a drift.
  @discardableResult
  func sawWork(app: App?) -> Bool {
    if let app { lastWorkApp = app }
    guard case .proving = stage else { return false }
    lower()
    return true
  }

  func lower() {
    stopTimer()
    stage = .down
  }

  /// A new session doesn't inherit anything from the last one.
  func reset() {
    lower()
    round = 0
    lastDriftAt = nil
    lastWorkApp = nil
  }

  // MARK: - What the user does

  func backToWork(now: Date = Date()) {
    guard case .up(let drift) = stage, drift.secondsLeft(at: now) == 0 else { return }
    guard !drift.isPreview else {
      lower()
      return
    }
    stage = .proving(drift, since: now)
    startTimer()
    nextCheckAt = now.addingTimeInterval(Self.firstCheckDelay)
    onSwitchApps(drift.app, lastWorkApp)
    FlowSessionMirror.shared.wallAnswered(backToWork: true)
  }

  func wasWork() {
    guard case .up(let drift) = stage else { return }
    if !drift.isPreview {
      round = max(0, round - 1)
      if let app = drift.app { lastWorkApp = app }
      FlowSessionMirror.shared.wallAnswered(backToWork: false)
    }
    lower()
  }

  func endSession() {
    let wasPreview = if case .up(let drift) = stage { drift.isPreview } else { false }
    lower()
    if !wasPreview { FlowSessionMirror.shared.menuBarControl("end") }
  }

  // MARK: - Proving

  func tick(now: Date = Date()) {
    guard case .proving(_, let since) = stage else { return }
    // No verdict for this long means the checks don't work. That isn't the user's fault.
    guard now.timeIntervalSince(since) < Self.provingLimit else {
      lower()
      return
    }
    if let next = nextCheckAt, now >= next {
      nextCheckAt = now.addingTimeInterval(Self.checkInterval)
      onCheckNeeded()
    }
  }

  private func startTimer() {
    stopTimer()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func stopTimer() {
    timer?.invalidate()
    timer = nil
    nextCheckAt = nil
  }

  /// Hides the distracting app and brings the last work app back. With both in the same app, a
  /// browser for example, only the user can switch.
  private static func switchApps(distraction: App?, work: App?) {
    func running(_ app: App?) -> NSRunningApplication? {
      app.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID) }?
        .first
    }
    guard distraction?.bundleID != work?.bundleID else { return }
    // Without a known work app hiding would only leave an empty desktop.
    guard let workApp = running(work) else { return }
    if distraction?.bundleID != "com.apple.finder" { running(distraction)?.hide() }
    workApp.activate()
  }
}
