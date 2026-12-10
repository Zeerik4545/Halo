import SwiftUI
import WebKit

/// Plays Resources/Circles.svg (an SMIL-animated SVG) in a tiny transparent web view.
/// Native image views can't run SVG animation, WebKit can.
final class SVGSpinnerStore {
    static let shared = SVGSpinnerStore()
    let html: String?
    private let config = WKWebViewConfiguration()
    private var warm: WKWebView?

    private init() {
        let svg = Bundle.main.url(forResource: "Circles", withExtension: "svg")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        html = svg.map {
            """
            <html><head><style>
            html,body{margin:0;padding:0;background:transparent;overflow:hidden;width:100%;height:100%}
            svg{width:100%;height:100%;display:block}
            </style></head><body>\($0)</body></html>
            """
        }
        // Keep one hidden view alive so the web content process is already running.
        if html != nil { warm = makeView() }
    }

    func makeView() -> WKWebView {
        let w = PassthroughWebView(frame: .zero, configuration: config)
        w.setValue(false, forKey: "drawsBackground")
        if let html { w.loadHTMLString(html, baseURL: nil) }
        return w
    }
}

/// Never takes clicks, so hovering and clicking the notch behave as before.
final class PassthroughWebView: WKWebView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct SVGWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { SVGSpinnerStore.shared.makeView() }
    func updateNSView(_ v: WKWebView, context: Context) {}
}

/// Claude's "working" spinner: the user's SVG, or the ray burst if it's missing.
struct ClaudeSpinner: View {
    var body: some View {
        if SVGSpinnerStore.shared.html != nil { SVGWebView() } else { ClaudeBurst() }
    }
}
