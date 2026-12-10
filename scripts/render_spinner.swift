// Renders Resources/Circles.svg (SMIL-animated) into a PNG frame sequence that Halo plays natively.
// The 512 px drawing's 1 px lines and 5 px dots vanish at notch size, so this draws them bolder;
// the animation itself is untouched. Run: swiftc -O scripts/render_spinner.swift -o /tmp/rs && /tmp/rs
import AppKit
import WebKit

let fps = 30.0, duration = 5.0, sizePt: CGFloat = 52
let frames = Int(fps * duration)
var svg = try! String(contentsOfFile: "Resources/Circles.svg", encoding: .utf8)
svg = svg.replacingOccurrences(of: "M0,-2.5C1.381,-2.5,2.5,-1.381,2.5,0C2.5,1.381,1.381,2.5,0,2.5C-1.381,2.5,-2.5,1.381,-2.5,0C-2.5,-1.381,-1.381,-2.5,0,-2.5Z",
                               with: "M0,-12A12,12,0,1,1,0,12A12,12,0,1,1,0,-12Z")
         .replacingOccurrences(of: "stroke-width=\"1\"", with: "stroke-width=\"10\"")
let html = "<html><head><style>html,body{margin:0;background:transparent;overflow:hidden;width:100%;height:100%}svg{width:100%;height:100%;display:block}</style></head><body>\(svg)</body></html>"

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let win = NSWindow(contentRect: NSRect(x: 40, y: 40, width: sizePt, height: sizePt), styleMask: .borderless, backing: .buffered, defer: false)
win.isOpaque = false; win.backgroundColor = .clear
let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: sizePt, height: sizePt))
wv.setValue(false, forKey: "drawsBackground")
win.contentView = wv
win.orderFrontRegardless()
wv.loadHTMLString(html, baseURL: nil)

try? FileManager.default.removeItem(atPath: "Resources/spinner")
try! FileManager.default.createDirectory(atPath: "Resources/spinner", withIntermediateDirectories: true)

func render(_ i: Int) {
    guard i < frames else { print("wrote \(frames) frames"); exit(0) }
    let t = Double(i) / fps
    // Freeze SMIL at an exact time, then snapshot: frames are deterministic, not timing-dependent.
    wv.evaluateJavaScript("var s=document.querySelector('svg');s.pauseAnimations();s.setCurrentTime(\(t));") { _, _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            let cfg = WKSnapshotConfiguration()
            cfg.afterScreenUpdates = true
            wv.takeSnapshot(with: cfg) { img, _ in
                guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { fatalError("snapshot failed") }
                try! png.write(to: URL(fileURLWithPath: String(format: "Resources/spinner/f%03d.png", i)))
                render(i + 1)
            }
        }
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { render(0) }
app.run()
