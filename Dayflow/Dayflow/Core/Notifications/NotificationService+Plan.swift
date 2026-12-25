//
//  NotificationService+Plan.swift
//  Dayflow
//
//  What the plan has to say: it changed, or a focus block begins.
//

import Foundation
import UserNotifications

extension NotificationService {
  nonisolated static let startFocusAction = "assistant.startFocus"
  private nonisolated static let planBlockCategoryID = "assistant_plan_block"

  static var planBlockCategory: UNNotificationCategory {
    // Runs in the background: the point is to get to work, not to look at Dayflow.
    let start = UNNotificationAction(
      identifier: startFocusAction, title: String(localized: "Start focus"), options: [])
    return UNNotificationCategory(
      identifier: planBlockCategoryID, actions: [start], intentIdentifiers: [])
  }

  func notifyPlanChange(_ batch: PlanBatch) {
    guard !isDayflowInFront else { return }
    notifyAssistant(
      identifier: "assistant.plan", title: PlanText.title(batch), body: PlanText.summary(batch))
  }

  func notifyMorning(_ overview: DayOverview, now: Date = Date()) {
    let sentences = overview.sentences
    guard !sentences.isEmpty, !isDayflowInFront else { return }
    notifyAssistant(
      identifier: "assistant.morning",
      title: DayOverview.greeting(name: DailyBriefGenerator.userName(), now: now),
      body: sentences.joined(separator: " "))
  }

  func notifyBlockStart(_ block: PlanBlock) {
    notifyAssistant(
      identifier: "assistant.block",
      title: String(localized: "Time for “\(block.title)”"),
      body: String(
        localized:
          "\(TaskFormat.minutes(block.minutes)) planned, until \(PlanText.time(block.end))."),
      userInfo: ["block_id": block.id], category: Self.planBlockCategoryID)
  }
}
