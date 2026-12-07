import AppKit
import AVFoundation
import SwiftUI

// MARK: - Clipboard history

struct ClipItem: Identifiable {
    let id = UUID()
    var text: String?
    var image: NSImage?
    var date = Date()
    var pinned = false
}

final class ClipboardModel: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    @Published private(set) var justCopied: UUID?
    private var changeCount = NSPasteboard.general.changeCount
    private var ownChange = -1
    private var timer: Timer?
    private let maxItems = 30
    private let pinnedKey = "pinnedClips"

    func start() {
        // Only pinned text survives a relaunch; the rest of the history stays in memory.
        items = (UserDefaults.standard.stringArray(forKey: pinnedKey) ?? []).map { ClipItem(text: $0, pinned: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != changeCount else { return }
        changeCount = pb.changeCount
        guard changeCount != ownChange else { return }
        let types = pb.types ?? []
        // Skip passwords and other secrets (nspasteboard.org convention used by password managers).
        let secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if types.contains(where: { secret.contains($0.rawValue) }) { return }

        if types.contains(.fileURL) { return }   // file copies: the Shelf is for those
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let i = items.firstIndex(where: { $0.text == s }) {
                var it = items.remove(at: i); it.date = Date(); items.insert(it, at: 0)
            } else {
                items.insert(ClipItem(text: s), at: 0)
            }
        } else if types.contains(.tiff) || types.contains(.png), let img = NSImage(pasteboard: pb) {
            items.insert(ClipItem(image: img), at: 0)
        } else { return }
        trim()
    }

    private func trim() {
        var unpinned = 0
        items = items.filter { $0.pinned || { unpinned += 1; return unpinned <= maxItems }() }
    }

    func copy(_ item: ClipItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let t = item.text { pb.setString(t, forType: .string) }
        else if let img = item.image { pb.writeObjects([img]) }
        ownChange = pb.changeCount
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            var it = items.remove(at: i); it.date = Date(); items.insert(it, at: 0)
        }
        justCopied = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.justCopied == item.id { self?.justCopied = nil }
        }
    }

    func togglePin(_ item: ClipItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].pinned.toggle()
        savePinned()
    }
    func remove(_ item: ClipItem) { items.removeAll { $0.id == item.id }; savePinned() }
    func clearUnpinned() { items.removeAll { !$0.pinned } }
    private func savePinned() {
        UserDefaults.standard.set(items.filter(\.pinned).compactMap(\.text), forKey: pinnedKey)
    }
}

// MARK: - Timer

final class TimerModel: ObservableObject {
    @Published private(set) var end: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    var onChange: ((Bool) -> Void)?
    var onDone: (() -> Void)?
    private var ticker: Timer?

    var isRunning: Bool { end != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }

    func remaining(at d: Date = Date()) -> TimeInterval {
        if let p = pausedRemaining { return p }
        guard let end else { return 0 }
        return max(0, end.timeIntervalSince(d))
    }

    func start(minutes: Double) {
        total = minutes * 60
        pausedRemaining = nil
        end = Date().addingTimeInterval(total)
        tick()
    }
    func add(minutes: Double) {
        if let p = pausedRemaining { pausedRemaining = p + minutes * 60 }
        else if let e = end { end = e.addingTimeInterval(minutes * 60) }
        total += minutes * 60
    }
    func pauseResume() {
        if let p = pausedRemaining { pausedRemaining = nil; end = Date().addingTimeInterval(p) }
        else if end != nil { pausedRemaining = remaining(); end = nil }
    }
    func cancel() { end = nil; pausedRemaining = nil; tick() }

    private func tick() {
        onChange?(isRunning)
        ticker?.invalidate()
        guard isRunning else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, let end = self.end, end <= Date() else { return }
            self.end = nil
            self.ticker?.invalidate()
            self.onChange?(false)
            self.onDone?()
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Mirror (webcam preview)

final class CameraPreview: NSView {
    private let session = AVCaptureSession()
    private let preview: AVCaptureVideoPreviewLayer
    private var configured = false

    override init(frame: NSRect) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
        preview.videoGravity = .resizeAspectFill
        layer?.addSublayer(preview)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        preview.frame = bounds
    }

    func start(denied: @escaping () -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                guard ok else { denied(); return }
                self.configure()
                DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
            }
        }
    }
    func stop() {
        DispatchQueue.global(qos: .userInitiated).async { self.session.stopRunning() }
    }

    private func configure() {
        guard !configured, let cam = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { return }
        configured = true
        session.sessionPreset = .medium
        session.addInput(input)
        if let c = preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
    }
}

struct MirrorView: NSViewRepresentable {
    @Binding var denied: Bool
    func makeNSView(context: Context) -> CameraPreview {
        let v = CameraPreview(frame: .zero)
        v.start { denied = true }
        return v
    }
    func updateNSView(_ v: CameraPreview, context: Context) {}
    static func dismantleNSView(_ v: CameraPreview, coordinator: ()) { v.stop() }
}
