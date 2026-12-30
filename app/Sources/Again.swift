import Foundation

/// كلمة إنجليزية بين كلمات عربية لا يكتبها أحد أحيانًا: العربي يتركها، والإنجليزي ضاع في الكلام الذي حولها. فإذا أُسمعت له وحدها
/// عرفها. وهذا يجد أين يُعاد الإسماع: فراغ فيه صوت لم يكتبه العربي، أو كلمة كتبها وليست عربية.
struct Again {
    /// يُسمع الإنجليزيَّ (أو العربيَّ) ما بين الوقتين وحده.
    var listen: (Bool, Double, Double) -> [Word] = { _, _, _ in [] }
    /// كم ثانية من الصوت المسموع بين الوقتين.
    var voiced: (Double, Double) -> Double = { _, _ in 0 }

    private static let gap = 0.6 // بين كلمتين عربيتين
    private static let longest = 3.0 // أطول من هذا ليس كلمة ضاعت
    static let leading: Set<String> = ["the", "then", "let", "let's", "a", "an", "and", "shall", "i", "in", "ah", "uh", "el", "all", "oh", "so", "will", "well", "were"]

    private var heard: [(arabic: Bool, from: Double, to: Double, words: [Word])] = []
    /// لا يُسمع شيء والكلام مستمر، فذلك يزاحم العربي ويُنقص مراجعته لما كتب. يُسمع حين تنتهي الجملة، وما قبل هذا الوقت وحده.
    var until = -1.0

    /// متى سكت الكلام.
    private var quiet: Double?

    mutating func forget() { (heard, quiet) = ([], nil) }

    private mutating func hear(_ from: Double, _ to: Double, arabic: Bool = false) -> [Word] {
        // أوقات الكلمات تتزحزح قليلًا كلما راجع المودل الجملة.
        if let was = heard.last(where: { $0.arabic == arabic && abs($0.from - from) < 0.16 && abs($0.to - to) < 0.16 }) { return was.words }
        guard to <= until + 0.3 else { return [] }
        let words = listen(arabic, from, to)
        heard.append((arabic, from, to, words))
        return words
    }

    /// كلمات إنجليزية لفراغات العربي. `now`: آخر ما سُمع، فلا يُسأل عن فراغ لم يكتمل. `from`: ما قبله ثبت.
    mutating func fill(_ arabic: [Word], beside english: [Word], outside phrases: [ClosedRange<Double>], from: Double, now: Double, loans: inout Loanwords) -> [Word] {
        var out: [Word] = []
        var now = now
        if let was = quiet, was <= now, voiced(was, now) < 0.1 { now = was } else { quiet = voiced(max(from, now - 0.6), now) < 0.1 ? now : nil }
        for i in 0...arabic.count {
            let a = i > 0 ? arabic[i - 1].end : from, b = i < arabic.count ? arabic[i].start : now
            guard b - a > Self.gap, b - a < Self.longest || i == 0 || i == arabic.count, i < arabic.count || quiet != nil || until == .infinity else { continue }
            let low = max(a, b - Self.longest)
            guard !phrases.contains(where: { $0.lowerBound < b && $0.upperBound > low }) else { continue }
            guard voiced(low + 0.1, b - 0.1) >= 0.25 else { continue }
            func inside(_ words: [Word]) -> [Word] { words.filter { $0.middle > low + 0.1 && $0.middle < b - 0.1 } }
            // بين كلام عربي واضح يُسمع وحده، فما حوله يُضلّ الإنجليزي. وفي كلام إنجليزي يكفي ما سمعه أول مرة.
            let clear = [i - 1, i].allSatisfy { !arabic.indices.contains($0) || (arabic[$0].conf >= 0.7 && !loans.foreign(arabic[$0])) }
            var words = clear && !arabic.isEmpty ? inside(hear(low + 0.1, b - 0.1)) : inside(english)
            if words.isEmpty, clear, !arabic.isEmpty { words = inside(hear(low, b)) }
            // الكلمة العربية بعدها تضيع معها أحيانًا، أو يُلصقها بها الإنجليزي: «drive throughout» مكان «drive through طلبت».
            var back: [Word] = []
            if clear, !arabic.isEmpty, i < arabic.count, b - low > 0.9, !words.isEmpty {
                words = loans.cut(words)
                let end = words.last!.start + 0.15
                back = inside(hear(low + 0.1, b - 0.1, arabic: true)).filter { $0.middle > end && $0.conf >= 0.7 && loans.arabic($0) }
                if let first = back.first { words.removeAll { $0.start > first.start - 0.05 } }
            }
            func extra(_ one: Word) -> Bool { !loans.real(Typist.unmarked(one.text)) || (words.count < 5 && Self.leading.contains(Typist.bare(one.text))) }
            while let one = words.first, extra(one) { words.removeFirst() }
            while let one = words.last, extra(one) { words.removeLast() }
            guard !words.isEmpty, words.allSatisfy({ loans.real(Typist.unmarked($0.text)) }), words.reduce(0, { $0 + Typist.unmarked($1.text).count }) > 3 else { continue }
            // كلام عربي لم يكتبه العربي قد يسمعه الإنجليزي كلمة («become»)، فلا بد من كلمة شائعة فيها. كلمة ناقصة أهون من كلمة لم تُقل.
            let listed = words.map { loans.listed(Typist.bare($0.text)) }
            guard listed.contains(true), zip(words, listed).allSatisfy({ $0.conf >= ($1 ? 0.2 : 0.6) }) else { continue }
            out += words + back.map { Word(text: Typist.unmarked($0.text), start: max($0.start, words.last!.end), end: $0.end, conf: $0.conf, join: nil) }
        }
        return out
    }

    /// ما يسمعه الإنجليزي مكان كلام كتبه العربي وليس عربيًا.
    mutating func over(_ words: ArraySlice<Word>, after: Double, before: Double) -> [Word] {
        hear(max(after, words.first!.start - 0.2, 0), min(before, words.last!.end + 0.3))
    }
}
