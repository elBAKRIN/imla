import Foundation

/// يكتب الكلام في الخانة وصاحبه يتكلم: الكلمة حين تستقر، ثم الجملة كما ثبتت، ولا يمسح إلا ما اختلف.
final class Typist {
    /// يمسح من آخر ما كُتب عددًا من الحروف ثم يكتب.
    var put: (_ back: Int, _ text: String) -> Void = { _, _ in }

    /// كلمة لم تتغيّر هذه المدة تُكتب، والأخيرة بعد مدة أطول لأنها قد تكون نصف كلمة.
    static var settle = 0.6, settleLast = 1.0

    private var typed: [String] = [] // مما لم يثبت بعد، كما كُتب
    private var seen: [(word: String, since: Double)] = []
    private var ours = true // لم يكتب صاحب الجهاز بيده ولم ينتقل منذ أول الجملة
    private var before = false // كُتبت جملة قبلها، فبينهما فراغ
    private var lost: Double? // منذ متى لا يُسمع ما كُتب

    func start() {
        typed = []
        seen = []
        ours = true
        before = false
        lost = nil
    }

    /// كتب صاحب الجهاز شيئًا أو نقر مكانًا آخر: ما كُتب قبل ذلك لا يُمسح، ويُكمَل بعده.
    func touched() {
        if !typed.isEmpty { ours = false }
        before = false
    }

    func hear(_ heard: [String], at now: Double) {
        let words = spaced(heard)
        // كلمة كُتبت ثم تبيّن أنها لم تُقل.
        if words.isEmpty, !typed.isEmpty {
            if now - (lost ?? now) >= Self.settleLast { drop() }
            lost = lost ?? now
            return
        }
        lost = nil
        seen = words.enumerated().map { i, w in
            i < seen.count && Self.bare(seen[i].word) == Self.bare(w) ? (w, seen[i].since) : (w, now)
        }
        // حرف بحركات مركّبة (الهندية والتايلندية…) لا يُمسح حرفًا حرفًا بثقة، فتُكتب جملته حين تثبت.
        guard !words.contains(where: { $0.contains { $0.unicodeScalars.count > 1 } }) else { return }
        var ready = 0
        for (i, one) in seen.enumerated() {
            guard now - one.since >= (i == seen.count - 1 ? Self.settleLast : Self.settle) else { break }
            ready = i + 1
        }
        guard ready > 0 else { return }
        guard let wrong = zip(typed, words).enumerated().first(where: { Self.bare($1.0) != Self.bare($1.1) })?.offset else { return add(words, from: typed.count, to: ready) }
        // كلمة كُتبت ثم سُمعت أوضح مع ما بعدها. القريبة تُصحَّح حين تستقر، والبعيدة مع آخر الجملة كي لا يُمسح سطر أمام صاحبه،
        // وتكمل الكتابة بعدها.
        if typed[wrong...].reduce(0, { $0 + $1.count }) > Self.near, let next = place(words) { return add(words, from: next, to: ready) }
        if ready >= typed.count, ours { rewrite(Array(typed[..<wrong]) + ending(words[wrong..<ready])) }
    }

    private func add(_ words: [String], from: Int, to: Int) {
        guard to > from else { return }
        // العلامة بعد آخر كلمة قد تتغيّر، فتُكتب مع التي بعدها.
        let mark = from > 0 ? closing(words[from - 1]) : ""
        if !mark.isEmpty { typed[typed.count - 1] += mark }
        let next = ending(words[from..<to])
        typed += next
        put(0, mark + next.joined())
    }

    /// ما بعد آخر كلمة كُتبت، وقد زاد ما قبلها كلمة أو نقص.
    private func place(_ words: [String]) -> Int? {
        [0, 1, -1, 2, -2].map { typed.count + $0 }.first { $0 > 0 && $0 <= words.count && Self.bare(words[$0 - 1]) == Self.bare(typed[typed.count - 1]) }
    }

    private func ending(_ words: ArraySlice<String>) -> [String] {
        words.dropLast() + words.suffix(1).map(Self.unmarked)
    }

    /// يمسح من آخر ما كُتب ما اختلف وحده ويكتب مكانه.
    private func rewrite(_ words: [String]) {
        let was = Array(typed.joined()), will = Array(words.joined())
        let same = zip(was, will).prefix { $0 == $1 }.count
        typed = words
        if was.count > same || will.count > same { put(was.count - same, String(will[same...])) }
    }

    func commit(_ heard: [String]) {
        let words = spaced(heard)
        // قد يكون كُتب من الجملة التالية شيء قبل أن تثبت هذه: يبقى.
        let count = [0, 1, -1, 2, -2].map { words.count + $0 }.first { $0 > 0 && $0 < typed.count && Self.bare(typed[$0 - 1]) == Self.bare(words[words.count - 1]) } ?? words.count
        let mine = Array(typed.prefix(count)), after = Array(typed.dropFirst(count))
        defer {
            typed = after
            seen = Array(seen.dropFirst(words.count))
            before = true
        }
        guard ours else {
            put(0, words.dropFirst(mine.count).joined())
            ours = true
            return
        }
        // فاصلة تغيّرت في أول الجملة لا تستحق أن تُمسح الجملة وتُكتب من جديد أمام صاحبها.
        var final = words
        var left = (words + after).reduce(0) { $0 + $1.count }
        for (i, word) in mine.prefix(words.count).enumerated() {
            left -= words[i].count
            guard Self.bare(word) == Self.bare(words[i]) else { break }
            if left > Self.near { final[i] = word }
        }
        rewrite(final + after)
    }

    /// فراغ بعد آخر الكلام، ليكمل صاحبه بيده.
    func finish() {
        drop()
        if before { put(0, " ") }
    }

    private func drop() {
        if ours { rewrite([]) }
        typed = []
        ours = true
        lost = nil
    }

    /// الفراغ بين جملة والتي قبلها، ولا فراغ في الصينية واليابانية.
    private func spaced(_ words: [String]) -> [String] {
        guard before, let first = words.first, let c = first.unicodeScalars.first?.value, !(0x2E80...0x9FFF).contains(c) else { return words }
        return [" " + first] + words.dropFirst()
    }

    private static let near = 25 // حرفًا من آخر ما كُتب
    private static let marks = CharacterSet(charactersIn: ".,،؛;:؟?!…。？！，、۔।")

    static func unmarked(_ word: String) -> String {
        var w = word
        while let last = w.unicodeScalars.last, marks.contains(last), w.count > 1 { w.unicodeScalars.removeLast() }
        return w
    }

    static func bare(_ word: String) -> String { unmarked(word).trimmingCharacters(in: .whitespaces).lowercased() }

    /// العلامة التي ظهرت بعد آخر كلمة كُتبت بلا علامة.
    private func closing(_ word: String) -> String {
        guard let last = typed.last, Self.unmarked(last) == last else { return "" }
        return String(word.dropFirst(Self.unmarked(word).count))
    }
}
