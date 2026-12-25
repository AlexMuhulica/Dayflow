//
//  GlassActivity.swift
//  Dayflow
//
//  Controls of the selected activity in the timeline's inspector, in the glass look.
//

import SwiftUI

/// The category of an activity as a menu to pick another one.
struct GlassCategoryMenu: View {
  let current: String
  let color: Color
  let categories: [TimelineCategory]
  let select: (TimelineCategory) -> Void
  let edit: () -> Void

  var body: some View {
    Menu {
      Picker("Change category", selection: selection) {
        ForEach(categories.sorted { $0.order < $1.order }) { category in
          Text(category.name).tag(UUID?.some(category.id))
        }
      }
      .pickerStyle(.inline)
      .labelsHidden()
      Divider()
      Button("Edit categories…", action: edit)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "circle.fill")
          .symbolRenderingMode(.palette)
          .foregroundStyle(color)
          .imageScale(.small)
        Text(current)
      }
    }
    .menuStyle(.button)
    .buttonStyle(.bordered)
    .buttonBorderShape(.capsule)
    .fixedSize()
    .help("Change category")
  }

  private var selection: Binding<UUID?> {
    Binding(
      get: {
        categories.first { $0.name.localizedCaseInsensitiveCompare(current) == .orderedSame }?.id
      },
      set: { id in
        if let category = categories.first(where: { $0.id == id }) { select(category) }
      })
  }
}

/// Thumbs up and down.
struct GlassThumbs: View {
  let selected: TimelineRatingDirection?
  let rate: (TimelineRatingDirection) -> Void

  var body: some View {
    HStack(spacing: 8) {
      button("Thumbs up", "hand.thumbsup", .up)
      button("Thumbs down", "hand.thumbsdown", .down)
    }
    .buttonStyle(.borderless)
  }

  private func button(
    _ title: LocalizedStringKey, _ symbol: String, _ direction: TimelineRatingDirection
  ) -> some View {
    Button {
      rate(direction)
    } label: {
      Label(title, systemImage: selected == direction ? symbol + ".fill" : symbol)
        .labelStyle(.iconOnly)
        .contentTransition(.symbolEffect(.replace))
    }
    .help(title)
  }
}

/// What the person writes about a summary or an answer they rated.
struct GlassFeedbackCard: View {
  @Binding var message: String
  @Binding var shareLogs: Bool
  let isDone: Bool
  let content: FeedbackModalContent
  let submit: () -> Void
  let close: () -> Void
  @FocusState private var isWriting: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        Text(isDone ? content.thanksTitle : content.formTitle).font(.headline)
        Spacer(minLength: 8)
        Button("Close", systemImage: "xmark", action: close)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
      }
      if isDone {
        if let body = content.thanksBody { Text(body).font(.callout) }
        if let image = content.illustrationImageName {
          Image(image)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
      } else {
        Text(content.formSubtitle).font(.callout).foregroundStyle(.secondary)
        TextField(content.placeholder, text: $message, axis: .vertical)
          .lineLimit(4...7)
          .textFieldStyle(.plain)
          .padding(10)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .focused($isWriting)
        Toggle(content.shareLogsLabel, isOn: $shareLogs).font(.callout)
        GlassWideButton(title: content.submitButtonTitle, isPrimary: true, action: submit)
      }
    }
    .promptCardStyle(width: 290)
    .task {
      try? await Task.sleep(for: .milliseconds(300))
      isWriting = true
    }
  }
}
