//
//  GlassFlow.swift
//  Dayflow
//
//  Flow's choices and buttons as system controls, in the glass look. The page is always dark.
//

import SwiftUI

/// One choice out of a few, as a segmented control.
struct GlassFlowChoice<Value: Hashable>: View {
  let title: String
  let options: [(value: Value, label: String)]
  @Binding var selection: Value

  var body: some View {
    Picker(title, selection: $selection) {
      ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
    }
    .pickerStyle(.segmented)
    .controlSize(.large)
    .labelsHidden()
  }
}

/// The buttons below the plan of a session.
struct GlassFlowStartRow: View {
  let start: () -> Void
  let preview: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Button(action: start) {
        Label("Start Flow session", systemImage: "play.fill").frame(maxWidth: .infinity)
      }
      .buttonStyle(GlassContentButtonStyle(isPrimary: true))
      Button("Test overlay", systemImage: "eye", action: preview)
        .buttonStyle(GlassContentButtonStyle())
    }
    .controlSize(.extraLarge)
  }
}

/// The buttons of a running session.
struct GlassFlowControls: View {
  let isOnBreak: Bool
  let resume: () -> Void
  let startBreak: (Int) -> Void
  let check: () -> Void
  let end: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      if isOnBreak {
        Button(action: resume) {
          Label("Back to work", systemImage: "play.fill").frame(maxWidth: .infinity)
        }
        .buttonStyle(GlassContentButtonStyle(isPrimary: true))
      } else {
        Menu {
          Button("5-minute break") { startBreak(5) }
          Button("10-minute break") { startBreak(10) }
          Button("15-minute break") { startBreak(15) }
        } label: {
          Label("Break", systemImage: "cup.and.saucer").frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        Button("Check now", systemImage: "camera.viewfinder", action: check)
          .buttonStyle(GlassContentButtonStyle())
      }
      Button("End session", systemImage: "stop.fill", role: .destructive, action: end)
        .buttonStyle(GlassContentButtonStyle())
    }
  }
}
