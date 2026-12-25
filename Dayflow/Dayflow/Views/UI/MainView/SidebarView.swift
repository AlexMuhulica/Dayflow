import SwiftUI

private enum SidebarMetrics {
  static let itemSpacing: CGFloat = 5.25
  static let scale: CGFloat = 1.1
  static let itemSize: CGFloat = 56 * scale
  /// Items move closer together before a small window cuts the last ones off.
  static let minItemHeight: CGFloat = 49
  static let glassItemWidth: CGFloat = 70
  static let glassItemHeight: CGFloat = 58
  static let minGlassItemHeight: CGFloat = 47
  static let selectedBackgroundSize: CGFloat = 30 * scale
  static let selectedBackgroundRadius: CGFloat = 10
  static let iconSize: CGFloat = 16 * scale
  static let fallbackSymbolSize: CGFloat = 15 * scale
  static let badgeSize: CGFloat = 8 * scale
  static let badgeOffsetX: CGFloat = 10 * scale
  static let badgeOffsetY: CGFloat = -10 * scale
  static let iconContainerSize: CGFloat = 34 * scale
  static let iconLabelSpacing: CGFloat = 3
  static let labelFontSize: CGFloat = 11 * scale
  static let glassLabelFontSize: CGFloat = 10.5
  /// Keeps long names off the edge of the glass.
  static let glassLabelWidth: CGFloat = 62
}

enum SidebarIcon: CaseIterable {
  case today
  case timeline
  case daily
  case weekly
  case chat
  case tasks
  case flow
  case agents
  case bug
  case settings

  var assetName: String? {
    switch self {
    case .today: return nil
    case .timeline: return "TimelineIcon"
    case .daily: return "DailyIcon"
    case .weekly: return "WeeklyIcon"
    case .chat: return "ChatIcon"
    case .tasks: return nil
    case .flow: return "FlowIcon"
    case .agents: return "AgentsIcon"
    case .bug: return nil
    case .settings: return nil
    }
  }

  var systemNameFallback: String? {
    switch self {
    case .today: return "sun.max"
    case .tasks: return "checklist"
    case .flow: return "water.waves"
    case .agents: return "sparkles"
    case .bug: return "exclamationmark.bubble.fill"
    case .settings: return "gearshape.fill"
    default: return nil
    }
  }

  var displayName: String {
    switch self {
    case .today:
      return String(
        localized: "sidebar.today", defaultValue: "Today",
        comment: "Short sidebar label for the assistant's overview of the day.")
    case .timeline: return String(localized: "Timeline")
    case .daily:
      return String(
        localized: "sidebar.daily", defaultValue: "Daily",
        comment: "Short sidebar label for the daily recap view.")
    case .weekly:
      return String(
        localized: "sidebar.weekly", defaultValue: "Weekly",
        comment: "Short sidebar label for the weekly recap view.")
    case .chat: return String(localized: "Chat")
    case .tasks: return String(localized: "Tasks")
    case .flow: return String(localized: "Flow")
    case .agents: return String(localized: "Agents")
    case .bug: return String(localized: "Support")
    case .settings: return String(localized: "Settings")
    }
  }

  var analyticsTabName: String {
    switch self {
    case .today: return "today"
    case .timeline: return "timeline"
    case .daily: return "daily"
    case .weekly: return "weekly"
    case .chat: return "dashboard"
    case .tasks: return "tasks"
    case .flow: return "flow"
    case .agents: return "agents"
    case .bug: return "bug_report"
    case .settings: return "settings"
    }
  }
}

struct SidebarView: View {
  @Binding var selectedIcon: SidebarIcon
  @ObservedObject private var badgeManager = NotificationBadgeManager.shared
  @ObservedObject private var taskStore = SmartTaskStore.shared
  @ObservedObject private var assist = TaskAssistStore.shared
  @Environment(\.dayflowTheme) private var theme

  var body: some View {
    if theme.isGlass {
      items(spacing: 1)
        .padding(.vertical, 8)
        .background { DayflowGlass(shape: SwiftUI.RoundedRectangle(cornerRadius: 22)) }
        .padding(.horizontal, 9)
    } else {
      items(spacing: SidebarMetrics.itemSpacing)
    }
  }

  private func items(spacing: CGFloat) -> some View {
    VStack(alignment: .center, spacing: spacing) {
      ForEach(SidebarIcon.allCases, id: \.self) { icon in
        SidebarIconButton(
          icon: icon,
          isSelected: selectedIcon == icon,
          showBadge: shouldShowBadge(for: icon),
          action: { selectedIcon = icon }
        )
        .frame(width: theme.isGlass ? SidebarMetrics.glassItemWidth : SidebarMetrics.itemSize)
        .frame(
          minHeight: theme.isGlass
            ? SidebarMetrics.minGlassItemHeight : SidebarMetrics.minItemHeight,
          maxHeight: theme.isGlass ? SidebarMetrics.glassItemHeight : SidebarMetrics.itemSize)
      }
    }
  }

  private func shouldShowBadge(for icon: SidebarIcon) -> Bool {
    switch icon {
    case .bug:
      return badgeManager.supportUnreadCount > 0
    case .flow:
      return badgeManager.flowWaitlistUnreadCount > 0
    case .daily:
      return badgeManager.hasPendingDailyRecap
    case .today:
      return !assist.waiting.isEmpty
    case .tasks:
      return !taskStore.suggestions.isEmpty
    default:
      return false
    }
  }
}

struct SidebarIconButton: View {
  @Environment(\.dayflowTheme) private var theme

  let icon: SidebarIcon
  let isSelected: Bool
  var showBadge: Bool = false
  let action: () -> Void

  private var iconColor: Color {
    isSelected ? theme.sidebarIconActive : theme.sidebarIcon
  }

  private var labelColor: Color {
    isSelected ? theme.sidebarLabelActive : theme.sidebarLabel
  }

  var body: some View {
    Button(action: action) {
      VStack(spacing: SidebarMetrics.iconLabelSpacing) {
        iconBox

        if theme.isGlass {
          Text(icon.displayName)
            .font(.custom("Figtree", size: SidebarMetrics.glassLabelFontSize).weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundColor(labelColor)
            .frame(maxWidth: SidebarMetrics.glassLabelWidth)
        } else {
          Text(icon.displayName)
            .font(.custom("Figtree", size: SidebarMetrics.labelFontSize))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundColor(labelColor)
        }
      }
      .frame(width: theme.isGlass ? SidebarMetrics.glassItemWidth : SidebarMetrics.itemSize)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(DayflowPressScaleButtonStyle())
    .contentShape(Rectangle())
    .hoverScaleEffect(scale: 1.02)
    .pointingHandCursor()
  }

  private var iconBox: some View {
    let shape = RoundedRectangle(
      cornerRadius: SidebarMetrics.selectedBackgroundRadius, style: .continuous)

    return ZStack {
      if isSelected {
        shape
          .fill(theme.sidebarSelectedFill)
          .overlay(InnerGlow(shape: shape, color: theme.sidebarSelectedInnerGlow, radius: 3))
          .overlay(shape.strokeBorder(theme.sidebarSelectedBorder, lineWidth: 0.58))
          .shadow(color: theme.sidebarSelectedShadow, radius: 2, x: 0, y: 1)
          .frame(
            width: SidebarMetrics.selectedBackgroundSize,
            height: SidebarMetrics.selectedBackgroundSize
          )
      }

      iconImage
        .frame(width: SidebarMetrics.iconSize, height: SidebarMetrics.iconSize)

      if showBadge {
        Circle()
          .fill(theme.accent)
          .frame(width: SidebarMetrics.badgeSize, height: SidebarMetrics.badgeSize)
          .offset(x: SidebarMetrics.badgeOffsetX, y: SidebarMetrics.badgeOffsetY)
      }
    }
    .frame(width: SidebarMetrics.iconContainerSize, height: SidebarMetrics.iconContainerSize)
  }

  @ViewBuilder
  private var iconImage: some View {
    if let asset = icon.assetName {
      Image(asset)
        .resizable()
        .interpolation(.high)
        .renderingMode(.template)
        .aspectRatio(contentMode: .fit)
        .foregroundColor(iconColor)
    } else if let sys = icon.systemNameFallback {
      Image(systemName: sys)
        .font(.system(size: SidebarMetrics.fallbackSymbolSize))
        .foregroundColor(iconColor)
    }
  }
}
