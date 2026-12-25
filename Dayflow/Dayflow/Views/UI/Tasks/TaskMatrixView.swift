//
//  TaskMatrixView.swift
//  Dayflow
//
//  The Eisenhower matrix. Only one question is left to the user, whether a task matters; what
//  is urgent mostly follows from the due dates.
//

import SwiftUI

struct TaskMatrixView: View {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject private var store: SmartTaskStore
  @ObservedObject private var plan: PlanStore
  let actions: TaskActions

  init(actions: TaskActions) {
    self.actions = actions
    store = actions.store
    plan = actions.plan
  }

  var body: some View {
    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
      GridRow {
        cell(.doNow)
        cell(.schedule)
      }
      GridRow {
        cell(.handOff)
        cell(.letGo)
      }
    }
  }

  private func cell(_ quadrant: TaskQuadrant) -> some View {
    MatrixCell(
      quadrant: quadrant, tasks: actions.shown(store.open(in: quadrant)), actions: actions)
  }
}

private struct MatrixCell: View {
  @Environment(\.dayflowTheme) private var theme
  let quadrant: TaskQuadrant
  let tasks: [SmartTask]
  let actions: TaskActions
  @State private var isTargeted = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(quadrant.title).foregroundColor(theme.textPrimary)
          Text("\(tasks.count)").foregroundColor(theme.textMuted).monospacedDigit()
        }
        .font(.custom("Figtree", size: 14).weight(.semibold))
        Text(quadrant.subtitle)
          .font(.custom("Figtree", size: 12))
          .foregroundColor(theme.textSecondary)
      }
      .lineLimit(1)
      .padding(.horizontal, 4)
      ScrollView(showsIndicators: false) {
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 200), spacing: 8, alignment: .top)], spacing: 8
        ) {
          ForEach(tasks) { task in
            TaskCard(
              task: task, actions: actions, showsStage: true, showsHelp: quadrant == .handOff)
          }
        }
        .padding(.bottom, 8)
      }
      .frame(maxHeight: .infinity)
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(
      shape.fill(
        quadrant == .doNow ? theme.accent.opacity(0.1) : theme.segmentTrackFill.opacity(0.5))
    )
    .overlay(
      shape.strokeBorder(
        isTargeted ? theme.accent : theme.cardBorder.opacity(0.35), lineWidth: isTargeted ? 2 : 1)
    )
    .contentShape(shape)
    .taskDropTarget(isTargeted: $isTargeted) { actions.move($0, to: quadrant) }
  }
}
