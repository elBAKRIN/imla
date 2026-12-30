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
    private var sounded: [String: String?] = [:]

    /// الكلمة الإنجليزية التي قيلت مكان هذه العربية، ومعها ما التصق بأولها: «والبريفيس» ← «وال previous».
    /// `beside`: بجانبها كلمة ثبت أنها إنجليزية، فتكفي ثقة الإنجليزي الأعلى ولو قبلها القاموس («ثرو» بعد «drive»).
    mutating func english(for arabic: Word, in heard: [Word], beside: Bool = false) -> String? {
        let bare = Typist.unmarked(arabic.text)
        guard bare.count > 2, beside || !spelled(bare, "ar"), !Self.surelyArabic(bare) else { return nil }
        var best: (text: String, score: Double)?
        for one in heard where one.middle > arabic.start - Self.near && one.middle < arabic.end + Self.near {
            var text = Typist.unmarked(one.text)
            // «وال connected» يكتبها الإنجليزي «Well-connected».
            if let dash = text.firstIndex(of: "-"), Again.leading.contains(text[..<dash].lowercased()) { text = String(text[text.index(after: dash)...]) }
            guard text.count > 2, !Again.leading.contains(text.lowercased()), one.conf >= (beside ? max(0.7, arabic.conf) : Self.sure), spelled(text, "en") else { continue }
            for prefix in [""] + Self.prefixes where bare.hasPrefix(prefix) && bare.count - prefix.count > 1 {
                let score = likeness(String(bare.dropFirst(prefix.count)), text) - (prefix.isEmpty ? 0 : 0.01)
                if score >= (beside ? 0.75 : Self.alike), score > best?.score ?? 0 { best = ((prefix.isEmpty ? "" : prefix + " ") + small(text), score) }
            }
        }
        // كلمتان أو ثلاث جمعها العربي في واحدة: «البرايفتور» و«drive through».
        if !beside {
            for i in heard.indices where heard[i].start > arabic.start - Self.near {
                for j in i + 1..<max(i + 1, min(i + 3, heard.count)) where heard[j].end < arabic.end + Self.near {
                    let texts = heard[i...j].map { Typist.unmarked($0.text) }
                    guard heard[i...j].allSatisfy({ $0.conf >= Self.sure && !Again.leading.contains(Typist.bare($0.text)) }), texts.allSatisfy({ spelled($0, "en") }) else { continue }
                    for prefix in [""] + Self.prefixes where bare.hasPrefix(prefix) && bare.count - prefix.count > 4 {
                        let score = likeness(String(bare.dropFirst(prefix.count)), texts.joined()) - (prefix.isEmpty ? 0 : 0.01)
                        if score >= 0.7, score > best?.score ?? 0 { best = ((prefix.isEmpty ? "" : prefix + " ") + texts.map { small($0) }.joined(separator: " "), score) }
                    }
                }
            }
        }
        guard let best else { return nil }
        return best.text + arabic.text.dropFirst(bare.count)
    }

    mutating func real(_ english: String) -> Bool { spelled(english, "en") }

    func listed(_ english: String) -> Bool { Self.common.texts.contains(english) }

    mutating func arabic(_ word: Word) -> Bool {
        let bare = Typist.unmarked(word.text)
        return bare.count > 2 && spelled(bare, "ar")
    }

    /// «Drive throughout» و«Drive-through but» أولهما عبارة من القائمة، فيبقى منها ما في القائمة.
    func cut(_ words: [Word]) -> [Word] {
        var parts: [Word] = []
        for one in words { // «Drive-through» كلمتان
            let bits = one.text.split(separator: "-"), each = (one.end - one.start) / Double(max(bits.count, 1))
            for (k, bit) in bits.enumerated() { parts.append(Word(text: String(bit), start: one.start + Double(k) * each, end: one.start + Double(k + 1) * each, conf: one.conf, join: nil)) }
        }
        for i in parts.indices.dropLast() {
            let first = Typist.bare(parts[i].text), second = Typist.bare(parts[i + 1].text)
            guard let phrase = Self.common.texts.first(where: { $0.hasPrefix(first + " ") && (first + " " + second).hasPrefix($0) }) else { continue }
            parts[i + 1].text = String(phrase.dropFirst(first.count + 1))
            return Array(parts[...(i + 1)])
        }
        return parts
    }

    /// حروف لا تُكتب بها كلمة إنجليزية: «دفحنا» كلام عربي ولو لم يعرفها القاموس.
    private static func surelyArabic(_ word: String) -> Bool { word.contains { "حعضظ".contains($0) } }

    /// كتبها العربي وليست عربية.
    mutating func foreign(_ arabic: Word) -> Bool {
        let bare = Typist.unmarked(arabic.text)
        return bare.count > 2 && !spelled(bare, "ar") && !Self.surelyArabic(bare) && !("وفبلكس".contains(bare.first!) && bare.count > 4 && spelled(String(bare.dropFirst()), "ar"))
    }

    /// كلمة شائعة من القائمة قيلت مكان كلمة ليست عربية، وسمعها الإنجليزي حين أُسمعت له وحدها: يكفي فيها شبه أقل.
    mutating func listed(over arabic: Word, in heard: [Word]) -> String? {
        let bare = Typist.unmarked(arabic.text)
        for one in heard where one.conf >= 0.6 {
            let low = Typist.bare(one.text)
            guard Self.common.texts.contains(low), let prefix = ([""] + Self.prefixes).first(where: { bare.hasPrefix($0) && loosely(String(bare.dropFirst($0.count)), low) >= 0.4 }) else { continue }
            return (prefix.isEmpty ? "" : prefix + " ") + low + arabic.text.dropFirst(bare.count)
        }
        return nil
    }

    private func loosely(_ arabic: String, _ english: String) -> Double {
        let a = Self.sounds(arabic: arabic), b = Self.sounds(english: english)
        return min(a.count, b.count) < 2 || max(a.count, b.count) < 3 ? 0 : 1 - Double(Self.distance(a, b)) / Double(max(a.count, b.count))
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
        return words.count > 2 && sure >= 0.6 && Double(real) >= 0.8 * Double(words.count) ? heard[from].start...heard[to].end : nil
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
    private static let common: (exact: [String: String], near: [String: String], sounds: [(way: [Character], full: [Character], text: String)], texts: Set<String>, longest: Int) = {
        var exact: [String: String] = [:], near: [String: String] = [:], spoken: [(way: [Character], full: [Character], text: String)] = [], longest = 1
        let file = Bundle.main.url(forResource: "loanwords", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        for line in file.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: " ").map(String.init)
            for way in parts.dropFirst() {
                let whole = way.replacingOccurrences(of: "_", with: ""), text = parts[0].replacingOccurrences(of: "_", with: " ")
                longest = max(longest, way.split(separator: "_").count)
                exact[plain(whole)] = text
                // «ميتينج» و«ميتينغ» و«ميتينق».
                if whole.hasSuffix("نج") { for end in "غق" { exact[plain(String(whole.dropLast())) + String(end)] = text } }
                near[rough(whole)] = text
                spoken.append((sounds(arabic: whole), full(whole), text))
            }
        }
        return (exact, near, spoken, Set(exact.values.map { $0.lowercased() }), longest)
    }()

    private static func plain(_ word: String) -> String {
        String(word.unicodeScalars.filter { !(0x64B...0x652).contains($0.value) && $0.value != 0x640 }.map { "أإ".unicodeScalars.contains($0) ? "ا" : $0 == "ى" ? "ي" : Character($0) })
    }

    private static func rough(_ word: String) -> String {
        let same: [Character: Character] = ["آ": "ا", "ق": "ج", "غ": "ج", "گ": "ج", "ط": "ت", "ص": "س", "ڤ": "ف", "پ": "ب", "چ": "ش"]
        return String(flat(String(plain(word).replacingOccurrences(of: "تش", with: "ش").map { same[$0] ?? $0 })))
    }

    /// ما في كلام العربي من الكلمات الشائعة: رقم الكلمة ← نصها الإنجليزي، وفارغ لما دخل في التي قبله («جي تي اي» ← «GTA»).
    mutating func common(in words: [Word], beside heard: [Word]) -> [Int: String] {
        var out: [Int: String] = [:]
        var i = 0
        while i < words.count {
            var took = 1
            for count in stride(from: min(Self.common.longest, words.count - i), through: 1, by: -1) {
                let run = words[i..<i + count]
                let bare = run.map { Typist.unmarked($0.text).trimmingCharacters(in: .whitespaces) }
                // كلمات متتابعة بلا وقفة ولا علامة بينها.
                guard zip(run, run.dropFirst()).allSatisfy({ $1.start - $0.end < Self.breath }), zip(run, bare).dropLast().allSatisfy({ $0.text == $1 }),
                      let text = common(bare) ?? (count < 3 && !run.contains { english(for: $0, in: heard) != nil } ? alike(bare) : nil) else { continue }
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

    /// كلمة ليست عربية ولا في القائمة كما كُتبت، لكن نطقها نطق واحدة منها إلا حرفًا: «البرايفتور» ← «ال drive through».
    /// السواكن وحدها لا تكفي («بآياتها» و«video call»)، فتُقارن حروف المد وترتيبها أيضًا.
    private mutating func alike(_ words: [String]) -> String? {
        let whole = words.joined()
        if let was = sounded[whole] { return was }
        var found: String?
        defer { sounded[whole] = .some(found) }
        guard !spelled(words[0], "ar"), !whole.unicodeScalars.contains(where: { (0x64B...0x652).contains($0.value) || $0.value < 0x600 }) else { return nil }
        // «فيتابعك» عربية لا يعرفها القاموس إلا بلا الفاء.
        if let first = words[0].first, "وفبلكس".contains(first), words[0].count > 4, spelled(String(words[0].dropFirst()), "ar") { return nil }
        var best: (text: String, score: Double)?, tied = false
        for prefix in [""] + Self.prefixes where whole.hasPrefix(prefix) && whole.count - prefix.count > 4 {
            let rest = String(whole.dropFirst(prefix.count)), said = Self.sounds(arabic: rest), letters = Self.full(rest)
            for one in Self.common.sounds where min(said.count, one.way.count) > 3 {
                let off = Self.distance(said, one.way), long = max(said.count, one.way.count)
                guard off == 0 || (off == 1 && long > 4 && words.count == 1) else { continue }
                let close = 1 - Double(Self.distance(letters, one.full)) / Double(max(letters.count, one.full.count))
                guard close >= 0.75 else { continue }
                let score = close - (prefix.isEmpty ? 0 : 0.01), text = (prefix.isEmpty ? "" : prefix + " ") + one.text
                if score > best?.score ?? 0 { (best, tied) = ((text, score), false) } else if score == best?.score, text != best?.text { tied = true }
            }
        }
        found = tied ? nil : best?.text
        return found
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
    mutating func small(_ word: String) -> String {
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
        let off = Self.distance(a, b)
        // القصيرة تشبه كلمات كثيرة، فلا تُقبل إلا مطابقة: «سيرتش» ليست «surge».
        let long = max(a.count, b.count)
        let score = min(a.count, b.count) < 2 || (long < 4 && off > 0) ? 0 : 1 - Double(off) / Double(long)
        pairs[key] = score
        return score
    }

    /// كم حرفًا يختلف، وتبديل حرفين متجاورين واحد («ور» و«رو»).
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var rows = [Array(0...b.count)]
        for i in a.indices {
            var row = [i + 1]
            for j in b.indices {
                var now = min(rows[i][j + 1] + 1, row[j] + 1, rows[i][j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { now = min(now, rows[i - 1][j - 1] + 1) }
                row.append(now)
            }
            rows.append(row)
        }
        return rows[a.count][b.count]
    }

    /// السواكن وحروف المد معًا.
    private static func full(_ arabic: String) -> [Character] {
        flat(plain(arabic).replacingOccurrences(of: "تش", with: "چ").reduce(into: "") { $0 += arabicSounds[$1] ?? (["ا": "a", "آ": "a", "و": "w", "ي": "y"][$1] ?? "") })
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
