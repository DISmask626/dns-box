import Foundation

enum Punycode {
    /// RFC 3492 Punycode 编码（不含 xn-- 前缀）
    static func encode(_ input: String) -> String {
        let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700, initialBias = 72, initialN = 128
        let scalars = Array(input.unicodeScalars)
        var output = ""
        var basicCount = 0
        for c in scalars where c.value < 0x80 {
            output.unicodeScalars.append(c)
            basicCount += 1
        }
        var h = basicCount
        if basicCount > 0 { output += "-" }
        var n = initialN
        var delta = 0
        var bias = initialBias

        func adapt(_ deltaValue: Int, _ numPoints: Int, _ first: Bool) -> Int {
            var d = first ? deltaValue / damp : deltaValue / 2
            d += d / numPoints
            var k = 0
            while d > ((base - tMin) * tMax) / 2 {
                d /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * d / (d + skew)
        }

        func encodeDigit(_ d: Int) -> Character {
            if d < 26 {
                return Character(UnicodeScalar(UInt8(97 + d)))
            }
            return Character(UnicodeScalar(UInt8(22 + d)))
        }

        while h < scalars.count {
            var m = Int.max
            for c in scalars where Int(c.value) >= n && Int(c.value) < m {
                m = Int(c.value)
            }
            if m == Int.max { break }
            delta += (m - n) * (h + 1)
            n = m
            for c in scalars {
                let cv = Int(c.value)
                if cv < n { delta += 1 }
                if cv == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(encodeDigit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(encodeDigit(q))
                    bias = adapt(delta, h + 1, h == basicCount)
                    delta = 0
                    h += 1
                }
            }
            delta += 1
            n += 1
        }
        return output
    }
}

enum LevelsExtractor {
    static let sld: Set<String> = [
        "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn", "ac.cn",
        "com.hk", "net.hk", "org.hk", "gov.hk", "edu.hk",
        "com.tw", "net.tw", "org.tw", "idv.tw",
        "co.uk", "org.uk", "me.uk", "ac.uk", "gov.uk",
        "com.au", "net.au", "org.au", "edu.au", "gov.au",
        "com.sg", "net.sg", "org.sg", "com.sg", "edu.sg",
        "com.my", "net.my", "org.my", "edu.my", "gov.my",
        "co.jp", "ne.jp", "or.jp", "ac.jp", "go.jp",
        "co.kr", "or.kr", "com.br", "net.br", "org.br", "com.ru", "com.mx", "com.tr", "co.id", "co.in", "co.nz", "com.ua", "com.vn", "com.ph", "co.th"
    ]

    static let levelNames = ["一级域名", "二级域名", "三级域名", "四级域名", "五级域名", "六级域名", "七级域名"]

    static func levelName(_ level: Int) -> String {
        if level >= 1 && level <= levelNames.count { return levelNames[level - 1] }
        return "\(level)级域名"
    }

    private static let zeroWidthRe = rx("[\\u200b-\\u200f\\u2060\\ufeff]")
    private static let bracketNoteRe = rx("[（(【\\[][^）)】\\]]*[）)】\\]]")
    private static let schemeRe = rx("^[A-Za-z][A-Za-z0-9+.-]*://")
    private static let ipv4Re = rx("^\\d{1,3}(\\.\\d{1,3}){3}$")
    private static let labelAsciiRe = rx("^[a-z0-9-]+$")
    private static let labelHanRe = rx("^[\\u4e00-\\u9fff]+$")
    private static let tldAsciiRe = rx("^[a-z]{2,}$")
    private static let tldHanRe = rx("^[\\u4e00-\\u9fff]{2,}$")
    private static let hanCharRe = rx("[\\u4e00-\\u9fff]")
    private static let tokenSplitRe = rx("[\\s,，;；|、]+")
    private static let pathSplitRe = rx("[/?#]")
    private static let digitsOnlyRe = rx("^\\d+$")

    private static func trimHostToken(_ token: String) -> String {
        var s = token
        let trimSet = CharacterSet(charactersIn: "\"'[<《>\u{3008}\u{3009}\u{300A}\u{300B}].．。")
        while let first = s.unicodeScalars.first, trimSet.contains(first) { s.removeFirst() }
        while let last = s.unicodeScalars.last, trimSet.contains(last) { s.removeLast() }
        return s
    }

    static func hostFromLine(_ rawLine: String) -> String? {
        var text = zeroWidthRe.stringByReplacingMatches(in: rawLine, range: NSRange(location: 0, length: (rawLine as NSString).length), withTemplate: "")
        text = bracketNoteRe.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        text = DomainFormatParser.stripIPv4(text)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        text = schemeRe.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        let tns = text as NSString
        if let m = pathSplitRe.firstMatch(in: text, range: NSRange(location: 0, length: tns.length)) {
            text = tns.substring(to: m.range.location)
        }
        text = text.replacingOccurrences(of: "．", with: ".").replacingOccurrences(of: "。", with: ".")
        let parts = splitByRegex(text, tokenSplitRe)
        if parts.isEmpty { return nil }
        for rawToken in parts {
            let token = trimHostToken(rawToken).lowercased()
            if token.isEmpty { continue }
            if token.contains(":") { continue }
            let lns = token as NSString
            if ipv4Re.firstMatch(in: token, range: NSRange(location: 0, length: lns.length)) != nil { continue }
            let labels = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            if labels.count < 2 { continue }
            if labels.contains(where: { $0.isEmpty }) { continue }
            guard let tld = labels.last else { continue }
            let tnsLen = (tld as NSString).length
            let tldAscii = tldAsciiRe.firstMatch(in: tld, range: NSRange(location: 0, length: tnsLen)) != nil
            let tldHan = tldHanRe.firstMatch(in: tld, range: NSRange(location: 0, length: tnsLen)) != nil
            if !tldAscii && !tldHan { continue }
            var ok = true
            var allDigits = true
            for label in labels {
                let l = (label as NSString).length
                let asciiOk = labelAsciiRe.firstMatch(in: label, range: NSRange(location: 0, length: l)) != nil
                let hanOk = labelHanRe.firstMatch(in: label, range: NSRange(location: 0, length: l)) != nil
                if !asciiOk && !hanOk { ok = false; break }
                if digitsOnlyRe.firstMatch(in: label, range: NSRange(location: 0, length: l)) == nil { allDigits = false }
            }
            if !ok || allDigits { continue }
            return token
        }
        return nil
    }

    private static func splitByRegex(_ text: String, _ re: NSRegularExpression) -> [String] {
        let ns = text as NSString
        var parts: [String] = []
        var last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last {
                parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            }
            last = m.range.location + m.range.length
        }
        if last < ns.length {
            parts.append(ns.substring(with: NSRange(location: last, length: ns.length - last)))
        }
        return parts
    }

    static func domainToAscii(_ host: String) -> String {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let mapped = labels.map { label -> String in
            let lower = label.lowercased()
            var asciiOnly = true
            for b in lower.utf8 where b >= 0x80 {
                asciiOnly = false
                break
            }
            if asciiOnly { return lower }
            return "xn--" + Punycode.encode(lower)
        }
        return mapped.joined(separator: ".")
    }

    static func registeredDomain(_ host: String) -> String {
        let labels = host.split(separator: ".").map(String.init)
        if labels.count <= 2 { return host }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        if sld.contains(lastTwo) && labels.count >= 3 {
            return labels.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    static func extractLevels(_ text: String) -> (groups: [LevelGroup], puny: [String]) {
        var levels: [Int: [String]] = [:]
        var puny: [String] = []
        for rawLine in text.components(separatedBy: CharacterSet.newlines) {
            guard let host = hostFromLine(rawLine) else { continue }
            let hns = host as NSString
            if hanCharRe.firstMatch(in: host, range: NSRange(location: 0, length: hns.length)) != nil {
                let ascii = domainToAscii(host)
                if !puny.contains(ascii) { puny.append(ascii) }
                continue
            }
            let labels = host.split(separator: ".").map(String.init)
            let apexLabels = registeredDomain(host).split(separator: ".").map(String.init)
            let apex = apexLabels.joined(separator: ".")
            let prefixCount = max(0, labels.count - apexLabels.count)
            if levels[1] == nil { levels[1] = [] }
            if !(levels[1]!.contains(apex)) { levels[1]!.append(apex) }
            for depth in 1...max(prefixCount, 1) where depth <= prefixCount {
                let name = Array(labels.prefix(depth)) + apexLabels
                let lv = 1 + depth
                let s = name.joined(separator: ".")
                if levels[lv] == nil { levels[lv] = [] }
                if !(levels[lv]!.contains(s)) { levels[lv]!.append(s) }
            }
        }
        var groups: [LevelGroup] = []
        for key in levels.keys.sorted() {
            if let names = levels[key], !names.isEmpty {
                groups.append(LevelGroup(level: key, names: names))
            }
        }
        return (groups, puny)
    }
}

struct LevelGroup: Identifiable {
    let level: Int
    let names: [String]
    var id: Int { level }
    var title: String { "\(LevelsExtractor.levelName(level))（共 \(names.count) 个）" }
}
