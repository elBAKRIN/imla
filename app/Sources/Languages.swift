import CryptoKit
import Foundation

/// لغة البرنامج نفسه: عربي إن كانت لغة الجهاز العربية، وإنجليزي مع أي لغة غيرها، إلا أن يختار صاحبه من الإعدادات.
var arabic: Bool {
    switch Prefs.language {
    case "ar": true
    case "en": false
    default: Catalog.base(Locale.preferredLanguages.first ?? "") == "ar"
    }
}
func t(_ ar: String, _ en: String) -> String { arabic ? ar : en }

/// ملفات اللغات كما نشرها أصحاب المودل، وقد يحمل الملف أكثر من لغة. القائمة في Resources/languages.json بنسخة ثابتة وبصمة كل ملف.
struct Catalog: Decodable {
    struct File: Decodable {
        let file: String
        let bytes: Int64
        let sha256: String
        let langs: [String]
    }

    let from: String
    let files: [File]

    static let all: Catalog = {
        let url = Bundle.main.url(forResource: "languages", withExtension: "json")!
        return try! JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }()

    static func file(of lang: String) -> File? { all.files.first { $0.langs.contains(lang) } }

    static let folder: URL = {
        let dir = Prefs.folder.appendingPathComponent("models")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static func path(_ file: String) -> URL { folder.appendingPathComponent(file + ".tzf") }
    static func ready(_ lang: String) -> Bool { file(of: lang).map { FileManager.default.fileExists(atPath: path($0.file).path) } ?? false }

    /// اللغة بلا لهجتها أو خطها: `ar-Gulf` ← `ar`.
    static func base(_ lang: String) -> String { String(lang.prefix { $0 != "-" && $0 != "_" }) }
    /// لهجات اللغة أو خطوطها، والمعتادة أولها.
    static func variants(_ lang: String) -> [String] { file(of: lang)?.langs.filter { base($0) == base(lang) } ?? [] }
    static let bases: [String] = all.files.flatMap(\.langs).reduce(into: []) { if !$0.contains(base($1)) { $0.append(base($1)) } }
    static func first(_ base: String) -> String { all.files.flatMap(\.langs).first { Self.base($0) == base } ?? base }

    static func name(_ lang: String) -> String {
        Locale(identifier: arabic ? "ar" : "en").localizedString(forLanguageCode: base(lang)) ?? lang
    }

    private static let variantNames: [String: (String, String)] = [
        "ar": ("الفصحى", "Standard"), "ar-Gulf": ("الخليجية", "Gulf"), "ar-YE": ("اليمنية", "Yemeni"), "ar-EG": ("المصرية", "Egyptian"),
        "ar-Levantine": ("الشامية", "Levantine"), "ar-IQ": ("العراقية", "Iraqi"), "ar-SD": ("السودانية", "Sudanese"), "ar-LY": ("الليبية", "Libyan"),
        "ar-TN": ("التونسية", "Tunisian"), "ar-DZ": ("الجزائرية", "Algerian"), "ar-MA": ("المغربية", "Moroccan"), "ar-MR": ("الموريتانية", "Mauritanian"),
        "uz-Latn": ("بالحروف اللاتينية", "Latin"), "uz-Latin-Russian": ("لاتينية مع الروسية", "Latin with Russian"), "uz-Cyrl": ("بالسيريلية", "Cyrillic"),
        "zh-Hans": ("المبسّطة", "Simplified"), "zh-Hant": ("التقليدية", "Traditional"), "sr": ("بالسيريلية", "Cyrillic"), "sr_latn": ("بالحروف اللاتينية", "Latin"),
        "no-Bokmål": ("بوكمول", "Bokmål"), "no-Nynorsk": ("نينوشك", "Nynorsk"), "ja": ("كانجي وكانا", "Kanji and kana"), "ja-Hira": ("هيراغانا", "Hiragana"),
        "ja-Kana": ("كاتاكانا", "Katakana"), "hi": ("مع الكلمات الإنجليزية", "With English words"), "hi-Deva": ("ديفاناغاري فقط", "Devanagari only"),
        "mr": ("مع الكلمات الإنجليزية", "With English words"), "mr-Deva": ("ديفاناغاري فقط", "Devanagari only"),
        "ku-Kurmanji": ("الكرمانجية", "Kurmanji"), "ku-Sorani": ("السورانية", "Sorani"),
    ]
    static func variant(_ lang: String) -> String { variantNames[lang].map { t($0.0, $0.1) } ?? lang }
}

/// لغات صاحب الجهاز: لغتان على الأكثر تعملان معًا، وتنزيل ملفاتهما.
final class Languages: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum State: Equatable { case ready, missing, loading(Double), failed(String) }

    static let most = 2

    @Published private(set) var chosen: [String]
    @Published private var going: [String: State] = [:] // بالملف
    /// تغيّرت اللغات الجاهزة.
    var onChange: () -> Void = {}

    private var tasks: [String: URLSessionDownloadTask] = [:]
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)

    override init() {
        let known = Set(Catalog.all.files.flatMap(\.langs))
        let saved = (UserDefaults.standard.stringArray(forKey: "langs") ?? []).filter(known.contains)
        let system = Locale.preferredLanguages.map(Catalog.base).filter(Catalog.bases.contains).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        chosen = Array((!saved.isEmpty ? saved : system.isEmpty ? ["en"] : system.map(Catalog.first)).prefix(Self.most))
    }

    var ready: [String] { chosen.filter(Catalog.ready) }

    func state(_ lang: String) -> State {
        if let file = Catalog.file(of: lang)?.file, let now = going[file] { return now }
        return Catalog.ready(lang) ? .ready : .missing
    }

    func add(_ base: String) {
        guard chosen.count < Self.most, !chosen.contains(where: { Catalog.base($0) == base }) else { return }
        chosen.append(Catalog.first(base))
        save()
        download(chosen.last!)
    }

    func change(_ lang: String, to other: String) {
        guard let i = chosen.firstIndex(of: lang) else { return }
        chosen[i] = other
        save()
    }

    /// تُزال اللغة وملفها، إلا إن كان في الملف لغة أخرى مختارة.
    func remove(_ lang: String) {
        chosen.removeAll { $0 == lang }
        save()
        guard let file = Catalog.file(of: lang), !chosen.contains(where: file.langs.contains) else { return }
        tasks[file.file]?.cancel()
        tasks[file.file] = nil
        going[file.file] = nil
        try? FileManager.default.removeItem(at: Catalog.path(file.file))
    }

    private func save() {
        UserDefaults.standard.set(chosen, forKey: "langs")
        onChange()
    }

    // MARK: التنزيل

    func download(_ lang: String) {
        guard let file = Catalog.file(of: lang), !Catalog.ready(lang), tasks[file.file] == nil,
              let url = URL(string: Catalog.all.from + file.file + ".tzf.gz") else { return }
        going[file.file] = .loading(0)
        let task = session.downloadTask(with: url)
        task.taskDescription = file.file
        tasks[file.file] = task
        task.resume()
    }

    func urlSession(_: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite _: Int64) {
        guard let name = task.taskDescription, tasks[name] == task, let file = Catalog.all.files.first(where: { $0.file == name }) else { return }
        let part = min(1, (Double(done) / Double(file.bytes) * 100).rounded() / 100)
        if going[name] != .loading(part) { going[name] = .loading(part) }
    }

    func urlSession(_: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo temp: URL) {
        guard let name = task.taskDescription, tasks[name] == task, let file = Catalog.all.files.first(where: { $0.file == name }) else { return }
        let packed = Catalog.folder.appendingPathComponent(name + ".gz")
        try? FileManager.default.removeItem(at: packed)
        do { try FileManager.default.moveItem(at: temp, to: packed) } catch { return end(name, error.localizedDescription) }
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = Self.unpack(packed, file)
            try? FileManager.default.removeItem(at: packed)
            DispatchQueue.main.async { if self.tasks[name] == task { self.end(name, problem) } }
        }
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let name = task.taskDescription, tasks[name] == task else { return }
        end(name, error.localizedDescription)
    }

    private func end(_ name: String, _ problem: String?) {
        tasks[name] = nil
        going[name] = problem.map { .failed($0) }
        onChange()
    }

    /// لا يُفتح ملف إلا إن كان هو المنشور نفسه.
    private static func unpack(_ packed: URL, _ file: Catalog.File) -> String? {
        guard let data = try? Data(contentsOf: packed, options: .mappedIfSafe),
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == file.sha256 else {
            return t("لم يكتمل التنزيل. أعد المحاولة.", "The download is incomplete. Try again.")
        }
        let part = Catalog.folder.appendingPathComponent(file.file + ".part")
        FileManager.default.createFile(atPath: part.path, contents: nil)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        run.arguments = ["-c", packed.path]
        do {
            run.standardOutput = try FileHandle(forWritingTo: part)
            try run.run()
            run.waitUntilExit()
            guard run.terminationStatus == 0 else { throw CocoaError(.fileWriteOutOfSpace) }
            try? FileManager.default.removeItem(at: Catalog.path(file.file))
            try FileManager.default.moveItem(at: part, to: Catalog.path(file.file))
            return nil
        } catch {
            try? FileManager.default.removeItem(at: part)
            return error.localizedDescription
        }
    }
}
