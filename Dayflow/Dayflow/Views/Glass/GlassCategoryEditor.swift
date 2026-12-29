//
//  GlassCategoryEditor.swift
//  Dayflow
//
//  Name, description and color of the categories on one page, in the glass look.
//

import SwiftUI

struct GlassCategoryEditor: View {
  @EnvironmentObject private var store: CategoryStore
  @Environment(\.dismiss) private var dismiss
  @State private var deleting: TimelineCategory?

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          ForEach(store.editableCategories) { category in
            GlassCategoryRow(category: category) { deleting = category }
          }
          Button("New category", systemImage: "plus", action: add)
            .buttonStyle(.borderless)
        } header: {
          Text("Categories")
        } footer: {
          Text(
            "Dayflow sorts your activities by these names and descriptions. The more you describe, the better it fits."
          )
          .foregroundStyle(.secondary)
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)

      HStack {
        Spacer()
        Button("Done") { dismiss() }
          .buttonStyle(GlassContentButtonStyle(isPrimary: true))
          .keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .confirmationDialog(
      "Delete “\(deleting?.name ?? "")”?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("Delete", role: .destructive) {
        if let deleting { store.removeCategory(id: deleting.id) }
      }
    }
  }

  private func add() {
    let colors = ["#5E9BFF", "#34C08B", "#B984FF", "#F2B632", "#FF7A59", "#4CC3D9"]
    let used = Set(store.categories.map { $0.colorHex.uppercased() })
    store.addCategory(
      name: String(localized: "New category"),
      colorHex: colors.first { !used.contains($0) } ?? colors[0])
  }
}

private struct GlassCategoryRow: View {
  @EnvironmentObject private var store: CategoryStore
  let category: TimelineCategory
  let delete: () -> Void
  @State private var name: String
  @State private var details: String
  @State private var color: Color
  @FocusState private var isEditing: Bool

  init(category: TimelineCategory, delete: @escaping () -> Void) {
    self.category = category
    self.delete = delete
    _name = State(initialValue: category.name)
    _details = State(initialValue: category.details)
    _color = State(initialValue: Color(hex: category.colorHex))
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      ColorPicker("Color", selection: $color, supportsOpacity: false)
        .labelsHidden()
      VStack(alignment: .leading, spacing: 2) {
        TextField("Name", text: $name)
          .fontWeight(.medium)
        TextField("Description", text: $details, prompt: Text("Description"), axis: .vertical)
          .lineLimit(1...4)
          .foregroundStyle(.secondary)
          .font(.callout)
      }
      .labelsHidden()
      .textFieldStyle(.plain)
      .focused($isEditing)
      Button("Delete", systemImage: "trash", action: delete)
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Delete")
    }
    // Not on every letter: an analysis that starts meanwhile would sort by half a word.
    .onChange(of: isEditing) { _, isEditing in if !isEditing { save() } }
    .onDisappear(perform: save)
    .onChange(of: color) { _, new in
      if let hex = Self.hex(new) { store.assignColor(hex, to: category.id) }
    }
  }

  private func save() {
    if name != category.name { store.renameCategory(id: category.id, to: name) }
    if details != category.details { store.updateDetails(details, for: category.id) }
  }

  private static func hex(_ color: Color) -> String? {
    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
    let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
      .map { Int((min(max($0, 0), 1) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
  }
}
