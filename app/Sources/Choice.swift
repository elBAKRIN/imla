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
    private static let least = 0.35 // كلمة صحيحة قد تأتي بثقة صفر
    private static let silence = 1.6 // بعده سكوت بهذا الطول: سمعتها اللغتان كاملة
    private static let patience = 0.8 // ثانية تُسمع بعد أن تُثبّت لغة جملتها، فقد تكون الأخرى لم تسمعها كاملة بعد

    private var sides: [Side]
    private var ends: [(side: Int, at: Double, due: Double)] = []
    private var cut = -1.0

    init(count: Int) { sides = Array(repeating: Side(), count: count) }

    mutating func commit(_ side: Int, _ words: [Word], now: Double) {
        sides[side].done += words
        sides[side].open = []
        if let last = words.last { ends.append((side, last.end + Self.step, sides.count > 1 ? min(now + Self.patience, max(now, last.end + Self.silence)) : now)) }
    }

    mutating func partial(_ side: Int, _ words: [Word]) { sides[side].open = words }

    /// كلمات الجملة التالية التي ثبتت، أو nil إن لم يثبت شيء. تثبت حين تثبّتها اللغة التي قيلت بها.
    mutating func next(now: Double) -> [String]? {
        while let end = ends.first, end.due <= now {
            ends.removeFirst()
            guard end.at > cut else { continue }
            // ما بعدها يدل على لغتها أيضًا.
            let picked = pick().filter { $0.word.middle <= end.at }
            guard picked.last?.side == end.side else { continue }
            close(end.at)
            return Self.texts(picked)
        }
        return nil
    }

    mutating func finish() -> [String] {
        ends = []
        let picked = pick()
        close(.infinity)
        return Self.texts(picked)
    }

    /// ما لم يثبت بعد، كل كلمة ومعها الفراغ الذي قبلها.
    var hearing: [String] { Self.texts(pick()) }

    private mutating func close(_ at: Double) {
        cut = at
        for i in sides.indices {
            sides[i].done.removeAll { $0.middle <= at }
            sides[i].open.removeAll { $0.middle <= at }
        }
    }

    typealias Picked = (side: Int, word: Word)

    private func pick() -> [Picked] {
        let heard = sides.map { ($0.done + $0.open).filter { $0.middle > cut } }
        let all = heard.enumerated().flatMap { i, words in words.map { (side: i, word: $0) } }
        guard sides.count > 1, Set(all.map(\.side)).count > 1 else { return all }
        let from = all.map(\.word.start).min()! - Self.around
        let count = Int((all.map(\.word.end).max()! + Self.around - from) / Self.step) + 1
        let sure = heard.map { words in
            var line = [Double](repeating: 0, count: count)
            for w in words {
                let a = max(0, Int((w.start - Self.around - from) / Self.step)), b = min(count - 1, Int((w.end + Self.around - from) / Self.step))
                if a <= b { for i in a...b { line[i] = max(line[i], w.conf, Self.least) } }
            }
            return line
        }
        var best = [Double](repeating: 0, count: sides.count)
        var back: [[Int]] = []
        for i in 0..<count {
            let top = best.indices.max { best[$0] < best[$1] }!
            var came = Array(best.indices)
            var now = best
            for s in best.indices {
                if best[top] - Self.switching > best[s] {
                    came[s] = top
                    now[s] = best[top] - Self.switching
                }
                now[s] += sure[s][i] * Self.step
            }
            best = now
            back.append(came)
        }
        var path = [Int](repeating: best.indices.max { best[$0] < best[$1] }!, count: count)
        for i in stride(from: count - 1, to: 0, by: -1) { path[i - 1] = back[i][path[i]] }
        return all.filter { path[min(count - 1, max(0, Int(($0.word.middle - from) / Self.step)))] == $0.side }
            .sorted { $0.word.start < $1.word.start }
    }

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
