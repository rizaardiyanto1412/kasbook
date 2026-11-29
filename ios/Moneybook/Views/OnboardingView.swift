import MoneybookClient
import MoneybookCore
import SwiftUI

/// Three short steps right after someone creates an account: currency, starting balances, a few tips.
/// Steps slide forward and back; the amounts on screen react as the choices change.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var forward = true
    @State private var currency = ""
    @State private var balances: [String: String] = [:]
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                switch step {
                case 0: currencyStep.transition(slide)
                case 1: balancesStep.transition(slide)
                default: doneStep.transition(slide)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            footer
        }
        .background(MM.bg.ignoresSafeArea())
        .sensoryFeedback(trigger: step) { _, new in new == 2 ? .success : .impact(weight: .light) }
        .onAppear { if currency.isEmpty { currency = suggestedCurrency } }
        .task {
            // A brand-new account has no rows on the phone yet.
            if model.snapshot.accounts.isEmpty { await model.sync() }
        }
    }

    // MARK: Frame

    private var header: some View {
        VStack(spacing: 14) {
            HStack {
                Button { go(to: step - 1) } label: { Icon("left", size: 24).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(MM.fg).accessibilityLabel("Back")
                    .opacity(step == 1 ? 1 : 0).disabled(step != 1)
                Spacer()
                Button("Skip") { go(to: 2) }
                    .font(.system(size: 15.5, weight: .medium)).foregroundStyle(MM.fg2).frame(minHeight: 44).padding(.horizontal, 8)
                    .opacity(step < 2 ? 1 : 0).disabled(step == 2)
            }
            StepBar(step: step).padding(.horizontal, 14)
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .animation(.easeOut(duration: 0.2), value: step)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if !error.isEmpty {
                Text(error).font(.system(size: 14)).foregroundStyle(MM.exp).multilineTextAlignment(.center)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            if busy {
                ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 54)
                    .background(MM.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            } else {
                KasButton(title: step == 2 ? "Start using Kasbook" : "Continue", action: next)
                    .accessibilityIdentifier("onboarding.next")
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .animation(.easeOut(duration: 0.2), value: error)
    }

    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        let inEdge: Edge = forward ? .trailing : .leading
        let outEdge: Edge = forward ? .leading : .trailing
        return .asymmetric(insertion: .move(edge: inEdge).combined(with: .opacity),
                           removal: .move(edge: outEdge).combined(with: .opacity))
    }

    private func heading(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.5).foregroundStyle(MM.fg)
            Text(sub).font(.system(size: 16)).foregroundStyle(MM.fg2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A small window of the indigo backdrop that shows a live amount.
    private func amountCard(_ caption: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white.opacity(0.82))
            Text(Fmt.money(value, currency))
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: value))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background { Aurora() }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: MM.accent.opacity(0.28), radius: 14, y: 8)
    }

    // MARK: Step 1: currency

    private var currencyStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heading("Choose your currency", "Every amount in Kasbook uses it. You can change it later in Settings.")
                amountCard("Your amounts will look like this", sampleAmount)
                    .animation(.spring(response: 0.45, dampingFraction: 0.8), value: currency)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(currencyOptions, id: \.self) { code in
                        currencyCell(code)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: currency)
    }

    private func currencyCell(_ code: String) -> some View {
        let on = code == currency
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { currency = code }
        } label: {
            VStack(spacing: 3) {
                Text(code).font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(Fmt.symbol(code)).font(.system(size: 13)).opacity(0.75)
            }
            .foregroundStyle(on ? Color.white : MM.fg)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(on ? AnyShapeStyle(MM.accent.gradient) : AnyShapeStyle(MM.bg2))
            }
            .shadow(color: on ? MM.accent.opacity(0.3) : .clear, radius: 8, y: 4)
            .scaleEffect(on ? 1.04 : 1)
        }
        .buttonStyle(Sink())
        .accessibilityLabel("\(code), \(Fmt.symbol(code))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// 1,250,000 for currencies without cents in daily use, 1,250.50 otherwise.
    private var sampleAmount: Double { Money.fractionDigits(currency) == 0 ? 1_250_000 : 1_250.50 }

    // MARK: Step 2: balances

    private var visibleAccounts: [Account] { model.snapshot.sortedAccounts.filter { !$0.hidden && !$0.deleted } }

    private var startingTotal: Double {
        visibleAccounts.reduce(0) { $0 + (Money.parse(balances[$1.id] ?? "") ?? 0) }
    }

    private var balancesStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heading("Starting balances", "How much is in each account today? Leave one empty to start it at 0.")
                amountCard("You're starting with", startingTotal)
                    .animation(.spring(response: 0.45, dampingFraction: 0.8), value: startingTotal)
                if visibleAccounts.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleAccounts.enumerated()), id: \.element.id) { i, a in
                            if i > 0 { Hairline().padding(.leading, 62) }
                            balanceRow(a).arrive(0.05 * Double(i))
                        }
                    }
                    .background(MM.bg2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("For a credit card, enter what you owe as a negative number, e.g. -250.")
                        .font(.system(size: 13.5)).foregroundStyle(MM.fg3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func balanceRow(_ a: Account) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(for: a))
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(MM.accent)
                .frame(width: 38, height: 38)
                .background(MM.pressed, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(a.name).font(.system(size: 16.5)).foregroundStyle(MM.fg)
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Text(Fmt.symbol(currency)).font(.system(size: 15)).foregroundStyle(MM.fg3)
                TextField("0", text: Binding(get: { balances[a.id] ?? "" }, set: { balances[a.id] = $0 }))
                    .keyboardType(.numbersAndPunctuation)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 17, weight: .medium, design: .rounded).monospacedDigit())
                    .frame(maxWidth: 140)
                    .accessibilityLabel("\(a.name) starting balance")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 60)
    }

    private func symbol(for a: Account) -> String {
        let kind = model.snapshot.groups[a.groupId]?.kind ?? ""
        let name = a.name.lowercased()
        if kind == "card" || name.contains("card") { return "creditcard" }
        if name.contains("cash") || name.contains("wallet") { return "banknote" }
        if kind == "liability" { return "arrow.down.circle" }
        return "building.columns"
    }

    // MARK: Step 3: done

    private var doneStep: some View {
        ScrollView {
            VStack(spacing: 0) {
                FinishMark().padding(.top, 8)
                Text("You're all set")
                    .font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.5).foregroundStyle(MM.fg)
                    .arrive(0.45)
                Text("Three things that help on day one.")
                    .font(.system(size: 16)).foregroundStyle(MM.fg2).padding(.top, 6)
                    .arrive(0.5)
                VStack(alignment: .leading, spacing: 20) {
                    tip("plus", "Tap + to log a purchase", "Pick a category and an account, type the amount, and save.").arrive(0.6)
                    tip("left", "Look back in time", "The arrows at the top move between months.").arrive(0.68)
                    tip("sparkle", "Let your AI log it for you", "Connect Claude or another assistant in Settings → AI Assistant. Then just say what you spent.").arrive(0.76)
                }
                .padding(.top, 30)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func tip(_ icon: String, _ head: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Icon(icon, size: 21).foregroundStyle(MM.accent)
                .frame(width: 44, height: 44)
                .background(MM.pressed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(head).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(MM.fg)
                Text(body).font(.system(size: 15)).foregroundStyle(MM.fg2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Actions

    private var suggestedCurrency: String {
        let local = Locale.current.currency?.identifier ?? "USD"
        return local.count == 3 ? local : "USD"
    }

    /// The device's currency first, then the common list.
    private var currencyOptions: [String] {
        var list = Money.commonCodes
        let s = suggestedCurrency
        list.removeAll { $0 == s }
        return [s] + list
    }

    private func go(to target: Int) {
        guard target != step, (0...2).contains(target) else { return }
        error = ""
        forward = target > step
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.88)) { step = target }
    }

    private func next() {
        error = ""
        switch step {
        case 0:
            run {
                if model.currency != currency { try await model.updateSettings(["currency": currency]) }
                go(to: 1)
            }
        case 1:
            run {
                for a in visibleAccounts {
                    let text = (balances[a.id] ?? "").trimmingCharacters(in: .whitespaces)
                    if text.isEmpty { continue }
                    guard let amount = Money.parse(text) else { throw APIError(status: 0, message: "\(a.name): enter a number, e.g. 1500 or -250.") }
                    try await model.saveAccount(id: a.id, groupId: a.groupId, name: a.name, initialBalance: amount,
                                                includeInTotals: a.includeInTotals, hidden: a.hidden, note: a.note)
                }
                go(to: 2)
            }
        default:
            model.finishOnboarding()
        }
    }

    private func run(_ op: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await op() } catch { self.error = error.localizedDescription }
        }
    }
}
