//
//  FlowStrictWallView.swift
//  Dayflow
//
//  What the ultra strict style puts on the screen: the wall, then the frame.
//

import AVFoundation
import SwiftUI

struct FlowStrictWallView: View {
  @ObservedObject var wall: FlowStrictWall
  /// Height of the menu bar, so the pill doesn't end up behind a camera notch.
  var topInset: CGFloat = 0
  var showsCreature = true

  private let ember = Color(hex: "F2682C")

  var body: some View {
    switch wall.stage {
    case .down: Color.clear
    case .up(let drift):
      WallView(wall: wall, drift: drift, ember: ember, showsCreature: showsCreature)
    case .proving(let drift, _): FrameView(drift: drift, ember: ember, topInset: topInset)
    }
  }
}

private struct WallView: View {
  let wall: FlowStrictWall
  let drift: FlowStrictWall.Drift
  let ember: Color
  let showsCreature: Bool

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      LinearGradient(
        colors: [Color(hex: "1B0F0B"), Color(hex: "3A170B")], startPoint: .top,
        endPoint: .bottom)
      if showsCreature {
        FlowFireLoopView()
          .frame(width: 800, height: 480)
          .accessibilityHidden(true)
      }
      TimelineView(.periodic(from: drift.raisedAt, by: 1)) { context in
        content(secondsLeft: drift.secondsLeft(at: context.date))
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .ignoresSafeArea()
  }

  private func content(secondsLeft: Int) -> some View {
    VStack(spacing: 26) {
      Text(drift.message)
        .font(.custom("InstrumentSerif-Regular", size: 60))
        .foregroundColor(.white)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.5)
      VStack(spacing: 8) {
        if let goal = drift.goal {
          Text("You wanted to work on: \(goal)")
            .font(.custom("Figtree", size: 20).weight(.medium))
            .foregroundColor(.white.opacity(0.9))
        }
        if drift.round > 1 {
          Text("Drift number \(drift.round). The wait gets longer each time.")
            .font(.custom("Figtree", size: 15))
            .foregroundColor(.white.opacity(0.7))
        }
      }
      .multilineTextAlignment(.center)

      Button {
        wall.backToWork()
      } label: {
        Text(
          secondsLeft > 0
            ? String(localized: "Back to work in \(secondsLeft)")
            : String(localized: "Back to work")
        )
        .font(.custom("Figtree", size: 18).weight(.semibold))
        .monospacedDigit()
        .foregroundColor(.white)
        .padding(.horizontal, 34)
        .frame(height: 54)
        .background(Capsule().fill(secondsLeft > 0 ? Color.white.opacity(0.14) : ember))
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.defaultAction)
      .disabled(secondsLeft > 0)
      .pointingHandCursor()

      HStack(spacing: 28) {
        Button("This was work") { wall.wasWork() }
          .buttonStyle(.plain)
          .pointingHandCursor()
        HoldToEndButton { wall.endSession() }
      }
      .font(.custom("Figtree", size: 14))
      .foregroundColor(.white.opacity(0.75))
      .padding(.top, 18)
    }
    .frame(maxWidth: 760)
    .padding(40)
  }
}

/// Ending is always possible, but not by accident or in passing.
private struct HoldToEndButton: View {
  let action: () -> Void
  @State private var isPressing = false

  private static let seconds = 3.0

  var body: some View {
    Text("Hold to end the session")
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .background(alignment: .leading) {
        GeometryReader { proxy in
          Rectangle()
            .fill(.white.opacity(0.25))
            .frame(width: isPressing ? proxy.size.width : 0)
            .animation(
              isPressing ? .linear(duration: Self.seconds) : .easeOut(duration: 0.2),
              value: isPressing)
        }
      }
      .clipShape(Capsule())
      .contentShape(Capsule())
      .onLongPressGesture(minimumDuration: Self.seconds, maximumDistance: 60) {
        action()
      } onPressingChanged: {
        isPressing = $0
      }
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { action() }
  }
}

private struct FrameView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let drift: FlowStrictWall.Drift
  let ember: Color
  let topInset: CGFloat
  @State private var isBright = false

  var body: some View {
    ZStack(alignment: .top) {
      Rectangle()
        .strokeBorder(ember, lineWidth: 12)
        .opacity(isBright || reduceMotion ? 1 : 0.35)
        .animation(
          reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
          value: isBright)
      Text(text)
        .font(.custom("Figtree", size: 15).weight(.semibold))
        .foregroundColor(.white)
        .lineLimit(1)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Capsule().fill(ember))
        .frame(maxWidth: 700)
        .padding(.top, topInset + 18)
    }
    .ignoresSafeArea()
    .onAppear { isBright = true }
  }

  private var text: String {
    drift.goal.map { String(localized: "Back to “\($0)”. This stays until I see it.") }
      ?? String(localized: "Back to work. This stays until I see it.")
  }
}

/// The creature breathing fire, with a player of its own: the shared one belongs to the overlay
/// in the corner.
private struct FlowFireLoopView: NSViewRepresentable {
  final class Coordinator {
    let player = AVQueuePlayer()
    var looper: AVPlayerLooper?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> FlowCreatureLayerView {
    let coordinator = context.coordinator
    let view = FlowCreatureLayerView(player: coordinator.player)
    view.clip = .fireLoop
    if let url = FlowCreatureClip.fireLoop.url {
      coordinator.player.isMuted = true
      coordinator.looper = AVPlayerLooper(
        player: coordinator.player, templateItem: AVPlayerItem(url: url))
      coordinator.player.play()
    }
    return view
  }

  func updateNSView(_ nsView: FlowCreatureLayerView, context: Context) {}

  static func dismantleNSView(_ nsView: FlowCreatureLayerView, coordinator: Coordinator) {
    coordinator.player.pause()
    coordinator.looper?.disableLooping()
  }
}
