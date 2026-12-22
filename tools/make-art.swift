import AppKit
let _ = NSApplication.shared
// Makes the preset artwork and the app icon from the real 3D rooms.
let room = Room(), out = CommandLine.arguments[1]
for (i, l) in looks.enumerated() { room.apply(i, animated: false); room.move(levels: [0.6,0.5,0.6,0.5], values: l.v, glow: 1, calm: false); room.hideArcs()
  room.still(.init(width: 480, height: 270), at: .init(i % 2 == 0 ? -4.4 : 4.4, 2.6, 8.4), lookAt: .init(i % 2 == 0 ? 0.55 : -0.55, 1.75, 0)).png("\(out)/room-\(l.name).png") }
room.apply(0, animated: false); room.move(levels: [0.7,0.7,0.7,0.7], values: [0,4,4,4,4,0], glow: 1, calm: false)
let art = room.still(.init(width: 824, height: 824), at: .init(0, 2.2, 11.5), lookAt: .init(0, 1.75, 0))
NSImage(size: .init(width: 512, height: 512), flipped: false) { _ in
  let r = NSRect(x: 50, y: 50, width: 412, height: 412); let p = NSBezierPath(roundedRect: r, xRadius: 92, yRadius: 92)
  let s = NSShadow(); s.shadowColor = NSColor(white: 0, alpha: 0.35); s.shadowBlurRadius = 12; s.shadowOffset = .init(width: 0, height: -5)
  NSGraphicsContext.saveGraphicsState(); s.set(); NSColor.gray.setFill(); p.fill(); NSGraphicsContext.restoreGraphicsState(); p.addClip(); art.draw(in: r); return true }.png("\(out)/icon.png")
