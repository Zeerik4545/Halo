import Foundation
import CryptoKit

enum DevAction: String, CaseIterable, Identifiable {
    case formatJSON = "Format JSON"
    case minifyJSON = "Minify JSON"
    case b64encode = "Base64 encode"
    case b64decode = "Base64 decode"
    case urlEncode = "URL encode"
    case urlDecode = "URL decode"
    case jwt = "Decode JWT"
    case timestamp = "Timestamp"
    case sha256 = "SHA-256"
    case uuid = "New UUID"
    var id: String { rawValue }
}

final class ToolboxModel: ObservableObject {
    @Published var input = "" { didSet { if input != oldValue { autoRun() } } }
    @Published private(set) var output = ""
    @Published private(set) var error: String?
    @Published private(set) var action: DevAction?

    func run(_ a: DevAction) {
        action = a
        switch Toolbox.run(a, input) {
        case .success(let s): output = s; error = nil
        case .failure(let e): output = ""; error = e.message
        }
    }

    private func autoRun() {
        if let a = Toolbox.detect(input) { run(a) }
        else if input.isEmpty { output = ""; error = nil; action = nil }
    }
}

struct ToolError: Error { let message: String }

enum Toolbox {
    /// Guess what was pasted.
    static func detect(_ raw: String) -> DevAction? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("eyJ"), s.split(separator: ".").count >= 2 { return .jwt }
        if s.hasPrefix("{") || s.hasPrefix("[") { return .formatJSON }
        if s.allSatisfy(\.isNumber), [10, 13].contains(s.count) { return .timestamp }
        if s.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) != nil { return .urlDecode }
        if s.count >= 8, s.count % 4 == 0, s.range(of: "^[A-Za-z0-9+/]+={0,2}$", options: .regularExpression) != nil,
           let d = Data(base64Encoded: s), String(data: d, encoding: .utf8) != nil { return .b64decode }
        return nil
    }

    static func run(_ a: DevAction, _ input: String) -> Result<String, ToolError> {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        switch a {
        case .uuid:
            return .success(UUID().uuidString.lowercased())
        case .timestamp:
            return timestamp(s)
        default:
            guard !s.isEmpty else { return .failure(ToolError(message: "Paste something first")) }
        }
        switch a {
        case .formatJSON, .minifyJSON:
            guard let d = s.data(using: .utf8) else { return .failure(ToolError(message: "Not text")) }
            do { _ = try JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) }
            catch { return .failure(ToolError(message: "Invalid JSON: " + jsonError(error))) }
            return .success(reformat(s, pretty: a == .formatJSON))
        case .b64encode:
            return .success(Data(input.utf8).base64EncodedString())
        case .b64decode:
            guard let d = base64Data(s) else { return .failure(ToolError(message: "Not valid Base64")) }
            return .success(String(data: d, encoding: .utf8) ?? "(binary data, \(d.count) bytes)")
        case .urlEncode:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+?/#")
            return .success(input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input)
        case .urlDecode:
            return .success(s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? s)
        case .jwt:
            return jwt(s)
        case .sha256:
            return .success(SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined())
        case .uuid, .timestamp:
            return .success("")
        }
    }

    // MARK: JSON

    /// Re-indents JSON without reordering keys (JSONSerialization would sort/shuffle them).
    static func reformat(_ s: String, pretty: Bool) -> String {
        var out = ""
        var indent = 0
        var inString = false
        var escaped = false
        let pad = { (n: Int) in String(repeating: "  ", count: n) }
        let chars = Array(s)
        for (i, c) in chars.enumerated() {
            if inString {
                out.append(c)
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
                continue
            }
            switch c {
            case "\"": inString = true; out.append(c)
            case " ", "\n", "\t", "\r": continue
            case "{", "[":
                out.append(c)
                // Keep empty {} and [] on one line.
                let next = chars[(i + 1)...].first { !$0.isWhitespace }
                if pretty, next != "}" && next != "]" { indent += 1; out += "\n" + pad(indent) }
                else if pretty { indent += 1 }
            case "}", "]":
                indent -= 1
                if pretty, let last = out.last, last != "{" && last != "[" { out += "\n" + pad(indent) }
                out.append(c)
            case ",": out.append(c); if pretty { out += "\n" + pad(indent) }
            case ":": out += pretty ? ": " : ":"
            default: out.append(c)
            }
        }
        return out
    }

    private static func jsonError(_ e: Error) -> String {
        let ns = e as NSError
        return (ns.userInfo[NSDebugDescriptionErrorKey] as? String) ?? ns.localizedDescription
    }

    // MARK: Base64 / JWT

    static func base64Data(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .filter { !$0.isWhitespace }
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }

    private static func jwt(_ s: String) -> Result<String, ToolError> {
        let parts = s.split(separator: ".").map(String.init)
        guard parts.count >= 2, let h = base64Data(parts[0]), let p = base64Data(parts[1]),
              let hs = String(data: h, encoding: .utf8), let ps = String(data: p, encoding: .utf8) else {
            return .failure(ToolError(message: "Not a valid JWT"))
        }
        var out = "// header\n" + reformat(hs, pretty: true) + "\n\n// payload\n" + reformat(ps, pretty: true)
        if let obj = (try? JSONSerialization.jsonObject(with: p)) as? [String: Any] {
            var notes: [String] = []
            for k in ["iat", "nbf", "exp"] {
                if let t = obj[k] as? Double {
                    let d = Date(timeIntervalSince1970: t)
                    var line = "\(k): " + d.formatted(date: .abbreviated, time: .standard)
                    if k == "exp" { line += d < Date() ? "  (EXPIRED)" : "  (valid)" }
                    notes.append(line)
                }
            }
            if !notes.isEmpty { out += "\n\n// times\n" + notes.joined(separator: "\n") }
        }
        return .success(out)
    }

    // MARK: Timestamps

    private static func timestamp(_ s: String) -> Result<String, ToolError> {
        let date: Date
        if s.isEmpty {
            date = Date()
        } else if let n = Double(s) {
            date = Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
        } else if let d = parseDate(s) {
            date = d
        } else {
            return .failure(ToolError(message: "Paste a Unix time or a date"))
        }
        let iso = ISO8601DateFormatter()
        let rel = RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
        return .success("""
        Unix (s)   \(Int(date.timeIntervalSince1970))
        Unix (ms)  \(Int64(date.timeIntervalSince1970 * 1000))
        UTC        \(iso.string(from: date))
        Local      \(date.formatted(date: .complete, time: .standard))
        Relative   \(rel)
        """)
    }

    private static func parseDate(_ s: String) -> Date? {
        let iso = ISO8601DateFormatter()
        for opts: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime],
                                                   [.withFullDate]] {
            iso.formatOptions = opts
            if let d = iso.date(from: s) { return d }
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd", "dd/MM/yyyy", "MMM d, yyyy"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
