import AppKit
import AVFoundation
import Combine
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = Engine.shared
    private let mic = Mic()
    private lazy var demo = CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--demo" ? DemoMic(CommandLine.arguments[2]) : nil
    private var source: Sound { demo ?? mic }
    private let keys = Keys()
    private let dot = DotPanel()
    private let languages = Languages()
    private let typist = Typist()
    private lazy var settings = SettingsWindow(languages)
    private var item: NSStatusItem!
    private var on = false
    private var heardAt = Date()
    private var hearing: [String] = []
    private var voiceAt = Date()
    private var floor: Float = -40 // هدوء المكان
    private var quiet: Timer?
    private var last = ""
    private var bag = Set<AnyCancellable>()
    /// بلاه يُبطئ النظام برنامجًا بلا نافذة فيتأخر النص.
    private var awake: NSObjectProtocol?

    func applicationDidFinishLaunching(_: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        icon()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        engine.load(languages.ready)
        languages.onChange = { [weak self] in if let self { engine.load(languages.ready) } }
        engine.onCommit = { words in DispatchQueue.main.async { self.commit(words) } }
        engine.onPartial = { words in DispatchQueue.main.async { self.partial(words) } }
        source.onSound = { pcm, db in
            self.engine.push(pcm)
            DispatchQueue.main.async { self.sound(db) }
        }
        typist.put = { [weak self] back, text in self?.put(back, text) }
        keys.onPress = { self.toggle() }
        keys.onTouch = { if self.on { self.typist.touched() } }
        keys.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            if self?.on == true { self?.typist.touched() }
        }
        dot.live.stop = { self.stop() }
        settings.state.toggle = { self.toggle() }
        settings.state.$typing.removeDuplicates().sink { ok in if ok { self.keys.watchControl() } }.store(in: &bag)

        settings.state.look()
        if CommandLine.arguments.last == "--settings" || !settings.state.works { settings.show() }
        if demo != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.toggle() } }
    }

    func applicationWillTerminate(_: Notification) { keys.micKey(false) }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        settings.show()
        return true
    }

    private func icon() {
        item.button?.image = NSImage(systemSymbolName: on ? "mic.fill" : "mic", accessibilityDescription: t("إملاء", "Imla"))
        item.button?.contentTintColor = on ? .systemRed : nil
    }

    // MARK: الإملاء

    private func toggle() {
        journal.notice("toggle, was on: \(self.on)")
        on ? stop() : start()
    }

    private func start() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case _ where demo != nil: break
        case .notDetermined:
            return AVCaptureDevice.requestAccess(for: .audio) { ok in if ok { DispatchQueue.main.async { self.start() } } }
        default: return settings.show()
        }
        guard !languages.ready.isEmpty else { return settings.show() }
        on = true
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "dictation") }
        icon()
        last = ""
        hearing = []
        heardAt = Date()
        typist.start()
        dot.live.step = .listening
        dot.live.settled = false
        dot.live.level = 0
        dot.show()
        Chime.start()
        engine.start(langs: languages.ready, words: Prefs.words) { problem in
            guard let problem else { return }
            DispatchQueue.main.async { self.fail(problem) }
        }
        do { try source.start() } catch { return fail(error.localizedDescription) }
        // ميكروفون نُسي مفتوحًا يُغلق وحده.
        quiet = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            if let self, Date().timeIntervalSince(self.heardAt) > 30 { journal.notice("quiet"); self.stop() }
        }
    }

    private func stop() {
        guard on else { return }
        on = false
        quiet?.invalidate()
        icon()
        if dot.live.settled { dot.live.settled = false }
        dot.live.step = .finishing
        dot.live.level = 0
        // آخر الكلمة ما زال في الطريق من الميكروفون حين يضغط صاحبها.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.end() }
    }

    private func end() {
        guard !on else { return }
        source.stop()
        Chime.stop()
        engine.finish {
            DispatchQueue.main.async {
                guard !self.on else { return }
                self.typist.finish()
                self.rest()
                if self.last.isEmpty { return self.dot.hide() }
                if Typer.allowed || self.settings.field != nil { return self.done() }
                self.copyLast()
                self.say(t("نسختُ كلامك، الصقه بـ ⌘V. ليُكتب وحده اسمح لـ«إملاء» بالكتابة.", "Copied: paste with ⌘V. To have it typed for you, allow Imla to type."))
                self.settings.show()
            }
        }
    }

    private func fail(_ why: String) {
        on = false
        quiet?.invalidate()
        source.stop()
        rest()
        icon()
        say(why)
    }

    private func rest() {
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    /// كُتب الكلام كله: خضراء لحظة ثم تختفي.
    private func done() {
        dot.live.step = .done
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if self.dot.live.step == .done { self.dot.hide() } }
    }

    private func say(_ note: String) {
        dot.live.note = note
        dot.live.step = .note
        dot.show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if self.dot.live.step == .note { self.dot.hide() } }
    }

    private func put(_ back: Int, _ text: String) {
        if let field = settings.field {
            let at = field.selectedRange(), all = field.string as NSString
            var from = at.location
            for _ in 0..<back where from > 0 { from = all.rangeOfComposedCharacterSequence(at: from - 1).location }
            field.insertText(text, replacementRange: NSRange(location: from, length: at.location + at.length - from))
        } else if Typer.allowed {
            Typer.put(back, text)
        }
    }

    private func commit(_ words: [String]) {
        heardAt = Date()
        last += (last.isEmpty ? "" : " ") + words.joined()
        hearing = []
        typist.commit(words)
        settle()
    }

    private func partial(_ words: [String]) {
        if words != hearing { heardAt = Date(); hearing = words }
        typist.hear(words, at: Date().timeIntervalSinceReferenceDate)
        settle()
    }

    /// خضراء حين لا يبقى كلام يُسمع ولا يُضبط.
    private func settle() {
        guard on else { return }
        let now = !last.isEmpty && hearing.isEmpty && Date().timeIntervalSince(voiceAt) > 0.4
        if now != dot.live.settled { dot.live.settled = now }
    }

    private func sound(_ db: Float) {
        guard on else { return }
        // صوت أعلى من هدوء المكان: كلام بدأ ولم تُعرف كلماته بعد.
        floor = min(floor + 0.02, max(db, -70))
        if db > floor + 15 { voiceAt = Date() }
        settle()
        // على درجات: لا تُرسم الدائرة مع كل همسة.
        let level = CGFloat((min(max((db + 55) / 40, 0), 1) * 8).rounded() / 8)
        if level != dot.live.level { dot.live.level = level }
    }

    // MARK: القائمة

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.userInterfaceLayoutDirection = arabic ? .rightToLeft : .leftToRight
        add(menu, on ? t("أوقف الإملاء", "Stop dictation") : t("ابدأ الإملاء", "Start dictation"), #selector(tapToggle))
        if !last.isEmpty { add(menu, t("انسخ آخر ما قلته", "Copy what I last said"), #selector(copyLast)) }
        menu.addItem(.separator())
        for lang in languages.chosen {
            let variants = Catalog.variants(lang)
            let one = add(menu, Catalog.name(lang) + (variants.count > 1 ? " · " + Catalog.variant(lang) : ""), #selector(openSettings))
            guard variants.count > 1 else { continue }
            let list = NSMenu()
            list.userInterfaceLayoutDirection = menu.userInterfaceLayoutDirection
            for code in variants {
                let v = add(list, Catalog.variant(code), #selector(pick))
                v.representedObject = [lang, code]
                v.state = code == lang ? .on : .off
            }
            one.action = nil
            one.submenu = list
        }
        menu.addItem(.separator())
        add(menu, t("الإعدادات…", "Settings…"), #selector(openSettings))
        add(menu, t("إغلاق «إملاء»", "Quit Imla"), #selector(quit))
    }

    @discardableResult private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let one = NSMenuItem(title: title, action: action, keyEquivalent: "")
        one.target = self
        menu.addItem(one)
        return one
    }

    @objc private func tapToggle() { toggle() }
    @objc private func openSettings() { settings.show() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func pick(_ one: NSMenuItem) { if let c = one.representedObject as? [String] { languages.change(c[0], to: c[1]) } }
    @objc private func copyLast() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(last, forType: .string)
    }
}

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--file" {
    tryFiles(Array(CommandLine.arguments.dropFirst(2)))
} else if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--get" {
    get(CommandLine.arguments[2])
} else if CommandLine.arguments.count > 3, CommandLine.arguments[1] == "--picture" {
    NSApplication.shared.setActivationPolicy(.accessory)
    pictures(CommandLine.arguments[2], CommandLine.arguments[3])
} else if CommandLine.arguments.last == "--status" {
    print("mic: \(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized), typing: \(Typer.allowed), login: \(SMAppService.mainApp.status == .enabled), apple dictation too: \(Keys.appleToo), languages: \(Languages().ready)")
} else {
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
