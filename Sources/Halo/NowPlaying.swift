import AppKit

enum PlayerApp: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Music" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }
}

struct TrackInfo: Equatable {
    var app: PlayerApp
    var playing: Bool
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var artURL: String
}

/// Reads Spotify / Apple Music over AppleScript (macOS no longer lets apps read system-wide Now Playing).
final class NowPlaying: ObservableObject {
    @Published private(set) var info: TrackInfo?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var positionDate = Date()
    var onActiveChange: ((Bool) -> Void)?

    private let q = DispatchQueue(label: "local.halo.applescript")
    private var scripts: [String: NSAppleScript] = [:]   // only touched on q
    private var artKey = ""
    private var timer: Timer?
    private var busy = false
    private let sep = "|~|"

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
    }

    func elapsed(at date: Date) -> Double {
        guard let i = info else { return 0 }
        let e = i.position + (i.playing ? date.timeIntervalSince(positionDate) : 0)
        return max(0, min(i.duration, e))
    }

    // MARK: Controls
    func playPause() {
        guard var i = info else { return }
        i.position = elapsed(at: Date())
        i.playing.toggle()
        info = i
        positionDate = Date()
        onActiveChange?(i.playing)
        send("playpause", to: i.app)
    }
    func next() { if let a = info?.app { send("next track", to: a) } }
    func previous() { if let a = info?.app { send("previous track", to: a) } }
    func seek(to fraction: Double) {
        guard var i = info else { return }
        let t = max(0, min(1, fraction)) * i.duration
        i.position = t
        info = i
        positionDate = Date()
        send("set player position to \(t)", to: i.app)
    }
    func openPlayer() {
        if let url = info?.app.appURL { NSWorkspace.shared.open(url) }
    }

    private func send(_ cmd: String, to app: PlayerApp) {
        q.async {
            _ = self.run("tell application id \"\(app.rawValue)\" to \(cmd)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() }
        }
    }

    // MARK: Polling
    private func poll() {
        guard !busy else { return }
        let running = PlayerApp.allCases.filter(\.isRunning)   // never launch a player by asking it
        guard !running.isEmpty else { apply(nil); return }
        busy = true
        q.async {
            var best: TrackInfo?
            for app in running {
                guard let t = self.query(app) else { continue }
                if t.playing { best = t; break }
                if best == nil { best = t }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.apply(best)
            }
        }
    }

    private func apply(_ t: TrackInfo?) {
        let wasActive = info?.playing == true
        if let t, let cur = info, cur.app == t.app, cur.title == t.title, cur.playing == t.playing,
           abs(elapsed(at: Date()) - t.position) < 1.5 {
            // Same track, clock still in sync: keep interpolating smoothly.
        } else {
            info = t
            positionDate = Date()
        }
        let key = t.map { "\($0.app.rawValue)\($0.title)\($0.album)" } ?? ""
        if key != artKey {
            artKey = key
            artwork = nil
            if let t { loadArt(t, key: key) }
        }
        let active = info?.playing == true
        if active != wasActive { onActiveChange?(active) }
    }

    private func loadArt(_ t: TrackInfo, key: String) {
        switch t.app {
        case .spotify:
            guard let url = URL(string: t.artURL) else { return }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data, let img = NSImage(data: data) else { return }
                DispatchQueue.main.async { if self.artKey == key { self.artwork = img } }
            }.resume()
        case .music:
            q.async {
                let d = self.run("tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track")?.data
                guard let d, let img = NSImage(data: d) else { return }
                DispatchQueue.main.async { if self.artKey == key { self.artwork = img } }
            }
        }
    }

    // MARK: AppleScript (runs on q)
    private func query(_ app: PlayerApp) -> TrackInfo? {
        let s = sep
        let src: String
        switch app {
        case .spotify:
            src = """
            tell application id "com.spotify.client"
                set st to player state as string
                if st is "stopped" then return "stopped"
                set t to current track
                return st & "\(s)" & (name of t) & "\(s)" & (artist of t) & "\(s)" & (album of t) & "\(s)" & (((duration of t) / 1000) as string) & "\(s)" & ((player position) as string) & "\(s)" & (artwork url of t)
            end tell
            """
        case .music:
            src = """
            tell application id "com.apple.Music"
                try
                    set st to player state as string
                    if st is "stopped" then return "stopped"
                    set t to current track
                    return st & "\(s)" & (name of t) & "\(s)" & (artist of t) & "\(s)" & (album of t) & "\(s)" & ((duration of t) as string) & "\(s)" & ((player position) as string) & "\(s)"
                on error
                    return "stopped"
                end try
            end tell
            """
        }
        guard let out = run(src)?.stringValue, out != "stopped" else { return nil }
        let p = out.components(separatedBy: s)
        guard p.count >= 6 else { return nil }
        func num(_ x: String) -> Double { Double(x.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        return TrackInfo(app: app, playing: p[0] == "playing", title: p[1], artist: p[2], album: p[3],
                         duration: num(p[4]), position: num(p[5]), artURL: p.count > 6 ? p[6] : "")
    }

    private func run(_ src: String) -> NSAppleEventDescriptor? {
        if scripts[src] == nil { scripts[src] = NSAppleScript(source: src) }
        var err: NSDictionary?
        let r = scripts[src]?.executeAndReturnError(&err)
        return err == nil ? r : nil
    }
}
