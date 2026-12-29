//
//  GlassBriefReading.swift
//  Dayflow
//
//  The rest of a brief on the Daily page: what to read, what is new, what to keep an eye on, and
//  what got done.
//

import SwiftUI

struct GlassBriefReading: View {
  let brief: DailyBrief
  let isToday: Bool
  @ObservedObject private var store = DailyBriefStore.shared
  @State private var sheet: GlassBriefSheet.Page?
  @State private var width: CGFloat = 800

  private var content: DailyBriefContent { brief.content }

  private var kinds: [DailyBriefSectionKind] {
    content.orderedKinds.filter { kind in
      kind != .docket
        && DailyBriefSectionItems.titles(kind, in: content).contains { isShown(kind, $0) }
    }
  }

  var body: some View {
    ForEach(kinds, id: \.self) { kind in
      VStack(alignment: .leading, spacing: 8) {
        switch kind {
        case .relatedReading:
          GlassBriefHeading(title: kind.title)
          reading
        case .industryNews:
          GlassBriefHeading(title: kind.title)
          news
        case .keepTracking:
          GlassBriefHeading(title: kind.title)
          tracking
        case .teamDecisions:
          GlassBriefHeading(title: kind.title)
          decisions
        case .completedYesterday:
          GlassBriefHeading(title: completedTitle) {
            Button("Show all") { sheet = .completed }
              .buttonStyle(.borderless)
              .help("Everything you completed")
          }
          completed
        case .docket, .siteSeeing: EmptyView()
        }
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        width = $0
      }
    }
    .sheet(item: $sheet) { GlassBriefSheet(page: $0) }
  }

  private func isShown(_ kind: DailyBriefSectionKind, _ title: String) -> Bool {
    !brief.userState.dismissedItemKeys.contains(DailyBriefStore.itemKey(kind, title))
  }

  private func hides(_ kind: DailyBriefSectionKind, _ title: String, isRow: Bool = false)
    -> GlassBriefHideButton
  {
    GlassBriefHideButton(isEnabled: isToday, isRow: isRow) { store.dismissItem(kind, title) }
  }

  private func open(_ url: String?, _ kind: DailyBriefSectionKind, _ title: String) {
    if DailyBriefLinks.open(url), isToday { store.recordFeedback(kind, title, .opened) }
  }

  /// As many columns as fit, but none stays empty.
  private func columns(for count: Int, minimum: CGFloat) -> [GridItem] {
    let fitting = max(1, Int((width + 16) / (minimum + 16)))
    let used = max(1, min(count, fitting))
    // A card on its own would become as wide as the page.
    return Array(
      repeating: GridItem(
        .flexible(maximum: used == 1 ? 560 : .infinity), spacing: 16, alignment: .top),
      count: used)
  }

  // MARK: Reading

  private var reading: some View {
    let items = (content.relatedReading ?? []).filter { isShown(.relatedReading, $0.title) }
    return LazyVGrid(
      columns: columns(for: items.count, minimum: 270), alignment: .leading, spacing: 16
    ) {
      ForEach(items, id: \.url) { item in
        Button {
          open(item.url, .relatedReading, item.title)
        } label: {
          VStack(alignment: .leading, spacing: 0) {
            if let file = item.imageFile { picture(file, aspect: 1.91) }
            VStack(alignment: .leading, spacing: 5) {
              Text(item.hook ?? item.title).font(.body.weight(.semibold)).lineLimit(3)
              if let reason = item.reason {
                Text(reason).font(.callout).foregroundStyle(.secondary).lineLimit(4)
              }
              Text(source(of: item)).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
          }
          .multilineTextAlignment(.leading)
          .modifier(GlassBriefCard())
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help(item.title)
        .modifier(hides(.relatedReading, item.title))
      }
    }
  }

  private func source(of item: DailyBriefReadingItem) -> String {
    [
      item.source ?? DailyBriefLinks.host(of: item.url),
      item.minutes.map { LocalizedDuration.string(Double($0) * 60, style: .abbreviated) },
    ].compactMap { $0 }.joined(separator: " · ")
  }

  private func picture(_ file: String, aspect: CGFloat) -> some View {
    Color.clear
      .aspectRatio(aspect, contentMode: .fit)
      .overlay {
        DailyBriefFileImage(url: DailyBriefStore.briefImageURL(day: brief.day, file: file))
      }
      .clipped()
  }

  // MARK: Rows

  private func rows<Item, Row: View>(
    _ items: [Item], _ kind: DailyBriefSectionKind, title: @escaping (Item) -> String,
    @ViewBuilder row: @escaping (Item) -> Row
  ) -> some View {
    let shown = items.filter { isShown(kind, title($0)) }
    return VStack(spacing: 0) {
      ForEach(Array(shown.enumerated()), id: \.offset) { index, item in
        if index > 0 { Divider().padding(.leading, 16) }
        row(item)
          .frame(maxWidth: .infinity, alignment: .leading)
          .modifier(hides(kind, title(item), isRow: true))
          .padding(.vertical, 12)
          .padding(.horizontal, 16)
      }
    }
    .modifier(GlassBriefCard())
  }

  private var news: some View {
    rows(content.industryNews ?? [], .industryNews, title: \.headline) { item in
      Button {
        open(item.url, .industryNews, item.headline)
      } label: {
        HStack(spacing: 16) {
          text(
            item.headline,
            [
              item.source ?? DailyBriefLinks.host(of: item.url),
              DailyBriefDates.shortText(item.published),
            ])
          Spacer(minLength: 0)
          if let file = item.imageFile {
            picture(file, aspect: 1.5)
              .frame(width: 96)
              .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .pointingHandCursor()
    }
  }

  private var tracking: some View {
    rows(content.keepTracking ?? [], .keepTracking, title: \.label) { item in
      HStack(spacing: 12) {
        text(
          item.status,
          [
            item.label, item.app.map(DailyBriefApps.displayName),
            DailyBriefDates.shortText(item.asOf),
          ])
        Spacer(minLength: 0)
        link(item.url, .keepTracking, item.label)
      }
    }
  }

  private var decisions: some View {
    rows(content.teamDecisions ?? [], .teamDecisions, title: \.decision) { item in
      HStack(spacing: 12) {
        text(
          item.decision,
          [
            item.people?.formatted(.list(type: .and, width: .narrow)),
            item.place ?? item.app.map(DailyBriefApps.displayName),
            DailyBriefDates.shortText(item.date),
          ])
        Spacer(minLength: 0)
        link(item.url, .teamDecisions, item.decision)
      }
    }
  }

  private func text(_ title: String, _ details: [String?]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.body.weight(.medium))
      Text(details.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .font(.callout)
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.leading)
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder
  private func link(_ url: String?, _ kind: DailyBriefSectionKind, _ title: String) -> some View {
    if let url {
      Button("Open") { open(url, kind, title) }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }
  }

  // MARK: Completed

  /// The brief is about the last day with enough activity, which isn't always yesterday.
  private var completedTitle: String {
    guard let date = DailyBriefDates.date(from: brief.sourceDay) else {
      return DailyBriefSectionKind.completedYesterday.title
    }
    return String(
      localized: "Completed on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
  }

  private var completed: some View {
    let items = (content.completedYesterday ?? []).filter {
      isShown(.completedYesterday, $0.title)
    }
    return LazyVGrid(
      columns: columns(for: items.count, minimum: 200), alignment: .leading, spacing: 16
    ) {
      ForEach(items, id: \.title) { item in
        GlassBriefCompletedCard(item: item, briefDay: brief.day) { sheet = .image($0) }
          .modifier(hides(.completedYesterday, item.title))
      }
    }
  }
}

/// Something that got done, with the screenshot of it.
struct GlassBriefCompletedCard: View {
  let item: DailyBriefCompletedItem
  /// The brief whose folder holds the picture.
  let briefDay: String
  let enlarge: (DailyBriefImage) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let file = item.imageFile {
        Button {
          enlarge(
            DailyBriefImage(
              day: briefDay, section: .completedYesterday, file: file, caption: item.title))
        } label: {
          Color.clear
            .aspectRatio(1.6, contentMode: .fit)
            .overlay {
              DailyBriefFileImage(url: DailyBriefStore.briefImageURL(day: briefDay, file: file))
            }
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show large")
        .accessibilityLabel("Show large")
      }
      VStack(alignment: .leading, spacing: 4) {
        if let project = item.project, !project.isEmpty {
          Text(project).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        Text(item.title).font(.callout.weight(.medium)).lineLimit(3)
        if let apps = item.apps, !apps.isEmpty {
          HStack(spacing: 5) {
            ForEach(apps.prefix(4), id: \.self) { app in
              DailyBriefAppIcon(app: app, size: 14).help(DailyBriefApps.displayName(app))
            }
          }
          .padding(.top, 2)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(12)
    }
    .modifier(GlassBriefCard())
  }
}
