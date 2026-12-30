import AVFoundation

/// نغمتان من كاليمبا حقيقية: صاعدة حين يبدأ يسمع، ونازلة حين يقف.
enum Chime {
    private static func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
        p.volume = 0.7
        p.prepareToPlay()
        return p
    }

    private static let begin = player("start"), end = player("stop")

    static func start() { play(begin) }
    static func stop() { play(end) }

    private static func play(_ p: AVAudioPlayer?) {
        guard Prefs.sounds, let p else { return }
        p.currentTime = 0
        p.play()
    }
}
