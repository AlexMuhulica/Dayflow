//
//  FlowStrictWallController.swift
//  Dayflow
//
//  The windows of the ultra strict style, one per screen: above every app and the menu bar while
//  the wall is up, a frame that lets clicks through while the user proves they are back.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class FlowStrictWallController {
  static let shared = FlowStrictWallController()

  private let wall = FlowStrictWall.shared
  private var panels: [NSPanel] = []
  private var subscriptions: Set<AnyCancellable> = []

  func start() {
    guard subscriptions.isEmpty else { return }
    wall.$stage
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.update() }
      .store(in: &subscriptions)
    // A break, the end of the session, or a new one: the wall has no business there.
    FlowSessionMirror.shared.$snapshot
      .map { $0.phase == .active ? $0.sessionStartedAt ?? 0 : nil }
      .removeDuplicates()
      .dropFirst()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.wall.reset() }
      .store(in: &subscriptions)
    NotificationCenter.default.publisher(
      for: NSApplication.didChangeScreenParametersNotification
    )
    .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
    .sink { [weak self] _ in
      self?.removePanels()
      self?.update()
    }
    .store(in: &subscriptions)
  }

  private func update() {
    guard !wall.isDown else {
      removePanels()
      return
    }
    if panels.isEmpty { panels = NSScreen.screens.map(makePanel) }
    for panel in panels {
      panel.ignoresMouseEvents = !wall.isUp
      panel.orderFrontRegardless()
    }
    // Keys go to the wall while it is up, or the video behind it could still be played with the
    // space bar. The app in front stays active.
    if wall.isUp {
      (panels.first { $0.screen == NSScreen.main } ?? panels.first)?.makeKey()
    }
  }

  private func removePanels() {
    for panel in panels { panel.orderOut(nil) }
    panels = []
  }

  private func makePanel(for screen: NSScreen) -> NSPanel {
    let panel = FlowStrictWallPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.isReleasedWhenClosed = false
    // Someone who watches a recording or a shared screen doesn't need to see this.
    panel.sharingType = .none
    let isMain = screen == NSScreen.main
    let content = NSHostingView(
      rootView: FlowStrictWallView(
        wall: wall, topInset: screen.frame.maxY - screen.visibleFrame.maxY, showsCreature: isMain))
    content.sizingOptions = []
    panel.contentView = content
    panel.setFrame(screen.frame, display: true)
    return panel
  }
}

private final class FlowStrictWallPanel: NSPanel {
  override var canBecomeKey: Bool { !ignoresMouseEvents }
  override var canBecomeMain: Bool { false }

  /// Return and Tab still reach the buttons. Everything else stops here, without a beep.
  override func keyDown(with event: NSEvent) {}

  /// A ⌘Q or ⌘W meant for the app behind the wall must not reach Dayflow's own menu.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    _ = contentView?.performKeyEquivalent(with: event)
    return true
  }
}
