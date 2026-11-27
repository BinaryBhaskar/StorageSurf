import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var expanded: Set<String> = []
    @State private var confirm = false

    private var selectedSize: Int64 { model.selection.reduce(0) { $0 + model.size(ofPath: $1) } }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            List {
                ForEach(model.results.filter { !$0.items.isEmpty }) { r in
                    Section {
                        if expanded.contains(r.id) {
                            ForEach(r.items) { item in
                                ItemRow(item: item, selected: model.selection.contains(item.id)) {
                                    toggle(item.id)
                                }
                            }
                        }
                    } header: {
                        CategoryHeader(result: r,
                                       expanded: expanded.contains(r.id),
                                       allSelected: r.items.allSatisfy { model.selection.contains($0.id) },
                                       toggleExpanded: {
                                           if expanded.contains(r.id) { expanded.remove(r.id) } else { expanded.insert(r.id) }
                                       },
                                       toggleAll: {
                                           let ids = Set(r.items.map(\.id))
                                           if ids.isSubset(of: model.selection) { model.selection.subtract(ids) }
                                           else { model.selection.formUnion(ids) }
                                       })
                    }
                }
                if model.results.allSatisfy({ $0.items.isEmpty }) && !model.isScanning {
                    ContentUnavailableView("Nothing to clean", systemImage: "checkmark.seal",
                                           description: Text("Rescan later, or ask the Assistant to dig deeper."))
                }
            }
            .listStyle(.inset)
            .overlay { if model.isScanning && model.scanTotal == 0 { ProgressView("Scanning…") } }

            Divider()
            HStack {
                Text(model.selection.isEmpty ? "Select items to clean" :
                        "\(model.selection.count) selected · \(Format.bytes(selectedSize))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Select All Safe") {
                    for r in model.results where r.category.safety == .safe { model.selection.formUnion(r.items.map(\.id)) }
                }
                Button("Clear") { model.selection.removeAll() }.disabled(model.selection.isEmpty)
                Button { confirm = true } label: { Label("Move to Trash", systemImage: "trash") }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .disabled(model.selection.isEmpty)
            }
            .padding(12)
        }
        .navigationTitle("Clean Up")
        .toolbar {
            ToolbarItem {
                Button { Task { await model.scan() } } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .disabled(model.isScanning)
            }
        }
        .confirmationDialog("Move \(model.selection.count) items (\(Format.bytes(selectedSize))) to the Trash?",
                            isPresented: $confirm) {
            Button("Move to Trash") { Task { await model.clean(paths: Array(model.selection)) } }
        } message: {
            Text("You can restore them from the Trash until you empty it. Items already in the Trash are deleted permanently.")
        }
    }

    private func toggle(_ id: String) {
        if model.selection.contains(id) { model.selection.remove(id) } else { model.selection.insert(id) }
    }
}

struct CategoryHeader: View {
    let result: CategoryResult
    let expanded: Bool
    let allSelected: Bool
    let toggleExpanded: () -> Void
    let toggleAll: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggleExpanded) {
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 14)
            }
            .buttonStyle(.plain)
            Toggle("", isOn: Binding(get: { allSelected }, set: { _ in toggleAll() }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(systemName: result.category.symbol).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(result.category.name).font(.headline).foregroundStyle(.primary)
                    SafetyBadge(text: result.category.safety.label, color: Theme.color(result.category.safety))
                }
                Text(result.category.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(result.items.count) items").font(.caption).foregroundStyle(.secondary)
            Text(Format.bytes(result.total)).font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(.primary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggleExpanded)
    }
}

struct ItemRow: View {
    let item: ScannedItem
    let selected: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { selected }, set: { _ in toggle() }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(Format.tilde(item.url.deletingLastPathComponent().path))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.modified != nil {
                Text(Format.relative(item.modified)).font(.caption).foregroundStyle(.secondary)
            }
            Text(Format.bytes(item.size)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.leading, 24)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .contextMenu {
            Button("Reveal in Finder") { revealInFinder(item.url.path) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}
