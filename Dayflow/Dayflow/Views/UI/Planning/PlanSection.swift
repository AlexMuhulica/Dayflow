//
//  PlanSection.swift
//  Dayflow
//
//  The planned focus blocks, what Dayflow changed about them, and the switch for all of it.
//

import SwiftUI

struct PlanSection: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var plan: PlanStore
  @ObservedObject private var tasks: SmartTaskStore
  /// Off where a calendar next to it shows the same.
  private let showsBlocks: Bool
  @State private var showsAll = false
  @State private var showsSettings = false

  private static let collapsedDays = 2

  init(plan: PlanStore? = nil, tasks: SmartTaskStore? = nil, showsBlocks: Bool = true) {
    self.showsBlocks = showsBlocks
    self.plan = plan ?? .shared
    self.tasks = tasks ?? .shared
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if showsBlocks { header }
      if let problem = plan.problem { problemCard(problem) }
      if plan.isOn {
        if let batch = plan.state.batches.last { PlanChangesCard(batch: batch, plan: plan) }
        ForEach(tightLines, id: \.self) { tightLine($0) }
        if showsBlocks { blocks }
      } else {
        offCard
      }
    }
  }

  private var header: some View {
    HStack {
      Text("Your plan")
        .font(.custom("Figtree", size: 14).weight(.semibold))
        .foregroundColor(theme.textPrimary)
      Spacer()
      if plan.isOn {
        TaskIconButton(
          icon: "slider.horizontal.3", label: String(localized: "Work hours and days off")
        ) { showsSettings = true }
        .dayflowPopup(isPresented: $showsSettings) {
          PlanSettingsView(plan: plan)
        }
      }
    }
  }

  // MARK: - Off

  private var offCard: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Let Dayflow plan your focus time")
          .font(.custom("Figtree", size: 14).weight(.medium))
          .foregroundColor(theme.textPrimary)
        Text(
          "It puts your tasks into free time, in a calendar of its own, and adjusts when something comes up. Your own events are never changed."
        )
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        Task { await plan.turnOn() }
      } label: {
        TaskPillLabel(
          text: String(localized: "Turn on"), icon: "calendar", isBusy: plan.isTurningOn,
          isPrimary: true)
      }
      .buttonStyle(.plain)
      .disabled(plan.isTurningOn)
      .pointingHandCursor()
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }

  // MARK: - Trouble

  private func problemCard(_ problem: PlanStore.Problem) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle").foregroundColor(.red)
      Text(text(for: problem))
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        if problem == .noAccess, plan.calendarAccess.access == .denied {
          openPrivacySettings()
        } else {
          Task { await plan.turnOn() }
        }
      } label: {
        TaskPillLabel(
          text: problem == .noAccess
            ? String(localized: "Open settings") : String(localized: "Try again"))
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }

  private func text(for problem: PlanStore.Problem) -> String {
    switch problem {
    case .noAccess:
      return String(
        localized: "Dayflow has no access to your calendar. Allow “Full access” for Dayflow.")
    case .calendarMissing:
      return String(
        localized:
          "The Dayflow calendar is gone, so planning is paused. “Try again” makes a new one."
      )
    case .failed(let message): return message
    }
  }

  private func openPrivacySettings() {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    else { return }
    NSWorkspace.shared.open(url)
  }

  /// Whether there is anything to say besides the blocks.
  static func hasNews(_ plan: PlanStore) -> Bool {
    !plan.isOn || plan.problem != nil || !plan.state.batches.isEmpty || !plan.tooTight.isEmpty
  }

  /// Missing the due date is bad. Not getting to something that was only meant for today isn't.
  private var tightLines: [String] {
    let today = TaskFormat.day(from: Date())
    let tight = plan.tooTight.compactMap { id in tasks.tasks.first { $0.id == id } }
    let isForToday = { (task: SmartTask) in task.stage == .today && task.dueDay ?? "9999" > today }
    let late = tight.filter { !isForToday($0) }.map(\.title)
    let moved = tight.filter(isForToday).map(\.title)
    var lines: [String] = []
    if !late.isEmpty {
      lines.append(
        String(
          localized:
            "Not enough free time before the due date: \(late.formatted(.list(type: .and)))"))
    }
    if !moved.isEmpty {
      lines.append(
        String(localized: "No longer fits into today: \(moved.formatted(.list(type: .and)))"))
    }
    return lines
  }

  private func tightLine(_ text: String) -> some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "hourglass")
    }
    .font(.custom("Figtree", size: 12.5))
    .foregroundColor(theme.accent)
  }

  // MARK: - Blocks

  private var days: [(day: Date, blocks: [PlanBlock])] {
    let calendar = Calendar.current
    return Dictionary(grouping: plan.upcoming()) { calendar.startOfDay(for: $0.start) }
      .sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
  }

  @ViewBuilder
  private var blocks: some View {
    let days = days
    if days.isEmpty {
      Text("Nothing planned. Tasks for today or this week show up here by themselves.")
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(theme.textMuted)
    }
    ForEach(showsAll ? days : Array(days.prefix(Self.collapsedDays)), id: \.day) { day in
      VStack(alignment: .leading, spacing: 0) {
        Text(PlanText.day(day.day).localizedCapitalized)
          .font(.custom("Figtree", size: 12).weight(.semibold))
          .foregroundColor(theme.textMuted)
          .padding(.bottom, 4)
        ForEach(day.blocks) { PlanBlockRow(block: $0, plan: plan) }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .modifier(TaskCardBackground())
    }
    if days.count > Self.collapsedDays {
      Button(
        showsAll ? String(localized: "Show less") : String(localized: "Show the whole week")
      ) { withAnimation(.easeOut(duration: 0.18)) { showsAll.toggle() } }
      .buttonStyle(.plain)
      .font(.custom("Figtree", size: 12.5))
      .foregroundColor(theme.accent)
      .pointingHandCursor()
    }
  }
}

private struct PlanBlockRow: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var flow = FlowSessionMirror.shared
  let block: PlanBlock
  let plan: PlanStore

  private var isToday: Bool { Calendar.current.isDateInToday(block.start) }

  var body: some View {
    HStack(spacing: 12) {
      Text(PlanText.span(block.start, block.end))
        .font(.custom("Figtree", size: 12.5))
        .monospacedDigit()
        .foregroundColor(theme.textSecondary)
        .frame(width: 112, alignment: .leading)
      Text(block.title)
        .font(.custom("Figtree", size: 13.5).weight(.medium))
        .foregroundColor(theme.textPrimary)
        .lineLimit(1)
      if block.isPinned {
        Image(systemName: "pin.fill")
          .font(.system(size: 9))
          .foregroundColor(theme.textMuted)
          .help(String(localized: "You chose this time, so Dayflow leaves it alone"))
      }
      Spacer(minLength: 8)
      if isToday {
        Button {
          if plan.startFocus(blockID: block.id) {
            NotificationCenter.default.post(name: .navigateToFlow, object: nil)
          }
        } label: {
          TaskPillLabel(text: String(localized: "Focus"), icon: "play.fill")
        }
        .buttonStyle(.plain)
        .disabled(flow.isSessionOn)
        .opacity(flow.isSessionOn ? 0.4 : 1)
        .pointingHandCursor()
      }
      DayflowMenu(items: choices) {
        Image(systemName: "ellipsis")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(theme.textMuted)
          .frame(width: 26, height: 26)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("More for \(block.title)")
    }
    .frame(minHeight: 36)
  }

  private func choices() -> [DayflowMenuItem] {
    var items: [DayflowMenuItem] = []
    if isToday {
      items.append(
        DayflowMenuItem(title: String(localized: "Not today")) { plan.skipToday(block.taskId) })
    }
    if block.isPinned {
      items.append(
        DayflowMenuItem(title: String(localized: "Let Dayflow move it again")) {
          plan.unpin(block.id)
        })
    }
    items.append(
      DayflowMenuItem(title: String(localized: "Never plan this task")) {
        plan.setExcluded(block.taskId, true)
      })
    return items
  }
}

/// What Dayflow changed by itself, in its own words, with a way back.
struct PlanChangesCard: View {
  @Environment(\.dayflowTheme) private var theme
  let batch: PlanBatch
  let plan: PlanStore

  private static let limit = 4

  /// The first plan is a list of everything below it; naming each block again says nothing.
  private var sentences: [String] {
    guard batch.changes.contains(where: { $0.from != nil }) else { return [] }
    return batch.changes.map { PlanText.sentence($0) }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "calendar.badge.clock")
        .foregroundColor(theme.accent)
      VStack(alignment: .leading, spacing: 4) {
        Text(PlanText.title(batch))
          .font(.custom("Figtree", size: 13.5).weight(.medium))
          .foregroundColor(theme.textPrimary)
        ForEach(Array(sentences.prefix(Self.limit).enumerated()), id: \.offset) { _, sentence in
          Text(sentence)
        }
        if sentences.count > Self.limit { Text("And \(sentences.count - Self.limit) more.") }
      }
      .font(.custom("Figtree", size: 12.5))
      .foregroundColor(theme.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      if batch.before != nil {
        Button("Undo") { withAnimation(.easeOut(duration: 0.18)) { plan.undo() } }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.accent)
          .pointingHandCursor()
      }
      TaskIconButton(icon: "xmark", label: String(localized: "Got it")) {
        withAnimation(.easeOut(duration: 0.18)) { plan.dismissChanges() }
      }
      .padding(.top, -5)
    }
    .padding(14)
    .modifier(TaskCardBackground())
  }
}
