//
//  GlassAgentInspector.swift
//  Dayflow
//
//  The numbers of the agents page: the chosen session, the day, its projects, tokens and code.
//

import Charts
import SwiftUI

struct GlassAgentInspector: View {
  @Environment(\.dayflowTheme) private var theme
  let day: AgentDay
  let session: AgentDay.Session?
  @ObservedObject var store: AgentDayStore
  let closeSession: () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let session {
          details(of: session)
          Divider()
        }
        overview
        Divider()
        projects
        if day.tokens > 0 {
          Divider()
          tokens
        }
        if day.linesAdded + day.linesRemoved > 0 {
          Divider()
          code
        }
      }
      .padding(18)
    }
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

  // MARK: Session

  private func details(of session: AgentDay.Session) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        Text(session.title ?? String(localized: "Session without a title"))
          .font(.title3.weight(.semibold))
          .lineLimit(4)
          .textSelection(.enabled)
        Spacer(minLength: 8)
        Button("Close", systemImage: "xmark", action: closeSession)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .help("Close")
      }
      row("Project", agentProjectTitle(session.project))
      row("Agent", day.providers.first { $0.id == session.provider }?.name ?? session.provider)
      row("Time", agentTimeRange(session))
      row("Duration", duration(session.duration))
      if session.waiting >= 60 { row("Waiting for you", duration(session.waiting)) }
      if let cost = session.cost { row("Cost", agentCost(cost)) }
      if session.isActive { row("Status", String(localized: "Still running")) }
    }
  }

  // MARK: Day

  private var overview: some View {
    VStack(alignment: .leading, spacing: 10) {
      header("Summary")
      row("Agents active", duration(day.duration))
      row("Waiting for you", duration(day.waiting))
      row("Sessions", day.sessions.count.formatted())
      row("Most at the same time", day.mostAtOnce.formatted())
    }
  }

  private var projects: some View {
    VStack(alignment: .leading, spacing: 14) {
      header("Projects")
      ForEach(day.projects) { project in
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 8) {
            GlassProjectColorButton(project: project.name, store: store)
            Text(agentProjectTitle(project.name)).lineLimit(1)
            Spacer(minLength: 8)
            Text(duration(project.duration)).monospacedDigit()
          }
          .font(.callout)
          GeometryReader { geo in
            Capsule()
              .fill(store.color(of: project.name))
              .frame(width: max(6, geo.size.width * share(project)))
          }
          .frame(height: 6)
          .background(.quaternary, in: Capsule())
          if project.tokens > 0 {
            HStack {
              Text("\(short(project.tokens)) tokens")
              Spacer(minLength: 8)
              Text(agentCost(project.cost))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private func share(_ project: AgentDay.Project) -> Double {
    day.duration > 0 ? project.duration / day.duration : 0
  }

  // MARK: Tokens

  private var tokens: some View {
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
      Text(costNote).font(.caption).foregroundStyle(.secondary)
    }
  }

  private var costNote: LocalizedStringKey {
    day.knowsAllPrices
      ? "What the tokens would cost through the API."
      : "What the tokens would cost through the API. The prices of some models are missing."
  }

  // MARK: Code

  private var code: some View {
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
          AxisValueLabel { if let hour = value.as(Double.self) { Text(agentClock(hour)) } }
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
