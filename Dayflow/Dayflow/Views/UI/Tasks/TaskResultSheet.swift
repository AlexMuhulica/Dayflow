//
//  TaskResultSheet.swift
//  Dayflow
//
//  What Dayflow made for a task, in full: read it, change it, then send, hand over, or drop it.
//

import AppKit
import MarkdownUI
import SwiftUI

struct TaskResultSheet: View {
  @Environment(\.dayflowTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  let taskId: String
  @ObservedObject var assist = TaskAssistStore.shared
  @ObservedObject var tasks = SmartTaskStore.shared

  /// The user's version while the sheet is open.
  @State private var draft: TaskResult?
  @State private var instruction = ""
  @State private var isEditingText = false
  @AppStorage("taskHandoffTarget") private var targetRaw = ""
  @AppStorage("taskHandoffFolder") private var folder = ""

  private var stored: TaskResult? { assist.results[taskId] }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      header
      if let stored {
        switch stored.status {
        case .working, .sending: progress(stored)
        case .failed: failure(stored)
        case .ready, .sent, .handedOver:
          if let draft { content(draft, isReady: stored.status == .ready) }
        }
      }
    }
    .padding(24)
    .frame(width: 640, height: 640, alignment: .topLeading)
    .background(theme.panelSolid)
    .onAppear { draft = stored }
    // A finished run replaces the draft; the user's own typing doesn't change the store.
    .onChange(of: stored) { _, new in draft = new }
    .onDisappear { save() }
    .task { if stored?.kind == .email, stored?.status == .ready { await assist.loadMailSenders() } }
  }

  private func save() {
    if let draft { assist.saveEdits(draft) }
  }

  private var header: some View {
    HStack(alignment: .top, spacing: 12) {
      Text(tasks.tasks.first { $0.id == taskId }?.title ?? "")
        .font(.custom("InstrumentSerif-Regular", size: 26))
        .foregroundColor(theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      TaskIconButton(icon: "xmark", label: String(localized: "Close")) { dismiss() }
        .keyboardShortcut(.cancelAction)
    }
  }

  // MARK: - States

  private func progress(_ result: TaskResult) -> some View {
    VStack(spacing: 14) {
      Spacer()
      ProgressView()
      Text(
        result.status == .sending
          ? String(localized: "Sending…")
          : String(localized: "You can close this. Dayflow tells you when it's done.")
      )
      .font(.custom("Figtree", size: 13))
      .foregroundColor(theme.textSecondary)
      if result.status == .working {
        Button("Cancel") { assist.cancel(taskId) }.buttonStyle(DayflowPillButtonStyle())
      }
      Spacer()
    }
    .frame(maxWidth: .infinity)
  }

  private func failure(_ result: TaskResult) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(result.errorMessage ?? String(localized: "This didn't work."))
        .font(.custom("Figtree", size: 13.5))
        .foregroundColor(theme.textPrimary)
        .textSelection(.enabled)
      HStack {
        Button("Try again") { assist.start(result.kind, for: taskId) }
          .keyboardShortcut(.defaultAction)
          .buttonStyle(DayflowPillButtonStyle(isPrimary: true))
        Button("Remove") { assist.discard(taskId) }
          .buttonStyle(DayflowPillButtonStyle())
      }
      Spacer()
    }
  }

  @ViewBuilder
  private func content(_ result: TaskResult, isReady: Bool) -> some View {
    if !result.openPoints.isEmpty, isReady { openPoints(result.openPoints) }
    if result.kind == .email { emailFields.disabled(!isReady) }
    textArea(result, isReady: isReady)
    if !result.sources.isEmpty { sources(result.sources) }
    if let error = stored?.errorMessage {
      Text(error)
        .font(.custom("Figtree", size: 12.5))
        .foregroundColor(.red)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
    if isReady {
      changeField(result)
      Rectangle().fill(theme.inputBorder).frame(height: 1)
      if result.kind == .code { handoffOptions }
      actions(result)
    }
  }

  private func openPoints(_ points: [String]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Please check")
        .font(.custom("Figtree", size: 12.5).weight(.semibold))
        .foregroundColor(theme.textPrimary)
      ForEach(points, id: \.self) { point in
        Text("• \(point)")
          .font(.custom("Figtree", size: 12.5))
          .foregroundColor(theme.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  // MARK: - Email

  private func field(_ path: WritableKeyPath<TaskResult, String>) -> Binding<String> {
    Binding(get: { draft?[keyPath: path] ?? "" }, set: { draft?[keyPath: path] = $0 })
  }

  private var emailFields: some View {
    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
      GridRow {
        Text("From")
        DayflowDropdown(
          title: String(localized: "From"), icon: "person", selection: field(\.sender),
          options: [DayflowOption(value: "", title: String(localized: "Default account in Mail"))]
            + senderChoices.map { DayflowOption(value: $0, title: $0) })
      }
      GridRow {
        Text("Recipient")
        DayflowTextField(
          title: "Recipient", text: field(\.recipients),
          prompt: Text(verbatim: "name@example.com"))
      }
      GridRow {
        Text("Subject")
        DayflowTextField(title: "Subject", text: field(\.subject))
      }
    }
    .font(.custom("Figtree", size: 13))
    .foregroundColor(theme.textSecondary)
  }

  /// Mail's addresses plus the one already chosen, so the picker can always show it.
  private var senderChoices: [String] {
    let current = draft?.sender ?? ""
    return current.isEmpty || assist.mailSenders.contains(current)
      ? assist.mailSenders : [current] + assist.mailSenders
  }

  // MARK: - Text

  @ViewBuilder
  private func textArea(_ result: TaskResult, isReady: Bool) -> some View {
    let isPlain = result.kind == .email || result.kind == .code
    Group {
      if isReady && (isPlain || isEditingText) {
        TextEditor(text: field(\.body))
          .font(.custom("Figtree", size: 13.5))
          .scrollContentBackground(.hidden)
          .accessibilityLabel("Text")
      } else {
        ScrollView {
          Group {
            if isPlain {
              Text(result.body).font(.custom("Figtree", size: 13.5))
            } else {
              TaskNoteText(content: result.body)
            }
          }
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .foregroundColor(theme.textPrimary)
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.inputFill))
    .overlay(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(theme.inputBorder, lineWidth: 1))
  }

  private func sources(_ sources: [TaskResultSource]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Sources")
        .font(.custom("Figtree", size: 12.5).weight(.semibold))
        .foregroundColor(theme.textPrimary)
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(sources, id: \.self) { source in
            if let link = source.link {
              Link(destination: link) {
                Text("\(source.title) (\(link.host ?? ""))").lineLimit(1)
              }
              .help(source.url)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(maxHeight: 72)
      .fixedSize(horizontal: false, vertical: true)
      .font(.custom("Figtree", size: 12.5))
    }
  }

  // MARK: - Actions

  private func changeField(_ result: TaskResult) -> some View {
    HStack(spacing: 8) {
      DayflowTextField(
        title: "What should be different? For example: shorter", text: $instruction
      )
      .onSubmit(change)
      Button("Change", action: change)
        .buttonStyle(DayflowPillButtonStyle())
        .disabled(instruction.trimmingCharacters(in: .whitespaces).isEmpty)
    }
    .font(.custom("Figtree", size: 13))
  }

  private func change() {
    guard let draft, !instruction.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    save()
    assist.start(draft.kind, for: taskId, instruction: instruction)
    instruction = ""
  }

  private var handoffOptions: some View {
    HStack(spacing: 12) {
      DayflowDropdown(
        title: String(localized: "Agent"), icon: "terminal", selection: target,
        options: TaskHandoffTarget.installed.map {
          DayflowOption(value: $0, title: $0.displayName)
        })
      Button(action: pickFolder) {
        DayflowCapsuleLabel(
          text: folder.isEmpty
            ? String(localized: "Choose project folder…")
            : URL(fileURLWithPath: folder).lastPathComponent,
          icon: "folder")
      }
      .buttonStyle(DayflowPressScaleButtonStyle())
      .pointingHandCursor()
      .help(folder)
      Spacer()
    }
    .font(.custom("Figtree", size: 13))
  }

  private var target: Binding<TaskHandoffTarget> {
    Binding(
      get: {
        let installed = TaskHandoffTarget.installed
        return TaskHandoffTarget(rawValue: targetRaw).flatMap { installed.contains($0) ? $0 : nil }
          ?? installed.first ?? .claude
      },
      set: { targetRaw = $0.rawValue })
  }

  private func pickFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.message = String(localized: "Pick the folder the agent should work in.")
    if panel.runModal() == .OK, let url = panel.url { folder = url.path }
  }

  private func actions(_ result: TaskResult) -> some View {
    HStack(spacing: 10) {
      Button("Discard") {
        draft = nil
        assist.discard(taskId)
      }
      Spacer()
      switch result.kind {
      case .email:
        Button("Send") { Task { await assist.send(result) } }
          .disabled(result.sendProblem != nil)
          .help(result.sendProblem ?? String(localized: "Sends the email as you see it here"))
        Button("Open in Mail") { Task { await assist.openDraftInMail(result) } }
          .buttonStyle(DayflowPillButtonStyle(isPrimary: true))
          .help(String(localized: "Opens it as a draft. You send it in Mail."))
      case .code:
        Button("Copy") { copy(result.body) }
        Button("Start agent") {
          Task {
            await assist.handOver(
              result, to: target.wrappedValue, folder: folder.isEmpty ? nil : folder)
          }
        }
        .buttonStyle(DayflowPillButtonStyle(isPrimary: true))
        .disabled(target.wrappedValue == .t3 && folder.isEmpty)
      default:
        Button(isEditingText ? String(localized: "Finish editing") : String(localized: "Edit")) {
          isEditingText.toggle()
        }
        Button("Copy") { copy(result.body) }
        Button("Complete task") {
          tasks.complete(taskId)
          dismiss()
        }
        .buttonStyle(DayflowPillButtonStyle(isPrimary: true))
      }
    }
    .buttonStyle(DayflowPillButtonStyle())
  }

  private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}

/// Markdown from a model that has read web pages and screens. Pictures are never loaded, since
/// their address could carry data out, and only web links can be opened.
struct TaskNoteText: View {
  @Environment(\.dayflowTheme) private var theme
  let content: String

  var body: some View {
    Markdown(content)
      .markdownTheme(.dayflowChat(theme))
      .markdownImageProvider(NoImages())
      .markdownInlineImageProvider(NoImages())
      .environment(
        \.openURL,
        OpenURLAction { url in
          ["http", "https"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
  }

  private struct NoImages: ImageProvider, InlineImageProvider {
    func makeImage(url: URL?) -> some View { EmptyView() }
    func image(with url: URL, label: String) async throws -> Image {
      throw URLError(.resourceUnavailable)
    }
  }
}
