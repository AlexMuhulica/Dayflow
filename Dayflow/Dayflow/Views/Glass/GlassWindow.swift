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

    /// It fills the window behind the content and must never take a click.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.keepTitleInGlass()
      apply()
    }

    func apply() {
      guard let window else { return }
      window.keepsTitle = isGlass
      window.titleVisibility = isGlass ? .visible : .hidden
      window.titlebarAppearsTransparent = !isGlass
      window.toolbarStyle = isGlass ? .unified : .automatic
    }
  }
}

extension NSWindow {
  private static var keepsTitleKey: UInt8 = 0
  private static var adjustedClasses: Set<ObjectIdentifier> = []

  fileprivate var keepsTitle: Bool {
    get { objc_getAssociatedObject(self, &Self.keepsTitleKey) as? Bool ?? false }
    set {
      objc_setAssociatedObject(self, &Self.keepsTitleKey, newValue, .OBJC_ASSOCIATION_RETAIN)
    }
  }

  /// The scene's style is a hidden title bar, so SwiftUI hides the title again with every update
  /// of the window. Turning it back on afterwards works, but AppKit then lays out the whole
  /// toolbar twice, which takes longer than a frame. So the request is left out instead.
  fileprivate func keepTitleInGlass() {
    let selector = #selector(setter: NSWindow.titleVisibility)
    guard let windowClass = object_getClass(self),
      Self.adjustedClasses.insert(ObjectIdentifier(windowClass)).inserted,
      let method = class_getInstanceMethod(windowClass, selector)
    else { return }
    typealias Setter = @convention(c) (NSWindow, Selector, NSWindow.TitleVisibility) -> Void
    let original = unsafeBitCast(method_getImplementation(method), to: Setter.self)
    let replacement: @convention(block) (NSWindow, NSWindow.TitleVisibility) -> Void = {
      window, visibility in
      if visibility == .hidden, window.keepsTitle { return }
      original(window, selector, visibility)
    }
    // Overrides the method for SwiftUI's window class only, not for every window.
    class_replaceMethod(
      windowClass, selector, imp_implementationWithBlock(replacement),
      method_getTypeEncoding(method))
  }
}
