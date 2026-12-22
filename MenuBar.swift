import AppKit
import SwiftUI

/// The controls you reach for most, one click away in the menu bar.
struct MenuPanel: View {
    static let width = 340.0
    @ObservedObject var t: Tone
    let scope: Scope
    var still: NSImage?
    @Environment(\.accessibilityReduceMotion) var calm
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        let look = t.mode.look, n = t.modes.count, cols = n > 6 ? 4 : 3
        VStack(spacing: 14) {
            header(look)
            VStack(spacing: 14) {
                Picks(all: [false, true], name: { $0 ? "Enhanced" : "Original" }, now: t.on, look: look) { t.on = $0 }
                Display(t: t, scope: scope, look: look, always: true, still: still).frame(height: 166)
                VStack(spacing: 8) {
                    if let v = t.volume {
                        Slide(symbol: v < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill", name: "Volume", value: Double(v), text: "\(Int((v*100).rounded()))%", look: look) { t.volume = Float($0); t.setVolume?(Float($0)) }
                    }
                    Slide(symbol: "bolt.fill", name: "Boost", value: Double(t.v[0]/12), text: t.v[0] == 0 ? "0" : String(format: "%+.0f", t.v[0]), look: look) { t.set(0, Float($0*12)) }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) {
                    ForEach(Array(t.modes.enumerated()), id: \.element.id) { i, m in
                        Button { withAnimation(calm ? nil : .easeInOut(duration: 0.4)) { t.choose(i) } } label: {
                            VStack(spacing: 6) {
                                Thumb(m: m).frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: -3.5).strokeBorder(look.text.color.opacity(i == t.room ? 1 : 0), lineWidth: 2.5) }
                                Text(m.title).font(.system(size: 13, weight: i == t.room ? .bold : .medium)).lineLimit(1)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("\(m.title) mode").accessibilityAddTraits(i == t.room ? .isSelected : [])
                    }
                }
                HStack(spacing: 8) {
                    chip("arrow.up.and.down", "Even out", t.v[5] > 0, look, help: "Raises quiet parts and lowers loud ones") { t.toggleEven() }
                    chip("link", "Stay connected", t.enabled, look, help: "Reconnects the speaker whenever it drops") { t.toggleKeep?() }
                }
            }.padding(.horizontal, 16).padding(.bottom, 16)
        }
        .frame(width: Self.width).foregroundStyle(look.text.color).background(look.surface.color)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.text.color.opacity(0.16)) }
        .environment(\.colorScheme, look.dark ? .dark : .light)
        .onReceive(clock) { _ in t.readVolume?() }
    }
    func header(_ look: Look) -> some View {
        Thumb(m: t.mode).frame(height: 96)
            .overlay { LinearGradient(colors: [.black.opacity(0.72), .black.opacity(0.42), .black.opacity(0.10)], startPoint: .leading, endPoint: .trailing) }
            .overlay {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.style.title).font(.system(size: 18, weight: .bold))
                        HStack(spacing: 6) {
                            Circle().fill(t.connected ? Color(red: 0.27, green: 0.86, blue: 0.50) : .orange).frame(width: 8, height: 8)
                            Text(t.connected ? "Connected, \(t.mode.title)" : "Looking for speaker").font(.system(size: 13, weight: .medium))
                        }
                    }.lineLimit(1)
                    Spacer(minLength: 4)
                    RoundButton(symbol: "macwindow", name: "Open Bose Connect", on: false) { t.openApp?(nil) }
                    RoundButton(symbol: "gearshape.fill", name: "Settings", on: false) { t.openApp?(.bar) }
                }.foregroundStyle(.white).padding(.horizontal, 16)
            }
    }
    func chip(_ symbol: String, _ name: String, _ on: Bool, _ look: Look, help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 13, weight: .bold)); Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
                .foregroundStyle(on ? look.surface.color : look.text.color).frame(maxWidth: .infinity).frame(height: 36)
                .background(Capsule().fill(look.text.color.opacity(on ? 1 : 0.10))).contentShape(Capsule())
        }.buttonStyle(.plain).help(help).accessibilityRepresentation { Toggle(name, isOn: Binding(get: { on }, set: { _ in act() })) }
    }
}

/// A thick bar: press or drag anywhere on it.
struct Slide: View {
    let symbol: String, name: String, value: Double, text: String, look: Look, set: (Double) -> Void
    var body: some View {
        let ink = look.text.color
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 22)
            GeometryReader { g in
                let w = g.size.width, x = max(0, min(1, value))
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.13))
                    Capsule().fill(ink.opacity(0.80)).frame(width: 24 + (w - 24)*x)
                    Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 2, y: 1).padding(3).frame(width: 24).offset(x: (w - 24)*x)
                }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { set(max(0, min(1, ($0.location.x - 12)/(w - 24)))) })
            }.frame(height: 24)
            Text(text).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit().frame(width: 42, alignment: .trailing)
        }.help(name).accessibilityRepresentation { Slider(value: Binding(get: { value }, set: { set($0) }), in: 0...1) { Text(name) } }
    }
}

/// A floating panel under the menu bar icon. Closes when you click elsewhere or press Escape.
final class MenuWindow: NSPanel {
    var gone: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ s: Any?) { gone?() }
    override func resignKey() { super.resignKey(); gone?() }
    init(_ view: NSView) {
        super.init(contentRect: .init(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true; level = .popUpMenu; isReleasedWhenClosed = false; hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]; animationBehavior = .none; contentView = view
    }
    func show(under r: NSRect, on screen: NSScreen?) {
        let v = (screen ?? NSScreen.main)?.visibleFrame ?? r, s = contentView!.fittingSize
        let at = NSRect(x: max(v.minX + 8, min(v.maxX - s.width - 8, r.midX - s.width/2)), y: max(v.minY + 8, r.minY - 6 - s.height), width: s.width, height: s.height)
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        alphaValue = calm ? 1 : 0; setFrame(calm ? at : at.offsetBy(dx: 0, dy: 10), display: true); makeKeyAndOrderFront(nil)
        if !calm { NSAnimationContext.runAnimationGroup { c in c.duration = 0.2; c.timingFunction = .init(name: .easeOut); animator().alphaValue = 1; animator().setFrame(at, display: true) } }
    }
}

/// Five small bars in the menu bar that move with the music. Rests in silence.
final class LiveIcon {
    static let name = "live"
    private let scope = Scope(main: false)
    private var timer: Timer?, last: [Int] = [], quiet = 0, fast = false
    private weak var button: NSStatusBarButton?
    init(_ b: NSStatusBarButton, source: @escaping (Int) -> ([Float], Double)?) { button = b; scope.source = source; draw([0, 0, 0, 0, 0]); pace(false) }
    func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }
    private func pace(_ f: Bool) {
        fast = f; timer?.invalidate()
        let t = Timer(timeInterval: f ? 1.0/8 : 0.7, repeats: true) { [weak self] _ in self?.step() }
        t.tolerance = f ? 0.02 : 0.2; RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func step() {
        let f = scope.advance(CACurrentMediaTime(), target: [0,0,0,0,0,0], on: true)
        let v = (0..<5).map { k in Double(f.level[(k*12)..<(k*12 + 12)].max() ?? 0) }
        draw(v)
        quiet = v.max()! < 0.03 ? quiet + 1 : 0
        if fast && quiet > 16 { pace(false) } else if !fast && quiet == 0 { pace(true) }
    }
    static func image(_ steps: [Int]) -> NSImage {
        let i = NSImage(size: .init(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            for (k, s) in steps.enumerated() { let h = Double(s)/2; NSBezierPath(roundedRect: .init(x: 1.5 + Double(k)*3.6, y: 9 - h/2, width: 2.4, height: h), xRadius: 1.2, yRadius: 1.2).fill() }
            return true
        }
        i.isTemplate = true; i.accessibilityDescription = "Bose Connect"; return i
    }
    private func draw(_ v: [Double]) {
        let rest = [6.0, 10, 14, 10, 6]                                    // a calm speaker-like shape when nothing plays
        let loud = min(1, (v.max() ?? 0)*4), s = zip(v, rest).map { x, r in Int(((1 - loud)*r/2 + loud*(1.5 + min(1, x*1.15)*6.5)).rounded()*4) }
        // macOS copies the icon to every display on each change, so small wobbles are skipped.
        if last.isEmpty || zip(s, last).map({ abs($0 - $1) }).reduce(0, +) >= 8 || (loud == 0 && s != last) { last = s; button?.image = Self.image(s) }
    }
}
