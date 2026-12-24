//
//  TaskEstimateLearner.swift
//  Dayflow
//
//  Learns how far estimates are off. Every finished task with a known duration gives the
//  ratio of real to estimated time. The learner averages those ratios (on a log scale, so
//  "twice as long" and "half as long" cancel out), separately for each kind of work and for
//  Dayflow's and the user's own estimates.
//
//  With few finished tasks it stays close to "no correction": a kind of work starts from the
//  average over all kinds, which itself starts from 1. Newer tasks count more than old ones,
//  and one extreme task can't swing the result.
//

import Foundation

struct TaskEstimateSample: Equatable, Sendable {
  let area: SmartTaskArea
  let source: SmartTaskEstimateSource
  let estimatedMinutes: Int
  let actualMinutes: Int
  let completedAt: Date

  init(
    area: SmartTaskArea, source: SmartTaskEstimateSource, estimatedMinutes: Int,
    actualMinutes: Int, completedAt: Date
  ) {
    self.area = area
    self.source = source
    self.estimatedMinutes = estimatedMinutes
    self.actualMinutes = actualMinutes
    self.completedAt = completedAt
  }

  /// Nil unless the task is finished with both an estimate and a known duration.
  init?(task: SmartTask) {
    guard task.kind == .task, task.status == .done, let completedAt = task.completedAt,
      let estimate = task.estimateMinutes, estimate > 0,
      let actual = task.actualMinutes, actual > 0
    else { return nil }
    self.init(
      area: task.area, source: task.estimateSource, estimatedMinutes: estimate,
      actualMinutes: actual, completedAt: completedAt)
  }
}

struct TaskEstimateLearner: Sendable {
  /// A task this old counts half as much as one finished today.
  private static let halfLifeDays = 60.0
  /// How many finished tasks it takes before their own average outweighs the starting point.
  private static let priorWeight = 3.0
  /// A single task counts as at most four times too long or too short.
  private static let maxLogRatio = log(4.0)
  private static let factorRange = 0.5...3.0

  private struct Total {
    var weight = 0.0
    var weightedLogRatio = 0.0
    var count = 0

    func mean(startingFrom prior: Double) -> Double {
      (weightedLogRatio + prior * TaskEstimateLearner.priorWeight)
        / (weight + TaskEstimateLearner.priorWeight)
    }
  }

  private var bySource: [SmartTaskEstimateSource: Total] = [:]
  private var byArea: [SmartTaskEstimateSource: [SmartTaskArea: Total]] = [:]

  init(samples: [TaskEstimateSample] = [], now: Date = Date()) {
    for sample in samples where sample.estimatedMinutes > 0 && sample.actualMinutes > 0 {
      let ratio = log(Double(sample.actualMinutes) / Double(sample.estimatedMinutes))
      let clamped = min(max(ratio, -Self.maxLogRatio), Self.maxLogRatio)
      let ageDays = max(0, now.timeIntervalSince(sample.completedAt) / 86_400)
      let weight = pow(0.5, ageDays / Self.halfLifeDays)

      bySource[sample.source, default: Total()].weight += weight
      bySource[sample.source, default: Total()].weightedLogRatio += weight * clamped
      byArea[sample.source, default: [:]][sample.area, default: Total()].count += 1
      byArea[sample.source, default: [:]][sample.area, default: Total()].weight += weight
      byArea[sample.source, default: [:]][sample.area, default: Total()].weightedLogRatio +=
        weight * clamped
    }
  }

  /// How many finished tasks back up `factor` for this kind of work.
  func sampleCount(area: SmartTaskArea, source: SmartTaskEstimateSource) -> Int {
    byArea[source]?[area]?.count ?? 0
  }

  /// What to multiply an estimate by. 1 means estimates of this kind are right on average.
  func factor(area: SmartTaskArea, source: SmartTaskEstimateSource) -> Double {
    let overall = (bySource[source] ?? Total()).mean(startingFrom: 0)
    let own = (byArea[source]?[area] ?? Total()).mean(startingFrom: overall)
    return min(max(exp(own), Self.factorRange.lowerBound), Self.factorRange.upperBound)
  }

  /// The estimate corrected by experience, in steps of five minutes.
  func corrected(minutes: Int, area: SmartTaskArea, source: SmartTaskEstimateSource) -> Int {
    guard minutes > 0 else { return 0 }
    let factor = factor(area: area, source: source)
    // Rounding must not change an estimate that needs no correction.
    guard abs(factor - 1) >= 0.05 else { return minutes }
    return max(5, Int((Double(minutes) * factor / 5).rounded()) * 5)
  }
}
