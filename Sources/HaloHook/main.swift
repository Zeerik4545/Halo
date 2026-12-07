// Claude Code hook → Halo. Reads the hook's JSON on stdin and posts a distributed
// notification that Halo listens for. Prints nothing, always exits 0, never blocks Claude.
import Foundation

var info: [String: String] = [:]
let data = FileHandle.standardInput.readDataToEndOfFile()
if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
    for k in ["session_id", "cwd", "hook_event_name", "tool_name", "message", "notification_type", "reason"] {
        if let v = obj[k] as? String { info[k] = String(v.prefix(300)) }
    }
    if let ti = obj["tool_input"] as? [String: Any] {
        for k in ["file_path", "command", "description", "pattern", "url", "query", "subagent_type"] {
            if let v = ti[k] as? String { info["tool_" + k] = String(v.prefix(200)) }
        }
    }
}
let env = ProcessInfo.processInfo.environment
info["term_bundle"] = env["__CFBundleIdentifier"] ?? ""
info["term_program"] = env["TERM_PROGRAM"] ?? ""

DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("local.halo.claude"), object: nil, userInfo: info, deliverImmediately: true)
exit(0)
