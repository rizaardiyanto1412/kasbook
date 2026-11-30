import AppKit
import MoneybookCore
import SwiftUI

/// SDK 27's SwiftUI declares `@State` as a macro whose plugin ships only with Xcode, so under
/// Command Line Tools we reach the property wrapper through this alias instead.
typealias UIState = SwiftUI.State

// SwiftUI and the ObjC runtime also export `Transaction`/`Category`; ours win inside this module.
typealias Transaction = MoneybookCore.Transaction
typealias Category = MoneybookCore.Category

/// The web app's colours (web/styles.css `:root`), light and dark. The user can change most of them
/// in Settings → Appearance (`ThemeColors`); views re-render when they do.
enum MB {
    static var accent: Color { ThemeStore.shared.color("accent") }
    static var accentPress: Color { ThemeStore.shared.color("accentPress") }
    static var inc: Color { ThemeStore.shared.color("inc") }
    static var exp: Color { ThemeStore.shared.color("exp") }
    static var xfer: Color { ThemeStore.shared.color("xfer") }
    static var bg: Color { ThemeStore.shared.color("bg") }
    static var bg2: Color { ThemeStore.shared.color("bg2") }
    static var fg: Color { ThemeStore.shared.color("fg") }
    static var fgNote: Color { ThemeStore.shared.color("fgNote") }
    static var fg2: Color { ThemeStore.shared.color("fg2") }
    static var fg3: Color { ThemeStore.shared.color("fg3") }
    static var chip: Color { ThemeStore.shared.color("chip") }
    static var line: Color { ThemeStore.shared.color("line") }
    static var today: Color { ThemeStore.shared.color("today") }
    static var chrome: Color { ThemeStore.shared.color("chrome") }
    static var sat: Color { ThemeStore.shared.color("sat") }
    static var sun: Color { ThemeStore.shared.color("sun") }
    /// Window background around the centred panes.
    static var desk: Color { ThemeStore.shared.color("desk") }
    static let overlay = Palette.dynamic(0x000000, 0x000000).opacity(0.35)
    /// Pie colours in slice order (same as web/js/views/stats.js).
    static let chart: [Color] = [0x2a78d6, 0xeb6834, 0x1baf7a, 0xeda100, 0xe87ba4, 0x2e9e3e, 0x6250d6, 0xe34948, 0x16a3b8, 0x9a6b3f, 0x8a93a3]
        .map { Palette.dynamic($0, $0) }
    static func chartColor(_ i: Int) -> Color { chart[i % chart.count] }
}

/// Colours by transaction type, plus the chart slots.
enum Palette {
    static var income: Color { MB.inc }
    static var expense: Color { MB.exp }
    static var transfer: Color { MB.xfer }
    static let ai = dynamic(0xb13fcb, 0xd67ff0)

    static func color(_ type: TxType) -> Color {
        switch type {
        case .income: income
        case .expense: expense
        case .transfer: transfer
        }
    }

    /// Categorical chart slots (validated for CVD separation; light and dark steps chosen separately).
    /// Charts show at most `chart.count - 1` categories and fold the rest into a grey "Other".
    static let chart: [Color] = [
        dynamic(0x2a78d6, 0x3987e5), dynamic(0xeb6834, 0xd95926), dynamic(0x1baf7a, 0x199e70), dynamic(0xeda100, 0xc98500),
        dynamic(0xe87ba4, 0xd55181), dynamic(0x008300, 0x008300), dynamic(0x6250d6, 0x9085e9), dynamic(0xe34948, 0xe66767),
    ]
    static let other = Color.gray.opacity(0.55)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        })
    }
    /// Slot colour by position; anything past the last named slot is "Other" grey (never cycled).
    static func chartColor(_ index: Int) -> Color { index < chart.count - 1 ? chart[index] : other }
}

/// Custom colours (synced in the `theme_colors` setting) and the Light / Dark / System mode (this Mac only).
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var custom: [String: ThemeColors.Pair] = [:]
    private var colors: [String: Color] = [:]
    /// Last value seen from the server, so unchanged syncs do nothing.
    @ObservationIgnored private var loaded = ""
    /// Set while a local change waits to be saved, so a sync can't bring back the old value.
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    var mode: AppearanceMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: AppearanceMode.defaultsKey)
            applyMode()
        }
    }

    private init() {
        mode = AppearanceMode(rawValue: UserDefaults.standard.string(forKey: AppearanceMode.defaultsKey) ?? "") ?? .system
        rebuild()
    }

    func color(_ key: String) -> Color { colors[key] ?? .gray }

    func applyMode() {
        switch mode {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Called whenever the synced settings change.
    func load(_ json: String?) {
        let v = json ?? ""
        guard !dirty, v != loaded else { return }
        loaded = v
        let map = ThemeColors.decode(v)
        if map != custom { custom = map; rebuild() }
    }

    /// The current value for one mode, custom or default.
    func value(_ key: String, dark: Bool) -> UInt32 {
        let r = ThemeColors.resolve(key, custom)
        return (dark ? r?.dark : r?.light) ?? 0x808080
    }
    func isCustom(_ key: String) -> Bool { custom[key] != nil }

    func set(_ key: String, dark: Bool, _ hex: UInt32?, model: AppModel) {
        var p = custom[key] ?? ThemeColors.Pair()
        let entry = ThemeColors.entry(key)
        // Storing the default is the same as no custom value.
        let value = hex.flatMap { $0 == (dark ? entry?.dark : entry?.light) ? nil : ThemeColors.string($0) }
        if dark { p.dark = value } else { p.light = value }
        if p.isEmpty { custom.removeValue(forKey: key) } else { custom[key] = p }
        rebuild()
        save(model)
    }
    func reset(_ key: String, model: AppModel) {
        custom.removeValue(forKey: key)
        rebuild()
        save(model)
    }
    func resetAll(model: AppModel) {
        custom = [:]
        rebuild()
        save(model)
    }

    /// Waits for the colour picker to settle, then writes the setting once.
    private func save(_ model: AppModel) {
        dirty = true
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
            let json = ThemeColors.encode(custom)
            do {
                try await model.updateSettings([ThemeColors.settingsKey: json])
                loaded = json
            } catch {
                model.errorMessage = "Couldn't save the colours: \(error.localizedDescription)"
            }
            dirty = false
        }
    }

    private func rebuild() {
        var c: [String: Color] = [:]
        for e in ThemeColors.all {
            let r = ThemeColors.resolve(e.key, custom) ?? (e.light, e.dark)
            c[e.key] = Palette.dynamic(r.light, r.dark)
        }
        colors = c
    }
}

enum Fmt {
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }
    private static let monthYear = formatter("MMMMyyyy")
    private static let monthYearShort = formatter("MMMyyyy")
    private static let monthShort = formatter("MMM")
    private static let monthLong = formatter("MMMM")
    private static let weekdayShort = formatter("EEE")
    private static let weekdayFull = formatter("EEEE")
    private static let dayMonth = formatter("MMMd")
    private static let longDate = formatter("EEEEMMMMdyyyy")
    private static let monthDot = formatter("MMyyyy")

    static func monthTitle(_ ym: YearMonth) -> String { date(ym).map(monthYear.string(from:)) ?? ym.key }
    /// "Oct 2026", like the web app's month switcher.
    static func monthLabel(_ ym: YearMonth) -> String { date(ym).map(monthYearShort.string(from:)) ?? ym.key }
    /// "10/1 ~ 10/31"
    static func shortRange(_ p: Period) -> String {
        func md(_ d: String) -> String { "\(Int(d.dropFirst(5).prefix(2)) ?? 0)/\(Int(d.suffix(2)) ?? 0)" }
        return "\(md(p.from)) ~ \(md(p.to))"
    }
    static func monthName(_ ym: YearMonth, short: Bool = false) -> String { date(ym).map((short ? monthShort : monthLong).string(from:)) ?? ym.key }
    static func weekday(_ day: String) -> String { Periods.date(day).map(weekdayShort.string(from:)) ?? "" }
    static func weekdayLong(_ day: String) -> String { Periods.date(day).map(weekdayFull.string(from:)) ?? "" }
    static func dayMonth(_ day: String) -> String { Periods.date(day).map(dayMonth.string(from:)) ?? day }
    static func longDate(_ day: String) -> String { Periods.date(day).map(longDate.string(from:)) ?? day }
    static func monthYearNumeric(_ day: String) -> String { Periods.date(day).map(monthDot.string(from:)) ?? "" }
    static func dayNumber(_ day: String) -> String { String(Int(day.suffix(2)) ?? 0) }
    static func range(_ p: Period) -> String { "\(dayMonth(p.from)) – \(dayMonth(p.to))" }

    private static func date(_ ym: YearMonth) -> Date? { Periods.date(Periods.dayKey(year: ym.year, month: ym.month, day: 1)) }
}

// MARK: - Small components

struct CategoryIcon: View {
    var icon: String
    var size: CGFloat = 28
    var tint: Color = .secondary
    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.12))
            if icon.isEmpty {
                Image(systemName: "questionmark").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.secondary)
            } else {
                Text(icon).font(.system(size: size * 0.55))
            }
        }
        .frame(width: size, height: size)
    }
}

struct AISparkle: View {
    var body: some View {
        Image(systemName: "sparkles")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.ai)
            .help("Added by your AI assistant")
            .accessibilityLabel("Added by AI")
    }
}

struct ProgressBar: View {
    var ratio: Double
    var tint: Color
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(tint).frame(width: geo.size.width * min(max(ratio, 0), 1))
            }
        }
        .frame(height: height)
    }
}

extension Font {
    /// Rounded figures for money.
    static func money(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}
