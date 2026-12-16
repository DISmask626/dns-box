import Foundation

enum DohEndpoint: String, CaseIterable {
    case cloudflare, google, alidns

    var url: String {
        switch self {
        case .cloudflare: return "https://cloudflare-dns.com/dns-query"
        case .google: return "https://dns.google/resolve"
        case .alidns: return "https://dns.alidns.com/resolve"
        }
    }

    var label: String {
        switch self {
        case .cloudflare: return "Cloudflare"
        case .google: return "Google"
        case .alidns: return "AliDNS"
        }
    }
}

struct DohAnswer {
    let type: Int
    let data: String
}

struct DohResult {
    let status: Int
    let answers: [DohAnswer]
}

enum NetError: LocalizedError {
    case http(Int)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .http(let c): return "HTTP \(c)"
        case .badResponse: return "响应无法解析"
        }
    }
}

func friendlyError(_ error: Error) -> String {
    if let u = error as? URLError {
        switch u.code {
        case .timedOut: return "请求超时"
        case .notConnectedToInternet: return "网络未连接"
        case .cannotFindHost, .cannotConnectToHost: return "无法连接服务器"
        case .cancelled: return "已取消"
        default: return u.localizedDescription
        }
    }
    return error.localizedDescription
}

enum DohClient {
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    static func doh(domain: String, type: String, server: DohEndpoint, timeout: TimeInterval = 8) async throws -> DohResult {
        var comps = URLComponents(string: server.url)!
        comps.queryItems = [
            URLQueryItem(name: "name", value: domain),
            URLQueryItem(name: "type", value: type)
        ]
        guard let url = comps.url else { throw NetError.badResponse }
        var req = URLRequest(url: url)
        req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = timeout
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw NetError.badResponse }
        guard http.statusCode == 200 else { throw NetError.http(http.statusCode) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NetError.badResponse
        }
        let status = (obj["Status"] as? Int) ?? 0
        var answers: [DohAnswer] = []
        if let list = obj["Answer"] as? [[String: Any]] {
            for a in list {
                let t = (a["type"] as? Int) ?? 0
                let d = (a["data"] as? String) ?? ""
                answers.append(DohAnswer(type: t, data: d))
            }
        }
        return DohResult(status: status, answers: answers)
    }

    static func outcome(_ r: DohResult) -> String {
        if r.status == 3 { return "nxdomain" }
        if r.status != 0 { return "fail" }
        return r.answers.isEmpty ? "nodata" : "ok"
    }

    static func describe(_ type: String, _ r: DohResult) -> String {
        if !r.answers.isEmpty {
            return r.answers.map { "\(type) \($0.data)" }.joined(separator: "\n")
        }
        if r.status == 3 { return "NXDOMAIN（域名不存在）" }
        return "没有记录"
    }
}

enum RdapClient {
    static func check(domain: String, timeout: TimeInterval = 10) async throws -> Int {
        let enc = domain.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? domain
        guard let url = URL(string: "https://rdap.org/domain/" + enc) else { throw NetError.badResponse }
        var req = URLRequest(url: url)
        req.setValue("application/rdap+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = timeout
        let (_, resp) = try await DohClient.session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw NetError.badResponse }
        return http.statusCode
    }
}

struct DnsOutcome {
    let outcome: String
    let raw: String
    let elapsedMs: Int
}

enum DnsService {
    static func query(domain: String, type: String, server: DohEndpoint, traceCname: Bool) async -> DnsOutcome {
        let t0 = Date()
        do {
            let r = try await DohClient.doh(domain: domain, type: type, server: server, timeout: 8)
            let outcome = DohClient.outcome(r)
            var raw = DohClient.describe(type, r)
            if type == "CNAME" && traceCname && outcome == "ok" {
                if let first = r.answers.first(where: { $0.type == 5 })?.data {
                    let target = first.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    if !Task.isCancelled {
                        do {
                            let a = try await DohClient.doh(domain: target, type: "A", server: server, timeout: 8)
                            let rows = a.answers.filter { $0.type == 1 }.map { $0.data }
                            raw += "\n→ \(target) A: " + (rows.isEmpty ? "无" : rows.joined(separator: ", "))
                        } catch {
                            raw += "\n→ \(target) A: 查询失败（\(friendlyError(error))）"
                        }
                    }
                }
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return DnsOutcome(outcome: outcome, raw: raw, elapsedMs: ms)
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return DnsOutcome(outcome: "network", raw: friendlyError(error), elapsedMs: ms)
        }
    }
}

struct CertOutcome {
    let label: String
    let tone: String
    let note: String
    let raw: String
}

enum CertService {
    static func servers(mode: String) -> [DohEndpoint] {
        switch mode {
        case "all": return [.cloudflare, .alidns]
        case "any": return [.cloudflare, .alidns, .google]
        default: return [DohEndpoint(rawValue: mode) ?? .cloudflare]
        }
    }

    static func serverLabel(mode: String) -> String {
        switch mode {
        case "all": return "Cloudflare+AliDNS"
        case "any": return "任意一个（Cloudflare / AliDNS / Google）"
        default: return (DohEndpoint(rawValue: mode) ?? .cloudflare).label
        }
    }

    static func certOne(domain: String, mode: String, expected: String) async -> CertOutcome? {
        let list = servers(mode: mode)
        var found: [(DohEndpoint, String)] = []
        var rawLines: [String] = []
        var lastErr = ""
        for server in list {
            if Task.isCancelled { return nil }
            do {
                let r = try await DohClient.doh(domain: domain, type: "CNAME", server: server, timeout: 10)
                let targets = r.answers
                    .filter { $0.type == 5 }
                    .map { $0.data.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                    .filter { !$0.isEmpty }
                if !targets.isEmpty {
                    let t = targets.joined(separator: "、")
                    found.append((server, t))
                    rawLines.append("\(server.label): \(t)")
                } else {
                    let desc = r.status == 3 ? "NXDOMAIN" : "无 CNAME 记录"
                    rawLines.append("\(server.label): \(desc)")
                }
            } catch {
                lastErr = friendlyError(error)
                rawLines.append("\(server.label): 查询失败（\(lastErr)）")
            }
        }
        if Task.isCancelled { return nil }
        if found.isEmpty {
            let note = lastErr.isEmpty ? "未查到 CNAME 记录" : "查询失败：\(lastErr)"
            return CertOutcome(label: "❌ 不能发证", tone: "bad", note: note, raw: rawLines.joined(separator: "\n"))
        }
        var label = "✅ 可发证"
        var tone = "ok"
        let target = found[0].1
        var note = "CNAME → \(target)"
        if mode == "all" && found.count < 2 {
            label = "⚠️ 部分生效"
            tone = "warn"
            note = "只有 \(found.count) 个解析器查到 CNAME"
        }
        if !expected.isEmpty {
            let hit = found.contains { _, t in
                let low = t.lowercased()
                return low == expected || low.hasSuffix("." + expected)
            }
            if !hit {
                label = "⚠️ 目标不符"
                tone = "warn"
                note = "CNAME → \(target)，不是预期解析 \(expected)"
            }
        }
        return CertOutcome(label: label, tone: tone, note: note, raw: rawLines.joined(separator: "\n"))
    }
}

struct CheckOutcome {
    let label: String
    let tone: String
    let note: String
}

enum CheckService {
    static func checkOne(domain: String) async -> CheckOutcome {
        do {
            let status = try await RdapClient.check(domain: domain)
            if status == 200 { return CheckOutcome(label: "已注册", tone: "bad", note: "RDAP 有记录") }
            if status == 404 {
                let r = try await DohClient.doh(domain: domain, type: "NS", server: .cloudflare, timeout: 8)
                if r.status == 3 { return CheckOutcome(label: "可注册", tone: "ok", note: "RDAP 无记录，NS NXDOMAIN") }
                if !r.answers.isEmpty { return CheckOutcome(label: "已注册", tone: "bad", note: "RDAP 无记录，NS 已配置") }
                return CheckOutcome(label: "未知", tone: "warn", note: "RDAP 无记录，NS 无答案")
            }
            return CheckOutcome(label: "未知", tone: "warn", note: "RDAP HTTP \(status)")
        } catch {
            return CheckOutcome(label: "未知", tone: "warn", note: "检测失败：" + friendlyError(error))
        }
    }
}

enum FormatLibrary {
    static let key = "domainstudio.formats"

    static func load() -> [String] {
        return UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func save(_ list: [String]) {
        UserDefaults.standard.set(Array(list.prefix(40)), forKey: key)
    }

    static func add(rules: [ParsedRule]) {
        var lib = load()
        var changed = false
        for r in rules {
            let text = r.canonical
            if !lib.contains(where: { $0.lowercased() == text.lowercased() }) {
                lib.append(text)
                changed = true
            }
        }
        if changed { save(lib) }
    }
}
