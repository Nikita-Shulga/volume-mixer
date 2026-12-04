import AppKit
import CoreAudio
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var mixer: Mixer!
    private var hosting: NSHostingController<MixerView>!

    func applicationDidFinishLaunching(_ notification: Notification) {
        mixer = Mixer()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "Volume Mixer")
            image?.isTemplate = true
            button.image = image
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        popover.behavior = .transient
        popover.animates = true
        hosting = NSHostingController(rootView: MixerView(mixer: mixer))
        // Let the popover follow the SwiftUI content's size, so it stays anchored under the
        // menu bar icon when rows or the permission banner appear.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        mixer.ensurePermission()
        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.togglePopover(nil) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        mixer?.shutdown()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = statusItem.button {
            mixer.ensurePermission()   // picks up a permission granted in System Settings
            // Size the popover for its current content *before* showing it.
            hosting.view.layoutSubtreeIfNeeded()
            popover.contentSize = hosting.view.fittingSize
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

// Note: taps and aggregate devices are created as *private*, so Core Audio removes them
// automatically if this process exits or crashes — apps always get their normal sound back.
// Diagnostic: `VolumeMixer --list` prints the apps currently known to Core Audio and exits.
if CommandLine.arguments.contains("--list") {
    let mixer = Mixer()
    print("Output device: \(mixer.outputDeviceName)")
    for entry in mixer.entries {
        print("\(entry.isPlaying ? "▶︎" : " ") \(entry.name)  [\(entry.id)]  volume=\(entry.volume) muted=\(entry.isMuted)")
    }
    if mixer.entries.isEmpty { print("(no apps playing audio)") }
    exit(0)
}

// Diagnostic: `VolumeMixer --selftest <outfile>` routes a running `afplay` through a tap at 50%
// and records the measured input/output peak levels.
if let i = CommandLine.arguments.firstIndex(of: "--selftest"), i + 1 < CommandLine.arguments.count {
    var log = ""
    let objects = AudioObjectID.systemObject.readObjectList(kAudioHardwarePropertyProcessObjectList).filter { obj in
        guard let pid = obj.processPID else { return false }
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, 256)
        return String(cString: buffer) == "afplay"
    }
    log += "afplay process objects: \(objects)\n"
    do {
        let tap = try AppTap(processObjects: objects, name: "selftest")
        tap.gain = 0.5
        guard let uid = AudioObjectID.defaultOutputDevice?.deviceUID else { throw CoreAudioError(status: -1, context: "no device") }
        try tap.start(outputDeviceUID: uid)
        for _ in 0..<20 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let p = tap.debugPeaks
            log += String(format: "in=%.4f out=%.4f\n", p.input, p.output)
        }
        tap.invalidate()
    } catch {
        log += "error: \(error)\n"
    }
    try? log.write(toFile: CommandLine.arguments[i + 1], atomically: true, encoding: .utf8)
    exit(0)
}

// Diagnostic: `VolumeMixer --test-mute <app id> <seconds> <outfile>` mutes one app (in memory only,
// saved settings are untouched) for a while and logs what it sees, then restores it.
if let i = CommandLine.arguments.firstIndex(of: "--test-mute"), i + 3 < CommandLine.arguments.count {
    let id = CommandLine.arguments[i + 1]
    let seconds = Double(CommandLine.arguments[i + 2]) ?? 10
    let mixer = Mixer(persist: false)
    mixer.setMuted(true, for: id)
    var log = "muted \(id) for \(seconds)s\n"
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        if let e = mixer.entries.first(where: { $0.id == id }) {
            log += String(format: "%.2f playing=%@ muted=%@ error=%@\n", end.timeIntervalSinceNow,
                          e.isPlaying ? "yes" : "no", e.isMuted ? "yes" : "no", mixer.lastError ?? "-")
        }
    }
    mixer.shutdown()
    try? log.write(toFile: CommandLine.arguments[i + 3], atomically: true, encoding: .utf8)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
