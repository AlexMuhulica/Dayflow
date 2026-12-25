//
//  PlanSettingsView.swift
//  Dayflow
//
//  The rules for planning: when to work, when not, and which calendars count.
//

import SwiftUI

struct PlanSettingsView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var plan: PlanStore
  @ObservedObject private var tasks = SmartTaskStore.shared
  @AppStorage(MorningOverview.enabledKey) private var showsMorning = true

  private var settings: PlanSettings { plan.settings }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        SettingsSection(title: String(localized: "Work")) {
          weekdays
          SettingsRow(label: String(localized: "From")) { time(\.dayStart) }
          SettingsRow(label: String(localized: "Until")) { time(\.dayEnd) }
          SettingsRow(label: String(localized: "At most per day"), showsDivider: false) {
            minutes(\.maxFocusMinutes, [60, 120, 180, 240, 300, 360, 480])
          }
        }
        SettingsSection(title: String(localized: "Break")) {
          SettingsRow(
            label: String(localized: "Keep a break free"), showsDivider: settings.hasBreak
          ) { toggle(value(\.hasBreak)) }
          if settings.hasBreak {
            SettingsRow(label: String(localized: "From")) { time(\.breakStart) }
            SettingsRow(label: String(localized: "Length"), showsDivider: false) {
              minutes(\.breakMinutes, [15, 30, 45, 60, 90, 120])
            }
          }
        }
        SettingsSection(
          title: String(localized: "Days off"),
          trailing: {
            DayflowDateField(title: String(localized: "Add a day"), icon: "plus", date: nil) {
              guard $0 >= Calendar.current.startOfDay(for: Date()) else { return }
              plan.setDayOff(plan.planner.dayString($0), true)
            }
          }
        ) {
          if settings.daysOff.isEmpty, settings.pauses.isEmpty {
            SettingsMetadata(text: String(localized: "None planned"))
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
          SettingsSection(title: String(localized: "Calendars that block time")) {
            ForEach(calendars) { calendar in
              SettingsRow(
                label: calendar.name, subtitle: calendar.account,
                showsDivider: calendar.id != calendars.last?.id
              ) { toggle(counts(calendar.id)) }
            }
          }
        }
        let excluded = tasks.openTasks.filter { plan.state.excluded.contains($0.id) }
        if !excluded.isEmpty {
          SettingsSection(title: String(localized: "Never planned")) {
            ForEach(excluded) { task in
              removable(task.title) { plan.setExcluded(task.id, false) }
            }
          }
        }
        SettingsRow(
          label: String(localized: "Tell me in the morning what's ahead"), showsDivider: false
        ) { toggle($showsMorning) }
        VStack(alignment: .leading, spacing: 8) {
          Button("Turn planning off") { plan.turnOff() }
            .buttonStyle(DayflowPillButtonStyle())
          SettingsMetadata(
            text: String(
              localized:
                "This removes everything that hasn't started yet from the Dayflow calendar.")
          )
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(20)
    }
    .frame(width: 400, height: 520)
    .dayflowPopupSurface()
  }

  private var weekdays: some View {
    HStack(spacing: 5) {
      ForEach(orderedWeekdays, id: \.self) { day in
        Toggle(
          Calendar.current.shortStandaloneWeekdaySymbols[day - 1],
          isOn: Binding(
            get: { settings.workdays.contains(day) },
            set: { on in
              plan.updateSettings {
                if on { $0.workdays.insert(day) } else { $0.workdays.remove(day) }
              }
            }))
      }
    }
    .toggleStyle(DayflowChipToggleStyle())
    .padding(.bottom, 4)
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

  private func toggle(_ isOn: Binding<Bool>) -> some View {
    Toggle("", isOn: isOn)
      .labelsHidden()
      .toggleStyle(
        SunriseGlassPillToggleStyle(
          offColors: [theme.segmentTrackFill, theme.segmentTrackFill],
          trackWidth: 38, trackHeight: 22, knobSize: 18))
  }

  private func minutes(_ path: WritableKeyPath<PlanSettings, Int>, _ usual: [Int]) -> some View {
    DayflowDropdown(
      title: String(localized: "Duration"), selection: value(path),
      options: choices(usual, settings[keyPath: path]).map {
        DayflowOption(value: $0, title: TaskFormat.minutes($0))
      })
  }

  private func time(_ path: WritableKeyPath<PlanSettings, Int>) -> some View {
    DayflowDropdown(
      title: String(localized: "Time of day"), icon: "clock", selection: value(path),
      options: choices(Array(stride(from: 0, to: 24 * 60, by: 15)), settings[keyPath: path]).map {
        DayflowOption(value: $0, title: PlanText.clock($0))
      })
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
    SettingsRow(label: title) {
      TaskIconButton(icon: "xmark", label: String(localized: "Remove"), action: action)
    }
  }
}
