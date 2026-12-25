//
//  GlassSettings.swift
//  Dayflow
//
//  The system's own controls for the settings, in the glass look.
//

import SwiftUI

/// A pop-up button that names the current choice.
struct GlassSettingsPicker<Value: Hashable>: View {
  let label: String
  let selection: Value
  let options: [(value: Value, label: String)]
  let onSelect: (Value) -> Void

  var body: some View {
    Picker(label, selection: Binding(get: { selection }, set: onSelect)) {
      ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
    }
    .labelsHidden()
    .fixedSize()
  }
}

/// A date with the system's calendar behind it.
struct GlassDateRow: View {
  let label: String
  @Binding var date: Date

  var body: some View {
    SettingsRow(label: label) {
      DatePicker(label, selection: $date, displayedComponents: .date)
        .datePickerStyle(.compact)
        .labelsHidden()
    }
  }
}

/// A permission of macOS as a plain row of a settings box.
struct GlassPermissionRow: View {
  let title: String
  let detail: LocalizedStringKey
  let isGranted: Bool
  let isEnabled: Bool
  let onGrant: () -> Void
  let onQuitAndReopen: (() -> Void)?

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.system(size: 13))
        Text(detail)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      if isGranted {
        Label("Granted", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green)
          .font(.callout)
      } else {
        VStack(alignment: .trailing, spacing: 4) {
          Button("Grant", action: onGrant)
            .buttonStyle(GlassContentButtonStyle(isPrimary: true))
            .disabled(!isEnabled)
          if let onQuitAndReopen {
            Button("Quit and Reopen", action: onQuitAndReopen)
              .buttonStyle(.link)
              .font(.callout)
          }
        }
      }
    }
    .padding(.vertical, SettingsStyle.rowVerticalPadding)
    .opacity(isEnabled || isGranted ? 1 : 0.5)
  }
}
