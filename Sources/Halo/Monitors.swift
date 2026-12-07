import AppKit
import CoreAudio
import EventKit
import IOKit.ps
import QuickLookThumbnailing

// MARK: - Battery

final class BatteryMonitor: ObservableObject {
    @Published var present = false
    @Published var level = 100
    @Published var charging = false
    @Published var plugged = false
    var onPlug: (() -> Void)?
    private var source: CFRunLoopSource?

    func start() {
        update(initial: true)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue().update(initial: false)
        }, ctx)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        // Fallback: the power-source notification doesn't always fire on plug-in.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.update(initial: false) }
    }
    private var timer: Timer?

    fileprivate func update(initial: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let wasPlugged = plugged
            present = true
            level = max > 0 ? cur * 100 / max : cur
            charging = d[kIOPSIsChargingKey] as? Bool ?? false
            plugged = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if !initial && plugged && !wasPlugged { onPlug?() }
            return
        }
    }
}

// MARK: - Volume (CoreAudio listeners on the default output device)

final class VolumeMonitor {
    var onChange: ((Float, Bool) -> Void)?
    private var device = AudioObjectID(0)
    private var last: (Float, Bool)?
    private var attached = Set<AudioObjectID>()

    init() {
        var a = Self.addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
            self?.attach()
        }
        attach()
    }

    private static func addr(_ s: AudioObjectPropertySelector,
                             _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput,
                             _ el: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: el)
    }

    private func attach() {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = Self.addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else { return }
        device = id
        last = read()
        guard !attached.contains(id) else { return }
        attached.insert(id)
        for sel in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            for el: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
                var pa = Self.addr(sel, kAudioDevicePropertyScopeOutput, el)
                if AudioObjectHasProperty(id, &pa) {
                    AudioObjectAddPropertyListenerBlock(id, &pa, .main) { [weak self] _, _ in self?.changed(id) }
                }
            }
        }
    }

    private func changed(_ id: AudioObjectID) {
        guard id == device, let now = read() else { return }
        if let last, abs(last.0 - now.0) < 0.001, last.1 == now.1 { return }
        last = now
        onChange?(now.0, now.1)
    }

    private func scalar(_ el: AudioObjectPropertyElement) -> Float? {
        var pa = Self.addr(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, el)
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &pa),
              AudioObjectGetPropertyData(device, &pa, 0, nil, &size, &v) == noErr else { return nil }
        return v
    }

    private func read() -> (Float, Bool)? {
        var vol = scalar(kAudioObjectPropertyElementMain)
        if vol == nil {
            let l = scalar(1), r = scalar(2)
            if let l, let r { vol = (l + r) / 2 } else { vol = l ?? r }
        }
        guard let vol else { return nil }
        var m = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var pa = Self.addr(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &pa) {
            AudioObjectGetPropertyData(device, &pa, 0, nil, &size, &m)
        }
        return (vol, m != 0)
    }
}

// MARK: - Brightness (built-in display, via DisplayServices)

final class BrightnessMonitor {
    var onChange: ((Float) -> Void)?
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private var getFn: GetFn?
    private var last: Float = -1
    private var history: [(Date, Float)] = []
    private var keyAt = Date.distantPast
    private var firedAt = Date.distantPast
    private var monitor: Any?
    private var timer: Timer?

    func start() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return }
        getFn = unsafeBitCast(sym, to: GetFn.self)
        // Brightness keys, when the system lets us see them, confirm a change was user-made.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] e in
            guard e.subtype.rawValue == 8 else { return }
            let key = (e.data1 & 0xFFFF0000) >> 16
            if key == 2 || key == 3 { self?.keyAt = Date() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func builtinDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private func tick() {
        guard let getFn, let d = builtinDisplay() else { return }
        var v: Float = 0
        guard getFn(d, &v) == 0 else { return }
        let now = Date()
        history.append((now, v))
        history.removeAll { now.timeIntervalSince($0.0) > 0.5 }
        defer { last = v }
        guard last >= 0, abs(v - last) > 0.0005 else { return }
        // Auto-brightness drifts slowly; a key press moves ~6% within a fraction of a second.
        // macOS fades each step, so look at the change over the last half second, not one tick.
        let swing = history.map { abs(v - $0.1) }.max() ?? 0
        if now.timeIntervalSince(keyAt) < 1 || swing >= 0.03 || now.timeIntervalSince(firedAt) < 0.6 {
            firedAt = now
            onChange?(v)
        }
    }
}

// MARK: - Calendar

struct NextEvent {
    var title: String
    var start: Date
    var end: Date
    var color: NSColor
}

final class CalendarModel: ObservableObject {
    @Published var upcoming: [NextEvent] = []
    @Published var access = false
    private let store = EKEventStore()
    private var timer: Timer?

    func start() {
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.access = granted
                self.refresh()
            }
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        guard access else { return }
        let now = Date()
        let pred = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(36 * 3600), calendars: nil)
        upcoming = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(3)
            .map { NextEvent(title: $0.title ?? "Event", start: $0.startDate, end: $0.endDate,
                             color: $0.calendar.color ?? .systemBlue) }
    }
}

// MARK: - Shelf

final class Shelf: ObservableObject {
    @Published private(set) var items: [URL] = []
    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ url: URL) {
        guard !items.contains(url) else { return }
        items.append(url)
        save()
    }
    func remove(_ url: URL) { items.removeAll { $0 == url }; save() }
    func clear() { items.removeAll(); save() }
    private func save() { UserDefaults.standard.set(items.map(\.path), forKey: key) }

    static func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let svc = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        svc.perform(withItems: urls)
    }

    static func thumbnail(for url: URL, size: CGFloat, done: @escaping (NSImage) -> Void) {
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                               scale: NSScreen.main?.backingScaleFactor ?? 2,
                                               representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            let img = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
            DispatchQueue.main.async { done(img) }
        }
    }
}
