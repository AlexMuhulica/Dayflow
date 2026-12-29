//
//  TaskAssistViews.swift
//  Dayflow
//
//  The "do it for me" button of a task and the line that says how far the work is.
//

import SwiftUI

/// One click starts the help that fits the task; the arrow next to it offers the other kinds. A
/// task with no fitting help only offers the choice.
struct TaskAssistButton: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var assist: TaskAssistStore
  let task: SmartTask

  init(task: SmartTask, assist: TaskAssistStore? = nil) {
    self.task = task
    self.assist = assist ?? .shared
  }

  var body: some View {
    if assist.results[task.id] == nil {
      Group {
        if let kind = task.suggestedAssist {
          HStack(spacing: 8) {
            Button {
              assist.start(kind, for: task.id)
            } label: {
              HStack(spacing: 6) {
                Image(systemName: kind.icon).font(.system(size: 11, weight: .medium))
                Text(kind.actionTitle)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help(String(localized: "Dayflow does the preparation"))
            Rectangle().fill(theme.secondaryButtonBorder.opacity(0.6)).frame(width: 1, height: 14)
            DayflowMenu(items: choices) {
              Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                .frame(width: 14, height: 16)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Other ways to help")
          }
          .modifier(DayflowPill(isPrimary: false))
        } else {
          DayflowMenu(items: choices) {
            TaskPillLabel(text: String(localized: "Help me"), icon: "sparkles")
          }
        }
      }
      .fixedSize()
    }
  }

  private func choices() -> [DayflowMenuItem] {
    TaskAssistKind.offered.map { kind in
      DayflowMenuItem(title: kind.actionTitle, icon: kind.icon) {
        assist.start(kind, for: task.id)
      }
    }
  }
}

/// The same offer for context menus.
struct TaskHelpMenu: View {
  @ObservedObject private var assist = TaskAssistStore.shared
  let task: SmartTask

  var body: some View {
    if assist.results[task.id] != nil {
      Button("Show result") { assist.presentedTaskID = task.id }
    } else {
      Menu("Let Dayflow do it") {
        ForEach(TaskAssistKind.offered, id: \.self) { kind in
          Button {
            assist.start(kind, for: task.id)
          } label: {
            Label(kind.actionTitle, systemImage: kind.icon)
          }
        }
      }
    }
  }
}

struct TaskAssistStatusLine: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var assist: TaskAssistStore
  let taskId: String
  let indent: CGFloat
  /// For narrow cards: a click on the line opens the result.
  let isCompact: Bool

  init(
    taskId: String, assist: TaskAssistStore? = nil, indent: CGFloat = 34, isCompact: Bool = false
  ) {
    self.isCompact = isCompact
    self.taskId = taskId
    self.assist = assist ?? .shared
    self.indent = indent
  }

  var body: some View {
    if let result = assist.results[taskId] {
      if isCompact, ![.working, .sending].contains(result.status) {
        Button {
          assist.presentedTaskID = taskId
        } label: {
          line(result).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
      } else {
        line(result)
      }
    }
  }

  private func line(_ result: TaskResult) -> some View {
    HStack(spacing: 8) {
      switch result.status {
      case .working, .sending: ProgressView().controlSize(.mini)
      case .failed:
        Image(systemName: "exclamationmark.triangle").foregroundColor(.red)
      case .ready: Image(systemName: result.kind.icon).foregroundColor(theme.accent)
      case .sent, .handedOver:
        Image(systemName: "checkmark").foregroundColor(theme.textMuted)
      }
      Text(text(for: result))
        .foregroundColor(theme.textSecondary)
        .lineLimit(2)
        .frame(maxWidth: .infinity, alignment: .leading)
      if result.status == .working {
        Button("Cancel") { assist.cancel(taskId) }
          .buttonStyle(.plain)
          .foregroundColor(theme.textSecondary)
          .pointingHandCursor()
      } else if result.status != .sending, !isCompact {
        Button {
          assist.presentedTaskID = taskId
        } label: {
          TaskPillLabel(
            text: result.status == .ready
              ? String(localized: "Review") : String(localized: "Show"),
            isPrimary: result.status == .ready)
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
      }
    }
    .font(.custom("Figtree", size: 12.5))
    .padding(.leading, indent)
  }

  private func text(for result: TaskResult) -> String {
    switch result.status {
    case .working:
      switch result.kind {
      case .email: return String(localized: "Writing the email…")
      case .research: return String(localized: "Collecting information…")
      case .code: return String(localized: "Writing the brief…")
      default: return String(localized: "Preparing…")
      }
    case .sending: return String(localized: "Sending…")
    case .sent: return String(localized: "Email sent")
    case .handedOver: return String(localized: "Handed to an agent")
    case .failed: return result.errorMessage ?? String(localized: "This didn't work.")
    case .ready:
      if let error = result.errorMessage { return error }
      return result.summary.isEmpty ? String(localized: "Ready for you to look at") : result.summary
    }
  }
}

/// Which AI does this work. A menu next to the page title.
struct TaskAssistProviderMenu: View {
  @ObservedObject var store: SmartTaskStore
  @State private var provider = TaskAssistPreferences.provider
  @State private var finder = TaskFinder.current
  @State private var opensDrafts = TaskAssistStore.opensDrafts

  var body: some View {
    menu
      .help(String(localized: "Which AI writes emails, researches, and prepares tasks"))
      .onChange(of: provider) { _, new in TaskAssistPreferences.provider = new }
      .onChange(of: finder) { _, new in TaskFinder.current = new }
      .onChange(of: opensDrafts) { _, new in TaskAssistStore.opensDrafts = new }
  }

  @ViewBuilder
  private var menu: some View {
    // In the glass look it is in the toolbar.
    if DayflowDesignStore.isGlass {
      Menu {
        GlassMenuItems(sections: sections())
      } label: {
        Label(name(provider), systemImage: "sparkles")
      }
    } else {
      DayflowMenu(sections: sections) {
        DayflowCapsuleLabel(text: name(provider), icon: "sparkles", showsChevron: true)
      }
      .fixedSize()
    }
  }

  private func sections() -> [DayflowMenuSection] {
    let choices = [LLMProviderID?.none] + TaskAssistPreferences.choices.map { $0 }
    return [
      DayflowMenuSection(
        title: String(localized: "Who works on tasks"),
        items: choices.map { choice in
          DayflowMenuItem(title: name(choice), isSelected: choice == provider) {
            provider = choice
          }
        }),
      DayflowMenuSection(
        title: String(localized: "Who finds and sorts tasks"),
        items: TaskFinder.allCases.map { choice in
          DayflowMenuItem(title: choice.title, isSelected: choice == finder) { finder = choice }
        }),
      DayflowMenuSection(
        title: String(localized: "What Dayflow does by itself"),
        items: TaskAutomation.allCases.map { automation in
          DayflowMenuItem(title: automation.title, isSelected: store.does(automation)) {
            store.set(automation, !store.does(automation))
          }
        } + [
          DayflowMenuItem(
            title: String(localized: "Open finished emails in Mail"), isSelected: opensDrafts
          ) { opensDrafts.toggle() }
        ]),
    ]
  }

  private func name(_ provider: LLMProviderID?) -> String {
    switch provider {
    case nil: return String(localized: "Same AI as Dayflow")
    case .claude: return "Claude"
    case .chatGPT: return "Codex"
    default: return "Gemini"
    }
  }
}

/// Shows the result picked in a list or notification, whichever tab is in front.
private struct TaskResultPresenter: ViewModifier {
  @ObservedObject private var assist = TaskAssistStore.shared

  func body(content: Content) -> some View {
    content.sheet(isPresented: showsResult) {
      if let id = assist.presentedTaskID { TaskResultSheet(taskId: id) }
    }
  }

  private var showsResult: Binding<Bool> {
    Binding(
      get: { assist.presentedTaskID.map { assist.results[$0] != nil } ?? false },
      set: { if !$0 { assist.presentedTaskID = nil } })
  }
}

extension View {
  func taskResultSheet() -> some View { modifier(TaskResultPresenter()) }
}
