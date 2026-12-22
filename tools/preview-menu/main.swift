import SwiftUI
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory); let out = CommandLine.arguments[1]
func spin(_ s: Double) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { app.sendEvent(ev) } } }
let t = Tone(); t.modes = Mode.originals; t.connected = true; t.on = true; t.volume = 0.45
var ph = 0; let sc = Scope(); sc.source = { n in ph += 700; return ((0..<n).map { q in let x = Double(q + ph)/44100; var s = 0.0; for k in 0..<40 { let f = 45*pow(1.165, Double(k)); s += sin(2 * .pi*f*x + Double(k*k))*0.2/pow(f/45, 0.55)*(0.55 + 0.45*sin(Double(k)*1.3)) }; return Float(s) }, 44100) }
var shots: [NSImage] = []
for i in [0, 1, 3, 7] { if i == 7 { t.addMode(); t.addMode() } else { t.choose(i) }
  for q in 0..<40 { sc.advance(1000 + Double(i)*10 + Double(q)*0.033, target: t.v, on: true) }
  let h = NSHostingView(rootView: MenuPanel(t: t, scope: sc, still: BarsRenderer().image(sc.latest, size: .init(width: 308, height: 108), glass: t.mode.look.wall.ns.blended(withFraction: 0.86, of: .black)!)))
  let w = NSWindow(contentRect: .init(origin: .init(x: -4000, y: -3000), size: h.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false); w.backgroundColor = .clear; w.isOpaque = false; w.contentView = h; w.orderFrontRegardless(); spin(1.6)
  let r = h.bitmapImageRepForCachingDisplay(in: h.bounds)!; h.cacheDisplay(in: h.bounds, to: r); let im = NSImage(size: h.bounds.size); im.addRepresentation(r); shots.append(im); print("panel size", h.bounds.size) }
let W = 360.0*4, Hh = shots.map(\.size.height).max()! + 40
NSImage(size: .init(width: W, height: Hh), flipped: false) { r in NSColor(white: 0.35, alpha: 1).setFill(); r.fill(); for (k, s) in shots.enumerated() { s.draw(in: .init(x: 10 + Double(k)*360, y: Hh - 20 - s.size.height, width: s.size.width, height: s.size.height)) }
  for (k, st) in [[12,20,28,20,12],[30,18,24,10,16],[8,26,14,32,20]].enumerated() { LiveIcon.image(st).draw(in: .init(x: 20 + Double(k)*40, y: 0, width: 20, height: 18)) }; return true }.png(out + "/menu.png")
