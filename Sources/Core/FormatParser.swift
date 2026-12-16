import Foundation

func rx(_ pattern: String) -> NSRegularExpression {
    guard let re = try? NSRegularExpression(pattern: pattern) else {
        fatalError("invalid regex: \(pattern)")
    }
    return re
}

extension NSRegularExpression {
    func allMatches(in text: String) -> [NSTextCheckingResult] {
        matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}

enum DomainFormatParser {
    static let segTypesPattern = "混合|数字|数位|位数|英文字母|字母|英文|汉字字符|中文字|汉字|中文"
    static let segTypeNames: Set<String> = [
        "混合", "数字", "数位", "位数", "英文字母", "字母", "英文", "汉字字符", "中文字", "汉字", "中文"
    ]

    private static let ipv4Re = rx("(^|[^\\d.])(\\d{1,3}(?:\\.\\d{1,3}){3})(?::\\d{1,5})?(?![\\d.])")
    private static let segRe = rx("^(\\d+|[零〇一二两三四五六七八九十]+)?\\s*位?\\s*(\(segTypesPattern))$")
    private static let constraintRe = rx("(?:不要|排除|去除|不含|禁止|不能有|不能含|不允许|别要|勿用)\\s*(顺子|连号|对子|豹子|回文|对称|[0-9A-Za-z]{1,12})")
    private static let bareAliasRe = rx("[，,;；、\\s](顺子|连号|对子|豹子|回文|对称)(?=[，,;；、\\s]|$)")
    private static let suffixRe = rx("(?:\\.|\\+)\\s*([A-Za-z]{2,10}|[\\u4e00-\\u9fff]{2,})(?![A-Za-z0-9\\u4e00-\\u9fff])")
    private static let bodyRe = rx("((?:\\d+|[零〇一二两三四五六七八九十]+)?\\s*位?\\s*(?:\(segTypesPattern))(?:\\s*(?:\\+|加|和|与)\\s*(?:\\d+|[零〇一二两三四五六七八九十]+)?\\s*位?\\s*(?:\(segTypesPattern)))*)\\s*$")
    private static let sepRe = rx("\\s*[+加和与]\\s*")
    private static let alphaNumRe = rx("^[A-Za-z0-9]+$")
    private static let hanRe = rx("^[\\u4e00-\\u9fff]+$")
    private static let chunkSplitRe = rx("[\\s,，;；|、]+")

    static func stripIPv4(_ text: String) -> String {
        return ipv4Re.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "$1 ")
    }

    static func toInt(_ s: String) -> Int? {
        if s.isEmpty { return nil }
        if let v = Int(s) { return v }
        let cn: [Character: Int] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
        ]
        if s == "十" { return 10 }
        let parts = s.components(separatedBy: "十")
        if parts.count == 2 {
            if (parts[0].isEmpty || parts[0].count == 1) && (parts[1].isEmpty || parts[1].count == 1) {
                var tens = 1
                if !parts[0].isEmpty {
                    guard let d = cn[Character(parts[0])] else { return nil }
                    tens = d
                }
                var ones = 0
                if !parts[1].isEmpty {
                    guard let d = cn[Character(parts[1])] else { return nil }
                    ones = d
                }
                return tens * 10 + ones
            }
            return nil
        }
        if s.count == 1, let d = cn[Character(s)] { return d }
        return nil
    }

    static func aliasToConstraint(_ word: String) -> FormatConstraint {
        switch word {
        case "顺子", "连号":
            return FormatConstraint(kind: .sequence, label: "顺子", value: "sequence")
        case "对子":
            return FormatConstraint(kind: .pair, label: "对子", value: "pair")
        case "豹子":
            return FormatConstraint(kind: .triple, label: "豹子", value: "triple")
        case "回文", "对称":
            return FormatConstraint(kind: .palindrome, label: "回文", value: "palindrome")
        default:
            return FormatConstraint(kind: .exclude, label: word, value: word)
        }
    }

    static func pullConstraints(_ text: String) -> [FormatConstraint] {
        var out: [FormatConstraint] = []
        var seen = Set<String>()
        func add(_ word: String) {
            let c = aliasToConstraint(word)
            if seen.insert(c.key).inserted { out.append(c) }
        }
        let ns = text as NSString
        for m in constraintRe.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            add(ns.substring(with: m.range(at: 1)))
        }
        for m in bareAliasRe.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            add(ns.substring(with: m.range(at: 1)))
        }
        return out
    }

    static func serializeConstraints(_ list: [FormatConstraint]) -> String {
        var parts: [String] = []
        var lastLabel: String?
        for c in list {
            if c.kind == .exclude {
                parts.append("排除" + c.value)
                lastLabel = nil
            } else if let last = lastLabel, last == c.label {
                parts.append(c.label)
                lastLabel = c.label
            } else {
                parts.append("不要" + c.label)
                lastLabel = c.label
            }
        }
        return parts.joined(separator: ",")
    }

    private static func normalizeType(_ s: String) -> SegmentType? {
        switch s {
        case "数字", "数位", "位数": return .digits
        case "英文", "字母", "英文字母": return .letters
        case "混合": return .mixed
        case "汉字", "中文", "汉字字符", "中文字": return .chinese
        default: return nil
        }
    }

    private static func parseSegments(_ core: String) -> [DomainSegment]? {
        let normalized = sepRe.stringByReplacingMatches(in: core, range: NSRange(location: 0, length: (core as NSString).length), withTemplate: "|")
        let parts = normalized.split(separator: "|", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        if parts.isEmpty { return nil }
        var segments: [DomainSegment] = []
        for part in parts {
            if part.isEmpty { return nil }
            let pns = part as NSString
            if let mm = segRe.firstMatch(in: part, range: NSRange(location: 0, length: pns.length)) {
                let countRange = mm.range(at: 1)
                let countStr = countRange.location != NSNotFound ? pns.substring(with: countRange) : ""
                let typeStr = pns.substring(with: mm.range(at: 2))
                guard let count = toInt(countStr) else {
                    if !segments.isEmpty {
                        segments[segments.count - 1].type = .mixed
                        continue
                    }
                    return nil
                }
                guard let type = normalizeType(typeStr) else { return nil }
                if count < 1 || count > 63 { return nil }
                segments.append(DomainSegment(count: count, type: type))
            } else if segTypeNames.contains(part), !segments.isEmpty {
                segments[segments.count - 1].type = .mixed
            } else {
                return nil
            }
        }
        return segments
    }

    static func parseOne(_ raw: String) -> ParsedRule? {
        var text = raw.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        text = stripIPv4(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let constraints = pullConstraints(text)
        text = constraintRe.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        text = bareAliasRe.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let tns = text as NSString
        let sm = suffixRe.matches(in: text, range: NSRange(location: 0, length: tns.length))
        guard let last = sm.last else { return nil }
        let suffix = tns.substring(with: last.range(at: 1)).lowercased()
        let coreText = tns.substring(to: last.range.location).trimmingCharacters(in: .whitespacesAndNewlines)

        var segments: [DomainSegment] = []
        let cns = coreText as NSString
        if let bm = bodyRe.firstMatch(in: coreText, range: NSRange(location: 0, length: cns.length)) {
            let core = cns.substring(with: bm.range(at: 1)).trimmingCharacters(in: .whitespaces)
            guard let segs = parseSegments(core) else { return nil }
            segments = segs
        } else {
            let compact = coreText.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            if compact.count < 3 || compact.count > 63 { return nil }
            let nns = compact as NSString
            if alphaNumRe.firstMatch(in: compact, range: NSRange(location: 0, length: nns.length)) != nil {
                let hasDigit = compact.rangeOfCharacter(from: .decimalDigits) != nil
                let hasAlpha = compact.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")) != nil
                let type: SegmentType = (hasDigit && hasAlpha) ? .mixed : (hasDigit ? .digits : .letters)
                segments = [DomainSegment(count: compact.count, type: type)]
            } else if hanRe.firstMatch(in: compact, range: NSRange(location: 0, length: nns.length)) != nil {
                segments = [DomainSegment(count: compact.count, type: .chinese)]
            } else {
                return nil
            }
        }
        let total = segments.reduce(0) { $0 + $1.count }
        guard !segments.isEmpty, total >= 3, total <= 63 else { return nil }
        return ParsedRule(segments: segments, suffix: suffix, constraints: constraints)
    }

    static func extractRules(_ input: String) -> [ParsedRule] {
        var out: [ParsedRule] = []
        var index: [String: Int] = [:]
        func add(_ rule: ParsedRule) {
            if let i = index[rule.key] {
                if out[i].constraints.isEmpty && !rule.constraints.isEmpty { out[i] = rule }
            } else {
                index[rule.key] = out.count
                out.append(rule)
            }
        }
        let lines = input.components(separatedBy: CharacterSet.newlines)
        for rawLine in lines {
            let line = stripIPv4(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            var stripped = constraintRe.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: " ")
            stripped = bareAliasRe.stringByReplacingMatches(in: stripped, range: NSRange(location: 0, length: (stripped as NSString).length), withTemplate: " ")
            let chunks = splitChunks(stripped)
            var chunkRules: [ParsedRule] = []
            for c in chunks {
                if let r = parseOne(c) { chunkRules.append(r) }
            }
            let whole = parseOne(line)
            if chunkRules.count >= 2 {
                let inherited = whole?.constraints ?? []
                for r in chunkRules {
                    var cons = r.constraints
                    for c in inherited where !cons.contains(where: { $0.key == c.key }) { cons.append(c) }
                    add(ParsedRule(segments: r.segments, suffix: r.suffix, constraints: cons))
                }
            } else if let w = whole {
                add(w)
            } else if chunkRules.count == 1 {
                add(chunkRules[0])
            }
        }
        return out
    }

    private static func splitChunks(_ stripped: String) -> [String] {
        var parts: [String] = []
        let ns = stripped as NSString
        var last = 0
        let full = NSRange(location: 0, length: ns.length)
        for m in chunkSplitRe.matches(in: stripped, range: full) {
            if m.range.location > last {
                parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            }
            last = m.range.location + m.range.length
        }
        if last < ns.length {
            parts.append(ns.substring(with: NSRange(location: last, length: ns.length - last)))
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
