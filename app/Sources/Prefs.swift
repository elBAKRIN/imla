import Foundation

enum Prefs {
    static let folder: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Imla")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// كلمات يستعملها صاحب الجهاز كثيرًا، سطر لكل كلمة: يميل المودل إليها إذا سمع ما يشبهها.
    static let wordsFile: URL = {
        let file = folder.appendingPathComponent("كلماتي.txt")
        if !FileManager.default.fileExists(atPath: file.path) { try? "".write(to: file, atomically: true, encoding: .utf8) }
        return file
    }()
    static var words: String {
        ((try? String(contentsOf: wordsFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// لغة البرنامج: `ar` أو `en`، وفارغة تتبع لغة الجهاز.
    static var language = UserDefaults.standard.string(forKey: "language") ?? "" {
        didSet { UserDefaults.standard.set(language, forKey: "language") }
    }

    static var sounds: Bool {
        get { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sounds") }
    }
}
