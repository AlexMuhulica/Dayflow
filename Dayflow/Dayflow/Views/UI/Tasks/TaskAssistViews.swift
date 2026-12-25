//
//  TaskAssistViews.swift
//  Dayflow
//
//  The "do it for me" button of a task and the line that says how far the work is.
//

import SwiftUI

/// One click starts the help that fits the task; holding it offers the other kinds. A task with
/// no fitting help only offers the choice.
struct TaskAssistButton: View {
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
          Menu {
            choices
          } label: {
            TaskPillLabel(text: kind.actionTitle, icon: kind.icon)
          } primaryAction: {
            assist.start(kind, for: task.id)
          }
          .help(
            String(localized: "Dayflow does the preparation. Click and hold for other options."))
        } else {
          Menu {
            choices
          } label: {
            TaskPillLabel(text: String(localized: "Help me"), icon: "sparkles")
          }
        }
      }
      .menuStyle(.button)
      .menuIndicator(.hidden)
      .buttonStyle(.plain)
      .fixedSize()
      .pointingHandCursor()
    }
  }

  private var choices: some View {
    ForEach(TaskAssistKind.offered, id: \.self) { kind in
      Button {
        assist.start(kind, for: task.id)
      } label: {
        Label(kind.actionTitle, systemImage: kind.icon)
      }
    }
  }
}

struct TaskAssistStatusLine: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var assist: TaskAssistStore
  let taskId: String
  let indent: CGFloat

  init(taskId: String, assist: TaskAssistStore? = nil, indent: CGFloat = 34) {
    self.taskId = taskId
    self.assist = assist ?? .shared
    self.indent = indent
  }

  var body: some View {
    if let result = assist.results[taskId] {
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
        } else if result.status != .sending {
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
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var store: SmartTaskStore
  @State private var provider = TaskAssistPreferences.provider

  var body: some View {
    Menu {
      Picker("Who works on tasks", selection: $provider) {
        Text("Same AI as Dayflow").tag(LLMProviderID?.none)
        ForEach(TaskAssistPreferences.choices, id: \.self) { choice in
          Text(name(choice)).tag(LLMProviderID?.some(choice))
        }
      }
      .pickerStyle(.inline)
      Divider()
      Toggle(
        "Record time from the timeline",
        isOn: Binding(get: { store.tracksTime }, set: { store.tracksTime = $0 }))
    } label: {
      Text(provider.map(name) ?? String(localized: "Same AI as Dayflow"))
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .font(.custom("Figtree", size: 12.5))
    .foregroundColor(theme.textSecondary)
    .help(String(localized: "Which AI writes emails, researches, and prepares tasks"))
    .onChange(of: provider) { _, new in TaskAssistPreferences.provider = new }
  }

  private func name(_ provider: LLMProviderID) -> String {
    switch provider {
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
