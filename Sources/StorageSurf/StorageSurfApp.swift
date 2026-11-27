import SwiftUI
import AppKit

@main
struct StorageSurfApp: App {
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        if let i = CommandLine.arguments.firstIndex(of: "--agent-smoke") {
            let prompt = CommandLine.arguments.dropFirst(i + 1).joined(separator: " ")
            SmokeTest.run(prompt: prompt.isEmpty ? "What's using the most space in ~/Library/Caches? Propose the top 3 to clean." : prompt)
        }
    }

    var body: some Scene {
        WindowGroup("StorageSurf") {
            RootView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 600)
                .task {
                    await model.setUpAgent()
                }
                .task {
                    await model.scan()
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Rescan") { Task { await model.scan() } }
                    .keyboardShortcut("r", modifiers: .command)
                Button("New Assistant Chat") { model.newChat() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Running as a bare SwiftPM binary needs this to get a Dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview, cleanup, large, assistant
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "Overview"
        case .cleanup: return "Clean Up"
        case .large: return "Large Files"
        case .assistant: return "Assistant"
        }
    }
    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.50percent"
        case .cleanup: return "sparkles"
        case .large: return "doc.viewfinder"
        case .assistant: return "bubble.left.and.text.bubble.right"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var section: SidebarSection? = .overview

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach(SidebarSection.allCases) { s in
                    Label(s.title, systemImage: s.symbol).tag(s)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) { SidebarDisk().padding(12) }
        } detail: {
            Group {
                switch section ?? .overview {
                case .overview: OverviewView(go: { section = $0 })
                case .cleanup: CleanupView()
                case .large: LargeFilesView()
                case .assistant: AssistantView()
                }
            }
            .overlay(alignment: .bottom) { OutcomeToast() }
        }
    }
}

struct SidebarDisk: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let d = model.disk {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: d.usedFraction)
                    .tint(d.usedFraction > 0.9 ? .red : d.usedFraction > 0.75 ? .orange : Theme.accent)
                Text("\(Format.bytes(d.available)) free of \(Format.bytes(d.total))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct OutcomeToast: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let msg = model.lastOutcome {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(msg).font(.callout).lineLimit(2)
                Button { model.lastOutcome = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(radius: 8, y: 2)
            .padding(.bottom, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: msg) {
                try? await Task.sleep(for: .seconds(6))
                withAnimation { model.lastOutcome = nil }
            }
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.11, green: 0.62, blue: 0.72)
    static let accent2 = Color(red: 0.30, green: 0.42, blue: 0.95)
    static var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static func color(_ s: Safety) -> Color {
        switch s {
        case .safe: return .green
        case .review: return .orange
        case .careful: return .red
        }
    }
    static func riskColor(_ r: String?) -> Color {
        switch r {
        case "high": return .red
        case "medium": return .orange
        default: return .green
        }
    }
}

struct SafetyBadge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

func revealInFinder(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
}
