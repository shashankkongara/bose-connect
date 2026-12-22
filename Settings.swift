import SwiftUI

private let gap = 22.0
/// Slides in over the modes, so the speaker, the top bar and the curve stay in view and change as you choose.
struct SettingsDrawer: View {
    static let width = 440.0
    @ObservedObject var t: Tone
    @ObservedObject var art = Art.shared
    @State private var askReset = false
    @State private var askDelete = false
    var look: Look { t.mode.look }
    var body: some View {
        let ink = look.text.color
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 20, weight: .bold))
                Spacer()
                Button { close() } label: { Text("Done").font(.system(size: 14, weight: .semibold)).foregroundStyle(look.surface.color).padding(.horizontal, 16).frame(height: 30).background(Capsule().fill(ink)).contentShape(Capsule()) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }.frame(height: 52)
            Picks(all: SettingsTab.allCases, name: \.rawValue, now: t.tab ?? .bar, look: look) { t.tab = $0 }.padding(.top, 6).padding(.bottom, 18)
            ScrollView {
                Group {
                    switch t.tab ?? .bar { case .bar: bar; case .modes: modes; case .icon: icon }
                }.padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 4)
            }.scrollIndicators(.automatic).padding(.horizontal, -24)
        }
        .padding(.horizontal, 24).frame(width: Self.width).frame(maxHeight: .infinity)
        .foregroundStyle(ink).background(look.surface.color).background(alignment: .leading) { Rectangle().fill(.black.opacity(0.001)).shadow(radius: 20) }
        .overlay(alignment: .leading) { Rectangle().fill(ink.opacity(0.12)).frame(width: 1) }
    }
    func close() { withAnimation(.spring(duration: 0.42, bounce: 0.08)) { t.tab = nil } }
    func section<V: View>(_ title: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 9) { Text(title).font(.system(size: 14, weight: .semibold)); v() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func note(_ s: String) -> some View { Text(s).font(.system(size: 13)).foregroundStyle(look.soft.color).fixedSize(horizontal: false, vertical: true) }

    // MARK: Top bar
    var bar: some View {
        VStack(spacing: gap) {
            section("Name") {
                Field(text: $t.style.name, limit: 24, look: look, label: "Speaker name")
                note("Changes the name in this app only.")
            }
            section("Symbol") { Symbols(all: Style.symbols, now: t.style.symbol, look: look) { t.style.symbol = $0 } }
            section("Color") { Colors(now: $t.style.accent, auto: t.mode.accent, autoName: "Match the mode", look: look) }
            section("Background") { Picks(all: BadgeStyle.allCases, name: \.rawValue, now: t.style.badge, look: look) { t.style.badge = $0 } }
            section("Second line") { Picks(all: BadgeLine.allCases, name: \.rawValue, now: t.style.line, look: look) { t.style.line = $0 } }
            section("Show in the top bar") {
                VStack(spacing: 0) {
                    Row(icon: "waveform", name: "Original and Enhanced", on: $t.style.showCompare, look: look)
                    Row(icon: "arrow.up.and.down", name: "Even out volume", on: $t.style.showEven, look: look)
                    Row(icon: "link", name: "Stay connected", on: $t.style.showKeep, look: look)
                }
            }
        }
    }

    // MARK: Modes
    var modes: some View {
        let i = t.room, m = t.modes[i], edited = t.v != m.v
        return VStack(spacing: gap) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(Array(t.modes.enumerated()), id: \.element.id) { k, x in
                    Button { withAnimation(.easeInOut(duration: 0.4)) { t.choose(k) } } label: {
                        VStack(spacing: 7) {
                            Thumb(m: x).frame(height: 52).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: -4).strokeBorder(look.text.color.opacity(k == i ? 1 : 0), lineWidth: 2.5) }
                            Text(x.title).font(.system(size: 13, weight: k == i ? .bold : .medium)).lineLimit(1)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(k == i ? .isSelected : [])
                }
                if t.modes.count < Mode.maxCount {
                    Button { withAnimation(.easeInOut(duration: 0.4)) { t.addMode() } } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(look.text.color.opacity(0.45), style: .init(lineWidth: 1.5, dash: [5, 4])).frame(height: 52)
                                .overlay { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)) }
                            Text("New mode").font(.system(size: 13, weight: .medium)).lineLimit(1)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Starts from the sound you have now")
                }
            }.padding(.top, 2)
            section("Name") {
                HStack(spacing: 8) {
                    Field(text: $t.modes[i].name, limit: 14, look: look, label: "Mode name")
                    Small(symbol: "arrow.left", label: "Move earlier", look: look, off: i == 0) { withAnimation { t.moveMode(-1) } }
                    Small(symbol: "arrow.right", label: "Move later", look: look, off: i == t.modes.count - 1) { withAnimation { t.moveMode(1) } }
                    Small(symbol: "trash", label: "Delete this mode", look: look, off: t.modes.count == 1) { askDelete = true }
                        .confirmationDialog("Delete \(m.title)?", isPresented: $askDelete) { Button("Delete", role: .destructive) { withAnimation { t.deleteMode() } } } message: { Text("Its sound, room and color will be removed.") }
                }
            }
            section("Sound") {
                HStack(spacing: 0) {
                    ForEach(0..<5) { k in
                        VStack(spacing: 1) {
                            Text(k == 0 ? "Boost" : bands[k-1].name).font(.system(size: 13, weight: .medium)).foregroundStyle(look.soft.color)
                            Text(t.v[k] == 0 ? "0" : String(format: "%+.0f", t.v[k])).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(.vertical, 9).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(look.text.color.opacity(0.08)))
                HStack(spacing: 8) {
                    if edited {
                        Pill(name: "Save to \(m.title)", strong: true, look: look) { t.saveMode() }
                        Pill(name: "Undo", strong: false, look: look) { t.v = m.v }
                    } else { note("Shape the sound on the left, then save it to this mode.").frame(minHeight: 32) }
                }
            }
            section("Room") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(0..<sceneNames.count, id: \.self) { k in
                        Button { withAnimation(.easeInOut(duration: 0.5)) { t.modes[i].scene = k } } label: {
                            HStack(spacing: 6) { Image(systemName: sceneSymbols[k]).font(.system(size: 13)); Text(sceneNames[k]).font(.system(size: 13, weight: .semibold)) }
                                .foregroundStyle(m.scene == k ? look.surface.color : look.text.color).frame(maxWidth: .infinity).frame(height: 34)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.text.color.opacity(m.scene == k ? 1 : 0.08))).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(m.scene == k ? .isSelected : [])
                    }
                }
            }
            section("Color") { Colors(now: $t.modes[i].color, auto: Mode(name: "", scene: m.scene, color: nil, v: m.v).accent, autoName: "The room's own color", look: look) }
            Pill(name: "Restore the original modes", strong: false, look: look) { askReset = true }.frame(maxWidth: .infinity, alignment: .leading)
                .confirmationDialog("Restore the original six modes?", isPresented: $askReset) { Button("Restore", role: .destructive) { withAnimation { t.resetModes() } } } message: { Text("Your own modes and changes will be removed.") }
        }
    }

    // MARK: App icon
    var icon: some View {
        VStack(spacing: gap) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(look.text.color.opacity(0.08))
                Group { if let i = IconArt.make(t.style.icon, t.iconMode) { Image(nsImage: i).resizable() } else { Color.clear } }.frame(width: 150, height: 150)
            }.frame(height: 176)
            section("Design") {
                HStack(spacing: 12) {
                    ForEach(IconDesign.allCases, id: \.self) { d in
                        Button { t.style.icon = d } label: {
                            VStack(spacing: 5) {
                                Group { if let i = IconArt.make(d, t.iconMode) { Image(nsImage: i).resizable() } else { Color.clear } }.frame(width: 72, height: 72)
                                    .background { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(look.text.color.opacity(t.style.icon == d ? 1 : 0), lineWidth: 2.5) }
                                Text(d.rawValue).font(.system(size: 13, weight: t.style.icon == d ? .bold : .medium))
                            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(t.style.icon == d ? .isSelected : [])
                    }
                }
            }
            section("Color") {
                Row(icon: "paintpalette.fill", name: "Change with the mode", on: $t.style.iconFollows, look: look)
                if !t.style.iconFollows { Colors(now: $t.style.iconColor, auto: Mode(name: "", scene: 0, color: nil, v: []).accent, autoName: "Original color", look: look) }
                note("Your Dock shows this icon while the window is open. Finder keeps the original.")
            }
            section("Menu bar icon") { Symbols(all: Style.menuSymbols, now: t.style.menuSymbol, look: look) { t.style.menuSymbol = $0 }; note("The first one moves with the music.") }
        }
    }
}

// MARK: Pieces
struct Thumb: View {
    let m: Mode
    @ObservedObject var art = Art.shared
    var body: some View {
        Color.clear.overlay { if let a = art.tile(m) { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill) } else { m.look.wall.color } }.clipped()
    }
}
struct Picks<T: Hashable>: View {
    let all: [T], name: (T) -> String, now: T, look: Look, pick: (T) -> Void
    @Namespace private var slot
    var body: some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { x in
                Button { withAnimation(.spring(duration: 0.3, bounce: 0.12)) { pick(x) } } label: {
                    Text(name(x)).font(.system(size: 13, weight: .semibold)).foregroundStyle(x == now ? look.surface.color : look.text.color).frame(maxWidth: .infinity).frame(height: 30)
                        .background { if x == now { Capsule().fill(look.text.color).matchedGeometryEffect(id: "s", in: slot) } }.contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(x == now ? .isSelected : [])
            }
        }.padding(3).background(Capsule().fill(look.text.color.opacity(0.09)))
    }
}
struct Symbols: View {
    let all: [String], now: String, look: Look, pick: (String) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(all, id: \.self) { s in
                Button { pick(s) } label: {
                    Group { if s == LiveIcon.name { Image(nsImage: LiveIcon.image([12, 20, 28, 16, 22])) } else { Image(systemName: s) } }.font(.system(size: 15, weight: .medium)).foregroundStyle(s == now ? look.surface.color : look.text.color).frame(maxWidth: .infinity).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.text.color.opacity(s == now ? 1 : 0.08))).contentShape(Rectangle())
                }.buttonStyle(.plain).help(s == LiveIcon.name ? "Moves with the music" : "").accessibilityLabel(s == LiveIcon.name ? "Live bars" : s.replacingOccurrences(of: ".", with: " ")).accessibilityAddTraits(s == now ? .isSelected : [])
            }
        }
    }
}
struct Colors: View {
    @Binding var now: Int?
    let auto: RGB, autoName: String, look: Look
    var body: some View {
        let custom = now != nil && !swatches.contains(now!)
        HStack(spacing: 0) {
            dot(auto, on: now == nil, name: autoName, mark: "wand.and.stars") { now = nil }
            ForEach(swatches, id: \.self) { h in Spacer(minLength: 0); dot(RGB(h), on: now == h, name: String(format: "Color %06X", h)) { now = h } }
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)).frame(width: 26, height: 26)
                if custom { Circle().fill(RGB(now!).color).frame(width: 14, height: 14) }
                ColorPicker("Any color", selection: Binding(get: { RGB(now ?? auto.hex).color }, set: { c in
                    if let n = NSColor(c).usingColorSpace(.sRGB) { now = Int((n.redComponent*255).rounded()) << 16 | Int((n.greenComponent*255).rounded()) << 8 | Int((n.blueComponent*255).rounded()) }
                }), supportsOpacity: false).labelsHidden().opacity(0.02)
            }.frame(width: 32, height: 32).overlay { Circle().strokeBorder(look.text.color, lineWidth: 2).opacity(custom ? 1 : 0) }.help("Any color")
        }
    }
    func dot(_ c: RGB, on: Bool, name: String, mark: String? = nil, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Circle().fill(c.color).frame(width: 26, height: 26).overlay { if let mark { Image(systemName: mark).font(.system(size: 12, weight: .bold)).foregroundStyle(c.luma > 0.4 ? .black : .white) } }
                .frame(width: 32, height: 32).overlay { Circle().strokeBorder(look.text.color, lineWidth: 2).opacity(on ? 1 : 0) }.contentShape(Circle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct Field: View {
    @Binding var text: String
    let limit: Int, look: Look, label: String
    @FocusState private var on: Bool
    var body: some View {
        TextField(label, text: Binding(get: { text }, set: { text = String($0.prefix(limit)) })).textFieldStyle(.plain).labelsHidden().font(.system(size: 15, weight: .medium)).focused($on)
            .onSubmit { on = false }
            .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.text.color.opacity(0.08)))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.text.color.opacity(on ? 0.8 : 0.18), lineWidth: on ? 2 : 1) }
    }
}
struct Small: View {
    let symbol: String, label: String, look: Look, off: Bool, act: () -> Void
    var body: some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.text.color.opacity(0.08))).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(off).opacity(off ? 0.4 : 1).help(label).accessibilityLabel(label)
    }
}
struct Pill: View {
    let name: String, strong: Bool, look: Look, act: () -> Void
    var body: some View {
        Button(action: act) { Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(strong ? look.surface.color : look.text.color).padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(look.text.color.opacity(strong ? 1 : 0.10))).contentShape(Capsule()) }.buttonStyle(.plain)
    }
}
struct Knob: View {
    let on: Bool, look: Look, tint: Color
    var body: some View {
        Capsule().fill(on ? tint : look.text.color.opacity(0.22)).frame(width: 40, height: 24)
            .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 1).padding(2.5) }
            .animation(.spring(duration: 0.25, bounce: 0.15), value: on)
    }
}
struct Row: View {
    let icon: String, name: String
    @Binding var on: Bool
    let look: Look
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 22); Text(name).font(.system(size: 14, weight: .medium)); Spacer(); Knob(on: on, look: look, tint: switchTint) }.frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityRepresentation { Toggle(name, isOn: $on) }
    }
}
let switchTint = Color(red: 0.13, green: 0.66, blue: 0.42)

/// A setting you can read at a glance and click anywhere on.
struct OptionCard: View {
    let icon: String, name: String, info: String, on: Bool, look: Look, act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(on ? look.surface.color : look.text.color).frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.text.color.opacity(on ? 1 : 0.12)))
                Text(name).font(.system(size: 14, weight: .semibold)).lineSpacing(0).multilineTextAlignment(.leading).fixedSize()
                Spacer(minLength: 0); Knob(on: on, look: look, tint: switchTint)
            }.padding(.leading, 9).padding(.trailing, 11).frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(look.text.color.opacity(over ? 0.13 : 0.08))).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(info).accessibilityRepresentation { Toggle(name, isOn: Binding(get: { on }, set: { _ in act() })) }
    }
}
/// The speaker, as one object: what it is, how it is doing. Click it to make it yours.
struct SpeakerBadge: View {
    @ObservedObject var t: Tone
    @State private var over = false
    var body: some View {
        let s = t.style, a = s.accent.map { RGB($0) } ?? t.mode.accent, plain = s.badge == .plain, color = s.badge == .color
        let dark = a.luma > 0.24                                                    // dark ink on light colours
        let ink: Color = plain ? (t.mode.look.gobo == .window ? t.mode.look.text.color : .white) : color && dark ? .black.opacity(0.88) : .white
        Button { withAnimation(.spring(duration: 0.42, bounce: 0.08)) { t.tab = t.tab == nil ? .bar : nil } } label: {
            HStack(spacing: 9) {
                Image(systemName: s.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(color ? (dark ? Color.white : .black.opacity(0.85)) : (dark ? .black.opacity(0.85) : .white))
                    .frame(width: 32, height: 32).background(Circle().fill(color ? (dark ? Color.black.opacity(0.75) : .white) : a.color))
                    .overlay(alignment: .bottomTrailing) { Circle().fill(t.connected ? Color(red: 0.27, green: 0.86, blue: 0.50) : .orange).frame(width: 9, height: 9).padding(2).background(Circle().fill(.black.opacity(0.75))).offset(x: 3, y: 2) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.title).font(.system(size: 14, weight: .bold))
                    if s.line != .none || !t.connected {
                        Text(!t.connected ? "Looking for speaker" : s.line == .mode ? "Connected, \(t.mode.title)" : "Connected").font(.system(size: 12, weight: .medium)).opacity(0.86)
                    }
                }.lineLimit(1)
            }
            .foregroundStyle(ink).padding(.leading, plain ? 0 : 4).padding(.trailing, plain ? 0 : 16).frame(height: 40)
            .background { if !plain { Capsule().fill(color ? a.color : .black.opacity(over ? 0.62 : 0.50)) } }.contentShape(Capsule())
        }.buttonStyle(.plain).onHover { over = $0 }.help("Customize the top bar")
        .accessibilityLabel("\(s.title), \(t.connected ? "connected" : "looking for speaker"). Customize")
    }
}
struct RoundButton: View {
    let symbol: String, name: String, on: Bool, act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? Color.black.opacity(0.85) : .white).frame(width: 34, height: 34)
                .background(Circle().fill(on ? .white : .black.opacity(over ? 0.62 : 0.50))).contentShape(Circle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
