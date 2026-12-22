import SwiftUI
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let t = Tone(); t.connected = true; t.on = false; t.room = 0; t.v = [0,0,0,0,0,0]
let w = NSWindow(contentRect: .init(x: -4000, y: -3000, width: 1040, height: 680), styleMask: [.borderless], backing: .buffered, defer: false)
let h = NSHostingView(rootView: Panel(t: t, scope: Scope(), still: NSImage(size: .init(width: 98, height: 34)))); w.contentView = h; w.setContentSize(.init(width: 1040, height: 680)); w.orderFrontRegardless()
func spin(_ s: Double) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { app.sendEvent(ev) } } }
func ev(_ k: NSEvent.EventType, _ x: Double, _ y: Double, _ c: Int = 1) { w.sendEvent(NSEvent.mouseEvent(with: k, location: .init(x: x, y: 680 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: c, pressure: 1)!); spin(0.03) }
var bad = 0
func want(_ s: String, _ v: [Float]) { let ok = t.v == v && t.on; bad += ok ? 0 : 1; print(ok ? "ok  " : "FAIL", s, t.v) }
spin(0.4); let xs = [63.0, 174, 287, 400, 513]
for i in 0..<5 { t.v = [0,0,0,0,0,0]; let up = i == 0 ? 118.5 : 49.0
  ev(.leftMouseDown, xs[i], 500); ev(.leftMouseDragged, xs[i], 500 - up/2); ev(.leftMouseDragged, xs[i], 500 - up); ev(.leftMouseUp, xs[i], 500 - up); spin(0.55)
  var e: [Float] = [0,0,0,0,0,0]; e[i] = 6; want("drag \(i) half way up", e)
  ev(.leftMouseDown, xs[i], 540); ev(.leftMouseUp, xs[i], 540); ev(.leftMouseDown, xs[i], 540, 2); ev(.leftMouseUp, xs[i], 540, 2); spin(0.55); want("double-click \(i)", [0,0,0,0,0,0]) }
ev(.leftMouseDown, 400, 415); ev(.leftMouseUp, 400, 415); spin(0.55); print("click near top of vocals:", t.v[3])
for (i, p) in [(661.0,408.0),(806,408),(950,408),(661,528),(806,528),(950,528)].enumerated() { ev(.leftMouseDown, p.0, p.1); ev(.leftMouseUp, p.0, p.1); spin(0.3); want("room \(looks[i].name)", looks[i].v); if t.room != i { bad += 1; print("FAIL room index") } }
print("failures:", bad)

// Header, inside a real titled window with the same toolbar setup
let w3 = NSWindow(contentRect: .init(x: 60, y: 60, width: 1040, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
w3.titleVisibility = .hidden; w3.titlebarAppearsTransparent = true; w3.toolbar = NSToolbar(identifier: "bar"); w3.toolbarStyle = .unified; w3.titlebarSeparatorStyle = .none; w3.alphaValue = 0.02
w3.contentView = NSHostingView(rootView: Panel(t: t, scope: Scope(), still: NSImage(size: .init(width: 98, height: 34)))); w3.orderFrontRegardless(); spin(0.6)
let H = w3.frame.height; let b = w3.standardWindowButton(.closeButton)!; let fr = b.convert(b.bounds, to: nil); let z = w3.standardWindowButton(.zoomButton)!; let zr = z.convert(z.bounds, to: nil)
print("window \(w3.frame.size), buttons centre y \(H - fr.midY) (header centre 26), right edge x \(zr.maxX)")
func tap(_ x: Double) { for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { let e = NSEvent.mouseEvent(with: k, location: .init(x: x, y: H - 26), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w3.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; NSApp.postEvent(e, atStart: false); spin(0.08) }; spin(0.3) }
bad = 0
func click(_ x: Double, _ y: Double) { for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { NSApp.postEvent(NSEvent.mouseEvent(with: k, location: .init(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w3.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false); spin(0.06) }; spin(0.55) }
func check(_ n: String, _ ok: Bool, _ got: Any = "") { if !ok { bad += 1 }; print(ok ? "ok  " : "FAIL", n, ok ? "" : got) }
t.modes = Mode.originals; t.style = Style(); t.choose(1); t.tab = nil; t.on = true; t.connected = true; var kept = 0; t.toggleKeep = { kept += 1; t.enabled.toggle() }; spin(0.4)
click(825, 26); check("Original", !t.on); click(925, 26); check("Enhanced", t.on)
click(697, 634); check("Even out volume card", t.v[5] == 1, t.v); click(697, 634); check("Even out volume off", t.v[5] == 0, t.v)
click(914, 634); check("Stay connected card", kept == 1 && !t.enabled); click(914, 634); check("Stay connected back on", kept == 2 && t.enabled)
click(1009, 26); check("gear opens settings", t.tab == .bar, t.tab as Any)
click(982, 26); check("Done closes", t.tab == nil); click(190, 26); check("badge opens settings", t.tab == .bar)
click(686, 269 + 0); click(732, 269); check("badge symbol", t.style.symbol == "waveform", t.style.symbol)
click(784, 351); check("badge color", t.style.accent == 0x2FA56B, t.style.accent as Any); click(820, 433); check("badge background", t.style.badge == .color, t.style.badge); click(949, 517); check("second line", t.style.line == .none, t.style.line)
click(996, 638); check("quick button in top bar", t.style.showEven)
click(820, 76); check("Modes tab", t.tab == .modes); click(971, 144); check("pick Movie", t.room == 3, t.room)
click(871, 231); check("add mode", t.modes.count == 7 && t.room == 6, (t.modes.count, t.room)); let added = t.mode.v
NSApp.activate(ignoringOtherApps: true); w3.makeKeyAndOrderFront(nil); spin(0.3); click(740, 346)
if let ed = w3.firstResponder as? NSTextView { ed.selectAll(nil); ed.insertText("Sunday jazz and more", replacementRange: ed.selectedRange()); spin(0.3); check("typing a name, cut at 14", t.modes[6].name == "Sunday jazz an", t.modes[6].name) } else { check("name field takes focus", false, w3.firstResponder as Any) }
t.modes[6].name = "My mode"; w3.makeFirstResponder(nil); spin(0.2)
click(691, 573); check("room Window", t.mode.scene == 0, t.mode.scene)
t.v[1] = 9; spin(0.4); click(680, 492); check("save sound", t.modes[6].v[1] == 9, t.modes[6].v); _ = added
click(910, 346); check("move earlier", t.room == 5 && t.modes[5].name == "My mode", (t.room, t.modes.map(\.name)))
t.deleteMode(); spin(0.3); check("delete", t.modes.count == 6 && !t.modes.contains { $0.name == "My mode" } && t.v == t.mode.v)
t.room = 5; t.deleteMode(); t.deleteMode(); t.deleteMode(); t.deleteMode(); t.deleteMode(); t.deleteMode(); check("last mode can't be deleted", t.modes.count == 1 && t.room == 0, (t.modes.count, t.room))
let again = Tone(); check("modes and style survive a restart", again.modes == t.modes && again.style == t.style)
t.resetModes(); check("restore", t.modes.map(\.name) == looks.map(\.name))
click(949, 76); check("App icon tab", t.tab == .icon); click(769, 376); check("icon design", t.style.icon == .cone, t.style.icon); click(996, 499); check("icon follows mode", t.style.iconFollows)
spin(0.8); for d in IconDesign.allCases { check("icon art \(d)", IconArt.make(d, t.iconMode) != nil) }
click(747, 624); check("menu bar icon", t.style.menuSymbol == "homepod.fill" || t.style.menuSymbol == "hifispeaker.fill", t.style.menuSymbol)
var worst = 99.0, who = ""                                      // text contrast for every room in every colour
func con(_ a: RGB, _ b: RGB) -> Double { let x = max(a.luma, b.luma) + 0.05, y = min(a.luma, b.luma) + 0.05; return x/y }
for s in 0..<6 { for c in swatches.map(Optional.some) + [nil, 0xFFFF00, 0x00FF00, 0x0000FF, 0xFFFFFF, 0x000000] { let l = Mode(name: "", scene: s, color: c, v: []).look; for q in [con(l.text, l.surface), con(l.soft, l.surface)] where q < worst { worst = q; who = "scene \(s) color \(String(c ?? -1, radix: 16))" } } }
check("text contrast at least 4.5", worst >= 4.5, "\(worst) \(who)"); print(String(format: "lowest text contrast %.1f:1", worst)); print("settings failures:", bad)
t.tab = nil; t.style = Style(); t.resetModes()
// Live drawing: real view, sound feeding it, main thread deliberately blocked half the time
let ls = Scope(); let t0 = CACurrentMediaTime()
ls.source = { n in let e = CACurrentMediaTime() - t0; return ((0..<n).map { k in let q = e - Double(n - k)/44100, b = q.truncatingRemainder(dividingBy: 0.5); return Float(0.5*exp(-b*9)*sin(2 * .pi*60*q) + 0.1*sin(2 * .pi*2400*q)*(0.5+0.5*sin(q*2))) }, 44100) }
t.on = true; t.connected = true; t.visible = true
w3.contentView = NSHostingView(rootView: Panel(t: t, scope: ls)); w3.alphaValue = 0.02; spin(2)
func rep(_ n: String) { let g = ls.takeGaps().dropFirst().sorted(); guard g.count > 5 else { print(n, "FAIL only \(g.count) frames"); return }
  print(n, String(format: "%.0f fps, 99%% under %.0f ms, worst %.0f ms, over 30 ms: %d of %d", Double(g.count)/g.reduce(0,+), g[g.count*99/100]*1000, g.last!*1000, g.filter { $0 > 0.03 }.count, g.count)) }
_ = ls.takeGaps(); spin(5); rep("bars, normal:      ")
for _ in 0..<12 { Thread.sleep(forTimeInterval: 0.2); spin(0.2) }; rep("bars, main blocked:")
print(bad == 0 ? "window: all passed" : "window: FAILED \(bad)"); exit(bad == 0 ? 0 : 1)
