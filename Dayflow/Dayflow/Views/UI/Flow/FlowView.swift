//
//  FlowView.swift
//  Dayflow
//
//  Flow tab: renders the local native Flow experience (LocalFlowView) directly
//  without requiring a Dayflow account or remote hosted web app.
//

import SwiftUI

struct FlowView: View {
  /// Read only so a provider change re-renders the gate.
  @AppStorage(LLMProviderRoutingStore.storageKey) private var providerRouting: Data?
  @Environment(\.dayflowTheme) private var theme

  var body: some View {
    ZStack {
      if !FlowDistractionAgent.providerCanWatch {
        FlowEnterView(providerLimited: true)
      } else {
        // The session lives in the store, so a new design can build the view again.
        LocalFlowView()
          .id(theme.isGlass)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
