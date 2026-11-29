import MoneybookCore
import SwiftUI

// Pieces shared by the welcome page and the setup steps: the moving indigo backdrop, the "say it, it's
// booked" demo, the step progress bar, the finish mark and a pressable button. Every animation here has
// a Reduce Motion path that keeps the meaning (what changed) without the movement.

// MARK: - Backdrop

/// A slow indigo mesh that drifts like ink in water. Paused under Reduce Motion.
struct Aurora: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            MeshGradient(width: 3, height: 3, points: points(t), colors: colors)
        }
    }

    private func points(_ t: Double) -> [SIMD2<Float>] {
        func w(_ speed: Double, _ amount: Double, _ phase: Double = 0) -> Float { Float(sin(t * speed + phase) * amount) }
        return [
            [0, 0], [0.5 + w(0.21, 0.10), 0], [1, 0],
            [0, 0.45 + w(0.27, 0.10, 1)], [0.5 + w(0.31, 0.16, 2), 0.5 + w(0.23, 0.14)], [1, 0.55 + w(0.25, 0.12, 3)],
            [0, 1], [0.5 + w(0.19, 0.18, 4), 1], [1, 1],
        ]
    }

    private var colors: [Color] {
        let hex: [UInt32] = scheme == .dark
            ? [0x23256E, 0x2B2D8A, 0x34217A,
               0x3439A8, 0x4A3DBA, 0x272A86,
               0x3D40BF, 0x5A47C9, 0x2F3299]
            : [0x5D61E6, 0x4B4FD6, 0x5A3ED0,
               0x8387FB, 0x7465F2, 0x4B4FD6,
               0xA7B0FF, 0x8F7CFF, 0x676BEF]
        return hex.map { Color(red: Double(($0 >> 16) & 0xff) / 255, green: Double(($0 >> 8) & 0xff) / 255, blue: Double($0 & 0xff) / 255) }
    }
}

// MARK: - "Say it, it's booked" demo

/// One example of what someone might tell their AI, and the ledger row it becomes.
struct DemoEntry: Identifiable, Equatable {
    var id = UUID()
    var said: String
    var emoji: String
    var category: String
    var note: String
    var account: String
    var amount: Double
    var income = false

    func fresh() -> DemoEntry { var c = self; c.id = UUID(); return c }

    /// Amounts that look normal in the viewer's own currency.
    static func samples(_ currency: String) -> [DemoEntry] {
        let a: [Double]
        switch currency {
        case "IDR": a = [45_000, 28_000, 230_000, 3_500_000]
        case "VND": a = [65_000, 35_000, 450_000, 9_000_000]
        case "JPY": a = [1_200, 480, 6_400, 98_000]
        case "KRW": a = [12_000, 4_500, 64_000, 1_200_000]
        default: a = [14.80, 4.50, 64.00, 1_250.00]
        }
        return [
            DemoEntry(said: "Ramen with Alex, \(short(a[0], currency)), cash", emoji: "🍜", category: "Food", note: "Ramen with Alex", account: "Cash", amount: a[0]),
            DemoEntry(said: "Iced coffee \(short(a[1], currency)) on my card", emoji: "☕️", category: "Coffee", note: "Iced coffee", account: "Card", amount: a[1]),
            DemoEntry(said: "Groceries \(short(a[2], currency)) from the bank", emoji: "🛒", category: "Groceries", note: "Groceries", account: "Bank", amount: a[2]),
            DemoEntry(said: "Got paid \(short(a[3], currency)) for the design job", emoji: "💼", category: "Freelance", note: "Design job", account: "Bank", amount: a[3], income: true),
        ]
    }

    /// "45k", "1.2k", "4.50": how people say amounts out loud.
    private static func short(_ v: Double, _ currency: String) -> String {
        if v >= 1_000_000 { return (v / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + "M" }
        if v >= 10_000 { return (v / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "k" }
        return Fmt.num(v, currency)
    }
}

/// The welcome page's focal moment: a message types itself, then drops into the ledger as a real row.
struct LedgerDemo: View {
    var currency: String
    @State private var typed = ""
    @State private var bubbleVisible = false
    @State private var rows: [DemoEntry] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 8) {
                Spacer(minLength: 44)
                Text(typed.isEmpty ? " " : typed)
                    .font(.system(size: 15.5))
                    .foregroundStyle(Color(red: 0.11, green: 0.12, blue: 0.3))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 6)
            }
            .opacity(bubbleVisible ? 1 : 0)
            .offset(y: bubbleVisible ? 0 : 10)
            .blur(radius: bubbleVisible ? 0 : 4)

            VStack(spacing: 0) {
                HStack {
                    Text("Today").font(.system(size: 13, weight: .semibold)).foregroundStyle(MM.fg2)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
                ForEach(rows) { row in
                    DemoRow(entry: row, currency: currency)
                        .transition(.asymmetric(
                            insertion: .modifier(active: DropIn(progress: 0), identity: DropIn(progress: 1)),
                            removal: .opacity))
                }
            }
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .top)
            .background(MM.bg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color(red: 0.1, green: 0.1, blue: 0.35).opacity(0.22), radius: 18, y: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: you tell your AI what you spent, and Kasbook adds it to your book.")
        .task(id: currency) { await play() }
    }

    private func play() async {
        let samples = DemoEntry.samples(currency)
        rows = [samples[3].fresh(), samples[2].fresh(), samples[1].fresh()]
        var i = 0
        while !Task.isCancelled {
            let s = samples[i % samples.count]
            typed = ""
            withAnimation(.easeOut(duration: 0.25)) { bubbleVisible = true }
            if reduceMotion {
                typed = s.said
            } else {
                for ch in s.said {
                    typed.append(ch)
                    try? await Task.sleep(for: .milliseconds(ch == " " ? 45 : 32))
                    if Task.isCancelled { return }
                }
            }
            try? await Task.sleep(for: .milliseconds(550))
            if Task.isCancelled { return }
            withAnimation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(response: 0.55, dampingFraction: 0.8)) {
                bubbleVisible = false
                rows.insert(s.fresh(), at: 0)
                if rows.count > 3 { rows.removeLast() }
            }
            try? await Task.sleep(for: .milliseconds(2100))
            i += 1
        }
    }
}

/// New rows fall in from where the message was: down, out of a soft blur.
nonisolated private struct DropIn: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .offset(y: (1 - progress) * -46)
            .scaleEffect(0.94 + 0.06 * progress, anchor: .top)
    }
}

private struct DemoRow: View {
    var entry: DemoEntry
    var currency: String
    var body: some View {
        HStack(spacing: 12) {
            Text(entry.emoji).font(.system(size: 20))
                .frame(width: 38, height: 38)
                .background(MM.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.note).font(.system(size: 15, weight: .medium)).foregroundStyle(MM.fg).lineLimit(1)
                    Text("✦").font(.system(size: 11)).foregroundStyle(MM.ai)
                }
                Text("\(entry.category) · \(entry.account)").font(.system(size: 12.5)).foregroundStyle(MM.fg2).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Fmt.money(entry.amount, currency))
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(entry.income ? MM.inc : MM.exp)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

// MARK: - Controls

/// The onboarding buttons: they sink a little under the finger and spring back.
struct KasButton: View {
    enum Kind { case primary, secondary, onTint }
    var title: String
    var kind: Kind = .primary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(kind == .primary ? Color.white : kind == .onTint ? MM.accent : MM.fg)
                .background {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(kind == .primary ? AnyShapeStyle(MM.accent.gradient) : kind == .onTint ? AnyShapeStyle(Color.white) : AnyShapeStyle(MM.bg2))
                }
                .shadow(color: kind == .primary ? MM.accent.opacity(0.35) : .clear, radius: 12, y: 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(Sink())
    }
}

struct Sink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Three segments that fill as the steps go by.
struct StepBar: View {
    var step: Int
    var count = 3
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(MM.line)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(MM.accent).frame(width: i <= step ? g.size.width : 0)
                        }
                    }
                    .frame(height: 5)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: step)
        .accessibilityElement()
        .accessibilityLabel("Step \(step + 1) of \(count)")
    }
}

// MARK: - Finish mark

/// A ring that draws itself around a check, with a short burst of the ledger's colours.
struct FinishMark: View {
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(0..<12, id: \.self) { i in
                    let colors = [MM.accent, MM.inc, MM.exp, MM.ai]
                    Capsule().fill(colors[i % colors.count])
                        .frame(width: 5, height: i.isMultiple(of: 2) ? 12 : 8)
                        .offset(y: on ? -78 : -44)
                        .rotationEffect(.degrees(Double(i) * 30 + 8))
                        .opacity(on ? 0 : 1)
                        .animation(.easeOut(duration: 0.9).delay(0.35), value: on)
                }
            }
            Circle().fill(MM.pressed).frame(width: 104, height: 104)
                .scaleEffect(on ? 1 : 0.7)
                .animation(.spring(response: 0.5, dampingFraction: 0.6), value: on)
            Circle().trim(from: 0, to: on ? 1 : 0)
                .stroke(MM.accent.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 104, height: 104)
                .animation(.easeOut(duration: reduceMotion ? 0 : 0.6), value: on)
            Check().trim(from: 0, to: on ? 1 : 0)
                .stroke(MM.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                .frame(width: 40, height: 30)
                .animation(.easeOut(duration: reduceMotion ? 0 : 0.35).delay(reduceMotion ? 0 : 0.4), value: on)
        }
        .frame(width: 170, height: 170)
        .opacity(reduceMotion && !on ? 0 : 1)
        .animation(.easeIn(duration: 0.3), value: on)
        .onAppear { on = true }
        .accessibilityHidden(true)
    }
}

nonisolated private struct Check: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// Fades and lifts its content in once, after `delay`. Under Reduce Motion it only fades.
struct Arrive: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 18)
            .onAppear {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.85).delay(delay)) { shown = true }
            }
    }
}

extension View {
    func arrive(_ delay: Double = 0) -> some View { modifier(Arrive(delay: delay)) }
}
