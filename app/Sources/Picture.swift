import AppKit
import SwiftUI

/// صور النوافذ للشرح بلا فتحها: `imla --picture مجلد`.
func pictures(_ folder: String, _ language: String) {
    let was = Prefs.language
    Prefs.language = language
    defer { Prefs.language = was }
    let languages = Languages()
    let state = SettingsState(languages)
    state.mic = true
    state.typing = true
    state.login = true
    save(SettingsView(state: state, languages: languages), NSSize(width: 500, height: 690), folder + "/settings.png")
    save(SettingsView.Picker(languages: languages) {}.environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight), NSSize(width: 400, height: 460), folder + "/languages.png")
    let live = Live()
    live.level = 0.6
    save(DotView(live: live), NSSize(width: 84, height: 84), folder + "/dot.png")
    live.settled = true
    live.level = 0
    save(DotView(live: live), NSSize(width: 84, height: 84), folder + "/ready-dot.png")
    live.step = .done
    save(DotView(live: live), NSSize(width: 84, height: 84), folder + "/done-dot.png")
}

private func save(_ view: some View, _ size: NSSize, _ path: String) {
    let host = NSHostingView(rootView: view)
    let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size), styleMask: path.hasSuffix("dot.png") ? [.borderless] : [.titled], backing: .buffered, defer: false)
    if path.hasSuffix("dot.png") { window.backgroundColor = .clear; window.isOpaque = false }
    window.contentView = host
    window.orderBack(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: image)
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    window.orderOut(nil)
}
