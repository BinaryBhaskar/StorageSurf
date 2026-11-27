import Foundation

/// Decides whether a path may be removed. Every removal — from the UI or from the
/// assistant's proposals — goes through this check.
struct SafetyGuard {
    let home: String

    init(home: String = NSHomeDirectory()) {
        self.home = (home as NSString).standardizingPath
    }

    /// Folders that must never be removed themselves (their contents may be).
    private var protectedExact: Set<String> {
        let rel = ["", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public",
                   "Applications", "Library", "Library/Caches", "Library/Logs", "Library/Application Support",
                   "Library/Containers", "Library/Group Containers", "Library/Developer",
                   "Library/Developer/Xcode", "Library/Developer/CoreSimulator", ".Trash", ".gradle",
                   ".npm", ".config", "Library/Mobile Documents", "Library/CloudStorage"]
        return Set(rel.map { $0.isEmpty ? home : home + "/" + $0 })
    }

    /// Trees that must never be touched at all.
    private var protectedTrees: [String] {
        ["Library/Keychains", "Library/Preferences", "Library/Mail", "Library/Messages",
         "Library/Photos", "Library/Accounts", "Library/Cookies", "Library/Safari",
         "Library/Mobile Documents", "Library/CloudStorage", "Library/Group Containers",
         ".ssh", ".gnupg", ".config", ".aws", ".kube", ".docker/config.json",
         "Pictures/Photos Library.photoslibrary", "Music/Music", ".gemini"]
            .map { home + "/" + $0 }
    }

    enum Verdict: Equatable {
        case allowed
        case denied(String)
    }

    func check(_ rawPath: String) -> Verdict {
        let expanded = (rawPath as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return .denied("Not an absolute path") }
        let path = (expanded as NSString).standardizingPath
        let resolved = (path as NSString).resolvingSymlinksInPath

        for p in [path, resolved] {
            guard p == home || p.hasPrefix(home + "/") else {
                return .denied("Outside your home folder")
            }
            if protectedExact.contains(p) { return .denied("Protected folder") }
            for tree in protectedTrees where p == tree || p.hasPrefix(tree + "/") {
                return .denied("Protected location (\(Format.tilde(tree)))")
            }
        }
        guard FileManager.default.fileExists(atPath: path) else { return .denied("Doesn't exist") }
        return .allowed
    }
}

struct CleanupOutcome {
    var removed: [String] = []
    var freed: Int64 = 0
    var failures: [(path: String, reason: String)] = []
}

enum Cleaner {
    /// Moves items to the Trash (recoverable). Items already inside ~/.Trash are deleted permanently.
    static func clean(_ items: [(path: String, size: Int64)], guard g: SafetyGuard = SafetyGuard()) -> CleanupOutcome {
        var out = CleanupOutcome()
        let fm = FileManager.default
        let trash = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        for item in items {
            let path = ((item.path as NSString).expandingTildeInPath as NSString).standardizingPath
            if case .denied(let why) = g.check(path) {
                out.failures.append((path, why))
                continue
            }
            do {
                if path.hasPrefix(trash + "/") {
                    try fm.removeItem(atPath: path)
                } else {
                    try fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                }
                out.removed.append(path)
                out.freed += item.size
            } catch {
                out.failures.append((path, error.localizedDescription))
            }
        }
        return out
    }
}
