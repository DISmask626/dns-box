import SwiftUI

struct BoxedField<Content: View>: View {
    let label: String
    let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(.muted)
                .lineLimit(1)
            content
        }
    }
}

struct FieldBoxModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .frame(height: 42)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.fieldBg)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.line, lineWidth: 1)
            )
            .cornerRadius(10)
    }
}

extension View {
    func fieldBox() -> some View {
        return modifier(FieldBoxModifier())
    }
}

struct MiniButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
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

struct FieldLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(.muted)
    }
}
