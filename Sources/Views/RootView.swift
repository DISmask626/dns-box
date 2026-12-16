import SwiftUI

@MainActor
final class ToastCenter: ObservableObject {
    @Published var message: String?

    func show(_ text: String) {
        message = text
    }
}

enum AppTab: String, CaseIterable {
    case gen
    case dns
    case join
    case level

    var title: String {
        switch self {
        case .gen: return "生成"
        case .dns: return "DNS 查询"
        case .join: return "拼接"
        case .level: return "层级"
        }
    }

    var icon: String {
        switch self {
        case .gen: return "gearshape.fill"
        case .dns: return "antenna.radiowaves.left.and.right"
        case .join: return "link"
        case .level: return "square.stack.3d.up.fill"
        }
    }
}

@MainActor
struct RootView: View {
    @StateObject private var toast: ToastCenter
    @StateObject private var gen: GenerateViewModel
    @StateObject private var dns: DNSViewModel
    @StateObject private var join: JoinViewModel
    @StateObject private var levels: LevelsViewModel

    @State private var tab: AppTab = .gen
    @State private var showClearConfirm = false

    init() {
        let t = ToastCenter()
        _toast = StateObject(wrappedValue: t)
        _gen = StateObject(wrappedValue: GenerateViewModel(toast: t))
        _dns = StateObject(wrappedValue: DNSViewModel(toast: t))
        _join = StateObject(wrappedValue: JoinViewModel())
        _levels = StateObject(wrappedValue: LevelsViewModel())
    }

    var body: some View {
        ZStack {
            Color.appBg.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        AppHeader(onClear: handleClearTap)
                        pageContent
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity)
                }
                .id(tab)
                TabBar(tab: $tab)
            }
            if showClearConfirm {
                ConfirmOverlay(
                    message: "清空所有页面的输入和结果？（不会删除常用格式库）",
                    onCancel: { showClearConfirm = false },
                    onConfirm: {
                        showClearConfirm = false
                        gen.clearAll()
                        dns.clearAll()
                        join.clearJoin()
                        levels.clearAll()
                        toast.show("已清空全部页面")
                    }
                )
            }
        }
        .overlay(ToastOverlay(message: $toast.message))
        .environmentObject(toast)
    }

    private func handleClearTap() {
        if gen.running {
            toast.show("正在生成，请先点「取消生成」")
            return
        }
        showClearConfirm = true
    }

    @ViewBuilder
    private var pageContent: some View {
        switch tab {
        case .gen:
            GenerateView(vm: gen)
        case .dns:
            DNSView(vm: dns)
        case .join:
            JoinView(vm: join)
        case .level:
            LevelsView(vm: levels)
        }
    }
}

struct TabBar: View {
    @Binding var tab: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button {
                    tab = item
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 18, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(tab == item ? .primaryBlue : .muted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
        .background(Color.white.ignoresSafeArea(edges: .bottom))
        .overlay(
            Rectangle().fill(Color.line).frame(height: 1),
            alignment: .top
        )
    }
}
