import Foundation

/// How safe it is to remove the contents of a category.
enum Safety: String, Codable, CaseIterable {
    case safe       // regenerated automatically (caches, logs, build output)
    case review     // probably fine, but look first (old downloads, simulators)
    case careful    // user data; only remove what you recognise

    var label: String {
        switch self {
        case .safe: return "Safe"
        case .review: return "Review"
        case .careful: return "Careful"
        }
    }
}

/// A group of locations StorageSurf knows how to clean.
struct CleanupCategory: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let detail: String
    let safety: Safety
    /// Folders whose *children* are offered for cleanup.
    let roots: [String]
    /// Only offer children not modified within this many days (nil = any age).
    var olderThanDays: Int? = nil
    /// Split vendor folders (Google, Adobe, JetBrains…) into their per-app subfolders.
    var splitVendors = false

    var rootURLs: [URL] {
        roots.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }
}

enum CategoryCatalog {
    /// Folders that hold several independent apps; each subfolder is listed on its own.
    static let vendorFolders: Set<String> = ["google", "adobe", "jetbrains", "microsoft", "mozilla",
                                             "bravesoftware", "firefox", "apple", "autodesk", "maxon",
                                             "blackmagic design", "unity", "epic", "opera software"]

    static let all: [CleanupCategory] = [
        CleanupCategory(id: "userCaches", name: "App Caches", symbol: "archivebox",
                        detail: "Cached data apps rebuild on demand (~/Library/Caches).",
                        safety: .safe, roots: ["~/Library/Caches"], splitVendors: true),
        CleanupCategory(id: "logs", name: "Logs & Crash Reports", symbol: "doc.text",
                        detail: "App logs and diagnostic reports.",
                        safety: .safe, roots: ["~/Library/Logs", "~/Library/Logs/DiagnosticReports"], splitVendors: true),
        CleanupCategory(id: "trash", name: "Trash", symbol: "trash",
                        detail: "Items already in your Trash. Removing these is permanent.",
                        safety: .safe, roots: ["~/.Trash"]),
        CleanupCategory(id: "xcodeDerived", name: "Xcode DerivedData", symbol: "hammer",
                        detail: "Build intermediates. Xcode regenerates them on the next build.",
                        safety: .safe, roots: ["~/Library/Developer/Xcode/DerivedData"]),
        CleanupCategory(id: "xcodeDeviceSupport", name: "Xcode Device Support", symbol: "iphone",
                        detail: "Debug symbols for devices you've connected. Re-downloaded when needed.",
                        safety: .safe, roots: ["~/Library/Developer/Xcode/iOS DeviceSupport",
                                               "~/Library/Developer/Xcode/watchOS DeviceSupport",
                                               "~/Library/Developer/Xcode/tvOS DeviceSupport",
                                               "~/Library/Developer/Xcode/visionOS DeviceSupport"]),
        CleanupCategory(id: "xcodeArchives", name: "Xcode Archives", symbol: "shippingbox",
                        detail: "Old app archives. Keep any you may need to re-symbolicate crashes.",
                        safety: .review, roots: ["~/Library/Developer/Xcode/Archives"]),
        CleanupCategory(id: "simulators", name: "Simulator Data", symbol: "ipad.and.iphone",
                        detail: "Simulator devices and their caches.",
                        safety: .review, roots: ["~/Library/Developer/CoreSimulator/Caches",
                                                 "~/Library/Developer/CoreSimulator/Devices"]),
        CleanupCategory(id: "gradle", name: "Gradle & Android Caches", symbol: "cube",
                        detail: "Gradle caches, wrappers and build daemons. Re-downloaded on next build.",
                        safety: .safe, roots: ["~/.gradle/caches", "~/.gradle/wrapper/dists",
                                               "~/.gradle/daemon", "~/.android/cache"]),
        CleanupCategory(id: "androidImages", name: "Android Emulator Images", symbol: "candybarphone",
                        detail: "SDK system images for emulators. Re-download any you need from the SDK Manager.",
                        safety: .review, roots: ["~/Library/Android/sdk/system-images"]),
        CleanupCategory(id: "packageCaches", name: "Package Manager Caches", symbol: "shippingbox.circle",
                        detail: "npm, Yarn, pnpm, pip, Homebrew, CocoaPods and Cargo download caches.",
                        safety: .safe, roots: ["~/.npm/_cacache", "~/Library/Caches/Yarn",
                                               "~/Library/pnpm/store", "~/Library/Caches/pip",
                                               "~/Library/Caches/Homebrew", "~/Library/Caches/CocoaPods",
                                               "~/.cargo/registry/cache", "~/.bun/install/cache"]),
        CleanupCategory(id: "downloads", name: "Old Downloads", symbol: "arrow.down.circle",
                        detail: "Files in Downloads you haven't touched in 30+ days.",
                        safety: .review, roots: ["~/Downloads"], olderThanDays: 30),
        CleanupCategory(id: "iosBackups", name: "iPhone & iPad Backups", symbol: "externaldrive.badge.timemachine",
                        detail: "Local device backups. Make sure you have a newer or iCloud backup first.",
                        safety: .careful, roots: ["~/Library/Application Support/MobileSync/Backup"]),
        CleanupCategory(id: "mailDownloads", name: "Mail Attachments", symbol: "paperclip",
                        detail: "Attachments Mail saved when you opened them.",
                        safety: .review, roots: ["~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"]),
    ]
}
