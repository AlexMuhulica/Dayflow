//
//  DayflowPopup.swift
//  Dayflow
//
//  A small window next to a control, without the arrow and frame of a system popover. It isn't
//  cut off by scroll views, and one popup can open another.
//

import AppKit
import SwiftUI

enum DayflowPopupEdge {
  /// Under the control, or above it when there is no room.
  case bottom
  /// To the right of the control, or to the left when there is no room.
  case trailing
}

extension View {
  func dayflowPopup<Popup: View>(
    isPresented: Binding<Bool>, edge: DayflowPopupEdge = .bottom,
    @ViewBuilder content: @escaping () -> Popup
  ) -> some View {
    modifier(DayflowPopupModifier(isPresented: isPresented, edge: edge, popup: content))
  }

  /// The rounded card every popup sits on.
  func dayflowPopupSurface(cornerRadius: CGFloat = 10) -> some View {
    modifier(DayflowPopupSurface(cornerRadius: cornerRadius))
  }
}

private struct DismissDayflowPopupKey: EnvironmentKey {
  static let defaultValue: @MainActor () -> Void = {}
}

extension EnvironmentValues {
  /// Closes the popup this view is in.
  var dismissDayflowPopup: @MainActor () -> Void {
    get { self[DismissDayflowPopupKey.self] }
    set { self[DismissDayflowPopupKey.self] = newValue }
  }
}

private struct DayflowPopupSurface: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  let cornerRadius: CGFloat

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    if theme.isGlass {
      // The system's popover is the surface.
      content
    } else {
      content
        .background(shape.fill(theme.popoverFill))
        .background(shape.fill(theme.panelSolid))
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.popoverBorder, lineWidth: 1))
    }
  }
}

private struct DayflowPopupModifier<Popup: View>: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.locale) private var locale
  @Binding var isPresented: Bool
  let edge: DayflowPopupEdge
  @ViewBuilder let popup: () -> Popup

  func body(content: Content) -> some View {
    if theme.isGlass {
      content.popover(isPresented: $isPresented, arrowEdge: edge == .bottom ? .bottom : .trailing) {
        popup()
          .environment(\.dayflowTheme, theme)
          .environment(\.dismissDayflowPopup) { isPresented = false }
          .tint(theme.accent)
      }
    } else {
      classic(content)
    }
  }

  private func classic(_ content: Content) -> some View {
    content.background {
      if isPresented {
        DayflowPopupAnchor(
          edge: edge,
          content: AnyView(
            popup()
              .environment(\.dayflowTheme, theme)
              .environment(\.colorScheme, colorScheme)
              .environment(\.locale, locale)
              .environment(\.dismissDayflowPopup) { isPresented = false }),
          onDismiss: { isPresented = false })
      }
    }
  }
}

/// Exists only while the popup is open, so a control that goes away takes its popup with it.
private struct DayflowPopupAnchor: NSViewRepresentable {
  let edge: DayflowPopupEdge
  let content: AnyView
  let onDismiss: () -> Void

  func makeCoordinator() -> DayflowPopupController { DayflowPopupController(edge: edge) }

  func makeNSView(context: Context) -> AnchorView {
    let view = AnchorView()
    context.coordinator.anchor = view
    view.onWindow = { [weak coordinator = context.coordinator] in coordinator?.show() }
    return view
  }

  func updateNSView(_ view: AnchorView, context: Context) {
    context.coordinator.onDismiss = onDismiss
    context.coordinator.setContent(content)
  }

  static func dismantleNSView(_ view: AnchorView, coordinator: DayflowPopupController) {
    coordinator.close()
  }

  final class AnchorView: NSView {
    var onWindow: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      // The frame is only right after this layout pass.
      if window != nil { DispatchQueue.main.async { [weak self] in self?.onWindow?() } }
    }
  }
}

final class DayflowPopupPanel: NSPanel {
  /// Text fields and arrow keys need it.
  override var canBecomeKey: Bool { true }
}

@MainActor
private final class DayflowPopupController {
  weak var anchor: NSView?
  var onDismiss: () -> Void = {}

  private let edge: DayflowPopupEdge
  private var content = AnyView(EmptyView())
  private var panel: DayflowPopupPanel?
  private var hosting: NSHostingView<AnyView>?
  private var monitor: Any?
  private var isClosed = false

  private static let gap: CGFloat = 6
  private static let margin: CGFloat = 8
  private static let escapeKey: UInt16 = 53

  init(edge: DayflowPopupEdge) { self.edge = edge }

  func setContent(_ new: AnyView) {
    content = AnyView(
      new.fixedSize()
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: { [weak self] size in
          self?.place(size)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    hosting?.rootView = content
  }

  func show() {
    guard !isClosed, panel == nil, let parent = anchor?.window else { return }
    let hosting = NSHostingView(rootView: content)
    let size = hosting.fittingSize
    // From here on the size comes from `place`; the view must not resize the window itself.
    hosting.sizingOptions = []
    hosting.autoresizingMask = [.width, .height]
    let panel = DayflowPopupPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.animationBehavior = .none
    panel.collectionBehavior = [.fullScreenAuxiliary]
    panel.appearance = parent.effectiveAppearance
    let container = NSView(frame: NSRect(origin: .zero, size: size))
    hosting.frame = container.bounds
    container.addSubview(hosting)
    panel.contentView = container
    self.panel = panel
    self.hosting = hosting

    place(size)
    panel.alphaValue = 0
    parent.addChildWindow(panel, ordered: .above)
    panel.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup {
      $0.duration = 0.14
      panel.animator().alphaValue = 1
    }
    monitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
    ) { [weak self] event in
      MainActor.assumeIsolated {
        guard let self else { return event }
        return self.handle(event)
      }
    }
  }

  func close() {
    isClosed = true
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    guard let panel else { return }
    self.panel = nil
    let parent = panel.parent
    if panel.isKeyWindow { parent?.makeKey() }
    NSAnimationContext.runAnimationGroup {
      $0.duration = 0.1
      panel.animator().alphaValue = 0
    } completionHandler: {
      MainActor.assumeIsolated {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
      }
    }
  }

  /// Nil swallows the event.
  private func handle(_ event: NSEvent) -> NSEvent? {
    guard let panel else { return event }
    switch event.type {
    case .keyDown:
      guard event.keyCode == Self.escapeKey, event.window === panel,
        (panel.firstResponder as? NSTextView)?.hasMarkedText() != true
      else { return event }
      onDismiss()
      return nil
    case .scrollWheel:
      // Scrolling would pull the control away from under its popup.
      return isInside(event.window) ? event : nil
    default:
      if isInside(event.window) { return event }
      // A click on the control itself only closes; it must not open the popup again. Asked
      // first, because dismissing takes the anchor away.
      let isOnAnchor = isOnAnchor(event)
      onDismiss()
      return isOnAnchor ? nil : event
    }
  }

  private func isInside(_ window: NSWindow?) -> Bool {
    var window = window
    while let current = window {
      if current === panel { return true }
      window = current.parent
    }
    return false
  }

  private func isOnAnchor(_ event: NSEvent) -> Bool {
    guard let anchor, event.window === anchor.window else { return false }
    return anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil))
  }

  private func place(_ size: CGSize) {
    guard let panel, let anchor, let window = anchor.window, size.width > 0, size.height > 0
    else { return }
    let control = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
    let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? control
    panel.setFrame(
      Self.frame(size: size, control: control, screen: screen, edge: edge), display: true)
    panel.invalidateShadow()
  }

  private static func frame(
    size: CGSize, control: NSRect, screen: NSRect, edge: DayflowPopupEdge
  ) -> NSRect {
    DayflowPopupPlacement.frame(
      size: size, control: control, screen: screen.insetBy(dx: margin, dy: margin), edge: edge,
      gap: gap)
  }
}

enum DayflowPopupPlacement {
  /// Screen coordinates, so a higher `y` is further up.
  static func frame(
    size: CGSize, control: CGRect, screen: CGRect, edge: DayflowPopupEdge, gap: CGFloat
  ) -> CGRect {
    var origin: CGPoint
    switch edge {
    case .bottom:
      origin = CGPoint(x: control.minX, y: control.minY - gap - size.height)
      if origin.y < screen.minY, control.maxY + gap + size.height <= screen.maxY {
        origin.y = control.maxY + gap
      }
    case .trailing:
      origin = CGPoint(x: control.maxX + gap, y: control.maxY - size.height)
      if origin.x + size.width > screen.maxX, control.minX - gap - size.width >= screen.minX {
        origin.x = control.minX - gap - size.width
      }
    }
    // When it fits nowhere, the top left corner matters most.
    origin.x = max(min(origin.x, screen.maxX - size.width), screen.minX)
    origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)
    return CGRect(origin: origin, size: size)
  }
}
