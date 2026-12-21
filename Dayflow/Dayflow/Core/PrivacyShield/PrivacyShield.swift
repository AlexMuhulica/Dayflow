import Combine
import CoreGraphics
import Foundation

/// The masker the screen recorder runs on each captured frame. It sits outside the main actor behind a lock,
/// because the recorder reads it from its own capture tasks; `PrivacyShield` is the only writer.
final class PrivacyShieldMaskerBox: @unchecked Sendable {
  static let shared = PrivacyShieldMaskerBox()

  private let lock = NSLock()
  private var masker: PrivacyShieldHelper?

  /// The masker to run on a captured frame, or nil when the shield shouldn't touch frames right now.
  func current() -> PrivacyShieldHelper? {
    lock.lock()
    defer { lock.unlock() }
    return masker
  }

  /// Replacing or clearing the masker stops the old one's helper process.
  func set(_ newValue: PrivacyShieldHelper?) {
    lock.lock()
    let old = masker
    masker = newValue
    lock.unlock()
    if old !== newValue { old?.stop() }
  }
}

/// The Privacy Shield feature: the user's on/off switch, the Pro/Plus gate, getting the model onto this Mac,
/// and handing the screen recorder a masker while it's on.
///
/// It masks while the switch is on, the account has an active Dayflow Pro or Plus plan, and the model is
/// loaded. At launch the account takes a few seconds to load (or fails to, offline), so until it does the
/// last plan seen on this Mac counts, and an installed model starts masking right away.
@MainActor
final class PrivacyShield: ObservableObject {
  static let shared = PrivacyShield()

  enum Status: Equatable {
    case off
    case preparing
    case on
    case failed
  }

  private static let enabledKey = "privacyShieldEnabled"
  private static let calloutDismissedKey = "privacyShieldCalloutDismissed"
  private static let lastKnownEntitledKey = "privacyShieldLastKnownEntitled"

  @Published private(set) var isEnabled: Bool
  @Published private(set) var status: Status = .off
  @Published private(set) var calloutDismissed: Bool
  /// Shows the upgrade modal over the main window.
  @Published var showUpgrade = false

  private var accountObserver: AnyCancellable?
  private var prepareTask: Task<Void, Never>?
  /// Identifies the current prepare, so a cancelled one never clears or overrides a newer one.
  private var prepareID = UUID()
  /// Set when the upgrade modal sent the user to Settings to buy a plan: the shield turns on once
  /// the plan arrives (until the app quits).
  private var enableWhenEntitled = false
  /// When the upgrade modal's button was clicked, for timing the rest of the upgrade.
  private var upgradeClickedAt: Date?
  /// When the upgrade modal opened, for how long it stayed up.
  private var upgradeShownAt: Date?
  /// When the current prepare started, and whether it had to download the model.
  private var prepareStartedAt: Date?
  private var prepareDownloaded = false
  /// Whether an account was signed in at the last account update, to spot a sign-in mid-upgrade.
  private var wasSignedIn = false

  private init() {
    isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
    calloutDismissed = UserDefaults.standard.bool(forKey: Self.calloutDismissedKey)
  }

  /// Local fork: Privacy Shield runs completely offline via LocalPIIScorer without a remote plan.
  var isEntitled: Bool { true }

  /// Local fork always allows enabling Privacy Shield immediately without waiting for remote auth.
  private var effectivelyEntitled: Bool { true }

  /// What the footer switch shows: on whenever the shield is on or getting ready, never just because it was asked for.
  var showsOn: Bool {
    isEnabled && status != .off
  }

  /// Call once at launch. Starts the local Privacy Shield immediately when enabled.
  func start() {
    guard accountObserver == nil else { return }
    let auth = DayflowAuthManager.shared
    accountObserver = auth.$user.combineLatest(auth.$entitlements)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _, _ in
        MainActor.assumeIsolated {
          self?.refresh()
        }
      }
    refresh()
  }

  /// True between the upgrade modal's button and the plan arriving, so Settings can tell that a
  /// checkout came from the Privacy Shield.
  var isUpgradeInProgress: Bool { enableWhenEntitled }

  /// The footer toggle. Without Pro or Plus it opens the upgrade modal instead of turning on.
  func toggleTapped() {
    AnalyticsService.shared.capture(
      "privacy_shield_toggle_clicked",
      [
        "was_on": showsOn, "entitled": effectivelyEntitled, "status": Self.name(status),
        "signed_in": DayflowAuthManager.shared.user != nil,
        "callout_visible": !calloutDismissed,
      ])
    dismissCallout(method: "toggle")
    if showsOn {
      setEnabled(false, source: "toggle")
    } else if effectivelyEntitled {
      setEnabled(true, source: "toggle")
    } else {
      showUpgrade = true
      upgradeShownAt = Date()
      AnalyticsService.shared.capture(
        "privacy_shield_upgrade_shown",
        ["source": "toggle", "signed_in": DayflowAuthManager.shared.user != nil])
    }
  }

  /// The upgrade modal's button: closes it, and turns the shield on once a Pro or Plus plan lands.
  func upgradeRequested() {
    AnalyticsService.shared.capture(
      "privacy_shield_upgrade_clicked",
      [
        "seconds_open": secondsSince(upgradeShownAt) as Any,
        "signed_in": DayflowAuthManager.shared.user != nil,
      ])
    showUpgrade = false
    upgradeShownAt = nil
    enableWhenEntitled = true
    upgradeClickedAt = Date()
  }

  /// The upgrade modal closed without the upgrade button. `method` is how: "close_button",
  /// "backdrop" or "escape".
  func upgradeDismissed(method: String) {
    guard showUpgrade else { return }
    AnalyticsService.shared.capture(
      "privacy_shield_upgrade_closed",
      ["method": method, "seconds_open": secondsSince(upgradeShownAt) as Any])
    showUpgrade = false
    upgradeShownAt = nil
  }

  /// `source` says what turned it on or off: "toggle" (the footer switch) or "after_upgrade"
  /// (a plan arrived after the upgrade modal).
  func setEnabled(_ enabled: Bool, source: String) {
    isEnabled = enabled
    UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
    AnalyticsService.shared.capture(
      "privacy_shield_toggled", ["enabled": enabled, "source": source])
    refresh()
  }

  /// `method` is "close_button" or "toggle" (the callout goes away once the switch is used).
  func dismissCallout(method: String) {
    guard !calloutDismissed else { return }
    calloutDismissed = true
    UserDefaults.standard.set(true, forKey: Self.calloutDismissedKey)
    AnalyticsService.shared.capture("privacy_shield_callout_dismissed", ["method": method])
  }

  private func secondsSince(_ date: Date?) -> Int? {
    date.map { Int(Date().timeIntervalSince($0)) }
  }

  private static func name(_ status: Status) -> String {
    switch status {
    case .off: return "off"
    case .preparing: return "preparing"
    case .on: return "on"
    case .failed: return "failed"
    }
  }

  /// Brings the masker in line with the switch and the plan.
  private func refresh() {
    guard isEnabled && effectivelyEntitled else {
      cancelPrepare()
      PrivacyShieldMaskerBox.shared.set(nil)
      status = .off
      return
    }
    guard PrivacyShieldMaskerBox.shared.current() == nil, prepareTask == nil else { return }
    status = .preparing
    prepareStartedAt = Date()
    prepareDownloaded = false
    AnalyticsService.shared.capture(
      "privacy_shield_prepare_started",
      ["model_installed": PrivacyShieldModelStore.installedVersion() != nil])
    let id = UUID()
    prepareID = id
    prepareTask = Task { [weak self] in
      await self?.prepare(id: id)
    }
  }

  private func cancelPrepare() {
    prepareTask?.cancel()
    prepareTask = nil
    prepareID = UUID()
  }

  /// Loads the installed model, downloading it first when this Mac doesn't have the backend's current version.
  /// A model that is installed but won't load is deleted and downloaded once more.
  private func prepare(id: UUID) async {
    let started = Date()
    do {
      var masker: PrivacyShieldHelper?
      for attempt in 0..<2 where masker == nil {
        let version = try await installCurrentVersion(started: started)
        do {
          // The helper process loads and warms up the models; this waits until it's ready.
          masker = try await Task.detached(priority: .utility) {
            try PrivacyShieldHelper.start(version: version)
          }.value
        } catch PrivacyShieldHelperError.modelLoadFailed {
          // A damaged install (or one that no longer loads after an OS update): start over once.
          PrivacyShieldModelStore.removeAll()
          if attempt == 1 { throw PrivacyShieldHelperError.modelLoadFailed }
        }
        try Task.checkCancellation()
      }
      guard id == prepareID, isEnabled, effectivelyEntitled, let masker else {
        masker?.stop()
        return
      }
      PrivacyShieldMaskerBox.shared.set(masker)
      status = .on
      prepareTask = nil
      AnalyticsService.shared.capture(
        "privacy_shield_ready",
        [
          "seconds": secondsSince(prepareStartedAt) as Any, "downloaded": prepareDownloaded,
          "version": PrivacyShieldModelStore.installedVersion() ?? "",
        ])
    } catch {
      // Turned off or lost the plan mid-download: refresh() already set the status.
      guard id == prepareID, !(error is CancellationError), !Task.isCancelled else { return }
      prepareTask = nil
      status = .failed
      // Domain and code only: a URLError's description carries the signed download link.
      let nsError = error as NSError
      AnalyticsService.shared.capture(
        "privacy_shield_prepare_failed",
        [
          "error_type": String(describing: type(of: error)), "error_domain": nsError.domain,
          "error_code": nsError.code,
          "seconds": secondsSince(prepareStartedAt) as Any,
        ])
    }
  }

  /// Uses an installed Core ML model if one exists on disk, otherwise the built-in local PII engine.
  private func installCurrentVersion(started: Date) async throws -> String {
    if let installed = PrivacyShieldModelStore.installedVersion() {
      return installed
    }
    return PrivacyShieldModelStore.localVersion
  }
}
