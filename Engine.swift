import AudioToolbox
import CoreAudio
import Foundation

// Takes what other apps send to the speaker, shapes it, and plays the result on the speaker instead.
//
// Two callbacks, joined by a relay (relay.c). One catches sound from a device holding only the tap, the other plays on
// the speaker itself. Putting both in one device is simpler, but then macOS holds the caught sound back by the
// speaker's whole Bluetooth delay, a quarter of a second that video players cannot know about, and lips fall behind.
final class ToneEngine {
    private var tap = AudioObjectID(kAudioObjectUnknown), agg = AudioObjectID(kAudioObjectUnknown), speaker = AudioObjectID(kAudioObjectUnknown)
    private var catcher: AudioDeviceIOProcID?, player: AudioDeviceIOProcID?
    private var relay: OpaquePointer?, caughtRate = 0.0
    private var seen = RelayStats(), stuck = 0, watched: [(AudioObjectID, AudioObjectPropertyListenerBlock)] = []
    private let guard0 = NSLock()
    private(set) var dsp: OpaquePointer?
    private(set) var uidInUse = "", rate = 0.0
    /// Samples between processing a sound and hearing it (Bluetooth is slow), so pictures can match the ears.
    private(set) var lag = 0
    /// Called on the main thread when the speaker or the tap changes sample rate, as it does for calls.
    var rateChanged: (() -> Void)?
    /// For tests only: sees each finished buffer on the audio thread, with the time its first sample is due at the speaker.
    var watch: ((UnsafePointer<Float32>, Int, Int, Double) -> Void)?
    var running: Bool { player != nil }

    /// `only` limits the engine to certain processes and leaves their own sound on. Used by the timing test.
    func start(device: AudioDeviceID, uid devUID: String, values: [Float], only: [AudioObjectID]? = nil) -> String? {
        stop()
        var pid = getpid(), me = AudioObjectID(0), z = UInt32(4)
        var p = prop(kAudioHardwarePropertyTranslatePIDToProcessObject)
        AudioObjectGetPropertyData(sys, &p, UInt32(MemoryLayout<pid_t>.size), &pid, &z, &me)
        // Without this exclusion we would capture our own output and feed back.
        guard me != 0 || only != nil else { return "could not identify this app to the audio system" }
        let d = only.map { CATapDescription(processes: $0, deviceUID: devUID, stream: 0) } ?? CATapDescription(excludingProcesses: [me], deviceUID: devUID, stream: 0)
        d.name = "Bose Connect"; d.isPrivate = true; d.muteBehavior = only == nil ? .mutedWhenTapped : .unmuted
        var r = AudioHardwareCreateProcessTap(d, &tap)
        guard r == noErr else { stop(); return "tap failed (\(r))" }
        let desc: [String: Any] = [                // the tap alone: see the note at the top
            kAudioAggregateDeviceNameKey: "Bose Connect Tone", kAudioAggregateDeviceUIDKey: "local.bosekeeper.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: false,     // keep catching while nothing plays
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        r = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)
        guard r == noErr else { stop(); return "device failed (\(r))" }
        var b = prop(kAudioDevicePropertyBufferFrameSize), frames = UInt32(128)      // small catches leave room for spare sound
        AudioObjectSetPropertyData(agg, &b, 0, nil, 4, &frames)
        speaker = device; rate = nominalRate(device); caughtRate = nominalRate(agg); uidInUse = devUID; lag = outputLag(device)
        let core = dsp_create(rate); guard0.lock(); dsp = core; guard0.unlock()
        for (i, v) in values.enumerated() { dsp_set(core, Int32(i), v) }
        let relay = relay_create(caughtRate, rate), watch = watch, inRate = caughtRate
        self.relay = relay; seen = RelayStats(); stuck = 0

        // Both blocks run on real-time threads: no locks, no allocation, nothing that can wait.
        r = AudioDeviceCreateIOProcIDWithBlock(&catcher, agg, nil) { _, input, time, _, _ in
            guard let i = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last,
                  let im = i.mData?.assumingMemoryBound(to: Float32.self), i.mNumberChannels > 0 else { return }
            let c = Int32(i.mNumberChannels), n = Int32(i.mDataByteSize) / 4 / c
            let at = time.pointee.mFlags.contains(.hostTimeValid) ? relay_seconds(time.pointee.mHostTime) : relay_seconds(mach_absolute_time()) - Double(n) / inRate
            relay_write(relay, im, c, n, at)
        }
        guard r == noErr, let catcher else { stop(); return "catching failed (\(r))" }
        r = AudioDeviceCreateIOProcIDWithBlock(&player, device, nil) { now, _, _, output, due in
            let outs = UnsafeMutableAudioBufferListPointer(output)
            for b in outs { if let m = b.mData { memset(m, 0, Int(b.mDataByteSize)) } }
            guard let o = outs.first, let om = o.mData?.assumingMemoryBound(to: Float32.self), o.mNumberChannels > 0 else { return }
            let c = Int32(o.mNumberChannels), n = Int32(o.mDataByteSize) / 4 / c
            _ = relay_read(relay, om, c, n, relay_seconds(now.pointee.mFlags.contains(.hostTimeValid) ? now.pointee.mHostTime : mach_absolute_time()))
            // Shaped here, on the way out, so the drawing history runs in step with the speaker even through silence.
            if c >= 2 { dsp_process(core, om, om + 1, c, n) }          // mono call mode passes through untouched
            watch?(om, Int(c), Int(n), relay_seconds(due.pointee.mHostTime))
        }
        guard r == noErr, let player else { stop(); return "processing failed (\(r))" }
        r = AudioDeviceStart(device, player)                          // first, so it is ready when the apps are muted
        guard r == noErr else { stop(); return "start failed (\(r))" }
        r = AudioDeviceStart(agg, catcher)
        guard r == noErr else { stop(); return "catching start failed (\(r))" }
        for id in [device, agg] {
            let tell: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.rateChanged?() }
            var q = prop(kAudioDevicePropertyNominalSampleRate)
            if AudioObjectAddPropertyListenerBlock(id, &q, .main, tell) == noErr { watched.append((id, tell)) }
        }
        return nil
    }
    func stop() {
        for (id, tell) in watched { var q = prop(kAudioDevicePropertyNominalSampleRate); AudioObjectRemovePropertyListenerBlock(id, &q, .main, tell) }
        watched = []
        if let c = catcher { AudioDeviceStop(agg, c); AudioDeviceDestroyIOProcID(agg, c) }          // first, so the apps are heard again
        if let p = player { AudioDeviceStop(speaker, p); AudioDeviceDestroyIOProcID(speaker, p) }
        catcher = nil; player = nil
        if agg != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agg); agg = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
        speaker = AudioObjectID(kAudioObjectUnknown)
        if let r = relay { relay_destroy(r); relay = nil }
        guard0.lock(); if let d = dsp { dsp_destroy(d); dsp = nil }; guard0.unlock()
    }
    /// Still the right setup for this speaker? A reconnect or a call changes the device or its rate.
    func fits(_ device: AudioDeviceID, uid: String) -> Bool {
        running && speaker == device && uidInUse == uid && rate == nominalRate(device) && caughtRate == nominalRate(agg)
    }
    /// Call every few seconds. The Bluetooth delay can change by 100 ms while playing, and the pictures must follow.
    func followLag() { let l = outputLag(speaker); if running, l != lag { guard0.lock(); lag = l; guard0.unlock() } }
    /// Call every few seconds. True once either callback has stood still for two checks, when the apps may be muted for nothing.
    func stalled() -> Bool {
        guard let s = stats() else { return false }
        stuck = s.caught == seen.caught || s.played == seen.played ? stuck + 1 : 0; seen = s
        return stuck >= 2
    }
    func stats() -> RelayStats? { relay.map { relay_stats($0) } }
    func set(_ i: Int, _ v: Float) { if let d = dsp { dsp_set(d, Int32(i), v) } }
    /// Newest output samples for drawing, or nil when shaping is not running.
    func recent(_ n: Int) -> [Float]? {
        guard0.lock(); defer { guard0.unlock() }              // drawing reads from another thread
        guard let d = dsp else { return nil }
        var a = [Float](repeating: 0, count: n)
        a.withUnsafeMutableBufferPointer { dsp_recent(d, $0.baseAddress!, Int32(n), Int32(max(0, lag - n/2))) }
        return a
    }
    func peakIn() -> Float { dsp.map { dsp_peak($0, 0) } ?? 0 }
    func peakOut() -> Float { dsp.map { dsp_peak($0, 1) } ?? 0 }
}

private func volumeAddress() -> AudioObjectPropertyAddress { .init(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain) }
func readVolume(_ id: AudioDeviceID) -> Float? {
    var p = volumeAddress(), v: Float32 = 0, z = UInt32(4)
    return AudioObjectHasProperty(id, &p) && AudioObjectGetPropertyData(id, &p, 0, nil, &z, &v) == noErr ? v : nil
}
func writeVolume(_ id: AudioDeviceID, _ x: Float) { var p = volumeAddress(), v = Float32(max(0, min(1, x))); AudioObjectSetPropertyData(id, &p, 0, nil, 4, &v) }
func outputLag(_ id: AudioDeviceID) -> Int {
    func out(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> Int {
        var p = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), v: UInt32 = 0, z = UInt32(4)
        return AudioObjectGetPropertyData(o, &p, 0, nil, &z, &v) == noErr ? Int(v) : 0
    }
    var p = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), z: UInt32 = 0, stream = 0
    if AudioObjectGetPropertyDataSize(id, &p, 0, nil, &z) == noErr, z >= 4 {
        var ids = [AudioObjectID](repeating: 0, count: Int(z)/4)
        if AudioObjectGetPropertyData(id, &p, 0, nil, &z, &ids) == noErr {
            var q = prop(kAudioStreamPropertyLatency), v: UInt32 = 0, y = UInt32(4)
            if AudioObjectGetPropertyData(ids[0], &q, 0, nil, &y, &v) == noErr { stream = Int(v) }
        }
    }
    return out(id, kAudioDevicePropertyLatency) + out(id, kAudioDevicePropertySafetyOffset) + out(id, kAudioDevicePropertyBufferFrameSize) + stream
}
func nominalRate(_ id: AudioDeviceID) -> Double {
    var p = prop(kAudioDevicePropertyNominalSampleRate), v = 0.0, z = UInt32(8)
    return AudioObjectGetPropertyData(id, &p, 0, nil, &z, &v) == noErr ? v : 48000
}
/// True when an app other than this one is playing sound.
func othersPlaying() -> Bool {
    var p = prop(kAudioHardwarePropertyProcessObjectList), z: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(sys, &p, 0, nil, &z) == noErr else { return false }
    var ids = [AudioObjectID](repeating: 0, count: Int(z) / 4)
    guard AudioObjectGetPropertyData(sys, &p, 0, nil, &z, &ids) == noErr else { return false }
    return ids.contains { u32($0, kAudioProcessPropertyIsRunningOutput) != 0 && u32($0, kAudioProcessPropertyPID) != UInt32(getpid()) }
}
