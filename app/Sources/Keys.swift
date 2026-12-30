import AppKit
import Carbon.HIToolbox
import os

/// المفاتيح والبدء والإيقاف فقط، بلا أي كلام. تُقرأ بـ log show --predicate 'subsystem == "com.bakrin.imla"'.
let journal = Logger(subsystem: "com.bakrin.imla", category: "keys")

/// مفتاح الميكروفون 🎤 (‏F5) وضغطتان على Control: الزرّان نفساهما اللذان يفتحان إملاء أبل.
final class Keys {
    var onPress: () -> Void = {}
    /// كتب صاحب الجهاز بيده أو نقر مكانًا آخر.
    var onTouch: () -> Void = {}

    private var hotKey: EventHotKeyRef?
    private var monitors: [Any] = []
    private var downAt = 0.0, tappedAt = 0.0, clean = false

    func start() {
        micKey(true)
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            let keys = Unmanaged<Keys>.fromOpaque(me!).takeUnretainedValue()
            journal.notice("mic key")
            DispatchQueue.main.async { keys.onPress() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_F18), 0, EventHotKeyID(signature: 0x494D4C41, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        watchControl()
    }

    /// يُعاد بعد منح الإذن: المراقبة لا تعمل قبله.
    func watchControl() {
        monitors.forEach(NSEvent.removeMonitor)
        let kinds: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] in self?.see($0) },
            NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] in self?.see($0); return $0 },
        ].compactMap { $0 }
    }

    private func see(_ event: NSEvent) {
        // ما نكتبه نحن يمر من هنا أيضًا.
        if event.type == .keyDown, event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Typer.ours { return }
        if event.type != .flagsChanged, !(event.window is NSPanel), !(event.type == .keyDown && event.keyCode == UInt16(kVK_F18)) { onTouch() }
        guard event.type == .flagsChanged, [kVK_Control, kVK_RightControl].contains(Int(event.keyCode)) else {
            clean = false
            tappedAt = 0
            return
        }
        let held = event.modifierFlags.intersection([.control, .shift, .option, .command, .function])
        if held == .control {
            downAt = event.timestamp
            clean = true
        } else if held.isEmpty, clean, event.timestamp - downAt < 0.35 {
            clean = false
            if event.timestamp - tappedAt < 0.5 {
                tappedAt = 0
                journal.notice("control twice")
                onPress()
            } else {
                tappedAt = event.timestamp
                journal.notice("control once")
            }
        } else {
            clean = false
        }
    }

    /// مفتاح 🎤 يصير لنا ما دام البرنامج يعمل، ويعود لأبل عند إغلاقه. وما حوّله صاحب الجهاز من مفاتيح أخرى يبقى.
    func micKey(_ ours: Bool) {
        let from = 0xC000000CF, to = 0x70000006D
        let text = Self.hidutil(["property", "--get", "UserKeyMapping"])
        let now = (try? PropertyListSerialization.propertyList(from: Data(text.utf8), format: nil)) as? [[String: Any]] ?? []
        var map = now.compactMap { one -> [String: Int]? in
            guard let a = Int("\(one["HIDKeyboardModifierMappingSrc"] ?? "")"), let b = Int("\(one["HIDKeyboardModifierMappingDst"] ?? "")"), a != from else { return nil }
            return ["HIDKeyboardModifierMappingSrc": a, "HIDKeyboardModifierMappingDst": b]
        }
        if ours { map.append(["HIDKeyboardModifierMappingSrc": from, "HIDKeyboardModifierMappingDst": to]) }
        guard let json = try? JSONSerialization.data(withJSONObject: ["UserKeyMapping": map]) else { return }
        _ = Self.hidutil(["property", "--set", String(decoding: json, as: UTF8.self)])
    }

    private static func hidutil(_ args: [String]) -> String {
        let run = Process(), out = Pipe()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        run.arguments = args
        run.standardOutput = out
        guard (try? run.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        run.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// إملاء أبل بالزرّين نفسيهما: يُكتب الكلام مرتين إن بقي يعمل.
    static var appleToo: Bool {
        guard UserDefaults(suiteName: "com.apple.HIToolbox")?.integer(forKey: "AppleDictationAutoEnable") == 1 else { return false }
        let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        guard let one = all?["164"] as? [String: Any] else { return true }
        return (one["enabled"] as? Bool) != false
    }
}
