import Foundation

struct ScannedItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let modified: Date?
    let isDirectory: Bool
    /// Vendor folder this item was split out of (e.g. "Google" for Google/Chrome).
    var group: String? = nil

    var name: String { group.map { "\($0) › \(url.lastPathComponent)" } ?? url.lastPathComponent }
}

struct CategoryResult: Identifiable {
    var id: String { category.id }
    let category: CleanupCategory
    var items: [ScannedItem]
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct DiskStats {
    let total: Int64
    let available: Int64
    let purgeable: Int64
    var used: Int64 { total - available }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DiskStats? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey,
                                         .volumeAvailableCapacityKey,
                                         .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? url.resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity else { return nil }
        let plain = Int64(v.volumeAvailableCapacity ?? 0)
        let important = v.volumeAvailableCapacityForImportantUsage ?? plain
        return DiskStats(total: Int64(total), available: important, purgeable: max(0, important - plain))
    }
}

enum Scanner {
    private static let sizeKeys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                                     .isDirectoryKey, .isSymbolicLinkKey,
                                                     .contentModificationDateKey]

    /// Allocated size of a file or folder, not following symlinks.
    static func size(of url: URL, cancel: () -> Bool = { false }) -> Int64 {
        guard let v = try? url.resourceValues(forKeys: Set(sizeKeys)) else { return 0 }
        if v.isSymbolicLink == true { return 0 }
        if v.isDirectory != true {
            return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: sizeKeys,
                                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        var n = 0
        for case let f as URL in e {
            n += 1
            if n % 2000 == 0 && cancel() { break }
            guard let fv = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                                           .isDirectoryKey, .isSymbolicLinkKey]) else { continue }
            if fv.isSymbolicLink == true || fv.isDirectory == true { continue }
            total += Int64(fv.totalFileAllocatedSize ?? fv.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// Lists the direct children of each root with their sizes.
    static func scan(_ category: CleanupCategory) -> CategoryResult {
        let fm = FileManager.default
        var items: [ScannedItem] = []
        var seen = Set<String>()
        let cutoff = category.olderThanDays.map { Date().addingTimeInterval(-Double($0) * 86_400) }
        let rootPaths = Set(category.rootURLs.map { $0.standardizedFileURL.path })

        func add(_ child: URL, group: String?) {
            let path = child.standardizedFileURL.path
            // Skip nested roots (e.g. DiagnosticReports inside Logs) and dupes.
            if rootPaths.contains(path) || seen.contains(path) { return }
            if child.lastPathComponent == ".DS_Store" || child.lastPathComponent == ".localized" { return }
            seen.insert(path)
            let v = try? child.resourceValues(forKeys: Set(sizeKeys))
            if v?.isSymbolicLink == true { return }
            if let cutoff, let m = v?.contentModificationDate, m > cutoff { return }
            let s = size(of: child)
            guard s > 0 else { return }
            items.append(ScannedItem(url: child, size: s, modified: v?.contentModificationDate,
                                     isDirectory: v?.isDirectory ?? false, group: group))
        }

        for root in category.rootURLs {
            guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: sizeKeys,
                                                              options: []) else { continue }
            for child in children {
                let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if category.splitVendors, isDir,
                   CategoryCatalog.vendorFolders.contains(child.lastPathComponent.lowercased()),
                   let apps = try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: sizeKeys, options: []) {
                    seen.insert(child.standardizedFileURL.path)
                    for app in apps { add(app, group: child.lastPathComponent) }
                } else {
                    add(child, group: nil)
                }
            }
        }
        items.sort { $0.size > $1.size }
        return CategoryResult(category: category, items: items)
    }

    /// Large files in the home folder via Spotlight (fast), falling back to nothing if Spotlight is off.
    static func largeFiles(minBytes: Int64) -> [ScannedItem] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-onlyin", NSHomeDirectory(), "kMDItemFSSize > \(minBytes)"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let paths = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        var items: [ScannedItem] = []
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard let v = try? url.resourceValues(forKeys: Set(sizeKeys)),
                  v.isDirectory != true, v.isSymbolicLink != true else { continue }
            // Skip files inside app bundles / packages and system-ish library data.
            if path.contains(".app/") || path.contains("/Library/Group Containers/") { continue }
            let s = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard s >= minBytes else { continue }
            items.append(ScannedItem(url: url, size: s, modified: v.contentModificationDate, isDirectory: false))
        }
        return items.sorted { $0.size > $1.size }
    }
}

enum Format {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
    static func relative(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
    static func tilde(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
