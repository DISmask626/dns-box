import Foundation

struct GenPlan {
    let rule: ParsedRule
    let share: Int
    let dup: Int
}

enum Generator {
    private static let digits = Array("0123456789")
    private static let letters = Array("abcdefghijklmnopqrstuvwxyz")
    private static let cnHead = Array("晨云山书星水林风花月海天青碧雅静清朗明远梦诗画墨竹松梅兰荷桂")
    private static let cnMid = Array("光间塔阁野墨川楼河雨霜露霞辰曦阳宇轩涵泽柏松梅兰菊荷桂溪桥岸渡舟")
    private static let cnTail = Array("里间阁楼塔园居轩庭苑府舍亭台岸畔洲岛川谷峰岭湖海江河")

    static func randCn(_ n: Int) -> String {
        var out = ""
        var prev: Character?
        for i in 0..<n {
            let pool: [Character]
            if i == 0 {
                pool = cnHead
            } else if i == n - 1 {
                pool = cnTail
            } else {
                pool = cnMid
            }
            var ch = pool.randomElement() ?? "山"
            var guardCount = 0
            while ch == prev && guardCount < 20 {
                ch = pool.randomElement() ?? ch
                guardCount += 1
            }
            out.append(ch)
            prev = ch
        }
        return out
    }

    static func randStr(_ len: Int, _ type: SegmentType) -> String {
        switch type {
        case .chinese:
            return randCn(len)
        case .digits:
            return String((0..<len).map { _ in digits.randomElement() ?? "0" })
        case .letters:
            return String((0..<len).map { _ in letters.randomElement() ?? "a" })
        case .mixed:
            let pool = digits + letters
            return String((0..<len).map { _ in pool.randomElement() ?? "a" })
        }
    }

    static func reverses(_ s: String) -> Bool {
        return s == String(s.reversed())
    }

    static func hasSequence(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        if bytes.count < 3 { return false }
        for i in 0..<(bytes.count - 2) {
            let a = Int(bytes[i])
            let b = Int(bytes[i + 1])
            let c = Int(bytes[i + 2])
            if abs(b - a) == 1 && abs(c - b) == 1 && (b - a) == (c - b) { return true }
        }
        return false
    }

    static func hasNonAdjacentDup(_ s: String) -> Bool {
        var first: [Character: Int] = [:]
        for (i, ch) in s.enumerated() {
            if let f = first[ch] {
                if i - f > 1 { return true }
            } else {
                first[ch] = i
            }
        }
        return false
    }

    static func hasPair(_ s: String) -> Bool {
        return s.range(of: "(\\d)\\1", options: .regularExpression) != nil
    }

    static func hasTriple(_ s: String) -> Bool {
        return s.range(of: "(\\d)\\1{2}", options: .regularExpression) != nil
    }

    static func violates(_ body: String, _ constraints: [FormatConstraint]) -> Bool {
        for c in constraints {
            switch c.kind {
            case .sequence:
                if hasSequence(body) { return true }
            case .pair:
                if hasPair(body) { return true }
            case .triple:
                if hasTriple(body) { return true }
            case .palindrome:
                if reverses(body) { return true }
            case .exclude:
                if !c.value.isEmpty && body.contains(c.value) { return true }
            }
        }
        return false
    }

    static func genOne(rule: ParsedRule, needDup: Bool) throws -> String {
        let isCJK = rule.hasChinese
        let startedAt = Date().timeIntervalSinceReferenceDate
        for attempt in 0..<50_000 {
            if attempt % 512 == 0 {
                if Task.isCancelled { throw GenerationError.cancelled }
                if Date().timeIntervalSinceReferenceDate - startedAt > 3.0 {
                    throw GenerationError.message("生成超时：规则约束太严或可用组合不足，请放宽条件后重试")
                }
            }
            var body = ""
            for seg in rule.segments {
                body += randStr(seg.count, seg.type)
            }
            if body.count < 3 { continue }
            if !isCJK && (reverses(body) || hasSequence(body)) { continue }
            if !isCJK && needDup && body.count >= 4 && !hasNonAdjacentDup(body) { continue }
            if violates(body, rule.constraints) { continue }
            return body + "." + rule.suffix
        }
        throw GenerationError.message("无法生成足够数量的合规域名，请减少数量或更换格式")
    }

    static func makeGenPlans(_ rules: [ParsedRule], total: Int) throws -> [GenPlan] {
        if rules.isEmpty { throw GenerationError.message("请先输入域名格式") }
        if total < rules.count {
            throw GenerationError.message("数量不能小于规则数（\(rules.count) 条规则）")
        }
        let n = rules.count
        let base = total / n
        let rem = total % n
        let dupTotal = min(6, total)
        let dupBase = dupTotal / n
        let dupRem = dupTotal % n
        var plans: [GenPlan] = []
        for (i, rule) in rules.enumerated() {
            let share = base + (i < rem ? 1 : 0)
            let dup = min(dupBase + (i < dupRem ? 1 : 0), share)
            plans.append(GenPlan(rule: rule, share: share, dup: dup))
        }
        return plans
    }

    /// 在主线程上分片生成；每 12ms 通过 progress 回报进度并让出主线程刷新 UI。
    @MainActor
    static func generateAll(
        rules: [ParsedRule],
        total: Int,
        progress: (Int, Int) -> Void
    ) async throws -> (domains: [String], plans: [GenPlan]) {
        let plans = try makeGenPlans(rules, total: total)
        var seen = Set<String>()
        var domains: [String] = []
        progress(0, total)
        for plan in plans {
            var made = 0
            var dupMade = 0
            var tries = 0
            var lastTick = Date().timeIntervalSinceReferenceDate
            while made < plan.share {
                if Task.isCancelled { throw GenerationError.cancelled }
                let need = dupMade < plan.dup
                let d = try genOne(rule: plan.rule, needDup: need)
                if seen.contains(d) {
                    tries += 1
                    if tries > 30_000 {
                        throw GenerationError.message("该格式可用组合不足，请减少数量")
                    }
                    continue
                }
                seen.insert(d)
                domains.append(d)
                made += 1
                tries = 0
                if need { dupMade += 1 }
                let now = Date().timeIntervalSinceReferenceDate
                if now - lastTick > 0.012 {
                    progress(domains.count, total)
                    lastTick = now
                    await Task.yield()
                }
            }
            progress(domains.count, total)
        }
        return (domains, plans)
    }
}
