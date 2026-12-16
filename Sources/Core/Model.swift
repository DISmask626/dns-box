import Foundation

enum SegmentType: String {
    case digits = "数字"
    case letters = "英文"
    case mixed = "混合"
    case chinese = "汉字"
}

struct DomainSegment: Equatable {
    var count: Int
    var type: SegmentType
}

enum ConstraintKind: String {
    case sequence, pair, triple, palindrome, exclude
}

struct FormatConstraint: Equatable, Hashable {
    let kind: ConstraintKind
    let label: String
    let value: String

    var key: String { kind.rawValue + ":" + value }
}

struct ParsedRule: Equatable {
    let segments: [DomainSegment]
    let suffix: String
    let constraints: [FormatConstraint]

    var base: String {
        segments.map { "\($0.count)\($0.type.rawValue)" }.joined(separator: "+") + "." + suffix
    }

    var key: String { base.lowercased() }

    var canonical: String {
        constraints.isEmpty ? base : base + "," + DomainFormatParser.serializeConstraints(constraints)
    }

    var hasChinese: Bool {
        segments.contains { $0.type == .chinese }
    }
}

enum GenerationError: LocalizedError {
    case message(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .cancelled: return "已取消生成"
        }
    }
}

struct ResultCard: Identifiable, Equatable {
    let id = UUID()
    let domain: String
    let label: String
    let tone: String   // ok / warn / bad / info
    let meta: String
    let note: String
    let raw: String
    let copyText: String
}
