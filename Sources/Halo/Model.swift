import SwiftUI
import ServiceManagement

enum Tab: CaseIterable { case home, claude, tools, clipboard, shelf, mirror }

struct HUD: Equatable {
    enum Kind: Equatable { case volume, brightness }
    var kind: Kind
    var value: Float
    var muted = false
}

final class NotchModel: ObservableObject {
    @Published var notch = CGSize(width: 190, height: 32)
    @Published var isOpen = false
    @Published var tab: Tab = .home
    @Published var hud: HUD?
    @Published var chargeFlash = false
    @Published var timerActive = false
    @Published var timerDone = false
    @Published var claudeDone = false
    @Published private(set) var claudeState: ClaudeLive = .none
    enum ClaudeLive: Equatable { case none, working(Int), attention }

    let battery = BatteryMonitor()
    let calendar = CalendarModel()
    let shelf = Shelf()
    let clipboard = ClipboardModel()
    let timer = TimerModel()
    let claude = ClaudeMonitor()
    let toolbox = ToolboxModel()
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private var hudHide: DispatchWorkItem?
    private var chargeHide: DispatchWorkItem?
    private var doneHide: DispatchWorkItem?
    private var claudeDoneHide: DispatchWorkItem?

    static let openWidth: CGFloat = 660
    static let openBody: CGFloat = 176

    enum Activity: Equatable { case none, charge, timer, timerDone, hud(HUD.Kind), claudeWorking, claudeAttention, claudeDone }

    var activity: Activity {
        if timerDone { return .timerDone }
        if let hud { return .hud(hud.kind) }
        if claudeState == .attention { return .claudeAttention }
        if chargeFlash { return .charge }
        if claudeDone { return .claudeDone }
        if case .working = claudeState { return .claudeWorking }
        if timerActive { return .timer }
        return .none
    }

    /// Width added on each side of the notch for a live activity.
    var side: CGFloat {
        switch activity {
        case .none: return 0
        case .charge, .timer: return 66
        case .hud: return 96
        case .timerDone, .claudeAttention: return 104
        case .claudeWorking: return 104
        case .claudeDone: return 80
        }
    }

    var shapeSize: CGSize {
        isOpen ? CGSize(width: Self.openWidth, height: notch.height + Self.openBody)
               : CGSize(width: notch.width + 2 * side, height: notch.height)
    }
    var flare: CGFloat { isOpen ? 14 : 6 }
    var bottomRadius: CGFloat { isOpen ? 26 : 10 }

    struct LayoutKey: Equatable { var open: Bool; var activity: Activity; var notch: CGSize }
    var layoutKey: LayoutKey { LayoutKey(open: isOpen, activity: activity, notch: notch) }

    func start() {
        battery.onPlug = { [weak self] in self?.flashCharge() }
        battery.start()
        calendar.start()
        clipboard.start()
        timer.onChange = { [weak self] running in self?.timerActive = running }
        timer.onDone = { [weak self] in self?.flashTimerDone() }
        volume.onChange = { [weak self] v, muted in self?.showHUD(HUD(kind: .volume, value: v, muted: muted)) }
        brightness.onChange = { [weak self] v in self?.showHUD(HUD(kind: .brightness, value: v)) }
        brightness.start()
        claude.onChange = { [weak self] in self?.updateClaude() }
        claude.onAttention = { _ in NSSound(named: "Ping")?.play() }
        claude.onFinished = { [weak self] s in self?.flashClaudeDone(sound: s.lastRun >= 15) }
        claude.start()
    }

    private func updateClaude() {
        if claude.attention != nil { claudeState = .attention }
        else if !claude.working.isEmpty { claudeState = .working(claude.working.count) }
        else { claudeState = .none }
    }

    private func flashClaudeDone(sound: Bool) {
        if sound { NSSound(named: "Pop")?.play() }
        guard !isOpen else { return }
        claudeDone = true
        claudeDoneHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.claudeDone = false }
        claudeDoneHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    func open() {
        hud = nil
        timerDone = false
        if claudeState != .none || claudeDone { tab = .claude }
        claudeDone = false
        isOpen = true
        calendar.refresh()
    }

    var onClose: (() -> Void)?

    func close() {
        isOpen = false
        tab = .home
        onClose?()
    }

    private func showHUD(_ h: HUD) {
        guard !isOpen else { return }
        hud = h
        hudHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.hud = nil }
        hudHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }

    private func flashCharge() {
        guard !isOpen else { return }
        chargeFlash = true
        chargeHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.chargeFlash = false }
        chargeHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }

    private func flashTimerDone() {
        NSSound(named: "Glass")?.play()
        guard !isOpen else { return }
        timerDone = true
        doneHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.timerDone = false }
        doneHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    // MARK: Launch at login
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }
}
