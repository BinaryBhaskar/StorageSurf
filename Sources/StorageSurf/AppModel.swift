import Foundation
import Observation
import SwiftUI

enum ToolState { case running, done, failed }

struct ToolStep: Identifiable, Hashable {
    let id = UUID()
    let step: Int
    let name: String
    var summary: String
    var state: ToolState
    var output: String?
    var error: String?
}

enum Segment: Identifiable, Hashable {
    case text(id: UUID, step: Int, String)
    case tool(ToolStep)
    var id: UUID {
        switch self {
        case .text(let id, _, _): return id
        case .tool(let t): return t.id
        }
    }
}

enum ProposalStatus: Hashable { case pending, cleaned, failed(String), blocked(String) }

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var segments: [Segment] = []
    var isStreaming = false
    var error: String?
    var notes: [String] = []
    var proposals: [CleanupProposal] = []
    var proposalStatus: [String: ProposalStatus] = [:]
    var selected: Set<String> = []
    var model: String?

    var fullText: String {
        segments.compactMap { if case .text(_, _, let t) = $0 { return t } else { return nil } }.joined()
    }
}

@MainActor
@Observable
final class AppModel {
    // Disk + scan
    var disk: DiskStats? = DiskStats.current()
    var results: [CategoryResult] = []
    var isScanning = false
    var lastScan: Date?
    var selection: Set<String> = []       // paths selected in Clean Up
    var largeFiles: [ScannedItem] = []
    var largeSelection: Set<String> = []
    var isFindingLarge = false
    var largeThreshold: Int64 = 500_000_000
    var lastOutcome: String?
    var freedThisSession: Int64 = 0

    // Agent
    var agyURL: URL?
    var models: [AgyModel] = []
    var modelsError: String?
    var isLoadingModels = false
    var messages: [ChatMessage] = []
    var conversationID: String?
    var isRunning = false
    private var run: AgentRun?

    private let defaults = UserDefaults.standard
    var agyPath: String {
        get { defaults.string(forKey: "agyPath") ?? "" }
        set { defaults.set(newValue, forKey: "agyPath") }
    }
    private var cachedModelsJSON: String {
        get { defaults.string(forKey: "cachedModels") ?? "" }
        set { defaults.set(newValue, forKey: "cachedModels") }
    }

    var selectedModel: String = "" {
        didSet { defaults.set(selectedModel, forKey: "selectedModel") }
    }
    var mode: AgentMode = .safe {
        didSet { defaults.set(mode.rawValue, forKey: "agentMode") }
    }

    init() {
        mode = AgentMode(rawValue: defaults.string(forKey: "agentMode") ?? "") ?? .safe
        if let data = cachedModelsJSON.data(using: .utf8),
           let cached = try? JSONDecoder().decode([AgyModel].self, from: data) { models = cached }
        selectedModel = defaults.string(forKey: "selectedModel") ?? ""
        if selectedModel.isEmpty, let d = AgyService.defaultModel(from: models) { selectedModel = d.id }
    }

    // MARK: Scanning

    func refreshDisk() { disk = DiskStats.current() }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        refreshDisk()
        let cats = CategoryCatalog.all
        results = cats.map { CategoryResult(category: $0, items: []) }
        await withTaskGroup(of: CategoryResult.self) { group in
            for c in cats { group.addTask { Scanner.scan(c) } }
            for await r in group {
                if let i = results.firstIndex(where: { $0.id == r.id }) { results[i] = r }
            }
        }
        results.sort { $0.total > $1.total }
        // Drop selections that no longer exist.
        let all = Set(results.flatMap { $0.items.map(\.id) })
        selection = selection.intersection(all)
        lastScan = Date()
        isScanning = false
    }

    var scanTotal: Int64 { results.reduce(0) { $0 + $1.total } }
    var safeTotal: Int64 { results.filter { $0.category.safety == .safe }.reduce(0) { $0 + $1.total } }

    func findLargeFiles() async {
        isFindingLarge = true
        let min = largeThreshold
        largeFiles = await Task.detached { Scanner.largeFiles(minBytes: min) }.value
        largeSelection = largeSelection.intersection(Set(largeFiles.map(\.id)))
        isFindingLarge = false
    }

    // MARK: Cleaning

    func size(ofPath path: String) -> Int64 {
        for r in results { if let i = r.items.first(where: { $0.id == path }) { return i.size } }
        if let i = largeFiles.first(where: { $0.id == path }) { return i.size }
        return 0
    }

    @discardableResult
    func clean(paths: [String]) async -> CleanupOutcome {
        let items = paths.map { ($0, size(ofPath: $0)) }
        let outcome = await Task.detached { Cleaner.clean(items) }.value
        finish(outcome)
        let removed = Set(outcome.removed)
        selection.subtract(removed)
        largeSelection.subtract(removed)
        for i in results.indices { results[i].items.removeAll { removed.contains($0.id) } }
        largeFiles.removeAll { removed.contains($0.id) }
        return outcome
    }

    private func finish(_ o: CleanupOutcome) {
        freedThisSession += o.freed
        refreshDisk()
        var msg = "Moved \(o.removed.count) item\(o.removed.count == 1 ? "" : "s") to the Trash"
        if o.freed > 0 { msg += " (\(Format.bytes(o.freed)))" }
        if !o.failures.isEmpty { msg += " · \(o.failures.count) skipped: " + o.failures.prefix(2).map { "\(Format.tilde($0.path)) — \($0.reason)" }.joined(separator: "; ") }
        lastOutcome = msg
    }

    // MARK: agy

    func setUpAgent() async {
        agyURL = await Task.detached { [agyPath] in AgyService.locate(customPath: agyPath) }.value
        await loadModels()
    }

    func loadModels() async {
        guard let agy = agyURL else { modelsError = AgyError.notInstalled.localizedDescription; return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        do {
            let fetched = try await AgyService.fetchModels(agy: agy)
            models = fetched
            modelsError = nil
            if let data = try? JSONEncoder().encode(fetched) { cachedModelsJSON = String(decoding: data, as: UTF8.self) }
            if !fetched.contains(where: { $0.id == selectedModel }), let d = AgyService.defaultModel(from: fetched) {
                selectedModel = d.id
            }
        } catch {
            modelsError = error.localizedDescription
        }
    }

    var selectedModelName: String {
        models.first { $0.id == selectedModel }?.displayName ?? (selectedModel.isEmpty ? "Choose model" : selectedModel)
    }

    func newChat() {
        stop()
        messages = []
        conversationID = nil
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }
        guard let agy = agyURL else {
            var m = ChatMessage(role: .assistant); m.error = AgyError.notInstalled.localizedDescription
            messages.append(ChatMessage(role: .user, segments: [.text(id: UUID(), step: 0, trimmed)]))
            messages.append(m)
            return
        }
        messages.append(ChatMessage(role: .user, segments: [.text(id: UUID(), step: 0, trimmed)]))
        var reply = ChatMessage(role: .assistant)
        reply.isStreaming = true
        reply.model = selectedModelName
        messages.append(reply)
        let replyID = reply.id

        let prompt = conversationID == nil
            ? AgentPrompt.preamble(mode: mode, disk: disk, scan: results) + "\n" + trimmed
            : trimmed

        let r = AgentRun()
        run = r
        isRunning = true
        do {
            try r.start(agy: agy, prompt: prompt, model: selectedModel, conversationID: conversationID, mode: mode,
                        onEvent: { [weak self] e in self?.handle(e, replyID: replyID) },
                        onExit: { [weak self] status, stderr in self?.exited(status, stderr, replyID: replyID) })
        } catch {
            update(replyID) { $0.error = error.localizedDescription; $0.isStreaming = false }
            isRunning = false
        }
    }

    func stop() {
        run?.cancel()
    }

    private func update(_ id: UUID, _ f: (inout ChatMessage) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        f(&messages[i])
    }

    private func handle(_ e: AgentEvent, replyID: UUID) {
        switch e {
        case .started(let cid, _):
            if !cid.isEmpty { conversationID = cid }
        case .textDelta(let step, let t):
            update(replyID) { m in
                if case .text(let id, let s, let existing)? = m.segments.last, s == step {
                    m.segments[m.segments.count - 1] = .text(id: id, step: s, existing + t)
                } else {
                    m.segments.append(.text(id: UUID(), step: step, t))
                }
            }
        case .toolStarted(let step, let name, let summary):
            update(replyID) { $0.segments.append(.tool(ToolStep(step: step, name: name, summary: summary, state: .running))) }
        case .toolFinished(let step, let name, let summary, let output, let error):
            update(replyID) { m in
                if let i = m.segments.lastIndex(where: { if case .tool(let t) = $0 { return t.step == step } else { return false } }),
                   case .tool(var t) = m.segments[i] {
                    t.state = error == nil ? .done : .failed
                    t.output = output; t.error = error
                    if !summary.isEmpty { t.summary = summary }
                    m.segments[i] = .tool(t)
                } else {
                    m.segments.append(.tool(ToolStep(step: step, name: name, summary: summary,
                                                     state: error == nil ? .done : .failed, output: output, error: error)))
                }
            }
        case .finished(let cid, let response, let status, let denied):
            if let cid, !cid.isEmpty { conversationID = cid }
            update(replyID) { m in
                if m.fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !response.isEmpty {
                    m.segments.append(.text(id: UUID(), step: Int.max, response))
                }
                if !denied.isEmpty {
                    m.notes.append(self.mode == .safe
                        ? "Blocked a command that isn't read-only (Safe mode). Ask a follow-up to continue."
                        : "agy blocked an action: \(denied.joined(separator: ", ")).")
                }
                if status != "SUCCESS" && !status.isEmpty { m.notes.append("Finished with status \(status).") }
            }
        case .note(let line):
            if line.lowercased().contains("auto-denied") || line.lowercased().contains("permission") { return } // covered by denied notes
            update(replyID) { $0.notes.append(line) }
        }
    }

    private func exited(_ status: Int32, _ stderr: String, replyID: UUID) {
        isRunning = false
        run = nil
        update(replyID) { m in
            m.isStreaming = false
            let proposals = ProposalParser.proposals(in: m.fullText)
            m.proposals = proposals
            let g = SafetyGuard()
            for p in proposals {
                if case .denied(let why) = g.check(p.path) { m.proposalStatus[p.path] = .blocked(why) }
                else { m.proposalStatus[p.path] = .pending; if p.risk != "high" { m.selected.insert(p.path) } }
            }
            if status != 0 && m.fullText.isEmpty && m.error == nil {
                let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                m.error = status == 2 || status == 15 ? "Stopped." : (err.isEmpty ? "agy exited with status \(status)." : String(err.suffix(600)))
            }
        }
    }

    func toggleProposal(_ path: String, in messageID: UUID) {
        update(messageID) { m in
            if m.selected.contains(path) { m.selected.remove(path) } else { m.selected.insert(path) }
        }
    }

    func applyProposals(messageID: UUID) async {
        guard let m = messages.first(where: { $0.id == messageID }) else { return }
        let chosen = m.proposals.filter { m.selected.contains($0.path) && m.proposalStatus[$0.path] == .pending }
        guard !chosen.isEmpty else { return }
        let items = chosen.map { ($0.path, $0.sizeBytes ?? 0) }
        let outcome = await Task.detached { Cleaner.clean(items) }.value
        finish(outcome)
        update(messageID) { m in
            for p in outcome.removed { m.proposalStatus[p] = .cleaned; m.selected.remove(p) }
            for f in outcome.failures { m.proposalStatus[f.path] = .failed(f.reason) }
        }
    }
}
