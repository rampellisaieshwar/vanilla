import AppKit
import Carbon

// The helper only holds one registered shortcut while the main app is closed.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let target = (0..<4).reduce(Bundle.main.bundleURL) { url, _ in url.deletingLastPathComponent() }
let identifier = "io.github.rampellisaieshwar.vanilla"
var hot: EventHotKeyRef?
var launching = false

func updateShortcut() {
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        .contains { !$0.isTerminated && $0.activationPolicy == .regular }
    if running || launching {
        if let key = hot { UnregisterEventHotKey(key); hot = nil }
    } else if hot == nil {
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: 0x56414E49, id: 1),
                            GetApplicationEventTarget(), 0, &hot)
    }
}

func launchVanilla() {
    guard !launching, hot != nil else { return }
    guard Bundle(url: target)?.bundleIdentifier == identifier else { app.terminate(nil); return }
    launching = true
    updateShortcut()
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.arguments = ["--listen"]
    NSWorkspace.shared.openApplication(at: target, configuration: config) { _, error in
        DispatchQueue.main.async {
            launching = false
            if error != nil { NSSound.beep() }
            updateShortcut()
        }
    }
}

var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
    DispatchQueue.main.async { launchVanilla() }
    return noErr
}, 1, &event, nil, nil)
for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
    NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
        if (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == identifier {
            updateShortcut()
        }
    }
}
updateShortcut()
app.run()
