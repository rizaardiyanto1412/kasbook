import MoneybookCore
import SwiftUI

/// Shown in place of the tab bar while transactions are selected (long-press a row to start).
/// Changes the category, account or date of every selected transaction, or deletes them.
struct BulkEditBar: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @State private var busy = false

    enum Sheet: String, Identifiable { case category, account, date; var id: String { rawValue } }

    var body: some View {
        let s = model.snapshot
        let chosen = model.selected.compactMap { s.transactions[$0] }
        let onlyTransfers = !chosen.isEmpty && chosen.allSatisfy { $0.type == .transfer }
        VStack(spacing: 0) {
            HStack {
                Text(chosen.isEmpty ? "Tap transactions to select" : "\(chosen.count) selected")
                    .font(.system(size: 14, weight: .semibold))
                if !chosen.isEmpty {
                    Text(summary(Ledger.totals(chosen))).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(MM.fg2).lineLimit(1)
                }
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small) }
                Button("Done") { withAnimation(.easeOut(duration: 0.2)) { model.endSelection() } }
                    .accessibilityIdentifier("bulk.done")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MM.accent)
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            HStack(spacing: 0) {
                action("Category", "tag", disabled: onlyTransfers) { sheet = .category }
                action("Account", "creditcard") { sheet = .account }
                action("Date", "calendar") { sheet = .date }
                action("Delete", "trash", tint: MM.exp) { confirmDelete = true }
            }
            .disabled(chosen.isEmpty || busy)
            .opacity(chosen.isEmpty ? 0.4 : 1)
            .frame(height: 52)
        }
        .background(MM.tabBar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Hairline() }
        .sheet(item: $sheet) { k in
            switch k {
            case .category: BulkCategorySheet(types: Set(chosen.map(\.type))) { setCategory($0) }
            case .account: BulkAccountSheet { setAccount($0) }
            case .date: BulkDateSheet(count: chosen.count, start: chosen.first.map(\.day) ?? Periods.today()) { setDate($0) }
            }
        }
        .confirmationDialog(chosen.count == 1 ? "Delete this transaction?" : "Delete \(chosen.count) transactions?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let ids = model.selected
                run { await model.delete(transactionIds: ids); model.endSelection(); return "Deleted \(ids.count)" }
            }
        } message: {
            Text("This can't be undone.")
        }
    }

    private func action(_ label: String, _ symbol: String, tint: Color = MM.fgNote, disabled: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19))
                Text(label).font(.system(size: 11))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityIdentifier("bulk.\(label.lowercased())")
    }

    private func summary(_ t: Totals) -> String {
        var parts: [String] = []
        if t.income > 0 { parts.append("In \(Fmt.money(t.income, model.currency))") }
        if t.expense > 0 { parts.append("Out \(Fmt.money(t.expense, model.currency))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Changes

    private func setCategory(_ c: Category) {
        let type: TxType = c.type == .expense ? .expense : .income
        run {
            let r = await model.bulkUpdate(model.selected) { $0.type == type ? ["category_id": c.id] : nil }
            return report("Category: \(c.name)", r)
        }
    }

    private func setAccount(_ a: Account) {
        run {
            // A transfer can't go from an account to itself.
            let r = await model.bulkUpdate(model.selected) { $0.type == .transfer && $0.toAccountId == a.id ? nil : ["account_id": a.id] }
            return report("Account: \(a.name)", r)
        }
    }

    private func setDate(_ day: String) {
        run {
            let r = await model.bulkUpdate(model.selected) { tx in
                let time = tx.date.count > 10 ? String(tx.date.dropFirst(10)) : "T12:00"
                return tx.date.hasPrefix(day) ? nil : ["date": day + time]
            }
            return report("Moved to \(day)", r)
        }
    }

    private func report(_ what: String, _ r: (changed: Int, skipped: Int)) -> String {
        r.skipped == 0 ? "\(what) · \(r.changed) changed" : "\(what) · \(r.changed) changed, \(r.skipped) skipped"
    }

    private func run(_ op: @escaping () async -> String) {
        busy = true
        Task {
            let text = await op()
            busy = false
            model.toast(text, seconds: 2.4)
        }
    }
}

/// Categories of the selected types; transfers have no category and are skipped.
private struct BulkCategorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var types: Set<TxType>
    var onPick: (Category) -> Void

    var body: some View {
        let s = model.snapshot
        let catTypes: [CategoryType] = [.expense, .income].filter { types.contains($0 == .expense ? .expense : .income) }
        VStack(spacing: 0) {
            SheetHeader(title: "Set category")
            List {
                ForEach(catTypes) { type in
                    Section(catTypes.count > 1 ? type.label : "") {
                        ForEach(s.topCategories(type)) { top in
                            row(top, indent: false)
                            ForEach(s.subcategories(of: top.id)) { row($0, indent: true) }
                        }
                    }
                }
                if types.contains(.transfer) {
                    Text("Transfers have no category, so they stay as they are.")
                        .font(.system(size: 12.5)).foregroundStyle(MM.fg2)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .background(MM.bg2)
        .presentationDetents([.medium, .large])
    }

    private func row(_ c: Category, indent: Bool) -> some View {
        Button { dismiss(); onPick(c) } label: {
            HStack(spacing: 10) {
                Text(c.icon.isEmpty ? "•" : c.icon).frame(width: 24)
                Text(c.name).foregroundStyle(MM.fg)
                Spacer()
            }
            .padding(.leading, indent ? 26 : 0)
            .contentShape(Rectangle())
        }
        .listRowBackground(MM.bg)
        .accessibilityLabel(c.name)
    }
}

private struct BulkAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onPick: (Account) -> Void

    var body: some View {
        let s = model.snapshot
        let accounts = s.sortedAccounts.filter { !$0.hidden }
        VStack(spacing: 0) {
            SheetHeader(title: "Set account")
            List {
                ForEach(s.sortedGroups) { g in
                    let rows = accounts.filter { $0.groupId == g.id }
                    if !rows.isEmpty {
                        Section(g.name) {
                            ForEach(rows) { a in
                                Button { dismiss(); onPick(a) } label: {
                                    Text(a.name).foregroundStyle(MM.fg).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }
                                .listRowBackground(MM.bg)
                            }
                        }
                    }
                }
                Text("For a transfer this changes the \u{201C}from\u{201D} account.")
                    .font(.system(size: 12.5)).foregroundStyle(MM.fg2)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .background(MM.bg2)
        .presentationDetents([.medium, .large])
    }
}

private struct BulkDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    var count: Int
    var start: String
    var onPick: (String) -> Void
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Move \(count) to") {
                Button("Move") { dismiss(); onPick(String(Periods.localStamp(date).prefix(10))) }
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(MM.accent)
            }
            DatePicker("Date", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(.horizontal, 12)
            Text("Each transaction keeps its time of day.")
                .font(.system(size: 12.5)).foregroundStyle(MM.fg2)
            Spacer(minLength: 0)
        }
        .background(MM.bg)
        .presentationDetents([.large])
        .onAppear { date = Periods.parseStamp(start + "T12:00") ?? Date() }
    }
}
