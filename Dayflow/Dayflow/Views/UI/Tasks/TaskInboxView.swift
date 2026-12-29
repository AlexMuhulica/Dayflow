//
//  TaskInboxView.swift
//  Dayflow
//
//  From idea to decision: write everything down, then answer "when?" once per task. What
//  Dayflow found on the timeline waits here, too.
//

import SwiftUI

struct TaskInboxView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  let actions: TaskActions

  @State private var selectedID: String?
  @State private var showsAllNotes = false
  @FocusState private var hasFocus: Bool

  private static let collapsedNotes = 5

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
  }

  private var items: [SmartTask] { actions.shown(store.unsorted()) }
  private var active: SmartTask? { items.first { $0.id == selectedID } ?? items.first }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        if !actions.filter.isActive { BrainDumpCard(store: store) }
        if !doneQuestions.isEmpty { doneSection }
        sorting
        if !notes.isEmpty { notesSection }
      }
      .frame(maxWidth: 760)
      .frame(maxWidth: .infinity)
      .padding(.bottom, 30)
    }
  }

  // MARK: - Done already?

  private var doneQuestions: [SmartTask] { actions.shown(store.doneQuestions) }

  private var doneSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      TaskSectionTitle(title: String(localized: "Done already?"), count: doneQuestions.count)
      ForEach(doneQuestions) { task in
        if let question = task.openDoneQuestion {
          TaskDoneQuestionCard(task: task, question: question, actions: actions)
        }
      }
    }
  }

  // MARK: - Sorting

  private var sorting: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        TaskSectionTitle(title: String(localized: "When do you want to do it?"), count: items.count)
        Spacer()
        if ownItems.count >= 3 {
          Button("Use all proposals") { decideAll() }
            .buttonStyle(.plain)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(theme.accent)
            .pointingHandCursor()
            .help(String(localized: "Sorts your own tasks the way that is highlighted"))
        }
      }
      if items.isEmpty {
        Text(
          actions.filter.isActive
            ? String(localized: "Nothing here matches.")
            : String(localized: "Everything is sorted.")
        )
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(theme.textMuted)
      } else {
        ForEach(items) { task in
          InboxRow(
            task: task, isActive: hasFocus && task.id == active?.id, actions: actions,
            onDecide: { decide(task, $0) }, onDrop: { drop(task) }
          )
          .onTapGesture {
            selectedID = task.id
            hasFocus = true
          }
        }
        Text(
          "Click a task to sort by keyboard: 1 today, 2 this week, 3 later, I important, ⌫ remove."
        )
        .font(.custom("Figtree", size: 12))
        .foregroundColor(theme.textMuted)
      }
    }
    .focusable(!items.isEmpty)
    .focusEffectDisabled()
    .focused($hasFocus)
    .onKeyPress(action: handle)
  }

  private func handle(_ key: KeyPress) -> KeyPress.Result {
    guard let task = active, key.modifiers.isDisjoint(with: [.command, .control, .option]) else {
      return .ignored
    }
    switch key.key {
    case "1": decide(task, .today)
    case "2": decide(task, .week)
    case "3": decide(task, .later)
    case "i": store.change(task.id) { $0.setImportant(!task.isImportant) }
    case .delete, .deleteForward: drop(task)
    case .downArrow: select(from: task, by: 1)
    case .upArrow: select(from: task, by: -1)
    default: return .ignored
    }
    return .handled
  }

  private func select(from task: SmartTask, by step: Int) {
    guard let index = items.firstIndex(where: { $0.id == task.id }) else { return }
    selectedID = items[min(max(index + step, 0), items.count - 1)].id
  }

  /// The next task moves up, so a row of decisions needs no aiming.
  private func selectNext(after task: SmartTask) {
    guard let index = items.firstIndex(where: { $0.id == task.id }), items.count > 1 else { return }
    selectedID = items[index + 1 < items.count ? index + 1 : index - 1].id
  }

  private func decide(_ task: SmartTask, _ stage: TaskStage) {
    selectNext(after: task)
    actions.decide(task.id, stage)
  }

  private func drop(_ task: SmartTask) {
    selectNext(after: task)
    actions.drop(task)
  }

  /// Suggestions are left out: whether they are tasks at all is for the user to say.
  private var ownItems: [SmartTask] { items.filter { $0.status == .open } }

  private func decideAll() {
    let before = ownItems
    withAnimation(.easeOut(duration: 0.18)) {
      actions.plan.performTogether {
        for task in before { actions.plan.decide(task.id, task.proposedStage()) }
      }
    }
    actions.notify(
      TaskNotice(text: String(localized: "\(before.count) tasks sorted")) {
        withAnimation(.easeOut(duration: 0.18)) { store.restore(before, removing: []) }
      })
  }

  // MARK: - Notes

  private var notes: [SmartTask] { actions.shown(store.notes) }

  private var notesSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      TaskSectionTitle(title: String(localized: "Notes"), count: notes.count)
      ForEach(showsAllNotes ? notes : Array(notes.prefix(Self.collapsedNotes))) {
        NoteRow(note: $0, store: store)
      }
      if notes.count > Self.collapsedNotes {
        Button(
          showsAllNotes
            ? String(localized: "Show less") : String(localized: "Show all \(notes.count)")
        ) { showsAllNotes.toggle() }
        .buttonStyle(.plain)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.accent)
        .pointingHandCursor()
      }
    }
  }
}

struct TaskDoneQuestionCard: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let question: TaskDoneQuestion
  let actions: TaskActions

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(task.title)
        .font(.custom("Figtree", size: 14).weight(.medium))
        .foregroundColor(theme.textPrimary)
      TaskDoneQuestionView(task: task, question: question, actions: actions)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .modifier(TaskCardBackground())
  }
}

/// What makes a task look finished, and the two answers.
struct TaskDoneQuestionView: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let question: TaskDoneQuestion
  let actions: TaskActions

  var body: some View {
    HStack(alignment: .center, spacing: 8) {
      Text(
        question.evidence.isEmpty
          ? String(localized: "This looks finished on your timeline.") : question.evidence
      )
      .font(.custom("Figtree", size: 12.5))
      .foregroundColor(theme.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        actions.complete(task.id)
      } label: {
        TaskPillLabel(text: String(localized: "Yes, done"), icon: "checkmark", isPrimary: true)
      }
      Button {
        withAnimation(.easeOut(duration: 0.18)) { actions.store.answerNotDone(task.id) }
      } label: {
        TaskPillLabel(text: String(localized: "Not yet"))
      }
    }
    .buttonStyle(.plain)
  }
}

private struct InboxRow: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let isActive: Bool
  let actions: TaskActions
  let onDecide: (TaskStage) -> Void
  let onDrop: () -> Void
  @State private var showsDetail = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 5) {
          Text(task.title)
            .font(.custom("Figtree", size: 14).weight(.medium))
            .foregroundColor(theme.textPrimary)
          if !task.evidence.isEmpty {
            Text(task.evidence)
              .font(.custom("Figtree", size: 12.5))
              .foregroundColor(theme.textSecondary)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        TaskIconButton(
          icon: task.isImportant ? "star.fill" : "star", label: String(localized: "Important"),
          tint: task.isImportant ? theme.accent : nil
        ) { actions.store.change(task.id) { $0.setImportant(!task.isImportant) } }
        TaskIconButton(icon: "pencil", label: String(localized: "Edit")) { showsDetail = true }
          .dayflowPopup(isPresented: $showsDetail) {
            TaskDetail(taskID: task.id, actions: actions)
          }
        TaskIconButton(
          icon: "xmark",
          label: task.status == .suggested
            ? String(localized: "Dismiss suggestion") : String(localized: "Remove"),
          action: onDrop)
      }
      HStack(alignment: .center, spacing: 8) {
        if task.status == .suggested {
          Label("Found by Dayflow", systemImage: "sparkles")
            .font(.custom("Figtree", size: 11.5))
            .foregroundColor(theme.accent)
            .fixedSize()
        }
        TaskFacts(task: task, store: actions.store)
          .frame(maxWidth: .infinity, alignment: .leading)
        let proposal = task.proposedStage()
        ForEach(TaskStage.choices, id: \.self) { stage in
          Button {
            onDecide(stage)
          } label: {
            TaskPillLabel(text: stage.displayName, isPrimary: stage == proposal)
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
          .fixedSize()
        }
      }
      if let assist = task.assist, assist != .none { TaskAssistButton(task: task) }
      TaskAssistStatusLine(taskId: task.id, indent: 0)
    }
    .padding(14)
    .modifier(TaskCardBackground())
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(theme.accent, lineWidth: 1.5).opacity(isActive ? 1 : 0)
    )
    .contentShape(Rectangle())
  }
}

// MARK: - Brain dump

struct BrainDumpCard: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var store: SmartTaskStore
  @ObservedObject var scout = TaskScout.shared

  private var hasDraft: Bool {
    !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      TextEditor(text: $store.draft)
        .font(.custom("Figtree", size: 14))
        .foregroundColor(theme.textPrimary)
        .scrollContentBackground(.hidden)
        .frame(minHeight: 84, maxHeight: 220)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("Brain Dump")
        .overlay(alignment: .topLeading) {
          if store.draft.isEmpty {
            Text("Write down everything on your mind. Order and form don't matter.")
              .font(.custom("Figtree", size: 14))
              .foregroundColor(theme.textMuted)
              .padding(.leading, 5)
              .allowsHitTesting(false)
          }
        }

      HStack(spacing: 10) {
        if hasDraft || store.errorMessage != nil || store.resultMessage != nil {
          message
        } else {
          detectButton
          if let text = scout.errorMessage ?? scout.message {
            Text(text)
              .font(.custom("Figtree", size: 12.5))
              .foregroundColor(scout.errorMessage == nil ? theme.textSecondary : .red)
              .lineLimit(2)
          }
        }
        Spacer(minLength: 8)
        Button("As one task") { store.addDraftAsTask() }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 13))
          .foregroundColor(theme.textSecondary)
          .disabled(!hasDraft || store.activity != .idle)
          .opacity(hasDraft ? 1 : 0.5)
          .pointingHandCursor()
        Button {
          Task { await store.organizeDraft() }
        } label: {
          TaskPillLabel(
            text: store.activity == .organizing
              ? String(localized: "Sorting…") : String(localized: "Sort it out"),
            icon: "wand.and.stars", isBusy: store.activity == .organizing,
            // Nothing to do yet, so it doesn't ask for attention.
            isPrimary: hasDraft || store.activity == .organizing)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!hasDraft || store.activity != .idle)
        .opacity(hasDraft || store.activity == .organizing ? 1 : 0.5)
        .pointingHandCursor()
        .help("⌘↩")
      }
    }
    .padding(16)
    .modifier(TaskCardBackground())
  }

  private var detectButton: some View {
    Button {
      Task { await scout.look(isAsked: true) }
    } label: {
      TaskPillLabel(
        text: scout.isLooking
          ? String(localized: "Searching your timeline…") : String(localized: "Find in timeline"),
        icon: "sparkle.magnifyingglass", isBusy: scout.isLooking)
    }
    .buttonStyle(.plain)
    .disabled(scout.isLooking)
    .pointingHandCursor()
    .help(String(localized: "Looks through everything on your timeline since the last time"))
  }

  @ViewBuilder
  private var message: some View {
    if let error = store.errorMessage {
      Text(error)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(.red)
        .fixedSize(horizontal: false, vertical: true)
    } else if let result = store.resultMessage {
      HStack(spacing: 8) {
        Text(result).foregroundColor(theme.textSecondary)
        if store.undoableDump != nil {
          Button("Undo") { store.undoLastDump() }
            .buttonStyle(.plain)
            .foregroundColor(theme.accent)
            .pointingHandCursor()
        }
      }
      .font(.custom("Figtree", size: 12.5))
    }
  }
}
