//
//  GlassBriefSheet.swift
//  Dayflow
//
//  What opens from the brief on the Daily page: a screenshot, or everything that got done with a
//  summary of a longer period.
//

import AppKit
import SwiftUI

struct GlassBriefSheet: View {
  enum Page: Identifiable, Equatable {
    case completed
    case image(DailyBriefImage)

    var id: String {
      switch self {
      case .completed: return "completed"
      case .image(let image): return image.savedFileName
      }
    }
  }

  let page: Page

  var body: some View {
    switch page {
    case .completed: GlassBriefCompleted()
    case .image(let image): GlassBriefImage(image: image)
    }
  }
}

private struct GlassBriefImage: View {
  @Environment(\.dismiss) private var dismiss
  let image: DailyBriefImage
  @State private var picture: CGImage?

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        if let picture {
          Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fit)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack(spacing: 12) {
        Text(image.caption ?? "").lineLimit(2)
        Spacer(minLength: 12)
        Button("Done") { dismiss() }
          .buttonStyle(GlassContentButtonStyle(isPrimary: true))
          .keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 860, height: 620)
    .onExitCommand { dismiss() }
    .task {
      let url = image.url
      picture = await Task.detached { DailyBriefFileImage.loadThumbnail(url) }.value
    }
  }
}

/// Everything from past briefs, by day, and a summary for a review or a weekly update.
private struct GlassBriefCompleted: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var store = DailyBriefStore.shared
  @State private var entries: [DailyBriefCompletedEntry] = []
  @State private var range: DailyBriefSummaryRange?
  @State private var enlarged: DailyBriefImage?

  private var days: [(day: String, entries: [DailyBriefCompletedEntry])] {
    Dictionary(grouping: entries, by: \.day).sorted { $0.key > $1.key }
      .map { (day: $0.key, entries: $0.value) }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Text("Everything you completed").font(.title2.weight(.semibold))
        Spacer(minLength: 12)
        Picker("Show", selection: $range) {
          Text("All days").tag(DailyBriefSummaryRange?.none)
          Divider()
          ForEach(DailyBriefSummaryRange.allCases) { range in
            Text("Summary: \(range.label)").tag(DailyBriefSummaryRange?.some(range))
          }
        }
        .labelsHidden()
        .fixedSize()
      }
      .padding(20)
      Divider()
      if let range {
        GlassBriefSummary(range: range)
      } else if entries.isEmpty {
        ContentUnavailableView(
          "Nothing here yet", systemImage: "checkmark.circle",
          description: Text("What you complete shows up here after your first brief."))
      } else {
        list
      }
      Divider()
      HStack {
        Spacer()
        Button("Done") { dismiss() }
          .buttonStyle(GlassContentButtonStyle(isPrimary: true))
          .keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 780, height: 640)
    .onExitCommand { dismiss() }
    .onAppear { entries = store.completedEntries() }
    .sheet(
      isPresented: Binding(get: { enlarged != nil }, set: { if !$0 { enlarged = nil } })
    ) {
      if let enlarged { GlassBriefImage(image: enlarged) }
    }
  }

  private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 24) {
        ForEach(days, id: \.day) { group in
          VStack(alignment: .leading, spacing: 10) {
            Text(DailyBriefDates.date(from: group.day).map(DailyBriefDates.longTitle) ?? group.day)
              .font(.headline)
              .foregroundStyle(.secondary)
            LazyVGrid(
              columns: [GridItem(.adaptive(minimum: 210), spacing: 14, alignment: .top)],
              alignment: .leading, spacing: 14
            ) {
              ForEach(group.entries) { entry in
                GlassBriefCompletedCard(item: entry.item, briefDay: entry.briefDay) {
                  enlarged = $0
                }
              }
            }
          }
        }
      }
      .padding(20)
    }
  }
}

private struct GlassBriefSummary: View {
  let range: DailyBriefSummaryRange
  @ObservedObject private var store = DailyBriefStore.shared

  var body: some View {
    Group {
      if case .running = store.summaryState {
        VStack(spacing: 12) {
          ProgressView().controlSize(.small)
          Text("Writing your summary…").foregroundStyle(.secondary)
        }
      } else if let summary = store.summaries[range] {
        ScrollView { text(summary).padding(20) }
      } else {
        ContentUnavailableView {
          Label(range.label, systemImage: "text.document")
        } description: {
          if case .failed(let message) = store.summaryState {
            Text(message)
          } else {
            Text("A summary for a review or a weekly update, from everything you completed.")
          }
        } actions: {
          Button("Write summary") { store.summarize(range) }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func text(_ summary: DailyBriefRangeSummary) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(summary.overview).font(.title3)
      if !summary.milestones.isEmpty { points(String(localized: "Milestones"), summary.milestones) }
      ForEach(summary.projects, id: \.self) { project in
        VStack(alignment: .leading, spacing: 6) {
          points(project.title, project.bullets)
          if let impact = project.impact { Text(impact).foregroundStyle(.secondary) }
        }
      }
      HStack(spacing: 12) {
        Button("Copy", systemImage: "doc.on.doc") { copy(summary) }
        Button("Write again", systemImage: "arrow.clockwise") { store.summarize(range) }
        Text(summary.generatedAt.formatted(date: .abbreviated, time: .shortened))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.bordered)
      .buttonBorderShape(.capsule)
    }
    .textSelection(.enabled)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func points(_ title: String, _ points: [String]) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.headline)
      ForEach(points, id: \.self) { point in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(verbatim: "•").foregroundStyle(.secondary)
          Text(point)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func copy(_ summary: DailyBriefRangeSummary) {
    var lines = [summary.overview, ""] + summary.milestones.map { "- \($0)" }
    for project in summary.projects {
      lines += ["", project.title] + project.bullets.map { "- \($0)" }
      if let impact = project.impact { lines.append(impact) }
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
  }
}
