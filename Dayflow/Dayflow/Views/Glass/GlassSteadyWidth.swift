//
//  GlassSteadyWidth.swift
//  Dayflow
//
//  Keeps a page from being laid out again for every frame while the column next to it slides in
//  or out. The page gets its final width at once and the column uncovers or covers it.
//

import SwiftUI

struct GlassSteadyWidth: ViewModifier {
  /// Whether the column next to the page is shown.
  let isColumnShown: Bool
  let column: GlassColumnWidth
  /// The side of the page that doesn't move.
  let edge: HorizontalEdge

  @State private var heldWidth: CGFloat?
  @State private var page = GlassColumnWidth(0)
  @State private var release: Task<Void, Never>?

  func body(content: Content) -> some View {
    SteadyLayout(width: heldWidth, edge: edge) { content }
      .clipShape(HorizontalClip())
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        page.width = $0
      }
      .onChange(of: isColumnShown) { _, isShown in hold(isShown) }
  }

  private func hold(_ isShown: Bool) {
    guard page.width > 0 else { return }
    let target = (heldWidth ?? page.width) + (isShown ? -column.width : column.width)
    guard target > 0 else { return }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) { heldWidth = target }
    release?.cancel()
    release = Task {
      try? await Task.sleep(for: .milliseconds(450))
      guard !Task.isCancelled else { return }
      withTransaction(transaction) { heldWidth = nil }
    }
  }
}

/// The same for the main window's sidebar. A page with an inspector uses it inside, next to the
/// inspector: around both, it would take the space for the toolbar away from them.
struct GlassSteadySidebar: ViewModifier {
  @Environment(\.glassSidebar) private var sidebar

  func body(content: Content) -> some View {
    content.modifier(
      GlassSteadyWidth(isColumnShown: sidebar.isShown, column: sidebar.width, edge: .trailing))
  }
}

struct GlassSidebarState {
  var isShown = true
  let width: GlassColumnWidth
}

extension EnvironmentValues {
  private struct GlassSidebarKey: EnvironmentKey {
    @MainActor static let defaultValue = GlassSidebarState(width: GlassColumnWidth(210))
  }

  var glassSidebar: GlassSidebarState {
    get { self[GlassSidebarKey.self] }
    set { self[GlassSidebarKey.self] = newValue }
  }
}

/// The width of a column or page. Not observed, because it changes with every frame.
@MainActor
final class GlassColumnWidth {
  var width: CGFloat
  init(_ width: CGFloat) { self.width = width }
}

private struct SteadyLayout: Layout {
  let width: CGFloat?
  let edge: HorizontalEdge

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let size = ProposedViewSize(width: width ?? bounds.width, height: bounds.height)
    for view in subviews {
      view.place(
        at: CGPoint(x: edge == .leading ? bounds.minX : bounds.maxX, y: bounds.minY),
        anchor: edge == .leading ? .topLeading : .topTrailing, proposal: size)
    }
  }
}

/// Cuts off the sides only: the page scrolls under the toolbar.
private struct HorizontalClip: Shape {
  func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: 0, dy: -400)) }
}
