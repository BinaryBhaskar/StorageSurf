import Foundation

/// A model reported by `agy models`.
struct AgyModel: Identifiable, Hashable, Codable {
    let id: String          // e.g. gemini-4-hydrogen-high
    let displayName: String // e.g. Gemini 4 Hydrogen (High)

    /// "Gemini 4 Hydrogen" for "Gemini 4 Hydrogen (High)".
    var family: String {
        if let r = displayName.range(of: " (", options: .backwards), displayName.hasSuffix(")") {
            return String(displayName[..<r.lowerBound])
        }
        return displayName
    }
    /// "High" for "Gemini 4 Hydrogen (High)".
    var variant: String? {
        guard let r = displayName.range(of: " (", options: .backwards), displayName.hasSuffix(")") else { return nil }
        return String(displayName[r.upperBound..<displayName.index(before: displayName.endIndex)])
    }
}

enum AgyError: LocalizedError {
    case notInstalled
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .notInstalled: return "The agy CLI wasn't found. Install Antigravity CLI, or set its path in Settings."
        case .failed(let s): return s
        }
    }
}

/// How much the agent is allowed to do on its own.
enum AgentMode: String, CaseIterable, Identifiable {
    /// Read-only commands only; every deletion is a proposal the user approves in-app.
    case safe
    /// Uses the user's own agy settings (e.g. always-proceed). The agent may act directly.
    case userConfig
    var id: String { rawValue }
    var label: String {
        switch self {
        case .safe: return "Safe — agent proposes, you approve"
        case .userConfig: return "Use my agy settings"
        }
    }
}

enum AgyService {
    static let preferredModelHint = "gemini-4-hydrogen"

    /// Read-only commands the agent may run in Safe mode.
    static let readOnlyAllow: [String] = [
        "du", "df", "ls", "stat", "mdfind", "mdls", "file", "wc", "sw_vers", "sort", "head",
        "xcrun simctl list", "brew --cache", "brew cleanup -n", "brew cleanup --dry-run",
        "docker system df", "tmutil listlocalsnapshots", "diskutil info", "diskutil apfs list",
        "npm config get cache", "pod cache list",
    ]
    static let alwaysDeny: [String] = [
        "rm", "rmdir", "mv", "sudo", "srm", "find", "mkdir", "touch", "cp", "chmod", "chown", "ln",
        "dd", "truncate", "osascript", "python", "python3", "perl", "ruby", "node", "sh", "bash", "zsh",
        "xargs", "tmutil delete", "tmutil thinlocalsnapshots", "xcrun simctl delete",
        "xcrun simctl erase", "diskutil erase", "git clean", "trash", "curl", "wget",
    ]

    static var safeSettingsJSON: String {
        let settings: [String: Any] = [
            "toolPermission": "request-review",
            "allowNonWorkspaceAccess": true,
            "permissions": [
                "allow": readOnlyAllow.map { "command(\($0))" },
                "deny": alwaysDeny.map { "command(\($0))" },
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Locating the binary

    static func locate(customPath: String) -> URL? {
        let fm = FileManager.default
        let custom = (customPath as NSString).expandingTildeInPath
        if !custom.isEmpty, fm.isExecutableFile(atPath: custom) { return URL(fileURLWithPath: custom) }
        let candidates = ["/opt/homebrew/bin/agy", "/usr/local/bin/agy",
                          "~/.local/bin/agy", "~/.gemini/antigravity-cli/bin/agy", "~/bin/agy"]
        for c in candidates {
            let p = (c as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: p) { return URL(fileURLWithPath: p) }
        }
        // Ask a login shell (picks up the user's PATH when launched from Finder).
        if let out = try? runSync(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v agy"], timeout: 10),
           let line = out.split(separator: "\n").last.map(String.init), fm.isExecutableFile(atPath: line) {
            return URL(fileURLWithPath: line)
        }
        return nil
    }

    /// PATH for child processes; apps launched from Finder get a minimal one.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin",
                     (("~/.local/bin") as NSString).expandingTildeInPath]
        let current = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extra + [current]).joined(separator: ":")
        env["NO_COLOR"] = "1"
        return env
    }

    static func runSync(_ exe: URL, _ args: [String], timeout: TimeInterval) throws -> String {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.environment = environment
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let deadline = Date().addingTimeInterval(timeout)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if Date() > deadline { throw AgyError.failed("agy timed out") }
            throw AgyError.failed(msg.isEmpty ? "agy exited with status \(p.terminationStatus)" : msg)
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Models

    /// Parses `agy models` output: one `id<TAB>Display Name` per line.
    static func parseModels(_ output: String) -> [AgyModel] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2, !parts[0].isEmpty, !parts[0].contains(" ") else { return nil }
            return AgyModel(id: parts[0], displayName: parts[1])
        }
    }

    static func fetchModels(agy: URL) async throws -> [AgyModel] {
        try await Task.detached {
            let out = try runSync(agy, ["models"], timeout: 60)
            let models = parseModels(out)
            if models.isEmpty { throw AgyError.failed("agy returned no models. Are you signed in? Run `agy` once in Terminal.") }
            return models
        }.value
    }

    /// Picks Gemini 4 Hydrogen (High if available), else the first model.
    static func defaultModel(from models: [AgyModel]) -> AgyModel? {
        let hydrogen = models.filter { $0.id.lowercased().contains(preferredModelHint) }
        return hydrogen.first { $0.id.hasSuffix("-high") } ?? hydrogen.first ?? models.first
    }
}
