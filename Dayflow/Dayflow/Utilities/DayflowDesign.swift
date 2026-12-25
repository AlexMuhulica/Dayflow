//
//  DayflowDesign.swift
//  Dayflow
//
//  The two looks of the app: the classic one, and glass, which follows the conventions of
//  current macOS (glass controls above frosted content, rounder corners, the system font).
//  The classic look must stay exactly as it is, so everything here only acts when glass is on.
//

import SwiftUI

enum DayflowDesign: String, CaseIterable, Identifiable {
  case classic
  case glass

  static let storageKey = "dayflowDesign"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .classic: return String(localized: "Classic")
    case .glass: return String(localized: "Glass")
    }
  }

  var other: DayflowDesign { self == .glass ? .classic : .glass }

  static func stored(in defaults: UserDefaults) -> DayflowDesign {
    // Onboarding was drawn for the classic look only.
    guard defaults.bool(forKey: "didOnboard") else { return .classic }
    return DayflowDesign(rawValue: defaults.string(forKey: storageKey) ?? "") ?? .glass
  }
}

@MainActor
final class DayflowDesignStore: ObservableObject {
  static let shared = DayflowDesignStore()

  /// For shapes and fonts, which can't read the environment. Written on the main thread only.
  nonisolated(unsafe) private(set) static var isGlass = false

  @Published private(set) var design: DayflowDesign
  var isGlass: Bool { design == .glass }

  /// Glass takes the app's accent color, or the one picked in System Settings. The classic look
  /// never had an app color, so without a picked one it keeps the system's blue. Its menus need
  /// `.tint(nil)`, their labels would turn blue.
  var tint: Color? {
    isGlass || defaults.object(forKey: "AppleAccentColor") != nil
      ? nil : Color(red: 0, green: 122 / 255, blue: 1)
  }

  /// The accent color for views that draw it themselves.
  static var accent: Color { shared.tint ?? .accentColor }

  /// Flow's page is a dark picture, so the glass window is dark around it, too.
  @Published var showsDarkPage = false

  private let defaults: UserDefaults
  private var observer: NSObjectProtocol?

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    design = DayflowDesign.stored(in: defaults)
    Self.isGlass = design == .glass
    // Also covers the end of onboarding.
    observer = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.reload() }
    }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  func select(_ new: DayflowDesign) {
    defaults.set(new.rawValue, forKey: DayflowDesign.storageKey)
    reload()
  }

  private func reload() {
    let new = DayflowDesign.stored(in: defaults)
    guard new != design else { return }
    // First, because the views rebuild their shapes as soon as `design` changes.
    Self.isGlass = new == .glass
    design = new
  }
}

// MARK: - Corners

enum DayflowCorner {
  /// The classic corners are small. Glass rounds them the way macOS does, and big shapes gain
  /// less than small ones so nested corners keep fitting into each other.
  static func radius(_ classic: CGFloat, isGlass: Bool = DayflowDesignStore.isGlass) -> CGFloat {
    guard isGlass, classic > 0, classic <= 28 else { return classic }
    return classic <= 10 ? classic * 1.4 : classic + 4
  }

  /// For wide cards that are nearly square in the classic look. The result still goes through
  /// `radius`, like every other corner.
  static func card(_ classic: CGFloat) -> CGFloat {
    DayflowDesignStore.isGlass ? 10 : classic
  }
}

// These two stand in front of SwiftUI's versions for the whole app, so the hundreds of places
// that name a corner radius follow the design without each having to ask for it. They return
// SwiftUI's own shape, and in the classic look with the very same radius.

func RoundedRectangle(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous)
  -> SwiftUI.RoundedRectangle
{
  SwiftUI.RoundedRectangle(cornerRadius: DayflowCorner.radius(cornerRadius), style: style)
}

extension View {
  func cornerRadius(_ radius: CGFloat) -> some View {
    clipShape(SwiftUI.RoundedRectangle(cornerRadius: DayflowCorner.radius(radius)))
  }
}

// MARK: - Type

/// Turns the classic sizes into those of the macOS text styles (Large Title 26, Title 22, 17
/// and 15, Body 13, Callout 12, Subheadline 11, Footnote 10), so a page has only a few of them.
enum DayflowType {
  static func text(_ classic: CGFloat) -> CGFloat {
    switch classic {
    case ..<8: return classic
    case ..<10.6: return 10
    case ..<11.8: return 11
    case ..<12.4: return 12
    case ..<14.6: return 13
    case ..<16.6: return 15
    case ..<19: return 17
    default: return (classic * 0.92).rounded()
    }
  }

  /// The serif of the headings is narrow; the system font takes the same room when smaller.
  static func title(_ classic: CGFloat) -> CGFloat {
    switch classic {
    case ..<17: return 13
    case ..<23: return 15
    case ..<28: return 17
    case ..<35: return 22
    case ..<45: return 26
    default: return (classic * 0.7).rounded()
    }
  }
}

extension Font {
  /// Stands in front of SwiftUI's version: glass sets everything in the system font, in the
  /// sizes of the macOS text styles.
  static func custom(_ name: String, size: CGFloat) -> Font { dayflow(name, size: size) }

  static func dayflow(_ name: String, size: CGFloat) -> Font {
    if DayflowDesignStore.isGlass {
      if name.hasPrefix("Instrument") {
        return .system(size: DayflowType.title(size), weight: size >= 24 ? .bold : .semibold)
      }
      if let weight = systemWeight(ofFigtree: name) {
        return .system(size: DayflowType.text(size), weight: weight)
      }
    }
    // What the version without a text style stands for.
    return custom(name, size: size, relativeTo: .body)
  }

  private static func systemWeight(ofFigtree name: String) -> Font.Weight? {
    switch name {
    case "Figtree", "Figtree-Regular": return .regular
    case "Figtree-Medium": return .medium
    case "Figtree-SemiBold": return .semibold
    case "Figtree-Bold": return .bold
    default: return nil
    }
  }
}

extension NSFont {
  /// The same for AppKit's text views and for measuring text.
  static func dayflow(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    if DayflowDesignStore.isGlass {
      return .systemFont(ofSize: DayflowType.text(size), weight: weight)
    }
    return NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
  }
}
