import SwiftUI
import UIKit

struct LevelBlock: Identifiable {
    let id: Int
    let title: String
    let names: [String]
}

@MainActor
final class LevelsViewModel: ObservableObject {
    @Published var input = ""
    @Published var blocks: [LevelBlock] = []
    @Published var hint = ""
    @Published var hintKind: HintKind = .muted

    private var copyNames: [String] = []

    var totalCount: Int {
        blocks.reduce(0) { $0 + $1.names.count }
    }

    func doLevels() {
        let res = LevelsExtractor.extractLevels(input)
        var out: [LevelBlock] = []
        for g in res.groups {
            out.append(LevelBlock(id: g.level, title: g.title, names: g.names))
        }
        if !res.puny.isEmpty {
            out.append(
                LevelBlock(
                    id: 999,
                    title: "中文域名（Punycode）（共 \(res.puny.count) 个）",
                    names: res.puny
                )
            )
        }
        blocks = out
        var names: [String] = []
        for block in out {
            names.append(contentsOf: block.names)
        }
        copyNames = names
        if out.isEmpty {
            hint = "没有识别到有效域名"
            hintKind = .bad
            return
        }
        var parts: [String] = []
        for g in res.groups {
            parts.append("\(LevelsExtractor.levelName(g.level)) \(g.names.count)")
        }
        if !res.puny.isEmpty {
            parts.append("Punycode \(res.puny.count)")
        }
        hint = "✅ " + parts.joined(separator: " / ")
        hintKind = .ok
    }

    func copyDomains() -> Bool {
        if copyNames.isEmpty { return false }
        UIPasteboard.general.string = copyNames.joined(separator: "\n")
        return true
    }

    func clearAll() {
        input = ""
        blocks = []
        hint = ""
        hintKind = .muted
        copyNames = []
    }
}

@MainActor
struct LevelsView: View {
    @ObservedObject var vm: LevelsViewModel
    @EnvironmentObject var toast: ToastCenter

    var body: some View {
        VStack(spacing: 12) {
            CardBox {
                CardTitle(text: "域名层级提取")
                Caption("自动忽略 IP 和备注，按一级 / 二级 / 三级域名层层拆分，中文域名自动转 Punycode。")
                FieldLabel("粘贴网址 / 域名（每行一个，可夹带备注）")
                CodeEditor(
                    placeholder: "https://sw.qjrvk.net\nhttps://a.b.example.com\n三十年.学树\n47.57.186.92",
                    text: $vm.input,
                    minHeight: 116
                )
                HStack(spacing: 10) {
                    ActionButton(title: "提取域名", kind: .primary) {
                        vm.doLevels()
                    }
                    ActionButton(title: "复制纯域名", kind: .soft) {
                        if vm.copyDomains() {
                            toast.show("已复制纯域名")
                        } else {
                            toast.show("还没有可复制的结果")
                        }
                    }
                }
                HintLine(text: vm.hint, kind: vm.hintKind)
            }
            CardBox {
                HStack(spacing: 8) {
                    Circle().fill(Color.greenInk).frame(width: 8, height: 8)
                    Text("提取结果")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.ink)
                    Spacer()
                    Text("\(vm.totalCount) 个")
                        .font(.system(size: 13))
                        .foregroundColor(.muted)
                }
                if vm.blocks.isEmpty {
                    Text("还没有提取结果")
                        .font(.system(size: 13))
                        .foregroundColor(.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .background(Color.outBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.line, lineWidth: 1)
                        )
                        .cornerRadius(12)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(vm.blocks) { block in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(block.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.primaryBlue)
                                    ForEach(Array(block.names.enumerated()), id: \.offset) { pair in
                                        Text(pair.element)
                                            .font(monoFont(14))
                                            .foregroundColor(.ink)
                                            .textSelection(.enabled)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(12)
                    }
                    .frame(maxHeight: 320)
                    .background(Color.outBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.line, lineWidth: 1)
                    )
                    .cornerRadius(12)
                }
            }
        }
    }
}
