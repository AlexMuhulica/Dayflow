//
//  GlassAgentInspector.swift
//  Dayflow
//
//  Next to the sessions: the course of the chosen one, or the day with its projects, tokens and
//  code.
//

import Charts
import SwiftUI

struct GlassAgentInspector: View {
  @Environment(\.dayflowTheme) private var theme
  let sessions: [AgentSession]
  /// Tokens and code, if AgentPlayback has counted them.
  let day: AgentDay?
  let session: AgentSession?
  @ObservedObject var store: AgentDayStore
  @ObservedObject var host: AgentPlaybackHost
  let closeSession: () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let session {
          GlassAgentSessionDetails(session: session, close: closeSession)
        } else {
          overview
          Divider()
          projects
          if let day, day.tokens > 0 {
            Divider()
            tokens(day)
          } else if let problem {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
              header("Token usage")
              Text(problem).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
          }
          if let day, day.linesAdded + day.linesRemoved > 0 {
            Divider()
            code(day)
          }
        }
      }
      .padding(18)
    }
    .id(session?.id)
    .glassScrollEdge()
    .foregroundStyle(theme.textPrimary)
  }

  private func header(_ title: LocalizedStringKey) -> some View {
    Text(title).font(.title3.weight(.semibold))
  }

  private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).foregroundStyle(.secondary)
      Spacer(minLength: 12)
      Text(value).monospacedDigit().multilineTextAlignment(.trailing)
    }
    .font(.callout)
    .accessibilityElement(children: .combine)
  }

  // MARK: Day

  private var overview: some View {
    VStack(alignment: .leading, spacing: 10) {
      header("Summary")
      row("Sessions", sessions.count.formatted())
      row("Work of your agents", duration(sessions.reduce(0) { $0 + $1.worked }))
      row("Your messages", sessions.reduce(0) { $0 + $1.turns.count }.formatted())
    }
  }

  private var shares: [(name: String, worked: TimeInterval)] {
    Dictionary(grouping: sessions, by: \.project)
      .map { (name: $0.key, worked: $0.value.reduce(0) { $0 + $1.worked }) }
      .sorted { ($0.worked, $1.name) > ($1.worked, $0.name) }
  }

  private var projects: some View {
    let shares = shares
    let all = max(shares.reduce(0) { $0 + $1.worked }, 1)
    return VStack(alignment: .leading, spacing: 14) {
      header("Projects")
      ForEach(shares, id: \.name) { project in
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 8) {
            GlassProjectColorButton(project: project.name, store: store)
            Text(agentProjectTitle(project.name)).lineLimit(1)
            Spacer(minLength: 8)
            Text(duration(project.worked)).monospacedDigit()
          }
          .font(.callout)
          GeometryReader { geo in
            Capsule()
              .fill(store.color(of: project.name))
              .frame(width: max(6, geo.size.width * project.worked / all))
          }
          .frame(height: 6)
          .background(.quaternary, in: Capsule())
        }
      }
    }
  }

  // MARK: Tokens

  /// Why there are no numbers. The sessions don't need AgentPlayback.
  private var problem: String? {
    if store.isUnreadable {
      return String(localized: "AgentPlayback may have changed how it stores its data.")
    }
    return store.isToday ? host.error : nil
  }

  private func tokens(_ day: AgentDay) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      header("Token usage")
      HStack(alignment: .firstTextBaseline) {
        Text(short(day.tokens)).help(day.tokens.formatted())
        Spacer(minLength: 8)
        Text(agentCost(day.cost))
      }
      .font(.title2.weight(.semibold))
      .monospacedDigit()
      ForEach(day.providers) { provider in
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Text(provider.name)
            Spacer(minLength: 8)
            // With one provider these are the numbers right above.
            if day.providers.count > 1 {
              Text("\(short(provider.tokens)) · \(agentCost(provider.cost))").monospacedDigit()
            }
          }
          .font(.callout)
          Text(provider.models.formatted(.list(type: .and, width: .narrow)))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Text(costNote(day)).font(.caption).foregroundStyle(.secondary)
    }
  }

  private func costNote(_ day: AgentDay) -> LocalizedStringKey {
    day.knowsAllPrices
      ? "What the tokens would cost through the API."
      : "What the tokens would cost through the API. The prices of some models are missing."
  }

  // MARK: Code

  private func code(_ day: AgentDay) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        header("Code written")
        Spacer(minLength: 8)
        lines(day.linesAdded, day.linesRemoved)
      }
      Chart(day.code.filter { $0.added + $0.removed > 0 }) { step in
        BarMark(x: .value("Time", step.hour), y: .value("Lines", step.added), width: 4)
          .foregroundStyle(.green)
        BarMark(x: .value("Time", step.hour), y: .value("Lines", -step.removed), width: 4)
          .foregroundStyle(.red)
      }
      .chartXScale(domain: day.hours)
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
          AxisGridLine()
          AxisValueLabel { if let hour = value.as(Double.self) { Text(clock(hour)) } }
        }
      }
      .chartYAxis {
        AxisMarks(values: .automatic(desiredCount: 3)) { value in
          AxisGridLine()
          AxisValueLabel { if let lines = value.as(Int.self) { Text(abs(lines).formatted()) } }
        }
      }
      .frame(height: 120)
      ForEach(day.projects.filter { $0.linesAdded + $0.linesRemoved > 0 }) { project in
        HStack(spacing: 8) {
          Circle().fill(store.color(of: project.name)).frame(width: 8, height: 8)
          Text(agentProjectTitle(project.name)).lineLimit(1)
          Spacer(minLength: 8)
          lines(project.linesAdded, project.linesRemoved)
        }
        .font(.callout)
      }
    }
  }

  private func lines(_ added: Int, _ removed: Int) -> some View {
    HStack(spacing: 6) {
      Text(verbatim: "+\(added.formatted())").foregroundStyle(.green)
      Text(verbatim: "−\(removed.formatted())").foregroundStyle(.red)
    }
    .font(.callout)
    .monospacedDigit()
  }

  /// Hours after midnight count on, so 25 is one in the morning.
  private func clock(_ hour: Double) -> String {
    let start = Calendar.current.startOfDay(for: store.date)
    return start.addingTimeInterval(hour * 3600).formatted(date: .omitted, time: .shortened)
  }

  private func duration(_ time: TimeInterval) -> String {
    LocalizedDuration.string(time, style: .abbreviated)
  }

  private func short(_ number: Int) -> String {
    number.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
  }
}

/// The color of a project, which can be changed with a click.
private struct GlassProjectColorButton: View {
  let project: String
  @ObservedObject var store: AgentDayStore
  @State private var isChoosing = false

  var body: some View {
    Button {
      isChoosing = true
    } label: {
      Circle().fill(store.color(of: project)).frame(width: 10, height: 10)
        .padding(4)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .padding(-4)
    .pointingHandCursor()
    .help("Change color")
    .accessibilityLabel("Change color")
    .popover(isPresented: $isChoosing, arrowEdge: .bottom) {
      HStack(spacing: 8) {
        ForEach(AgentDayStore.colors.indices, id: \.self) { index in
          Button {
            store.setColor(index, of: project)
            isChoosing = false
          } label: {
            Circle().fill(AgentDayStore.colors[index]).frame(width: 20, height: 20)
              .overlay {
                if store.colorIndex(of: project) == index {
                  Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                }
              }
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Color \(index + 1)")
        }
      }
      .padding(12)
    }
  }
}
