//
//  PlanSettingsView.swift
//  Dayflow
//
//  The rules for planning: when to work, when not, and which calendars count.
//

import SwiftUI

struct PlanSettingsView: View {
  @ObservedObject var plan: PlanStore
  @ObservedObject private var tasks = SmartTaskStore.shared
  @State private var newDayOff = Date()
  @AppStorage(MorningOverview.enabledKey) private var showsMorning = true

  private var settings: PlanSettings { plan.settings }

  var body: some View {
    Form {
      Section("Work") {
        weekdays
        time("From", \.dayStart)
        time("Until", \.dayEnd)
        Picker("At most per day", selection: value(\.maxFocusMinutes)) {
          ForEach(
            choices([60, 120, 180, 240, 300, 360, 480], settings.maxFocusMinutes), id: \.self
          ) { Text(TaskFormat.minutes($0)).tag($0) }
        }
      }
      Section("Break") {
        Toggle("Keep a break free", isOn: value(\.hasBreak))
        if settings.hasBreak {
          time("From", \.breakStart)
          Picker("Length", selection: value(\.breakMinutes)) {
            ForEach(choices([15, 30, 45, 60, 90, 120], settings.breakMinutes), id: \.self) {
              Text(TaskFormat.minutes($0)).tag($0)
            }
          }
        }
      }
      Section("Days off") {
        HStack {
          DatePicker("Day", selection: $newDayOff, in: Date()..., displayedComponents: .date)
          Button("Keep free") { plan.setDayOff(plan.planner.dayString(newDayOff), true) }
        }
        ForEach(settings.daysOff.sorted(), id: \.self) { day in
          removable(TaskFormat.date(fromDay: day).map { PlanText.day($0) } ?? day) {
            plan.setDayOff(day, false)
          }
        }
        ForEach(settings.pauses) { pause in
          removable("\(PlanText.day(pause.start)) \(PlanText.span(pause.start, pause.end))") {
            plan.updateSettings { $0.pauses.removeAll { $0.id == pause.id } }
          }
        }
      }
      let calendars = plan.calendarAccess.otherCalendars(than: plan.state.calendarID)
      if !calendars.isEmpty {
        Section("Calendars that block time") {
          ForEach(calendars) { calendar in
            Toggle(isOn: counts(calendar.id)) {
              Text(calendar.name)
              Text(calendar.account).foregroundStyle(.secondary)
            }
          }
        }
      }
      let excluded = tasks.openTasks.filter { plan.state.excluded.contains($0.id) }
      if !excluded.isEmpty {
        Section("Never planned") {
          ForEach(excluded) { task in
            removable(task.title) { plan.setExcluded(task.id, false) }
          }
        }
      }
      Section {
        Toggle("Tell me in the morning what's ahead", isOn: $showsMorning)
      }
      Section {
        Button("Turn planning off", role: .destructive) { plan.turnOff() }
      } footer: {
        Text("This removes everything that hasn't started yet from the Dayflow calendar.")
      }
    }
    .formStyle(.grouped)
    .frame(width: 400, height: 520)
  }

  private var weekdays: some View {
    HStack(spacing: 6) {
      ForEach(orderedWeekdays, id: \.self) { day in
        Toggle(
          Calendar.current.shortWeekdaySymbols[day - 1],
          isOn: Binding(
            get: { settings.workdays.contains(day) },
            set: { on in
              plan.updateSettings {
                if on { $0.workdays.insert(day) } else { $0.workdays.remove(day) }
              }
            }))
      }
    }
    .toggleStyle(.button)
    .frame(maxWidth: .infinity)
  }

  private var orderedWeekdays: [Int] {
    (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 }
  }

  private func choices(_ usual: [Int], _ current: Int) -> [Int] {
    Array(Set(usual + [current])).sorted()
  }

  private func value<Value>(_ path: WritableKeyPath<PlanSettings, Value>) -> Binding<Value> {
    Binding(
      get: { settings[keyPath: path] },
      set: { new in plan.updateSettings { $0[keyPath: path] = new } })
  }

  private func time(_ title: LocalizedStringKey, _ path: WritableKeyPath<PlanSettings, Int>)
    -> some View
  {
    let date = Binding<Date>(
      get: {
        let minutes = settings[keyPath: path]
        return Calendar.current.date(
          bySettingHour: min(23, minutes / 60), minute: minutes >= 24 * 60 ? 59 : minutes % 60,
          second: 0, of: Date()) ?? Date()
      },
      set: { new in
        let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
        plan.updateSettings { $0[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
      })
    return DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
  }

  private func counts(_ calendarID: String) -> Binding<Bool> {
    Binding(
      get: { !settings.ignoredCalendars.contains(calendarID) },
      set: { on in
        plan.updateSettings {
          if on {
            $0.ignoredCalendars.remove(calendarID)
          } else {
            $0.ignoredCalendars.insert(calendarID)
          }
        }
      })
  }

  private func removable(_ title: String, action: @escaping () -> Void) -> some View {
    HStack {
      Text(title)
      Spacer()
      Button("Remove", action: action)
    }
  }
}
