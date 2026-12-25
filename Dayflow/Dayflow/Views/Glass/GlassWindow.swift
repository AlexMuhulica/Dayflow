//
//  GlassWindow.swift
//  Dayflow
//
//  The classic look hides the title bar. Glass needs the real one, with title and toolbar.
//

import AppKit
import SwiftUI

struct GlassWindowChrome: NSViewRepresentable {
  let isGlass: Bool

  func makeNSView(context: Context) -> ChromeView { ChromeView() }

  func updateNSView(_ view: ChromeView, context: Context) {
    view.isGlass = isGlass
    view.apply()
  }

  final class ChromeView: NSView {
    var isGlass = false
    private var observation: NSKeyValueObservation?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      // The scene hides the title whenever it updates the window.
      observation = window?.observe(\.titleVisibility) { [weak self] window, _ in
        MainActor.assumeIsolated {
          guard let self, self.isGlass, window.titleVisibility != .visible else { return }
          window.titleVisibility = .visible
        }
      }
      apply()
    }

    func apply() {
      guard let window else { return }
      window.titleVisibility = isGlass ? .visible : .hidden
      window.titlebarAppearsTransparent = !isGlass
      window.toolbarStyle = isGlass ? .unified : .automatic
    }
  }
}
