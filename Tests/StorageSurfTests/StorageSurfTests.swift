import XCTest
@testable import StorageSurf

final class SafetyGuardTests: XCTestCase {
    var home: String!
    var g: SafetyGuard!

    override func setUpWithError() throws {
        home = NSTemporaryDirectory() + "ss-home-\(UUID().uuidString)"
        let fm = FileManager.default
        for d in ["Library/Caches/com.example", "Library/Keychains", "Documents/notes", ".ssh", "Downloads"] {
            try fm.createDirectory(atPath: home + "/" + d, withIntermediateDirectories: true)
        }
        fm.createFile(atPath: home + "/Downloads/old.dmg", contents: Data([1]))
        g = SafetyGuard(home: home)
        home = (home as NSString).standardizingPath
    }

    func testAllowsCacheChildAndDownloadFile() {
        XCTAssertEqual(g.check(home + "/Library/Caches/com.example"), .allowed)
        XCTAssertEqual(g.check(home + "/Downloads/old.dmg"), .allowed)
    }

    func testBlocksProtectedFolders() {
        XCTAssertNotEqual(g.check(home), .allowed)
        XCTAssertNotEqual(g.check(home + "/Library/Caches"), .allowed)
        XCTAssertNotEqual(g.check(home + "/Documents"), .allowed)
        XCTAssertNotEqual(g.check(home + "/Library/Keychains"), .allowed)
        XCTAssertNotEqual(g.check(home + "/.ssh"), .allowed)
    }

    func testBlocksOutsideHomeAndTraversal() {
        XCTAssertNotEqual(g.check("/System/Library"), .allowed)
        XCTAssertNotEqual(g.check(home + "/Library/Caches/../Keychains"), .allowed)
        XCTAssertNotEqual(g.check(home + "/../"), .allowed)
        XCTAssertNotEqual(g.check("relative/path"), .allowed)
    }

    func testBlocksSymlinkEscapingHome() throws {
        let link = home + "/Downloads/escape"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/usr")
        XCTAssertNotEqual(g.check(link), .allowed)
    }

    func testMissingPath() {
        XCTAssertEqual(g.check(home + "/Downloads/nope"), .denied("Doesn't exist"))
    }
}

final class ParserTests: XCTestCase {
    func testModels() {
        let out = "Fetching available models...\ngemini-4-hydrogen-high\tGemini 4 Hydrogen (High)\ngemini-3.8-flash-low\tGemini 3.8 Flash (Low)\nclaude-sonnet-4-6\tClaude Sonnet 4.6 (Thinking)\n"
        let m = AgyService.parseModels(out)
        XCTAssertEqual(m.map(\.id), ["gemini-4-hydrogen-high", "gemini-3.8-flash-low", "claude-sonnet-4-6"])
        XCTAssertEqual(m[0].family, "Gemini 4 Hydrogen")
        XCTAssertEqual(m[0].variant, "High")
        XCTAssertEqual(AgyService.defaultModel(from: m)?.id, "gemini-4-hydrogen-high")
    }

    func testDefaultModelFallsBack() {
        let m = [AgyModel(id: "future-model", displayName: "Future"), AgyModel(id: "gemini-4-hydrogen-low", displayName: "H (Low)")]
        XCTAssertEqual(AgyService.defaultModel(from: m)?.id, "gemini-4-hydrogen-low")
        XCTAssertEqual(AgyService.defaultModel(from: [m[0]])?.id, "future-model")
    }

    func testStreamEvents() {
        let initLine = #"{"event":"init","conversation_id":"abc","init":{"model":"gemini-4-hydrogen-medium"}}"#
        XCTAssertEqual(AgentStreamParser.parse(line: initLine), .started(conversationID: "abc", model: "gemini-4-hydrogen-medium"))
        let delta = #"{"event":"step_update","step_update":{"step_index":3,"state":"ACTIVE","step_type":"agent_response","text_delta":"Hi"}}"#
        XCTAssertEqual(AgentStreamParser.parse(line: delta), .textDelta(step: 3, text: "Hi"))
        let tool = #"{"event":"step_update","step_update":{"step_index":2,"state":"ERROR","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"rm x"},"error":{"message":"denied"}}}}"#
        XCTAssertEqual(AgentStreamParser.parse(line: tool), .toolFinished(step: 2, name: "run_command", summary: "rm x", output: nil, error: "denied"))
        let result = #"{"event":"result","result":{"conversation_id":"abc","status":"SUCCESS","response":"done","denied_actions":[{"action":"command","display_name":"Bash"}]}}"#
        XCTAssertEqual(AgentStreamParser.parse(line: result), .finished(conversationID: "abc", response: "done", status: "SUCCESS", denied: ["Bash"]))
        XCTAssertEqual(AgentStreamParser.parse(line: "jetski: note"), .note("jetski: note"))
    }

    func testLineBuffer() {
        var b = LineBuffer()
        XCTAssertEqual(b.append(Data("ab\ncd".utf8)), ["ab"])
        XCTAssertEqual(b.append(Data("e\n".utf8)), ["cde"])
        XCTAssertEqual(b.append(Data("tail".utf8)), [])
        XCTAssertEqual(b.flush(), ["tail"])
    }

    func testProposals() {
        let text = """
        Here's what I found.
        ```storagesurf-actions
        [{"path": "~/Library/Caches/com.foo", "title": "Foo cache", "reason": "Regenerated", "sizeBytes": 1200000000, "risk": "LOW"},
         {"path": "/Users/x/Downloads/a.dmg", "sizeBytes": 3.5e9}]
        ```
        """
        let p = ProposalParser.proposals(in: text)
        XCTAssertEqual(p.count, 2)
        XCTAssertEqual(p[0].path, NSHomeDirectory() + "/Library/Caches/com.foo")
        XCTAssertEqual(p[0].risk, "low")
        XCTAssertEqual(p[1].sizeBytes, 3_500_000_000)
        XCTAssertEqual(ProposalParser.displayText(text).text, "Here's what I found.")
    }

    func testDisplayTextHidesUnfinishedBlock() {
        let r = ProposalParser.displayText("Summary\n```storagesurf-actions\n[{\"pa")
        XCTAssertEqual(r.text, "Summary")
        XCTAssertTrue(r.buildingPlan)
    }

    func testSafeSettingsIsValidJSON() throws {
        let obj = try JSONSerialization.jsonObject(with: Data(AgyService.safeSettingsJSON.utf8)) as? [String: Any]
        XCTAssertEqual(obj?["toolPermission"] as? String, "request-review")
        let perms = obj?["permissions"] as? [String: [String]]
        XCTAssertTrue(perms?["deny"]?.contains("command(rm)") ?? false)
        XCTAssertFalse(perms?["allow"]?.contains("command(find)") ?? true)
    }
}

final class ScannerTests: XCTestCase {
    func testVendorFoldersAreSplitPerApp() throws {
        let root = NSTemporaryDirectory() + "ss-caches-\(UUID().uuidString)"
        let fm = FileManager.default
        for d in ["Google/Chrome", "Google/AndroidStudio2026.2.1", "com.example.app"] {
            try fm.createDirectory(atPath: root + "/" + d, withIntermediateDirectories: true)
            fm.createFile(atPath: root + "/" + d + "/blob", contents: Data(repeating: 1, count: 10_000))
        }
        let cat = CleanupCategory(id: "t", name: "T", symbol: "x", detail: "", safety: .safe,
                                  roots: [root], splitVendors: true)
        let names = Set(Scanner.scan(cat).items.map(\.name))
        XCTAssertEqual(names, ["Google › Chrome", "Google › AndroidStudio2026.2.1", "com.example.app"])

        let unsplit = CleanupCategory(id: "u", name: "U", symbol: "x", detail: "", safety: .safe, roots: [root])
        XCTAssertEqual(Set(Scanner.scan(unsplit).items.map(\.name)), ["Google", "com.example.app"])
    }
}
