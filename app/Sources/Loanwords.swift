import AppKit

/// كلمة إنجليزية وسط كلام عربي: يكتبها المودل العربي بحروفه («إكسبيرينسز») واثقًا، ويسمعها الإنجليزي في اللحظة نفسها
/// («experiences»). فإن لم تكن عربية في قاموس الجهاز، وكانت كلمة الإنجليزي صحيحة وتشبهها نطقًا، فهي إنجليزية.
/// والكلمة المفردة لا يسمعها الإنجليزي غالبًا، فالشائع منها في `loanwords.txt` («الفايل» ← «ال file»).
struct Loanwords {
    private static let near = 0.3 // ثانية بين موضعي الكلمة عند المودلين
    private static let alike = 0.6
    private static let sure = 0.4
    private static let breath = 0.45 // ثانية بين كلمتين في عبارة واحدة
    private static let prefixes = ["وبال", "وال", "فال", "بال", "كال", "ولل", "فلل", "ال", "لل", "و", "ف", "ب", "ل"]

    private var known: [String: Bool] = [:]
    private var pairs: [String: Double] = [:]

    /// الكلمة الإنجليزية التي قيلت مكان هذه العربية، ومعها ما التصق بأولها: «والبريفيس» ← «وال previous».
    /// `beside`: بجانبها كلمة ثبت أنها إنجليزية، فتكفي ثقة الإنجليزي الأعلى ولو قبلها القاموس («ثرو» بعد «drive»).
    mutating func english(for arabic: Word, in heard: [Word], beside: Bool = false) -> String? {
        let bare = Typist.unmarked(arabic.text)
        guard bare.count > 2, beside || !spelled(bare, "ar") else { return nil }
        var best: (text: String, score: Double)?
        for one in heard where one.middle > arabic.start - Self.near && one.middle < arabic.end + Self.near {
            let text = Typist.unmarked(one.text)
            guard text.count > 2, one.conf >= (beside ? max(0.7, arabic.conf) : Self.sure), spelled(text, "en") else { continue }
            for prefix in [""] + Self.prefixes where bare.hasPrefix(prefix) && bare.count - prefix.count > 1 {
                let score = likeness(String(bare.dropFirst(prefix.count)), text) - (prefix.isEmpty ? 0 : 0.01)
                if score >= (beside ? 0.75 : Self.alike), score > best?.score ?? 0 { best = ((prefix.isEmpty ? "" : prefix + " ") + small(text), score) }
            }
        }
        guard let best else { return nil }
        return best.text + arabic.text.dropFirst(bare.count)
    }

    /// عبارة إنجليزية قيلت مكان كلمة كتبها العربي وليست عربية: «it doesn't mean» مكان «دزمين».
    mutating func phrase(over arabic: Word, in heard: [Word]) -> ClosedRange<Double>? {
        let bare = Typist.unmarked(arabic.text)
        guard bare.count > 2, let at = heard.firstIndex(where: { $0.end > arabic.start && $0.start < arabic.end }), !spelled(bare, "ar") else { return nil }
        var from = at, to = at
        while from > 0, heard[from].start - heard[from - 1].end < Self.breath { from -= 1 }
        while to + 1 < heard.count, heard[to + 1].start - heard[to].end < Self.breath { to += 1 }
        let words = heard[from...to]
        let sure = words.reduce(0) { $0 + $1.conf } / Double(words.count)
        let real = words.filter { spelled(Typist.unmarked($0.text), "en") }.count
        return words.count > 2 && sure >= 0.5 && Double(real) >= 0.8 * Double(words.count) ? heard[from].start...heard[to].end : nil
    }

    /// كلام عربي كتبه الإنجليزي بحروفه: «Rachtan should drive through Tradgawa» مكان «رحت الدرايف ثرو طلبت قهوة».
    /// يعيد لكل كلمة إنجليزية نصيبها من ثقتها: صفر لما ليس إنجليزيًا وسمع العربي مكانه عربية، وما معه في العبارة بقدر الصحيح فيها.
    mutating func shares(of heard: [Word], against arabic: [Word], common: [Int: String]) -> [Double] {
        var out = [Double](repeating: 1, count: heard.count)
        var from = 0
        while from < heard.count {
            var to = from
            while to + 1 < heard.count, heard[to + 1].start - heard[to].end < Self.breath { to += 1 }
            var fake = 0
            for i in from...to where !spelled(Typist.unmarked(heard[i].text), "en") {
                let over = arabic.indices.filter { arabic[$0].middle > heard[i].start - 0.1 && arabic[$0].middle < heard[i].end + 0.1 }
                guard !over.isEmpty, over.allSatisfy({ arabic[$0].conf >= 0.6 && (common[$0] != nil || spelled(Typist.unmarked(arabic[$0].text), "ar")) }) else { continue }
                out[i] = 0
                fake += 1
            }
            // اسم واحد في جملة إنجليزية طويلة لا يُضعفها.
            let share = 1 - Double(fake) / Double(to - from + 1)
            if share < 0.75 { for i in from...to { out[i] *= share } }
            from = to + 1
        }
        return out
    }

    // MARK: الكلمات الشائعة

    /// الكتابة ← الإنجليزية: كما في الملف، وبعد توحيد ما يُكتب بأكثر من حرف.
    private static let common: (exact: [String: String], near: [String: String], longest: Int) = {
        var exact: [String: String] = [:], near: [String: String] = [:], longest = 1
        let file = Bundle.main.url(forResource: "loanwords", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        for line in file.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: " ").map(String.init)
            for way in parts.dropFirst() {
                let whole = way.replacingOccurrences(of: "_", with: ""), text = parts[0].replacingOccurrences(of: "_", with: " ")
                longest = max(longest, way.split(separator: "_").count)
                exact[plain(whole)] = text
                near[rough(whole)] = text
            }
        }
        return (exact, near, longest)
    }()

    private static func plain(_ word: String) -> String {
        String(word.unicodeScalars.filter { !(0x64B...0x652).contains($0.value) && $0.value != 0x640 }.map { "أإ".unicodeScalars.contains($0) ? "ا" : $0 == "ى" ? "ي" : Character($0) })
    }

    private static func rough(_ word: String) -> String {
        let same: [Character: Character] = ["آ": "ا", "ق": "ج", "غ": "ج", "گ": "ج", "ط": "ت", "ص": "س", "ڤ": "ف", "پ": "ب", "چ": "ش"]
        return String(flat(String(plain(word).replacingOccurrences(of: "تش", with: "ش").map { same[$0] ?? $0 })))
    }

    /// ما في كلام العربي من الكلمات الشائعة: رقم الكلمة ← نصها الإنجليزي، وفارغ لما دخل في التي قبله («جي تي اي» ← «GTA»).
    mutating func common(in words: [Word]) -> [Int: String] {
        var out: [Int: String] = [:]
        var i = 0
        while i < words.count {
            var took = 1
            for count in stride(from: min(Self.common.longest, words.count - i), through: 1, by: -1) {
                let run = words[i..<i + count]
                let bare = run.map { Typist.unmarked($0.text).trimmingCharacters(in: .whitespaces) }
                // كلمات متتابعة بلا وقفة ولا علامة بينها.
                guard zip(run, run.dropFirst()).allSatisfy({ $1.start - $0.end < Self.breath }), zip(run, bare).dropLast().allSatisfy({ $0.text == $1 }),
                      let text = common(bare) else { continue }
                out[i] = text + run.last!.text.dropFirst(bare.last!.count)
                for k in 1..<max(count, 2) where k < count { out[i + k] = "" }
                took = count
                break
            }
            i += took
        }
        return out
    }

    /// ما سمعه الإنجليزي هنا هو هذه الكلمات الشائعة وحدها، فلا يغلب العربي بها: «ال drive through» لا «And drive through».
    /// يعيد ثقة تكفي لذلك، أو nil إن كان ما حولها كلامًا إنجليزيًا.
    func alone(_ word: Word, among arabic: [Word], common: [Int: String], in heard: [Word]) -> Double? {
        guard let at = heard.firstIndex(where: { $0.end > word.start && $0.start < word.end }) else { return nil }
        var from = at, to = at
        while from > 0, heard[from].start - heard[from - 1].end < Self.breath { from -= 1 }
        while to + 1 < heard.count, heard[to + 1].start - heard[to].end < Self.breath { to += 1 }
        for (i, one) in arabic.enumerated() where one.middle > heard[from].start && one.middle < heard[to].end && common[i] == nil { return nil }
        return heard[from...to].map(\.conf).max()! + 0.05
    }

    private mutating func common(_ words: [String]) -> String? {
        let whole = words.joined()
        guard whole.count > 2 else { return nil }
        let arabic = words.allSatisfy { spelled($0, "ar") }
        for prefix in [""] + Self.prefixes where whole.hasPrefix(prefix) && whole.count - prefix.count > 2 {
            // «وجود» ليست «و good»: الحرف الواحد لا يُفصل من كلمة عربية.
            if prefix.count == 1, arabic { continue }
            let rest = String(whole.dropFirst(prefix.count))
            if let text = Self.common.exact[Self.plain(rest)] ?? (arabic ? nil : Self.common.near[Self.rough(rest)]) { return (prefix.isEmpty ? "" : prefix + " ") + text }
        }
        return nil
    }

    private mutating func spelled(_ word: String, _ lang: String) -> Bool {
        let key = lang + word
        if let was = known[key] { return was }
        let at = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: lang, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        known[key] = at.location == NSNotFound
        return known[key]!
    }

    /// الحرف الكبير في أول الجملة الإنجليزية لا مكان له وسط العربية، إلا في الأسماء.
    private mutating func small(_ word: String) -> String {
        guard word.dropFirst().allSatisfy(\.isLowercase) else { return word }
        let low = word.lowercased()
        return spelled(low, "en") ? low : word
    }

    // MARK: التشابه في النطق

    /// من 0 إلى 1: كم تتفق الكلمتان في حروفهما الساكنة، فالحركات تُكتب بالعربية كيف اتفق.
    private mutating func likeness(_ arabic: String, _ english: String) -> Double {
        let key = arabic + "|" + english
        if let was = pairs[key] { return was }
        let a = Self.sounds(arabic: arabic), b = Self.sounds(english: english.lowercased())
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]
            row[0] = i + 1
            for j in b.indices {
                let now = min(row[j + 1] + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1))
                last = row[j + 1]
                row[j + 1] = now
            }
        }
        // القصيرة تشبه كلمات كثيرة، فلا تُقبل إلا مطابقة: «سيرتش» ليست «surge».
        let long = max(a.count, b.count)
        let score = min(a.count, b.count) < 2 || (long < 4 && row[b.count] > 0) ? 0 : 1 - Double(row[b.count]) / Double(long)
        pairs[key] = score
        return score
    }

    private static let arabicSounds: [Character: String] = [
        "ب": "B", "ف": "B", "پ": "B", "ڤ": "B", "ت": "T", "ط": "T", "د": "T", "ض": "T", "ث": "T", "ذ": "T", "س": "S", "ص": "S", "ز": "S", "ظ": "S",
        "ش": "X", "ج": "J", "چ": "C", "ك": "K", "ق": "K", "غ": "K", "گ": "K", "خ": "K", "م": "M", "ن": "N", "ل": "L", "ر": "R",
    ]

    private static func sounds(arabic: String) -> [Character] {
        flat(arabic.replacingOccurrences(of: "تش", with: "چ").reduce(into: "") { $0 += arabicSounds[$1] ?? "" })
    }

    private static func sounds(english word: String) -> [Character] {
        var w = word
        for (from, to) in [("tion", "XN"), ("sion", "XN"), ("tch", "C"), ("sch", "SK"), ("ck", "K"), ("ch", "C"), ("sh", "X"), ("ph", "B"), ("gh", ""), ("th", "T"),
                           ("qu", "K"), ("ce", "S"), ("ci", "S"), ("cy", "S"), ("dge", "J"), ("ge", "J"), ("gi", "J"), ("kn", "N"), ("wr", "R"), ("x", "KS")] {
            w = w.replacingOccurrences(of: from, with: to)
        }
        let one: [Character: String] = ["b": "B", "p": "B", "f": "B", "v": "B", "t": "T", "d": "T", "s": "S", "z": "S", "j": "J", "k": "K", "c": "K", "g": "K", "q": "K", "m": "M", "n": "N", "l": "L", "r": "R"]
        return flat(w.reduce(into: "") { $0 += $1.isUppercase ? String($1) : one[$1] ?? "" })
    }

    private static func flat(_ text: String) -> [Character] {
        text.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
}
