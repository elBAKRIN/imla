import AVFoundation

/// للفحص بلا ميكروفون: `imla --file صوت.wav… --langs ar,en [--words ملف] [--live]` يمر بالمحرّك نفسه قطعةً قطعة.
/// ومع `--live` تُكتب الخانة كما تُكتب لصاحب الجهاز، ويُعدّ كم حرفًا مُسح وكم تأخّرت الكتابة.
func tryFiles(_ args: [String]) {
    var files: [String] = [], langs = ["ar"], words = "", live = false, quiet = 0, real = false
    var rest = args[...]
    while let one = rest.popFirst() {
        switch one {
        case "--langs": langs = rest.popFirst()!.split(separator: ",").map(String.init)
        case "--words": words = (try? String(contentsOfFile: rest.popFirst()!, encoding: .utf8)) ?? ""
        case "--live": live = true
        case "--real": real = true // بسرعة الكلام نفسه: لقياس الحمل
        case "--quiet": quiet = Int(rest.popFirst()!)! // ثوانٍ من السكوت بعد الكلام: بعد كم يثبت؟
        case "--settle": Typist.settle = Double(rest.popFirst()!)!; Typist.settleLast = Typist.settle + 0.4
        default: files.append(one)
        }
    }
    Engine.steady = !real
    let engine = Engine.shared
    for file in files {
        let sound = samples(of: file)
        let pcm = sound + Array(repeating: 0, count: quiet * 16000)
        let began = Date()
        let typist = Typist()
        var said: [String] = [], field = "", erased = 0, fixes = 0, clock = 0.0, wrote = 0.0, gap = 0.0, fixed = 0.0
        typist.start()
        typist.put = { back, text in
            if back > 0 {
                erased += back
                fixes += 1
                if live { print(String(format: "  %.1f مُسح «%@» وكُتب «%@»", clock, String(field.suffix(back)), text)) }
            }
            if !field.isEmpty { gap = max(gap, clock - wrote) }
            wrote = clock
            field.removeLast(back)
            field += text
        }
        engine.onCommit = { said.append($0.joined()); fixed = clock; typist.commit($0) }
        engine.onPartial = { typist.hear($0, at: clock) }
        let done = DispatchSemaphore(value: 0)
        engine.start(langs: langs, words: words) { if let why = $0 { print(why) } }
        // بلا انتظار الزمن الحقيقي: الساعة ساعة الصوت.
        for i in stride(from: 0, to: pcm.count, by: 800) {
            engine.push(Array(pcm[i..<min(i + 800, pcm.count)]))
            engine.finishStep { clock += 0.05 }
            if real { Thread.sleep(until: began.addingTimeInterval(Double(i + 800) / 16000)) }
        }
        engine.finish { done.signal() }
        done.wait()
        typist.finish()
        print("\((file as NSString).lastPathComponent)\t\(said.joined(separator: " | "))")
        if quiet > 0 { print(String(format: "  ثبت بعد %.1f ث من آخر الصوت", fixed - Double(sound.count) / 16000)) }
        if live {
            print(String(format: "  صوت %.1f ث في %.1f ث، مُسح %d حرفًا في %d مرة، أطول انتظار %.1f ث، %@", Double(pcm.count) / 16000, Date().timeIntervalSince(began), erased, fixes, gap,
                         field.trimmingCharacters(in: .whitespaces) == said.joined(separator: " ") ? "الخانة كما ثبت" : "الخانة: " + field))
        }
    }
}

/// تنزيل لغة من سطر الأوامر: `imla --get en`.
func get(_ lang: String) {
    let languages = Languages()
    languages.download(lang)
    var seen = Languages.State.missing
    while true {
        let now = languages.state(lang)
        if now != seen { print(now); seen = now }
        switch now {
        case .ready: return
        case .missing, .failed: exit(1)
        case .loading: RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
    }
}

private func samples(of path: String) -> [Float] {
    let file = try! AVAudioFile(forReading: URL(fileURLWithPath: path))
    let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try! file.read(into: whole)
    let converter = AVAudioConverter(from: file.processingFormat, to: Mic.rate)!
    let out = AVAudioPCMBuffer(pcmFormat: Mic.rate, frameCapacity: AVAudioFrameCount(Double(file.length) * 16000 / file.processingFormat.sampleRate) + 4096)!
    var given = false
    converter.convert(to: out, error: nil) { _, status in
        if given { status.pointee = .endOfStream; return nil }
        given = true
        status.pointee = .haveData
        return whole
    }
    return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
}

/// صوت من ملف مكان الميكروفون في البرنامج نفسه: `imla --demo صوت.wav`.
final class DemoMic: Sound {
    var onSound: ([Float], Float) -> Void = { _, _ in }
    private let pcm: [Float]
    private var timer: Timer?

    init(_ path: String) { pcm = samples(of: path) }

    func start() {
        var at = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            let part = at < pcm.count ? Array(pcm[at..<min(at + 800, pcm.count)]) : Array(repeating: 0, count: 800)
            at += 800
            onSound(part, 10 * log10(part.reduce(0) { $0 + $1 * $1 } / Float(part.count) + 1e-9))
        }
    }

    func stop() { timer?.invalidate() }
}
