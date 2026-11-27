import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    let go: (SidebarSection) -> Void
    @State private var confirmSafe = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(model.results) { r in
                        CategoryTile(result: r, scanning: model.isScanning && r.items.isEmpty)
                            .onTapGesture { go(.cleanup) }
                    }
                }
            }
            .padding(28)
        }
        .navigationTitle("Overview")
        .toolbar {
            ToolbarItem {
                Button { Task { await model.scan() } } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .disabled(model.isScanning)
            }
        }
        .confirmationDialog("Clean all Safe items?", isPresented: $confirmSafe) {
            Button("Move \(Format.bytes(model.safeTotal)) to Trash") {
                let paths = model.results.filter { $0.category.safety == .safe }.flatMap { $0.items.map(\.id) }
                Task { await model.clean(paths: paths) }
            }
        } message: {
            Text("Caches, logs, build output and package caches are moved to the Trash. Apps rebuild them as needed. Items already in the Trash are deleted permanently.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 28) {
            DiskRing(disk: model.disk)
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 10) {
                Text("Your Mac").font(.largeTitle.weight(.bold))
                if let d = model.disk {
                    Text("\(Format.bytes(d.available)) available of \(Format.bytes(d.total))")
                        .font(.title3).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    if model.isScanning {
                        ProgressView().controlSize(.small)
                        Text("Scanning…").foregroundStyle(.secondary)
                    } else {
                        Text("Found \(Format.bytes(model.scanTotal)) you could clean")
                            .font(.headline)
                        Text("· \(Format.bytes(model.safeTotal)) is safe to remove")
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        confirmSafe = true
                    } label: {
                        Label("Clean Safe Items", systemImage: "sparkles")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.large)
                    .disabled(model.isScanning || model.safeTotal == 0)

                    Button { go(.cleanup) } label: { Text("Review…") }
                        .controlSize(.large)
                    Button { go(.assistant) } label: { Label("Ask the Assistant", systemImage: "wand.and.stars") }
                        .controlSize(.large)
                }
                .padding(.top, 4)
                if model.freedThisSession > 0 {
                    Text("Freed \(Format.bytes(model.freedThisSession)) this session — empty the Trash to reclaim it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}

struct DiskRing: View {
    let disk: DiskStats?
    var body: some View {
        let f = disk?.usedFraction ?? 0
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 16)
            Circle()
                .trim(from: 0, to: f)
                .stroke(f > 0.9 ? AnyShapeStyle(Color.red) : AnyShapeStyle(Theme.gradient),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: f)
            VStack(spacing: 0) {
                Text("\(Int((f * 100).rounded()))%").font(.system(size: 32, weight: .bold, design: .rounded))
                Text("used").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct CategoryTile: View {
    let result: CategoryResult
    let scanning: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: result.category.symbol)
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28)
                Spacer()
                SafetyBadge(text: result.category.safety.label, color: Theme.color(result.category.safety))
            }
            Text(result.category.name).font(.headline)
            if scanning {
                ProgressView().controlSize(.small)
            } else {
                Text(Format.bytes(result.total))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(result.total > 0 ? .primary : .secondary)
            }
            Text(result.category.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        .contentShape(Rectangle())
    }
}
