import AppKit

/// Claude Code sessions, fed by Claude Code hooks through the `halo-hook` helper.
struct ClaudeSession: Identifiable {
    enum State { case idle, working, attention, done }
    let id: String
    var cwd: String
    var state: State = .idle
    var detail = ""
    var updated = Date()
    var workStarted: Date?
    var termBundle = ""
    var lastRun: TimeInterval = 0

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "Claude" : name
    }
}

final class ClaudeMonitor: ObservableObject {
    @Published private(set) var sessions: [ClaudeSession] = []
    /// Called after every change so the notch can pick its live activity.
    var onChange: (() -> Void)?
    var onFinished: ((ClaudeSession) -> Void)?
    var onAttention: ((ClaudeSession) -> Void)?
    private var sweep: Timer?

    var attention: ClaudeSession? { sessions.first { $0.state == .attention } }
    var working: [ClaudeSession] { sessions.filter { $0.state == .working } }

    func start() {
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("local.halo.claude"),
                                                            object: nil, queue: .main) { [weak self] n in
            self?.handle(n.userInfo as? [String: String] ?? [:])
        }
        // A session interrupted with Esc never sends Stop; don't leave it "working" forever.
        sweep = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            var changed = false
            for i in self.sessions.indices where self.sessions[i].state == .working
                && Date().timeIntervalSince(self.sessions[i].updated) > 600 {
                self.sessions[i].state = .idle
                self.sessions[i].detail = "No activity for a while"
                changed = true
            }
            self.sessions.removeAll { Date().timeIntervalSince($0.updated) > 6 * 3600 }
            if changed { self.onChange?() }
        }
    }

    private func handle(_ u: [String: String]) {
        guard let id = u["session_id"], let event = u["hook_event_name"] else { return }
        if event == "SessionEnd" {
            sessions.removeAll { $0.id == id }
            onChange?()
            return
        }
        var s = sessions.first { $0.id == id } ?? ClaudeSession(id: id, cwd: u["cwd"] ?? "")
        if let cwd = u["cwd"], !cwd.isEmpty { s.cwd = cwd }
        if let b = u["term_bundle"], !b.isEmpty { s.termBundle = b }
        s.updated = Date()

        switch event {
        case "UserPromptSubmit":
            s.state = .working
            s.workStarted = Date()
            s.detail = "Thinking…"
        case "PreToolUse":
            if s.workStarted == nil { s.workStarted = Date() }
            s.state = .working
            s.detail = Self.describe(u)
        case "PostToolUse":
            s.state = .working
            s.detail = "Thinking…"
        case "PermissionRequest":
            s.state = .attention
            s.detail = "Wants to use " + (u["tool_name"] ?? "a tool")
        case "Notification":
            let type = u["notification_type"] ?? ""
            let msg = u["message"] ?? ""
            if type == "permission_prompt" || msg.localizedCaseInsensitiveContains("permission") {
                s.state = .attention
                s.detail = msg.isEmpty ? "Needs your permission" : msg
            } else if ["elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(type) {
                s.state = .attention
                s.detail = msg.isEmpty ? "Has a question for you" : msg
            } else {
                return   // idle reminders etc.: nothing new to show
            }
        case "Stop":
            let took = s.workStarted.map { Date().timeIntervalSince($0) } ?? 0
            s.state = .done
            s.lastRun = took
            s.detail = took > 1 ? "Finished in " + Self.duration(took) : "Finished"
            s.workStarted = nil
        case "StopFailure":
            s.state = .done
            s.detail = "Stopped with an error"
            s.workStarted = nil
        case "SessionStart":
            if s.state != .working { s.state = .idle; s.detail = "Ready" }
        default:
            return
        }

        let wasAttention = sessions.first { $0.id == id }?.state == .attention
        sessions.removeAll { $0.id == id }
        sessions.insert(s, at: 0)
        if s.state == .attention && !wasAttention { onAttention?(s) }
        if s.state == .done { onFinished?(s) }
        onChange?()
    }

    func focus(_ s: ClaudeSession) {
        let ids = [s.termBundle, "com.apple.Terminal"].filter { !$0.isEmpty }
        for id in ids {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                app.activate()
                return
            }
        }
    }

    func dismiss(_ s: ClaudeSession) {
        sessions.removeAll { $0.id == s.id }
        onChange?()
    }

    private static func describe(_ u: [String: String]) -> String {
        let tool = u["tool_name"] ?? "tool"
        func file(_ p: String?) -> String { (p.map { ($0 as NSString).lastPathComponent }) ?? "" }
        switch tool {
        case "Read": return "Reading " + file(u["tool_file_path"])
        case "Edit", "MultiEdit": return "Editing " + file(u["tool_file_path"])
        case "Write": return "Writing " + file(u["tool_file_path"])
        case "Bash": return u["tool_description"] ?? ("$ " + (u["tool_command"] ?? ""))
        case "Grep", "Glob": return "Searching " + (u["tool_pattern"] ?? "")
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Agent", "Task": return "Running a subagent"
        default:
            if tool.hasPrefix("mcp__") { return "Using " + (tool.components(separatedBy: "__").dropFirst().first ?? tool) }
            return "Using " + tool
        }
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s / 60 % 60)m"
    }
}
