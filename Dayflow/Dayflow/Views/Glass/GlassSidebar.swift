//
//  GlassSidebar.swift
//  Dayflow
//
//  The navigation of the glass look: the system's sidebar, which is full height, resizable and
//  can be hidden. macOS draws its glass.
//

import SwiftUI

extension SidebarIcon {
  /// The glass look uses SF Symbols only, so every icon has the same weight and size.
  var glassSymbol: String {
    switch self {
    case .today: return "sun.max"
    case .timeline: return "calendar.day.timeline.left"
    case .tasks: return "checklist"
    case .flow: return "timer"
    case .daily: return "doc.text"
    case .weekly: return "chart.bar"
    case .chat: return "bubble.left.and.bubble.right"
    case .agents: return "cpu"
    case .bug: return "questionmark.bubble"
    case .settings: return "gearshape"
    }
  }
}

struct GlassSidebar: View {
  @Binding var selection: SidebarIcon
  @ObservedObject private var badges = NotificationBadgeManager.shared
  @ObservedObject private var tasks = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared
  @ObservedObject private var brief = DailyBriefStore.shared

  var body: some View {
    List(
      selection: Binding<SidebarIcon?>(
        get: { selection }, set: { if let new = $0 { selection = new } })
    ) {
      Section { rows([.today, .timeline, .tasks, .flow]) }
      Section("Look back") { rows([.daily, .weekly]) }
      Section("Assistant") { rows([.chat, .agents]) }
      Section { rows([.bug, .settings]) }
    }
    .listStyle(.sidebar)
  }

  private func rows(_ icons: [SidebarIcon]) -> some View {
    ForEach(icons, id: \.self) { icon in
      Label {
        Text(icon.displayName)
      } icon: {
        GlassSidebarSymbol(name: icon.glassSymbol)
      }
      .badge(count(for: icon))
      .tag(icon)
    }
  }

  private func count(for icon: SidebarIcon) -> Int {
    switch icon {
    case .bug: return badges.supportUnreadCount
    case .flow: return badges.flowWaitlistUnreadCount
    case .daily: return badges.hasPendingDailyRecap || brief.shouldAutoPresent ? 1 : 0
    case .today: return assist.waiting.count
    case .tasks: return tasks.suggestions.count
    default: return 0
    }
  }
}

/// The app's color on a plain row, white on the selected one. The list's own tint leaves the
/// symbols of unselected rows invisible.
struct GlassSidebarSymbol: View {
  @Environment(\.backgroundProminence) private var prominence
  let name: String

  var body: some View {
    Image(systemName: name)
      .foregroundStyle(prominence == .increased ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
  }
}
