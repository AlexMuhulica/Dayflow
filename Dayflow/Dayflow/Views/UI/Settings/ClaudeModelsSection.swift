//
//  ClaudeModelsSection.swift
//  Dayflow
//
//  Shows and changes the Claude model and effort behind each part of Dayflow.
//

import SwiftUI

struct ClaudeModelsSection: View {
  @AppStorage(ClaudeModelPreferences.storageKey) private var stored = Data()

  var body: some View {
    // Read here, not in the closures below, so that every change redraws the rows.
    let hasChanges = !stored.isEmpty
    return SettingsSection(
      title: String(localized: "Claude models"),
      subtitle: String(
        localized:
          "Used whenever Dayflow runs through the Claude CLI. Bigger models and more effort use up your Claude limit faster."
      ),
      trailing: {
        if hasChanges {
          SettingsSecondaryButton(
            title: String(localized: "Reset"), systemImage: "arrow.counterclockwise"
          ) { ClaudeModelPreferences.reset() }
        }
      }
    ) {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(ClaudeFeature.allCases) { feature in
          SettingsRow(
            label: feature.title, subtitle: feature.note,
            showsDivider: feature != ClaudeFeature.allCases.last
          ) {
            HStack(spacing: 8) {
              DayflowDropdown(
                title: String(localized: "Model"), selection: binding(feature, \.model),
                options: ClaudeModel.allCases.map { DayflowOption(value: $0, title: $0.title) })
              DayflowDropdown(
                title: String(localized: "Effort"), selection: binding(feature, \.effort),
                options: ClaudeEffort.allCases.map { DayflowOption(value: $0, title: $0.title) })
            }
          }
        }
      }
    }
  }

  private func binding<Value>(
    _ feature: ClaudeFeature, _ path: WritableKeyPath<ClaudeModelChoice, Value>
  ) -> Binding<Value> {
    Binding(
      get: { ClaudeModelPreferences.choice(for: feature)[keyPath: path] },
      set: { new in
        var choice = ClaudeModelPreferences.choice(for: feature)
        choice[keyPath: path] = new
        ClaudeModelPreferences.set(choice, for: feature)
      })
  }
}
