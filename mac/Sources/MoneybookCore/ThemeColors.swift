import Foundation

/// Colours the user can change in Settings → Appearance, shared by the Mac and iPhone apps.
/// Changed colours sync through the `theme_colors` setting as JSON: `{"inc":{"light":"#0a8559","dark":"#4ade80"}}`.
/// Light / Dark / System mode is per device and is not synced.
public enum ThemeColors {
    public static let settingsKey = "theme_colors"

    public enum Platform: Sendable { case both, mac, ios }

    public struct Entry: Sendable, Identifiable {
        public let key: String
        public let label: String
        public let section: String
        public let light: UInt32
        public let dark: UInt32
        public let platform: Platform
        public var id: String { key }
    }

    /// One colour's custom values; nil keeps the default for that mode.
    public struct Pair: Codable, Equatable, Sendable {
        public var light: String?
        public var dark: String?
        public init(light: String? = nil, dark: String? = nil) { self.light = light; self.dark = dark }
        public var isEmpty: Bool { light == nil && dark == nil }
    }

    public static let sections = ["Amounts", "Accent", "Backgrounds", "Text and lines"]

    public static let all: [Entry] = [
        Entry(key: "inc", label: "Income", section: "Amounts", light: 0x0a8559, dark: 0x4ade80, platform: .both),
        Entry(key: "exp", label: "Expense", section: "Amounts", light: 0xd93b45, dark: 0xff6b70, platform: .both),
        Entry(key: "xfer", label: "Transfer", section: "Amounts", light: 0x5e6672, dark: 0x9aa1ae, platform: .both),
        Entry(key: "accent", label: "Accent", section: "Accent", light: 0x4b4fd6, dark: 0x7377f5, platform: .both),
        Entry(key: "accentPress", label: "Accent (pressed)", section: "Accent", light: 0x3d40bf, dark: 0x6064e6, platform: .both),
        Entry(key: "today", label: "Today", section: "Accent", light: 0x4b4fd6, dark: 0x8d90ff, platform: .both),
        Entry(key: "sat", label: "Saturday", section: "Accent", light: 0x4b4fd6, dark: 0x8d90ff, platform: .both),
        Entry(key: "sun", label: "Sunday", section: "Accent", light: 0xd93b45, dark: 0xff6b70, platform: .both),
        Entry(key: "bg", label: "Background", section: "Backgrounds", light: 0xffffff, dark: 0x16171b, platform: .both),
        Entry(key: "bg2", label: "Bands between days", section: "Backgrounds", light: 0xf3f4f8, dark: 0x0e0f12, platform: .both),
        Entry(key: "chrome", label: "Header bars", section: "Backgrounds", light: 0xffffff, dark: 0x1f2127, platform: .both),
        Entry(key: "desk", label: "Window", section: "Backgrounds", light: 0xf3f4f8, dark: 0x0b0c0f, platform: .mac),
        Entry(key: "tabBar", label: "Tab bar", section: "Backgrounds", light: 0xf3f4f8, dark: 0x1f2127, platform: .ios),
        Entry(key: "fg", label: "Text", section: "Text and lines", light: 0x111318, dark: 0xf2f3f7, platform: .both),
        Entry(key: "fgNote", label: "Notes", section: "Text and lines", light: 0x474d59, dark: 0xdadde4, platform: .both),
        Entry(key: "fg2", label: "Secondary text", section: "Text and lines", light: 0x6b7280, dark: 0xa1a7b3, platform: .both),
        Entry(key: "fg3", label: "Faint text", section: "Text and lines", light: 0x868c98, dark: 0x757b88, platform: .both),
        Entry(key: "chip", label: "Weekday chip", section: "Text and lines", light: 0x868c98, dark: 0x4f5562, platform: .both),
        Entry(key: "line", label: "Lines", section: "Text and lines", light: 0xdde0e7, dark: 0x2a2d35, platform: .both),
    ]

    public static func entries(for platform: Platform) -> [Entry] {
        all.filter { $0.platform == .both || $0.platform == platform }
    }

    public static func entry(_ key: String) -> Entry? { all.first { $0.key == key } }

    public static func decode(_ json: String?) -> [String: Pair] {
        guard let data = json?.data(using: .utf8), !data.isEmpty,
              let map = try? JSONDecoder().decode([String: Pair].self, from: data) else { return [:] }
        return map.filter { !$0.value.isEmpty }
    }

    public static func encode(_ map: [String: Pair]) -> String {
        let clean = map.filter { !$0.value.isEmpty }
        guard !clean.isEmpty else { return "" }
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        return (try? enc.encode(clean)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// "#4ade80" or "4ade80" → 0x4ade80.
    public static func hex(_ s: String?) -> UInt32? {
        guard var t = s?.trimmingCharacters(in: .whitespaces) else { return nil }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return v
    }

    public static func string(_ v: UInt32) -> String { String(format: "#%06x", v & 0xffffff) }

    /// The light and dark values to use for `key`, custom ones first.
    public static func resolve(_ key: String, _ map: [String: Pair]) -> (light: UInt32, dark: UInt32)? {
        guard let e = entry(key) else { return nil }
        let p = map[key]
        return (hex(p?.light) ?? e.light, hex(p?.dark) ?? e.dark)
    }
}

/// Light, Dark or follow the system. Saved per device.
public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
    public static let defaultsKey = "appearance_mode"
}
