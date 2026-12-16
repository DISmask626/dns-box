import SwiftUI
import UIKit

@MainActor
final class GenerateViewModel: ObservableObject {
    let toast: ToastCenter

    @Published var countText = "20"
    @Published var formatText = ""
    @Published var rules: [ParsedRule] = []
    @Published var hint = ""
    @Published var hintKind: HintKind = .muted
    @Published var outText = ""
    @Published var stat = "0 个"
    @Published var running = false
    @Published var library: [String] = []
    @Published var libManage = false
    @Published var pendingDelete: String?

    @Published var checkCards: [ResultCard] = []
    @Published var checkRunning = false
    @Published var checkHint = ""

    private var allText = ""
    private var previewTask: Task<Void, Never>?
    private var genTask: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private var checkToken = 0
    private var checkTotal = 0
    private var checkDone = 0
    private var checkOk = 0
    private var checkReg = 0
    private var checkUnknown = 0

    init(toast: ToastCenter) {
        self.toast = toast
        self.library = FormatLibrary.load()
    }

    // MARK: - Format preview

    func formatChanged() {
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            self?.previewRules()
        }
    }

    func previewRules() {
        rules = DomainFormatParser.extractRules(formatText)
        if !formatText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !running {
            hint = rules.isEmpty ? "" : "识别到 \(rules.count) 条规则"
            hintKind = .muted
        }
    }

    // MARK: - Generation

    func toggleGenerate() {
        if running {
            genTask?.cancel()
            return
        }
        previewRules()
        let total = Int(countText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if rules.isEmpty {
            hint = "❌ 请先输入域名格式"
            hintKind = .bad
            return
        }
        if total < 6 {
            hint = "❌ 生成数量至少为 6"
            hintKind = .bad
            return
        }
        if total < rules.count {
            hint = "❌ 数量不能小于规则数（\(rules.count) 条规则）"
            hintKind = .bad
            return
        }
        if total > 20_000 {
            hint = "❌ 单次最多生成 20000 个域名"
            hintKind = .bad
            return
        }
        let snapshot = rules
        running = true
        hint = "生成中… 0/\(total)"
        hintKind = .muted
        var lastShown = -1
        genTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let result = try await Generator.generateAll(rules: snapshot, total: total) { done, all in
                    if done != lastShown && (done == 0 || done - lastShown >= max(1, all / 20)) {
                        lastShown = done
                        self.hint = "生成中… \(done)/\(all)"
                    }
                }
                self.applyGenerated(result, usedRules: snapshot)
            } catch let err as GenerationError {
                self.running = false
                self.genTask = nil
                if case .cancelled = err {
                    self.hint = "⏹ 已取消生成"
                    self.hintKind = .muted
                } else {
                    self.hint = "❌ " + err.localizedDescription
                    self.hintKind = .bad
                }
            } catch {
                self.running = false
                self.genTask = nil
                self.hint = "❌ " + error.localizedDescription
                self.hintKind = .bad
            }
        }
    }

    private func applyGenerated(_ result: (domains: [String], plans: [GenPlan]), usedRules: [ParsedRule]) {
        let domains = result.domains
        allText = domains.joined(separator: "\n")
        let displayLimit = 3000
        if domains.count > displayLimit {
            outText = domains.prefix(displayLimit).joined(separator: "\n")
                + "\n…（仅显示前 \(displayLimit) 个，复制或下载可得全部）"
        } else {
            outText = allText
        }
        stat = "\(domains.count) 个"
        let detail = result.plans.map { "\($0.rule.base)×\($0.share)" }.joined(separator: " · ")
        hint = detail.isEmpty ? "✅ 已生成 \(domains.count) 个" : "✅ 已生成 \(domains.count) 个 · \(detail)"
        hintKind = .ok
        FormatLibrary.add(rules: usedRules)
        library = FormatLibrary.load()
        running = false
        genTask = nil
    }

    // MARK: - Library

    func toggleLibraryManage() {
        libManage.toggle()
    }

    func tapLibraryChip(_ text: String) {
        if libManage {
            pendingDelete = text
            return
        }
        if formatText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            formatText = text
        } else {
            formatText += "\n" + text
        }
        previewRules()
    }

    func cancelDeletePending() {
        pendingDelete = nil
    }

    func confirmDeletePending() {
        guard let item = pendingDelete else { return }
        library.removeAll { $0 == item }
        FormatLibrary.save(library)
        pendingDelete = nil
        toast.show("已删除")
    }

    // MARK: - Copy / export

    func copyAll() {
        if allText.isEmpty {
            toast.show("还没有生成结果")
            return
        }
        UIPasteboard.general.string = allText
        let n = allText.split(separator: "\n").count
        toast.show("已复制全部 \(n) 个域名")
    }

    func exportURL() -> URL? {
        if allText.isEmpty { return nil }
        return makeExportURL(text: allText + "\n", name: "domains.txt")
    }

    // MARK: - RDAP check

    func toggleCheck() {
        if checkRunning {
            stopCheck()
            return
        }
        let domains = allText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if domains.isEmpty {
            toast.show("还没有生成结果")
            return
        }
        let limited = Array(domains.prefix(200))
        let truncated = domains.count > 200
        checkCards = []
        checkOk = 0
        checkReg = 0
        checkUnknown = 0
        checkDone = 0
        checkTotal = limited.count
        checkRunning = true
        checkHint = "检测中… 0/\(limited.count)"
        checkToken += 1
        let token = checkToken
        checkTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            await runPool(limited, limit: 4) { domain in
                if Task.isCancelled { return }
                let out = await CheckService.checkOne(domain: domain)
                await self.acceptCheck(token: token, domain: domain, out: out)
            }
            await self.finishCheck(token: token, total: limited.count, truncated: truncated)
        }
    }

    private func acceptCheck(token: Int, domain: String, out: CheckOutcome) {
        guard token == checkToken, checkRunning else { return }
        checkDone += 1
        switch out.tone {
        case "ok":
            checkOk += 1
        case "bad":
            checkReg += 1
        default:
            checkUnknown += 1
        }
        checkCards.append(
            ResultCard(
                domain: domain,
                label: out.label,
                tone: out.tone,
                meta: out.note,
                note: "",
                raw: "",
                copyText: ""
            )
        )
        checkHint = "检测中… \(checkDone)/\(checkTotal)"
    }

    private func finishCheck(token: Int, total: Int, truncated: Bool) {
        guard token == checkToken, checkRunning else { return }
        checkRunning = false
        checkTask = nil
        var text = "检测完成：可注册 \(checkOk) · 已注册 \(checkReg) · 未知 \(checkUnknown)"
        if truncated { text += "（仅检测前 200 个）" }
        checkHint = text
    }

    func stopCheck() {
        guard checkRunning else { return }
        checkRunning = false
        checkToken += 1
        checkTask?.cancel()
        checkTask = nil
        checkHint = "⏹ 已停止检测（完成 \(checkDone)/\(checkTotal)）"
    }

    // MARK: - Clear

    func clearAll() {
        previewTask?.cancel()
        genTask?.cancel()
        checkTask?.cancel()
        checkToken += 1
        previewTask = nil
        genTask = nil
        checkTask = nil
        formatText = ""
        rules = []
        outText = ""
        allText = ""
        stat = "0 个"
        hint = ""
        hintKind = .muted
        running = false
        pendingDelete = nil
        checkCards = []
        checkRunning = false
        checkHint = ""
        checkDone = 0
        checkTotal = 0
    }
}

@MainActor
struct GenerateView: View {
    @ObservedObject var vm: GenerateViewModel
    @EnvironmentObject var toast: ToastCenter
    @State private var exportURL: URL?
    @State private var showShare = false

    var body: some View {
        VStack(spacing: 12) {
            settingsCard
            resultCard
        }
        .sheet(isPresented: $showShare) {
            if let url = exportURL {
                ShareSheet(items: [url])
            }
        }
        .overlay(
            Group {
                if let item = vm.pendingDelete {
                    ConfirmOverlay(
                        message: "删除这条常用格式？\n\(item)",
                        onCancel: { vm.cancelDeletePending() },
                        onConfirm: { vm.confirmDeletePending() }
                    )
                }
            }
        )
    }

    private var settingsCard: some View {
        CardBox {
            CardTitle(text: "生成设置")
            Caption("支持一次粘贴多条规则，备注/运营商/条数/IP 会自动忽略。")
            FieldLabel("生成数量")
            TextField("20", text: $vm.countText)
                .keyboardType(.numberPad)
                .font(monoFont(15))
                .padding(.horizontal, 10)
                .frame(height: 44)
                .background(Color.outBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.line, lineWidth: 1)
                )
                .cornerRadius(12)
            FieldLabel("域名格式（可多行）")
            CodeEditor(
                placeholder: "例如：6数字.tw\n4数字+1英文.my\n3汉字.机构",
                text: $vm.formatText,
                minHeight: 104
            )
            .onChange(of: vm.formatText) { _ in
                vm.formatChanged()
            }
            if !vm.rules.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(vm.rules.map { $0.canonical }, id: \.self) { text in
                        ChipView(text: text) {}
                    }
                }
            }
            HintLine(text: vm.hint, kind: vm.hintKind)
            HStack(spacing: 10) {
                ActionButton(
                    title: vm.running ? "取消生成" : "开始生成",
                    kind: .primary,
                    height: 48
                ) {
                    vm.toggleGenerate()
                }
                ActionButton(title: "清空", kind: .plain, height: 48) {
                    vm.clearAll()
                }
            }
            HStack {
                Caption("常用格式库")
                Spacer()
                Button(action: { vm.toggleLibraryManage() }) {
                    Text(vm.libManage ? "完成" : "管理")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(vm.libManage ? .redInk : .muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(hex: 0xF5F7FB))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            Caption("常用格式（点一下填入）")
            if vm.library.isEmpty {
                Text("还没有常用格式，生成一次会自动加入")
                    .font(.system(size: 12))
                    .foregroundColor(.muted)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(vm.library, id: \.self) { item in
                        ChipView(text: item, manage: vm.libManage) {
                            vm.tapLibraryChip(item)
                        }
                    }
                }
            }
        }
    }

    private var resultCard: some View {
        CardBox {
            HStack(spacing: 8) {
                Circle().fill(Color.greenInk).frame(width: 8, height: 8)
                Text("生成结果")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.ink)
                Spacer()
                Text(vm.stat)
                    .font(.system(size: 13))
                    .foregroundColor(.muted)
            }
            OutputBox(text: vm.outText, placeholder: "还没有生成结果", maxHeight: 320)
            HStack(spacing: 10) {
                ActionButton(title: "复制全部", kind: .soft, height: 42, fontSize: 14) {
                    vm.copyAll()
                }
                ActionButton(title: "下载 TXT", kind: .soft, height: 42, fontSize: 14) {
                    if let url = vm.exportURL() {
                        exportURL = url
                        showShare = true
                    } else {
                        toast.show("还没有生成结果")
                    }
                }
            }
            ActionButton(
                title: vm.checkRunning ? "停止检测" : "检测未注册",
                kind: .greenSoft,
                height: 44
            ) {
                vm.toggleCheck()
            }
            HintLine(text: vm.checkHint, kind: .muted)
            if !vm.checkCards.isEmpty {
                VStack(spacing: 8) {
                    ForEach(vm.checkCards) { card in
                        ResultCardView(card: card, onCopy: {})
                    }
                }
            }
        }
    }
}
