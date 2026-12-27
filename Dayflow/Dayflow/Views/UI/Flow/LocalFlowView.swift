//
//  LocalFlowView.swift
//  Dayflow
//
//  Native, fully local Flow experience: plan goals, pick duration and alert
//  style, run a live focus session watched by FlowDistractionAgent (Gemini,
//  Claude, ChatGPT, or Dayflow Pro) with the animated desktop creature overlay,
//  and review session summaries and history locally without any hosted backend.
//

import AppKit
import SwiftUI

struct LocalFlowView: View {
  @ObservedObject private var store: LocalFlowSessionStore
  private let tasks: SmartTaskStore?
  private let plan: PlanStore?
  @ObservedObject private var mirror = FlowSessionMirror.shared
  @ObservedObject private var agent = FlowDistractionAgent.shared
  @ObservedObject private var timeline = FlowSessionTimeline.shared
  @ObservedObject private var settings = FlowAgentSettings.shared

  @State private var newGoalText = ""
  @State private var showAgentLog = false
  @State private var showOptions = false
  @State private var inspectedSession: LocalFlowSessionRecord?

  @Environment(\.dayflowTheme) private var theme
  private var palette: FlowPalette { theme.flow }

  init(
    store: LocalFlowSessionStore? = nil, tasks: SmartTaskStore? = nil, plan: PlanStore? = nil
  ) {
    self.store = store ?? .shared
    self.tasks = tasks
    self.plan = plan
  }

  private static let durationPresets = [25, 45, 60, 90, 120]
  private static let tickPresets: [Double] = [30, 60, 120]

  var body: some View {
    ZStack {
      background

      ScrollView {
        VStack(spacing: 20) {
          header

          if let inspected = inspectedSession {
            summaryCard(for: inspected, isHistoryDetail: true)
          } else {
            switch mirror.snapshot.phase {
            case .idle:
              setupCard
              if !store.history.isEmpty {
                historySection
              }
            case .active, .onBreak:
              activeSessionCard
            case .ended:
              if let record = store.lastCompletedSession ?? store.history.first {
                summaryCard(for: record, isHistoryDetail: false)
              } else {
                setupCard
              }
            }
          }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .modifier(FlowPageClip())
    .onAppear {
      store.start()
    }
  }

  // MARK: - Background & Header

  @ViewBuilder
  private var background: some View {
    let picture = FlowWaitlistBackgroundView()
      .blur(radius: 10, opaque: true)
      .overlay(palette.veil)
    if DayflowDesignStore.isGlass {
      // Runs on under the toolbar and the sidebar.
      picture.ignoresSafeArea()
    } else {
      picture
    }
  }

  private var header: some View {
    VStack(spacing: 6) {
      // In the glass look the name is in the toolbar.
      if !DayflowDesignStore.isGlass {
        Text("Flow")
          .font(.custom("InstrumentSerif-Regular", size: 58))
          .tracking(-0.6)
          .foregroundStyle(
            LinearGradient(
              stops: [
                .init(color: Color(hex: "FFC49F"), location: 0.2),
                .init(color: Color.white.opacity(0.85), location: 1),
              ],
              startPoint: .top,
              endPoint: .bottom
            )
          )
      }

      HStack(spacing: 8) {
        statusBadge
        providerBadge
      }
    }
  }

  private var statusBadge: some View {
    let info: (label: String, color: Color) = {
      switch mirror.snapshot.phase {
      case .active:
        return mirror.isDistracted
          ? (String(localized: "Distracted"), palette.coralInk)
          : (String(localized: "Focused"), palette.mintInk)
      case .onBreak:
        return (String(localized: "Break"), palette.skyInk)
      case .ended:
        return (String(localized: "Finished"), palette.peachInk)
      case .idle:
        return (String(localized: "Local · Ready"), palette.mintInk)
      }
    }()

    return HStack(spacing: 6) {
      Circle()
        .fill(info.color)
        .frame(width: 7, height: 7)
      Text(info.label)
        .font(.custom("Figtree", size: 12).weight(.medium))
        .foregroundColor(palette.ink(0.92))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(Capsule().fill(palette.well(0.28)))
    .overlay(Capsule().stroke(palette.line(0.18), lineWidth: 0.75))
  }

  private var providerBadge: some View {
    HStack(spacing: 6) {
      Image(systemName: "sparkles")
        .font(.system(size: 10, weight: .semibold))
        .foregroundColor(palette.peachInk)
      Text(FlowDistractionAgent.activeModelSummary)
        .font(.custom("Figtree", size: 12).weight(.medium))
        .foregroundColor(palette.ink(0.9))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(Capsule().fill(palette.well(0.28)))
    .overlay(Capsule().stroke(palette.line(0.18), lineWidth: 0.75))
  }

  // MARK: - Setup Card (Idle)

  private var setupCard: some View {
    VStack(alignment: .leading, spacing: 22) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Plan your focus session")
          .font(.custom("InstrumentSerif-Regular", size: 28))
          .foregroundColor(palette.ink)
        Text(
          "Decide what you want to work on. During the session, Flow checks your screen and gives you a friendly reminder when you drift off."
        )
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(palette.ink(0.82))
        .fixedSize(horizontal: false, vertical: true)
      }

      goalsSection(isActiveSession: false)

      FlowSuggestionsView(flow: store, tasks: tasks, plan: plan)

      durationSection

      alertStyleSection

      optionsDisclosure

      if DayflowDesignStore.isGlass {
        GlassFlowStartRow(start: { store.startSession() }, preview: showPreview)
      } else {
        classicStartRow
      }
    }
    .padding(26)
    .background(glassCardBackground)
  }

  private var classicStartRow: some View {
    HStack(spacing: 12) {
      Button {
        store.startSession()
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "play.fill")
            .font(.system(size: 12, weight: .semibold))
          Text("Start Flow session")
            .font(.custom("Figtree", size: 14).weight(.semibold))
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(Capsule().fill(palette.peach))
        .overlay(Capsule().stroke(Color(hex: "F4C8B1"), lineWidth: 0.75))
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()

      Button(action: showPreview) {
        HStack(spacing: 6) {
          Image(systemName: "eye")
            .font(.system(size: 12))
          Text("Test overlay")
            .font(.custom("Figtree", size: 13).weight(.medium))
        }
        .foregroundColor(palette.ink(0.9))
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(Capsule().fill(palette.raised(0.12)))
        .overlay(Capsule().stroke(palette.line(0.22), lineWidth: 0.75))
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
  }

  private func showPreview() {
    if store.alertStyle == .relentless {
      FlowStrictWall.shared.raise(
        message: FlowSessionMirror.wallFallback, goal: store.openTasks.first?.title,
        app: nil, isPreview: true)
    } else {
      mirror.debugNudge(variant: settings.nudgeVariant, escalated: false)
    }
  }

  private func goalsSection(isActiveSession: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(
          isActiveSession
            ? String(localized: "Current goals") : String(localized: "Goals for this session")
        )
        .font(.custom("Figtree", size: 13).weight(.semibold))
        .foregroundColor(palette.ink(0.9))
        Spacer()
        if store.tasks.contains(where: \.isCompleted) {
          Button("Remove completed") {
            store.clearCompletedTasks()
          }
          .buttonStyle(.plain)
          .font(.custom("Figtree", size: 12))
          .foregroundColor(palette.ink(0.65))
          .pointingHandCursor()
        }
      }

      HStack(spacing: 8) {
        TextField(
          "What do you want to get done? (Press Enter to add)", text: $newGoalText,
          prompt: Text("What do you want to get done? (Press Enter to add)")
            .foregroundColor(palette.ink(0.55))
        )
        .textFieldStyle(.plain)
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(palette.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.well(0.24)))
        .overlay(
          RoundedRectangle(cornerRadius: 10).stroke(palette.line(0.18), lineWidth: 0.75)
        )
        .onSubmit {
          addGoal()
        }

        Button {
          addGoal()
        } label: {
          Image(systemName: "plus")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.peach.opacity(0.88)))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(newGoalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .opacity(
          !newGoalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? 1 : palette.isDark ? 0.45 : 0.7
        )
        .pointingHandCursor()
      }

      if store.tasks.isEmpty {
        Text(
          "Optional. Without goals, Flow decides on its own what is focused work and what is a distraction."
        )
        .font(.custom("Figtree", size: 12))
        .foregroundColor(palette.ink(0.58))
      } else {
        VStack(spacing: 6) {
          ForEach(store.tasks) { task in
            HStack(spacing: 10) {
              Button {
                store.toggleTask(task.id)
              } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                  .font(.system(size: 15))
                  .foregroundColor(task.isCompleted ? palette.mintInk : palette.ink(0.55))
              }
              .buttonStyle(.plain)
              .pointingHandCursor()

              Text(task.title)
                .font(.custom("Figtree", size: 13.5))
                .foregroundColor(task.isCompleted ? palette.ink(0.5) : palette.ink)
                .strikethrough(task.isCompleted)
                .frame(maxWidth: .infinity, alignment: .leading)

              if task.linkedTaskID != nil {
                Image(systemName: "checklist")
                  .font(.system(size: 11, weight: .medium))
                  .foregroundColor(palette.ink(0.5))
                  .help(String(localized: "From your tasks. Checking it off finishes the task."))
              }

              if task.completedByFlow {
                Text("noticed by Flow")
                  .font(.custom("Figtree", size: 10.5).weight(.medium))
                  .foregroundColor(palette.mintInk)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 2)
                  .background(Capsule().fill(palette.mintInk.opacity(0.15)))
              }

              Button {
                store.removeTask(task.id)
              } label: {
                Image(systemName: "xmark")
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundColor(palette.ink(0.45))
                  .frame(width: 22, height: 22)
              }
              .buttonStyle(.plain)
              .pointingHandCursor()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9).fill(palette.goalRow))
          }
        }
        if !isActiveSession, store.sharesTimeAmongGoals {
          Text("With several goals, the time isn't recorded for single tasks.")
            .font(.custom("Figtree", size: 12))
            .foregroundColor(palette.ink(0.58))
        }
      }
    }
  }

  private var durationSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Duration")
        .font(.custom("Figtree", size: 13).weight(.semibold))
        .foregroundColor(palette.ink(0.9))

      if DayflowDesignStore.isGlass {
        GlassFlowChoice(
          title: String(localized: "Duration"),
          options: Self.durationPresets.map { ($0, String(localized: "\($0) min")) }
            + [(0, String(localized: "Open-ended"))],
          selection: Binding(
            get: { store.alwaysOn ? 0 : store.durationMinutes },
            set: {
              store.alwaysOn = $0 == 0
              if $0 > 0 { store.durationMinutes = $0 }
            }))
      } else {
        HStack(spacing: 8) {
          ForEach(Self.durationPresets, id: \.self) { minutes in
            let selected = !store.alwaysOn && store.durationMinutes == minutes
            pillChoice(String(localized: "\(minutes) min"), selected: selected) {
              store.alwaysOn = false
              store.durationMinutes = minutes
            }
          }
          pillChoice(String(localized: "Open-ended"), selected: store.alwaysOn) {
            store.alwaysOn = true
          }
        }
      }
    }
  }

  private var alertStyleSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Reminder style")
        .font(.custom("Figtree", size: 13).weight(.semibold))
        .foregroundColor(palette.ink(0.9))

      LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: 2), spacing: 10) {
        alertStyleCard(
          style: .quiet,
          title: String(localized: "Quiet"),
          subtitle: String(localized: "No pop-ups, only a silent log."),
          icon: "moon.zzz"
        )
        alertStyleCard(
          style: .friendly,
          title: String(localized: "Friendly"),
          subtitle: String(localized: "Relaxed nudges with gaps in between."),
          icon: "face.smiling"
        )
        alertStyleCard(
          style: .feisty,
          title: String(localized: "Strict"),
          subtitle: String(localized: "Direct and persistent, every 2 minutes."),
          icon: "flame"
        )
        alertStyleCard(
          style: .relentless,
          title: String(localized: "Ultra strict"),
          subtitle: String(localized: "Covers the whole screen until you're back at work."),
          icon: "lock.shield"
        )
      }
    }
  }

  private func alertStyleCard(
    style: FlowAlertStyle, title: String, subtitle: String, icon: String
  ) -> some View {
    let selected = store.alertStyle == style
    return Button {
      store.alertStyle = style
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
          Image(systemName: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(selected ? palette.peachInk : palette.ink(0.75))
          Text(title)
            .font(.custom("Figtree", size: 13).weight(.semibold))
            .foregroundColor(palette.ink)
        }
        Text(subtitle)
          .font(.custom("Figtree", size: 11.5))
          .foregroundColor(palette.ink(0.72))
          .fixedSize(horizontal: false, vertical: true)
          .multilineTextAlignment(.leading)
      }
      .padding(12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(
        RoundedRectangle(cornerRadius: 12)
          .fill(selected ? palette.peach.opacity(0.22) : palette.well(0.18))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12)
          .stroke(selected ? palette.peach : palette.line(0.15), lineWidth: selected ? 1.2 : 0.75)
      )
      .contentShape(RoundedRectangle(cornerRadius: 12))
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
  }

  private var optionsDisclosure: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button {
        withAnimation(.easeInOut(duration: 0.18)) { showOptions.toggle() }
      } label: {
        HStack(spacing: 6) {
          Image(systemName: showOptions ? "chevron.down" : "chevron.right")
            .font(.system(size: 10, weight: .semibold))
          Text("More options (overlay position and check interval)")
            .font(.custom("Figtree", size: 12.5).weight(.medium))
        }
        .foregroundColor(palette.ink(0.75))
      }
      .buttonStyle(.plain)
      .pointingHandCursor()

      if showOptions {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 8) {
            Text("Position:")
              .font(.custom("Figtree", size: 12))
              .foregroundColor(palette.ink(0.75))
              .frame(width: 72, alignment: .leading)
            if DayflowDesignStore.isGlass {
              GlassFlowChoice(
                title: String(localized: "Position:"),
                options: FlowNudgeVariant.allCases.map { ($0, $0.title) },
                selection: $settings.nudgeVariant)
            } else {
              ForEach(FlowNudgeVariant.allCases, id: \.self) { variant in
                pillChoice(variant.title, selected: settings.nudgeVariant == variant) {
                  settings.nudgeVariant = variant
                }
              }
            }
          }

          HStack(spacing: 8) {
            Text("Interval:")
              .font(.custom("Figtree", size: 12))
              .foregroundColor(palette.ink(0.75))
              .frame(width: 72, alignment: .leading)
            if DayflowDesignStore.isGlass {
              GlassFlowChoice(
                title: String(localized: "Interval:"),
                options: Self.tickPresets.map { ($0, "\(Int($0))s") },
                selection: $settings.tickSeconds)
            } else {
              ForEach(Self.tickPresets, id: \.self) { seconds in
                pillChoice("\(Int(seconds))s", selected: Int(settings.tickSeconds) == Int(seconds))
                {
                  settings.tickSeconds = seconds
                }
              }
            }
          }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 11).fill(palette.well(0.18)))
      }
    }
  }

  // MARK: - Active / On Break Card

  private var activeSessionCard: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let now = context.date
      let metrics = store.currentMetrics(at: now)
      let focusPct: Int = {
        let total = metrics.focusedSeconds + metrics.distractedSeconds
        guard total > 0 else { return 100 }
        return Int((Double(metrics.focusedSeconds) / Double(total) * 100).rounded())
      }()

      VStack(alignment: .leading, spacing: 20) {
        // Timer Hero
        VStack(spacing: 6) {
          Text(timerHeading)
            .font(.custom("Figtree", size: 13).weight(.medium))
            .foregroundColor(palette.ink(0.75))

          Text(clockText(at: now))
            .font(.system(size: 56, weight: .light, design: .rounded).monospacedDigit())
            .foregroundColor(palette.ink)

          Text(agentStatusSubtitle)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(palette.ink(0.72))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)

        // Live metrics strip
        HStack(spacing: 10) {
          metricPill(
            title: String(localized: "Focus rate"), value: "\(focusPct)%", accent: palette.mintInk)
          metricPill(
            title: String(localized: "Focused"), value: Self.formatDuration(metrics.focusedSeconds),
            accent: palette.ink)
          metricPill(
            title: String(localized: "Distractions"),
            value:
              metrics.distractionCount == 0
              ? "0"
              : "\(metrics.distractionCount) · \(Self.formatDuration(metrics.distractedSeconds))",
            accent: metrics.distractionCount > 0 ? palette.coralInk : palette.ink(0.85)
          )
        }

        // Session Controls
        if DayflowDesignStore.isGlass {
          GlassFlowControls(
            isOnBreak: mirror.snapshot.phase == .onBreak,
            resume: { store.resumeFromBreak() },
            startBreak: { store.startBreak(minutes: $0) },
            check: { agent.tickNow() },
            end: { store.endSession() })
        } else {
          classicSessionControls
        }

        Divider().overlay(palette.line(0.14))

        goalsSection(isActiveSession: true)

        if !timeline.entries.isEmpty {
          Divider().overlay(palette.line(0.14))
          timelineSection(entries: timeline.entries, title: String(localized: "Live activity"))
        }

        Divider().overlay(palette.line(0.14))

        // Collapsible Agent Transcript & Quick Simulation
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Button {
              withAnimation(.easeInOut(duration: 0.18)) { showAgentLog.toggle() }
            } label: {
              HStack(spacing: 6) {
                Image(systemName: showAgentLog ? "chevron.down" : "chevron.right")
                  .font(.system(size: 10, weight: .semibold))
                Text("Agent log (\(agent.transcript.count))")
                  .font(.custom("Figtree", size: 12.5).weight(.medium))
              }
              .foregroundColor(palette.ink(0.8))
            }
            .buttonStyle(.plain)
            .pointingHandCursor()

            Spacer()

            if mirror.snapshot.phase == .active {
              Button("Test distraction") {
                mirror.simulateDistraction()
              }
              .buttonStyle(.plain)
              .font(.custom("Figtree", size: 11.5))
              .foregroundColor(palette.ink(0.65))
              .pointingHandCursor()
            }
          }

          if showAgentLog {
            if agent.transcript.isEmpty {
              Text("No checks logged yet. The first screenshot comes shortly.")
                .font(.custom("Figtree", size: 12))
                .foregroundColor(palette.ink(0.6))
            } else {
              VStack(alignment: .leading, spacing: 6) {
                ForEach(agent.transcript.suffix(12).reversed()) { entry in
                  HStack(alignment: .top, spacing: 8) {
                    Text(FlowSessionTimeline.clock(entry.date))
                      .font(.system(size: 11, design: .monospaced))
                      .foregroundColor(palette.ink(0.5))
                    Text(entry.text)
                      .font(.system(size: 11.5, design: .monospaced))
                      .foregroundColor(palette.ink(0.86))
                      .textSelection(.enabled)
                      .frame(maxWidth: .infinity, alignment: .leading)
                  }
                }
              }
              .padding(10)
              .background(RoundedRectangle(cornerRadius: 10).fill(palette.well(0.28)))
            }
          }
        }
      }
      .padding(26)
      .background(glassCardBackground)
    }
  }

  private var classicSessionControls: some View {
    HStack(spacing: 10) {
      if mirror.snapshot.phase == .onBreak {
        Button {
          store.resumeFromBreak()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "play.fill")
              .font(.system(size: 12))
            Text("Back to work")
              .font(.custom("Figtree", size: 13.5).weight(.semibold))
          }
          .foregroundColor(.white)
          .frame(maxWidth: .infinity)
          .frame(height: 40)
          .background(Capsule().fill(palette.peach))
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
      } else {
        DayflowMenu {
          [
            DayflowMenuItem(title: String(localized: "5-minute break")) {
              store.startBreak(minutes: 5)
            },
            DayflowMenuItem(title: String(localized: "10-minute break")) {
              store.startBreak(minutes: 10)
            },
            DayflowMenuItem(title: String(localized: "15-minute break")) {
              store.startBreak(minutes: 15)
            },
          ]
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "cup.and.saucer.fill")
              .font(.system(size: 12))
            Text("Break")
              .font(.custom("Figtree", size: 13.5).weight(.medium))
          }
          .foregroundColor(palette.ink)
          .frame(maxWidth: .infinity)
          .frame(height: 40)
          .background(Capsule().fill(palette.raised(0.14)))
          .overlay(Capsule().stroke(palette.line(0.22), lineWidth: 0.75))
        }

        Button {
          agent.tickNow()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "camera.viewfinder")
              .font(.system(size: 12))
            Text("Check now")
              .font(.custom("Figtree", size: 13.5).weight(.medium))
          }
          .foregroundColor(palette.ink)
          .padding(.horizontal, 16)
          .frame(height: 40)
          .background(Capsule().fill(palette.raised(0.14)))
          .overlay(Capsule().stroke(palette.line(0.22), lineWidth: 0.75))
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
      }

      Button {
        store.endSession()
      } label: {
        HStack(spacing: 6) {
          Image(systemName: "stop.fill")
            .font(.system(size: 11))
          Text("End session")
            .font(.custom("Figtree", size: 13.5).weight(.semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 18)
        .frame(height: 40)
        .background(Capsule().fill(palette.coral.opacity(0.82)))
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
  }

  private var timerHeading: String {
    if mirror.snapshot.phase == .onBreak {
      return String(localized: "On a break")
    }
    return mirror.snapshot.alwaysOn
      ? String(localized: "Focus time so far") : String(localized: "Time left")
  }

  private var agentStatusSubtitle: String {
    if let last = agent.lastTickAt {
      let secondsAgo = max(0, Int(Date().timeIntervalSince(last)))
      return String(localized: "\(agent.statusLine) · Last check \(secondsAgo)s ago")
    }
    return agent.statusLine
  }

  private func clockText(at now: Date) -> String {
    let nowTs = Int(now.timeIntervalSince1970)
    if mirror.snapshot.phase == .onBreak, let breakEndsAt = mirror.snapshot.breakEndsAt {
      return Self.formatClock(max(0, breakEndsAt - nowTs))
    }
    if let endsAt = mirror.snapshot.sessionEndsAt, !mirror.snapshot.alwaysOn {
      return Self.formatClock(max(0, endsAt - nowTs))
    }
    let startedAt = mirror.snapshot.sessionStartedAt ?? nowTs
    return Self.formatClock(max(0, nowTs - startedAt))
  }

  // MARK: - Summary Card (Ended or History Detail)

  private func summaryCard(for record: LocalFlowSessionRecord, isHistoryDetail: Bool) -> some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(
            isHistoryDetail
              ? String(localized: "Session review") : String(localized: "Session finished")
          )
          .font(.custom("InstrumentSerif-Regular", size: 28))
          .foregroundColor(palette.ink)
          Text(Self.formatSessionRange(start: record.startedAt, end: record.endedAt))
            .font(.custom("Figtree", size: 13))
            .foregroundColor(palette.ink(0.75))
        }
        Spacer()
        if isHistoryDetail, DayflowDesignStore.isGlass {
          Button("Back") { inspectedSession = nil }.buttonStyle(GlassContentButtonStyle())
        } else if isHistoryDetail {
          Button {
            inspectedSession = nil
          } label: {
            Text("Back")
              .font(.custom("Figtree", size: 13).weight(.medium))
              .foregroundColor(palette.ink)
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
              .background(Capsule().fill(palette.raised(0.14)))
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
        }
      }

      HStack(spacing: 10) {
        metricPill(
          title: String(localized: "Focus rate"), value: "\(record.focusPercentage)%",
          accent: palette.mintInk)
        metricPill(
          title: String(localized: "Focused"), value: Self.formatDuration(record.focusedSeconds),
          accent: palette.ink)
        metricPill(
          title: String(localized: "Distractions"),
          value:
            record.distractionCount == 0
            ? "0"
            : "\(record.distractionCount) · \(Self.formatDuration(record.distractedSeconds))",
          accent: record.distractionCount > 0 ? palette.coralInk : palette.ink
        )
        if record.breakSeconds > 0 {
          metricPill(
            title: String(localized: "Breaks"), value: Self.formatDuration(record.breakSeconds),
            accent: palette.skyInk)
        }
      }

      if let watchProblem = record.watchProblem {
        HStack(spacing: 8) {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundColor(palette.peachInk)
          Text(watchProblem)
            .font(.custom("Figtree", size: 12.5))
            .foregroundColor(palette.ink(0.9))
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.peach.opacity(0.18)))
      }

      if !record.completedGoals.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          Text("Completed goals")
            .font(.custom("Figtree", size: 13).weight(.semibold))
            .foregroundColor(palette.ink(0.9))
          VStack(spacing: 6) {
            ForEach(record.completedGoals, id: \.self) { title in
              HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                  .foregroundColor(palette.mintInk)
                Text(title)
                  .font(.custom("Figtree", size: 13))
                  .foregroundColor(palette.ink)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
              .padding(.horizontal, 11)
              .padding(.vertical, 7)
              .background(RoundedRectangle(cornerRadius: 9).fill(palette.mintInk.opacity(0.12)))
            }
          }
        }
      }

      if !record.entries.isEmpty {
        Divider().overlay(palette.line(0.14))
        timelineSection(entries: record.entries, title: String(localized: "Session timeline"))
      } else {
        Text(
          "This session has no timeline entries yet. Sessions under about a minute don't get one."
        )
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(palette.ink(0.65))
      }

      if !isHistoryDetail, DayflowDesignStore.isGlass {
        Button {
          store.resetToIdle()
        } label: {
          Text("Plan a new session").frame(maxWidth: .infinity)
        }
        .buttonStyle(GlassContentButtonStyle(isPrimary: true))
      } else if !isHistoryDetail {
        Button {
          store.resetToIdle()
        } label: {
          Text("Plan a new session")
            .font(.custom("Figtree", size: 14).weight(.semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(Capsule().fill(palette.peach))
            .overlay(Capsule().stroke(Color(hex: "F4C8B1"), lineWidth: 0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
      }
    }
    .padding(26)
    .background(glassCardBackground)
  }

  // MARK: - Timeline Rows & History Section

  private func timelineSection(entries: [FlowSessionTimeline.Entry], title: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .font(.custom("Figtree", size: 13).weight(.semibold))
        .foregroundColor(palette.ink(0.9))

      VStack(spacing: 8) {
        ForEach(entries) { entry in
          HStack(spacing: 10) {
            entryIcon(for: entry)

            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(entry.title)
                  .font(.custom("Figtree", size: 13).weight(.medium))
                  .foregroundColor(palette.ink)
                  .lineLimit(1)

                if let category = entry.category {
                  Text(category)
                    .font(.custom("Figtree", size: 10.5).weight(.medium))
                    .foregroundColor(palette.ink(0.8))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(palette.raised(0.12)))
                }
              }

              if let done = entry.completedTasks, !done.isEmpty {
                Text("Done: \(done.joined(separator: ", "))")
                  .font(.custom("Figtree", size: 11))
                  .foregroundColor(palette.mintInk)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
              Text(
                "\(FlowSessionTimeline.clock(entry.startedAt))–\(FlowSessionTimeline.clock(entry.endedAt))"
              )
              .font(.system(size: 11, design: .monospaced))
              .foregroundColor(palette.ink(0.75))
              Text(
                Self.formatDuration(max(1, Int(entry.endedAt.timeIntervalSince(entry.startedAt))))
              )
              .font(.custom("Figtree", size: 11))
              .foregroundColor(palette.ink(0.55))
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 9)
          .background(RoundedRectangle(cornerRadius: 10).fill(palette.well(0.2)))
        }
      }
    }
  }

  @ViewBuilder
  private func entryIcon(for entry: FlowSessionTimeline.Entry) -> some View {
    if let dataURL = entry.iconURL, let image = Self.image(fromDataURL: dataURL) {
      Image(nsImage: image)
        .resizable()
        .interpolation(.high)
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    } else {
      let color: Color = {
        switch entry.kind {
        case .focused: return palette.mintInk
        case .distracted: return palette.coralInk
        case .break: return palette.skyInk
        }
      }()
      Circle()
        .fill(color)
        .frame(width: 10, height: 10)
        .frame(width: 22, height: 22)
    }
  }

  private var historySection: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Recent sessions")
        .font(.custom("Figtree", size: 13).weight(.semibold))
        .foregroundColor(palette.ink(0.88))

      VStack(spacing: 8) {
        ForEach(store.history.prefix(6)) { record in
          Button {
            inspectedSession = record
          } label: {
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 2) {
                Text(Self.formatSessionRange(start: record.startedAt, end: record.endedAt))
                  .font(.custom("Figtree", size: 13).weight(.medium))
                  .foregroundColor(palette.ink)
                Text(
                  record.goals.isEmpty
                    ? String(localized: "Open-ended focus session")
                    : record.goals.prefix(2).joined(separator: " · ")
                )
                .font(.custom("Figtree", size: 11.5))
                .foregroundColor(palette.ink(0.65))
                .lineLimit(1)
              }
              .frame(maxWidth: .infinity, alignment: .leading)

              Text("\(record.focusPercentage)% focus")
                .font(.custom("Figtree", size: 12).weight(.semibold))
                .foregroundColor(record.focusPercentage >= 80 ? palette.mintInk : palette.peachInk)

              Text(Self.formatDuration(record.focusedSeconds))
                .font(.custom("Figtree", size: 12))
                .foregroundColor(palette.ink(0.75))

              Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.ink(0.45))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 11).fill(palette.well(0.2)))
            .contentShape(RoundedRectangle(cornerRadius: 11))
          }
          .buttonStyle(.plain)
          .pointingHandCursor()
        }
      }
    }
    .padding(22)
    .background(glassCardBackground)
  }

  // MARK: - Shared UI Helpers

  private func addGoal() {
    let text = newGoalText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    store.addTask(text)
    newGoalText = ""
  }

  private func pillChoice(_ title: String, selected: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Text(title)
        .font(.custom("Figtree", size: 12.5).weight(selected ? .semibold : .medium))
        .foregroundColor(selected ? .white : palette.ink)
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(
          Capsule().fill(selected ? palette.peach.opacity(0.9) : palette.raised(0.1))
        )
        .overlay(
          Capsule().stroke(
            selected ? Color(hex: "F4C8B1") : palette.line(0.18), lineWidth: 0.75)
        )
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .pointingHandCursor()
  }

  private func metricPill(title: String, value: String, accent: Color) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.custom("Figtree", size: 11))
        .foregroundColor(palette.ink(0.65))
      Text(value)
        .font(.custom("Figtree", size: 16).weight(.semibold))
        .foregroundColor(accent)
        .lineLimit(1)
    }
    .padding(.horizontal, 13)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 11).fill(palette.well(0.22)))
  }

  private var glassCardBackground: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return
      shape
      .fill(palette.cardTint)
      .background(.ultraThinMaterial, in: shape)
      .environment(\.colorScheme, palette.isDark ? .dark : .light)
      .overlay(
        shape
          .stroke(palette.isDark ? Color.white.opacity(0.2) : .white.opacity(0.7), lineWidth: 1)
      )
  }

  // MARK: - Formatting

  private static func formatClock(_ totalSeconds: Int) -> String {
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%02d:%02d", minutes, seconds)
  }

  private static func formatDuration(_ totalSeconds: Int) -> String {
    let minutes = totalSeconds / 60
    if minutes < 1 { return "\(max(0, totalSeconds))s" }
    if minutes >= 60 {
      let h = minutes / 60
      let m = minutes % 60
      return m > 0 ? "\(h)h \(m)m" : "\(h)h"
    }
    return "\(minutes)m"
  }

  private static func formatSessionRange(start: Date, end: Date) -> String {
    let dayFormatter = DateFormatter()
    dayFormatter.dateStyle = .medium
    dayFormatter.timeStyle = .none
    return
      "\(dayFormatter.string(from: start)) · \(FlowSessionTimeline.clock(start))–\(FlowSessionTimeline.clock(end))"
  }

  private static func image(fromDataURL url: String) -> NSImage? {
    guard let comma = url.firstIndex(of: ",") else { return nil }
    let base64 = String(url[url.index(after: comma)...])
    guard let data = Data(base64Encoded: base64) else { return nil }
    return NSImage(data: data)
  }
}

/// The classic page is a framed panel; in the glass look the picture reaches the window's edge.
private struct FlowPageClip: ViewModifier {
  func body(content: Content) -> some View {
    if DayflowDesignStore.isGlass { content } else { content.clipped() }
  }
}
