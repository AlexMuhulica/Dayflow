//
//  WeeklyTasksSection.swift
//  Dayflow
//
//  The week's tasks: what came in, what got done, what mattered, what Dayflow did, what is left.
//

import SwiftUI

struct WeeklyTasksSection: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared
  let range: WeeklyDateRange
  let width: CGFloat

  @State private var showsAll = false

  private static let listLimit = 6

  var body: some View {
    let results = Set(assist.results.keys)
    let review = TaskWeekReview(
      from: range.weekStart, to: range.weekEnd, tasks: store.tasks, results: results)
    if !review.isEmpty {
      VStack(alignment: .leading, spacing: 22) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Tasks this week")
            .font(.custom("InstrumentSerif-Regular", size: 24))
            .foregroundStyle(WeeklyPalette.title)
          Text(review.summary)
            .font(.custom("Figtree", size: 13))
            .foregroundStyle(WeeklyPalette.secondaryText)
        }
        if width >= 760 {
          HStack(alignment: .top, spacing: 40) {
            numbers(review).frame(maxWidth: .infinity, alignment: .leading)
            WeeklyTasksChart(days: review.days).frame(width: 300)
          }
        } else {
          numbers(review)
          WeeklyTasksChart(days: review.days)
        }
        lists(review, results: results)
      }
      .padding(.horizontal, 30)
      .padding(.vertical, 26)
      .frame(width: width, alignment: .topLeading)
      .background(WeeklyPalette.cardFillStrong)
      .clipShape(RoundedRectangle(cornerRadius: DayflowCorner.card(4), style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: DayflowCorner.card(4), style: .continuous)
          .stroke(WeeklyPalette.cardBorder, lineWidth: 1))
    }
  }

  // MARK: - Numbers

  private func numbers(_ review: TaskWeekReview) -> some View {
    let columns = [GridItem(.adaptive(minimum: 104), spacing: 16, alignment: .topLeading)]
    return LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
      number(
        "\(review.finished.count)", String(localized: "finished"),
        review.importantFinished > 0
          ? String(localized: "\(review.importantFinished) important") : nil)
      number("\(review.added)", String(localized: "came in"))
      number("\(review.helped)", String(localized: "with Dayflow"))
      number("\(review.open.count)", String(localized: "still open"))
      if review.minutes > 0 {
        number(TaskFormat.minutes(review.minutes), String(localized: "on tasks"))
      }
    }
  }

  private func number(_ value: String, _ label: String, _ detail: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value)
        .font(.custom("InstrumentSerif-Regular", size: 32))
        .foregroundStyle(WeeklyPalette.text)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .contentTransition(.numericText())
      Text(label)
        .font(.custom("Figtree", size: 12.5))
        .foregroundStyle(WeeklyPalette.secondaryText)
      if let detail {
        Text(detail)
          .font(.custom("Figtree", size: 12))
          .foregroundStyle(WeeklyPalette.accent)
      }
    }
    .accessibilityElement(children: .combine)
  }

  // MARK: - Lists

  @ViewBuilder
  private func lists(_ review: TaskWeekReview, results: Set<String>) -> some View {
    let done = list(
      String(localized: "Finished"), review.finished, minutes: \.actualMinutes, isDone: true,
      results: results)
    let left = list(
      String(localized: "Left over"), review.leftOver, minutes: { _ in nil }, isDone: false,
      results: [])
    if width >= 760 {
      HStack(alignment: .top, spacing: 40) {
        if !review.finished.isEmpty { done }
        if !review.leftOver.isEmpty { left }
      }
    } else {
      if !review.finished.isEmpty { done }
      if !review.leftOver.isEmpty { left }
    }
    if max(review.finished.count, review.leftOver.count) > Self.listLimit {
      Button(showsAll ? String(localized: "Show less") : String(localized: "Show all")) {
        withAnimation(.easeOut(duration: 0.18)) { showsAll.toggle() }
      }
      .buttonStyle(.plain)
      .font(.custom("Figtree", size: 12.5))
      .foregroundStyle(WeeklyPalette.accent)
      .pointingHandCursor()
    }
  }

  private func list(
    _ title: String, _ tasks: [SmartTask], minutes: @escaping (SmartTask) -> Int?, isDone: Bool,
    results: Set<String>
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.custom("Figtree", size: 13.5).weight(.semibold))
        .foregroundStyle(WeeklyPalette.text)
        .padding(.bottom, 2)
      ForEach(showsAll ? tasks : Array(tasks.prefix(Self.listLimit))) { task in
        TaskReviewRow(task: task, minutes: minutes(task), isDone: isDone, results: results)
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }
}

/// New and finished tasks side by side for each day.
private struct WeeklyTasksChart: View {
  let days: [TaskWeekReview.Day]

  private static let height: CGFloat = 72
  private static let barWidth: CGFloat = 9

  var body: some View {
    let most = max(1, days.map { max($0.added, $0.finished) }.max() ?? 1)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .bottom, spacing: 0) {
        ForEach(days) { day in
          VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
              bar(day.added, most, WeeklyPalette.swatchNeutral)
              bar(day.finished, most, WeeklyPalette.accent)
            }
            .frame(height: Self.height, alignment: .bottom)
            Text(day.date.formatted(Date.FormatStyle().weekday(.abbreviated)))
              .font(.custom("Figtree", size: 11))
              .foregroundStyle(WeeklyPalette.secondaryText)
          }
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
          .help(text(day))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(text(day))
        }
      }
      HStack(spacing: 14) {
        legend(WeeklyPalette.swatchNeutral, String(localized: "came in"))
        legend(WeeklyPalette.accent, String(localized: "finished"))
      }
    }
  }

  private func bar(_ count: Int, _ most: Int, _ color: Color) -> some View {
    // A line stays where nothing happened, so the day can still be read.
    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
      .fill(color.opacity(count == 0 ? 0.35 : 1))
      .frame(
        width: Self.barWidth,
        height: count == 0 ? 2 : max(6, Self.height * CGFloat(count) / CGFloat(most)))
  }

  private func legend(_ color: Color, _ text: String) -> some View {
    HStack(spacing: 5) {
      RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 9, height: 9)
      Text(text)
        .font(.custom("Figtree", size: 11.5))
        .foregroundStyle(WeeklyPalette.secondaryText)
    }
  }

  private func text(_ day: TaskWeekReview.Day) -> String {
    let name = day.date.formatted(Date.FormatStyle().weekday(.wide))
    return String(localized: "\(name): \(day.added) new, \(day.finished) finished")
  }
}
