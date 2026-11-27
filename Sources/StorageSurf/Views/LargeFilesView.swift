import SwiftUI

struct LargeFilesView: View {
    @Environment(AppModel.self) private var model
    @State private var confirm = false
    private let thresholds: [(String, Int64)] = [("100 MB", 100_000_000), ("500 MB", 500_000_000),
                                                ("1 GB", 1_000_000_000), ("5 GB", 5_000_000_000)]

    private var selectedSize: Int64 {
        model.largeFiles.filter { model.largeSelection.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack {
                Text("Files larger than").foregroundStyle(.secondary)
                Picker("", selection: $model.largeThreshold) {
                    ForEach(thresholds, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 300)
                Spacer()
                if model.isFindingLarge { ProgressView().controlSize(.small) }
                Text("\(model.largeFiles.count) files · \(Format.bytes(model.largeFiles.reduce(0) { $0 + $1.size }))")
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            List {
                ForEach(model.largeFiles) { item in
                    ItemRow(item: item, selected: model.largeSelection.contains(item.id)) {
                        if model.largeSelection.contains(item.id) { model.largeSelection.remove(item.id) }
                        else { model.largeSelection.insert(item.id) }
                    }
                    .padding(.leading, -24)
                }
            }
            .listStyle(.inset)
            .overlay {
                if model.largeFiles.isEmpty && !model.isFindingLarge {
                    ContentUnavailableView("No large files found", systemImage: "doc.viewfinder",
                                           description: Text("Uses Spotlight to search your home folder."))
                }
            }
            Divider()
            HStack {
                Text(model.largeSelection.isEmpty ? "Large files are your own data — review before removing." :
                        "\(model.largeSelection.count) selected · \(Format.bytes(selectedSize))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button { confirm = true } label: { Label("Move to Trash", systemImage: "trash") }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .disabled(model.largeSelection.isEmpty)
            }
            .padding(12)
        }
        .navigationTitle("Large Files")
        .task(id: model.largeThreshold) { await model.findLargeFiles() }
        .toolbar {
            ToolbarItem {
                Button { Task { await model.findLargeFiles() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
        .confirmationDialog("Move \(model.largeSelection.count) files (\(Format.bytes(selectedSize))) to the Trash?",
                            isPresented: $confirm) {
            Button("Move to Trash") { Task { await model.clean(paths: Array(model.largeSelection)) } }
        }
    }
}
