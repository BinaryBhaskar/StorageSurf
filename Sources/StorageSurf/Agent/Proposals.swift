import Foundation

/// A cleanup the assistant suggests. Nothing happens until the user approves it in the app.
struct CleanupProposal: Identifiable, Hashable, Decodable {
    var id: String { path }
    let path: String
    let title: String?
    let reason: String?
    let sizeBytes: Int64?
    let risk: String?

    enum CodingKeys: String, CodingKey { case path, title, reason, sizeBytes, risk, size }

    init(path: String, title: String?, reason: String?, sizeBytes: Int64?, risk: String?) {
        self.path = path; self.title = title; self.reason = reason; self.sizeBytes = sizeBytes; self.risk = risk
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        path = ((try c.decode(String.self, forKey: .path)) as NSString).expandingTildeInPath
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        risk = (try? c.decodeIfPresent(String.self, forKey: .risk))?.lowercased()
        if let n = try? c.decodeIfPresent(Int64.self, forKey: .sizeBytes) { sizeBytes = n }
        else if let n = try? c.decodeIfPresent(Double.self, forKey: .sizeBytes) { sizeBytes = Int64(n) }
        else if let n = try? c.decodeIfPresent(Int64.self, forKey: .size) { sizeBytes = n }
        else { sizeBytes = nil }
    }
}

enum ProposalParser {
    static let fence = "```storagesurf-actions"

    /// Extracts proposals from every complete action block in the text.
    static func proposals(in text: String) -> [CleanupProposal] {
        var result: [CleanupProposal] = []
        var seen = Set<String>()
        var rest = Substring(text)
        while let start = rest.range(of: fence) {
            let after = rest[start.upperBound...]
            guard let end = after.range(of: "```") else { break }
            let body = after[..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = body.data(using: .utf8) {
                let items = (try? JSONDecoder().decode([CleanupProposal].self, from: data))
                    ?? (try? JSONDecoder().decode(Wrapper.self, from: data))?.actions ?? []
                for p in items where !seen.contains(p.path) { seen.insert(p.path); result.append(p) }
            }
            rest = after[end.upperBound...]
        }
        return result
    }

    private struct Wrapper: Decodable { let actions: [CleanupProposal] }

    /// Text with action blocks removed (and an unfinished trailing block hidden while streaming).
    static func displayText(_ text: String) -> (text: String, buildingPlan: Bool) {
        var out = ""
        var rest = Substring(text)
        while let start = rest.range(of: fence) {
            out += rest[..<start.lowerBound]
            let after = rest[start.upperBound...]
            guard let end = after.range(of: "```") else {
                return (out.trimmingCharacters(in: .whitespacesAndNewlines), true)
            }
            rest = after[end.upperBound...]
        }
        out += rest
        return (out.trimmingCharacters(in: .whitespacesAndNewlines), false)
    }
}

enum AgentPrompt {
    static func preamble(mode: AgentMode, disk: DiskStats?, scan: [CategoryResult]) -> String {
        var ctx = ""
        if let d = disk {
            ctx += "Disk: \(Format.bytes(d.total)) total, \(Format.bytes(d.available)) available, \(Int(d.usedFraction * 100))% used.\n"
        }
        let top = scan.filter { $0.total > 0 }.sorted { $0.total > $1.total }
        if !top.isEmpty {
            ctx += "StorageSurf's latest scan of known cleanup locations:\n"
            for r in top.prefix(12) {
                ctx += "- \(r.category.name) [\(r.category.safety.label)]: \(Format.bytes(r.total)) at \(r.category.roots.joined(separator: ", "))\n"
            }
        }
        let tools: String
        switch mode {
        case .safe:
            tools = """
            You are in SAFE MODE. You can only run read-only commands: \(AgyService.readOnlyAllow.joined(separator: ", ")). \
            Run ONE simple command per call — no `;`, `&&`, `|`, `>`, subshells or scripts (they get blocked and end your turn). \
            Good examples: `du -sh ~/Library/Caches`, `du -d 1 -h ~/Library/Developer`, `ls -la ~/Downloads`, \
            `mdfind -onlyin ~ "kMDItemFSSize > 1000000000"`, `xcrun simctl list devices`. \
            You cannot delete, move or edit anything, so never try.
            """
        case .userConfig:
            tools = """
            You may run commands according to the user's agy settings. Even so, do NOT delete files yourself unless \
            the user explicitly tells you to; propose them instead so the user can approve them in the app.
            """
        }
        return """
        You are the cleanup assistant inside StorageSurf, a macOS app that frees up disk space. \
        Home folder: \(NSHomeDirectory()). macOS \(ProcessInfo.processInfo.operatingSystemVersionString).
        \(ctx)
        \(tools)

        To suggest removing things, end your reply with ONE fenced block in exactly this format:
        ```storagesurf-actions
        [{"path": "/absolute/path/to/item", "title": "Short label", "reason": "Why it is safe to remove", "sizeBytes": 123456789, "risk": "low"}]
        ```
        Rules for proposals: absolute paths only (no ~, no globs), each one a specific file or folder inside the home \
        folder that you verified exists. Be as specific as possible: vendor folders such as ~/Library/Caches/Google, \
        Adobe or JetBrains hold several independent apps, so propose each app's subfolder separately \
        (e.g. .../Caches/Google/Chrome and .../Caches/Google/AndroidStudio2026.2.1), never the vendor folder as a whole; risk is "low", "medium" or "high"; sizeBytes is your best measured estimate. \
        Approved items are moved to the Trash by the app. Prefer regenerable data (caches, build output, old \
        simulators, package-manager caches, old installers/DMGs). Never propose documents, photos, source code, \
        keychains, preferences, app support data or cloud-synced folders unless the user explicitly asks. \
        Keep replies short and scannable: a brief summary, then the block. Use sizes like "4.2 GB".

        User request:
        """
    }
}
