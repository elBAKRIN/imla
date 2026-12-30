import AppKit
import Carbon.HIToolbox

/// يكتب النص في الخانة المفتوحة كأنه من لوحة المفاتيح، في أي برنامج.
enum Typer {
    /// علامة على مفاتيحنا، لتُعرف من مفاتيح صاحب الجهاز.
    static let ours: Int64 = 0x494D4C41

    static var allowed: Bool { AXIsProcessTrusted() }

    static func ask() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private static let queue = DispatchQueue(label: "imla.typer", qos: .userInteractive)

    static func put(_ back: Int, _ text: String) {
        queue.async {
            let source = CGEventSource(stateID: .privateState)
            for i in 0..<max(0, back) {
                press(source, CGKeyCode(kVK_Delete), nil)
                if i % 8 == 7 { usleep(4000) }
            }
            if back > 0 { usleep(4000) }
            for part in parts(text) {
                press(source, 0, part)
                usleep(6000)
            }
        }
    }

    private static func press(_ source: CGEventSource?, _ key: CGKeyCode, _ text: [UniChar]?) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: ours)
            if down, let text { text.withUnsafeBufferPointer { event.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress) } }
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// 20 حرفًا على الأكثر في المرة، بلا قطع حرف عن حركته.
    static func parts(_ text: String) -> [[UniChar]] {
        var all: [[UniChar]] = [], now: [UniChar] = []
        for c in text {
            let units = Array(String(c).utf16)
            if now.count + units.count > 18 { all.append(now); now = [] }
            now += units
        }
        if !now.isEmpty { all.append(now) }
        return all
    }
}
