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

  var body: some View {
    ZStack {
      if !FlowDistractionAgent.providerCanWatch {
        FlowEnterView(providerLimited: true)
      } else {
        LocalFlowView()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
