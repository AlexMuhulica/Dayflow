//
//  GlassDayGoalSheet.swift
//  Dayflow
//
//  Yesterday's review and the goals of today as one sheet, in the glass look.
//

import SwiftUI

struct GlassDayGoalSheet: View {
  let presentation: DayGoalFlowPresentation
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dayflowTheme) private var theme
  @State private var screen: DayGoalFlowInitialScreen
  @State private var draft: DayGoalPlan

  init(presentation: DayGoalFlowPresentation) {
    self.presentation = presentation
    _screen = State(initialValue: presentation.initialScreen)
    _draft = State(initialValue: presentation.plan)
  }

  var body: some View {
    VStack(spacing: 0) {
      Text(screen == .review ? "Yesterday’s review" : "Where do you want to spend your time today?")
        .font(.title2.weight(.semibold))
        .multilineTextAlignment(.center)
        .padding(.top, 24)
        .padding(.horizontal, 24)
      Form {
        if screen == .review { review } else { setup }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      buttons.padding(16)
    }
    .frame(width: 500, height: screen == .review ? 400 : 600)
  }

  @ViewBuilder
  private var buttons: some View {
    HStack(spacing: 8) {
      Spacer()
      if screen == .review {
        Button("Set today’s goals") {
          presentation.onSetupStarted()
          withAnimation(.smooth(duration: 0.3)) { screen = .setup }
        }
        .buttonStyle(GlassContentButtonStyle(isPrimary: true))
        .keyboardShortcut(.defaultAction)
      } else {
        Button("Skip today") {
          presentation.onSkip()
          dismiss()
        }
        .buttonStyle(GlassContentButtonStyle())
        Button("Confirm", action: confirm)
          .buttonStyle(GlassContentButtonStyle(isPrimary: true))
          .keyboardShortcut(.defaultAction)
      }
    }
  }

  // MARK: - Review

  @ViewBuilder
  private var review: some View {
    let past = presentation.review
    Section("Focus goal") {
      result(past.focusDuration, of: past.plan.focusTargetDuration, tint: theme.accent)
      ForEach(past.focusCategories) { category in
        LabeledContent {
          Text(text(category.duration)).monospacedDigit()
        } label: {
          dot(category.colorHex, category.name)
        }
      }
    }
    Section("Distraction limit") {
      result(
        past.distractedDuration, of: past.plan.distractionLimitDuration,
        tint: past.distractedDuration > past.plan.distractionLimitDuration ? .red : .orange)
    }
  }

  private func result(_ done: TimeInterval, of goal: TimeInterval, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("\(text(done)) of \(text(goal))").monospacedDigit()
      ProgressView(value: min(done, max(goal, 1)), total: max(goal, 1)).tint(tint)
    }
  }

  // MARK: - Setup

  @ViewBuilder
  private var setup: some View {
    goal("Focus goal", kind: .focus, minutes: $draft.focusTargetMinutes)
    goal("Distraction limit", kind: .distraction, minutes: $draft.distractionLimitMinutes)
    Section {
      ForEach(categories) { category in
        Picker(selection: assignment(of: category)) {
          Text("Focus").tag(DayGoalCategoryKind?.some(.focus))
          Text("Distraction").tag(DayGoalCategoryKind?.some(.distraction))
          Divider()
          Text("Doesn’t count").tag(DayGoalCategoryKind?.none)
        } label: {
          dot(category.colorHex, category.name)
        }
      }
    } header: {
      Text("Categories")
    }
  }

  private func goal(
    _ title: LocalizedStringKey, kind: DayGoalCategoryKind, minutes: Binding<Int>
  ) -> some View {
    let snapshots = categories.filter { self.kind(of: $0) == kind }.enumerated().map {
      DayGoalCategorySnapshot(category: $1, sortOrder: $0)
    }
    let stats = presentation.setupReferenceStats
    let yesterday = stats.minutes(for: snapshots, period: .yesterday)
    let average = stats.minutes(for: snapshots, period: .lastWeekAverage)
    return Section {
      Stepper(value: minutes, in: 0...(12 * 60 + 55), step: 15) {
        VStack(alignment: .leading, spacing: 2) {
          Text(text(TimeInterval(minutes.wrappedValue * 60)))
            .font(.title3.weight(.medium))
            .monospacedDigit()
            .contentTransition(.numericText())
          Text(
            "Yesterday \(text(TimeInterval(yesterday * 60))) · last week \(text(TimeInterval(average * 60))) a day"
          )
          .font(.callout)
          .foregroundStyle(.secondary)
        }
      }
      .animation(.snappy(duration: 0.2), value: minutes.wrappedValue)
    } header: {
      Text(title)
    }
  }

  private func dot(_ hex: String, _ name: String) -> some View {
    HStack(spacing: 8) {
      Circle().fill(Color(hex: hex)).frame(width: 9, height: 9)
      Text(name)
    }
  }

  // MARK: - Plan

  private var categories: [TimelineCategory] {
    presentation.categories.filter { !$0.isSystem && !$0.isIdle }.sorted { $0.order < $1.order }
  }

  private func kind(of category: TimelineCategory) -> DayGoalCategoryKind? {
    DayGoalCategoryKind.allCases.first { kind in
      draft.categorySnapshots(for: kind).contains { Self.matches($0, category) }
    }
  }

  private func assignment(of category: TimelineCategory) -> Binding<DayGoalCategoryKind?> {
    Binding(
      get: { kind(of: category) },
      set: { new in
        let old = kind(of: category)
        guard new != old else { return }
        draft = Self.plan(draft, assigning: category, to: new)
        if let changed = new ?? old {
          let action = new == nil ? "removed" : old == nil ? "added" : "moved"
          presentation.onCategoryToggled(changed, action, draft)
        }
      })
  }

  /// A category counts towards one goal or none.
  static func plan(
    _ plan: DayGoalPlan, assigning category: TimelineCategory, to kind: DayGoalCategoryKind?
  ) -> DayGoalPlan {
    var plan = plan
    func updated(_ list: [DayGoalCategorySnapshot], adds: Bool) -> [DayGoalCategorySnapshot] {
      var list = list.filter { !matches($0, category) }
      if adds { list.append(DayGoalCategorySnapshot(category: category, sortOrder: list.count)) }
      for index in list.indices { list[index].sortOrder = index }
      return list
    }
    plan.focusCategories = updated(plan.focusCategories, adds: kind == .focus)
    plan.distractionCategories = updated(plan.distractionCategories, adds: kind == .distraction)
    return plan
  }

  /// By name as well: a category that was deleted and added again has a new id.
  private static func matches(
    _ snapshot: DayGoalCategorySnapshot, _ category: TimelineCategory
  ) -> Bool {
    func plain(_ name: String) -> String {
      name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    return snapshot.categoryID == category.id.uuidString
      || plain(snapshot.name) == plain(category.name)
  }

  private func confirm() {
    var plan = draft
    plan.isSkipped = false
    let now = Int(Date().timeIntervalSince1970)
    if plan.createdAt <= 0 { plan.createdAt = now }
    plan.updatedAt = now
    presentation.onConfirm(plan)
    dismiss()
  }

  private func text(_ time: TimeInterval) -> String {
    LocalizedDuration.string(time, style: .abbreviated)
  }
}
