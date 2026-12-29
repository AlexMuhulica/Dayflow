//
//  SmartTaskStore+Automatic.swift
//  Dayflow
//
//  What Dayflow does with tasks by itself, and the way back from it. Only what is clear happens
//  without asking; the rest becomes a suggestion or a question.
//

import Foundation

enum TaskAutomation: String, CaseIterable, Sendable {
  /// Look at the timeline for new tasks during the day.
  case finds = "tasksAutoFind"
  /// Decide when to do tasks that are certain, so they get their time in the calendar.
  case sorts = "tasksAutoSort"
  /// Tick off what the timeline shows as finished.
  case finishes = "tasksAutoFinish"
  /// Count the time the timeline shows for a task.
  case tracksTime = "smartTasksTracksTime"

  var title: String {
    switch self {
    case .finds: return String(localized: "Find tasks on the timeline")
    case .sorts: return String(localized: "Plan clear tasks right away")
    case .finishes: return String(localized: "Tick off finished tasks")
    case .tracksTime: return String(localized: "Record time from the timeline")
    }
  }

  func isOn(in defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: rawValue) as? Bool ?? true
  }
}

extension SmartTaskStore {
  func does(_ automation: TaskAutomation) -> Bool { automation.isOn(in: defaults) }

  func set(_ automation: TaskAutomation, _ isOn: Bool) {
    objectWillChange.send()
    defaults.set(isOn, forKey: automation.rawValue)
  }

  // MARK: - Lists

  /// Finished by the look of it, waiting for a yes or no.
  var doneQuestions: [SmartTask] { openTasks.filter { $0.openDoneQuestion != nil } }

  /// Open tasks, and ones just finished: their last hours count for the estimates, too.
  var trackableTasks: [SmartTask] {
    let recently = Date().addingTimeInterval(-2 * 86_400)
    return openTasks + doneTasks.filter { ($0.completedAt ?? .distantPast) > recently }
  }

  /// What Dayflow did by itself lately and the user hasn't seen yet, newest first.
  func news(now: Date = Date()) -> [SmartTask] {
    let since = now.addingTimeInterval(-36 * 3600)
    func date(_ task: SmartTask) -> Date { task.completedAt ?? task.createdAt }
    return tasks.filter {
      switch $0.news {
      case .found: return $0.status == .open && date($0) > since
      case .finished: return $0.status == .done && date($0) > since
      case nil: return false
      }
    }.sorted { date($0) > date($1) }
  }

  /// Typed in by hand and not judged by anyone yet.
  func unassessed(now: Date = Date()) -> [SmartTask] {
    openTasks.filter {
      $0.source == .manual && $0.assist == nil && now.timeIntervalSince($0.createdAt) < 2 * 86_400
    }
  }

  // MARK: - Applying

  struct AutomaticChanges: Equatable {
    var planned: [String] = []
    var finished: [String] = []
    var suggested: [String] = []
    /// How many tasks got time.
    var timed = 0

    var isEmpty: Bool { planned.isEmpty && finished.isEmpty && suggested.isEmpty && timed == 0 }
  }

  @discardableResult
  func apply(_ report: TaskScoutReport, cards: [Int64: TaskActivity.Card], now: Date = Date())
    -> AutomaticChanges
  {
    var changes = AutomaticChanges()
    changes.timed = record(report.work, cards: cards)
    for entry in report.work where entry.finished == .yes && does(.finishes) {
      // Somebody who said "not yet" before is asked again instead.
      guard let task = tasks.first(where: { $0.id == entry.taskID }), task.status == .open,
        task.doneQuestion?.isAnswered != true
      else { continue }
      complete(task.id, by: .seen, now: now)
      change(task.id) { $0.news = .finished }
      changes.finished.append(task.title)
    }
    let found = report.found.map { task in
      var task = task
      if task.status == .open {
        if does(.sorts) { task.news = .found } else { task.status = .suggested }
      }
      return task
    }
    for task in insertNew(found) {
      if task.status == .open {
        changes.planned.append(task.title)
      } else {
        changes.suggested.append(task.title)
      }
    }
    return changes
  }

  /// Adds the time and asks about what looks finished. Every entry is only looked at once, so its
  /// time is added.
  /// - Returns: How many tasks got time.
  @discardableResult
  func record(_ work: [TaskWork], cards: [Int64: TaskActivity.Card]) -> Int {
    // One entry can show work on two tasks; its time is shared, not counted twice.
    var shares: [Int64: Int] = [:]
    for entry in work { for card in entry.cards { shares[card, default: 0] += 1 } }
    let tracks = does(.tracksTime)
    var count = 0
    for entry in work {
      var byDay: [String: Double] = [:]
      for id in entry.cards {
        guard let card = cards[id] else { continue }
        byDay[card.day, default: 0] += Double(card.minutes) / Double(shares[id] ?? 1)
      }
      let minutes = byDay.mapValues { Int($0.rounded()) }.filter { $0.value > 0 }
      guard let lastDay = minutes.keys.max() else { continue }
      if tracks { count += 1 }
      change(entry.taskID) { task in
        if tracks { task.seenMinutes.merge(minutes, uniquingKeysWith: +) }
        guard entry.finished != .no, task.doneQuestion.map({ $0.day < lastDay }) ?? true
        else { return }
        task.doneQuestion = TaskDoneQuestion(evidence: entry.evidence, day: lastDay)
      }
    }
    if count > 0 { relearn() }
    return count
  }

  /// Fills in what the user left open. What they set stays.
  func apply(_ assessments: [TaskAssessment], now: Date = Date()) {
    for assessment in assessments {
      change(assessment.taskID) { task in
        task.assist = task.assist ?? assessment.assist
        if task.area == .other, let area = assessment.area { task.area = area }
        if task.estimateMinutes == nil { task.estimateMinutes = assessment.estimateMinutes }
        if task.priority == .normal, assessment.isImportant { task.priority = .high }
        if task.stage == .inbox, does(.sorts), let stage = assessment.stage {
          task.setStage(stage.rawValue, trustsToday: false, now: now)
        }
      }
    }
  }

  // MARK: - The user's answer

  func answerNotDone(_ id: String) {
    change(id) { $0.doneQuestion?.isAnswered = true }
  }

  func acknowledgeNews(_ id: String) {
    change(id) { $0.news = nil }
  }

  /// Takes back what Dayflow did, and remembers it.
  func undoNews(_ id: String) {
    guard let task = tasks.first(where: { $0.id == id }) else { return }
    switch task.news {
    case .found:
      change(id) { $0.news = nil }
      dismiss(id)
    case .finished:
      reopen(id)
      change(id) {
        $0.doneQuestion = TaskDoneQuestion(
          evidence: $0.doneQuestion?.evidence ?? "",
          day: $0.doneQuestion?.day ?? TaskFormat.day(from: Date()), isAnswered: true)
      }
    case nil: break
    }
  }
}
