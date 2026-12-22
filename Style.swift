import AppKit
import SceneKit
import SwiftUI

extension RGB {
    init(h: Double, s: Double, b: Double) { let c = NSColor(hue: h, saturation: min(1, max(0, s)), brightness: min(1, max(0, b)), alpha: 1).usingColorSpace(.sRGB)!; r = c.redComponent; g = c.greenComponent; self.b = c.blueComponent }
    var hsb: (h: Double, s: Double, b: Double) { let c = NSColor(deviceRed: r, green: g, blue: b, alpha: 1); return (c.hueComponent, c.saturationComponent, c.brightnessComponent) }
    var hex: Int { Int((r*255).rounded()) << 16 | Int((g*255).rounded()) << 8 | Int((b*255).rounded()) }
    var luma: Double { 0.2126*pow(r, 2.2) + 0.7152*pow(g, 2.2) + 0.0722*pow(b, 2.2) }
}

let sceneNames = ["Window", "Party", "Spotlight", "Cinema", "Lamp", "Moonlight"]
let sceneSymbols = ["window.vertical.closed", "party.popper.fill", "light.recessed.fill", "film.fill", "lamp.desk.fill", "moon.stars.fill"]
let swatches = [0xE5484D, 0xF0762B, 0xE8A317, 0x2FA56B, 0x1BA3A3, 0x3B82F6, 0x7C5CE0, 0xE0569B, 0x7A8494]

/// One mode: a sound, a room and a colour. All of it is the user's to change.
struct Mode: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var scene: Int
    var color: Int?
    var v: [Float]
    init(name: String, scene: Int, color: Int?, v: [Float]) { id = UUID(); self.name = name; self.scene = scene; self.color = color; self.v = v }
    static let maxCount = 8
    static var originals: [Mode] { looks.enumerated().map { Mode(name: $1.name, scene: $0, color: nil, v: $1.v) } }
    var base: Look { looks[max(0, min(looks.count - 1, scene))] }
    var title: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled" : name }
    /// Same room, new paint: keeps each surface's brightness so text stays readable in any colour.
    var look: Look {
        let l = base; guard let color else { return l }
        let c = RGB(color).hsb, k = min(1, c.s/0.55)
        func hue(_ x: RGB, _ least: Double = 0) -> RGB { let q = x.hsb; return RGB(h: c.h, s: max(q.s, least)*k, b: q.b) }
        return Look(name: l.name, v: v, wall: hue(l.wall, l.gobo == .window ? 0.36 : 0.62), floor: l.dark ? hue(l.floor, 0.5) : l.floor, key: l.key, surface: hue(l.surface, l.dark ? 0.5 : 0.05),
                    text: hue(l.text), soft: hue(l.soft), keyPower: l.keyPower, fill: l.fill, gobo: l.gobo, dark: l.dark)
    }
    var key: String { "\(scene)-\(color ?? -1)" }
    /// A clear, bright colour that stands for this mode.
    var accent: RGB { if let color { return RGB(color) }; let q = base.wall.hsb; return RGB(h: q.h, s: max(0.42, min(0.72, q.s)), b: max(0.62, min(0.86, q.b*1.5))) }
}

enum BadgeStyle: String, Codable, CaseIterable { case glass = "Glass", color = "Color", plain = "Plain" }
enum BadgeLine: String, Codable, CaseIterable { case status = "Status", mode = "Status and mode", none = "Hidden" }
enum IconDesign: String, Codable, CaseIterable { case room = "Speaker", cone = "Cone", waves = "Waves", bars = "Bars" }
struct Style: Codable, Equatable {
    var name = "Bose Bluetooth"
    var symbol = "hifispeaker.fill"
    var accent: Int?
    var badge = BadgeStyle.glass
    var line = BadgeLine.status
    var showCompare = true
    var showEven = false
    var showKeep = false
    var icon = IconDesign.room
    var iconColor: Int?
    var iconFollows = false
    var menuSymbol = "hifispeaker"
    static let symbols = ["hifispeaker.fill", "homepod.fill", "waveform", "music.note", "headphones", "tv.fill", "sofa.fill", "bed.double.fill", "star.fill"]
    static let menuSymbols = ["hifispeaker", "hifispeaker.fill", "homepod.fill", "speaker.wave.2.fill", "waveform", "music.note", "slider.vertical.3", "headphones", "star.fill"]
    var title: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Speaker" : name }
}
enum SettingsTab: String, CaseIterable { case bar = "Top bar", modes = "Modes", icon = "App icon" }

/// Pictures of recoloured rooms, rendered from the real 3D scene in the background and kept in memory.
final class Art: ObservableObject {
    static let shared = Art()
    @Published private(set) var made: [String: NSImage] = [:]
    private var latest: [String: String] = [:]
    private let queue = DispatchQueue(label: "art", qos: .userInitiated)
    private var room: Room?
    static let bundled: [NSImage?] = looks.map { Bundle.main.image(forResource: "room-\($0.name)") }

    func tile(_ m: Mode) -> NSImage? {
        if m.color == nil { return Self.bundled[max(0, min(looks.count - 1, m.scene))] }
        return ask(slot: m.id.uuidString, key: "tile-" + m.key) { r in
            let s = m.scene % 2 == 0 ? -1.0 : 1.0
            r.apply(m.look, animated: false); r.move(levels: [0.6,0.5,0.6,0.5], values: m.v, glow: 1, calm: false); r.hideArcs()
            return r.still(.init(width: 480, height: 270), at: .init(4.4*s, 2.6, 8.4), lookAt: .init(-0.55*s, 1.75, 0))
        }
    }
    func iconRoom(_ m: Mode) -> NSImage? {
        ask(slot: "icon", key: "icon-" + m.key) { r in
            r.apply(m.look, animated: false); r.move(levels: [0.7,0.7,0.7,0.7], values: [0,4,4,4,4,0], glow: 1, calm: false)
            return r.still(.init(width: 824, height: 824), at: .init(0, 2.2, 11.5), lookAt: .init(0, 1.75, 0))
        }
    }
    private func ask(slot: String, key: String, _ draw: @escaping (Room) -> NSImage) -> NSImage? {
        if let i = made[key] { return i }
        if latest[slot] == key { return nil }
        latest[slot] = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [self] in          // while a colour is being dragged, only the last one is drawn
            guard latest[slot] == key else { return }
            queue.async { [self] in
                if room == nil { room = Room() }
                let i = draw(room!)
                DispatchQueue.main.async { [self] in
                    if made.count > 40 { made = [:]; latest = [:] }
                    made[key] = i
                }
            }
        }
        return nil
    }
    func rest() { queue.async { [self] in room = nil } }
}

/// The app icon, drawn on the spot so it can take any colour or follow the mode.
enum IconArt {
    /// nil while the 3D picture is still being drawn.
    static func make(_ d: IconDesign, _ mode: Mode) -> NSImage? {
        let c = mode.accent, q = c.hsb
        let top = RGB(h: q.h, s: q.s*0.80, b: min(1, q.b*1.12 + 0.06)).ns, low = RGB(h: q.h, s: min(1, q.s*1.08), b: q.b*0.56).ns, deep = RGB(h: q.h, s: min(1, q.s*0.9), b: 0.13).ns, rise = RGB(h: q.h, s: min(1, q.s*0.8), b: 0.30).ns
        var art: NSImage?
        if d == .room { art = Art.shared.iconRoom(mode); if art == nil { return nil } }
        return NSImage(size: .init(width: 512, height: 512), flipped: false) { _ in
            let r = NSRect(x: 50, y: 50, width: 412, height: 412), p = NSBezierPath(roundedRect: r, xRadius: 92, yRadius: 92)
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow(); s.shadowColor = NSColor(white: 0, alpha: 0.35); s.shadowBlurRadius = 12; s.shadowOffset = .init(width: 0, height: -5); s.set(); low.setFill(); p.fill()
            NSGraphicsContext.restoreGraphicsState(); NSGraphicsContext.saveGraphicsState(); p.addClip()
            let m = NSPoint(x: 256, y: 256)
            func disc(_ k: Double, _ a: NSColor, _ b: NSColor? = nil) {
                let o = NSBezierPath(ovalIn: .init(x: m.x - k, y: m.y - k, width: 2*k, height: 2*k))
                if let b { NSGradient(starting: a, ending: b)!.draw(in: o, angle: -90) } else { a.setFill(); o.fill() }
            }
            switch d {
            case .room: art!.draw(in: r)
            case .cone:
                NSGradient(starting: top, ending: low)!.draw(in: r, angle: -90)
                disc(168, NSColor(white: 1, alpha: 0.92), NSColor(white: 0.62, alpha: 1)); disc(156, NSColor(white: 0.05, alpha: 1), NSColor(white: 0.17, alpha: 1))
                disc(128, NSColor(white: 0.24, alpha: 1), NSColor(white: 0.10, alpha: 1)); disc(96, NSColor(white: 0.17, alpha: 1), NSColor(white: 0.08, alpha: 1)); disc(58, top, low)
                let g = NSBezierPath(); g.appendArc(withCenter: m, radius: 42, startAngle: 40, endAngle: 140); g.lineWidth = 7; g.lineCapStyle = .round; NSColor(white: 1, alpha: 0.7).setStroke(); g.stroke()
            case .waves:
                NSGradient(starting: rise, ending: deep)!.draw(in: r, angle: -90)
                for (k, b) in bands.enumerated() { for side in [0.0, 180.0] {
                    let a = NSBezierPath(); a.appendArc(withCenter: m, radius: 78 + Double(k)*34, startAngle: side - 46, endAngle: side + 46)
                    a.lineWidth = 17; a.lineCapStyle = .round; b.color.ns.setStroke(); a.stroke()
                } }
                disc(46, .white, RGB(h: q.h, s: q.s*0.25, b: 0.9).ns)
            case .bars:
                NSGradient(starting: rise, ending: deep)!.draw(in: r, angle: -90)
                for (k, h) in [120.0, 206, 262, 176, 232, 150, 96].enumerated() {
                    let b = NSBezierPath(roundedRect: .init(x: 104 + Double(k)*45, y: 256 - h/2, width: 33, height: h), xRadius: 16.5, yRadius: 16.5)
                    NSGradient(starting: .white, ending: RGB(h: q.h, s: q.s*0.75, b: min(1, q.b*1.15)).ns)!.draw(in: b, angle: -90)
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            let e = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 90.5, yRadius: 90.5); e.lineWidth = 3; NSColor(white: 1, alpha: 0.16).setStroke(); e.stroke()
            return true
        }
    }
}
extension Tone {
    /// The look the icon is painted from: the current mode, or the user's own choice.
    var iconMode: Mode {
        if style.iconFollows { return mode }
        return Mode(name: "", scene: 0, color: style.iconColor ?? (style.icon == .room ? nil : 0x1BA3A3), v: [0,0,0,0,0,0])
    }
}
