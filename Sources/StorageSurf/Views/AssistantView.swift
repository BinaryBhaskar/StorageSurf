import SwiftUI

struct AssistantView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @FocusState private var focused: Bool

    private let suggestions = [
        ("chart.pie", "What's using the most space on my Mac?"),
        ("hammer", "Clean up developer caches (Xcode, Gradle, npm, Homebrew)"),
        ("opticaldisc", "Find old installers, DMGs and ZIPs I can delete"),
        ("iphone", "Remove old iOS simulators and device support files"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if model.messages.isEmpty { emptyState }
                        ForEach(model.messages) { m in
                            MessageView(message: m).id(m.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(24)
                    .frame(maxWidth: 860)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: model.messages.last?.fullText.count) { _, _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: model.messages.count) { _, _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            Divider()
            composer
        }
        .navigationTitle("Assistant")
        .toolbar {
            ToolbarItemGroup {
                ModelPicker()
                ModeBadge()
                Button { model.newChat() } label: { Label("New Chat", systemImage: "square.and.pencil") }
                    .help("Start a new conversation")
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 28)).foregroundStyle(Theme.gradient)
                VStack(alignment: .leading) {
                    Text("Cleanup Assistant").font(.title2.weight(.bold))
                    Text("Powered by agy · \(model.selectedModelName)").foregroundStyle(.secondary)
                }
            }
            Text(model.mode == .safe
                 ? "The assistant looks around with read-only commands and suggests what to remove. Nothing is deleted until you approve it, and approved items go to the Trash."
                 : "The assistant uses your own agy settings, so it may run commands without asking. It's told to suggest deletions rather than run them.")
                .foregroundStyle(.secondary)
            if let err = model.modelsError, model.agyURL == nil {
                Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(suggestions, id: \.1) { s in
                    Button { model.send(s.1) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: s.0).foregroundStyle(Theme.accent).frame(width: 18)
                            Text(s.1).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 30)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about your storage, or tell it what to clean…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused($focused)
                .onSubmit(submit)
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            if model.isRunning {
                Button { model.stop() } label: {
                    Image(systemName: "stop.circle.fill").font(.system(size: 26))
                }
                .buttonStyle(.plain).foregroundStyle(.red).help("Stop")
            } else {
                Button(action: submit) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }
                .buttonStyle(.plain)
                .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.accent))
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(14)
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
        .onAppear { focused = true }
    }

    private func submit() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !model.isRunning else { return }
        draft = ""
        model.send(text)
    }
}

struct ModelPicker: View {
    @Environment(AppModel.self) private var model

    private var families: [(String, [AgyModel])] {
        var order: [String] = []
        var groups: [String: [AgyModel]] = [:]
        for m in model.models {
            if groups[m.family] == nil { order.append(m.family) }
            groups[m.family, default: []].append(m)
        }
        return order.map { ($0, groups[$0]!) }
    }

    var body: some View {
        Menu {
            ForEach(families, id: \.0) { family, models in
                Section(family) {
                    ForEach(models) { m in
                        Button {
                            model.selectedModel = m.id
                        } label: {
                            if m.id == model.selectedModel { Label(m.displayName, systemImage: "checkmark") }
                            else { Text(m.displayName) }
                        }
                    }
                }
            }
            Divider()
            Button {
                Task { await model.loadModels() }
            } label: { Label("Refresh Model List", systemImage: "arrow.clockwise") }
            if let err = model.modelsError { Text(err) }
        } label: {
            HStack(spacing: 6) {
                if model.isLoadingModels { ProgressView().controlSize(.mini) }
                else { Image(systemName: "cpu") }
                Text(model.selectedModelName)
            }
        }
        .help("Models come live from `agy models`, so new ones appear automatically")
    }
}

struct ModeBadge: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Agent permissions", selection: $model.mode) {
                ForEach(AgentMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(model.mode == .safe ? "Safe" : "My agy settings",
                  systemImage: model.mode == .safe ? "lock.shield" : "bolt.shield")
        }
        .help(model.mode == .safe ? "Read-only agent. You approve every cleanup."
                                  : "Uses your agy settings; the agent may run commands without asking.")
    }
}

struct MessageView: View {
    @Environment(AppModel.self) private var model
    let message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(message.fullText)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars").foregroundStyle(Theme.gradient)
                    Text(message.model ?? "Assistant").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(message.segments) { seg in
                    switch seg {
                    case .text(_, _, let t):
                        let shown = ProposalParser.displayText(t)
                        if !shown.text.isEmpty { MarkdownText(shown.text) }
                        if shown.buildingPlan && message.isStreaming {
                            Label("Preparing cleanup plan…", systemImage: "list.bullet.clipboard")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    case .tool(let t):
                        ToolChip(step: t)
                    }
                }
                if message.isStreaming {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Working…").foregroundStyle(.secondary) }
                        .font(.callout)
                }
                ForEach(message.notes, id: \.self) { n in
                    Label(n, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                if let e = message.error {
                    Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                if !message.proposals.isEmpty {
                    ProposalCard(message: message)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MarkdownText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                if block.hasPrefix("```") {
                    Text(block.replacingOccurrences(of: #"^```[a-zA-Z0-9_-]*\n?|\n?```$"#, with: "", options: .regularExpression))
                        .font(.system(.callout, design: .monospaced))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(Self.attributed(block)).textSelection(.enabled)
                }
            }
        }
    }

    private var blocks: [String] {
        // Split out fenced code blocks; keep everything else as paragraphs.
        var out: [String] = []
        var rest = Substring(text)
        while let s = rest.range(of: "```") {
            let before = rest[..<s.lowerBound].trimmingCharacters(in: .newlines)
            if !before.isEmpty { out.append(before) }
            let after = rest[s.upperBound...]
            if let e = after.range(of: "```") {
                out.append("```" + after[..<e.lowerBound] + "```")
                rest = after[e.upperBound...]
            } else { out.append("```" + after); rest = ""; break }
        }
        let tail = rest.trimmingCharacters(in: .newlines)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    static func attributed(_ s: String) -> AttributedString {
        // Headings and bullets aren't handled by inline markdown, so tidy them first.
        let lines = s.components(separatedBy: "\n").map { line -> String in
            var l = line
            if let r = l.range(of: #"^#{1,6}\s+"#, options: .regularExpression) { l = "**" + l[r.upperBound...] + "**" }
            if let r = l.range(of: #"^(\s*)[-*]\s+"#, options: .regularExpression) {
                let indent = l[r].prefix { $0 == " " }
                l = indent + "•  " + l[r.upperBound...]
            }
            return l
        }.joined(separator: "\n")
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: lines, options: opts)) ?? AttributedString(s)
    }
}

struct ToolChip: View {
    let step: ToolStep
    @State private var open = false

    private var icon: String {
        switch step.name {
        case "run_command": return "terminal"
        case "list_dir": return "folder"
        case "view_file": return "doc.text"
        case "find_by_name", "grep_search": return "magnifyingglass"
        default: return "gearshape"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    switch step.state {
                    case .running: ProgressView().controlSize(.mini)
                    case .done: Image(systemName: icon).foregroundStyle(.secondary)
                    case .failed: Image(systemName: "nosign").foregroundStyle(.orange)
                    }
                    Text(step.summary.isEmpty ? step.name : step.summary)
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
                    if step.output != nil || step.error != nil {
                        Image(systemName: "chevron.right").font(.caption2)
                            .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.background.secondary, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary))
            }
            .buttonStyle(.plain)
            if open {
                ScrollView {
                    Text(Self.clean(step.error ?? step.output ?? ""))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                .padding(8)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    static func clean(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "\r", with: "")
        if let r = out.range(of: "Command output:\n") { out = String(out[r.upperBound...]) }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ProposalCard: View {
    @Environment(AppModel.self) private var model
    let message: ChatMessage
    @State private var confirm = false
    @State private var working = false

    private var pending: [CleanupProposal] { message.proposals.filter { message.proposalStatus[$0.path] == .pending } }
    private var chosen: [CleanupProposal] { pending.filter { message.selected.contains($0.path) } }
    private var chosenSize: Int64 { chosen.reduce(0) { $0 + ($1.sizeBytes ?? 0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Suggested cleanup", systemImage: "list.bullet.clipboard").font(.headline)
                Spacer()
                Text("\(message.proposals.count) items · ~\(Format.bytes(message.proposals.reduce(0) { $0 + ($1.sizeBytes ?? 0) }))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            ForEach(message.proposals) { p in
                ProposalRow(proposal: p, status: message.proposalStatus[p.path] ?? .pending,
                            selected: message.selected.contains(p.path)) {
                    model.toggleProposal(p.path, in: message.id)
                }
                Divider().padding(.leading, 40)
            }
            HStack {
                Text("Approved items are moved to the Trash.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button { confirm = true } label: {
                    Label(chosen.isEmpty ? "Move to Trash" : "Move \(chosen.count) to Trash (\(Format.bytes(chosenSize)))",
                          systemImage: "trash")
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .disabled(chosen.isEmpty || working || message.isStreaming)
            }
            .padding(12)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        .confirmationDialog("Move \(chosen.count) items to the Trash?", isPresented: $confirm) {
            Button("Move to Trash") {
                working = true
                Task { await model.applyProposals(messageID: message.id); working = false }
            }
        } message: {
            Text(chosen.map { Format.tilde($0.path) }.prefix(8).joined(separator: "\n"))
        }
    }
}

struct ProposalRow: View {
    let proposal: CleanupProposal
    let status: ProposalStatus
    let selected: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            switch status {
            case .pending:
                Toggle("", isOn: Binding(get: { selected }, set: { _ in toggle() }))
                    .toggleStyle(.checkbox).labelsHidden()
            case .cleaned:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed, .blocked:
                Image(systemName: "nosign").foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(proposal.title ?? URL(fileURLWithPath: proposal.path).lastPathComponent).font(.body.weight(.medium))
                    SafetyBadge(text: (proposal.risk ?? "low").capitalized + " risk", color: Theme.riskColor(proposal.risk))
                }
                Text(Format.tilde(proposal.path))
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                if let r = proposal.reason { Text(r).font(.caption).foregroundStyle(.secondary) }
                switch status {
                case .blocked(let why): Text("Blocked by StorageSurf: \(why)").font(.caption).foregroundStyle(.orange)
                case .failed(let why): Text("Couldn't remove: \(why)").font(.caption).foregroundStyle(.orange)
                case .cleaned: Text("Moved to Trash").font(.caption).foregroundStyle(.green)
                case .pending: EmptyView()
                }
            }
            Spacer()
            if let s = proposal.sizeBytes { Text(Format.bytes(s)).monospacedDigit() }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { if status == .pending { toggle() } }
        .contextMenu { Button("Reveal in Finder") { revealInFinder(proposal.path) } }
        .opacity(status == .cleaned ? 0.6 : 1)
    }
}
