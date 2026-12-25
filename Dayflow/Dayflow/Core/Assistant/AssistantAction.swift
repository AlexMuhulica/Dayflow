//
//  AssistantAction.swift
//  Dayflow
//
//  What a sentence in the Today tab can do. The list is the limit: a model can only pick from
//  it, every value is checked here, and nothing on it reaches anyone but the user. There is no
//  action for sending an email or for changing the user's own events.
//

import Foundation

enum AssistantAction: Equatable {
  case dayOff(String)
  case workDay(String)
  case keepFree(from: Date, to: Date)
  case workHours(start: Int, end: Int)
  case workdays(Set<Int>)
  case focusLimit(Int)
  case place(taskID: String, start: Date, minutes: Int?)
  case notToday(taskID: String)
  case neverPlan(taskID: String)
  case planAgain(taskID: String)
  case decide(taskID: String, stage: TaskStage)
  case add(SmartTask)
  case edit(
    taskID: String, title: String?, due: String?, minutes: Int?, priority: SmartTaskPriority?)
  case complete(taskID: String)
  case help(taskID: String, kind: TaskAssistKind)
  case startFocus(taskID: String)
}

/// A model's answer: what it says, and what it wants done.
struct AssistantAnswer: Equatable {
  var reply: String
  var actions: [AssistantAction]
  /// Actions that made no sense, e.g. a task that doesn't exist.
  var unusable: Int

  private struct Raw: Decodable {
    struct Action: Decodable {
      var type: String
      var task: String?
      var title: String?
      var day: String?
      var start: String?
      var end: String?
      var minutes: Double?
      var priority: String?
      var kind: String?
      var weekdays: [String]?
    }
    var reply: String
    var actions: [Action]?
  }

  static let maxActions = 20
  private static let weekdayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

  static var schema: [String: Any] {
    let text: [String: Any] = ["type": "string"]
    let properties: [String: Any] = [
      "type": ["type": "string", "enum": AssistantPrompt.actionTypes],
      "task": text, "title": text, "day": text, "start": text, "end": text,
      "minutes": ["type": "integer"], "priority": text, "kind": text,
      "weekdays": ["type": "array", "items": text],
    ]
    return [
      "type": "object",
      "properties": [
        "reply": text,
        "actions": [
          "type": "array",
          "items": [
            "type": "object", "properties": properties, "required": properties.keys.sorted(),
            "additionalProperties": false,
          ],
        ],
      ],
      "required": ["reply", "actions"], "additionalProperties": false,
    ]
  }

  /// - Parameter taskIDs: The short names used in the prompt, and the tasks they stand for.
  static func parse(_ data: Data, taskIDs: [String: String], now: Date) throws -> AssistantAnswer {
    guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else {
      throw TaskIntelligence.Failure.unreadableAnswer
    }
    let asked = (raw.actions ?? []).prefix(maxActions)
    let actions = asked.compactMap { action(from: $0, taskIDs: taskIDs, now: now) }
    return AssistantAnswer(
      reply: raw.reply.trimmingCharacters(in: .whitespacesAndNewlines), actions: actions,
      unusable: (raw.actions ?? []).count - actions.count)
  }

  private static func action(from raw: Raw.Action, taskIDs: [String: String], now: Date)
    -> AssistantAction?
  {
    let taskID = raw.task.flatMap { taskIDs[$0] }
    let today = TaskFormat.day(from: now)
    let day = raw.day.flatMap(TaskIntelligence.validDay)
    let start = raw.start.flatMap(moment)
    let minutes = raw.minutes.flatMap { TaskIntelligence.minutes($0) }
    let title = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines)
    let priority = raw.priority.flatMap(SmartTaskPriority.init(rawValue:))

    switch raw.type {
    case "day_off": return day.flatMap { $0 >= today ? .dayOff($0) : nil }
    case "work_day": return day.map { .workDay($0) }
    case "keep_free":
      guard let start, let end = raw.end.flatMap(moment), end > start, end > now,
        end.timeIntervalSince(start) <= 31 * 86_400
      else { return nil }
      return .keepFree(from: start, to: end)
    case "work_hours":
      guard let start = raw.start.flatMap(clock), let end = raw.end.flatMap(clock), start < end
      else { return nil }
      return .workHours(start: start, end: end)
    case "workdays":
      let days = Set(
        (raw.weekdays ?? []).compactMap { name in
          weekdayNames.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
        })
      return days.isEmpty ? nil : .workdays(days)
    case "focus_limit": return minutes.map { .focusLimit(min(max($0, 15), 16 * 60)) }
    case "plan_at":
      guard let taskID, let start, start > now.addingTimeInterval(-300),
        start < now.addingTimeInterval(60 * 86_400)
      else { return nil }
      return .place(taskID: taskID, start: start, minutes: minutes.map { min($0, 480) })
    case "not_today": return taskID.map { .notToday(taskID: $0) }
    case "never_plan": return taskID.map { .neverPlan(taskID: $0) }
    case "plan_again": return taskID.map { .planAgain(taskID: $0) }
    case "set_when":
      guard let taskID, let stage = raw.kind.flatMap(TaskStage.init(rawValue:)), stage != .inbox
      else { return nil }
      return .decide(taskID: taskID, stage: stage)
    case "add_task":
      guard let title, !title.isEmpty else { return nil }
      var task = SmartTask(title: title)
      task.createdAt = now
      task.dueDay = day
      task.estimateMinutes = minutes
      task.priority = priority ?? .normal
      task.stage = .week
      task.assist = raw.kind.flatMap(TaskAssistKind.init(rawValue:))
      return .add(task)
    case "edit_task":
      guard let taskID else { return nil }
      let newTitle = title.flatMap { $0.isEmpty ? nil : $0 }
      // An empty string takes the date away; the model has to say so with "none".
      let due = raw.day == "none" ? "" : day
      guard newTitle != nil || due != nil || minutes != nil || priority != nil else { return nil }
      return .edit(
        taskID: taskID, title: newTitle, due: due, minutes: minutes, priority: priority)
    case "complete_task": return taskID.map { .complete(taskID: $0) }
    case "help":
      guard let taskID, let kind = raw.kind.flatMap(TaskAssistKind.init(rawValue:)), kind != .none
      else { return nil }
      return .help(taskID: taskID, kind: kind)
    case "start_focus": return taskID.map { .startFocus(taskID: $0) }
    default: return nil
    }
  }

  private static func moment(_ text: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text.replacingOccurrences(of: "T", with: " "))
  }

  /// Minutes after midnight, also for "2027-01-04 09:00".
  private static func clock(_ text: String) -> Int? {
    let parts = text.suffix(5).split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2, (0...24).contains(parts[0]), (0..<60).contains(parts[1]) else {
      return nil
    }
    let minutes = parts[0] * 60 + parts[1]
    return minutes <= 24 * 60 ? minutes : nil
  }
}
