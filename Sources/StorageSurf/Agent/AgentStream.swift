import Foundation

/// One event decoded from `agy --output-format stream-json`.
enum AgentEvent: Equatable {
    case started(conversationID: String, model: String?)
    case textDelta(step: Int, text: String)
    case toolStarted(step: Int, name: String, summary: String)
    case toolFinished(step: Int, name: String, summary: String, output: String?, error: String?)
    case finished(conversationID: String?, response: String, status: String, denied: [String])
    case note(String)
}

enum AgentStreamParser {
    static func parse(line raw: String) -> AgentEvent? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        guard line.hasPrefix("{"),
              let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let event = obj["event"] as? String else {
            return .note(line)
        }
        switch event {
        case "init":
            let initObj = obj["init"] as? [String: Any]
            return .started(conversationID: obj["conversation_id"] as? String ?? "",
                            model: initObj?["model"] as? String)
        case "step_update":
            guard let s = obj["step_update"] as? [String: Any] else { return nil }
            let step = s["step_index"] as? Int ?? 0
            let type = s["step_type"] as? String ?? ""
            let state = s["state"] as? String ?? ""
            if type == "agent_response" {
                if let d = s["text_delta"] as? String, !d.isEmpty { return .textDelta(step: step, text: d) }
                return nil
            }
            if type == "tool" {
                let name = s["tool_name"] as? String ?? "tool"
                let info = s["tool_info"] as? [String: Any]
                let summary = summarize(params: info?["parameters"] as? [String: Any])
                if state == "ACTIVE" { return .toolStarted(step: step, name: name, summary: summary) }
                let err = (info?["error"] as? [String: Any])?["message"] as? String
                return .toolFinished(step: step, name: name, summary: summary,
                                     output: info?["output"] as? String, error: state == "ERROR" ? (err ?? "Failed") : nil)
            }
            return nil
        case "result":
            guard let r = obj["result"] as? [String: Any] else { return nil }
            let denied = (r["denied_actions"] as? [[String: Any]] ?? []).compactMap {
                ($0["display_name"] as? String) ?? ($0["action"] as? String)
            }
            return .finished(conversationID: r["conversation_id"] as? String,
                             response: r["response"] as? String ?? "",
                             status: r["status"] as? String ?? "",
                             denied: denied)
        default:
            return nil
        }
    }

    static func summarize(params: [String: Any]?) -> String {
        guard let p = params else { return "" }
        for key in ["CommandLine", "AbsolutePath", "Path", "DirectoryPath", "SearchPath", "Query", "Pattern", "Url"] {
            if let v = p[key] as? String, !v.isEmpty { return Format.tilde(v) }
        }
        return ""
    }
}

/// Splits streamed text into lines, holding back an incomplete trailing line.
struct LineBuffer {
    private var pending = Data()
    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let nl = pending.firstIndex(of: 0x0A) {
            lines.append(String(decoding: pending[pending.startIndex..<nl], as: UTF8.self))
            pending.removeSubrange(pending.startIndex...nl)
        }
        return lines
    }
    mutating func flush() -> [String] {
        defer { pending.removeAll() }
        return pending.isEmpty ? [] : [String(decoding: pending, as: UTF8.self)]
    }
}

/// Runs one turn of `agy -p … --output-format stream-json` and reports events.
final class AgentRun {
    private var process: Process?
    private var buffer = LineBuffer()
    private var stderrText = ""

    func start(agy: URL, prompt: String, model: String?, conversationID: String?, mode: AgentMode,
               onEvent: @escaping (AgentEvent) -> Void, onExit: @escaping (Int32, String) -> Void) throws {
        var args = ["-p", prompt, "--output-format", "stream-json", "--disable-slash-commands"]
        if let model, !model.isEmpty { args += ["--model", model] }
        if let conversationID, !conversationID.isEmpty { args += ["--conversation", conversationID] }
        if mode == .safe { args += ["--settings", AgyService.safeSettingsJSON] }

        let p = Process()
        p.executableURL = agy
        p.arguments = args
        p.environment = AgyService.environment
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err

        let lock = NSLock()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty else { return }
            lock.lock(); let lines = self.buffer.append(data); lock.unlock()
            for l in lines { if let e = AgentStreamParser.parse(line: l) { DispatchQueue.main.async { onEvent(e) } } }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty else { return }
            lock.lock(); self.stderrText += String(decoding: data, as: UTF8.self); lock.unlock()
        }
        p.terminationHandler = { [weak self] proc in
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            let rest = out.fileHandleForReading.readDataToEndOfFile()
            lock.lock()
            var lines = self?.buffer.append(rest) ?? []
            lines += self?.buffer.flush() ?? []
            let errText = self?.stderrText ?? ""
            lock.unlock()
            DispatchQueue.main.async {
                for l in lines { if let e = AgentStreamParser.parse(line: l) { onEvent(e) } }
                onExit(proc.terminationStatus, errText)
            }
        }
        try p.run()
        process = p
    }

    func cancel() {
        if let p = process, p.isRunning { p.interrupt(); DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if p.isRunning { p.terminate() } } }
    }
}
