//
//  AgentDayStore.swift
//  Dayflow
//
//  Reads the days that AgentPlayback writes to disk, and asks it for new ones while the page is
//  open.
//

import SwiftUI

@MainActor
final class AgentDayStore: ObservableObject {
  static let shared = AgentDayStore()

  @Published private(set) var day: AgentDay?
  @Published private(set) var index = AgentDayIndex()
  /// The day that `day` belongs to; nil until something was read.
  @Published private(set) var loadedKey: String?
  /// Whether the last file could not be understood, for example after an update of AgentPlayback.
  @Published private(set) var isUnreadable = false
  /// A day the person went to. Without one the page shows today, also after the day changes.
  @Published private var chosenKey: String?
  @Published private var colorChoices: [String: Int]

  private let folder: URL
  private let defaults: UserDefaults
  private let now: () -> Date
  private static let colorsKey = "agentProjectColors"
  /// How often today is read again while the page is open.
  private static let refreshInterval: TimeInterval = 300

  init(
    folder: URL = AgentPlaybackHost.dataDirectory.appendingPathComponent("data"),
    defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init
  ) {
    self.folder = folder
    self.defaults = defaults
    self.now = now
    colorChoices = defaults.dictionary(forKey: Self.colorsKey) as? [String: Int] ?? [:]
  }

  // MARK: Which day

  /// Like in the timeline, a day starts at 4 in the morning.
  var todayKey: String { Self.key(now().addingTimeInterval(-4 * 3600)) }
  var key: String { chosenKey ?? todayKey }
  var isToday: Bool { key == todayKey }
  var date: Date { Self.date(key) ?? now() }
  /// The index is empty without AgentPlayback, but there can still be sessions.
  var canGoBack: Bool { index.days.first.map { $0 < key } ?? true }

  func go(to date: Date) {
    let key = min(Self.key(date), todayKey)
    chosenKey = key == todayKey ? nil : key
    Task { await load() }
  }

  func move(by days: Int) {
    if let date = Calendar.current.date(byAdding: .day, value: days, to: date) { go(to: date) }
  }

  private static func key(_ date: Date) -> String { formatter.string(from: date) }
  private static func date(_ key: String) -> Date? {
    formatter.date(from: key).flatMap {
      Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: $0)
    }
  }
  private static let formatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }()

  // MARK: Reading

  func load() async {
    let key = key
    let folder = folder
    let (index, result) = await Task.detached(priority: .userInitiated) {
      let index = (try? Data(contentsOf: folder.appendingPathComponent("days.json")))
        .flatMap { try? JSONDecoder().decode(AgentDayIndex.self, from: $0) }
      let file = folder.appendingPathComponent("day-\(key).json")
      let day = (try? Data(contentsOf: file))
        .map { data in Result { try JSONDecoder().decode(AgentDay.self, from: data) } }
      return (index, day)
    }.value
    guard key == self.key else { return }
    if let index, index != self.index { self.index = index }
    switch result {
    case .success(let day):
      if day != self.day { self.day = day }
      isUnreadable = false
    case .failure:
      // The file may just be written. Only a day that was never read is a problem.
      if loadedKey != key { (day, isUnreadable) = (nil, true) }
    case nil:
      (day, isUnreadable) = (nil, false)
    }
    if loadedKey != key { loadedKey = key }
  }

  /// Runs while the page is open. `server` is nil until AgentPlayback has started.
  func follow(server: URL?) async {
    await load()
    guard let server else { return }
    // Reads the older days in the background. AgentPlayback skips it if it was done just before.
    await Self.post("api/scan", to: server)
    var lastRefresh = now()
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(index.isPartial || isUnreadable ? 1 : 10))
      guard !Task.isCancelled else { return }
      if !index.isPartial, now().timeIntervalSince(lastRefresh) > Self.refreshInterval {
        await Self.post("api/scan/today", to: server)
        lastRefresh = now()
      }
      await load()
    }
  }

  func refresh(server: URL) async {
    await Self.post("api/scan/today", to: server)
    await load()
  }

  private static func post(_ path: String, to server: URL) async {
    var request = URLRequest(url: server.appendingPathComponent(path))
    request.httpMethod = "POST"
    request.timeoutInterval = 120
    _ = try? await URLSession.shared.data(for: request)
  }

  // MARK: Colors

  /// Orange is the app's accent color and gray stands for everything else.
  /// The system's own colors look different in the inspector than on the page, so these are fixed.
  static let colors: [Color] = [
    dynamic("0088FF", "0091FF"), dynamic("00B5C2", "00D2E0"), dynamic("B52FD0", "C95CF0"),
    dynamic("FF2D55", "FF5577"), dynamic("2FB350", "30D158"), dynamic("6155F5", "7D7AFF"),
    dynamic("E0B000", "FFD600"), dynamic("AC7F5E", "B78A66"),
  ]

  private static func dynamic(_ light: String, _ dark: String) -> Color {
    let (light, dark) = (NSColor(Color(hex: light)), NSColor(Color(hex: dark)))
    return Color(
      nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      })
  }

  /// A project keeps its color on every day.
  func color(of project: String) -> Color {
    colorIndex(of: project).map { Self.colors[$0] } ?? .gray
  }

  func colorIndex(of project: String) -> Int? {
    if let choice = colorChoices[project], Self.colors.indices.contains(choice) { return choice }
    guard project != "Other" else { return nil }
    let place =
      index.projectOrder.firstIndex(of: project)
      ?? project.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
    return place % Self.colors.count
  }

  func setColor(_ index: Int?, of project: String) {
    colorChoices[project] = index
    defaults.set(colorChoices, forKey: Self.colorsKey)
  }
}
