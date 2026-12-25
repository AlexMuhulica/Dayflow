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
    case fiveHours
    case today
    case sevenDays

    var displayName: String {
      switch self {
      case .fiveHours: return String(localized: "5 hr")
      case .today: return String(localized: "Today")
      case .sevenDays: return String(localized: "7 days")
      }
    }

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
        Text("Dayflow usage (this app only)")
          .font(.custom("Figtree", size: 12.5).weight(.semibold))
          .foregroundColor(SettingsStyle.text)

        Spacer()

        Picker("Period", selection: $selectedWindow) {
          ForEach(Window.allCases, id: \.self) { window in
            Text(window.displayName).tag(window)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 195)
      }

      HStack(spacing: 10) {
        statBox(
          title: String(localized: "Calls"),
          value: "\(summary.calls)",
          subtitle: selectedWindow.rawValue
        )
        statBox(
          title: String(localized: "Input (new)"),
          value: AntigravityUsageStore.formatTokenCount(summary.inputTokens),
          subtitle: summary.inputTokens > 0
            ? String(localized: "\(summary.cacheHitPercentage)% cached")
            : String(localized: "no cache")
        )
        statBox(
          title: "Output",
          value: AntigravityUsageStore.formatTokenCount(summary.outputTokens),
          subtitle: summary.thinkingTokens > 0
            ? String(
              localized:
                "incl. \(AntigravityUsageStore.formatTokenCount(summary.thinkingTokens)) thinking")
            : String(
              localized: "Total: \(AntigravityUsageStore.formatTokenCount(summary.totalTokens))")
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
                "\(AntigravityUsageStore.formatTokenCount(item.summary.inputTokens)) new / \(AntigravityUsageStore.formatTokenCount(item.summary.outputTokens)) out"
              )
              .font(.custom("Figtree", size: 11.5).monospacedDigit())
              .foregroundColor(SettingsStyle.meta)
            }
          }
        }
        .padding(.top, 2)
      } else {
        Text("No Dayflow calls through `agy` were logged in this period yet.")
          .font(.custom("Figtree", size: 11.5))
          .foregroundColor(SettingsStyle.meta)
      }

      Rectangle().fill(SettingsStyle.divider).frame(height: 1)

      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Antigravity account quota (total)")
            .font(.custom("Figtree", size: 11.5).weight(.medium))
            .foregroundColor(SettingsStyle.secondary)

          if isLoadingQuota {
            Text("Loading `agy usage`…")
              .font(.custom("Figtree", size: 11))
              .foregroundColor(SettingsStyle.meta)
          } else if !quotaLines.isEmpty {
            ForEach(quotaLines, id: \.self) { line in
              Text(line)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(SettingsStyle.meta)
            }
          } else {
            Text("Click Refresh to load the current 5-hour and weekly limits.")
              .font(.custom("Figtree", size: 11))
              .foregroundColor(SettingsStyle.meta)
          }
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 6) {
          Button(isLoadingQuota ? String(localized: "Loading…") : String(localized: "Refresh")) {
            refreshQuota()
          }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 11.5).weight(.medium))
          .foregroundColor(SettingsStyle.text)
          .disabled(isLoadingQuota)
          .pointingHandCursor()

          if !store.entries.isEmpty {
            Button("Clear log") {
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
