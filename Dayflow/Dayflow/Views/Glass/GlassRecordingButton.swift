//
//  GlassRecordingButton.swift
//  Dayflow
//
//  Pause and resume, in the toolbar. Only a stopped recording is tinted, because that is when
//  the button matters.
//

import SwiftUI

struct GlassRecordingButton: View {
  @ObservedObject private var appState = AppState.shared
  @ObservedObject private var pauseManager = PauseManager.shared

  private var mode: RecordingControlMode {
    RecordingControl.currentMode(appState: appState, pauseManager: pauseManager)
  }

  var body: some View {
    if mode == .active {
      Menu {
        Section("Pause recording") {
          ForEach(PausePresets.durations, id: \.analyticsValue) { duration in
            Button(Self.title(duration)) { pauseManager.pause(for: duration, source: .mainApp) }
          }
        }
      } label: {
        Label("Pause recording", systemImage: "pause.fill")
      }
      .menuIndicator(.hidden)
      .help("Pause recording")
    } else {
      Button(action: resume) {
        Label(resumeTitle, systemImage: "play.fill")
          .labelStyle(.titleAndIcon)
          .monospacedDigit()
      }
      .buttonStyle(.borderedProminent)
      .help("Resume recording")
    }
  }

  private var resumeTitle: String {
    let resume = String(localized: "Resume")
    guard case .pausedTimed = mode, let seconds = pauseManager.remainingSeconds, seconds > 0
    else { return resume }
    return resume + String(format: " · %d:%02d", seconds / 60, seconds % 60)
  }

  private func resume() {
    if mode == .stopped {
      RecordingControl.start(reason: "user_main_app")
    } else {
      pauseManager.resume(source: .userClickedMainApp)
    }
  }

  private static func title(_ duration: PauseDuration) -> String {
    guard let seconds = duration.timeInterval else { return String(localized: "Until I resume") }
    return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))
  }
}
