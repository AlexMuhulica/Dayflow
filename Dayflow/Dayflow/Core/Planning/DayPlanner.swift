//
//  DayPlanner.swift
//  Dayflow
//
//  Places focus blocks between the user's events. Plain rules, no AI: the same input always gives
//  the same plan, it costs nothing, and every change has a reason that can be told.
//
//  A plan that keeps jumping around is worse than one that is slightly off, so blocks stay where
//  they are as long as they still fit. Only when a deadline would be missed otherwise is
//  everything the user didn't fix themselves planned again.
//

import Foundation

struct DayPlanner {
  struct Outcome: Equatable {
    var blocks: [PlanBlock] = []
    var changes: [PlanChange] = []
    /// Tasks that don't fit completely before their due day.
    var tooTight: [String] = []
  }

  static let horizonDays = 7
  /// Longer work is split into blocks of this length. Shorter work stays in one piece.
  private static let longestBlock = 90
  /// One block may be this long when the rest would be too short to be worth a block.
  private static let stretchedBlock = 120
  /// The shortest part of a longer task, as long as nothing presses.
  private static let comfortableBlock = 45
  /// The shortest part when the work wouldn't fit before it is due otherwise.
  private static let shortestBlock = 30
  /// Nothing shorter is ever planned. A small task gets this much, and a rest below it waits.
  static let smallestBlock = 15
  private static let gapMinutes = 10

  var settings: PlanSettings
  var calendar: Calendar = .current

  func plan(tasks: [PlanTask], busy: [PlanBusyTime], existing: [PlanBlock], now: Date) -> Outcome {
    let checked = check(existing, tasks: tasks, busy: busy, now: now)
    var result = fill(tasks: tasks, busy: busy, fixed: checked.kept, now: now)
    var reasons = checked.reasons

    if !result.late.isEmpty, checked.kept.contains(where: { isMovable($0, now: now) }) {
      let fixed = checked.kept.filter { !isMovable($0, now: now) }
      let fresh = fill(tasks: tasks, busy: busy, fixed: fixed, now: now)
      if fresh.late.count < result.late.count {
        result = fresh
        for block in checked.kept where isMovable(block, now: now) {
          reasons[block.id] = .moreUrgent
        }
      }
    }

    let new = reuseIdentifiers(result.blocks, from: existing)
    return Outcome(
      blocks: new, changes: changes(from: existing, to: new, reasons: reasons),
      tooTight: tasks.map(\.id).filter { result.late.contains($0) })
  }

  // MARK: - What can stay

  private func isMovable(_ block: PlanBlock, now: Date) -> Bool {
    !block.isPinned && block.start > now
  }

  private func check(_ blocks: [PlanBlock], tasks: [PlanTask], busy: [PlanBusyTime], now: Date)
    -> (kept: [PlanBlock], reasons: [String: PlanChange.Reason])
  {
    let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var kept: [PlanBlock] = []
    var reasons: [String: PlanChange.Reason] = [:]
    var planned: [String: Int] = [:]

    for var block in blocks.sorted(by: { $0.start < $1.start }) {
      guard let task = byID[block.taskId] else {
        reasons[block.id] = .notNeeded
        continue
      }
      guard block.end > now else {
        reasons[block.id] = .missed
        continue
      }
      if isMovable(block, now: now) {
        guard block.minutes >= Self.smallestBlock else {
          reasons[block.id] = .notNeeded
          continue
        }
        if let event = busy.first(where: { $0.start < block.end && $0.end > block.start }) {
          reasons[block.id] = .conflict(event.title)
          continue
        }
        let isFree = openTimes(on: block.start).contains {
          $0.start <= block.start && $0.end >= block.end
        }
        guard isFree else {
          reasons[block.id] = .dayOff
          continue
        }
        let overlapsKept = kept.contains { $0.start < block.end && $0.end > block.start }
        guard planned[task.id, default: 0] < task.remainingMinutes, !overlapsKept else {
          reasons[block.id] = overlapsKept ? .moreUrgent : .notNeeded
          continue
        }
      }
      // The whole time counts, also while it runs. Counting only what is left of it would ask for
      // a new minute with every minute that passes.
      planned[task.id, default: 0] += block.minutes
      block.title = task.title
      kept.append(block)
    }
    return (kept, reasons)
  }

  // MARK: - Filling the gaps

  private func fill(tasks: [PlanTask], busy: [PlanBusyTime], fixed: [PlanBlock], now: Date)
    -> (blocks: [PlanBlock], late: Set<String>)
  {
    var blocks = fixed
    var late: Set<String> = []
    let ordered = tasks.enumerated().sorted { a, b in
      let dueA = a.element.dueDay ?? "9999"
      let dueB = b.element.dueDay ?? "9999"
      if dueA != dueB { return dueA < dueB }
      if a.element.priorityRank != b.element.priorityRank {
        return a.element.priorityRank < b.element.priorityRank
      }
      return a.offset < b.offset
    }.map(\.element)

    for task in ordered {
      let planned = blocks.filter { $0.taskId == task.id }.reduce(0) { $0 + $1.minutes }
      let step = Self.smallestBlock
      var rest = max(0, task.remainingMinutes + step - 1) / step * step - planned
      if planned > 0, rest < step { rest = 0 }
      let due = task.dueDay.map { max($0, dayString(now)) }
      // First whole sessions, then, so that nothing is forgotten, whatever still fits.
      for shortest in [Self.comfortableBlock, Self.shortestBlock] {
        let isPressing = shortest == Self.shortestBlock
        for offset in 0..<Self.horizonDays where rest > 0 {
          guard let day = calendar.date(byAdding: .day, value: offset, to: now),
            isPressing || due.map({ dayString(day) <= $0 }) ?? true
          else { break }
          if task.skippedDays.contains(dayString(day)) { continue }
          while rest > 0 {
            let inOnePiece = !isPressing && rest <= Self.longestBlock
            guard
              let time = place(
                rest, atLeast: inOnePiece ? rest : min(rest, shortest), on: day, busy: busy,
                blocks: blocks, now: now)
            else { break }
            blocks.append(
              PlanBlock(taskId: task.id, title: task.title, start: time.start, end: time.end))
            rest -= minutes(from: time.start, to: time.end)
          }
        }
      }
      // Only a missed deadline counts. Work without one simply waits for the next free day.
      guard let due else { continue }
      let lastEnd = blocks.filter { $0.taskId == task.id }.map(\.end).max()
      let horizonEnd = calendar.date(byAdding: .day, value: Self.horizonDays - 1, to: now) ?? now
      if rest > 0 ? due <= dayString(horizonEnd) : lastEnd.map({ dayString($0) > due }) ?? false {
        late.insert(task.id)
      }
    }
    return (blocks.sorted { $0.start < $1.start }, late)
  }

  /// The first time on this day for as much of the work as makes a good block.
  private func place(
    _ rest: Int, atLeast needed: Int, on day: Date, busy: [PlanBusyTime], blocks: [PlanBlock],
    now: Date
  ) -> DateInterval? {
    let step = Self.smallestBlock
    let used = blocks.filter { calendar.isDate($0.start, inSameDayAs: day) }
      .reduce(0) { $0 + $1.minutes }
    let budget = (settings.maxFocusMinutes - used) / step * step
    let earliest = now.addingTimeInterval(5 * 60)
    guard budget >= needed,
      let gap = freeTimes(on: day, busy: busy, blocks: blocks, earliest: earliest)
        .first(where: { minutes(from: $0.start, to: $0.end) >= needed })
    else { return nil }
    let wanted = rest <= Self.stretchedBlock ? rest : Self.longestBlock
    var length = min(wanted, budget, minutes(from: gap.start, to: gap.end) / step * step)
    // Don't leave a scrap that is too short for a block of its own.
    if rest > length, rest - length < Self.shortestBlock {
      length = max(needed, rest - Self.shortestBlock)
    }
    return DateInterval(start: gap.start, duration: Double(length) * 60)
  }

  private func freeTimes(
    on day: Date, busy: [PlanBusyTime], blocks: [PlanBlock], earliest: Date
  ) -> [DateInterval] {
    let gap = Double(Self.gapMinutes) * 60
    var free = openTimes(on: day)
    for event in busy {
      free = free.flatMap { subtract(from: event.start, to: event.end, of: $0) }
    }
    for block in blocks {
      free = free.flatMap {
        subtract(
          from: block.start.addingTimeInterval(-gap), to: block.end.addingTimeInterval(gap), of: $0)
      }
    }
    return free.compactMap { time in
      let start = roundedUp(max(time.start, earliest))
      return start < time.end ? DateInterval(start: start, end: time.end) : nil
    }
  }

  /// The day's working hours without breaks and days off, before looking at events.
  func openTimes(on day: Date) -> [DateInterval] {
    guard settings.workdays.contains(calendar.component(.weekday, from: day)),
      !settings.daysOff.contains(dayString(day)), settings.dayStart < settings.dayEnd,
      let start = time(settings.dayStart, on: day), let end = time(settings.dayEnd, on: day),
      start < end
    else { return [] }
    var open = [DateInterval(start: start, end: end)]
    if settings.hasBreak, let breakStart = time(settings.breakStart, on: day) {
      let breakEnd = breakStart.addingTimeInterval(Double(settings.breakMinutes) * 60)
      open = open.flatMap { subtract(from: breakStart, to: breakEnd, of: $0) }
    }
    for pause in settings.pauses {
      open = open.flatMap { subtract(from: pause.start, to: pause.end, of: $0) }
    }
    return open
  }

  // MARK: - What changed

  /// A block that is planned again keeps its identity, so its calendar event moves instead of
  /// being deleted and made anew.
  private func reuseIdentifiers(_ blocks: [PlanBlock], from old: [PlanBlock]) -> [PlanBlock] {
    let taken = Set(blocks.map(\.id))
    var free = old.filter { !taken.contains($0.id) }.sorted { $0.start < $1.start }
    let known = Set(old.map(\.id))
    return blocks.map { block in
      guard !known.contains(block.id),
        let index = free.firstIndex(where: { $0.taskId == block.taskId })
      else { return block }
      var block = block
      block.id = free.remove(at: index).id
      return block
    }
  }

  private func changes(
    from old: [PlanBlock], to new: [PlanBlock], reasons: [String: PlanChange.Reason]
  ) -> [PlanChange] {
    let newByID = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let oldIDs = Set(old.map(\.id))
    var changes: [PlanChange] = []
    for block in old {
      let from = DateInterval(start: block.start, end: block.end)
      let to = newByID[block.id].map { DateInterval(start: $0.start, end: $0.end) }
      guard from != to else { continue }
      changes.append(
        PlanChange(
          taskId: block.taskId, title: block.title, from: from, to: to,
          reason: reasons[block.id] ?? .notNeeded))
    }
    for block in new where !oldIDs.contains(block.id) {
      changes.append(
        PlanChange(
          taskId: block.taskId, title: block.title, from: nil,
          to: DateInterval(start: block.start, end: block.end), reason: .new))
    }
    return changes
  }

  // MARK: - Time

  func dayString(_ date: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  /// By wall clock, so a day with a clock change still starts at nine.
  private func time(_ minutes: Int, on day: Date) -> Date? {
    if minutes >= 24 * 60 {
      return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day))
    }
    return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
  }

  private func roundedUp(_ date: Date) -> Date {
    let step = Double(Self.smallestBlock) * 60
    return Date(
      timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded(.up)
        * step)
  }

  private func minutes(from start: Date, to end: Date) -> Int {
    max(0, Int(end.timeIntervalSince(start) / 60))
  }

  private func subtract(from start: Date, to end: Date, of time: DateInterval) -> [DateInterval] {
    guard start < end, start < time.end, end > time.start else { return [time] }
    var rest: [DateInterval] = []
    if start > time.start { rest.append(DateInterval(start: time.start, end: start)) }
    if end < time.end { rest.append(DateInterval(start: end, end: time.end)) }
    return rest
  }
}
