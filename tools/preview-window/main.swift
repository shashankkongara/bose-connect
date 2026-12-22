import SwiftUI
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let out = CommandLine.arguments[1], room = Room(), S = CGSize(width: 1040, height: 348)
func spin(_ s: Double) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { app.sendEvent(ev) } } }
for (i, v) in [(0, nil), (1, nil), (2, [3,-3,0,8,1,0] as [Float]?), (3, nil), (4, nil), (5, nil)] {
  let t = Tone(); t.connected = true; t.modes = Mode.originals; t.style = Style(); t.choose(i); if let v { t.v = v }
  if i == 1 { t.tab = .bar; t.style.line = .mode; t.style.showKeep = true }
  if i == 3 { t.tab = .modes; t.addMode(); t.modes[6].name = "Game night"; t.modes[6].color = 0x2FA56B; t.v[1] = 6 }
  if i == 5 { t.tab = .icon; t.style.iconFollows = true; t.style.icon = .waves }
  if i == 4 { t.addMode(); t.addMode(); t.style.badge = .color; t.style.showEven = true; t.style.showKeep = true; t.style.name = "Living room"; t.style.symbol = "sofa.fill" }
  room.apply(t.mode.look, animated: false); room.move(levels: [0.75,0.55,0.7,0.5], values: t.v, glow: 1, calm: false)
  let sc = Scope(); var ph = 0
  sc.source = { n in ph += 700; return ((0..<n).map { q in let x = Double(q + ph)/44100; var s = 0.0; for k in 0..<40 { let f = 45*pow(1.165, Double(k)); s += sin(2 * .pi*f*x + Double(k*k))*0.2/pow(f/45, 0.55)*(0.55 + 0.45*sin(Double(k)*1.3)) }; return Float(s) }, 44100) }
  for q in 0..<40 { sc.advance(1000 + Double(q)*0.033, target: t.v, on: true) }
  let w = NSWindow(contentRect: .init(x: -4000, y: -3000, width: 1040, height: 680), styleMask: [.borderless], backing: .buffered, defer: false)
  let h = NSHostingView(rootView: Panel(t: t, scope: sc, still: room.still(.init(width: S.width*2, height: S.height*2)), stillBars: BarsRenderer().image(sc.latest, size: .init(width: 452, height: 237), glass: t.mode.look.wall.ns.blended(withFraction: 0.86, of: .black)!))); w.contentView = h; w.setContentSize(.init(width: 1040, height: 680)); w.orderFrontRegardless(); spin(3)
  let r = h.bitmapImageRepForCachingDisplay(in: h.bounds)!; h.cacheDisplay(in: h.bounds, to: r)
  try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/ui\(i).png")) }
