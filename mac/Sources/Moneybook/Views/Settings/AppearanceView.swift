import AppKit
import MoneybookCore
import SwiftUI

/// Settings → Appearance: Light / Dark / System for this Mac, and every app colour for both modes.
/// Colours sync to the iPhone app through the `theme_colors` setting.
struct AppearanceView: View {
    @Environment(AppModel.self) private var model
    @UIState private var confirmReset = false

    var body: some View {
        @Bindable var theme = ThemeStore.shared
        let entries = ThemeColors.entries(for: .mac)
        VStack(spacing: 0) {
            DrawerHeader(title: "Appearance")
            ScrollView {
                VStack(spacing: 0) {
                    MBCard(title: "Mode") {
                        Picker("Mode", selection: $theme.mode) {
                            ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                        Text("Applies to this Mac only.")
                            .font(.system(size: 12)).foregroundStyle(MB.fg2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.bottom, 12)
                    }
                    MBCard(title: "Preview") { preview }
                    ForEach(ThemeColors.sections, id: \.self) { section in
                        let rows = entries.filter { $0.section == section }
                        MBCard(title: section) {
                            columnHeads
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, e in
                                ColorRow(entry: e, last: i == rows.count - 1)
                            }
                        }
                    }
                    Text("Colours sync to Kasbook on your iPhone.")
                        .font(.system(size: 12)).foregroundStyle(MB.fg2)
                        .padding(.bottom, 10)
                    Button("Reset All Colours…") { confirmReset = true }
                        .disabled(theme.custom.isEmpty)
                        .padding(.bottom, 24)
                }
                .padding(.top, 12)
            }
            .background(MB.bg2)
        }
        .confirmationDialog("Reset all colours to the defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { ThemeStore.shared.resetAll(model: model) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also resets them on your iPhone.")
        }
    }

    private var columnHeads: some View {
        HStack(spacing: 0) {
            Spacer()
            Text("Light").frame(width: 56)
            Text("Dark").frame(width: 56)
            Color.clear.frame(width: 30)
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(MB.fg3)
        .padding(.horizontal, 14)
    }

    /// A day header and two rows, drawn with the current colours.
    private var preview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("30").font(.system(size: 20, weight: .semibold).monospacedDigit())
                Text("Mon").font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(MB.chip, in: RoundedRectangle(cornerRadius: 3))
                Spacer()
                Text(model.money(150_000)).foregroundStyle(MB.inc)
                Text(model.money(42_500)).foregroundStyle(MB.exp)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(MB.chrome)
            .bottomLine()
            sampleRow("Salary", "Bonus", "Bank", model.money(150_000), MB.inc)
            sampleRow("Lunch", "Food", "Cash", model.money(42_500), MB.exp)
            sampleRow("Bank → Cash", "Transfer", "", model.money(200_000), MB.xfer)
            MB.bg2.frame(height: 8)
        }
        .font(.system(size: 14).monospacedDigit())
        .foregroundStyle(MB.fg)
        .background(MB.bg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(MB.line, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func sampleRow(_ note: String, _ cat: String, _ acc: String, _ amount: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(cat).font(.system(size: 12.5)).foregroundStyle(MB.fg3).frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(note).foregroundStyle(MB.fgNote)
                if !acc.isEmpty { Text(acc).font(.system(size: 12)).foregroundStyle(MB.fg3) }
            }
            Spacer()
            Text(amount).foregroundStyle(color)
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .bottomLine()
    }
}

/// One colour: name, a picker for light mode, a picker for dark mode, and reset.
private struct ColorRow: View {
    @Environment(AppModel.self) private var model
    var entry: ThemeColors.Entry
    var last: Bool

    var body: some View {
        let theme = ThemeStore.shared
        HStack(spacing: 0) {
            Text(entry.label).font(.system(size: 14.5)).foregroundStyle(MB.fg)
            Spacer(minLength: 8)
            picker(dark: false).frame(width: 56)
            picker(dark: true).frame(width: 56)
            Button { theme.reset(entry.key, model: model) } label: {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(MB.fg2)
            .opacity(theme.isCustom(entry.key) ? 1 : 0)
            .disabled(!theme.isCustom(entry.key))
            .help("Back to the default colour")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) { if !last { MB.line.frame(height: 1) } }
    }

    private func picker(dark: Bool) -> some View {
        let theme = ThemeStore.shared
        let binding = Binding<Color>(
            get: { Self.color(theme.value(entry.key, dark: dark)) },
            set: { theme.set(entry.key, dark: dark, Self.hex($0), model: model) }
        )
        return ColorPicker("\(entry.label), \(dark ? "dark" : "light") mode", selection: binding, supportsOpacity: false)
            .labelsHidden()
            .help(ThemeColors.string(theme.value(entry.key, dark: dark)))
    }

    static func color(_ hex: UInt32) -> Color {
        Color(nsColor: NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                               blue: CGFloat(hex & 0xff) / 255, alpha: 1))
    }

    static func hex(_ c: Color) -> UInt32? {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return nil }
        func b(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return b(n.redComponent) << 16 | b(n.greenComponent) << 8 | b(n.blueComponent)
    }
}
