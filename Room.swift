import AppKit
import SceneKit

struct RGB { var r, g, b: Double
    init(_ h: Int) { r = Double(h >> 16 & 255)/255; g = Double(h >> 8 & 255)/255; b = Double(h & 255)/255 }
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}
enum Gobo { case window, dots, spot, screen, lamp, moon }
/// A preset is a room: its light, its walls, and the matching colours for the controls below.
struct Look {
    let name: String, v: [Float]            // boost, bass, mids, vocals, treble, night
    let wall, floor, key, surface, text, soft: RGB
    let keyPower, fill: Double, gobo: Gobo, dark: Bool
}
let looks: [Look] = [
    Look(name: "Natural", v: [0,0,0,0,0,0], wall: RGB(0xAFC9C6), floor: RGB(0xB98658), key: RGB(0xFFF0D2), surface: RGB(0xF1F5F3), text: RGB(0x1B2B2B), soft: RGB(0x546665), keyPower: 620, fill: 430, gobo: .window, dark: false),
    Look(name: "Bass", v: [0,7,-1,0,2,0], wall: RGB(0x7E1C1E), floor: RGB(0x4A1714), key: RGB(0xFF9A6B), surface: RGB(0x2C1212), text: RGB(0xFFF0EA), soft: RGB(0xDDAA9F), keyPower: 800, fill: 170, gobo: .dots, dark: true),
    Look(name: "Vocals", v: [2,-3,0,6,1,0], wall: RGB(0x74265A), floor: RGB(0x6B3A2A), key: RGB(0xFFE3C2), surface: RGB(0x2B1322), text: RGB(0xFFF0F7), soft: RGB(0xD9A9C3), keyPower: 1050, fill: 190, gobo: .spot, dark: true),
    Look(name: "Movie", v: [3,4,0,4,2,0], wall: RGB(0x2B5580), floor: RGB(0x1B2A40), key: RGB(0xCFE6FF), surface: RGB(0x101E30), text: RGB(0xEEF6FF), soft: RGB(0x9DB8D3), keyPower: 900, fill: 170, gobo: .screen, dark: true),
    Look(name: "Podcast", v: [4,-6,1,5,-2,0], wall: RGB(0x8A5A3A), floor: RGB(0x5A3420), key: RGB(0xFFDDA0), surface: RGB(0xFCF3E4), text: RGB(0x33230F), soft: RGB(0x735C40), keyPower: 900, fill: 300, gobo: .lamp, dark: false),
    Look(name: "Night", v: [0,-5,0,4,0,1], wall: RGB(0x363E8A), floor: RGB(0x20244F), key: RGB(0xBFD0FF), surface: RGB(0x161938), text: RGB(0xEEF0FF), soft: RGB(0xA6ACDC), keyPower: 760, fill: 190, gobo: .moon, dark: true),
]
struct Band { let i: Int, name, hint: String, color: RGB, bars: Range<Int> }
let bands = [Band(i: 1, name: "Bass", hint: "Thump", color: RGB(0xF0502E), bars: 0..<15), Band(i: 2, name: "Mids", hint: "Warmth", color: RGB(0xF5A623), bars: 15..<30),
             Band(i: 3, name: "Vocals", hint: "Voices", color: RGB(0x21B589), bars: 30..<45), Band(i: 4, name: "Treble", hint: "Sparkle", color: RGB(0x3F92F2), bars: 45..<60)]

private func goboImage(_ g: Gobo) -> NSImage {
    let s = 512.0
    return NSImage(size: .init(width: s, height: s), flipped: false) { _ in
        NSColor(white: 0.10, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: s, height: s).fill()
        func glow(_ c: CGPoint, _ r: Double, _ a: Double = 1, hard: Double = 0) {
            NSGradient(colors: [NSColor(white: 1, alpha: a), NSColor(white: 1, alpha: a), NSColor(white: 1, alpha: 0)], atLocations: [0, hard, 1], colorSpace: .sRGB)!
                .draw(fromCenter: c, radius: 0, toCenter: c, radius: r, options: [])
        }
        NSColor.white.setFill()
        switch g {
        case .window, .moon:
            let t = NSAffineTransform(); t.translateX(by: 256, yBy: 256); t.rotate(byDegrees: -9); t.translateX(by: -256, yBy: -256); t.concat()
            for c in 0..<2 { for r in 0..<3 { NSBezierPath(roundedRect: .init(x: 88 + Double(c)*172, y: 70 + Double(r)*128, width: 156, height: 114), xRadius: 3, yRadius: 3).fill() } }
        case .dots: for (x, y, r) in [(90.0,390.0,80.0),(255,440,60),(420,370,86),(60,190,56),(455,170,66),(250,230,130)] { glow(.init(x: x, y: y), r, 0.95, hard: 0.62) }
        case .spot: glow(.init(x: 256, y: 262), 215, 1, hard: 0.78)
        case .screen: NSBezierPath(roundedRect: .init(x: 66, y: 150, width: 380, height: 200), xRadius: 8, yRadius: 8).fill()
        case .lamp: glow(.init(x: 256, y: 270), 300, 1, hard: 0.12)
        }
        return true
    }
}

private func mesh(_ p: [SCNVector3], _ n: [SCNVector3], _ idx: [Int32]) -> SCNGeometry {
    SCNGeometry(sources: [.init(vertices: p), .init(normals: n)], elements: [.init(indices: idx, primitiveType: .triangles)])
}
private func grid(_ a: Int, _ b: Int) -> [Int32] {        // (a+1) rows of (b+1) vertices
    var o: [Int32] = []
    for i in 0..<a { for j in 0..<b { let k = Int32(i*(b+1)+j), m = k + Int32(b+1); o += [k, m, k+1, k+1, m, m+1] } }
    return o
}
/// Revolves a (radius, depth) outline round the forward axis.
private func lathe(_ o: [(Double, Double)]) -> SCNGeometry {
    let seg = 72; var p: [SCNVector3] = [], n: [SCNVector3] = []
    for i in 0..<o.count {
        let a = o[max(0, i-1)], b = o[min(o.count-1, i+1)], dr = b.0-a.0, dz = b.1-a.1, l = max(1e-6, hypot(dr, dz))
        let nr = dz/l, nz = -dr/l, s = nz < 0 ? -1.0 : 1.0
        for j in 0...seg { let t = Double(j)/Double(seg)*2 * .pi
            p.append(.init(o[i].0*cos(t), o[i].0*sin(t), o[i].1)); n.append(.init(nr*s*cos(t), nr*s*sin(t), nz*s)) }
    }
    return mesh(p, n, grid(o.count-1, seg))
}
private func arcTube(_ R: Double, _ half: Double, left: Bool) -> SCNGeometry {
    let A = 90, B = 12, r = 0.012; var p: [SCNVector3] = [], n: [SCNVector3] = []
    for i in 0...A { let f = Double(i)/Double(A)*2-1, t = f*half + (left ? .pi : 0), taper = pow(max(0, 1 - f*f), 0.35)
        for j in 0...B { let u = Double(j)/Double(B)*2 * .pi, k = cos(u)*taper, z = sin(u)*taper
            p.append(.init(cos(t)*(R + r*k), sin(t)*(R + r*k), r*z)); n.append(.init(cos(t)*k, sin(t)*k, z)) } }   // normal length carries the taper
    return mesh(p, n, grid(A, B))
}
private func mat(_ c: NSColor, rough: Double, metal: Double = 0) -> SCNMaterial {
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = c; m.roughness.contents = rough; m.metalness.contents = metal; m.isDoubleSided = true; return m
}

final class Room {
    let scene = SCNScene(), camera = SCNNode()
    private let wall = mat(.gray, rough: 0.95), floorMat = mat(.brown, rough: 0.42)
    private let key = SCNNode(), wash = SCNNode(), fill = SCNNode(), halo = SCNNode()
    private var glowMat = SCNMaterial()
    private let woofer = SCNNode(), tweeter = SCNNode(), body = SCNNode()
    private var arcs: [[SCNMaterial]] = []
    private var now = looks[0], power = 1.0
    var focus: Int?                       // band being dragged

    init() {
        let root = scene.rootNode
        let c = SCNCamera(); c.fieldOfView = 27; c.projectionDirection = .vertical; c.wantsHDR = true; c.wantsExposureAdaptation = false
        c.bloomIntensity = 0.25; c.bloomThreshold = 0.95; c.bloomBlurRadius = 14; c.vignettingIntensity = 0.35; c.vignettingPower = 0.7
        camera.camera = c; camera.position = .init(0, 2.35, 10.4); camera.look(at: .init(0, 1.72, 0)); root.addChildNode(camera)

        let w = SCNNode(geometry: SCNPlane(width: 60, height: 24)); w.geometry!.materials = [wall]; w.position = .init(0, 8, -2.6); root.addChildNode(w)
        let f = SCNFloor(); f.reflectivity = 0.16; f.reflectionFalloffEnd = 3; f.materials = [floorMat]; root.addChildNode(SCNNode(geometry: f))

        // The speaker
        let box = SCNBox(width: 2.05, height: 3.05, length: 1.7, chamferRadius: 0.30); box.chamferSegmentCount = 14
        box.materials = [mat(NSColor(white: 0.045, alpha: 1), rough: 0.6)]
        let bn = SCNNode(geometry: box); bn.position.y = 1.60; body.addChildNode(bn)
        let foot = SCNNode(geometry: SCNBox(width: 1.5, height: 0.1, length: 1.2, chamferRadius: 0.04)); foot.geometry!.materials = [mat(.black, rough: 0.8)]; foot.position.y = 0.05; body.addChildNode(foot)
        let trim = mat(NSColor(white: 0.62, alpha: 1), rough: 0.28, metal: 1), rubber = mat(NSColor(white: 0.02, alpha: 1), rough: 0.45), paper = mat(NSColor(white: 0.17, alpha: 1), rough: 0.5), cap = mat(NSColor(white: 0.55, alpha: 1), rough: 0.34, metal: 0.55)
        func driver(_ r: Double, _ y: Double, _ cone: SCNNode) {
            let at = SCNVector3(0, y, 0.852)
            func add(_ g: SCNGeometry, _ m: SCNMaterial, _ to: SCNNode) { g.materials = [m]; to.addChildNode(SCNNode(geometry: g)) }
            let fixed = SCNNode(); fixed.position = at; body.addChildNode(fixed)
            add(lathe([(r*1.0, 0), (r*1.0, 0.035), (r*0.985, 0.045), (r*0.945, 0.045), (r*0.93, 0.03)]), trim, fixed)
            add(lathe([(r*0.94, 0.03), (r*0.94, 0.004), (0.001, 0.004)]), rubber, fixed)
            cone.position = at; body.addChildNode(cone)
            add(lathe((0...10).map { let t = Double($0)/10; return (r*(0.93 - 0.15*t), 0.02 + sin(t * .pi)*r*0.085) }), rubber, cone)
            add(lathe((0...10).map { let t = Double($0)/10; return (r*(0.78 - 0.45*t), 0.03 - 0.02*t) }), paper, cone)
            add(lathe((0...12).map { let t = Double($0)/12 * .pi/2; return (r*0.36*cos(t) + 0.0001, 0.012 + sin(t)*r*0.20) }), cap, cone)
        }
        driver(0.78, 1.12, woofer); driver(0.36, 2.48, tweeter)
        root.addChildNode(body)

        // Sound arcs, one pair per control, nearest is bass
        for (k, b) in bands.enumerated() {
            let R = 1.75 + Double(k)*0.62; var ms: [SCNMaterial] = []
            for left in [false, true] {
                let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = b.color.ns; m.isDoubleSided = true; m.blendMode = .alpha
                m.shaderModifiers = [.geometry: """
                #pragma arguments
                float thick;
                float amp;
                float waves;
                #pragma body
                float2 d = normalize(_geometry.position.xy);
                float a = atan2(d.y, abs(d.x));
                _geometry.position.xyz += _geometry.normal * thick;
                _geometry.position.xy += d * sin(a * waves + scn_frame.time * 9.0) * amp * cos(a * 1.6);
                """]
                m.setValue(Float(0.02), forKey: "thick"); m.setValue(Float(0), forKey: "amp"); m.setValue(Float(7 + k*4), forKey: "waves")
                let n = SCNNode(geometry: arcTube(R, min(0.72, asin(1.32/R)), left: left)); n.geometry!.materials = [m]; n.position = .init(0, 1.66, -0.35); n.castsShadow = false
                root.addChildNode(n); ms.append(m)
            }
            arcs.append(ms)
        }
        // Light
        let kl = SCNLight(); kl.type = .spot; kl.spotInnerAngle = 60; kl.spotOuterAngle = 62; kl.castsShadow = true; kl.shadowRadius = 9; kl.shadowSampleCount = 16; kl.shadowMapSize = .init(width: 2048, height: 2048); kl.shadowColor = NSColor(white: 0, alpha: 0.55)
        key.light = kl; root.addChildNode(key)
        let wl = SCNLight(); wl.type = .spot; wl.spotInnerAngle = 20; wl.spotOuterAngle = 75; wash.light = wl; wash.position = .init(2.6, 5.2, 7.5); wash.look(at: .init(0, 1.4, 0.8)); root.addChildNode(wash)
        let al = SCNLight(); al.type = .ambient; fill.light = al; root.addChildNode(fill)
        let gp = SCNPlane(width: 11, height: 8), gm = SCNMaterial(); gm.lightingModel = .constant; gm.blendMode = .add; gm.writesToDepthBuffer = false
        gm.diffuse.contents = NSImage(size: .init(width: 256, height: 256), flipped: false) { _ in
            NSGradient(colors: [NSColor(white: 0.55, alpha: 1), NSColor(white: 0.16, alpha: 1), .black], atLocations: [0, 0.45, 1], colorSpace: .sRGB)!.draw(fromCenter: .init(x: 128, y: 128), radius: 0, toCenter: .init(x: 128, y: 128), radius: 128, options: []); return true }
        gp.materials = [gm]; glowMat = gm; halo.geometry = gp; halo.position = .init(0, 1.7, -2.5); halo.castsShadow = false; root.addChildNode(halo)
        scene.lightingEnvironment.contents = NSImage(size: .init(width: 256, height: 128), flipped: false) { r in
            NSGradient(colors: [NSColor(white: 0.12, alpha: 1), NSColor(white: 0.35, alpha: 1), NSColor(white: 1, alpha: 1)])!.draw(in: r, angle: 90); return true }
        apply(0, animated: false)
    }

    func apply(_ i: Int, animated: Bool) { apply(looks[i], animated: animated) }
    func apply(_ l: Look, animated: Bool) {
        now = l
        SCNTransaction.begin(); SCNTransaction.animationDuration = animated ? 0.9 : 0; SCNTransaction.animationTimingFunction = .init(name: .easeInEaseOut)
        wall.diffuse.contents = l.wall.ns; floorMat.diffuse.contents = l.floor.ns
        glowMat.multiply.contents = l.wall.ns.blended(withFraction: 0.35, of: l.key.ns)!; key.transform = SCNMatrix4Identity; let k = key.light!; k.color = l.key.ns; k.gobo?.contents = goboImage(l.gobo)
        switch l.gobo {
        case .window: key.position = .init(-4.5, 5.0, 8); key.look(at: .init(1.6, 2.4, -2.6)); k.spotOuterAngle = 46
        case .moon: key.position = .init(5, 5.4, 8); key.look(at: .init(-2.6, 2.5, -2.6)); k.spotOuterAngle = 42
        case .dots: key.position = .init(0, 3.4, 9.5); key.look(at: .init(0, 2.0, -2.6)); k.spotOuterAngle = 74
        case .spot: key.position = .init(-1.4, 5.8, 9); key.look(at: .init(0, 1.7, -1.0)); k.spotOuterAngle = 34
        case .screen: key.position = .init(0, 4.6, 10); key.look(at: .init(0, 1.9, -2.6)); k.spotOuterAngle = 58
        case .lamp: key.position = .init(3.8, 4.6, 7); key.look(at: .init(0.4, 1.9, -2.6)); k.spotOuterAngle = 64
        }
        k.spotInnerAngle = k.spotOuterAngle - 2
        k.intensity = l.keyPower * power; fill.light!.intensity = l.fill * power; fill.light!.color = l.wall.ns.blended(withFraction: 0.6, of: .white)!
        wash.light!.intensity = l.keyPower * 0.42 * power; wash.light!.color = l.key.ns
        scene.lightingEnvironment.intensity = (l.dark ? 0.55 : 0.95) * power
        SCNTransaction.commit()
    }
    func dim(_ on: Bool) { let p = on ? 1.0 : 0.62; if p != power { power = p; apply(now, animated: true) } }

    /// levels: live energy 0...1 per band. values: tone settings in dB. glow: 1 on, 0 off.
    func move(levels: [Double], values: [Float], glow: Double, calm: Bool) {
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        let q = calm ? 0.15 : 1.0, low = pow(levels[0], 2.2), high = pow(levels[3], 1.6)
        woofer.position.z = 0.852 + low * 0.13 * q; tweeter.position.z = 0.852 + high * 0.035 * q
        body.scale = .init(1 + low*0.006*q, 1 + low*0.010*q, 1)
        halo.opacity = (0.10 + low * 0.55 * q) * glow; halo.scale = .init(1 + low*0.12*q, 1 + low*0.12*q, 1)
        for (k, ms) in arcs.enumerated() {
            let set = Double(values[k+1]) / 12, lit = focus == nil || focus == k + 1
            let th = 0.034 + 0.026*set + 0.030*levels[k]*(0.75 + 0.5*set) + (focus == k+1 ? 0.03 : 0)
            for m in ms {
                m.setValue(Float(max(0.006, th)), forKey: "thick"); m.setValue(Float(levels[k] * 0.017 * q), forKey: "amp")
                m.transparency = (lit ? 0.62 + 0.38*min(1, levels[k]*1.5 + (focus == k+1 ? 1 : 0)) : 0.14) * (0.25 + 0.75*glow)
            }
        }
        SCNTransaction.commit()
    }
    func hideArcs() { for ms in arcs { for m in ms { m.transparency = 0 } } }
    func still(_ s: CGSize, at: SCNVector3? = nil, lookAt: SCNVector3? = nil) -> NSImage {
        let r = SCNRenderer(device: nil, options: nil); r.scene = scene; let p = camera.transform
        if let at { camera.position = at; camera.look(at: lookAt ?? .init(0, 1.7, 0)) }
        r.pointOfView = camera; SCNTransaction.flush()
        let i = r.snapshot(atTime: 1, with: s, antialiasingMode: .multisampling4X); camera.transform = p; return i
    }
}
extension NSImage { func png(_ path: String) { try! NSBitmapImageRep(data: tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) } }
