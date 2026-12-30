import AppKit
import Combine
import CoreAudio
import IOBluetooth
import SwiftUI

// Keeps one paired Bluetooth speaker connected and selected, unless the user picks another output.
/// The chosen speaker's Bluetooth address, like "00-11-22-33-44-55". Empty until one is found.
var address = UserDefaults.standard.string(forKey: "speaker") ?? ""

/// Paired devices that play sound.
func pairedAudio() -> [IOBluetoothDevice] {
    (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.deviceClassMajor == 4 && $0.addressString != nil }
}
/// A paired Bose speaker, or the only paired speaker. Headphones are never picked by themselves.
func findSpeaker() -> String? {
    let speakers = pairedAudio().filter { [5, 7, 10].contains($0.deviceClassMinor) }        // loudspeaker, portable, hi-fi
    let bose = speakers.filter { ($0.name ?? "").localizedCaseInsensitiveContains("bose") }
    return (bose.first ?? (speakers.count == 1 ? speakers[0] : nil))?.addressString.lowercased()
}
let sys = AudioObjectID(kAudioObjectSystemObject)

func logLine(_ s: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BoseConnect.log")
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
    if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > 500_000 {
        try? FileManager.default.removeItem(at: url)
    }
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

func prop(_ sel: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}
func u32(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> UInt32 {
    var p = prop(sel), v: UInt32 = 0, z = UInt32(4)
    return AudioObjectGetPropertyData(id, &p, 0, nil, &z, &v) == noErr ? v : 0
}
func uid(_ id: AudioDeviceID) -> String {
    var p = prop(kAudioDevicePropertyDeviceUID), c: Unmanaged<CFString>?, z = UInt32(MemoryLayout<CFString?>.size)
    return AudioObjectGetPropertyData(id, &p, 0, nil, &z, &c) == noErr ? (c?.takeRetainedValue() as String? ?? "") : ""
}
func hasOutput(_ id: AudioDeviceID) -> Bool {
    var p = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    var z: UInt32 = 0
    return AudioObjectGetPropertyDataSize(id, &p, 0, nil, &z) == noErr && z > 0
}
func devices() -> [AudioDeviceID] {
    var p = prop(kAudioHardwarePropertyDevices), z: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(sys, &p, 0, nil, &z) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(z) / 4)
    guard AudioObjectGetPropertyData(sys, &p, 0, nil, &z, &ids) == noErr else { return [] }
    return ids
}
func setDefault(_ id: AudioDeviceID) {
    for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
        var p = prop(sel), v = id
        let r = AudioObjectSetPropertyData(sys, &p, 0, nil, 4, &v)
        if r != noErr { logLine("set output failed: \(r)") }
    }
}

/// Another Bluetooth output, or headphones in the Mac's own socket. AirPlay is left out: it can be this same speaker.
func isHeadphones(_ id: AudioDeviceID) -> Bool {
    switch u32(id, kAudioDevicePropertyTransportType) {
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return true
    case kAudioDeviceTransportTypeBuiltIn:
        var p = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), v: UInt32 = 0, z = UInt32(4)
        return AudioObjectGetPropertyData(id, &p, 0, nil, &z, &v) == noErr && v == 0x6864_706E        // 'hdpn'
    default: return false
    }
}

final class Keeper: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let tone = Tone(), engine = ToneEngine()
    var window: NSWindow?
    var retryTone = Date.distantPast
    var usr1: DispatchSourceSignal?, term: DispatchSourceSignal?
    var watching = Set<AnyCancellable>()
    var silentTicks = 0, heard = false
    var item: NSStatusItem!
    var enabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true
    var wantSpeaker = true            // false once the user picks another output
    var lastDefault: AudioDeviceID = 0
    var speaker: AudioDeviceID?
    var awaySeconds = 0, connecting = false, failures = 0
    var nextTry = Date.distantPast
    var linkedWithoutAudio = 0
    var askedUntil = Date.distantPast // "Use Speaker Now" connects even while headphones are in use
    var waiting = false               // headphones are in use, so the speaker is left alone
    var ioProc: AudioDeviceIOProcID?, ioDevice: AudioDeviceID = 0
    let step = 3

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        restyle()
        Publishers.Merge(tone.objectWillChange, Art.shared.objectWillChange).debounce(for: .milliseconds(120), scheduler: RunLoop.main).sink { [weak self] in self?.restyle() }.store(in: &watching)
        item.button?.target = self; item.button?.action = #selector(iconClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        buildMainMenu()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showWindow), name: showNote, object: nil, suspensionBehavior: .deliverImmediately)
        tone.push = { [weak self] v in for (i, x) in v.enumerated() { self?.engine.set(i, x) } }
        tone.changed = { [weak self] in self?.retryTone = .distantPast; DispatchQueue.main.async { self?.tick() } }
        engine.rateChanged = { [weak self] in self?.tick() }
        tone.toggleKeep = { [weak self] in self?.toggle() }
        tone.useNow = { [weak self] in self?.useNow() }
        tone.setVolume = { [weak self] v in if let s = self?.speaker { writeVolume(s, v) } }
        tone.readVolume = { [weak self] in let v = self?.speaker.flatMap(readVolume); if self?.tone.volume != v { self?.tone.volume = v } }
        tone.openApp = { [weak self] tab in self?.closePanel(); self?.showWindow(); if tab != nil { self?.showSettings() } }
        logLine("started, enabled=\(enabled)")
        signal(SIGUSR1, SIG_IGN)
        usr1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        usr1?.setEventHandler { [weak self] in self?.diagnose() }
        usr1?.resume()
        // Being stopped by launchd or kill must still hand the audio system back in order.
        signal(SIGTERM, SIG_IGN)
        term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term?.setEventHandler { NSApp.terminate(nil) }
        term?.resume()
        let t = Timer(timeInterval: TimeInterval(step), repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        tick()
    }

    func use(_ a: String) {
        address = a; UserDefaults.standard.set(a, forKey: "speaker"); logLine("speaker set")
        stopKeepAlive(); speaker = nil; wantSpeaker = true; awaySeconds = 0; nextTry = .distantPast; failures = 0
    }
    @objc func pickSpeaker(_ m: NSMenuItem) { if let a = m.representedObject as? String, a != address { use(a); tick() } }

    func tick() {
        if address.isEmpty, let a = findSpeaker() { use(a) }
        let all = devices()
        let found = address.isEmpty ? nil : all.first { uid($0).lowercased().hasPrefix(address) && hasOutput($0) }
        let current = u32(sys, kAudioHardwarePropertyDefaultOutputDevice)
        let awake = CGDisplayIsAsleep(CGMainDisplayID()) == 0

        let asked = Date() < askedUntil
        // The output in use went away while the speaker was off: the speaker is wanted again. The pause lets
        // headphones that only blink out, as when a call starts, come back first.
        if found == nil && lastDefault != 0 && !all.contains(lastDefault) {
            if !wantSpeaker { logLine("other output vanished, speaker wanted again") }
            wantSpeaker = true; nextTry = max(nextTry, Date().addingTimeInterval(6))
        }
        if found != nil && speaker == nil {
            logLine("speaker audio available"); failures = 0; linkedWithoutAudio = 0
            let t = u32(current, kAudioDevicePropertyTransportType)
            let otherWireless = current != found && [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeAirPlay].contains(t)
            if enabled && (asked || wantSpeaker && !otherWireless) && current != found { setDefault(found!); logLine("selected speaker") }
            awaySeconds = 0; askedUntil = .distantPast
        } else if found == nil && speaker != nil {
            logLine("speaker audio gone, displayAwake=\(awake)")
            nextTry = Date().addingTimeInterval(3)
        } else if let s = found, enabled {
            if current == s {
                if !wantSpeaker { logLine("speaker chosen again") }
                wantSpeaker = true; awaySeconds = 0
            } else if wantSpeaker {
                if lastDefault != 0 && lastDefault != s && !all.contains(lastDefault) {
                    setDefault(s); logLine("other output vanished, selected speaker")
                } else {
                    // Still away after two checks with the speaker present: a deliberate choice.
                    awaySeconds += step
                    if awaySeconds > step { wantSpeaker = false; logLine("user chose another output") }
                }
            } else if !all.contains(lastDefault) {
                setDefault(s); wantSpeaker = true; logLine("other output vanished, selected speaker")
            }
        }
        speaker = found
        lastDefault = u32(sys, kAudioHardwarePropertyDefaultOutputDevice)

        // Near-silent noise stops the idle drop. Off when the display sleeps, so the Mac can sleep too.
        if let s = found, enabled, awake, lastDefault == s { startKeepAlive(s) } else { stopKeepAlive() }
        // Connecting makes the speaker beep, and it drops by itself about every 18 minutes when unused. So not while headphones are in use.
        let hold = found == nil && enabled && !asked && isHeadphones(lastDefault)
        if hold != waiting { waiting = hold; logLine(hold ? "headphones in use, leaving the speaker alone" : "no longer waiting for headphones") }
        if found == nil && enabled && awake && !hold { connect() }
        tone.connected = found != nil; tone.waiting = hold; tone.enabled = enabled
        updateTone(found, awake: awake)
    }

    func connect() {
        guard !address.isEmpty, !connecting, Date() >= nextTry, let d = IOBluetoothDevice(addressString: address), d.isPaired() else { return }
        if d.isConnected() {
            linkedWithoutAudio += step
            if linkedWithoutAudio >= 21 { linkedWithoutAudio = 0; logLine("linked but no audio, relinking"); d.closeConnection() }
            return
        }
        connecting = true
        let r = d.openConnection(self)
        if r != kIOReturnSuccess { finished(r) }
    }
    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) { finished(status) }
    func finished(_ status: IOReturn) {
        connecting = false
        if status == kIOReturnSuccess { logLine("connected"); failures = 0; nextTry = Date().addingTimeInterval(5) }
        else {
            failures += 1
            if failures == 1 || failures % 50 == 0 { logLine("connect failed (\(failures)): \(String(format: "0x%08x", UInt32(bitPattern: status)))") }
            nextTry = Date().addingTimeInterval(failures < 10 ? 12 : 30)
        }
    }

    func startKeepAlive(_ id: AudioDeviceID) {
        if ioProc != nil && ioDevice == id { return }
        stopKeepAlive()
        var seed: UInt32 = 1
        let r = AudioDeviceCreateIOProcIDWithBlock(&ioProc, id, nil) { _, _, _, out, _ in
            for b in UnsafeMutableAudioBufferListPointer(out) {
                guard let p = b.mData?.assumingMemoryBound(to: Float32.self) else { continue }
                for i in 0..<Int(b.mDataByteSize) / 4 {
                    seed = seed &* 1664525 &+ 1013904223
                    p[i] = (seed & 0x8000_0000) != 0 ? 0.00004 : -0.00004   // about -88 dBFS
                }
            }
        }
        guard r == noErr, let proc = ioProc else { logLine("keep-alive create failed: \(r)"); ioProc = nil; return }
        ioDevice = id
        let s = AudioDeviceStart(id, proc)
        logLine(s == noErr ? "keep-alive on" : "keep-alive start failed: \(s)")
        if s != noErr { stopKeepAlive() }
    }
    func stopKeepAlive() {
        guard let p = ioProc else { return }
        AudioDeviceStop(ioDevice, p); AudioDeviceDestroyIOProcID(ioDevice, p)
        ioProc = nil; logLine("keep-alive off")
    }

    // Runs only while the speaker is the output, and rests when the display sleeps and nothing plays, so the Mac can sleep.
    func updateTone(_ found: AudioDeviceID?, awake: Bool) {
        guard let s = found, tone.on, lastDefault == s, awake || othersPlaying() else {
            if engine.running { engine.stop(); logLine("tone off") }
            if !tone.on { tone.note = "" }
            return
        }
        if engine.fits(s, uid: uid(s)) {
            guard engine.stalled() else { engine.followLag(); checkCapture(); return }
            engine.stop(); logLine("tone stood still, starting again"); retryTone = Date().addingTimeInterval(3)
        }
        guard Date() >= retryTone else { return }
        if let err = engine.start(device: s, uid: uid(s), values: tone.v) {
            logLine("tone: \(err)"); tone.note = "Sound shaping could not start: \(err)"; retryTone = Date().addingTimeInterval(30)
        } else { logLine("tone on at \(Int(engine.rate)) Hz, speaker delay \(Int(Double(engine.lag) / engine.rate * 1000)) ms"); silentTicks = 0; heard = false }
    }
    // If macOS refuses audio capture, the tap delivers pure silence. Step aside rather than mute the user.
    func checkCapture() {
        let peak = engine.peakIn()
        if peak > 0 {
            if !heard { heard = true; logLine("tone receiving audio, peak \(peak)") }
            UserDefaults.standard.set(true, forKey: "captureOK"); tone.note = ""; silentTicks = 0
        } else if !UserDefaults.standard.bool(forKey: "captureOK") && othersPlaying() {
            silentTicks += 1
            if silentTicks >= 4 {
                engine.stop(); retryTone = Date().addingTimeInterval(60); logLine("tone got only silence, stepping aside")
                tone.note = "No sound reached the controls. If music is playing, allow Bose Connect in System Settings > Privacy & Security > Screen & System Audio Recording."
            }
        }
    }
    // Menu bar and Dock icons follow the settings. Only redrawn when something about them changed.
    var iconKey = "", live: LiveIcon?, panel: MenuWindow?, panelClosed = Date.distantPast
    func restyle() {
        let s = tone.style
        if item.button?.identifier?.rawValue != s.menuSymbol {
            live?.stop(); live = nil; item.button?.identifier = .init(s.menuSymbol)
            if s.menuSymbol == LiveIcon.name, let b = item.button { live = LiveIcon(b) { [weak self] n in self?.engine.recent(n).map { ($0, self?.engine.rate ?? 44100) } } }
            else { item.button?.image = NSImage(systemSymbolName: s.menuSymbol, accessibilityDescription: "Bose Connect") }
        }
        item.button?.appearsDisabled = !tone.connected
        guard window != nil else { return }
        let m = tone.iconMode, k = "\(s.icon) \(m.key)"
        if k != iconKey, let i = IconArt.make(s.icon, m) { NSApp.applicationIconImage = i; iconKey = k }
    }
    @objc func showSettings() { showWindow(); if tone.tab == nil { withAnimation(.spring(duration: 0.42, bounce: 0.08)) { tone.tab = .bar } } }
    @objc func iconClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            let m = NSMenu()
            m.addItem(withTitle: speaker != nil ? "Speaker connected" : tone.missing, action: nil, keyEquivalent: "")
            m.addItem(.separator())
            for (n, a, st) in [("Open Bose Connect", #selector(showWindow), false), ("Settings…", #selector(showSettings), false), ("Use Speaker Now", #selector(useNow), false), ("Enhanced Sound", #selector(flipTone), tone.on), ("Stay Connected", #selector(toggle), enabled)] {
                let x = m.addItem(withTitle: n, action: a, keyEquivalent: ""); x.target = self; x.state = st ? .on : .off
            }
            let pick = NSMenu(), pi = m.addItem(withTitle: "Speaker", action: nil, keyEquivalent: ""); pi.submenu = pick
            for d in pairedAudio() {
                let x = pick.addItem(withTitle: d.name ?? d.addressString, action: #selector(pickSpeaker), keyEquivalent: "")
                x.target = self; x.representedObject = d.addressString.lowercased(); x.state = d.addressString.lowercased() == address ? .on : .off
            }
            if pick.items.isEmpty { pick.addItem(withTitle: "Pair a speaker in System Settings first", action: nil, keyEquivalent: "") }
            m.addItem(.separator())
            m.addItem(withTitle: "Quit and Stop Reconnecting", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
            item.menu = m; item.button?.performClick(nil); item.menu = nil
        } else if panel != nil { closePanel() } else if Date().timeIntervalSince(panelClosed) > 0.25 { openPanel() }      // the click that closed it must not reopen it
    }
    func openPanel() {
        guard let b = item.button, let bw = b.window else { return }
        tone.readVolume?()
        let scope = Scope(main: window == nil); scope.source = { [weak self] n in self?.engine.recent(n).map { ($0, self?.engine.rate ?? 44100) } }
        let w = MenuWindow(NSHostingView(rootView: MenuPanel(t: tone, scope: scope))); w.gone = { [weak self] in self?.closePanel() }; panel = w
        w.show(under: bw.convertToScreen(b.convert(b.bounds, to: nil)), on: bw.screen); b.highlight(true)
    }
    func closePanel() {
        guard let w = panel else { return }
        panel = nil; panelClosed = Date(); w.gone = nil; item.button?.highlight(false); w.orderOut(nil); w.contentView = nil
        if window == nil { Art.shared.rest() }
    }
    @objc func flipTone() { tone.on.toggle() }
    @objc func showWindow() {
        NSApp.setActivationPolicy(.regular)
        if window == nil {
            // Built on open and dropped on close, so nothing draws in the background.
            let scope = Scope(); scope.source = { [weak self] n in self?.engine.recent(n).map { ($0, self?.engine.rate ?? 44100) } }
            let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 1040, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Bose Connect"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true;
            // An empty unified toolbar gives a taller bar, so the window buttons centre on the same line as the header.
            w.toolbar = NSToolbar(identifier: "bar"); w.toolbarStyle = .unified; w.titlebarSeparatorStyle = .none; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Panel(t: tone, scope: scope)); w.contentMinSize = .init(width: 1020, height: 620); w.delegate = self
            w.center(); w.setFrameAutosaveName("Main2"); window = w
        }
        iconKey = ""; restyle()
        window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ n: Notification) {
        window?.contentView = nil; window = nil; tone.tab = nil; NSColorPanel.shared.close(); Art.shared.rest()
        NSApp.setActivationPolicy(.accessory)
    }
    func windowDidChangeOcclusionState(_ n: Notification) {
        let seen = window?.occlusionState.contains(.visible) ?? false
        tone.visible = seen; RoomView.current?.isPlaying = seen; RoomView.current?.rendersContinuously = seen
    }
    // Command-Q only closes the window; the helper keeps the speaker connected.
    func buildMainMenu() {
        let bar = NSMenu(), a = NSMenu(), top = NSMenuItem(); top.submenu = a; bar.addItem(top)
        a.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self; a.addItem(.separator())
        a.addItem(withTitle: "Hide Bose Connect", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        a.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        a.addItem(withTitle: "Close Window, Keep Speaker Connected", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "q")
        a.addItem(.separator())
        a.addItem(withTitle: "Quit and Stop Reconnecting", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        let e = NSMenu(title: "Edit"), ei = NSMenuItem(); ei.submenu = e; bar.addItem(ei)          // so names can be edited with the usual keys
        e.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z"); e.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"); e.addItem(.separator())
        e.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"); e.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        e.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"); e.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = bar
    }
    // Opening the app again from Finder or Spotlight shows the panel.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }
    // kill -USR1: reload saved tone values and log levels since the last call (for testing).
    func diagnose() {
        let i = engine.peakIn(), o = engine.peakOut()
        if let all = Scope.current?.takeGaps(), all.count > 10 {
            let g = all.dropFirst().sorted()
            logLine(String(format: "frames: %.0f fps, slowest 1%% %.0f ms, worst %.0f ms, over 30 ms: %d of %d", Double(g.count) / g.reduce(0, +), g[g.count * 99 / 100] * 1000, g.last! * 1000, g.filter { $0 > 0.030 }.count, g.count))
        }
        logLine("levels in=\(i) out=\(o) gain=\(i > 0 && o > 0 ? 20 * log10(o / i) : 0) dB, values=\(tone.v), panel=\(window != nil)")
        if let s = engine.stats() { logLine(String(format: "timing: holding %.1f ms, breaks %d (last: %.0f ms without catching, %+.0f ms off), speed %+.0f ppm", s.delayMs, s.gaps, s.waitMs, s.offMs, s.speedPpm)) }
        if let a = CFPreferencesCopyAppValue("tone" as CFString, "local.bosekeeper" as CFString) as? [Double], a.count == 6, a.map(Float.init) != tone.v { tone.v = a.map(Float.init) }
    }
    func applicationWillTerminate(_ n: Notification) { engine.stop(); stopKeepAlive(); logLine("stopped") }

    @objc func toggle() {
        enabled.toggle(); UserDefaults.standard.set(enabled, forKey: "enabled"); logLine("enabled=\(enabled)")
        wantSpeaker = true; awaySeconds = 0; nextTry = .distantPast; tick()
    }
    @objc func useNow() {
        enabled = true; UserDefaults.standard.set(true, forKey: "enabled")
        wantSpeaker = true; awaySeconds = 0; nextTry = .distantPast
        if let s = speaker { setDefault(s) } else { askedUntil = Date().addingTimeInterval(60) }
        tick()
    }
}

// Only one copy may run: two would both process the sound. A second one asks the first to show its window, then leaves.
let showNote = Notification.Name("local.bosekeeper.show")
let lockFile = open(NSTemporaryDirectory() + "local.bosekeeper.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
if lockFile >= 0 && flock(lockFile, LOCK_EX | LOCK_NB) != 0 {
    DistributedNotificationCenter.default().postNotificationName(showNote, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}
let app = NSApplication.shared
let keeper = Keeper()
app.delegate = keeper
app.setActivationPolicy(.accessory)
app.run()
