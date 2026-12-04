import AppKit
import CoreAudio

struct AudioFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
func check(_ status: OSStatus, _ operation: String) throws {
    guard status == noErr else { throw AudioFailure(message: "\(operation) failed (\(status)). Check System Settings → Privacy & Security → Screen & System Audio Recording, then retry.") }
}
func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
func scalar<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) throws -> T {
    var a = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
    try check(AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value), "Reading audio property")
    return value
}
func stringProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
    var a = address(selector), value: Unmanaged<CFString>? = nil, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    try check(AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value), "Reading audio name")
    return value?.takeRetainedValue() as String? ?? "Unknown"
}
func objectList(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> [AudioObjectID] {
    var a = address(selector, scope), size: UInt32 = 0
    try check(AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size), "Finding audio objects")
    var values = [AudioObjectID](repeating: 0, count: Int(size)/MemoryLayout<AudioObjectID>.size)
    if size > 0 { try check(AudioObjectGetPropertyData(id, &a, 0, nil, &size, &values), "Reading audio objects") }
    return values
}
struct AudioApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    var processes: [AudioObjectID]
    var playing: Bool
}
func audioApps() throws -> [AudioApp] {
    var groups: [String: AudioApp] = [:]
    for object in try objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
        guard let pid: pid_t = try? scalar(object, kAudioProcessPropertyPID, pid_t(0)), pid != getpid() else { continue }
        let running = NSRunningApplication(processIdentifier: pid)
        let active = (try? scalar(object, kAudioProcessPropertyIsRunningOutput, UInt32(0))) == 1
        var bundleURL = running?.bundleURL
        // Audio services often live inside the main app's Helpers directory.
        if let path = bundleURL?.path, let range = path.range(of: ".app/") { bundleURL = URL(fileURLWithPath: String(path[..<range.lowerBound]) + ".app") }
        let bundle = bundleURL.flatMap(Bundle.init(url:))
        let id = bundle?.bundleIdentifier ?? running?.bundleIdentifier ?? (try? stringProperty(object, kAudioProcessPropertyBundleID)) ?? "pid.\(pid)"
        guard active || running?.activationPolicy == .regular || bundleURL != nil else { continue }
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? running?.localizedName ?? id
        if var old = groups[id] { old.processes.append(object); old.playing = old.playing || active; groups[id] = old }
        else { groups[id] = AudioApp(id: id, name: name, icon: bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? running?.icon, processes: [object], playing: active) }
    }
    return groups.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}
final class AppAudioRoute {
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var io: AudioDeviceIOProcID?
    private var render: OpaquePointer?
    let processes: [AudioObjectID]
    init(processes: [AudioObjectID], device: AudioObjectID, gain: Float) throws {
        self.processes = processes.sorted()
        do {
            let uid = try stringProperty(device, kAudioDevicePropertyDeviceUID)
            let streams = try objectList(device, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var totalChannels: UInt32 = 0
            for stream in streams {
                let format = try scalar(stream, kAudioStreamPropertyVirtualFormat, AudioStreamBasicDescription())
                guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { throw AudioFailure(message: "This output format is unsupported. Choose a stereo output in macOS Sound settings.") }
                totalChannels += format.mChannelsPerFrame
            }
            guard totalChannels == 2 else { throw AudioFailure(message: "This version supports stereo outputs. Choose your Mac speakers or stereo headphones, then retry.") }
            let desc = CATapDescription(stereoMixdownOfProcesses: processes)
            desc.name = "Volume Mixer app audio"
            desc.isPrivate = true
            desc.muteBehavior = .mutedWhenTapped
            try check(AudioHardwareCreateProcessTap(desc, &tap), "Creating app audio tap")
            let format = try scalar(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription())
            guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32, format.mChannelsPerFrame == 2 else { throw AudioFailure(message: "The app's audio format is unsupported.") }
            let config: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Volume Mixer (private)",
                kAudioAggregateDeviceUIDKey: "local.volume-mixer.\(UUID().uuidString)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: true,
                kAudioAggregateDeviceMainSubDeviceKey: uid,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
                kAudioAggregateDeviceTapAutoStartKey: true
            ]
            try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate), "Creating audio route")
            guard let state = MixerRenderCreate(gain) else { throw AudioFailure(message: "Unable to allocate audio state.") }
            render = state
            try check(MixerInstallRender(aggregate, state, &io), "Connecting audio route")
            try check(MixerUseTapOnly(aggregate, io), "Selecting app audio stream")
            try check(AudioDeviceStart(aggregate, io), "Starting audio route")
        } catch { stop(); throw error }
    }
    func setGain(_ gain: Float) { if let render { MixerRenderSetGain(render, gain) } }
    func peak() -> Float { render.map { MixerRenderPeak($0) } ?? 0 }
    func stop() {
        if let io { AudioDeviceStop(aggregate, io); AudioDeviceDestroyIOProcID(aggregate, io); self.io = nil }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
        if let render { MixerRenderDestroy(render); self.render = nil }
    }
    deinit { stop() }
}
