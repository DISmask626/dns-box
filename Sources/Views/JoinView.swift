import SwiftUI
import UIKit

@MainActor
final class JoinViewModel: ObservableObject {
    @Published var domainsText = ""
    @Published var urlsText = ""
    @Published var output = ""
    @Published var hint = ""
    @Published var hintKind: HintKind = .muted
    @Published var rowCount = 0

    private var rowsText = ""

    func doJoin() {
        let dLines = domainsText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let uLines = urlsText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if dLines.isEmpty && uLines.isEmpty {
            hint = "请先粘贴域名和网址"
            hintKind = .bad
            return
        }
        let n = max(dLines.count, uLines.count)
        var rows: [String] = []
        for i in 0..<n {
            let d = i < dLines.count ? dLines[i] : ""
            let u = i < uLines.count ? uLines[i] : ""
            if d.isEmpty && u.isEmpty { continue }
            rows.append("\(d),\(u)")
        }
        rowsText = rows.joined(separator: "\n")
        output = rowsText
        rowCount = rows.count
        if rows.isEmpty {
            hint = "没有可拼接的内容"
            hintKind = .bad
        } else {
            hint = "✅ 已拼接 \(rows.count) 行"
            hintKind = .ok
        }
    }

    func reverseJoin() {
        let lines = output.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.isEmpty {
            hint = "没有可逆向拆分的结果"
            hintKind = .bad
            return
        }
        var dOut: [String] = []
        var uOut: [String] = []
        for line in lines {
            if let idx = line.firstIndex(of: ",") {
                dOut.append(String(line[..<idx]))
                uOut.append(String(line[line.index(after: idx)...]))
            } else {
                dOut.append(line)
                uOut.append("")
            }
        }
        domainsText = dOut.joined(separator: "\n")
        urlsText = uOut.joined(separator: "\n")
        rowCount = dOut.count
        hint = "✅ 已拆分为 \(dOut.count) 行"
        hintKind = .ok
    }

    func clearJoin() {
        domainsText = ""
        urlsText = ""
        output = ""
        rowsText = ""
        rowCount = 0
        hint = ""
        hintKind = .muted
    }

    func copyResult() {
        if output.isEmpty {
            UIPasteboard.general.string = ""
            return
        }
        UIPasteboard.general.string = output
    }

    func csvText() -> String {
        if rowsText.isEmpty { return "" }
        let lines = rowsText.components(separatedBy: .newlines)
        let escaped: [String] = lines.map { line in
            let parts = line.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            let first = parts.first.map(String.init) ?? ""
            let second = parts.count > 1 ? String(parts[1]) : ""
            return [csvCell(first), csvCell(second)].joined(separator: ",")
        }
        return "\u{FEFF}" + escaped.joined(separator: "\r\n") + "\r\n"
    }

    private func csvCell(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    func csvExportURL() -> URL? {
        let text = csvText()
        if text.isEmpty { return nil }
        return makeExportURL(text: text, name: "domains-urls.csv")
    }
}

@MainActor
struct JoinView: View {
    @ObservedObject var vm: JoinViewModel
    @EnvironmentObject var toast: ToastCenter
    @State private var exportURL: URL?
    @State private var showShare = false

    var body: some View {
        VStack(spacing: 12) {
            CardBox {
                CardTitle(text: "域名与网址拼接")
                Caption("左右按行一一对应，输出「域名,网址」。")
                FieldLabel("粘贴域名（每行一个）")
                CodeEditor(
                    placeholder: "例如：\nexample.com\nqjrvk.net",
                    text: $vm.domainsText,
                    minHeight: 92
                )
                FieldLabel("粘贴网址 URL（每行一个）")
                CodeEditor(
                    placeholder: "例如：\nhttps://example.com/a\nhttps://qjrvk.net/b",
                    text: $vm.urlsText,
                    minHeight: 92
                )
                HStack(spacing: 10) {
                    ActionButton(title: "开始拼接", kind: .primary) {
                        vm.doJoin()
                    }
                    ActionButton(title: "逆向拆分", kind: .soft) {
                        vm.reverseJoin()
                    }
                }
                HintLine(text: vm.hint, kind: vm.hintKind)
            }
            CardBox {
                HStack(spacing: 8) {
                    Circle().fill(Color.greenInk).frame(width: 8, height: 8)
                    Text("拼接结果")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.ink)
                    Spacer()
                    Text("\(vm.rowCount) 行")
                        .font(.system(size: 13))
                        .foregroundColor(.muted)
                }
                OutputBox(text: vm.output, placeholder: "还没有拼接结果", maxHeight: 300)
                HStack(spacing: 10) {
                    ActionButton(title: "复制结果", kind: .soft, height: 42, fontSize: 14) {
                        if vm.output.isEmpty {
                            toast.show("还没有拼接结果")
                        } else {
                            vm.copyResult()
                            toast.show("已复制拼接结果")
                        }
                    }
                    ActionButton(title: "导出 CSV", kind: .soft, height: 42, fontSize: 14) {
                        if let url = vm.csvExportURL() {
                            exportURL = url
                            showShare = true
                        } else {
                            toast.show("还没有拼接结果")
                        }
                    }
                }
                ActionButton(title: "清空", kind: .plain, height: 38, fontSize: 14) {
                    vm.clearJoin()
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let url = exportURL {
                ShareSheet(items: [url])
            }
        }
    }
}
