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

    var body: some View {
        let size = m.shapeSize
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .padding(.horizontal, m.flare)
            .background(Color.black)
            .clipShape(NotchShape(top: m.flare, bottom: m.bottomRadius))
            .shadow(color: .black.opacity(m.isOpen ? 0.55 : 0), radius: 14, y: 6)
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: drop)
            .onChange(of: dropTargeted) { _, on in if on { m.tab = .shelf } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: m.layoutKey)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        if m.isOpen {
            OpenView(player: m.player, battery: m.battery, calendar: m.calendar, shelf: m.shelf)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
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
        } else if m.musicActive {
            SideActivity(notch: m.notch, side: m.side) {
                ArtView(image: m.player.artwork, size: m.notch.height - 10, radius: 5)
            } right: {
                Bars(playing: true).frame(width: 16, height: 12)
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

/// Little equaliser bars.
struct Bars: View {
    var playing: Bool
    var body: some View {
        TimelineView(.animation(paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4) { i in
                    let h = playing ? 0.3 + 0.7 * abs(sin(t * (5 + Double(i) * 1.7) + Double(i))) : 0.25
                    Capsule().fill(.white).frame(width: 2.5).frame(height: 12 * h)
                }
            }
        }
    }
}

struct ArtView: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                Image(systemName: "music.note").font(.system(size: size * 0.38, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Open state

struct OpenView: View {
    @EnvironmentObject var m: NotchModel
    @ObservedObject var player: NowPlaying
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var shelf: Shelf

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: m.notch.height)
            Group {
                switch m.tab {
                case .home: home
                case .shelf: ShelfView(shelf: shelf)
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
            TabPill(icon: "tray.full.fill", on: m.tab == .shelf, badge: shelf.items.count) { m.tab = .shelf }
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
            NowPlayingCard(player: player)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1).padding(.vertical, 6)
            ClockCard(calendar: calendar).frame(width: 178, alignment: .leading)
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
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 10, weight: .bold, design: .rounded))
                }
            }
            .foregroundStyle(on ? .black : .white.opacity(hover ? 0.95 : 0.6))
            .padding(.horizontal, 11).frame(height: 22)
            .background(Capsule().fill(on ? .white : .white.opacity(hover ? 0.14 : 0.07)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct IconButton: View {
    var icon: String
    var size: CGFloat = 15
    var pad: CGFloat = 34
    var filled = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(filled ? .black : .white)
                .frame(width: pad, height: pad)
                .background(Circle().fill(filled ? .white : .white.opacity(hover ? 0.14 : 0)))
                .scaleEffect(hover ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

// MARK: - Now playing

struct NowPlayingCard: View {
    @ObservedObject var player: NowPlaying

    var body: some View {
        HStack(spacing: 14) {
            ArtView(image: player.artwork, size: 112, radius: 14)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                .onTapGesture { player.openPlayer() }
            if let i = player.info {
                VStack(alignment: .leading, spacing: 0) {
                    Text(i.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(i.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        .padding(.top, 2)
                    Spacer(minLength: 6)
                    Progress(player: player, duration: i.duration)
                    HStack(spacing: 6) {
                        IconButton(icon: "backward.fill", size: 14) { player.previous() }
                        IconButton(icon: i.playing ? "pause.fill" : "play.fill", size: 15, pad: 36, filled: true) { player.playPause() }
                        IconButton(icon: "forward.fill", size: 14) { player.next() }
                        Spacer()
                        Text(i.app.name).font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    .padding(.top, 6)
                }
                .frame(height: 112)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing playing").font(.system(size: 15, weight: .semibold))
                    Text("Play something in Spotify or Music").font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}

struct Progress: View {
    @ObservedObject var player: NowPlaying
    var duration: Double
    @State private var hover = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let e = player.elapsed(at: ctx.date)
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: duration > 0 ? g.size.width * e / duration : 0)
                    }
                    .frame(height: hover ? 6 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { loc in player.seek(to: loc.x / g.size.width) }
                }
                .frame(height: 10)
                HStack {
                    Text(fmt(e)); Spacer(); Text("-" + fmt(max(0, duration - e)))
                }
                .font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.45))
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }

    private func fmt(_ s: Double) -> String {
        let t = Int(s.rounded(.down))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

// MARK: - Clock + calendar

struct ClockCard: View {
    @ObservedObject var calendar: CalendarModel

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 0) {
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 34, weight: .light, design: .rounded)).monospacedDigit()
                Text(ctx.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 8)
                event(now: ctx.date)
            }
            .frame(height: 112, alignment: .topLeading)
        }
    }

    @ViewBuilder private func event(now: Date) -> some View {
        if let e = calendar.next {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.color)).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(when(e, now: now)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(height: 32)
        } else {
            Label(calendar.access ? "No more events" : "Calendar access off",
                  systemImage: calendar.access ? "calendar" : "calendar.badge.exclamationmark")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.45))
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

// MARK: - Shelf

struct ShelfView: View {
    @ObservedObject var shelf: Shelf

    var body: some View {
        if shelf.items.isEmpty {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(.white.opacity(0.25))
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22))
                        Text("Drop files here to keep them handy").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.5))
                }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items, id: \.self) { url in ShelfItem(url: url, shelf: shelf) }
                    }
                }
                HStack {
                    Text("Drag out to use · click to open").font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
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
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .onAppear { Shelf.thumbnail(for: url, size: 64) { thumb = $0 } }
    }
}
