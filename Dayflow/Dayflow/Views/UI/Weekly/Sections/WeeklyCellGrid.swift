//
//  WeeklyCellGrid.swift
//  Dayflow
//
//  The small boxes of the weekly charts, drawn into one layer. As single views, the more than a
//  thousand boxes made the page stutter: AppKit asks every one of them for its place with each
//  step of scrolling.
//

import AppKit
import SwiftUI

struct WeeklyCellGrid: View {
  let rows: [[Color]]
  let cellSize: CGSize
  let gap: CGFloat
  let cornerRadius: CGFloat
  /// The tooltip of a box, by row and column. Leave it out for exported pictures, which can't
  /// contain AppKit views.
  var help: ((Int, Int) -> String)?

  private var size: CGSize {
    let columns = rows.map(\.count).max() ?? 0
    func length(_ count: Int, _ side: CGFloat) -> CGFloat {
      max(0, CGFloat(count) * (side + gap) - gap)
    }
    return CGSize(
      width: length(columns, cellSize.width), height: length(rows.count, cellSize.height))
  }

  private func frame(row: Int, column: Int) -> CGRect {
    CGRect(
      origin: CGPoint(
        x: CGFloat(column) * (cellSize.width + gap), y: CGFloat(row) * (cellSize.height + gap)),
      size: cellSize)
  }

  var body: some View {
    let radius = DayflowCorner.radius(cornerRadius)
    Canvas { context, _ in
      // Boxes of the same color, like the many empty ones, are filled together.
      var paths: [Color: Path] = [:]
      for (row, colors) in rows.enumerated() {
        for (column, color) in colors.enumerated() {
          paths[color, default: Path()].addRoundedRect(
            in: frame(row: row, column: column),
            cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        }
      }
      for (color, path) in paths { context.fill(path, with: .color(color)) }
    }
    .frame(width: size.width, height: size.height)
    .overlay {
      if let help {
        WeeklyCellTooltips(
          rows: rows.map(\.count), frame: { frame(row: $0, column: $1) }, text: help)
      }
    }
  }
}

/// One tooltip per box; the text is only made when it is shown.
private struct WeeklyCellTooltips: NSViewRepresentable {
  let rows: [Int]
  let frame: (Int, Int) -> CGRect
  let text: (Int, Int) -> String

  func makeNSView(context: Context) -> TooltipView { TooltipView() }

  func updateNSView(_ view: TooltipView, context: Context) {
    view.text = text
    view.frameOfCell = frame
    view.rows = rows
  }

  final class TooltipView: NSView, NSViewToolTipOwner {
    var text: ((Int, Int) -> String)?
    var frameOfCell: ((Int, Int) -> CGRect)?
    var rows: [Int] = [] {
      didSet { if rows != oldValue { rebuild() } }
    }
    private var cells: [NSView.ToolTipTag: (row: Int, column: Int)] = [:]

    override var isFlipped: Bool { true }

    private func rebuild() {
      removeAllToolTips()
      cells = [:]
      guard let frameOfCell else { return }
      for (row, count) in rows.enumerated() {
        for column in 0..<count {
          let tag = addToolTip(frameOfCell(row, column), owner: self, userData: nil)
          cells[tag] = (row, column)
        }
      }
    }

    func view(
      _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
      userData data: UnsafeMutableRawPointer?
    ) -> String {
      cells[tag].flatMap { text?($0.row, $0.column) } ?? ""
    }
  }
}
