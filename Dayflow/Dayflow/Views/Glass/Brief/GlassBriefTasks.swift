//
//  GlassBriefTasks.swift
//  Dayflow
//
//  The tasks of a brief that an agent could do: hand them over, see how far they are, or put
//  them aside. On older days they only show what became of them.
//

import AppKit
import SwiftUI

struct GlassBriefTasks: View {
  let brief: DailyBrief
  let isToday: Bool
  @ObservedObject private var store = DailyBriefStore.shared
  @State private var openTitle: String?

  /// What is put aside goes to the end.
  private var items: [DailyBriefDocketItem] {
    let all = brief.content.docket ?? []
    let isDismissed = { brief.docketStatus(for: $0) == .dismissed }
    return all.filter { !isDismissed($0.title) } + all.filter { isDismissed($0.title) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      GlassBriefHeading(
        title: isToday
          ? String(localized: "Take these off your plate")
          : String(localized: "Tasks for your agents")
      ) {
        if isToday { options }
      }
      VStack(spacing: 0) {
        ForEach(items, id: \.title) { item in
          if item.title != items.first?.title { Divider().padding(.leading, 40) }
          GlassBriefTaskRow(
            item: item, brief: brief, isToday: isToday, isOpen: openTitle == item.title
          ) {
            withAnimation(.smooth(duration: 0.25)) {
              openTitle = openTitle == item.title ? nil : item.title
            }
          }
        }
      }
      .modifier(GlassBriefCard())
    }
  }

  private var options: some View {
    HStack(spacing: 10) {
      if store.isRunning { ProgressView().controlSize(.small) }
      Menu {
        Picker("Hand over to", selection: $store.docketAgent) {
          ForEach(DailyBriefAgent.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        Picker("When handing over", selection: $store.docketHandoffMethod) {
          Text("Open the app and paste the prompt").tag(DailyBriefHandoff.Method.paste)
          Text("Run in the background").tag(DailyBriefHandoff.Method.run)
        }
        Divider()
        Button("Write the brief again", systemImage: "arrow.clockwise") { store.retry() }
          .disabled(store.isRunning)
      } label: {
        Label("Brief options", systemImage: "ellipsis.circle")
      }
      .labelStyle(.iconOnly)
      .menuStyle(.button)
      .buttonStyle(.borderless)
      .menuIndicator(.hidden)
      .fixedSize()
      .help("Brief options")
    }
  }
}

private struct GlassBriefTaskRow: View {
  let item: DailyBriefDocketItem
  let brief: DailyBrief
  let isToday: Bool
  let isOpen: Bool
  let toggle: () -> Void
  @ObservedObject private var store = DailyBriefStore.shared

  private var status: DailyBriefStore.DocketStatus { brief.docketStatus(for: item.title) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 12) {
        Button(action: toggle) { summary }
          .buttonStyle(.plain)
          .accessibilityHint(isOpen ? "Hide details" : "Show details")
        actions
      }
      .padding(.vertical, 12)
      .padding(.horizontal, 16)
      if isOpen {
        GlassBriefTaskDetails(item: item, brief: brief, isEditable: isToday && canHandOver)
          .padding(.leading, 40)
          .padding(.trailing, 16)
          .padding(.bottom, 16)
          .transition(.opacity)
      }
    }
    .opacity(status == .dismissed ? 0.6 : 1)
    .contextMenu { if isToday { menuItems } }
  }

  private var canHandOver: Bool {
    switch status {
    case .new, .dismissed, .failed: return true
    case .inProgress, .ready, .reviewed: return false
    }
  }

  private var summary: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Image(systemName: "chevron.right")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.tertiary)
        .rotationEffect(.degrees(isOpen ? 90 : 0))
        .frame(width: 12)
      VStack(alignment: .leading, spacing: 4) {
        Text(item.title)
          .font(.body.weight(.medium))
        if let detail = item.detail, !detail.isEmpty, status != .dismissed || isOpen {
          Text(detail)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(isOpen ? nil : 2)
        }
        if let due = item.due {
          Text("Due \(DailyBriefDates.dueText(due))")
            .font(.callout)
            .foregroundStyle(.tint)
        }
      }
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .contentShape(Rectangle())
  }

  // MARK: What to do with it

  private var actions: some View {
    HStack(spacing: 10) {
      switch status {
      case .new:
        if isToday { handOverButton("Hand over") }
      case .dismissed:
        if isToday {
          Button("Bring back") { withAnimation { store.undoDocketDismiss(item.title) } }
            .buttonStyle(.bordered)
        } else {
          state("Put aside", symbol: "archivebox", color: .secondary)
        }
      case .inProgress(let agent):
        state("With \(agent.displayName)", symbol: "hourglass", color: .orange)
        if isToday { openButton(agent) }
      case .ready(let agent):
        state("Done", symbol: "checkmark.circle.fill", color: .green)
        if isToday { openButton(agent) }
      case .reviewed(let agent):
        state("Looked at", symbol: "checkmark.circle", color: .secondary)
        if isToday { openButton(agent) }
      case .failed:
        state("Didn't finish", symbol: "exclamationmark.triangle.fill", color: .red)
        if isToday { handOverButton("Try again") }
      }
      if isToday {
        Menu {
          menuItems
        } label: {
          Label("More", systemImage: "ellipsis")
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .help("More")
      }
    }
    .buttonBorderShape(.capsule)
    .fixedSize()
  }

  private func state(_ title: LocalizedStringKey, symbol: String, color: Color) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol).foregroundStyle(color)
      Text(title).foregroundStyle(.secondary)
    }
    .font(.callout)
  }

  private func handOverButton(_ title: LocalizedStringKey) -> some View {
    Button(title) { store.handOffDocket(item) }
      .buttonStyle(.bordered)
      .help("Give this task to your agent")
  }

  @ViewBuilder
  private func openButton(_ agent: DailyBriefAgent) -> some View {
    Button("Open") { store.openDocketResult(item.title) }
      .buttonStyle(.bordered)
      .help(
        brief.handoff(for: item.title)?.outputFile == nil
          ? "Open in \(agent.displayName)" : "Open what \(agent.displayName) wrote")
  }

  @ViewBuilder
  private var menuItems: some View {
    Button("Copy prompt", systemImage: "doc.on.doc") {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(brief.docketPrompt(for: item), forType: .string)
    }
    Menu("Folder for the agent", systemImage: "folder") {
      GlassBriefFolderChoices(title: item.title)
    }
    Divider()
    switch status {
    case .dismissed:
      Button("Bring back", systemImage: "arrow.uturn.backward") {
        withAnimation { store.undoDocketDismiss(item.title) }
      }
    case .new, .failed:
      Button("Put aside", systemImage: "archivebox") {
        withAnimation { store.dismissDocket(item.title) }
      }
    case .inProgress, .ready, .reviewed:
      Button("Hand over again", systemImage: "arrow.clockwise") { store.handOffDocket(item) }
    }
  }
}

// MARK: - Details

/// What the task is based on, and the prompt, which can be changed before it is handed over.
private struct GlassBriefTaskDetails: View {
  let item: DailyBriefDocketItem
  let brief: DailyBrief
  let isEditable: Bool
  @ObservedObject private var store = DailyBriefStore.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(Array(DocketFeedback.entries(for: item).enumerated()), id: \.offset) { _, note in
        VStack(alignment: .leading, spacing: 2) {
          Text([note.name, note.source].compactMap { $0 }.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
          Text(note.text).font(.callout).textSelection(.enabled)
        }
      }
      if let people = item.people, !people.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(people, id: \.self) { person in
            Label {
              Text([person.name, person.note].compactMap { $0 }.joined(separator: " – "))
            } icon: {
              Image(systemName: "person")
            }
          }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
      }
      if let links = item.links, !links.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(links, id: \.self) { link in
            Button {
              if DailyBriefLinks.open(link.url) {
                store.recordFeedback(.docket, item.title, .opened)
              }
            } label: {
              Label(link.title, systemImage: "link").lineLimit(1)
            }
            .buttonStyle(.link)
            .disabled(link.url == nil)
          }
        }
        .font(.callout)
      }
      prompt
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var prompt: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 12) {
        Text("Prompt for the agent").font(.caption.weight(.semibold))
        Spacer(minLength: 0)
        if isEditable {
          Menu {
            GlassBriefFolderChoices(title: item.title)
          } label: {
            Label(folderName, systemImage: "folder")
          }
          .menuStyle(.button)
          .buttonStyle(.borderless)
          .font(.caption)
          .fixedSize()
          .help("The folder the agent should work in")
        }
      }
      .foregroundStyle(.secondary)
      Group {
        if isEditable {
          TextEditor(text: text)
            .scrollContentBackground(.hidden)
            .frame(height: 170)
            .padding(.vertical, 8)
            .padding(.horizontal, 5)
        } else {
          ScrollView {
            Text(brief.docketPrompt(for: item))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(10)
          }
          .frame(maxHeight: 186)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .font(.callout)
      .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
  }

  private var folderName: String {
    store.docketFolder(for: item.title).map { URL(fileURLWithPath: $0).lastPathComponent }
      ?? String(localized: "No folder")
  }

  private var text: Binding<String> {
    Binding(
      get: { store.docketPrompt(for: item) }, set: { store.setDocketPrompt($0, for: item) })
  }
}

private struct GlassBriefFolderChoices: View {
  let title: String
  @ObservedObject private var store = DailyBriefStore.shared

  var body: some View {
    Picker("Folder for the agent", selection: folder) {
      Text("No folder").tag(String?.none)
      ForEach(folders, id: \.self) { path in
        Text(URL(fileURLWithPath: path).lastPathComponent).tag(String?.some(path))
      }
    }
    .pickerStyle(.inline)
    .labelsHidden()
    Divider()
    Button("Choose folder…", action: choose)
  }

  private var folder: Binding<String?> {
    Binding(
      get: { store.docketFolder(for: title) }, set: { store.setDocketFolder($0, for: title) })
  }

  private var folders: [String] {
    let recent = store.recentFolders
    guard let current = store.docketFolder(for: title), !recent.contains(current) else {
      return recent
    }
    return [current] + recent
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.message = String(localized: "Pick the folder the agent should work in.")
    if panel.runModal() == .OK, let url = panel.url { store.setDocketFolder(url.path, for: title) }
  }
}
