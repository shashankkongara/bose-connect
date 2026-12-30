import SceneKit
import SwiftUI

extension RGB { var color: Color { Color(nsColor: ns) } }

final class Tone: ObservableObject {
    @Published var on: Bool { didSet { UserDefaults.standard.set(on, forKey: "toneOn"); changed?() } }
    @Published var v: [Float] { didSet { UserDefaults.standard.set(v.map(Double.init), forKey: "tone"); push?(v) } }
    @Published var room: Int { didSet { UserDefaults.standard.set(room, forKey: "room") } }
    @Published var modes: [Mode] { didSet { save(modes, "modes") } }
    @Published var style: Style { didSet { save(style, "style") } }
    @Published var tab: SettingsTab?                 // the open settings page, if any
    @Published var focus: Int?
    @Published var visible = true
    @Published var connected = false
    @Published var waiting = false                   // not reconnecting, because headphones are in use
    var missing: String { waiting ? "Headphones in use" : "Looking for speaker" }
    @Published var enabled = true
    @Published var note = ""
    var changed: (() -> Void)?, push: (([Float]) -> Void)?
    @Published var volume: Float?                    // the speaker's own volume, if it reports one
    var setVolume: ((Float) -> Void)?, readVolume: (() -> Void)?, openApp: ((SettingsTab?) -> Void)?
    var toggleKeep: (() -> Void)?, useNow: (() -> Void)?
    init() {
        let d = UserDefaults.standard
        on = d.bool(forKey: "toneOn")
        let saved = (d.array(forKey: "tone") as? [Double])?.map(Float.init) ?? []
        v = saved.count == 6 ? saved : [Float](repeating: 0, count: 6)
        func load<T: Decodable>(_ k: String) -> T? { d.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        let m = ((load("modes") as [Mode]?) ?? []).filter { $0.v.count == 6 }
        modes = m.isEmpty ? Mode.originals : m; 
        var s = load("style") ?? Style(); if !Style.menuSymbols.contains(s.menuSymbol) { s.menuSymbol = LiveIcon.name }      // the old default icon became the live one
        style = s
        room = min(max(0, d.integer(forKey: "room")), (m.isEmpty ? looks.count : m.count) - 1)
    }
    private func save<T: Encodable>(_ x: T, _ k: String) { if let e = try? JSONEncoder().encode(x) { UserDefaults.standard.set(e, forKey: k) } }
    var mode: Mode { modes[min(room, modes.count - 1)] }
    func saveMode() { modes[room].v = v }
    func addMode() {
        guard modes.count < Mode.maxCount else { return }
        var n = "My mode", k = 2; while modes.contains(where: { $0.name == n }) { n = "My mode \(k)"; k += 1 }
        let used = Set(modes.compactMap(\.color)), c = [0x7C5CE0, 0x1BA3A3, 0xE8A317, 0x2FA56B].first { !used.contains($0) }
        modes.append(Mode(name: n, scene: mode.scene, color: c, v: v)); room = modes.count - 1
    }
    func deleteMode() {
        guard modes.count > 1 else { return }
        let i = room, next = max(0, i - 1); if next < i { room = next }          // never point past the end
        modes.remove(at: i); choose(room)
    }
    func moveMode(_ d: Int) { let j = room + d; guard modes.indices.contains(j) else { return }; modes.swapAt(room, j); room = j }
    func resetModes() { room = 0; modes = Mode.originals; choose(0) }
    func toggleEven() { v[5] = v[5] > 0 ? 0 : 1; if !on { on = true } }
    func set(_ i: Int, _ x: Float) {
        let r = i == 0 ? max(0, min(12, x)) : max(-12, min(12, x)), y = r.rounded()
        if v[i] != y { v[i] = y }
        if !on { on = true }
    }
    func choose(_ i: Int) { room = i; v = modes[i].v; if !on { on = true } }
}

/// The live 3D room. SceneKit draws it on its own thread, separate from the controls.
struct RoomView: NSViewRepresentable {
    @ObservedObject var t: Tone
    let scope: Scope
    static weak var current: SCNView?
    @Environment(\.accessibilityReduceMotion) var calm
    final class Driver: NSObject, SCNSceneRendererDelegate {
        let room = Room(); weak var view: SCNView?
        let lock = NSLock(); var calm = false, focus: Int?, shown = "", quietSince = 0.0, fps = 60
        let scope: Scope
        init(_ s: Scope) { scope = s }
        func renderer(_ r: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            let f = scope.latest
            lock.lock(); let c = calm, k = focus; lock.unlock()
            SCNTransaction.begin(); SCNTransaction.disableActions = true; SCNTransaction.animationDuration = 0
            room.focus = k; room.move(levels: f.energy, values: f.values, glow: f.glow, calm: c)
            SCNTransaction.commit()
            if f.energy.max()! > 0.01 || k != nil { quietSince = time }
            let want = time - quietSince > 2 ? 8 : 60                  // slow right down in silence
            if want != fps { fps = want; DispatchQueue.main.async { [self] in view?.preferredFramesPerSecond = want } }
        }
    }
    func makeCoordinator() -> Driver { Driver(scope) }
    func makeNSView(context: Context) -> SCNView {
        let v = SCNView(), d = context.coordinator
        v.scene = d.room.scene; v.pointOfView = d.room.camera; v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60; v.rendersContinuously = true; v.isPlaying = true; v.delegate = d; d.view = v; Self.current = v
        v.setAccessibilityElement(false)
        return v
    }
    func updateNSView(_ v: SCNView, context: Context) {
        let d = context.coordinator
        d.lock.lock(); d.calm = calm; d.focus = t.focus; d.lock.unlock()
        let k = t.mode.key; if d.shown != k { d.room.apply(t.mode.look, animated: d.shown != ""); d.shown = k }
        d.room.dim(t.on && t.connected)
    }
    static func dismantleNSView(_ v: SCNView, coordinator: Driver) { v.isPlaying = false; v.delegate = nil; v.scene = nil }
}

/// A tall, thick control: drag anywhere on it. Fills up or down from zero.
struct Fader: View {
    @ObservedObject var t: Tone
    let i: Int, name: String, color: Color, look: Look
    @State private var start: Float?
    @State private var lastClick = Date.distantPast
    @State private var over = false
    private var value: Float { t.v[i] }
    private var bipolar: Bool { i != 0 }
    var body: some View {
        let ink = look.text.color, held = start != nil
        VStack(spacing: 8) {
            GeometryReader { g in
                let h = g.size.height, w = g.size.width, zero = bipolar ? h/2 : h
                let y = bipolar ? h/2 - Double(value)/12*(h/2) : h - Double(value)/12*h
                ZStack(alignment: .top) {
                    Rectangle().fill(ink.opacity(over || held ? 0.12 : 0.07))
                    Rectangle().fill((t.on ? color : ink).opacity(i == 0 ? 0.10 : 0.26))
                    Rectangle().fill(t.on ? color : ink.opacity(0.35)).frame(height: max(0, abs(y - zero))).offset(y: min(y, zero))
                    if bipolar { Rectangle().fill(ink.opacity(0.45)).frame(height: 2).offset(y: h/2 - 1) }
                    // Handle: always visible, always inside
                    Capsule().fill(.white).overlay(Capsule().strokeBorder(.black.opacity(0.15))).frame(width: w - 20, height: 9)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1).offset(y: min(h - 15, max(6, y - 4.5)))
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                    if start == nil { start = value; t.focus = i }
                    if abs(e.translation.height) >= 2 { t.set(i, start! - Float(e.translation.height / (bipolar ? h/2 : h) * 12)) }
                }.onEnded { e in
                    if abs(e.translation.height) < 2 && abs(e.translation.width) < 2 {      // a click jumps there
                        let p = Float(bipolar ? (h/2 - e.location.y)/(h/2) : (h - e.location.y)/h) * 12
                        let again = e.time.timeIntervalSince(lastClick) < NSEvent.doubleClickInterval; lastClick = e.time
                        withAnimation(.spring(duration: 0.35)) { t.set(i, again || abs(p) < 1 ? 0 : p) }
                    }
                    start = nil; t.focus = nil
                })
            }
            .scaleEffect(held ? 1.03 : 1).animation(.spring(duration: 0.25), value: held).onHover { over = $0 }
            VStack(spacing: 2) {
                Text(name).font(.system(size: 16, weight: .semibold))
                Text(value == 0 ? "0" : String(format: "%+.0f", value)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(value)))
            }
        }
        .foregroundStyle(ink).frame(width: 78)
        .help("Drag up or down. Double-click for zero.")
        .accessibilityRepresentation { Slider(value: Binding(get: { value }, set: { t.set(i, $0) }), in: bipolar ? -12...12 : 0...12, step: 1) { Text(name) } }
    }
}

let curveN = 129                                  // band centres fall exactly on samples
let curveF = (0..<curveN).map { fOf(Double($0) / Double(curveN - 1)) }
/// Live bars with the real EQ curve over them. Each band owns a full-height section you can drag anywhere.
struct Display: View {
    @ObservedObject var t: Tone
    let scope: Scope, look: Look
    var always = false
    @State private var hover: Int?
    @State private var start: Float?
    @State private var lastClick = Date.distantPast
    private let span = BarsRenderer.span
    var still: NSImage?
    var glass: NSColor { look.wall.ns.blended(withFraction: 0.86, of: .black)! }

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let still { Image(nsImage: still).resizable() } else { BarsView(t: t, scope: scope, hot: t.focus ?? hover ?? 0, glass: glass, always: always) }
            }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay { GeometryReader { g in
                    let h = g.size.height
                    Color.clear.contentShape(Rectangle())
                        .onContinuousHover { if case .active(let p) = $0 { hover = band(p.x, g.size.width) } else { hover = nil } }
                        .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                            let i = t.focus ?? band(e.startLocation.x, g.size.width)
                            if start == nil { start = t.v[i]; t.focus = i }
                            if abs(e.translation.height) >= 2 { t.set(i, start! - Float(e.translation.height/(h/2)*span)) }
                        }.onEnded { e in
                            let i = band(e.startLocation.x, g.size.width)
                            if abs(e.translation.height) < 2 && abs(e.translation.width) < 2 {        // click jumps, double-click resets
                                let p = Float((h/2 - e.location.y)/(h/2)*span), again = e.time.timeIntervalSince(lastClick) < NSEvent.doubleClickInterval
                                lastClick = e.time; t.set(i, again || abs(p) < 1 ? 0 : p)
                            }
                            start = nil; t.focus = nil
                        })
                } }
                .accessibilityChildren { ForEach(bands, id: \.i) { b in Slider(value: Binding(get: { t.v[b.i] }, set: { t.set(b.i, $0) }), in: -12...12, step: 1) { Text(b.name) } } }
            HStack(spacing: 0) {
                ForEach(bands, id: \.i) { b in
                    VStack(spacing: 2) {
                        HStack(spacing: 6) {
                            Circle().fill(b.color.color).frame(width: 10, height: 10)
                            Text(b.name).font(.system(size: 16, weight: .semibold))
                        }
                        Text(t.v[b.i] == 0 ? "0" : String(format: "%+.0f", t.v[b.i])).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    }.frame(maxWidth: .infinity)
                }
            }.accessibilityHidden(true)
        }.foregroundStyle(look.text.color).help("Drag any section up or down. Double-click for zero.")
    }
    func band(_ x: Double, _ w: Double) -> Int { max(1, min(4, Int(x/w*4) + 1)) }
}

/// Original or Enhanced: says what each side does, so comparing takes one click.
struct CompareSwitch: View {
    @Binding var on: Bool
    @Namespace private var slot
    @State private var hover: Bool?
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { side in
                Button { withAnimation(.spring(duration: 0.32, bounce: 0.18)) { on = side } } label: {
                    HStack(spacing: 6) {
                        if side { Image(systemName: "waveform").font(.system(size: 12, weight: .bold)) }
                        Text(side ? "Enhanced" : "Original").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(on == side ? Color.black.opacity(0.85) : .white.opacity(hover == side ? 1 : 0.88))
                    .frame(width: side ? 112 : 88, height: 28)
                    .background { if on == side { Capsule().fill(.white).shadow(color: .black.opacity(0.25), radius: 3, y: 1).matchedGeometryEffect(id: "thumb", in: slot) } }
                    .contentShape(Capsule())
                }.buttonStyle(.plain).onHover { hover = $0 ? side : nil }.accessibilityAddTraits(on == side ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(.black.opacity(0.50)))
        .help("Original is the untouched sound. Enhanced uses your settings.")
        .accessibilityElement(children: .contain).accessibilityLabel("Sound")
    }
}

struct RoomTile: View {
    let m: Mode, chosen: Bool, edited: Bool, look: Look, act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 6) {
                Thumb(m: m).scaleEffect(over ? 1.06 : 1).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).inset(by: -4).strokeBorder(look.text.color.opacity(chosen ? 1 : 0), lineWidth: 2.5) }
                HStack(spacing: 4) {
                    Text(m.title).font(.system(size: 14, weight: chosen ? .bold : .medium))
                    if chosen && edited { Text("edited").font(.system(size: 13)).foregroundStyle(look.soft.color) }
                }.lineLimit(1).padding(.leading, 1)
            }.foregroundStyle(look.text.color).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(.easeOut(duration: 0.2), value: over)
        .accessibilityLabel("\(m.title) mode").accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct Panel: View {
    @ObservedObject var t: Tone
    let scope: Scope
    var still: NSImage?, stillBars: NSImage?      // stand in for the live drawing in test renders
    var look: Look { t.mode.look }
    var open: Bool { t.tab != nil }
    func show(_ x: SettingsTab?) { withAnimation(.spring(duration: 0.42, bounce: 0.08)) { t.tab = x } }
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Group {
                    if let still { Image(nsImage: still).resizable().aspectRatio(contentMode: .fill).frame(minWidth: 0, minHeight: 0).clipped() } else { RoomView(t: t, scope: scope) }
                }.offset(x: open ? -SettingsDrawer.width/2 : 0)              // keeps the speaker centred in the space left over
                HStack(spacing: 8) {
                    SpeakerBadge(t: t)
                    Spacer(minLength: 4)
                    if t.style.showEven { RoundButton(symbol: "arrow.up.and.down", name: "Even out volume", on: t.v[5] > 0) { t.toggleEven() } }
                    if t.style.showKeep { RoundButton(symbol: "link", name: "Stay connected", on: t.enabled) { t.toggleKeep?() } }
                    if t.style.showCompare { CompareSwitch(on: $t.on).fixedSize() }
                    if !open { RoundButton(symbol: "gearshape.fill", name: "Settings", on: false) { show(.bar) } }
                }.frame(height: 52).padding(.leading, 92).padding(.trailing, open ? SettingsDrawer.width + 12 : 14)
            }.frame(minHeight: 270).clipped()
            HStack(alignment: .top, spacing: 26) {
                HStack(alignment: .top, spacing: 16) {
                    Fader(t: t, i: 0, name: "Boost", color: look.text.color.opacity(0.72), look: look)
                    Display(t: t, scope: scope, look: look, still: stillBars).frame(width: 452)
                }
                VStack(alignment: .leading, spacing: 14) {
                    let n = t.modes.count, cols = n > 6 ? 4 : 3
                    Grid(horizontalSpacing: 14, verticalSpacing: 12) {
                        ForEach(0..<max(1, (n + cols - 1)/cols), id: \.self) { r in GridRow { ForEach(0..<cols, id: \.self) { c in let i = r*cols + c
                            if i < n {
                                RoomTile(m: t.modes[i], chosen: t.room == i, edited: t.v != t.modes[i].v, look: look) { withAnimation(.easeInOut(duration: 0.6)) { t.choose(i) } }
                                    .contextMenu {
                                        Button("Customize…") { t.choose(i); show(.modes) }
                                        if t.room == i { Button("Save Current Sound") { t.saveMode() }.disabled(t.v == t.modes[i].v) }
                                    }
                            } else { Color.clear }
                        } } }
                    }
                    if !t.note.isEmpty { Text(t.note).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
                    HStack(spacing: 14) {
                        OptionCard(icon: "arrow.up.and.down", name: "Even out\nvolume", info: "Raises quiet parts and lowers loud ones", on: t.v[5] > 0, look: look) { t.toggleEven() }
                        OptionCard(icon: "link", name: "Stay\nconnected", info: "Reconnects the speaker whenever it drops", on: t.enabled, look: look) { t.toggleKeep?() }
                    }
                }.frame(maxWidth: .infinity).opacity(open ? 0 : 1).allowsHitTesting(!open).accessibilityHidden(open)
            }
            .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 20).frame(height: 332)
            .foregroundStyle(look.text.color).background(look.surface.color)
        }
        .overlay(alignment: .trailing) { if open { SettingsDrawer(t: t).transition(.move(edge: .trailing)) } }
        .frame(minWidth: 1020, minHeight: 600).environment(\.colorScheme, look.dark ? .dark : .light).ignoresSafeArea()
    }
}
