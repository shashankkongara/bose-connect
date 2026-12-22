import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Draws the live bars and the EQ curve on the GPU.
final class BarsRenderer {
    struct Uniforms { var size = SIMD2<Float>(0, 0); var scale: Float = 2, glow: Float = 0, hot: Float = 0, span: Float = 14.5; var glass = SIMD4<Float>(0, 0, 0, 1) }
    static let span = 14.5
    let device = MTLCreateSystemDefaultDevice()!
    private let queue: MTLCommandQueue, pipe: MTLRenderPipelineState
    private let colors: [SIMD4<Float>] = bands.map { .init(Float($0.color.r), Float($0.color.g), Float($0.color.b), 1) }
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size; float scale, glow, hot, span; float4 glass; };
    vertex float4 v(uint i [[vertex_id]]) { return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); }
    static float3 hue(float x, constant float4 *c) { float p = clamp(x*4 - 0.5, 0.0, 3.0); int i = min(2, int(p)); return mix(c[i].rgb, c[i+1].rgb, p - i); }
    static float curveAt(float x, float w, constant float *d) { float q = clamp(x/w, 0.0, 1.0)*128; int i = min(127, int(q)); return mix(d[i], d[i+1], q - i); }
    fragment float4 f(float4 pos [[position]], constant U &u [[buffer(0)]], constant float *lv [[buffer(1)]], constant float *cap [[buffer(2)]], constant float *d [[buffer(3)]], constant float4 *c [[buffer(4)]]) {
        float2 p = pos.xy/u.scale; float w = u.size.x, h = u.size.y, aa = u.scale, g = u.glow;
        float3 o = u.glass.rgb, k = hue(p.x/w, c);
        int sec = clamp(int(p.x/w*4), 0, 3);
        if (u.hot > 0 && sec == int(u.hot) - 1) o = mix(o, c[sec].rgb, 0.13);
        float dv = abs(p.x - round(p.x/w*4)*w/4); if (p.x > w/8 && p.x < w*7/8) o = mix(o, float3(1), 0.10*saturate((0.5 - dv)*aa + 0.5));
        // bars: heights land between pixels, so slow movement stays smooth
        float bw = w/60; int i = clamp(int(p.x/bw), 0, 59); float lx = p.x - i*bw, inx = saturate((min(lx, bw - lx) - 1.1)*aa + 0.5), yb = h - p.y, H = h*0.84;
        float3 bc = hue((i + 0.5)/60, c); float bh = lv[i]*H;
        o = mix(o, bc, inx*saturate((bh - yb)*aa + 0.5)*mix(0.10, 0.62, saturate(yb/max(bh, 1.0)))*g*saturate(bh));
        o = mix(o, bc, inx*saturate((0.9 - abs(yb - cap[i]*H - 3.4))*aa + 0.5)*0.9*g*saturate(cap[i]*40));
        o = mix(o, float3(1), 0.28*saturate((0.5 - abs(p.y - h/2))*aa + 0.5));
        // curve
        float s = h/2/u.span, yc = h/2 - curveAt(p.x, w, d)*s, sl = (curveAt(p.x + 2, w, d) - curveAt(p.x - 2, w, d))*s/4, dist = abs(p.y - yc)/sqrt(1 + sl*sl);
        float3 lc = mix(float3(0.55), k, saturate(g*4));
        if ((p.y - yc)*(p.y - h/2) < 0) o = mix(o, k, 0.28*g);
        o = mix(o, k, 0.62*g*exp(-dist*dist/70));
        o = mix(o, float3(0), 0.55*saturate((3.4 - dist)*aa + 0.5));
        o = mix(o, lc, saturate((1.8 - dist)*aa + 0.5));
        for (int b = 0; b < 4; b++) {
            float2 n = float2((b + 0.5)*w/4, h/2 - d[(2*b + 1)*16]*s); float r = int(u.hot) == b + 1 ? 13 : 11, q = distance(p, n);
            float3 nc = mix(float3(0.55), c[b].rgb, saturate(g*4));
            o = mix(o, nc, 0.5*pow(saturate(1 - (q - r)/(r*1.4)), 2.0));
            o = mix(o, float3(1), saturate((r - q)*aa + 0.5)); o = mix(o, nc, saturate((r - 3 - q)*aa + 0.5));
        }
        return float4(o, 1);
    }
    """
    init() {
        queue = device.makeCommandQueue()!
        let lib = try! device.makeLibrary(source: Self.source, options: nil), d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "v"); d.fragmentFunction = lib.makeFunction(name: "f"); d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipe = try! device.makeRenderPipelineState(descriptor: d)
    }
    func draw(_ s: Scope.Frame, _ u: Uniforms, into t: MTLTexture, present: MTLDrawable?) -> MTLCommandBuffer {
        var u = u, db = [Float](repeating: 0, count: curveN); dsp_curve(48000, s.values, curveF, &db, Int32(curveN))
        u.glow = Float(s.glow)
        let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = t; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        let b = queue.makeCommandBuffer()!, e = b.makeRenderCommandEncoder(descriptor: pass)!
        e.setRenderPipelineState(pipe); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.setFragmentBytes(s.level, length: s.level.count*4, index: 1); e.setFragmentBytes(s.cap, length: s.cap.count*4, index: 2)
        e.setFragmentBytes(db, length: db.count*4, index: 3); e.setFragmentBytes(colors, length: 64, index: 4)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        if let present { b.present(present) }
        b.commit(); return b
    }
    /// One frame as a picture, for previews.
    func image(_ s: Scope.Frame, size: CGSize, glass: NSColor) -> NSImage {
        let w = Int(size.width*2), h = Int(size.height*2), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared; let t = device.makeTexture(descriptor: d)!
        var u = Uniforms(); u.size = .init(Float(size.width), Float(size.height)); u.glass = glass.simd
        draw(s, u, into: t, present: nil).waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w*h*4); t.getBytes(&px, bytesPerRow: w*4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        return NSImage(cgImage: c.makeImage()!, size: size)
    }
}
extension NSColor { var simd: SIMD4<Float> { let c = usingColorSpace(.sRGB)!; return .init(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1) } }

/// Runs on its own thread, timed by the screen itself. The main thread and the 3D room cannot delay it.
final class BarsLayerView: NSView, CAMetalDisplayLinkDelegate {
    private let metal = CAMetalLayer(), renderer = BarsRenderer(), lock = NSLock()
    private var link: CAMetalDisplayLink?, loop: CFRunLoop?
    private var uniforms = BarsRenderer.Uniforms(), target: [Float] = [], on = false, still = 0, dirty = true
    let scope: Scope
    init(_ s: Scope) {
        scope = s; super.init(frame: .zero)
        metal.device = renderer.device; metal.pixelFormat = .bgra8Unorm; metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.framebufferOnly = true
        metal.maximumDrawableCount = 3; metal.isOpaque = true; metal.cornerRadius = 18; metal.cornerCurve = .continuous; metal.masksToBounds = true
        metal.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer = metal; wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func set(_ v: [Float], on o: Bool, hot: Int, glass: NSColor, visible: Bool) {
        lock.lock(); target = v; on = o; uniforms.hot = Float(hot); uniforms.glass = glass.simd; dirty = true; lock.unlock()
        link?.isPaused = !visible
    }
    override func layout() { super.layout(); resize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resize() }
    private func resize() {
        let s = window?.backingScaleFactor ?? 2; guard bounds.width > 1, bounds.height > 1 else { return }
        metal.contentsScale = s; metal.drawableSize = .init(width: (bounds.width*s).rounded(), height: (bounds.height*s).rounded())
        lock.lock(); uniforms.size = .init(Float(bounds.width), Float(bounds.height)); uniforms.scale = Float(s); dirty = true; lock.unlock()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); stop(); guard window != nil else { return }
        resize()
        let l = CAMetalDisplayLink(metalLayer: metal); l.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120); l.preferredFrameLatency = 2; l.delegate = self; link = l
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            self?.loop = CFRunLoopGetCurrent(); l.add(to: .current, forMode: .default); ready.signal(); CFRunLoopRun()
        }
        t.name = "bars"; t.qualityOfService = .userInteractive; t.start(); ready.wait()
    }
    func stop() { link?.invalidate(); link = nil; if let l = loop { CFRunLoopStop(l); loop = nil } }
    func metalDisplayLink(_ l: CAMetalDisplayLink, needsUpdate u: CAMetalDisplayLink.Update) {
        lock.lock(); let v = target, o = on, un = uniforms, d = dirty; dirty = false; lock.unlock()
        guard !v.isEmpty, un.size.x > 1 else { return }
        let f = scope.advance(u.targetPresentationTimestamp, target: v, on: o)
        still = f.moving || d ? 0 : still + 1
        if still < 30 { _ = renderer.draw(f, un, into: u.drawable.texture, present: u.drawable) }   // nothing moving: leave the last picture up
    }
}
struct BarsView: NSViewRepresentable {
    @ObservedObject var t: Tone
    let scope: Scope, hot: Int, glass: NSColor
    var always = false                              // the menu bar panel has its own life, apart from the main window
    func makeNSView(context: Context) -> BarsLayerView { BarsLayerView(scope) }
    func updateNSView(_ v: BarsLayerView, context: Context) { v.set(t.v, on: t.on && t.connected, hot: hot, glass: glass, visible: always || t.visible) }
    static func dismantleNSView(_ v: BarsLayerView, coordinator: ()) { v.stop() }
}
