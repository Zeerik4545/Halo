import SwiftUI
import ServiceManagement

enum Tab { case home, shelf }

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
    @Published var musicActive = false

    let player = NowPlaying()
    let battery = BatteryMonitor()
    let calendar = CalendarModel()
    let shelf = Shelf()
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private var hudHide: DispatchWorkItem?
    private var chargeHide: DispatchWorkItem?

    static let openWidth: CGFloat = 640
    static let openBody: CGFloat = 172

    enum Activity: Equatable { case none, music, charge, hud(HUD.Kind) }

    var activity: Activity {
        if let hud { return .hud(hud.kind) }
        if chargeFlash { return .charge }
        if musicActive { return .music }
        return .none
    }

    /// Width added on each side of the notch for a live activity.
    var side: CGFloat {
        switch activity {
        case .none: return 0
        case .music: return notch.height + 14
        case .charge: return 66
        case .hud: return 96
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
        player.onActiveChange = { [weak self] active in self?.musicActive = active }
        player.start()
        battery.onPlug = { [weak self] in self?.flashCharge() }
        battery.start()
        calendar.start()
        volume.onChange = { [weak self] v, muted in self?.showHUD(HUD(kind: .volume, value: v, muted: muted)) }
        brightness.onChange = { [weak self] v in self?.showHUD(HUD(kind: .brightness, value: v)) }
        brightness.start()
    }

    func open() {
        hud = nil
        isOpen = true
        calendar.refresh()
    }

    func close() {
        isOpen = false
        tab = .home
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

    // MARK: Launch at login
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }
}
