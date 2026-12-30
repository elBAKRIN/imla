import Foundation

/// يختار بين ما سمعته كل لغة من الصوت نفسه.
///
/// كل مودل يسمع الكلام كله بلغته، فيكتب كلام لغته بثقة عالية، ويكتب كلام الأخرى بثقة منخفضة أو لا يكتبه. فيُختار لكل لحظة
/// الأوثق، ولا يُنتقل من لغة إلى أخرى إلا إذا زادت الثقة زيادة تستحق (`switching`)، فلا تتبدّل اللغة لكلمة عابرة. ويُحسب ذلك
/// للجملة كلها معًا (Viterbi) لا كلمة كلمة.
struct Choice {
    private struct Side {
        var done: [Word] = [] // ثبت في لغته ولم يُختر بعد
        var open: [Word] = []
    }

    private static let step = 0.05 // ثانية
    private static let around = 0.2 // ما حول الكلمة يُحسب منها
    private static let switching = 0.9 // ثقة كاملة مدة 0.9 ثانية
    private static let easy = 0.35 // وإلى عبارة كتب العربي مكانها ما ليس عربيًا
    private static let least = 0.35 // كلمة صحيحة قد تأتي بثقة صفر
    private static let silence = 1.6 // بعده سكوت بهذا الطول: سمعتها اللغتان كاملة
    private static let patience = 0.8 // ثانية تُسمع بعد أن تُثبّت لغة جملتها، فقد تكون الأخرى لم تسمعها كاملة بعد

    private var sides: [Side]
    private var ends: [(side: Int, at: Double, due: Double)] = []
    private var cut = -1.0

    /// رقم العربية ورقم الإنجليزية إن عملتا معًا.
    private let mixed: (ar: Int, en: Int)?
    private var loans = Loanwords()
    var again = Again()
    private var now = 0.0

    init(_ langs: [String]) {
        sides = Array(repeating: Side(), count: langs.count)
        let bases = langs.map(Catalog.base)
        if let ar = bases.firstIndex(of: "ar"), let en = bases.firstIndex(of: "en") { mixed = (ar, en) } else { mixed = nil }
    }

    mutating func commit(_ side: Int, _ words: [Word], now: Double) {
        sides[side].done += words
        sides[side].open = []
        if let last = words.last { ends.append((side, last.end + Self.step, sides.count > 1 ? min(now + Self.patience, max(now, last.end + Self.silence)) : now)) }
    }

    mutating func partial(_ side: Int, _ words: [Word]) { sides[side].open = words }

    /// كلمات الجملة التالية التي ثبتت، أو nil إن لم يثبت شيء. تثبت حين تثبّتها اللغة التي قيلت بها.
    mutating func next(now: Double) -> [String]? {
        self.now = now
        again.until = -1
        // كلمة إنجليزية في آخر الكلام سمعها الإنجليزي وحدها: لا مودل يثبّتها، فتثبت بعد السكوت.
        if let mixed, ends.isEmpty, sides.allSatisfy({ $0.done.isEmpty && $0.open.isEmpty }) {
            again.until = now
            if let last = pick().last, now - last.word.end > Self.silence { ends.append((mixed.ar, last.word.end + Self.step, now)) }
            again.until = -1
        }
        while let end = ends.first, end.due <= now {
            ends.removeFirst()
            guard end.at > cut else { continue }
            again.until = end.at
            // ما بعدها يدل على لغتها أيضًا.
            let picked = pick().filter { $0.word.middle <= end.at }
            guard picked.last?.side == end.side else { continue }
            close(end.at)
            return Self.texts(picked)
        }
        return nil
    }

    mutating func finish(now: Double) -> [String] {
        self.now = now
        again.until = .infinity
        ends = []
        let picked = pick()
        close(.infinity)
        return Self.texts(picked)
    }

    /// ما لم يثبت بعد، كل كلمة ومعها الفراغ الذي قبلها.
    mutating func hearing() -> [String] {
        again.until = -1
        return Self.texts(pick())
    }

    private mutating func close(_ at: Double) {
        cut = at
        again.forget()
        for i in sides.indices {
            sides[i].done.removeAll { $0.middle <= at }
            sides[i].open.removeAll { $0.middle <= at }
        }
    }

    typealias Picked = (side: Int, word: Word)

    private mutating func pick() -> [Picked] {
        var heard = sides.map { ($0.done + $0.open).filter { $0.middle > cut } }
        // ما ضاع بين الكلمات العربية يُوضع بينها.
        var alone: [Double: String] = [:]
        if let mixed {
            let arabic = heard[mixed.ar], before = common(heard)
            // جملة إنجليزية كاملة لا تُقطّع كلمات.
            let whole = arabic.indices.compactMap { before[$0] == nil ? loans.phrase(over: arabic[$0], in: heard[mixed.en]) : nil }
            let odd = arabic.indices.map { i in
                before[i] == nil && arabic[i].text.count > 2 && !whole.contains { $0.contains(arabic[i].middle) } && (loans.foreign(arabic[i]) || arabic[i].conf < 0.5) && loans.english(for: arabic[i], in: heard[mixed.en]) == nil
            }
            var i = 0
            while i < arabic.count {
                var j = i
                while odd[i], j + 1 < arabic.count, odd[j + 1], arabic[j + 1].start - arabic[j].end < 0.3 { j += 1 }
                defer { i = j + 1 }
                let next = j + 1 < arabic.count ? arabic[j + 1].start : now
                guard odd[i], j - i < 3, j + 1 < arabic.count || next - arabic[j].end > 0.3 else { continue }
                let words = again.over(arabic[i...j], after: i > 0 ? arabic[i - 1].end : max(cut, 0), before: next)
                var one = arabic[i]
                one.text = arabic[i...j].map { Typist.unmarked($0.text) }.joined() + arabic[j].text.dropFirst(Typist.unmarked(arabic[j].text).count)
                guard let text = loans.english(for: one, in: words) ?? loans.listed(over: one, in: words) else { continue }
                for k in i...j { alone[arabic[k].start] = k == i ? text : "" }
            }
            let fill = again.fill(arabic, beside: heard[mixed.en], outside: whole, from: max(cut, 0), now: now, loans: &loans)
            for one in fill {
                var one = one
                if one.text.unicodeScalars.first!.value < 0x600 {
                    one.text = loans.small(Typist.unmarked(one.text))
                    alone[one.start] = one.text
                }
                heard[mixed.ar].append(one)
            }
            heard[mixed.ar].sort { $0.start < $1.start }
        }
        let all = heard.enumerated().flatMap { i, words in words.map { (side: i, word: $0) } }
        var common = common(heard)
        if let mixed { for (i, w) in heard[mixed.ar].enumerated() { if let text = alone[w.start], common[i] == nil { common[i] = text } } }
        guard sides.count > 1, Set(all.map(\.side)).count > 1 else {
            guard let mixed, all.first?.side == mixed.ar else { return all }
            return all.enumerated().map { i, one in
                var one = one
                if let text = common[i] { one.word.text = text }
                return one
            }
        }
        let from = all.map(\.word.start).min()! - Self.around
        let count = Int((all.map(\.word.end).max()! + Self.around - from) / Self.step) + 1
        // كلمة كتبها العربي وليست عربية، وسمعها الإنجليزي: لا يُحسب للعربي فيها شيء.
        var english: [Double: String] = [:], lost = Set<Double>(), phrases: [ClosedRange<Double>] = []
        var raised: [Double: Double] = [:]
        if let mixed {
            for (i, w) in heard[mixed.ar].enumerated() {
                if let text = common[i] {
                    english[w.start] = text
                    raised[w.start] = loans.alone(w, among: heard[mixed.ar], common: common, in: heard[mixed.en])
                    continue
                }
                if let text = loans.english(for: w, in: heard[mixed.en]) { english[w.start] = text; lost.insert(w.start) }
                if let phrase = loans.phrase(over: w, in: heard[mixed.en]) { phrases.append(phrase); lost.insert(w.start) }
            }
        }
        let shares = mixed.map { loans.shares(of: heard[$0.en], against: heard[$0.ar], common: common) } ?? []
        let sure = heard.enumerated().map { side, words in
            var line = [Double](repeating: 0, count: count)
            for (n, w) in words.enumerated() where side != mixed?.ar || !lost.contains(w.start) {
                let share = side == mixed?.en ? shares[n] : 1
                let a = max(0, Int((w.start - Self.around - from) / Self.step)), b = min(count - 1, Int((w.end + Self.around - from) / Self.step))
                if a <= b { for i in a...b { line[i] = max(line[i], max(w.conf, Self.least) * share, side == mixed?.ar ? raised[w.start] ?? 0 : 0) } }
            }
            return line
        }
        var best = [Double](repeating: 0, count: sides.count)
        var back: [[Int]] = []
        for i in 0..<count {
            let top = best.indices.max { best[$0] < best[$1] }!
            var came = Array(best.indices)
            var now = best
            let time = from + Double(i) * Self.step
            let price = phrases.contains { $0.lowerBound - Self.around <= time && time <= $0.upperBound + 2 * Self.around } ? Self.easy : Self.switching
            for s in best.indices {
                if best[top] - price > best[s] {
                    came[s] = top
                    now[s] = best[top] - price
                }
                now[s] += sure[s][i] * Self.step
            }
            best = now
            back.append(came)
        }
        var path = [Int](repeating: best.indices.max { best[$0] < best[$1] }!, count: count)
        for i in stride(from: count - 1, to: 0, by: -1) { path[i - 1] = back[i][path[i]] }
        var picked = all.filter { path[min(count - 1, max(0, Int(($0.word.middle - from) / Self.step)))] == $0.side }
            .sorted { $0.word.start < $1.word.start }
        guard let mixed, !english.isEmpty else { return picked }
        for i in picked.indices where picked[i].side == mixed.ar {
            let w = picked[i].word
            let beside = [i - 1, i + 1].contains { picked.indices.contains($0) && picked[$0].side == mixed.ar && english[picked[$0].word.start] != nil }
            if let text = english[w.start] ?? (beside ? loans.english(for: w, in: heard[mixed.en], beside: true) : nil) { picked[i].word.text = text }
        }
        return picked
    }

    private mutating func common(_ heard: [[Word]]) -> [Int: String] { mixed.map { loans.common(in: heard[$0.ar], beside: heard[$0.en]) } ?? [:] }

    private static func texts(_ picked: [Picked]) -> [String] {
        var out: [String] = []
        for (i, one) in picked.enumerated() {
            var text = one.word.text
            // «...» يضعها المودل لكلام لم يكتمل، لا علامة قالها أحد.
            while text.hasSuffix("...") { text.removeLast(3) }
            // نقطة وضعتها لغة لأن الكلام انتقل إلى الأخرى في الجملة نفسها.
            if i + 1 < picked.count, picked[i + 1].side != one.side, picked[i + 1].word.start - one.word.end < 0.5, text.hasSuffix(".") { text.removeLast() }
            if text.isEmpty { continue }
            let glued = one.word.join == true && i > 0 && picked[i - 1].side == one.side
            out.append(out.isEmpty || glued ? text : " " + text)
        }
        return out
    }
}
