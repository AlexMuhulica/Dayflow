//
//  TasksView.swift
//  Dayflow
//
//  The Tasks tab: a brain dump box on top, suggestions from the timeline, then the lists.
//

import SwiftUI

struct TasksView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared

  @State private var expandedID: String?
  /// The task that was just finished, while the page asks how long it took.
  @State private var askDurationID: String?
  @State private var showsDone = false
  @State private var showsAllNotes = false

  private static let doneLimit = 30
  private static let collapsedNotes = 5

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        header
        brainDumpCard
        PlanSection()
        if !store.suggestions.isEmpty { suggestionsSection }
        openSection
        if !store.notes.isEmpty { notesSection }
        if !store.doneTasks.isEmpty { doneSection }
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 30)
      .frame(maxWidth: 760)
      .frame(maxWidth: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .sheet(isPresented: showsResult) {
      if let id = assist.presentedTaskID { TaskResultSheet(taskId: id) }
    }
  }

  private var showsResult: Binding<Bool> {
    Binding(
      get: { assist.presentedTaskID.map { assist.results[$0] != nil } ?? false },
      set: { if !$0 { assist.presentedTaskID = nil } })
  }

  // MARK: - Header

  private var header: some View {
    HStack(alignment: .firstTextBaseline) {
      Text("Tasks")
        .font(.custom("InstrumentSerif-Regular", size: 40))
        .foregroundColor(theme.textPrimary)
      Spacer()
      TaskAssistProviderMenu()
      Button {
        Task { await store.detectFromTimeline() }
      } label: {
        TaskPillLabel(
          text: store.activity == .detecting
            ? String(localized: "Searching your timeline…") : String(localized: "Find in timeline"),
          icon: "sparkle.magnifyingglass", isBusy: store.activity == .detecting)
      }
      .buttonStyle(.plain)
      .disabled(store.activity != .idle)
      .pointingHandCursor()
      .help(String(localized: "Looks for open tasks in your activity from yesterday and today"))
    }
  }

  // MARK: - Brain dump

  private var hasDraft: Bool {
    !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var brainDumpCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      TextEditor(text: $store.draft)
        .font(.custom("Figtree", size: 14))
        .foregroundColor(theme.textPrimary)
        .scrollContentBackground(.hidden)
        .frame(minHeight: 96, maxHeight: 220)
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
        message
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
            icon: "wand.and.stars", isBusy: store.activity == .organizing, isPrimary: true)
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

  @ViewBuilder
  private var message: some View {
    if let error = store.errorMessage {
      Text(error)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(.red)
        .fixedSize(horizontal: false, vertical: true)
    } else if let result = store.resultMessage {
      HStack(spacing: 8) {
        Text(result)
          .foregroundColor(theme.textSecondary)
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

  // MARK: - Lists

  private var suggestionsSection: some View {
    section(String(localized: "Suggestions from your timeline"), count: store.suggestions.count) {
      ForEach(store.suggestions) { task in
        TaskSuggestionRow(
          task: task, plannedMinutes: store.plannedMinutes(for: task),
          onAccept: { withAnimation(.easeOut(duration: 0.18)) { store.accept(task.id) } },
          onDismiss: { withAnimation(.easeOut(duration: 0.18)) { store.dismiss(task.id) } })
      }
    }
  }

  private var openSection: some View {
    section(String(localized: "To do"), count: store.openTasks.count) {
      if let task = store.doneTasks.first(where: { $0.id == askDurationID }) {
        TaskDurationQuestion(task: task) { minutes in
          if let minutes { store.reportDuration(minutes, for: task.id) }
          withAnimation(.easeOut(duration: 0.18)) { askDurationID = nil }
        }
      }
      if store.openTasks.isEmpty {
        Text("Nothing open.")
          .font(.custom("Figtree", size: 13.5))
          .foregroundColor(theme.textMuted)
      }
      ForEach(store.openTasks) { task in
        TaskRow(
          task: task, isExpanded: expandedID == task.id,
          onToggleExpanded: {
            withAnimation(.easeOut(duration: 0.18)) {
              expandedID = expandedID == task.id ? nil : task.id
            }
          },
          onComplete: {
            withAnimation(.easeOut(duration: 0.18)) {
              store.complete(task.id)
              askDurationID = task.id
            }
          })
      }
    }
  }

  private var notesSection: some View {
    let notes = store.notes
    let visible = showsAllNotes ? notes : Array(notes.prefix(Self.collapsedNotes))
    return section(String(localized: "Notes"), count: notes.count) {
      ForEach(visible) { NoteRow(note: $0) }
      if notes.count > Self.collapsedNotes {
        Button(
          showsAllNotes
            ? String(localized: "Show less") : String(localized: "Show all \(notes.count)")
        ) {
          showsAllNotes.toggle()
        }
        .buttonStyle(.plain)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.accent)
        .pointingHandCursor()
      }
    }
  }

  private var doneSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button {
        withAnimation(.easeOut(duration: 0.18)) { showsDone.toggle() }
      } label: {
        HStack(spacing: 6) {
          sectionTitle(String(localized: "Finished tasks"), count: store.doneTasks.count)
          Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .rotationEffect(.degrees(showsDone ? 90 : 0))
            .foregroundColor(theme.textMuted)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()

      ForEach(store.learnedFactors, id: \.area) { learned in
        Text(
          "\(learned.area.displayName) takes you \(TaskFormat.factor(learned.factor)) as long as estimated. New estimates take that into account."
        )
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(theme.textSecondary)
      }

      if showsDone {
        ForEach(store.doneTasks.prefix(Self.doneLimit)) { DoneTaskRow(task: $0) }
      }
    }
  }

  private func sectionTitle(_ title: String, count: Int) -> some View {
    HStack(spacing: 6) {
      Text(title)
        .foregroundColor(theme.textPrimary)
      Text("\(count)")
        .foregroundColor(theme.textMuted)
        .monospacedDigit()
    }
    .font(.custom("Figtree", size: 14).weight(.semibold))
  }

  private func section<Content: View>(
    _ title: String, count: Int, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle(title, count: count)
      content()
    }
  }
}
