//
//  AntigravityUsageCardView.swift
//  Dayflow
//
//  Shows Dayflow-specific Antigravity CLI token & request usage (broken down by
//  5h / today / 7d and by feature: Timeline, Flow, Chat, Daily Recap), plus an
//  on-demand view of the account-wide `agy usage` quota.
//

import SwiftUI

struct AntigravityUsageCardView: View {
  enum Window: String, CaseIterable {
    case fiveHours = "5 Std."
    case today = "Heute"
    case sevenDays = "7 Tage"

    func cutoff(now: Date = Date()) -> Date {
      switch self {
      case .fiveHours: return now.addingTimeInterval(-5 * 3600)
      case .today: return Calendar.current.startOfDay(for: now)
      case .sevenDays: return now.addingTimeInterval(-7 * 24 * 3600)
      }
    }
  }

  @ObservedObject private var store = AntigravityUsageStore.shared
  @State private var selectedWindow: Window = .fiveHours
  @State private var quotaLines: [String] = []
  @State private var isLoadingQuota = false
  @State private var quotaLoadedOnce = false

  var body: some View {
    let cutoff = selectedWindow.cutoff()
    let summary = store.summary(since: cutoff)
    let breakdown = store.breakdown(since: cutoff)

    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Dayflow-Verbrauch (nur diese App)")
          .font(.custom("Figtree", size: 12.5).weight(.semibold))
          .foregroundColor(SettingsStyle.text)

        Spacer()

        Picker("Zeitraum", selection: $selectedWindow) {
          ForEach(Window.allCases, id: \.self) { window in
            Text(window.rawValue).tag(window)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 195)
      }

      HStack(spacing: 10) {
        statBox(
          title: "Aufrufe",
          value: "\(summary.calls)",
          subtitle: selectedWindow.rawValue
        )
        statBox(
          title: "Input (neu)",
          value: AntigravityUsageStore.formatTokenCount(summary.uncachedInputTokens),
          subtitle: summary.inputTokens > 0
            ? "\(summary.cacheHitPercentage)% Cache" : "kein Cache"
        )
        statBox(
          title: "Output",
          value: AntigravityUsageStore.formatTokenCount(summary.outputTokens),
          subtitle: summary.thinkingTokens > 0
            ? "inkl. \(AntigravityUsageStore.formatTokenCount(summary.thinkingTokens)) Thinking"
            : "Gesamt: \(AntigravityUsageStore.formatTokenCount(summary.totalTokens))"
        )
      }

      if !breakdown.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(breakdown, id: \.source) { item in
            HStack(spacing: 8) {
              Text(item.source.displayName)
                .font(.custom("Figtree", size: 12).weight(.medium))
                .foregroundColor(SettingsStyle.text)
              Spacer()
              Text("\(item.summary.calls)×")
                .font(.custom("Figtree", size: 11.5).monospacedDigit())
                .foregroundColor(SettingsStyle.secondary)
              Text(
                "\(AntigravityUsageStore.formatTokenCount(item.summary.uncachedInputTokens)) neu / \(AntigravityUsageStore.formatTokenCount(item.summary.outputTokens)) out"
              )
              .font(.custom("Figtree", size: 11.5).monospacedDigit())
              .foregroundColor(SettingsStyle.meta)
            }
          }
        }
        .padding(.top, 2)
      } else {
        Text("In diesem Zeitraum wurden noch keine Dayflow-Aufrufe über `agy` protokolliert.")
          .font(.custom("Figtree", size: 11.5))
          .foregroundColor(SettingsStyle.meta)
      }

      Rectangle().fill(SettingsStyle.divider).frame(height: 1)

      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Antigravity Account-Kontingent (gesamt)")
            .font(.custom("Figtree", size: 11.5).weight(.medium))
            .foregroundColor(SettingsStyle.secondary)

          if isLoadingQuota {
            Text("Lade `agy usage`…")
              .font(.custom("Figtree", size: 11))
              .foregroundColor(SettingsStyle.meta)
          } else if !quotaLines.isEmpty {
            ForEach(quotaLines, id: \.self) { line in
              Text(line)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(SettingsStyle.meta)
            }
          } else {
            Text("Klicke auf Aktualisieren, um das aktuelle 5h-/Wochen-Limit zu laden.")
              .font(.custom("Figtree", size: 11))
              .foregroundColor(SettingsStyle.meta)
          }
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 6) {
          Button(isLoadingQuota ? "Lädt…" : "Aktualisieren") {
            refreshQuota()
          }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 11.5).weight(.medium))
          .foregroundColor(SettingsStyle.text)
          .disabled(isLoadingQuota)
          .pointingHandCursor()

          if !store.entries.isEmpty {
            Button("Log leeren") {
              store.clear()
            }
            .buttonStyle(.plain)
            .font(.custom("Figtree", size: 11))
            .foregroundColor(SettingsStyle.meta)
            .pointingHandCursor()
          }
        }
      }
    }
    .padding(14)
    .background(
      RoundedRectangle(cornerRadius: 10)
        .fill(SettingsStyle.editorFill)
        .overlay(
          RoundedRectangle(cornerRadius: 10)
            .stroke(SettingsStyle.editorBorder, lineWidth: 1)
        )
    )
    .onAppear {
      if !quotaLoadedOnce {
        quotaLoadedOnce = true
        refreshQuota()
      }
    }
  }

  private func statBox(title: String, value: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
        .font(.custom("Figtree", size: 11))
        .foregroundColor(SettingsStyle.meta)
      Text(value)
        .font(.custom("Figtree", size: 16).weight(.semibold).monospacedDigit())
        .foregroundColor(SettingsStyle.text)
      Text(subtitle)
        .font(.custom("Figtree", size: 10.5))
        .foregroundColor(SettingsStyle.secondary)
        .lineLimit(1)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 8)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 8)
        .fill(Color.primary.opacity(0.04))
    )
  }

  private func refreshQuota() {
    guard !isLoadingQuota else { return }
    isLoadingQuota = true
    Task {
      let lines = await AntigravityUsageStore.fetchAccountQuotaLines()
      await MainActor.run {
        quotaLines = lines
        isLoadingQuota = false
      }
    }
  }
}
