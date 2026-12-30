import Foundation

/// كلمة كما أعطاها المودل: نصها ووقتها، ومدى ثقته بها.
struct Word: Decodable {
    var text: String
    let start: Double
    let end: Double
    let conf: Double
    let join: Bool?
    var middle: Double { (start + end) / 2 }
}

/// مودل تلجرام (tinyasr): يأخذ الصوت أولًا بأول ويعطي النص. لكل لغة مختارة جلسة على الصوت نفسه، و`Choice` يختار بينها.
/// يعمل كله على الجهاز.
final class Engine {
    static let shared = Engine()

    /// جملة ثبتت ولا تتغيّر، كل كلمة ومعها الفراغ الذي قبلها.
    var onCommit: ([String]) -> Void = { _ in }
    /// ما لم يثبت بعد، وقد يتغيّر. يأتي مع كل قطعة صوت.
    var onPartial: ([String]) -> Void = { _ in }

    private let queue = DispatchQueue(label: "imla.engine", qos: .userInteractive)
    private var models: [String: OpaquePointer] = [:]
    private var sessions: [OpaquePointer] = []
    /// للفحص بالملفات: لا تتغيّر النتيجة مع زحام الجهاز.
    static var steady = false
    /// المحرّك يراجع الجملة مرات أقل حين يبطئ الجهاز، فيخطئ في كلمات يعرفها. فيرى الوقت واقفًا ويراجعها كاملة، إلا إن تأخّر
    /// عن الكلام أكثر من ثلاث ثوانٍ فيرى الوقت كما هو حتى يلحق.
    fileprivate static let pace = Pace()
    private var choice = Choice([])
    private var clock = 0.0 // ثواني الصوت منذ البدء
    /// آخر الصوت في الذاكرة، ليُعاد إسماع كلمة منه. لا يُحفظ في ملف.
    private var sound: [Float] = []
    private var soundFrom = 0.0
    private static let keep = 20.0

    /// يفتح ملفات اللغات المختارة ويغلق غيرها.
    func load(_ langs: [String]) {
        queue.async { if self.sessions.isEmpty { _ = self.open(langs) } }
    }

    private func open(_ langs: [String]) -> String? {
        let files = Set(langs.compactMap(Catalog.file(of:)).map(\.file))
        for (name, model) in models where !files.contains(name) {
            tinyasr_free(model)
            models[name] = nil
        }
        guard let vad = Bundle.main.path(forResource: "silero_vad", ofType: "onnx") else { return t("ملف ناقص في البرنامج.", "A file is missing from the app.") }
        var err = [CChar](repeating: 0, count: 512)
        for name in files where models[name] == nil {
            guard let model = tinyasr_load_file(Catalog.path(name).path, vad, &err, err.count) else { return String(cString: err) }
            var cores: UInt32 = 0
            var size = MemoryLayout<UInt32>.size
            sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
            tinyasr_set_threads(model, min(max(cores / UInt32(files.count), 1), 4))
            models[name] = model
        }
        return nil
    }

    func start(langs: [String], words: String, done: @escaping (String?) -> Void = { _ in }) {
        queue.async {
            self.end()
            if let problem = self.open(langs) { return done(problem) }
            var err = [CChar](repeating: 0, count: 512)
            for lang in langs {
                guard let file = Catalog.file(of: lang), let model = self.models[file.file],
                      let session = tinyasr_session_new(model, lang, Self.steady ? { 0 } as @convention(c) () -> Double : paced, 0, 0, &err, err.count) else {
                    self.end()
                    return done(String(cString: err))
                }
                if !words.isEmpty { tinyasr_session_set_context(session, nil, words, nil, 0) }
                self.sessions.append(session)
            }
            self.choice = Choice(langs)
            self.clock = 0
            self.sound = []
            self.soundFrom = 0
            if let english = langs.first(where: { Catalog.base($0) == "en" }), let arabic = langs.first(where: { Catalog.base($0) == "ar" }) {
                self.choice.again.listen = { [unowned self] in self.listen($0 ? arabic : english, $1, $2) }
                self.choice.again.voiced = { [unowned self] in self.voiced($0, $1) }
            }
            done(self.sessions.isEmpty ? t("اختر لغة أولًا.", "Choose a language first.") : nil)
        }
    }

    func push(_ pcm: [Float]) {
        Self.pace.wait(Double(pcm.count) / 16000)
        queue.async {
            defer { Self.pace.wait(-Double(pcm.count) / 16000) }
            guard !self.sessions.isEmpty else { return }
            self.clock += Double(pcm.count) / 16000
            self.sound += pcm
            if self.sound.count > Int(2 * Self.keep) * 16000 {
                let extra = self.sound.count - Int(Self.keep) * 16000
                self.sound.removeFirst(extra)
                self.soundFrom += Double(extra) / 16000
            }
            self.read { session in pcm.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) } }
            self.onPartial(self.choice.hearing())
        }
    }

    /// بعد ما دُفع قبله من صوت.
    func finishStep(_ done: @escaping () -> Void) { queue.async(execute: done) }

    func finish(_ done: @escaping () -> Void) {
        queue.async {
            if !self.sessions.isEmpty {
                self.read { tinyasr_session_finish($0) }
                let rest = self.choice.finish(now: self.clock)
                if !rest.isEmpty { self.onCommit(rest) }
            }
            self.end()
            done()
        }
    }

    private func piece(_ from: Double, _ to: Double) -> ArraySlice<Float> {
        let a = min(max(0, Int((from - soundFrom) * 16000)), sound.count)
        return sound[a..<min(max(a, Int((to - soundFrom) * 16000)), sound.count)]
    }

    /// جلسة قصيرة على مقطع واحد، بسكوت قبله وبعده.
    private func listen(_ lang: String, _ from: Double, _ to: Double) -> [Word] {
        guard let file = Catalog.file(of: lang), let model = models[file.file], to - from > 0.2 else { return [] }
        var err = [CChar](repeating: 0, count: 512)
        guard let session = tinyasr_session_new(model, lang, { 0 }, 0, 0, &err, err.count) else { return [] }
        defer { tinyasr_session_free(session) }
        let quiet = 0.3
        let pcm = [Float](repeating: 0, count: Int(quiet * 16000)) + piece(from, to) + [Float](repeating: 0, count: 8000)
        var words: [Word] = []
        for json in [pcm.withUnsafeBufferPointer({ tinyasr_session_push(session, $0.baseAddress, $0.count) }).map { String(cString: $0) }, tinyasr_session_finish(session).map { String(cString: $0) }] {
            guard let json, let events = try? JSONDecoder().decode([Event].self, from: Data(json.utf8)) else { continue }
            for event in events where event.type == "commit" { words += event.words ?? [] }
        }
        return words.map { Word(text: $0.text, start: $0.start + from - quiet, end: $0.end + from - quiet, conf: $0.conf, join: nil) }
    }

    /// كم ثانية بين الوقتين فيها صوت بمستوى الكلام.
    private func voiced(_ from: Double, _ to: Double) -> Double {
        func levels(_ part: ArraySlice<Float>) -> [Float] {
            stride(from: part.startIndex, to: part.endIndex - 319, by: 320).map { i in sqrt(part[i..<i + 320].reduce(0) { $0 + $1 * $1 } / 320) }
        }
        let all = levels(piece(max(soundFrom, to - 8), clock)).sorted()
        guard let loud = all.isEmpty ? nil : all[all.count * 8 / 10] else { return 0 }
        return Double(levels(piece(from, to)).filter { $0 > max(loud * 0.15, 0.002) }.count) * 0.02
    }

    private func end() {
        sessions.forEach(tinyasr_session_free)
        sessions = []
    }

    private struct Event: Decodable {
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    /// كل اللغات تسمع القطعة نفسها معًا، ثم يُختار بينها.
    private func read(_ step: (OpaquePointer) -> UnsafePointer<CChar>?) {
        var heard = [[Event]](repeating: [], count: sessions.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: sessions.count) { i in
            guard let json = step(sessions[i]),
                  let events = try? JSONDecoder().decode([Event].self, from: Data(String(cString: json).utf8)) else { return }
            lock.lock()
            heard[i] = events
            lock.unlock()
        }
        for (i, events) in heard.enumerated() {
            for event in events {
                switch event.type {
                case "commit": choice.commit(i, event.words ?? [], now: clock)
                case "partial": choice.partial(i, (event.open ?? []) + (event.tail ?? []))
                default: break
                }
            }
        }
        while let words = choice.next(now: clock) { if !words.isEmpty { onCommit(words) } }
    }
}

private func paced() -> Double { Engine.pace.time() }

/// ساعة تقف ما دام المحرّك يلحق بالكلام.
private final class Pace {
    private let lock = NSLock()
    private var shown = 0.0
    private var last = ProcessInfo.processInfo.systemUptime
    private var waiting = 0.0 // ثواني صوت لم تُسمع بعد

    func wait(_ seconds: Double) {
        lock.lock()
        waiting += seconds
        lock.unlock()
    }

    func time() -> Double {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        if waiting > 3 { shown += now - last }
        last = now
        return shown
    }
}
