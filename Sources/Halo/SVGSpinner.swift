import SwiftUI

/// Plays the user's Circles.svg animation from pre-rendered frames (Resources/spinner, made by
/// scripts/render_spinner.swift). Native playback: no WebKit, never throttled, cheap.
final class SpinnerFrames {
    static let shared = SpinnerFrames()
    let images: [NSImage]
    let fps = 30.0

    private init() {
        var out: [NSImage] = []
        if let dir = Bundle.main.resourceURL?.appendingPathComponent("spinner") {
            for i in 0..<1000 {
                let url = dir.appendingPathComponent(String(format: "f%03d.png", i))
                guard let img = NSImage(contentsOf: url) else { break }
                out.append(img)
            }
        }
        images = out
    }
}

/// Claude's "working" spinner: the user's animation, or the ray burst if the frames are missing.
struct ClaudeSpinner: View {
    var body: some View {
        let f = SpinnerFrames.shared
        if f.images.isEmpty {
            ClaudeBurst()
        } else {
            TimelineView(.animation(minimumInterval: 1 / f.fps)) { ctx in
                let i = Int(ctx.date.timeIntervalSinceReferenceDate * f.fps) % f.images.count
                Image(nsImage: f.images[i])
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(1.22)   // the drawing fills ~80% of its frame; let it fill the box
            }
        }
    }
}
