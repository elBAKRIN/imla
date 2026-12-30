import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

final class SettingsState: ObservableObject {
    @Published var mic = false
    @Published var typing = false
    @Published var apple = false
    @Published var login = false
    @Published var sounds = Prefs.sounds { didSet { Prefs.sounds = sounds } }
    @Published var language = Prefs.language { willSet { Prefs.language = newValue; onLanguage() } }
    @Published var text = ""
    var onLanguage: () -> Void = {}
    let languages: Languages
    var toggle: () -> Void = {}
    var focus: () -> Void = {}

    init(_ languages: Languages) { self.languages = languages }

    func look() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if mic != self.mic { self.mic = mic }
        if Typer.allowed != typing { typing = Typer.allowed }
        if Keys.appleToo != apple { apple = Keys.appleToo }
        let login = SMAppService.mainApp.status == .enabled
        if login != self.login { self.login = login }
    }

    func setLogin(_ on: Bool) {
        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        look()
    }

    var works: Bool { mic && typing && !languages.ready.isEmpty }
}

struct SettingsView: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var languages: Languages
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                ForEach(languages.chosen, id: \.self, content: language)
                if languages.chosen.count < Languages.most {
                    Button { adding = true } label: { Label(t("أضف لغة", "Add a language"), systemImage: "plus") }.buttonStyle(.link)
                }
            } header: {
                Text(t("اللغات", "Languages"))
            } footer: {
                Text(t("لغتان تعملان معًا: تكلّم بأيّهما وتُكتب كل جملة بلغتها.", "Two languages work together: speak either one, and each sentence is written in its own."))
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section(t("الأذونات", "Permissions")) {
                permission(t("الميكروفون", "Microphone"), t("ليسمعك أثناء الإملاء فقط.", "To hear you while dictating only."), state.mic) {
                    AVCaptureDevice.requestAccess(for: .audio) { ok in if !ok { DispatchQueue.main.async { Self.open("Privacy_Microphone") } } }
                }
                permission(t("الكتابة في البرامج", "Typing into apps"), t("فعّل «إملاء» في القائمة التي تُفتح.", "Turn on “Imla” in the list that opens."), state.typing) {
                    Typer.ask()
                    Self.open("Privacy_Accessibility")
                }
                if state.apple {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        text(t("إملاء أبل يعمل بالزر نفسه", "Apple Dictation uses the same keys"),
                             t("سيُكتب كلامك مرتين. أوقف اختصاره: لوحة المفاتيح ← الإملاء ← الاختصار.", "Your words would be typed twice. Turn its shortcut off: Keyboard → Dictation → Shortcut."))
                        Spacer()
                        Button(t("افتح", "Open")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
                    }
                }
            }
            Section(t("عام", "General")) {
                SwiftUI.Picker(t("لغة التطبيق", "App language"), selection: $state.language) {
                    Text(t("تلقائي (لغة الجهاز)", "Automatic (Mac language)")).tag("")
                    Text("العربية").tag("ar")
                    Text("English").tag("en")
                }
                Toggle(t("صوت عند البدء والإيقاف", "Sound on start and stop"), isOn: $state.sounds)
                Toggle(t("يعمل مع فتح الجهاز", "Open at login"), isOn: Binding(get: { state.login }, set: state.setLogin))
                HStack {
                    text(t("كلماتي", "My words"), t("أسماء ومصطلحات تستعملها كثيرًا، سطر لكل كلمة.", "Names and terms you often use, one per line."))
                    Spacer()
                    Button(t("افتح", "Open")) { NSWorkspace.shared.open(Prefs.wordsFile) }
                }
            }
            Section(t("جرّب", "Try it")) {
                Text(t("ابدأ بمفتاح 🎤 أو بضغطتين سريعتين على Control، والضغط مرة ثانية يوقفه.", "Start with the 🎤 key or by pressing Control twice quickly. Press again to stop."))
                    .fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $state.text).font(.system(size: 15)).scrollContentBackground(.hidden).frame(height: 72)
                Button(t("جرّب هنا", "Try here")) { state.focus(); state.toggle() }.disabled(!state.mic || languages.ready.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 690)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .sheet(isPresented: $adding) {
            Picker(languages: languages) { adding = false }.environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        }
    }

    private func language(_ lang: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Catalog.name(lang)).fontWeight(.medium)
                note(lang)
            }
            Spacer()
            let variants = Catalog.variants(lang)
            if variants.count > 1 {
                SwiftUI.Picker("", selection: Binding(get: { lang }, set: { languages.change(lang, to: $0) })) {
                    ForEach(variants, id: \.self) { Text(Catalog.variant($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
                .accessibilityLabel(t("اللهجة", "Variant"))
            }
            switch languages.state(lang) {
            case .missing, .failed: Button(t("نزّل", "Download")) { languages.download(lang) }
            default: EmptyView()
            }
            Button { languages.remove(lang) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help(t("احذف اللغة وملفها", "Remove the language and its file"))
                .accessibilityLabel(t("احذف اللغة وملفها", "Remove the language and its file"))
        }
    }

    @ViewBuilder private func note(_ lang: String) -> some View {
        switch languages.state(lang) {
        case .ready: Text(t("جاهزة على جهازك", "On your Mac")).font(.callout).foregroundStyle(.secondary)
        case .missing: Text(Picker.size(lang)).font(.callout).foregroundStyle(.secondary)
        case let .loading(part):
            HStack(spacing: 8) {
                ProgressView(value: part).frame(width: 110)
                Text(part.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: arabic ? "ar" : "en")))).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        case let .failed(why): Text(why).font(.callout).foregroundStyle(.red)
        }
    }

    private func permission(_ name: String, _ why: String, _ on: Bool, _ ask: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? .green : .secondary)
            text(name, why)
            Spacer()
            if !on { Button(t("اسمح", "Allow"), action: ask) }
        }
    }

    private func text(_ name: String, _ why: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    /// كل اللغات، يُبحث فيها بالاسم.
    struct Picker: View {
        @ObservedObject var languages: Languages
        let close: () -> Void
        @State private var search = ""

        private let all = Catalog.bases.map { (code: $0, name: Catalog.name($0), own: Locale(identifier: $0).localizedString(forLanguageCode: $0) ?? "") }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

        static func size(_ lang: String) -> String {
            guard let file = Catalog.file(of: lang) else { return "" }
            return file.bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: arabic ? "ar" : "en")))
        }

        var body: some View {
            let chosen = Set(languages.chosen.map(Catalog.base))
            VStack(spacing: 0) {
                TextField(t("ابحث عن لغة", "Search languages"), text: $search).textFieldStyle(.roundedBorder).padding(14)
                List(all.filter { !chosen.contains($0.code) && (search.isEmpty || $0.name.localizedStandardContains(search) || $0.own.localizedStandardContains(search)) }, id: \.code) { one in
                    Button {
                        languages.add(one.code)
                        close()
                    } label: {
                        HStack {
                            Text(one.name)
                            if one.own != one.name { Text(one.own).foregroundStyle(.secondary) }
                            Spacer()
                            Text(Catalog.ready(Catalog.first(one.code)) ? t("على جهازك", "On your Mac") : Self.size(Catalog.first(one.code))).font(.callout).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 3)
                }
                HStack {
                    Spacer()
                    Button(t("إلغاء", "Cancel"), role: .cancel, action: close).keyboardShortcut(.cancelAction)
                }
                .padding(14)
            }
            .frame(width: 400, height: 460)
        }
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let state: SettingsState
    private var window: NSWindow?
    private var timer: Timer?

    init(_ languages: Languages) {
        state = SettingsState(languages)
        super.init()
        state.onLanguage = { [weak self] in self?.window?.title = t("إملاء", "Imla") }
    }

    /// الخانة التي في نافذتنا: يُكتب فيها بلا إذن.
    var field: NSTextView? {
        guard NSApp.isActive, window?.isKeyWindow == true else { return nil }
        return window?.firstResponder as? NSTextView
    }

    func show() {
        state.look()
        state.focus = { [weak self] in self?.focus() }
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(state: state, languages: state.languages))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        window?.title = t("إملاء", "Imla")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.state.look() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// المؤشر في خانة التجربة.
    func focus() {
        func find(_ v: NSView) -> NSTextView? { (v as? NSTextView) ?? v.subviews.lazy.compactMap(find).first }
        if let w = window, let root = w.contentView, let field = find(root) { w.makeFirstResponder(field) }
    }

    func windowWillClose(_: Notification) {
        timer?.invalidate()
        timer = nil
    }
}
