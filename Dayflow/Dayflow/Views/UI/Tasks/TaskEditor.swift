//
//  TaskEditor.swift
//  Dayflow
//
//  Everything about a task that can be changed. Changes apply right away.
//

import SwiftUI

/// The title, typed right where it is shown.
struct TaskTitleField: View {
  @Environment(\.dayflowTheme) private var theme
  let task: SmartTask
  let store: SmartTaskStore
  let size: CGFloat
  @State private var title: String

  init(task: SmartTask, store: SmartTaskStore, size: CGFloat) {
    self.task = task
    self.store = store
    self.size = size
    _title = State(initialValue: task.title)
  }

  var body: some View {
    TextField("Title", text: $title, axis: .vertical)
      .textFieldStyle(.plain)
      .font(.custom("Figtree", size: size).weight(.semibold))
      .foregroundColor(theme.textPrimary)
      .lineLimit(1...4)
      .onChange(of: title) { _, new in
        // Return would otherwise break the line.
        let trimmed = new.replacingOccurrences(of: "\n", with: " ")
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if new.contains("\n") { title = trimmed }
        if !trimmed.isEmpty { store.change(task.id) { $0.title = trimmed } }
      }
  }
}

struct TaskEditor: View {
  @ObservedObject private var store: SmartTaskStore
  let task: SmartTask
  let actions: TaskActions

  @State private var notes: String

  init(task: SmartTask, actions: TaskActions) {
    self.task = task
    self.actions = actions
    store = actions.store
    _notes = State(initialValue: task.notes)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      DayflowTextField(title: "Notes", text: $notes, axis: .vertical)
        .lineLimit(1...8)
        .onChange(of: notes) { _, new in store.change(task.id) { $0.notes = new } }

      HStack(spacing: 8) {
        DayflowSegments(
          selection: stage,
          options: TaskStage.choices.map { DayflowOption(value: $0, title: $0.displayName) })
        Spacer(minLength: 0)
        TaskIconButton(icon: "trash", label: String(localized: "Delete")) { actions.drop(task) }
      }

      ChatFlowLayout(spacing: 6, rowSpacing: 6) {
        Toggle("Important", isOn: important).toggleStyle(DayflowChipToggleStyle(icon: "star"))
        Toggle("Urgent", isOn: urgent).toggleStyle(DayflowChipToggleStyle(icon: "bolt"))
          .disabled(task.isUrgentByDate())
          .help(
            task.isUrgentByDate()
              ? String(localized: "Urgent because it is due soon") : String(localized: "Can't wait")
          )
        DayflowDateField(
          title: String(localized: "Due date"), icon: "flag",
          date: task.dueDay.flatMap(TaskFormat.date(fromDay:)), onClear: { setDue(nil) },
          onSelect: { setDue($0) })
        DayflowDropdown(
          title: String(localized: "Duration"), icon: "clock", selection: estimate,
          options: estimateOptions)
        DayflowDropdown(
          title: String(localized: "Type"), icon: "tag", selection: area,
          options: SmartTaskArea.allCases.map { DayflowOption(value: $0, title: $0.displayName) })
        TaskProjectField(task: task, store: store)
      }
    }
  }

  private func setDue(_ date: Date?) {
    store.change(task.id) { $0.dueDay = date.map(TaskFormat.day(from:)) }
  }

  /// The usual steps plus the current value, so it can always be shown.
  private var estimateOptions: [DayflowOption<Int?>] {
    let current = store.plannedMinutes(for: task)
    let minutes = Array(Set(TaskFormat.durations + [current].compactMap { $0 })).sorted()
    let none =
      current == nil ? String(localized: "Duration") : String(localized: "Without a duration")
    return [DayflowOption(value: nil, title: none)]
      + minutes.map { DayflowOption(value: $0, title: TaskFormat.minutes($0)) }
  }

  private var stage: Binding<TaskStage> {
    Binding(get: { task.currentStage() }, set: { actions.decide(task.id, $0) })
  }

  private var estimate: Binding<Int?> {
    Binding(
      get: { store.plannedMinutes(for: task) },
      set: { store.setEstimate($0, for: task.id) })
  }

  private var area: Binding<SmartTaskArea> {
    Binding(get: { task.area }, set: { new in store.change(task.id) { $0.area = new } })
  }

  private var important: Binding<Bool> {
    Binding(
      get: { task.isImportant }, set: { new in store.change(task.id) { $0.setImportant(new) } })
  }

  private var urgent: Binding<Bool> {
    Binding(
      get: { task.isUrgent() }, set: { new in store.change(task.id) { $0.markedUrgent = new } })
  }
}

/// Picks one of the projects in use, or names a new one.
private struct TaskProjectField: View {
  let task: SmartTask
  let store: SmartTaskStore
  @State private var isOpen = false

  var body: some View {
    Button {
      isOpen = true
    } label: {
      DayflowCapsuleLabel(
        text: task.project ?? String(localized: "Project"), icon: "number", showsChevron: true)
    }
    .buttonStyle(DayflowPressScaleButtonStyle())
    .pointingHandCursor()
    .help(String(localized: "Project"))
    .accessibilityLabel("Project")
    .accessibilityValue(task.project ?? "")
    .dayflowPopup(isPresented: $isOpen) {
      TaskProjectPicker(current: task.project, projects: store.projects) { new in
        store.change(task.id) { $0.project = new }
      }
    }
  }
}

private struct TaskProjectPicker: View {
  @Environment(\.dismissDayflowPopup) private var dismiss
  let current: String?
  let projects: [String]
  let onPick: (String?) -> Void
  @State private var name = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !projects.isEmpty {
        ChatFlowLayout(spacing: 6, rowSpacing: 6) {
          ForEach(projects, id: \.self) { project in
            Toggle(
              project,
              isOn: Binding(
                get: { project == current }, set: { on in pick(on ? project : nil) })
            )
            .toggleStyle(DayflowChipToggleStyle())
          }
        }
      }
      DayflowTextField(title: "New project", text: $name)
        .onSubmit {
          let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
          if !trimmed.isEmpty { pick(trimmed) }
        }
    }
    .padding(12)
    .frame(width: 240)
    .dayflowPopupSurface()
  }

  private func pick(_ project: String?) {
    onPick(project)
    dismiss()
  }
}
