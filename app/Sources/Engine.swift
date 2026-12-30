import Foundation

/// كلمة كما أعطاها المودل: نصها ووقتها، ومدى ثقته بها.
struct Word: Decodable {
    let text: String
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
    /// للفحص بالملفات: المحرّك يراجع الجملة مرات أقل حين يبطئ الجهاز، فتتغيّر النتيجة مع زحامه. وبهذه لا تتغيّر.
    static var steady = false
    private var choice = Choice(count: 0)
    private var clock = 0.0 // ثواني الصوت منذ البدء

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
                      let session = tinyasr_session_new(model, lang, Self.steady ? { 0 } : nil, 0, 0, &err, err.count) else {
                    self.end()
                    return done(String(cString: err))
                }
                if !words.isEmpty { tinyasr_session_set_context(session, nil, words, nil, 0) }
                self.sessions.append(session)
            }
            self.choice = Choice(count: langs.count)
            self.clock = 0
            done(self.sessions.isEmpty ? t("اختر لغة أولًا.", "Choose a language first.") : nil)
        }
    }

    func push(_ pcm: [Float]) {
        queue.async {
            guard !self.sessions.isEmpty else { return }
            self.clock += Double(pcm.count) / 16000
            self.read { session in pcm.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) } }
            self.onPartial(self.choice.hearing)
        }
    }

    /// بعد ما دُفع قبله من صوت.
    func finishStep(_ done: @escaping () -> Void) { queue.async(execute: done) }

    func finish(_ done: @escaping () -> Void) {
        queue.async {
            if !self.sessions.isEmpty {
                self.read { tinyasr_session_finish($0) }
                let rest = self.choice.finish()
                if !rest.isEmpty { self.onCommit(rest) }
            }
            self.end()
            done()
        }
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
