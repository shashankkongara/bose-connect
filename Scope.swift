import Accelerate
import Foundation

/// Screen position to frequency. Bent so the four bands get equal width with their centres in the middle.
private let map: [(Double, Double)] = [(0, 32), (0.125, 85), (0.375, 600), (0.625, 2400), (0.875, 9500), (1, 18000)]
func fOf(_ x: Double) -> Double {
    let i = max(1, map.firstIndex { x <= $0.0 } ?? map.count - 1), a = map[i-1], b = map[i]
    return a.1 * pow(b.1 / a.1, (x - a.0) / (b.0 - a.0))
}
/// Turns the live sound into smooth motion. Deliberately not observable, so motion never re-runs layout.
final class Scope {
    static let n = 4096, bars = 60
    var source: ((Int) -> ([Float], Double)?)?
    var level = [Double](repeating: 0, count: bars), cap = [Double](repeating: 0, count: bars)
    var shown: [Float]?, glow = 0.0, last = 0.0, energy = [Double](repeating: 0, count: 4)
    var gaps: [Double] = []                        // frame times, for the diagnostic log
    static weak var current: Scope?
    init(main: Bool = true) { if main { Self.current = self } }
    private var speed = [Double](repeating: 0, count: bars), capSpeed = [Double](repeating: 0, count: bars), hold = [Double](repeating: 0, count: bars)
    private var loud = -25.0                       // slowly follows how loud the music is, so quiet songs move too
    private let fft = vDSP.FFT(log2n: 12, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private let blend: [Double] = [0.06, 0.24, 0.40, 0.24, 0.06]

    /// A finished moment, safe to hand between threads.
    struct Frame { var level: [Float], cap: [Float], values: [Float], glow: Double, energy: [Double], moving: Bool }
    private let lock = NSLock()
    private var frame = Frame(level: [Float](repeating: 0, count: bars), cap: [Float](repeating: 0, count: bars), values: [Float](repeating: 0, count: 6), glow: 0, energy: [0, 0, 0, 0], moving: false)
    var latest: Frame { lock.lock(); defer { lock.unlock() }; return frame }
    func takeGaps() -> [Double] { lock.lock(); defer { lock.unlock() }; let g = gaps; gaps = []; return g }

    /// Called by one clock only: the bars' display link.
    @discardableResult func advance(_ now: Double, target: [Float], on: Bool) -> Frame {
        lock.lock(); defer { lock.unlock() }
        let was = frame
        step(now, target, on)
        var f = Frame(level: level.map(Float.init), cap: cap.map(Float.init), values: shown ?? target, glow: glow, energy: energy, moving: false)
        f.moving = zip(f.level, was.level).contains { abs($0 - $1) > 1e-4 } || zip(f.cap, was.cap).contains { abs($0 - $1) > 1e-4 } || zip(f.values, was.values).contains { abs($0 - $1) > 1e-3 } || abs(f.glow - was.glow) > 1e-3
        frame = f; return f
    }
    private func step(_ now: Double, _ target: [Float], _ on: Bool) {
        let dt = last == 0 ? 1.0/60 : min(0.1, now - last); if dt <= 0.002 { return }
        gaps.append(now - last); if gaps.count > 1200 { gaps.removeFirst(600) }
        last = now
        let k = Float(1 - exp(-dt * 11))
        shown = shown.map { zip($0, target).map { $0 + ($1 - $0) * k } } ?? target
        glow += ((on ? 1 : 0) - glow) * (1 - exp(-dt * 6))
        var fresh = [Double](repeating: 0, count: Self.bars)
        if on, let (s, rate) = source?(Self.n) { fresh = analyse(s, rate, dt) }
        for i in 0..<Self.bars {
            var goal = 0.0, sum = 0.0                                      // neighbours flow together
            for (j, w) in blend.enumerated() { let q = i + j - 2; if q >= 0 && q < Self.bars { goal += fresh[q]*w; sum += w } }
            goal /= sum
            // Critically damped spring: quick but eased on the way up, slower on the way down, never overshoots
            let w = goal > level[i] ? 24.0 : 9.5, e = exp(-w*dt), x = level[i] - goal, c = speed[i] + w*x
            level[i] = max(0, goal + (x + c*dt)*e); speed[i] = (speed[i] - w*c*dt)*e
            // Peak markers rest on top, pause, then drop with gravity
            if level[i] >= cap[i] { cap[i] = level[i]; capSpeed[i] = 0; hold[i] = 0.35 }
            else if hold[i] > 0 { hold[i] -= dt } else { capSpeed[i] += 1.1*dt; cap[i] = max(level[i], cap[i] - capSpeed[i]*dt) }
        }
        for (k, b) in bands.enumerated() {
            let e = min(1, fresh[b.bars].reduce(0, +) / Double(b.bars.count) * 1.35)
            energy[k] += (e - energy[k]) * (1 - exp(-dt * (e > energy[k] ? 26 : 8)))
        }
    }
    private func analyse(_ s: [Float], _ rate: Double, _ dt: Double) -> [Double] {
        let h = Self.n / 2
        let x = vDSP.multiply(s, window)
        var re = [Float](repeating: 0, count: h), im = re, mag = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var c = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &c, 1, vDSP_Length(h)) }
            fft.forward(input: c, output: &c)
            vDSP.squareMagnitudes(c, result: &mag)
        } }
        let db: [Double] = (0..<Self.bars).map { b in
            let f0 = fOf(Double(b) / Double(Self.bars)), f1 = fOf(Double(b+1) / Double(Self.bars)), lo = f0 * Double(Self.n) / rate, hi = f1 * Double(Self.n) / rate
            var p = 0.0
            if hi - lo < 2 {                                     // lows: interpolate between bins
                let c = (lo + hi) / 2, i = max(1, min(h - 2, Int(c))), t = c - Double(i)
                p = Double(mag[i]) * (1 - t) + Double(mag[i+1]) * t
            } else {                                             // energy of the whole slice, not one jumpy bin
                let a = max(1, Int(lo)), z = min(h - 1, Int(hi)); for i in a...z { p += Double(mag[i]) }; p /= Double(z - a + 1).squareRoot()
            }
            return 10 * log10(p / Double(Self.n * Self.n / 4) + 1e-12) + 3.0 * log2(f0 / 100)   // music falls off with pitch; level it for the eye
        }
        let top = db.max()!
        if top > -75 { loud += (max(-52, min(0, top)) - loud) * (1 - exp(-dt * (top > loud ? 3 : 0.25))) }
        return db.map { pow(max(0, min(1, ($0 - loud + 44) / 48)), 1.25) }
    }
}
