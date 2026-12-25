//
//  TaskEditor.swift
//  Dayflow
//
//  Everything about a task that can be changed. Changes apply right away.
//

import SwiftUI

struct TaskEditor: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  let task: SmartTask
  let actions: TaskActions

  @State private var title: String
  @State private var notes: String
  @State private var project: String

  init(task: SmartTask, actions: TaskActions) {
    self.task = task
    self.actions = actions
    store = actions.store
    _title = State(initialValue: task.title)
    _notes = State(initialValue: task.notes)
    _project = State(initialValue: task.project ?? "")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      TextField("Title", text: $title)
      TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...8)

      Picker("When", selection: stage) {
        if task.currentStage() == .inbox { Text("Not decided").tag(TaskStage.inbox) }
        ForEach(TaskStage.choices, id: \.self) { Text($0.displayName).tag($0) }
      }
      .pickerStyle(.segmented)
      .fixedSize()

      HStack(spacing: 14) {
        Toggle("Important", isOn: important)
        Toggle("Urgent", isOn: urgent)
          .disabled(task.isUrgentByDate())
          .help(
            task.isUrgentByDate()
              ? String(localized: "Urgent because it is due soon") : String(localized: "Can't wait")
          )
        Spacer(minLength: 0)
        Toggle("Due", isOn: hasDue)
        if task.dueDay != nil {
          DatePicker("Due on", selection: due, displayedComponents: .date).labelsHidden()
        }
      }

      HStack(spacing: 14) {
        Picker("Time", selection: estimate) {
          Text("Not set").tag(Int?.none)
          ForEach(estimateChoices, id: \.self) { minutes in
            Text(TaskFormat.minutes(minutes)).tag(Int?.some(minutes))
          }
        }
        .fixedSize()
        Picker("Type", selection: area) {
          ForEach(SmartTaskArea.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        .fixedSize()
      }

      HStack(spacing: 6) {
        TextField("Project", text: $project)
          .frame(maxWidth: 220)
        if !otherProjects.isEmpty {
          Menu {
            ForEach(otherProjects, id: \.self) { name in Button(name) { project = name } }
          } label: {
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
          }
          .menuStyle(.button)
          .menuIndicator(.hidden)
          .buttonStyle(.plain)
          .fixedSize()
          .accessibilityLabel("Choose a project")
        }
        Spacer()
        Button("Delete", role: .destructive) { actions.drop(task) }
      }
    }
    .font(.custom("Figtree", size: 13))
    .textFieldStyle(.roundedBorder)
    .controlSize(.small)
    .onChange(of: title) { _, new in
      let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { store.change(task.id) { $0.title = trimmed } }
    }
    .onChange(of: notes) { _, new in store.change(task.id) { $0.notes = new } }
    .onChange(of: project) { _, new in
      let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
      store.change(task.id) { $0.project = trimmed.isEmpty ? nil : trimmed }
    }
  }

  private var otherProjects: [String] { store.projects.filter { $0 != task.project } }

  /// The usual steps plus the current value, so the picker can always show it.
  private var estimateChoices: [Int] {
    Array(Set(TaskFormat.durations + [store.plannedMinutes(for: task)].compactMap { $0 })).sorted()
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

  private var hasDue: Binding<Bool> {
    Binding(
      get: { task.dueDay != nil },
      set: { on in store.change(task.id) { $0.dueDay = on ? TaskFormat.day(from: Date()) : nil } })
  }

  private var due: Binding<Date> {
    Binding(
      get: { task.dueDay.flatMap(TaskFormat.date(fromDay:)) ?? Date() },
      set: { new in store.change(task.id) { $0.dueDay = TaskFormat.day(from: new) } })
  }
}
