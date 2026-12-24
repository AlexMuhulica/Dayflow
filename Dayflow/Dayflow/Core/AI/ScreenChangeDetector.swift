import CoreGraphics
import Foundation

/// Tells whether two screenshots show the same screen, without any model. Built for the timeline:
/// a screen nobody touched for ten minutes should be sent once, not ten times.
///
/// Compares small grayscale copies tile by tile, so a single new line of text counts as a change
/// while compression noise and the ticking menu-bar clock do not.
struct ScreenChangeDetector {
  private struct Thumbnail {
    let pixels: [UInt8]
    let height: Int
  }

  private static let width = 640
  private static let tile = 16
  /// Mean gray difference (0–255) from which a tile counts as changed.
  private static let tileThreshold = 4
  /// One changed tile is a blinking cursor or a spinner.
  private static let toleratedTiles = 1

  private var reference: Thumbnail?

  /// True when `image` looks like the last image that was not unchanged. An image that can't be
  /// compared counts as changed.
  mutating func isUnchanged(_ image: CGImage) -> Bool {
    guard let thumbnail = Self.thumbnail(of: image) else {
      reference = nil
      return false
    }
    if let reference, Self.changedTiles(reference, thumbnail) <= Self.toleratedTiles { return true }
    reference = thumbnail
    return false
  }

  private static func thumbnail(of image: CGImage) -> Thumbnail? {
    guard image.width > 0, image.height > 0 else { return nil }
    let height = max(tile * 2, image.height * width / image.width)
    var pixels = [UInt8](repeating: 0, count: width * height)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? Thumbnail(pixels: pixels, height: height) : nil
  }

  private static func changedTiles(_ a: Thumbnail, _ b: Thumbnail) -> Int {
    guard a.height == b.height else { return .max }
    var changed = 0
    // The first row of tiles is the menu bar with its clock.
    for top in stride(from: tile, to: a.height, by: tile) {
      let rows = top..<min(top + tile, a.height)
      for left in stride(from: 0, to: width, by: tile) {
        var difference = 0
        for row in rows {
          for index in (row * width + left)..<(row * width + left + tile) {
            difference += abs(Int(a.pixels[index]) - Int(b.pixels[index]))
          }
        }
        if difference >= tileThreshold * rows.count * tile { changed += 1 }
      }
    }
    return changed
  }
}
