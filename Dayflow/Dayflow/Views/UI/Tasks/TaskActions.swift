//
//  TaskActions.swift
//  Dayflow
//
//  What every view of the Tasks tab can do with a task, and which tasks it shows.
//

import SwiftUI

enum TaskLayout: String, CaseIterable, Identifiable {
  case inbox
  case board
  case matrix
  case week
  case list

  static let storageKey = "tasksLayout"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .inbox: return String(localized: "Inbox")
    case .board: return String(localized: "Board")
    case .matrix: return String(localized: "Matrix")
    case .week: return String(localized: "Calendar")
    case .list: return String(localized: "List")
    }
  }

  var icon: String {
    switch self {
    case .inbox: return "tray"
    case .board: return "rectangle.split.3x1"
    case .matrix: return "square.grid.2x2"
    case .week: return "calendar"
    case .list: return "list.bullet"
    }
  }

  /// Opens the Tasks tab in this view.
  static func show(_ layout: TaskLayout) {
    UserDefaults.standard.set(layout.rawValue, forKey: storageKey)
    NotificationCenter.default.post(name: .navigateToTasks, object: nil)
  }
}

struct TaskFilter: Equatable {
  var text = ""
  var project: String?

  var isActive: Bool { project != nil || !words.isEmpty }

  private var words: [Substring] { text.split(whereSeparator: \.isWhitespace) }

  func matches(_ task: SmartTask) -> Bool {
    if let project, task.project != project { return false }
    let content = [task.title, task.notes, task.project ?? ""].joined(separator: " ")
    return words.allSatisfy { content.localizedStandardContains($0) }
  }
}

/// A line that says what just happened, for a few seconds.
struct TaskNotice: Identifiable {
  let id = UUID()
  var text: String
  var undo: (() -> Void)?
}

/// Handed to every view, so the same move means the same thing everywhere.
@MainActor
struct TaskActions {
  let store: SmartTaskStore
  let plan: PlanStore
  var filter = TaskFilter()
  var notify: (TaskNotice) -> Void = { _ in }
  /// The task was finished and the page may ask how long it took.
  var didComplete: (String) -> Void = { _ in }

  func shown(_ tasks: [SmartTask]) -> [SmartTask] { tasks.filter(filter.matches) }

  func decide(_ id: String, _ stage: TaskStage) {
    guard let before = store.tasks.first(where: { $0.id == id }) else { return }
    animated {
      if let problem = plan.decide(id, stage) {
        notify(TaskNotice(text: problem.message))
      } else if before.currentStage() == .inbox || before.status == .suggested {
        // Sorting goes fast, so a slip has to be easy to take back.
        tell(
          String(localized: "“\(before.title)” → \(stage.displayName)"), restoring: before)
      }
    }
  }

  func move(_ id: String, to quadrant: TaskQuadrant) {
    animated {
      if let problem = store.move(id, to: quadrant) { notify(TaskNotice(text: problem.message)) }
    }
  }

  func complete(_ id: String) {
    animated {
      store.complete(id)
      didComplete(id)
    }
  }

  /// Suggestions are remembered as rejected; own tasks go the same way, so they can come back.
  func drop(_ task: SmartTask) {
    animated {
      store.dismiss(task.id)
      tell(String(localized: "“\(task.title)” removed"), restoring: task)
    }
  }

  @discardableResult
  func startFocus(_ task: SmartTask) -> Bool {
    let started = LocalFlowSessionStore.shared.startSession(
      forTask: task.id, title: task.title, minutes: store.remainingMinutes(for: task))
    if started { NotificationCenter.default.post(name: .navigateToFlow, object: nil) }
    return started
  }

  private func tell(_ text: String, restoring task: SmartTask) {
    notify(
      TaskNotice(text: text) {
        animated { store.restore([task], removing: []) }
      })
  }

  private func animated(_ change: () -> Void) {
    withAnimation(.easeOut(duration: 0.18), change)
  }
}
