import Foundation
import UIKit

struct IndexedItem<T: Sendable>: Sendable {
    let index: Int
    let value: T
}

actor ItemQueue<T: Sendable> {
    private let items: [T]
    private var index = 0

    init(_ items: [T]) {
        self.items = items
    }

    func next() -> T? {
        guard index < items.count else { return nil }
        let item = items[index]
        index += 1
        return item
    }
}

/// Runs `work` over `items` with a bounded number of concurrent workers.
func runPool<T: Sendable>(_ items: [T], limit: Int = 4, _ work: @escaping (T) async -> Void) async {
    guard !items.isEmpty else { return }
    let q = ItemQueue(items)
    let n = max(1, min(limit, items.count))
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<n {
            group.addTask {
                while let item = await q.next() {
                    if Task.isCancelled { break }
                    await work(item)
                }
            }
        }
    }
}

func parseStopValue(_ text: String, total: Int) -> Int {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty || t == "全部" { return total }
    return max(1, Int(t) ?? total)
}

func clampInt(_ text: String, defValue: Int, lo: Int, hi: Int) -> Int {
    let n = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? defValue
    return min(hi, max(lo, n))
}

func formatElapsed(_ seconds: TimeInterval) -> String {
    return String(format: "%.1fs", seconds)
}

func copyToPasteboard(_ text: String) {
    UIPasteboard.general.string = text
}
