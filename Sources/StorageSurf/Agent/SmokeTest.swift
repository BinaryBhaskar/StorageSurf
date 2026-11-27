import Foundation

/// `StorageSurf --agent-smoke "<prompt>"` runs one Safe-mode assistant turn in the terminal and exits.
/// Exercises the same agy invocation, stream parsing and proposal checks as the chat UI.
enum SmokeTest {
    static func run(prompt: String) -> Never {
        guard let agy = AgyService.locate(customPath: UserDefaults.standard.string(forKey: "agyPath") ?? "") else {
            print("agy not found"); exit(1)
        }
        let models = (try? AgyService.parseModels(AgyService.runSync(agy, ["models"], timeout: 60))) ?? []
        let model = AgyService.defaultModel(from: models)?.id ?? ""
        print("agy: \(agy.path)\nmodels: \(models.map(\.id).joined(separator: ", "))\nusing: \(model)\n")
        let scan = CategoryCatalog.all.prefix(4).map { Scanner.scan($0) }
        let full = AgentPrompt.preamble(mode: .safe, disk: DiskStats.current(), scan: Array(scan)) + "\n" + prompt
        var text = ""
        let run = AgentRun()
        do {
            try run.start(agy: agy, prompt: full, model: model, conversationID: nil, mode: .safe, onEvent: { e in
                switch e {
                case .textDelta(_, let t): text += t
                case .toolStarted(_, let n, let s): print("▶︎ \(n): \(s)")
                case .toolFinished(_, _, let s, _, let err): print(err == nil ? "  ✓ \(s)" : "  ✗ \(s) — \(err!.prefix(120))")
                case .finished(let cid, _, let st, let denied): print("result: \(st) conv=\(cid ?? "") denied=\(denied)")
                case .started(let cid, let m): print("started conv=\(cid) model=\(m ?? "")")
                case .note(let n): print("note: \(n.prefix(200))")
                }
            }, onExit: { status, _ in
                print("\n--- reply (display) ---\n\(ProposalParser.displayText(text).text)\n")
                let g = SafetyGuard()
                for p in ProposalParser.proposals(in: text) {
                    print("PROPOSAL \(p.path) \(Format.bytes(p.sizeBytes ?? 0)) risk=\(p.risk ?? "-") guard=\(g.check(p.path))")
                }
                exit(status)
            })
        } catch { print("failed: \(error)"); exit(1) }
        RunLoop.main.run()
        exit(0)
    }
}
