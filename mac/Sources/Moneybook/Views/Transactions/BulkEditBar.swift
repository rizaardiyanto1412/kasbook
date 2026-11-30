import MoneybookCore
import SwiftUI

/// Bottom bar of the Daily list in selection mode: change category, account or date of the
/// selected transactions together, or delete them.
struct BulkEditBar: View {
    @Environment(AppModel.self) private var model
    /// Ids on the list now, for "Select All".
    var visible: [String]
    @UIState private var busy = false
    @UIState private var datePicker = false
    @UIState private var newDate = Date()
    @UIState private var confirmDelete = false
    @UIState private var notice: String?

    var body: some View {
        let s = model.snapshot
        let chosen = model.selected.compactMap { s.transactions[$0] }
        let types = Set(chosen.map(\.type))
        let allVisible = !visible.isEmpty && model.selected.isSuperset(of: visible)
        VStack(spacing: 0) {
            MB.line.frame(height: 1)
            HStack(spacing: 10) {
                Button(allVisible ? "Deselect All" : "Select All") {
                    if allVisible { model.selected.subtract(visible) } else { model.selected.formUnion(visible) }
                }
                .keyboardShortcut("a")
                VStack(alignment: .leading, spacing: 1) {
                    Text(chosen.isEmpty ? "Click rows to select" : "\(chosen.count) selected")
                        .font(.system(size: 14, weight: .semibold))
                    if let notice {
                        Text(notice).font(.system(size: 12)).foregroundStyle(MB.fg2)
                    } else if !chosen.isEmpty {
                        let t = Ledger.totals(chosen)
                        Text(summary(t)).font(.system(size: 12).monospacedDigit()).foregroundStyle(MB.fg2)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small) }
                Group {
                    categoryMenu(types: types)
                    accountMenu()
                    Button { newDate = chosen.first.flatMap { Periods.parseStamp($0.date) } ?? Date(); datePicker = true } label: {
                        Label("Date", systemImage: "calendar")
                    }
                    .popover(isPresented: $datePicker, arrowEdge: .top) { datePopover }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                }
                .disabled(chosen.isEmpty || busy)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(MB.chrome)
        }
        .onExitCommand { model.endSelection() }
        .confirmationDialog(chosen.count == 1 ? "Delete this transaction?" : "Delete \(chosen.count) transactions?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                let ids = Array(model.selected)
                run { await model.delete(transactionIds: ids); model.selected.subtract(ids); return "Deleted \(ids.count)" }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private func summary(_ t: Totals) -> String {
        var parts: [String] = []
        if t.income > 0 { parts.append("In \(model.money(t.income))") }
        if t.expense > 0 { parts.append("Out \(model.money(t.expense))") }
        return parts.isEmpty ? "Transfers only" : parts.joined(separator: " · ")
    }

    // MARK: Category

    /// Categories of the selected types only; transfers have no category and are skipped.
    private func categoryMenu(types: Set<TxType>) -> some View {
        let s = model.snapshot
        let catTypes: [CategoryType] = [.expense, .income].filter { types.contains($0 == .expense ? .expense : .income) }
        return Menu {
            if catTypes.count > 1 {
                ForEach(catTypes) { type in Section(type.label) { categoryItems(type, s) } }
            } else if let type = catTypes.first {
                categoryItems(type, s)
            }
        } label: {
            Label("Category", systemImage: "tag")
        }
        .menuIndicator(.visible)
        .fixedSize()
        .disabled(catTypes.isEmpty)
        .help(catTypes.isEmpty ? "Transfers have no category" : "Set the category of the selected transactions")
    }

    @ViewBuilder private func categoryItems(_ type: CategoryType, _ s: Snapshot) -> some View {
        ForEach(s.topCategories(type)) { top in
            let subs = s.subcategories(of: top.id)
            if subs.isEmpty {
                Button(title(top)) { setCategory(top) }
            } else {
                Menu(title(top)) {
                    Button(title(top)) { setCategory(top) }
                    Divider()
                    ForEach(subs) { sub in Button(title(sub)) { setCategory(sub) } }
                }
            }
        }
    }

    private func title(_ c: Category) -> String { c.icon.isEmpty ? c.name : "\(c.icon)  \(c.name)" }

    private func setCategory(_ c: Category) {
        let type: TxType = c.type == .expense ? .expense : .income
        run {
            let r = await model.bulkUpdate(model.selected) { $0.type == type ? ["category_id": c.id] : nil }
            return report("Category set to \(c.name)", r, skippedWhy: "other type")
        }
    }

    // MARK: Account

    private func accountMenu() -> some View {
        let s = model.snapshot
        let accounts = s.sortedAccounts.filter { !$0.hidden }
        return Menu {
            ForEach(s.sortedGroups) { g in
                let inGroup = accounts.filter { $0.groupId == g.id }
                if !inGroup.isEmpty {
                    Section(g.name) {
                        ForEach(inGroup) { a in Button(a.name) { setAccount(a) } }
                    }
                }
            }
        } label: {
            Label("Account", systemImage: "creditcard")
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help("Set the account of the selected transactions (the \u{201C}from\u{201D} account of a transfer)")
    }

    private func setAccount(_ a: Account) {
        run {
            // A transfer can't go from an account to itself.
            let r = await model.bulkUpdate(model.selected) { $0.type == .transfer && $0.toAccountId == a.id ? nil : ["account_id": a.id] }
            return report("Account set to \(a.name)", r, skippedWhy: "transfer to that account")
        }
    }

    // MARK: Date

    private var datePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Move \(model.selected.count) to").font(.system(size: 13, weight: .semibold))
            DatePicker("", selection: $newDate, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            Text("Each transaction keeps its time of day.").font(.system(size: 12)).foregroundStyle(MB.fg2)
            HStack {
                Spacer()
                Button("Cancel") { datePicker = false }.keyboardShortcut(.cancelAction)
                Button("Move") { datePicker = false; setDate(newDate) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private func setDate(_ date: Date) {
        let day = String(Periods.localStamp(date).prefix(10))
        run {
            let r = await model.bulkUpdate(model.selected) { tx in
                let time = tx.date.count > 10 ? String(tx.date.dropFirst(10)) : "T12:00"
                return tx.date.hasPrefix(day) ? nil : ["date": day + time]
            }
            return report("Moved to \(Fmt.dayMonth(day))", r, skippedWhy: "already on that day")
        }
    }

    // MARK: Helpers

    private func report(_ what: String, _ r: (changed: Int, skipped: Int), skippedWhy: String) -> String {
        r.skipped == 0 ? "\(what) · \(r.changed) changed" : "\(what) · \(r.changed) changed, \(r.skipped) skipped (\(skippedWhy))"
    }

    private func run(_ op: @escaping () async -> String) {
        busy = true
        notice = nil
        Task {
            let text = await op()
            busy = false
            notice = text
            try? await Task.sleep(for: .seconds(4))
            if notice == text { notice = nil }
        }
    }
}
