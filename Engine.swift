import AudioToolbox
import CoreAudio
import Foundation

// Takes what other apps send to the speaker, shapes it, and plays the result on the speaker instead.
final class ToneEngine {
    private var tap = AudioObjectID(kAudioObjectUnknown), agg = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let guard0 = NSLock()
    private(set) var dsp: OpaquePointer?
    private(set) var uidInUse = "", rate = 0.0
    /// Samples between processing a sound and hearing it (Bluetooth is slow), so pictures can match the ears.
    private(set) var lag = 0
    var running: Bool { proc != nil }

    func start(device: AudioDeviceID, uid devUID: String, values: [Float]) -> String? {
        stop()
        var pid = getpid(), me = AudioObjectID(0), z = UInt32(4)
        var p = prop(kAudioHardwarePropertyTranslatePIDToProcessObject)
        AudioObjectGetPropertyData(sys, &p, UInt32(MemoryLayout<pid_t>.size), &pid, &z, &me)
        // Without this exclusion we would capture our own output and feed back.
        guard me != 0 else { return "could not identify this app to the audio system" }
        let d = CATapDescription(excludingProcesses: [me], deviceUID: devUID, stream: 0)
        d.name = "Bose Connect"; d.isPrivate = true; d.muteBehavior = .mutedWhenTapped
        var r = AudioHardwareCreateProcessTap(d, &tap)
        guard r == noErr else { stop(); return "tap failed (\(r))" }
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Bose Connect Tone", kAudioAggregateDeviceUIDKey: "local.bosekeeper.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: devUID, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: devUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        r = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)
        guard r == noErr else { stop(); return "device failed (\(r))" }
        rate = nominalRate(device); uidInUse = devUID; lag = outputLag(device)
        let core = dsp_create(rate); guard0.lock(); dsp = core; guard0.unlock()
        for (i, v) in values.enumerated() { dsp_set(core, Int32(i), v) }
        r = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, nil) { _, input, _, output, _ in
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outs = UnsafeMutableAudioBufferListPointer(output)
            for b in outs { if let m = b.mData { memset(m, 0, Int(b.mDataByteSize)) } }
            // The tap's buffers come after any input the speaker itself has.
            guard let i = ins.last, let im = i.mData?.assumingMemoryBound(to: Float32.self), i.mNumberChannels > 0,
                  let o = outs.first, let om = o.mData?.assumingMemoryBound(to: Float32.self), o.mNumberChannels > 0 else { return }
            let ic = Int(i.mNumberChannels), oc = Int(o.mNumberChannels)
            let n = min(Int(i.mDataByteSize) / 4 / ic, Int(o.mDataByteSize) / 4 / oc)
            guard oc >= 2 else {                       // mono call mode: pass through untouched
                for k in 0..<n { om[k] = ic > 1 ? (im[k*ic] + im[k*ic+1]) * 0.5 : im[k] }
                return
            }
            for k in 0..<n { om[k*oc] = im[k*ic]; om[k*oc+1] = ic > 1 ? im[k*ic+1] : im[k*ic] }
            dsp_process(core, om, om + 1, Int32(oc), Int32(n))
        }
        guard r == noErr, let proc else { stop(); return "processing failed (\(r))" }
        r = AudioDeviceStart(agg, proc)
        guard r == noErr else { stop(); return "start failed (\(r))" }
        return nil
    }
    func stop() {
        if let p = proc { AudioDeviceStop(agg, p); AudioDeviceDestroyIOProcID(agg, p) }
        proc = nil
        if agg != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agg); agg = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
        guard0.lock(); if let d = dsp { dsp_destroy(d); dsp = nil }; guard0.unlock()
    }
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
