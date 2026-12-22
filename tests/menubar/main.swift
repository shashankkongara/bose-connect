import SwiftUI
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
func spin(_ s: Double) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { app.sendEvent(ev) } } }
var bad = 0, n = 0
func check(_ s: String, _ ok: Bool, _ got: Any = "") { n += 1; if !ok { bad += 1; print("FAIL", s, got) } }
var old = Style(); old.menuSymbol = "hifispeaker"; UserDefaults.standard.set(try! JSONEncoder().encode(old), forKey: "style")
let t = Tone(); check("old icon setting becomes live", t.style.menuSymbol == "live")
t.modes = Mode.originals; t.choose(0); t.connected = true; t.on = true; t.volume = 0.45; t.visible = false
var vol: Float = -1, kept = 0, opened: [SettingsTab?] = [], closed = 0
t.setVolume = { vol = $0 }; t.toggleKeep = { kept += 1; t.enabled.toggle() }; t.openApp = { opened.append($0) }
let t0 = CACurrentMediaTime(), sc = Scope()
let src: (Int) -> ([Float], Double)? = { n in let e = CACurrentMediaTime() - t0; return ((0..<n).map { k in let q = e - Double(n - k)/44100; return Float(0.5*exp(-q.truncatingRemainder(dividingBy: 0.5)*9)*sin(2 * .pi*60*q) + 0.1*sin(2 * .pi*2400*q)*(0.5+0.5*sin(q*2))) }, 44100) }
sc.source = src
let w = MenuWindow(NSHostingView(rootView: MenuPanel(t: t, scope: sc))); w.gone = { closed += 1 }
let scr = NSScreen.main!.visibleFrame; w.show(under: .init(x: scr.maxX - 30, y: scr.maxY, width: 24, height: 24), on: .main); spin(0.8)
check("on screen", scr.contains(w.frame), w.frame); check("fully visible", w.alphaValue == 1, w.alphaValue)
let H = w.frame.height
func ev(_ k: NSEvent.EventType, _ x: Double, _ y: Double) { NSApp.postEvent(NSEvent.mouseEvent(with: k, location: .init(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false); spin(0.05) }
func click(_ x: Double, _ y: Double) { ev(.leftMouseDown, x, y); ev(.leftMouseUp, x, y); spin(0.5) }
click(94, 128); check("Original", !t.on); click(240, 128); check("Enhanced", t.on)
ev(.leftMouseDown, 60, 352); ev(.leftMouseDragged, 160, 352); ev(.leftMouseUp, 160, 352); check("volume drag to middle", abs(vol - 0.5) < 0.03, vol)
click(400 - 140, 352); check("volume full", vol == 1, vol); click(48, 352); check("volume zero", vol == 0, vol)
click(160, 384); check("boost", t.v[0] == 6, t.v)
ev(.leftMouseDown, 54, 214); ev(.leftMouseDragged, 54, 200); ev(.leftMouseDragged, 54, 192); ev(.leftMouseUp, 54, 192); check("drag bass up", t.v[1] > 4, t.v)
click(64, 511); check("Movie", t.room == 3 && t.v == t.modes[3].v, t.room); click(276, 433); check("Vocals", t.room == 2, t.room)
click(91, 588); check("Even out", t.v[5] == 1); click(258, 588); check("Stay connected", kept == 1)
click(265, 48); click(307, 48); check("open app and settings", opened.count == 2 && opened[0] == nil && opened[1] == .bar, opened)
_ = sc.takeGaps(); spin(4); let g = sc.takeGaps().dropFirst().sorted(); check("bars run while main window hidden", g.count > 150, g.count)
print(String(format: "panel bars %.0f fps, late %d of %d", Double(g.count)/g.reduce(0,+), g.filter { $0 > 0.03 }.count, g.count))
w.cancelOperation(nil); check("Escape closes", closed >= 1, closed)      // losing focus to another app closes it too
let item = NSStatusBar.system.statusItem(withLength: 24); var loud = true
let live = LiveIcon(item.button!) { n in loud ? src(n) : ([Float](repeating: 0, count: n), 44100) }
var seen = Set<ObjectIdentifier>(), keep: [NSImage] = []; func watch(_ s: Double) -> Int { seen = []; keep = []; let e = Date().addingTimeInterval(s); while Date() < e { spin(0.03); if let i = item.button?.image, seen.insert(.init(i)).inserted { keep.append(i) } }; return seen.count }
_ = watch(1); let a = watch(2); loud = false; _ = watch(4); let b = watch(3)
check("icon moves with sound", a > 3, a); check("icon rests in silence", b <= 1, b); print("icon frames in 2 s of music \(a), in 3 s of silence \(b)"); live.stop()
print("checks \(n), failures \(bad)")
exit(bad == 0 ? 0 : 1)
