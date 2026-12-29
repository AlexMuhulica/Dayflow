//
//  GlassTasksToolbar.swift
//  Dayflow
//
//  The Tasks tab in the glass look: the views, the filter and the search are in the toolbar.
//

import SwiftUI

struct GlassTasksToolbar: ViewModifier {
  @Environment(\.dayflowTheme) private var theme
  @ObservedObject var store: SmartTaskStore
  @Binding var layout: TaskLayout
  @Binding var filter: TaskFilter
  /// Tasks that need an answer.
  let waiting: Int

  func body(content: Content) -> some View {
    if theme.isGlass {
      content
        .navigationSubtitle(waiting > 0 ? String(localized: "\(waiting) tasks to sort") : "")
        .toolbar {
          ToolbarItem(placement: .principal) { views }
          ToolbarItemGroup(placement: .primaryAction) {
            if !store.projects.isEmpty { projects }
            TaskAssistProviderMenu(store: store).labelStyle(.iconOnly)
          }
        }
        .searchable(text: $filter.text, placement: .toolbar)
    } else {
      content
    }
  }

  private var views: some View {
    Picker("View", selection: $layout) {
      ForEach(TaskLayout.allCases, id: \.self) { Text($0.title).tag($0) }
    }
    .pickerStyle(.segmented)
  }

  private var projects: some View {
    Menu {
      Picker("Project", selection: $filter.project) {
        Text("All projects").tag(String?.none)
        ForEach(store.projects, id: \.self) { Text($0).tag(Optional($0)) }
      }
      .pickerStyle(.inline)
    } label: {
      Label(
        "Project",
        systemImage: filter.project == nil
          ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
    }
    .menuIndicator(.hidden)
    .help(filter.project ?? String(localized: "All projects"))
  }
}
