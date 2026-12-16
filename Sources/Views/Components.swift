import SwiftUI
import UIKit
import Combine

@MainActor
final class ClearCenter: ObservableObject {
    @Published var token = UUID()

    func clearAll() {
        token = UUID()
    }
}

struct AppHeader: View {
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.primaryBlue)
                    .frame(width: 40, height: 40)
                Text("D")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("域名工具箱")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.ink)
                Text("手机版 · 生成 / 查询 / 拼接 / 层级提取")
                    .font(.system(size: 12))
                    .foregroundColor(.muted)
            }
            Spacer()
            Button(action: onClear) {
                Image(systemName: "trash")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.ink)
                    .frame(width: 42, height: 42)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("一键清空")
        }
    }
}

struct CardBox<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .cornerRadius(16)
    }
}

struct CardTitle: View {
    let text: String
    var dotColor: Color = .primaryBlue

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(dotColor).frame(width: 8, height: 8)
            Text(text)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.ink)
            Spacer(minLength: 4)
        }
    }
}

struct Caption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct HintLine: View {
    let text: String
    var kind: HintKind = .muted

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(kind.color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum ActionKind {
    case primary, soft, green, greenSoft, dangerSoft, plain
}

struct ActionButton: View {
    let title: String
    var kind: ActionKind = .primary
    var height: CGFloat = 46
    var fontSize: CGFloat = 15
    var disabled: Bool = false
    let action: () -> Void

    private var fg: Color {
        switch kind {
        case .primary: return .white
        case .soft: return .primaryBlue
        case .green: return .white
        case .greenSoft: return .greenInk
        case .dangerSoft: return .redInk
        case .plain: return .ink
        }
    }

    private var bg: Color {
        switch kind {
        case .primary: return .primaryBlue
        case .soft: return .primarySoft
        case .green: return .greenInk
        case .greenSoft: return .greenSoft
        case .dangerSoft: return .redSoft
        case .plain: return Color(hex: 0xF2F4F8)
        }
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundColor(fg)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(bg)
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}

struct ChipView: View {
    let text: String
    var manage: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(manage ? Color.primaryBlue : Color.greenInk)
                    .lineLimit(1)
                if manage {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.primaryBlue.opacity(0.7))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(manage ? Color.primarySoft : Color.greenSoft)
            .cornerRadius(17)
            .overlay(
                Capsule().stroke(manage ? Color.primaryBlue.opacity(0.25) : Color.greenBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct CodeEditor: View {
    let placeholder: String
    @Binding var text: String
    var minHeight: CGFloat = 96

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(monoFont(14))
                    .foregroundColor(Color.muted.opacity(0.65))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(monoFont(14))
                .foregroundColor(.ink)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
                .frame(height: minHeight)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
        }
        .background(Color.fieldBg)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.line, lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

struct OutputBox: View {
    let text: String
    var placeholder: String = "还没有结果"
    var maxHeight: CGFloat = 320

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? placeholder : text)
                .font(monoFont(14))
                .foregroundColor(text.isEmpty ? Color.muted.opacity(0.7) : Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(maxHeight: maxHeight)
        .background(Color.outBg)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.line, lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

struct ConfirmOverlay: View {
    let message: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }
            VStack(alignment: .leading, spacing: 18) {
                Text(message)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("取消")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.muted)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Color(hex: 0xF2F4F8))
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    Button(action: onConfirm) {
                        Text("确定")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.redInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Color.redSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.redBorder, lineWidth: 1.5)
                            )
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(Color.white)
            .cornerRadius(18)
            .padding(.horizontal, 26)
        }
        .zIndex(20)
    }
}

struct ToastOverlay: View {
    @Binding var message: String?

    var body: some View {
        Group {
            if let m = message {
                VStack {
                    Spacer()
                    Text(m)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color(hex: 0x101828).opacity(0.92))
                        .clipShape(Capsule())
                        .padding(.bottom, 86)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .task(id: m) {
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    if message == m { message = nil }
                }
            }
        }
        .zIndex(30)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

func makeExportURL(text: String, name: String) -> URL? {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
        guard let data = text.data(using: .utf8) else { return nil }
        try data.write(to: url)
        return url
    } catch {
        return nil
    }
}

func isLightCopyable(_ text: String) -> Bool {
    return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

struct ToneColors {
    let ink: Color
    let bg: Color
    let border: Color

    static func of(_ tone: String) -> ToneColors {
        switch tone {
        case "ok":
            return ToneColors(ink: .greenInk, bg: .greenSoft, border: .greenBorder)
        case "warn":
            return ToneColors(ink: .orangeInk, bg: .orangeSoft, border: .orangeBorder)
        case "bad":
            return ToneColors(ink: .redInk, bg: .redSoft, border: .redBorder)
        default:
            return ToneColors(ink: .muted, bg: .softGrayBg, border: .line)
        }
    }
}

extension Color {
    static let softGrayBg = Color(hex: 0xF8FAFC)
}

struct ResultCardView: View {
    let card: ResultCard
    let onCopy: () -> Void

    var body: some View {
        if card.tone == "info" {
            Text(card.domain)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.line, lineWidth: 1)
                )
                .overlay(
                    HStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: 0x98A2B3))
                            .frame(width: 3)
                        Spacer()
                    }
                )
                .cornerRadius(12)
        } else {
            cardBody
        }
    }

    private var cardBody: some View {
        let colors = ToneColors.of(card.tone)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(card.domain)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(card.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colors.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(colors.bg)
                    .cornerRadius(9)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(colors.border, lineWidth: 1)
                    )
            }
            HStack(spacing: 8) {
                Text(card.meta)
                    .font(.system(size: 12))
                    .foregroundColor(.muted)
                Spacer(minLength: 4)
                if !card.copyText.isEmpty {
                    Button(action: onCopy) {
                        Text("复制")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.primaryBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primarySoft)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !card.note.isEmpty {
                Text(card.note)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(card.tone == "bad" ? .redInk : (card.tone == "warn" ? .orangeInk : .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !card.raw.isEmpty {
                DisclosureGroup("原始响应") {
                    Text(card.raw)
                        .font(monoFont(12))
                        .foregroundColor(.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .font(.system(size: 12, weight: .medium))
                .tint(.primaryBlue)
                .foregroundColor(.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(colors.border, lineWidth: 1.5)
        )
        .overlay(
            HStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(colors.ink)
                    .frame(width: 4)
                Spacer()
            }
        )
        .cornerRadius(12)
    }
}

struct StatBox: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.muted)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.ink)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.line, lineWidth: 1)
        )
    }
}
