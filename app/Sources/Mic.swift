import AVFoundation

protocol Sound: AnyObject {
    var onSound: ([Float], Float) -> Void { get set }
    func start() throws
    func stop()
}

/// الميكروفون: مفتوح أثناء الإملاء وحده، ويُحوَّل صوته إلى 16000 كما يطلب المودل. لا يُحفظ شيء.
final class Mic: Sound {
    private var engine: AVAudioEngine?
    private var watch: NSObjectProtocol?

    var onSound: ([Float], Float) -> Void = { _, _ in }

    static let rate = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    /// يحوّل قطع الصوت المتتابعة إلى 16000 بلا فاصل بينها.
    static func reader(_ from: AVAudioFormat) -> ((AVAudioPCMBuffer) -> [Float])? {
        guard from.sampleRate > 0, from.channelCount > 0, let converter = AVAudioConverter(from: from, to: rate) else { return nil }
        return { buffer in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / from.sampleRate) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: rate, frameCapacity: room) else { return [] }
            var given = false
            converter.convert(to: out, error: nil) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return buffer
            }
            guard let data = out.floatChannelData?[0] else { return [] }
            return Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
        }
    }

    func start() throws {
        stop()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let from = input.outputFormat(forBus: 0)
        guard let read = Self.reader(from) else {
            throw NSError(domain: "imla", code: 1, userInfo: [NSLocalizedDescriptionKey: t("لا يوجد ميكروفون.", "No microphone found.")])
        }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(from.sampleRate / 20), format: from) { [weak self] buffer, _ in
            let pcm = read(buffer)
            guard !pcm.isEmpty else { return }
            let power = pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count)
            self?.onSound(pcm, power > 0 ? 10 * log10(power) : -90)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        // سماعة وُصلت أو فُصلت: يكمل من الميكروفون الجديد.
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard self?.engine != nil else { return }
            try? self?.start()
        }
    }

    func stop() {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}
