import SwiftUI
import UIKit
import Foundation

@MainActor
final class DNSViewModel: ObservableObject {
    static let dnsTypes = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "CAA", "SOA"]
    static let certModes: [(id: String, label: String)] = [
        ("cloudflare", "Cloudflare"),
        ("alidns", "AliDNS"),
        ("google", "Google"),
        ("any", "任意一个"),
        ("all", "Cloudflare+AliDNS")
    ]

    let toast: ToastCenter

    @Published var domainsText = ""
    @Published var countHint = "已输入 0 个域名"
    @Published var qtype = "A"
    @Published var server: DohEndpoint = .cloudflare
    @Published var traceCname = false
    @Published var autoInterval = "5"
    @Published var autoStop = "全部"
    @Published var autoOn = false
    @Published var dnsRunning = false
    @Published var dnsAutoWaiting = false
    @Published var dnsHint = ""
    @Published var dnsStat = "0 条"

    @Published var certMode = "cloudflare"
    @Published var certExpected = ""
    @Published var certInterval = "3"
    @Published var certStop = "全部"
    @Published var certAuto = false
    @Published var certRunning = false
    @Published var certAutoWaiting = false
    @Published var certOk = 0
    @Published var certWarn = 0
    @Published var certBad = 0
    @Published var certHint = ""

    @Published var cards: [ResultCard] = []

    private var dnsTask: Task<Void, Never>?
    private var dnsAutoTask: Task<Void, Never>?
    private var certTask: Task<Void, Never>?
    private var certAutoTask: Task<Void, Never>?
    private var dnsToken = 0
    private var certToken = 0
    private var dnsDone = 0
    private var dnsTotal = 0
    private var roundSuccess = 0
    private var dnsStart = Date()
    private var certDone = 0
    private var certTotal = 0
    private var certSeen = Set<String>()
    private var certStart = Date()

    init(toast: ToastCenter) {
        self.toast = toast
    }

    var dnsBusy: Bool { dnsRunning || dnsAutoWaiting }
    var certBusy: Bool { certRunning || certAutoWaiting }

    // MARK: - Domain input

    func domainList() -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for rawLine in domainsText.components(separatedBy: .newlines) {
            var s = rawLine.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if s.isEmpty { continue }
            if let r = s.range(of: "^https?://", options: .regularExpression) {
                s = String(s[r.upperBound...])
            }
            if let slash = s.firstIndex(of: "/") {
                s = String(s[..<slash])
            }
            s = s.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || seen.contains(s) { continue }
            seen.insert(s)
            out.append(s)
        }
        return out
    }

    func updateCount() {
        countHint = "已输入 \(domainList().count) 个域名"
    }

    // MARK: - Cards helpers

    private func addInfo(_ text: String) {
        cards.append(
            ResultCard(
                domain: text,
                label: "",
                tone: "info",
                meta: "",
                note: "",
                raw: "",
                copyText: ""
            )
        )
    }

    private func appendCard(_ card: ResultCard) {
        cards.append(card)
    }

    func copyCard(_ card: ResultCard) {
        let text: String
        if !card.copyText.isEmpty {
            text = card.copyText
        } else if card.tone == "info" {
            text = card.domain
        } else {
            text = [card.domain, card.label, card.meta, card.note]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        if text.isEmpty { return }
        UIPasteboard.general.string = text
        toast.show("已复制到剪贴板")
    }

    func copyAllText() {
        if cards.isEmpty {
            toast.show("还没有结果")
            return
        }
        let parts: [String] = cards.map { card in
            if !card.copyText.isEmpty { return card.copyText }
            if card.tone == "info" { return card.domain }
            return [card.domain, card.label, card.meta, card.note]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        let text = parts.joined(separator: "\n\n")
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            toast.show("还没有结果")
            return
        }
        UIPasteboard.general.string = text
        toast.show("已复制全部结果")
    }

    // MARK: - DNS lookup

    func startDnsFromUI() {
        if autoOn {
            // 手动开始会关闭自动模式，重新开始一轮
            autoOn = false
            dnsAutoTask?.cancel()
            dnsAutoWaiting = false
        }
        runDns(auto: false)
    }

    func toggleAuto() {
        if autoOn {
            stopDns()
            return
        }
        if dnsBusy {
            toast.show("查询进行中")
            return
        }
        autoOn = true
        runDns(auto: true)
    }

    func runDns(auto: Bool) {
        if dnsRunning {
            if !auto { toast.show("查询进行中") }
            return
        }
        if dnsAutoWaiting && !auto {
            toast.show("自动查询等待中，请先停止自动")
            return
        }
        let list = domainList()
        if list.isEmpty {
            toast.show("请先输入域名")
            autoOn = false
            dnsAutoWaiting = false
            return
        }
        dnsRunning = true
        dnsAutoWaiting = false
        dnsToken += 1
        let token = dnsToken
        let total = list.count
        dnsDone = 0
        dnsTotal = total
        roundSuccess = 0
        dnsStart = Date()
        dnsStat = "0 成功 / 0 失败 / 共 \(total)"

        if certBusy {
            addInfo("DNS 查询与发证检查并行追加…")
        } else {
            cards = []
        }
        let serverLabel = server.label
        let endpoint = server
        let kind = qtype
        let trace = traceCname
        addInfo("\(auto ? "自动" : "手动")查询：共 \(total) 个域名 · \(serverLabel) · 类型 \(kind)")

        let items = list.enumerated().map { IndexedItem(index: $0.offset, value: $0.element) }
        dnsTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            await runPool(items, limit: 4) { item in
                if Task.isCancelled { return }
                let res = await DnsService.query(
                    domain: item.value,
                    type: kind,
                    server: endpoint,
                    traceCname: trace
                )
                await self.acceptDns(
                    token: token,
                    index: item.index,
                    total: total,
                    domain: item.value,
                    res: res
                )
            }
            await self.finishDns(token: token, list: list)
        }
    }

    private func acceptDns(token: Int, index: Int, total: Int, domain: String, res: DnsOutcome) {
        guard token == dnsToken else { return }
        let label: String
        let tone: String
        switch res.outcome {
        case "ok":
            label = "✓ 成功"
            tone = "ok"
            roundSuccess += 1
        case "nodata":
            label = "○ 无记录"
            tone = "warn"
        case "nxdomain":
            label = "○ 不存在"
            tone = "warn"
        default:
            label = "✕ 失败"
            tone = "bad"
        }
        dnsDone += 1
        let meta = "\(index + 1)/\(total) · \(res.elapsedMs)ms"
        let copyText: String
        if res.raw.isEmpty {
            copyText = "\(label) \(meta)\n\(domain)"
        } else {
            copyText = "\(label) \(meta)\n\(domain)\n\(res.raw)"
        }
        appendCard(
            ResultCard(
                domain: domain,
                label: label,
                tone: tone,
                meta: meta,
                note: "",
                raw: res.raw,
                copyText: copyText
            )
        )
        dnsStat = "\(roundSuccess) 成功 / \(dnsDone - roundSuccess) 失败 / 共 \(total)"
    }

    private func finishDns(token: Int, list: [String]) {
        guard token == dnsToken else { return }
        let elapsed = Date().timeIntervalSince(dnsStart)
        let failed = max(0, dnsDone - roundSuccess)
        appendCard(
            ResultCard(
                domain: "✓ 完成",
                label: "\(roundSuccess) 成功",
                tone: roundSuccess > 0 ? "ok" : "warn",
                meta: "失败 \(failed) · 用时 \(formatElapsed(elapsed))",
                note: "",
                raw: "",
                copyText: ""
            )
        )
        dnsTask = nil
        if autoOn {
            let limit = parseStopValue(autoStop, total: list.count)
            if roundSuccess >= limit {
                autoOn = false
                dnsRunning = false
                dnsAutoWaiting = false
                toast.show("已达到成功数量，自动查询停止")
            } else {
                dnsRunning = false
                dnsAutoWaiting = true
                let sec = clampInt(autoInterval, defValue: 5, lo: 1, hi: 60)
                dnsAutoTask?.cancel()
                dnsAutoTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(sec) * 1_000_000_000)
                    guard let self = self, !Task.isCancelled else { return }
                    self.dnsAutoWaiting = false
                    if self.autoOn && token == self.dnsToken {
                        self.runDns(auto: true)
                    }
                }
            }
        } else {
            dnsRunning = false
            dnsAutoWaiting = false
        }
    }

    func stopDns() {
        autoOn = false
        dnsRunning = false
        dnsAutoWaiting = false
        dnsToken += 1
        dnsTask?.cancel()
        dnsAutoTask?.cancel()
        dnsTask = nil
        dnsAutoTask = nil
        dnsHint = "⏹ 已终止查询（完成 \(dnsDone)/\(dnsTotal)）"
    }

    // MARK: - Certificate readiness

    func startCertFromUI() {
        if certAuto {
            certAuto = false
            certAutoTask?.cancel()
            certAutoWaiting = false
        }
        certSeen.removeAll()
        runCert(autoRound: false)
    }

    func toggleCertAuto() {
        if certAuto {
            stopCert()
            return
        }
        if certBusy {
            toast.show("检查进行中")
            return
        }
        certAuto = true
        certSeen.removeAll()
        runCert(autoRound: false)
    }

    func runCert(autoRound: Bool) {
        if certRunning {
            if !autoRound { toast.show("检查进行中") }
            return
        }
        if certAutoWaiting && !autoRound {
            toast.show("自动检查等待中，请先停止自动")
            return
        }
        let list = domainList()
        if list.isEmpty {
            toast.show("请先输入域名")
            certAuto = false
            certAutoWaiting = false
            return
        }
        certRunning = true
        certAutoWaiting = false
        certToken += 1
        let token = certToken
        let total = list.count
        certDone = 0
        certTotal = total
        certStart = Date()
        if !autoRound {
            certOk = 0
            certWarn = 0
            certBad = 0
        }
        if dnsBusy {
            addInfo("发证检查与 DNS 查询并行追加…")
        } else {
            cards = []
        }
        let mode = certMode
        let modeLabel = CertService.serverLabel(mode: mode)
        let expectedRaw = certExpected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let expected = expectedRaw.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var header = "发证检查：共 \(total) 个域名 · 解析器 \(modeLabel)"
        if !expected.isEmpty { header += " · 预期解析 \(expected)" }
        addInfo(header)
        certHint = "检查中… 0/\(total)"

        let items = list.enumerated().map { IndexedItem(index: $0.offset, value: $0.element) }
        certTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            await runPool(items, limit: 4) { item in
                if Task.isCancelled { return }
                let t0 = Date()
                let out = await CertService.certOne(
                    domain: item.value,
                    mode: mode,
                    expected: expected
                )
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                await self.acceptCert(
                    token: token,
                    index: item.index,
                    total: total,
                    domain: item.value,
                    outcome: out,
                    ms: ms
                )
            }
            await self.finishCert(token: token, list: list, autoRound: autoRound)
        }
    }

    private func acceptCert(
        token: Int,
        index: Int,
        total: Int,
        domain: String,
        outcome: CertOutcome?,
        ms: Int
    ) {
        guard token == certToken else { return }
        guard let out = outcome else { return }
        certDone += 1
        switch out.tone {
        case "ok":
            certOk += 1
            certSeen.insert(domain)
        case "warn":
            certWarn += 1
        default:
            certBad += 1
        }
        let meta = "\(index + 1)/\(total) · \(ms)ms"
        var copyText = "\(out.label) \(meta)\n\(domain)"
        if !out.note.isEmpty { copyText += "\n" + out.note }
        if !out.raw.isEmpty { copyText += "\n" + out.raw }
        appendCard(
            ResultCard(
                domain: domain,
                label: out.label,
                tone: out.tone,
                meta: meta,
                note: out.note,
                raw: out.raw,
                copyText: copyText
            )
        )
        certHint = "检查中… \(certDone)/\(total)"
    }

    private func finishCert(token: Int, list: [String], autoRound: Bool) {
        guard token == certToken else { return }
        let elapsed = Date().timeIntervalSince(certStart)
        appendCard(
            ResultCard(
                domain: autoRound ? "✓ 本轮发证检查完成" : "✓ 发证检查完成",
                label: "可发证 \(certOk)",
                tone: certOk > 0 ? "ok" : "warn",
                meta: "部分 \(certWarn) · 不能 \(certBad) · 用时 \(formatElapsed(elapsed))",
                note: "",
                raw: "",
                copyText: ""
            )
        )
        certTask = nil
        certHint = "✅ 可发证 \(certOk) / 部分生效 \(certWarn) / 不能发证 \(certBad)"
        if certAuto {
            let limit = parseStopValue(certStop, total: list.count)
            if certSeen.count >= limit {
                certAuto = false
                certRunning = false
                certAutoWaiting = false
                toast.show("已达到成功数量，自动检查停止")
            } else {
                certRunning = false
                certAutoWaiting = true
                let sec = clampInt(certInterval, defValue: 3, lo: 1, hi: 60)
                certAutoTask?.cancel()
                certAutoTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(sec) * 1_000_000_000)
                    guard let self = self, !Task.isCancelled else { return }
                    self.certAutoWaiting = false
                    if self.certAuto && token == self.certToken {
                        self.runCert(autoRound: true)
                    }
                }
            }
        } else {
            certRunning = false
            certAutoWaiting = false
        }
    }

    func stopCert() {
        certAuto = false
        certRunning = false
        certAutoWaiting = false
        certToken += 1
        certTask?.cancel()
        certAutoTask?.cancel()
        certTask = nil
        certAutoTask = nil
        certHint = "⏹ 已终止检查（完成 \(certDone)/\(certTotal)）"
    }

    // MARK: - Clear

    func clearAll() {
        dnsTask?.cancel()
        dnsAutoTask?.cancel()
        certTask?.cancel()
        certAutoTask?.cancel()
        dnsToken += 1
        certToken += 1
        dnsTask = nil
        dnsAutoTask = nil
        certTask = nil
        certAutoTask = nil
        domainsText = ""
        countHint = "已输入 0 个域名"
        autoOn = false
        dnsRunning = false
        dnsAutoWaiting = false
        dnsHint = ""
        dnsStat = "0 条"
        certAuto = false
        certRunning = false
        certAutoWaiting = false
        certOk = 0
        certWarn = 0
        certBad = 0
        certExpected = ""
        certHint = ""
        certSeen.removeAll()
        cards = []
    }
}

@MainActor
struct DNSView: View {
    @ObservedObject var vm: DNSViewModel
    @EnvironmentObject var toast: ToastCenter

    var body: some View {
        VStack(spacing: 12) {
            domainCard
            controlCard
            certCard
            resultCard
        }
    }

    private var domainCard: some View {
        CardBox {
            CardTitle(text: "域名列表")
            Caption("每行一个域名或网址，自动去重。")
            CodeEditor(
                placeholder: "例如：\nwww.baidu.com\n81180.cc",
                text: $vm.domainsText,
                minHeight: 92
            )
            .onChange(of: vm.domainsText) { _ in
                vm.updateCount()
            }
            HintLine(text: vm.countHint, kind: .ok)
        }
    }

    private var controlCard: some View {
        CardBox {
            CardTitle(text: "查询控制")
            HStack(alignment: .bottom, spacing: 10) {
                BoxedField("查询类型") {
                    Picker("查询类型", selection: $vm.qtype) {
                        ForEach(DNSViewModel.dnsTypes, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(.ink)
                    .fieldBox()
                }
                BoxedField("DNS 服务器") {
                    Picker("DNS 服务器", selection: $vm.server) {
                        ForEach(DohEndpoint.allCases, id: \.self) { ep in
                            Text(ep.label).tag(ep)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(.ink)
                    .fieldBox()
                }
            }
            Toggle(isOn: $vm.traceCname) {
                Text("CNAME 目标 A 记录追踪")
                    .font(.system(size: 15))
                    .foregroundColor(.ink)
            }
            .tint(.primaryBlue)
            HStack(alignment: .bottom, spacing: 8) {
                BoxedField("自动间隔（秒）") {
                    TextField("5", text: $vm.autoInterval)
                        .keyboardType(.numberPad)
                        .font(monoFont(15))
                        .fieldBox()
                }
                .frame(width: 108)
                BoxedField("成功达到") {
                    TextField("全部", text: $vm.autoStop)
                        .font(monoFont(14))
                        .fieldBox()
                }
                BoxedField(" ") {
                    ActionButton(
                        title: vm.autoOn ? "⏹ 停止" : "⏱ 自动",
                        kind: vm.autoOn ? .dangerSoft : .soft,
                        height: 42,
                        fontSize: 13
                    ) {
                        vm.toggleAuto()
                    }
                }
                .frame(width: 88)
            }
            HStack(spacing: 10) {
                ActionButton(
                    title: vm.dnsRunning ? "查询中..." : "开始查询",
                    kind: .primary,
                    disabled: vm.dnsBusy
                ) {
                    vm.startDnsFromUI()
                }
                ActionButton(
                    title: "终止",
                    kind: .dangerSoft,
                    disabled: !vm.dnsBusy
                ) {
                    vm.stopDns()
                }
            }
            HintLine(text: vm.dnsHint, kind: .muted)
        }
    }

    private var certCard: some View {
        CardBox {
            CardTitle(text: "发证检查", dotColor: .greenInk)
            Caption("只看 CNAME 是否已在 CDN 生效，A 记录不参与判定。")
            HStack(alignment: .bottom, spacing: 10) {
                BoxedField("解析器") {
                    Picker("解析器", selection: $vm.certMode) {
                        ForEach(DNSViewModel.certModes.indices, id: \.self) { idx in
                            Text(DNSViewModel.certModes[idx].label).tag(DNSViewModel.certModes[idx].id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(.ink)
                    .fieldBox()
                }
                BoxedField("预期解析（可选）") {
                    TextField("例如 vsmlzhno.cn", text: $vm.certExpected)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .font(monoFont(14))
                        .fieldBox()
                }
            }
            HStack(spacing: 10) {
                ActionButton(
                    title: vm.certRunning ? "检查中..." : "开始检查",
                    kind: .primary,
                    disabled: vm.certBusy
                ) {
                    vm.startCertFromUI()
                }
                ActionButton(
                    title: "终止",
                    kind: .dangerSoft,
                    disabled: !vm.certBusy
                ) {
                    vm.stopCert()
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                BoxedField("自动间隔（秒）") {
                    TextField("3", text: $vm.certInterval)
                        .keyboardType(.numberPad)
                        .font(monoFont(15))
                        .fieldBox()
                }
                .frame(width: 104)
                BoxedField("成功达到") {
                    TextField("全部", text: $vm.certStop)
                        .font(monoFont(14))
                        .fieldBox()
                }
                BoxedField(" ") {
                    ActionButton(
                        title: vm.certAuto ? "⏹ 停止" : "⏱ 自动",
                        kind: vm.certAuto ? .dangerSoft : .soft,
                        height: 42,
                        fontSize: 13
                    ) {
                        vm.toggleCertAuto()
                    }
                }
                .frame(width: 88)
            }
            HStack(spacing: 10) {
                StatBox(title: "可发证", value: "\(vm.certOk)")
                StatBox(title: "部分生效", value: "\(vm.certWarn)")
                StatBox(title: "不能发证", value: "\(vm.certBad)")
            }
            HintLine(text: vm.certHint, kind: .muted)
        }
    }

    private var resultCard: some View {
        CardBox {
            HStack(spacing: 8) {
                Circle().fill(Color.primaryBlue).frame(width: 8, height: 8)
                Text("查询结果")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.ink)
                Spacer()
                Text(vm.dnsStat)
                    .font(.system(size: 12))
                    .foregroundColor(.muted)
                    .lineLimit(1)
                MiniButton(title: "复制全部") {
                    vm.copyAllText()
                }
            }
            if vm.cards.isEmpty {
                Text("还没有查询结果")
                    .font(.system(size: 13))
                    .foregroundColor(.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 9) {
                    ForEach(vm.cards) { card in
                        ResultCardView(card: card, onCopy: {
                            vm.copyCard(card)
                        })
                    }
                }
            }
        }
    }
}
