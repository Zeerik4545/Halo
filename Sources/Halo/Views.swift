import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shape

/// Notch outline: concave flares at the top corners, rounded bottom corners.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = top, b = min(bottom, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

struct NotchView: View {
    @EnvironmentObject var m: NotchModel
    @State private var dropTargeted = false
    @State private var nudge = 0

    /// Claude's light effects only show on the closed notch.
    private var glowMode: EdgeGlow.Mode? {
        guard !m.isOpen else { return nil }
        switch m.activity {
        case .claudeWorking: return .working
        case .claudeAttention: return .attention
        case .claudeDone: return .done
        default: return nil
        }
    }

    var body: some View {
        let size = m.shapeSize
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .padding(.horizontal, m.flare)
            .background {
                ZStack(alignment: .bottom) {
                    Color.black
                    if let g = glowMode { EdgeGlow(mode: g).transition(.opacity) }
                }
            }
            .clipShape(NotchShape(top: m.flare, bottom: m.bottomRadius))
            .background {
                if let g = glowMode, g != .done {
                    NotchAura(color: g == .attention ? .yellow : .orange,
                              range: g == .attention ? 0.18...0.6 : 0.04...0.2,
                              speed: g == .attention ? 3.5 : 1.6,
                              shape: NotchShape(top: m.flare, bottom: m.bottomRadius))
                        .transition(.opacity)
                }
            }
            .shadow(color: .black.opacity(m.isOpen ? 0.55 : 0), radius: 14, y: 6)
            .keyframeAnimator(initialValue: 0.0, trigger: nudge) { v, x in v.offset(x: x) } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(4, duration: 0.07)
                    CubicKeyframe(-4, duration: 0.1)
                    CubicKeyframe(3, duration: 0.09)
                    CubicKeyframe(-1.5, duration: 0.09)
                    CubicKeyframe(0, duration: 0.12)
                }
            }
            .onChange(of: m.activity) { old, new in
                if new == .claudeAttention && old != .claudeAttention { nudge += 1 }
            }
            .animation(.easeInOut(duration: 0.35), value: glowMode)
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: drop)
            .onChange(of: dropTargeted) { _, on in if on { m.tab = .shelf } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: m.layoutKey)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        if m.isOpen {
            OpenView(battery: m.battery, calendar: m.calendar, shelf: m.shelf,
                     clipboard: m.clipboard, timer: m.timer, claude: m.claude, toolbox: m.toolbox)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
        } else if m.timerDone {
            SideActivity(notch: m.notch, side: m.side) {
                Image(systemName: "bell.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                    .symbolEffect(.pulse, options: .repeating)
            } right: {
                Text("Time's up").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.orange)
            }
            .transition(.opacity)
        } else if m.hud == nil && m.activity == .claudeAttention {
            SideActivity(notch: m.notch, side: m.side) {
                Image(systemName: "hand.raised.fill").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .symbolEffect(.pulse, options: .repeating)
            } right: {
                Text("Needs you").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.yellow)
                    .modifier(Shimmer(active: true, tint: .white))
            }
            .transition(.opacity)
        } else if let hud = m.hud {
            SideActivity(notch: m.notch, side: m.side) {
                Image(systemName: hudIcon(hud))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            } right: {
                LevelBar(value: hud.muted ? 0 : Double(hud.value))
                    .frame(width: 58, height: 6)
            }
            .transition(.opacity)
        } else if m.chargeFlash {
            SideActivity(notch: m.notch, side: m.side) {
                Image(systemName: "bolt.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
            } right: {
                Text("\(m.battery.level)%").font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.green).monospacedDigit()
            }
            .transition(.opacity)
        } else if m.claudeDone {
            SideActivity(notch: m.notch, side: m.side) {
                DoneMark()
            } right: {
                Text("Done").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.green)
                    .transition(.push(from: .bottom))
            }
            .transition(.opacity)
        } else if case .working(let n) = m.claudeState {
            SideActivity(notch: m.notch, side: m.side) {
                ClaudeSpinner().frame(width: m.notch.height - 2, height: m.notch.height - 2)
            } right: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(n > 1 ? "\(n) running" : (m.claude.working.first?.project ?? "Claude"))
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                    LiveDetail(text: m.claude.working.first?.detail ?? "",
                               font: .system(size: 10.5, weight: .semibold, design: .rounded),
                               color: .white.opacity(0.92), shimmer: true)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
            }
            .transition(.opacity)
        } else if m.timerActive {
            SideActivity(notch: m.notch, side: m.side) {
                Image(systemName: m.timer.isPaused ? "pause.fill" : "timer")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
            } right: {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(TimerModel.format(m.timer.remaining(at: ctx.date)))
                        .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.orange)
                }
            }
            .transition(.opacity)
        }
    }

    private func hudIcon(_ h: HUD) -> String {
        switch h.kind {
        case .brightness: return h.value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if h.muted || h.value < 0.01 { return "speaker.slash.fill" }
            return h.value < 0.33 ? "speaker.wave.1.fill" : h.value < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { DispatchQueue.main.async { m.shelf.add(url) } }
            }
        }
        return true
    }
}

/// Content split either side of the physical notch.
struct SideActivity<L: View, R: View>: View {
    let notch: CGSize
    let side: CGFloat
    @ViewBuilder var left: L
    @ViewBuilder var right: R

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: side, height: notch.height)
            Color.clear.frame(width: notch.width)
            right.frame(width: side, height: notch.height)
        }
    }
}

struct LevelBar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .animation(.easeOut(duration: 0.12), value: value)
    }
}

// MARK: - Open state

struct OpenView: View {
    @EnvironmentObject var m: NotchModel
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var shelf: Shelf
    @ObservedObject var clipboard: ClipboardModel
    @ObservedObject var timer: TimerModel
    @ObservedObject var claude: ClaudeMonitor
    @ObservedObject var toolbox: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: m.notch.height)
            Group {
                switch m.tab {
                case .home: home
                case .claude: ClaudeTab(claude: claude)
                case .tools: ToolsTab(tb: toolbox)
                case .clipboard: ClipboardView(clipboard: clipboard)
                case .shelf: ShelfView(shelf: shelf)
                case .mirror: MirrorTab()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 4) {
            TabPill(icon: "house.fill", on: m.tab == .home) { m.tab = .home }
            TabPill(icon: "sparkles", on: m.tab == .claude, badge: claude.attention != nil ? -1 : 0) { m.tab = .claude }
            TabPill(icon: "curlybraces", on: m.tab == .tools) { m.tab = .tools }
            TabPill(icon: "doc.on.clipboard.fill", on: m.tab == .clipboard) { m.tab = .clipboard }
            TabPill(icon: "tray.full.fill", on: m.tab == .shelf, badge: shelf.items.count) { m.tab = .shelf }
            TabPill(icon: "camera.fill", on: m.tab == .mirror) { m.tab = .mirror }
            Spacer()
            if battery.present {
                HStack(spacing: 5) {
                    Text("\(battery.level)%").font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                    Image(systemName: batteryIcon).font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(battery.level <= 20 && !battery.plugged ? .red : .white, .white.opacity(0.4))
                }
                .padding(.trailing, 6)
            }
            Menu {
                Toggle("Launch at Login", isOn: Binding(get: { m.launchAtLogin }, set: { m.launchAtLogin = $0 }))
                Divider()
                Button("Quit Halo") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7)).frame(width: 26, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 16)
    }

    private var batteryIcon: String {
        if battery.charging { return "battery.100percent.bolt" }
        switch battery.level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var home: some View {
        HStack(spacing: 18) {
            ClockAgenda(calendar: calendar).frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1).padding(.vertical, 4)
            TimerCard(timer: timer).frame(width: 250)
        }
    }
}

struct TabPill: View {
    var icon: String
    var on: Bool
    var badge = 0
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 10, weight: .bold, design: .rounded))
                } else if badge < 0 {
                    Circle().fill(.yellow).frame(width: 6, height: 6)
                }
            }
            .foregroundStyle(on ? .black : .white.opacity(hover ? 0.95 : 0.6))
            .padding(.horizontal, 8).frame(height: 22)
            .background(Capsule().fill(on ? .white : .white.opacity(hover ? 0.14 : 0.07)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct IconButton: View {
    var icon: String
    var size: CGFloat = 13
    var pad: CGFloat = 30
    var tint: Color = .white
    var filled = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(filled ? .black : tint)
                .frame(width: pad, height: pad)
                .background(Circle().fill(filled ? tint : .white.opacity(hover ? 0.16 : 0.08)))
                .scaleEffect(hover ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

// MARK: - Home: clock + agenda

struct ClockAgenda: View {
    @ObservedObject var calendar: CalendarModel

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 34, weight: .light, design: .rounded)).monospacedDigit()
                    Text(ctx.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                agenda(now: ctx.date)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private func agenda(now: Date) -> some View {
        if calendar.upcoming.isEmpty {
            Label(calendar.access ? "Nothing else on your calendar" : "Calendar access is off",
                  systemImage: calendar.access ? "calendar" : "calendar.badge.exclamationmark")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                .padding(.bottom, 4)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(calendar.upcoming.enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.color)).frame(width: 3, height: 24)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Text(when(e, now: now)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
            }
        }
    }

    private func when(_ e: NextEvent, now: Date) -> String {
        if e.start <= now { return "Now · until " + e.end.formatted(date: .omitted, time: .shortened) }
        let mins = Int(e.start.timeIntervalSince(now) / 60)
        if mins < 60 { return "in \(max(1, mins)) min" }
        let day = Calendar.current.isDateInToday(e.start) ? "" : "Tomorrow "
        return day + e.start.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Home: timer

struct TimerCard: View {
    @ObservedObject var timer: TimerModel
    private let presets: [Double] = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        if timer.isRunning { running } else { picker }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Timer", systemImage: "timer").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(presets, id: \.self) { p in PresetChip(minutes: p) { timer.start(minutes: p) } }
            }
            Spacer(minLength: 0)
        }
    }

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let rem = timer.remaining(at: ctx.date)
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 6)
                    Circle().trim(from: 0, to: timer.total > 0 ? rem / timer.total : 0)
                        .stroke(.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: rem)
                    Text(TimerModel.format(rem))
                        .font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(timer.isPaused ? .white.opacity(0.5) : .white)
                }
                .frame(width: 104, height: 104)
                VStack(spacing: 8) {
                    IconButton(icon: timer.isPaused ? "play.fill" : "pause.fill", size: 14, pad: 36,
                               tint: .orange, filled: true) { timer.pauseResume() }
                    HStack(spacing: 8) {
                        IconButton(icon: "plus", size: 12) { timer.add(minutes: 1) }
                        IconButton(icon: "xmark", size: 12) { timer.cancel() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PresetChip: View {
    var minutes: Double
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(minutes >= 60 ? "\(Int(minutes / 60))h" : "\(Int(minutes))m")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hover ? Color.orange.opacity(0.3) : .white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Clipboard

struct ClipboardView: View {
    @ObservedObject var clipboard: ClipboardModel

    var body: some View {
        if clipboard.items.isEmpty {
            Placeholder(icon: "doc.on.clipboard", text: "Things you copy will show up here")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(clipboard.items) { item in ClipCard(item: item, clipboard: clipboard) }
                    }
                }
                HStack {
                    Text("Click to copy · pin to keep").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Button("Clear") { clipboard.clearUnpinned() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }
}

struct ClipCard: View {
    let item: ClipItem
    @ObservedObject var clipboard: ClipboardModel
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let t = item.text {
                    Text(t.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 11)).lineLimit(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if let img = item.image {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            HStack(spacing: 4) {
                if item.pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(.orange) }
                Text(item.date, style: .relative).font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
        }
        .padding(9)
        .frame(width: 148, height: 108)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hover ? 0.13 : 0.07)))
        .overlay(alignment: .topTrailing) {
            if hover {
                HStack(spacing: 2) {
                    SmallButton(icon: item.pinned ? "pin.slash.fill" : "pin.fill") { clipboard.togglePin(item) }
                    SmallButton(icon: "trash.fill") { clipboard.remove(item) }
                }
                .padding(5)
            }
        }
        .overlay {
            if clipboard.justCopied == item.id {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.7))
                    .overlay(Label("Copied", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: clipboard.justCopied)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { clipboard.copy(item) }
    }
}

struct SmallButton: View {
    var icon: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.75)))
        }
        .buttonStyle(.plain)
    }
}

struct Placeholder: View {
    var icon: String
    var text: String
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(.white.opacity(0.25))
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 22))
                    Text(text).font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
            }
    }
}

// MARK: - Mirror

struct MirrorTab: View {
    @State private var denied = false
    var body: some View {
        Group {
            if denied {
                Placeholder(icon: "video.slash.fill",
                            text: "Camera access is off. Turn it on in System Settings › Privacy › Camera")
            } else {
                MirrorView(denied: $denied)
                    .frame(width: 250, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Shelf

struct ShelfView: View {
    @ObservedObject var shelf: Shelf

    var body: some View {
        if shelf.items.isEmpty {
            Placeholder(icon: "tray.and.arrow.down.fill", text: "Drop files here to keep them handy")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items, id: \.self) { url in ShelfItem(url: url, shelf: shelf) }
                    }
                }
                HStack(spacing: 14) {
                    Text("Drag out to use · click to open").font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Button { Shelf.airDrop(shelf.items) } label: {
                        Label("AirDrop all", systemImage: "airplayaudio")
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.blue)
                    Button("Clear") { shelf.clear() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }
}

struct ShelfItem: View {
    let url: URL
    @ObservedObject var shelf: Shelf
    @State private var thumb: NSImage?
    @State private var hover = false

    var body: some View {
        VStack(spacing: 5) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumb { Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit) }
                    else { Color.white.opacity(0.06) }
                }
                .frame(width: 64, height: 64)
                if hover {
                    Button { shelf.remove(url) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                            .symbolRenderingMode(.palette).foregroundStyle(.black, .white)
                    }
                    .buttonStyle(.plain).offset(x: 6, y: -6)
                }
            }
            Text(url.lastPathComponent).font(.system(size: 10, weight: .medium)).lineLimit(1)
                .truncationMode(.middle).frame(width: 78)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hover ? 0.1 : 0)))
        .onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("AirDrop") { Shelf.airDrop([url]) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .onAppear { Shelf.thumbnail(for: url, size: 64) { thumb = $0 } }
    }
}

// MARK: - Claude Code

struct Spinner: View {
    var color: Color = .orange
    var body: some View {
        TimelineView(.animation) { ctx in
            let a = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
            Circle().trim(from: 0.15, to: 0.85)
                .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(a))
        }
    }
}

struct ClaudeTab: View {
    @ObservedObject var claude: ClaudeMonitor

    var body: some View {
        if claude.sessions.isEmpty {
            Placeholder(icon: "sparkles", text: "Start Claude Code in a terminal and it'll show up here")
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(claude.sessions) { s in
                        ClaudeRow(session: s, claude: claude)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                    removal: .scale(scale: 0.9).combined(with: .opacity)))
                    }
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: claude.sessions.map(\.id))
            }
        }
    }
}

struct ClaudeRow: View {
    let session: ClaudeSession
    @ObservedObject var claude: ClaudeMonitor
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            status.frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                LiveDetail(text: session.detail, font: .system(size: 11), color: detailColor,
                           shimmer: session.state == .working)
            }
            Spacer(minLength: 8)
            if hover {
                Text("Open terminal").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                SmallButton(icon: "xmark") { claude.dismiss(session) }
            } else if session.state == .working, let started = session.workStarted {
                Text(started, style: .timer).font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit().foregroundStyle(.white.opacity(0.5))
            } else {
                Text(session.updated, style: .relative).font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(session.state == .attention ? Color.yellow.opacity(0.14) : .white.opacity(hover ? 0.1 : 0.05))
                if session.state == .working { EdgeGlow(mode: .working).transition(.opacity) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .animation(.easeInOut(duration: 0.3), value: session.state)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { claude.focus(session) }
    }

    private var status: some View {
        ZStack {
            switch session.state {
            case .working: ClaudeSpinner().frame(width: 24, height: 24)
            case .attention:
                Image(systemName: "hand.raised.fill").foregroundStyle(.yellow).symbolEffect(.pulse, options: .repeating)
            case .done: DoneMark()
            case .idle: Image(systemName: "moon.zzz.fill").foregroundStyle(.white.opacity(0.4))
            }
        }
        .id(session.state)
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }

    private var detailColor: Color {
        session.state == .attention ? .yellow : .white.opacity(0.55)
    }
}

// MARK: - Dev tools

struct ToolsTab: View {
    @ObservedObject var tb: ToolboxModel
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Input
            VStack(spacing: 6) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $tb.input)
                        .font(.system(size: 11, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(4)
                    if tb.input.isEmpty {
                        Text("Paste JSON, a JWT, Base64, a timestamp…")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.35))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.07)))
                HStack {
                    SmallTextButton(title: "Paste", icon: "doc.on.clipboard") {
                        tb.input = NSPasteboard.general.string(forType: .string) ?? ""
                    }
                    Spacer()
                    if !tb.input.isEmpty { SmallTextButton(title: "Clear", icon: "xmark") { tb.input = "" } }
                }
            }
            .frame(width: 200)

            // Actions
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(DevAction.allCases) { a in
                    ActionChip(title: a.rawValue, on: tb.action == a) { tb.run(a) }
                }
            }
            .frame(width: 176)

            // Output
            ZStack(alignment: .topTrailing) {
                ScrollView {
                    Group {
                        if let e = tb.error {
                            Text(e).foregroundStyle(.red.opacity(0.9))
                        } else if tb.output.isEmpty {
                            Text("Result shows here").foregroundStyle(.white.opacity(0.3))
                        } else {
                            Text(tb.output).textSelection(.enabled)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(8)
                }
                if !tb.output.isEmpty {
                    SmallTextButton(title: copied ? "Copied" : "Copy", icon: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(tb.output, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                    }
                    .padding(5)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.04)))
            .frame(maxWidth: .infinity)
        }
    }
}

struct ActionChip: View {
    var title: String
    var on: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                .foregroundStyle(on ? .black : .white.opacity(0.85))
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? Color.white : .white.opacity(hover ? 0.15 : 0.07)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct SmallTextButton: View {
    var title: String
    var icon: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 8).frame(height: 20)
                .background(Capsule().fill(.white.opacity(hover ? 0.2 : 0.1)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Claude animations

/// Eight rays rippling around a slowly turning ring: Claude is working.
struct ClaudeBurst: View {
    var color: Color = .orange
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                let s = min(g.size.width, g.size.height)
                ZStack {
                    ForEach(0..<8) { i in
                        let p = (sin(t * 5 - Double(i) * .pi / 4) + 1) / 2
                        Capsule()
                            .fill(LinearGradient(colors: [color, Color(red: 1, green: 0.55, blue: 0.45)],
                                                 startPoint: .top, endPoint: .bottom))
                            .opacity(0.3 + 0.7 * p)
                            .frame(width: s * 0.15, height: s * (0.24 + 0.18 * p))
                            .offset(y: -s * 0.28)
                            .rotationEffect(.degrees(Double(i) * 45))
                    }
                }
                .frame(width: s, height: s)
                .rotationEffect(.degrees(t * 45))
                .shadow(color: color.opacity(0.7), radius: 3)
            }
        }
    }
}

/// Light running along the bottom edge: a sweeping comet (working), a pulsing rim
/// (needs you), or one green pass (done).
struct EdgeGlow: View {
    enum Mode: Equatable { case working, attention, done }
    var mode: Mode
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .bottomLeading) {
                    switch mode {
                    case .working:
                        // Ease back and forth so the light slows at each end.
                        let x = (1 - cos(t * .pi / 1.6)) / 2
                        comet(.orange, width: w * 0.32).offset(x: -w * 0.16 + x * (w * 0.84))
                    case .attention:
                        let p = (sin(t * 3.5) + 1) / 2
                        Capsule().fill(Color.yellow.opacity(0.3 + 0.55 * p))
                            .frame(height: 2.5).blur(radius: 1.2)
                    case .done:
                        let x = min(1, t / 0.9)
                        comet(.green, width: w * 0.5)
                            .offset(x: -w * 0.5 + (1 - pow(1 - x, 3)) * w * 1.5)
                            .opacity(1 - max(0, (t - 0.8) / 0.5))
                    }
                }
                .frame(width: w, height: g.size.height, alignment: .bottomLeading)
            }
        }
        .onChange(of: mode) { start = Date() }
        .allowsHitTesting(false)
    }

    private func comet(_ color: Color, width: CGFloat) -> some View {
        Capsule()
            .fill(LinearGradient(colors: [color.opacity(0), color, color.opacity(0)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: 2.5)
            .blur(radius: 1.2)
            .shadow(color: color, radius: 4)
    }
}

/// Soft coloured glow breathing behind the notch.
struct NotchAura: View {
    var color: Color
    var range: ClosedRange<Double>
    var speed: Double
    var shape: NotchShape
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let p = (sin(ctx.date.timeIntervalSinceReferenceDate * speed) + 1) / 2
            shape.fill(color)
                .blur(radius: 8)
                .opacity(range.lowerBound + (range.upperBound - range.lowerBound) * p)
        }
        .allowsHitTesting(false)
    }
}

/// Check that springs in with a ring rippling out.
struct DoneMark: View {
    @State private var pop = false
    @State private var ring = false
    var body: some View {
        ZStack {
            Circle().stroke(Color.green, lineWidth: 1.5)
                .scaleEffect(ring ? 2.3 : 0.6)
                .opacity(ring ? 0 : 0.9)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.green)
                .scaleEffect(pop ? 1 : 0.2)
                .rotationEffect(.degrees(pop ? 0 : -120))
        }
        .frame(width: 16, height: 16)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { pop = true }
            withAnimation(.easeOut(duration: 0.9)) { ring = true }
        }
    }
}

/// Status text that slides up when it changes. Brief "Thinking…" gaps between
/// tool calls are skipped so it doesn't flicker on every step.
struct LiveDetail: View {
    var text: String
    var font: Font
    var color: Color
    var shimmer = false
    @State private var shown = ""
    @State private var pending: DispatchWorkItem?

    var body: some View {
        ZStack(alignment: .leading) {
            Text(shown)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .modifier(Shimmer(active: shimmer))
                .id(shown)
                .transition(.push(from: .bottom))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: shown)
        .onAppear { shown = text }
        .onChange(of: text) { _, new in
            pending?.cancel()
            if new == "Thinking…" && !shown.isEmpty {
                let w = DispatchWorkItem { shown = new }
                pending = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
            } else {
                shown = new
            }
        }
    }
}

/// A band of light gliding across text.
struct Shimmer: ViewModifier {
    var active: Bool
    var tint: Color = .white
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                    let x = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, tint.opacity(0.75), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.45)
                            .offset(x: -g.size.width * 0.45 + x * g.size.width * 1.9)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}
