import AudioToolbox
import CoreAudio
import Foundation

// Runs the real engine on the current speaker and measures, by clock, how late it sends sound on. No microphone.
// A second copy of this program plays an almost silent tone with a marker every few seconds. Only that copy is caught,
// so other sound, and the installed app, carry on. Every sample leaving the engine is checked for gaps and clicks.
setvbuf(stdout, nil, _IOLBF, 0)
let sys = AudioObjectID(kAudioObjectSystemObject)
func prop(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
func u32(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 { var p = prop(s), v: UInt32 = 0, z = UInt32(4); return AudioObjectGetPropertyData(id, &p, 0, nil, &z, &v) == noErr ? v : 0 }
let tone: Float = 0.0002, mark: Float = 0.0015, args = CommandLine.arguments
// The Bluetooth speaker, even when another output is chosen meanwhile. Without one, the current output.
var lp = prop(kAudioHardwarePropertyDevices), lz: UInt32 = 0; AudioObjectGetPropertyDataSize(sys, &lp, 0, nil, &lz)
var all = [AudioObjectID](repeating: 0, count: Int(lz)/4); AudioObjectGetPropertyData(sys, &lp, 0, nil, &lz, &all)
let dev = all.first { u32($0, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBluetooth && outputLag($0) > 2000 } ?? u32(sys, kAudioHardwarePropertyDefaultOutputDevice), rate = nominalRate(dev)

func onSpeaker(_ body: @escaping (UnsafeMutablePointer<Float32>, Int, Int, Double) -> Void) {
    var p: AudioDeviceIOProcID?
    AudioDeviceCreateIOProcIDWithBlock(&p, dev, nil) { _, _, _, o, due in
        for b in UnsafeMutableAudioBufferListPointer(o) { memset(b.mData!, 0, Int(b.mDataByteSize)) }
        let b = UnsafeMutableAudioBufferListPointer(o)[0], c = Int(b.mNumberChannels); body(b.mData!.assumingMemoryBound(to: Float32.self), c, Int(b.mDataByteSize)/4/c, relay_seconds(due.pointee.mHostTime))
    }
    AudioDeviceStart(dev, p)
}
/// Notes when the speaker's timeline jumps: the Mac was too busy and sound was lost for every app, not just here.
struct Hiccups {
    let at = UnsafeMutablePointer<Double>.allocate(capacity: 10_000); var count = 0, next = 0.0
    mutating func see(_ due: Double, _ n: Int) { if next > 0, abs(due - next) > 0.001, count < 10_000 { at[count] = due; count += 1 }; next = due + Double(n)/rate }
}
if args.count > 2, args[1] == "play" {                 // the player: plays until told to stop, then says when each marker was due
    let every = Int(args[2])! * Int(rate), marks = UnsafeMutablePointer<Double>.allocate(capacity: 100_000); var count = 0, i = 0, h = Hiccups()
    onSpeaker { o, c, n, due in
        h.see(due, n)
        for k in 0..<n {
            if i % every == 0, count < 100_000 { marks[count] = due + Double(k)/rate; count += 1 }
            let x = tone * Float(sin(2 * .pi * Double(i % 441_000) * 1000 / rate)) + (i % every < 64 ? mark : 0)
            for j in 0..<c { o[k*c + j] = x }; i += 1
        }
    }
    Thread.sleep(forTimeInterval: 0.5); print("ready"); _ = readLine()
    print((0..<count).map { "m \(marks[$0])" }.joined(separator: "\n")); print((0..<h.count).map { "h \(h.at[$0])" }.joined(separator: "\n")); exit(0)
}

let minutes = args.count > 1 ? Double(args[1])! : 0.4, every = minutes < 2 ? 1 : 10
var up = prop(kAudioDevicePropertyDeviceUID), us: Unmanaged<CFString>?, uz = UInt32(8); AudioObjectGetPropertyData(dev, &up, 0, nil, &uz, &us)
let kid = Process(), toKid = Pipe(), fromKid = Pipe(); kid.executableURL = URL(fileURLWithPath: args[0]); kid.arguments = ["play", "\(every)"]; kid.standardInput = toKid; kid.standardOutput = fromKid
try! kid.run()
func hear() -> String { String(decoding: fromKid.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
guard hear() == "ready" else { print("FAIL the player did not start"); exit(1) }
var pid = kid.processIdentifier, obj = AudioObjectID(0), oz = UInt32(4), op = prop(kAudioHardwarePropertyTranslatePIDToProcessObject)
AudioObjectGetPropertyData(sys, &op, 4, &pid, &oz, &obj)
guard obj != 0 else { print("FAIL the player is unknown to the audio system"); kid.terminate(); exit(1) }

// Filled on the audio thread, so all of it exists beforehand.
let room = 100_000, edges = UnsafeMutablePointer<(Double, Double)>.allocate(capacity: room)     // (due time, engine frame) of each break in the tone
var edgeCount = 0, frames = 0.0, x1: Float = 0, x2: Float = 0, low = 0, lastEdge = -1e9, checking = false, hic = Hiccups()
let turn = Float(2 * cos(2 * Double.pi * 1000 / rate)), quietRun = Int(rate / 1000)
let engine = ToneEngine()
engine.watch = { o, c, n, due in
    hic.see(due, n)
    for i in 0..<n {
        let x = o[i*c], miss = abs(x - turn*x1 + x2); x2 = x1; x1 = x
        low = abs(x) < tone * 0.5 ? low + 1 : 0
        if checking, miss > tone * 0.02 || low == quietRun, frames + Double(i) - lastEdge > 400, edgeCount < room {
            lastEdge = frames + Double(i); edges[edgeCount] = (due + Double(i)/rate, lastEdge); edgeCount += 1
        }
    }
    frames += Double(n)
}
if let e = engine.start(device: dev, uid: us!.takeRetainedValue() as String, values: [0, 0, 0, 0, 0, 0], only: [obj]) { print("FAIL \(e)"); kid.terminate(); exit(1) }
Thread.sleep(forTimeInterval: 1); checking = true
let t0 = relay_seconds(mach_absolute_time())
print(String(format: "running %.1f min at %.0f Hz, speaker delay %.0f ms", minutes, rate, Double(engine.lag) / rate * 1000))

// Meanwhile: do the pictures show each marker when it is heard?
var bars: [Double] = [], told = 0.0, broken: UInt32 = 0; let end = t0 + minutes*60, n = 4096
while relay_seconds(mach_absolute_time()) < end {
    Thread.sleep(forTimeInterval: every == 1 ? 0.05 : 0.09)
    let t = relay_seconds(mach_absolute_time())
    if let s = engine.stats(), s.gaps != broken || t - t0 > told {
        print(String(format: "%5.1f min: holding %.1f ms, breaks %d, speed %+.0f ppm", (t - t0)/60, s.delayMs, s.gaps, s.speedPpm) + (s.gaps != broken ? String(format: "  <- %.1f ms without catching, %+.1f ms off", s.waitMs, s.offMs) : ""))
        broken = s.gaps; if t - t0 > told { told += 300 }
    }
    guard let r = engine.recent(n), let k = r.firstIndex(where: { $0 > mark * 0.6 }) else { continue }
    bars.append(t + Double(k - n/2) / rate)                 // the moment that sample is meant to be heard
}
checking = false; let s = engine.stats()!, lag = Double(engine.lag) / rate
toKid.fileHandleForWriting.write(Data("\n".utf8)); let said = String(decoding: fromKid.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n"); kid.waitUntilExit(); engine.stop()
func times(_ k: String) -> [Double] { said.filter { $0.hasPrefix(k) }.compactMap { Double($0.dropFirst(2)) } }

// Pair each marker with the moment the engine sent it on. Anything left over is a gap or a click.
let bumps = (times("h ") + (0..<hic.count).map { hic.at[$0] }).filter { $0 > t0 }.sorted(); func shaky(_ t: Double) -> Bool { bumps.contains { t > $0 - 0.2 && t < $0 + 0.7 } }
let sent = times("m ").filter { $0 > t0 + 0.1 && $0 < end - 0.5 }; var left = (0..<edgeCount).map { edges[$0].0 }.filter { $0 < end - 0.1 }, late: [Double] = [], heard: [Double] = [], lost = 0
for m in sent { if let i = left.firstIndex(where: { $0 > m && $0 < m + 0.4 }) { late.append((left[i] - m)*1000); heard.append(left[i]); left.remove(at: i) } else if !shaky(m) { lost += 1 } }
let strays = left.filter { !shaky($0) && $0 > t0 + 0.5 }, steady = zip(heard, late).filter { !shaky($0.0) }.map(\.1), sorted = steady.sorted(), half = max(1, steady.count/2)
func mean(_ a: ArraySlice<Double>) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
let buffer = Double(u32(dev, kAudioDevicePropertyBufferFrameSize)) / rate
let off = bars.compactMap { b in heard.map { ($0 + lag - buffer - b) * 1000 }.min { abs($0) < abs($1) } }.filter { abs($0) < 500 }.sorted()
var bad = 0
func ok(_ t: String, _ v: Double, _ lo: Double, _ hi: Double) { let g = v >= lo && v <= hi; if !g { bad += 1 }; print(String(format: "%@ %@ %.2f  [%g, %g]", g ? "ok  " : "FAIL", t, v, lo, hi)) }
ok("markers timed", Double(steady.count), max(1, Double(sent.count) * 0.8), 1e6)
ok("added delay, typical ms", sorted.isEmpty ? 999 : sorted[sorted.count/2], 5, 45)
ok("added delay, longest ms", sorted.last ?? 999, 5, 45)
ok("drift, second half against first, ms", mean(steady[half...]) - mean(steady[..<half]), -1.5, 1.5)
ok("markers lost", Double(lost), 0, 0)
ok("gaps or clicks", Double(strays.count), 0, 0)
ok("pictures against sound, typical ms", off.isEmpty ? 999 : off[off.count/2], -15, 15)
var spells = 0, was = 0.0; for b in bumps { if b - was > 1 { spells += 1 }; was = b }
print("Mac too busy for sound: \(spells) times. Breaks heard then: \(left.count - strays.count). Breaks counted by the engine: \(s.gaps)")
for t in strays.prefix(20) { print(String(format: "  gap or click at %.2f min", (t - t0)/60)) }
exit(bad == 0 ? 0 : 1)
