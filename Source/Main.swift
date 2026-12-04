import SwiftUI
import AppKit
import CoreAudio

final class MixerModel: ObservableObject {
    @Published var apps: [AudioApp] = []
    @Published var enabled = false
    @Published var volumes: [String: Double] = UserDefaults.standard.dictionary(forKey: "volumes") as? [String: Double] ?? [:]
    @Published var muted: Set<String> = []
    @Published var errors: [String: String] = [:]
    @Published var outputName = "System output"
    @Published var discoveryError: String?
    private var routes: [String: AppAudioRoute] = [:]
    private var output: AudioObjectID = 0
    private var timer: Timer?
    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.bypass() }
    }
    func refresh() {
        do {
            let device = try scalar(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
            if device != output { routes.removeAll(); errors.removeAll(); output = device }
            outputName = (try? stringProperty(device, kAudioObjectPropertyName)) ?? "System output"
            apps = try audioApps(); discoveryError = nil
            let ids = Set(apps.map(\.id))
            for key in Array(routes.keys) where !ids.contains(key) { routes.removeValue(forKey: key) }
            for app in apps where enabled { reconcile(app) }
        } catch { discoveryError = error.localizedDescription }
    }
    func volume(_ id: String) -> Double { volumes[id] ?? 1 }
    func setVolume(_ id: String, _ value: Double) {
        volumes[id] = value; UserDefaults.standard.set(volumes, forKey: "volumes")
        errors.removeValue(forKey: id)
        if let app = apps.first(where: { $0.id == id }) { reconcile(app) }
    }
    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        errors.removeValue(forKey: id)
        if let app = apps.first(where: { $0.id == id }) { reconcile(app) }
    }
    func reconcile(_ app: AudioApp) {
        guard enabled else { return }
        let gain = muted.contains(app.id) ? 0 : Float(volume(app.id))
        if gain == 1 { routes.removeValue(forKey: app.id); errors.removeValue(forKey: app.id); return }
        if let route = routes[app.id], route.processes != app.processes.sorted() { routes.removeValue(forKey: app.id) }
        if let route = routes[app.id] { route.setGain(gain); return }
        guard errors[app.id] == nil else { return }
        do { routes[app.id] = try AppAudioRoute(processes: app.processes, device: output, gain: gain) }
        catch { errors[app.id] = error.localizedDescription }
    }
    func toggleEnabled() {
        if enabled { bypass() } else { enabled = true; errors.removeAll(); refresh() }
    }
    func bypass() { enabled = false; routes.removeAll(); errors.removeAll() }
    func reset() { volumes = [:]; muted = []; UserDefaults.standard.removeObject(forKey: "volumes"); routes.removeAll(); errors.removeAll() }
    func retry() { routes.removeAll(); errors.removeAll(); refresh() }
}

struct MixerView: View {
    @ObservedObject var model: MixerModel
    @State private var search = ""
    var filtered: [AudioApp] { model.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "slider.vertical.3").font(.system(size: 26, weight: .medium)).foregroundStyle(.mint)
                    .frame(width: 48, height: 48).background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Volume Mixer").font(.system(size: 23, weight: .semibold, design: .rounded))
                    Text("A little more balance.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: model.toggleEnabled) {
                    Label(model.enabled ? "On" : "Bypassed", systemImage: "power")
                        .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                        .background(model.enabled ? Color.mint.opacity(0.18) : Color.white.opacity(0.07), in: Capsule())
                }.buttonStyle(.plain).foregroundStyle(model.enabled ? .mint : .secondary)
                    .help("Bypass restores normal app audio immediately")
            }.padding(24)
            HStack {
                Image(systemName: "hifispeaker.fill").foregroundStyle(.mint)
                Text(model.outputName).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer()
                Text("SYSTEM OUTPUT").font(.system(size: 9, weight: .semibold)).tracking(1.3).foregroundStyle(.secondary)
            }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 24)
            if !model.enabled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your apps, at your levels.").font(.system(size: 15, weight: .semibold))
                    Text("Enable the mixer, then adjust an app. macOS will ask for System Audio Recording permission. Audio stays on your Mac and is never saved.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Enable mixer", action: model.toggleEnabled).buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.mint.opacity(0.06), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 24).padding(.top, 16)
            }
            HStack {
                Text("APPLICATIONS").font(.system(size: 10, weight: .semibold)).tracking(1.7).foregroundStyle(.secondary)
                Spacer()
                Text("\(model.apps.count) available").font(.system(size: 11)).foregroundStyle(.tertiary)
            }.padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 12)
            if model.apps.count > 5 {
                TextField("Find an app", text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 24).padding(.bottom, 10)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    if let error = model.discoveryError { Text(error).font(.caption).foregroundStyle(.orange) }
                    if filtered.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "waveform").font(.system(size: 30)).foregroundStyle(.mint.opacity(0.6))
                            Text(search.isEmpty ? "Play something to get started" : "No matching apps").font(.system(size: 14, weight: .medium))
                            Text("Apps appear when they connect to macOS audio.").font(.system(size: 12)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity).padding(.vertical, 35)
                    }
                    ForEach(filtered) { app in AppRow(app: app, model: model) }
                }.padding(.horizontal, 24).padding(.bottom, 16)
            }.frame(minHeight: 180, maxHeight: .infinity)
            Divider().opacity(0.4)
            HStack {
                Button("Reset levels", action: model.reset)
                Spacer()
                Button { model.retry() } label: { Image(systemName: "arrow.clockwise") }.help("Refresh apps and retry audio routes")
                Button { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!) } label: { Image(systemName: "gearshape") }.help("Open audio privacy settings")
                Button { model.bypass(); NSApp.terminate(nil) } label: { Image(systemName: "rectangle.portrait.and.arrow.right") }.help("Quit and restore normal audio")
            }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 440, height: 620)
        .background(Color(red: 0.065, green: 0.078, blue: 0.095))
        .preferredColorScheme(.dark)
    }
}
struct AppRow: View {
    let app: AudioApp
    @ObservedObject var model: MixerModel
    var muted: Bool { model.muted.contains(app.id) }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 30, height: 30) }
                else { Image(systemName: "app.fill").font(.system(size: 28)).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(model.errors[app.id] != nil ? Color.orange : app.playing ? Color.mint : Color.gray).frame(width: 4, height: 4)
                        Text(model.errors[app.id] != nil ? "Needs attention" : app.playing ? "Audio active" : "Ready").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(muted ? "Muted" : "\(Int((model.volume(app.id) * 100).rounded()))%")
                    .font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(muted ? .secondary : .primary)
                Button { model.toggleMute(app.id) } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 24, height: 24)
                }.buttonStyle(.plain).foregroundStyle(muted ? .orange : .secondary).disabled(!model.enabled)
                    .accessibilityLabel(muted ? "Unmute \(app.name)" : "Mute \(app.name)")
            }
            Slider(value: Binding(get: { model.volume(app.id) }, set: { model.setVolume(app.id, $0) }), in: 0...1)
                .tint(muted ? .gray : .mint).disabled(!model.enabled).accessibilityLabel("\(app.name) volume")
            if let error = model.errors[app.id] {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    let model = MixerModel()
    let popover = NSPopover()
    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "Volume Mixer")
            button.target = self; button.action = #selector(toggle)
        }
        popover.contentSize = NSSize(width: 440, height: 620)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MixerView(model: model))
        toggle()
    }
    @objc func toggle() {
        if popover.isShown { popover.performClose(nil) }
        else if let button = statusItem.button { NSApp.activate(ignoringOtherApps: true); popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }
    func applicationWillTerminate(_ notification: Notification) { model.bypass() }
}
@main struct VolumeMixer {
    static func main() {
        if CommandLine.arguments.contains("--diagnose") {
            do {
                let device = try scalar(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
                print("Output: \(try stringProperty(device, kAudioObjectPropertyName))")
                for app in try audioApps() { print("\(app.name): \(app.processes.count) process(es), active=\(app.playing)") }
            } catch { print(error.localizedDescription); exit(1) }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
