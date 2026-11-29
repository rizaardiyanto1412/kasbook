import Foundation

public struct NoteSuggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let note: String
    public let categoryId: String?
    public let accountId: String
    public let toAccountId: String?
    public let amount: Double
    public let date: String

    public init(id: String, note: String, categoryId: String?, accountId: String, toAccountId: String?, amount: Double, date: String) {
        self.id = id
        self.note = note
        self.categoryId = categoryId
        self.accountId = accountId
        self.toAccountId = toAccountId
        self.amount = amount
        self.date = date
    }

    public static func matching(query: String, type: TxType, in snapshot: Snapshot, limit: Int = 5) -> [NoteSuggestion] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        var bestByNote: [String: (tx: Transaction, trimmed: String, isPrefix: Bool)] = [:]
        for tx in snapshot.transactions.values where !tx.deleted && tx.type == type {
            let trimmed = tx.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            guard lower.contains(q) else { continue }
            let isPrefix = lower.hasPrefix(q)
            if let existing = bestByNote[lower] {
                if tx.date > existing.tx.date || (tx.date == existing.tx.date && tx.updatedAt > existing.tx.updatedAt) {
                    bestByNote[lower] = (tx, trimmed, isPrefix)
                }
            } else {
                bestByNote[lower] = (tx, trimmed, isPrefix)
            }
        }

        return bestByNote.values
            .sorted { a, b in
                if a.isPrefix != b.isPrefix { return a.isPrefix }
                if a.tx.date != b.tx.date { return a.tx.date > b.tx.date }
                return a.tx.updatedAt > b.tx.updatedAt
            }
            .prefix(limit)
            .map { item in
                NoteSuggestion(
                    id: item.tx.id,
                    note: item.trimmed,
                    categoryId: item.tx.categoryId,
                    accountId: item.tx.accountId,
                    toAccountId: item.tx.toAccountId,
                    amount: item.tx.amount,
                    date: item.tx.date
                )
            }
    }
}
