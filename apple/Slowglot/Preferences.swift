import SwiftUI
import Observation

/// Appearance, accent and interface language — the three settings the Profile
/// screen owns and every screen reads.
///
/// Stored in `UserDefaults` through `@AppStorage`-like manual binding so the
/// values survive a launch without a separate persistence layer.
@MainActor
@Observable
final class Preferences {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }

        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }

        func title(_ strings: Strings) -> String {
            switch self {
            case .system: strings.system
            case .light: strings.light
            case .dark: strings.dark
            }
        }

        var symbol: String {
            switch self {
            case .system: "circle.lefthalf.filled"
            case .light: "sun.max.fill"
            case .dark: "moon.fill"
            }
        }
    }

    /// The accent is a real `Color` chosen with `ColorPicker`; these presets are
    /// only shortcuts so the common choices are one tap away.
    enum Accent: String, CaseIterable, Identifiable {
        case blue, indigo, purple, pink, red, orange, yellow, green, teal

        var id: String { rawValue }

        var color: Color {
            switch self {
            case .blue: .blue
            case .indigo: .indigo
            case .purple: .purple
            case .pink: .pink
            case .red: .red
            case .orange: .orange
            case .yellow: .yellow
            case .green: .green
            case .teal: .teal
            }
        }

        func title(_ strings: Strings) -> String {
            switch self {
            case .blue: strings.accentBlue
            case .indigo: strings.accentIndigo
            case .purple: strings.accentPurple
            case .pink: strings.accentPink
            case .red: strings.accentRed
            case .orange: strings.accentOrange
            case .yellow: strings.accentYellow
            case .green: strings.accentGreen
            case .teal: strings.accentTeal
            }
        }
    }

    enum InterfaceLanguage: String, CaseIterable, Identifiable {
        case english, russian
        var id: String { rawValue }

        func title(_ strings: Strings, in language: InterfaceLanguage) -> String {
            switch self {
            case .english: "English"
            case .russian: "Русский"
            }
        }

        var locale: Locale {
            switch self {
            case .english: Locale(identifier: "en")
            case .russian: Locale(identifier: "ru")
            }
        }
    }

    private enum Key {
        static let appearance = "pref.appearance"
        static let accent = "pref.accent"
        static let customAccent = "pref.accent.custom"
        static let interfaceLanguage = "pref.interface.language"
        static let autoTranslate = "pref.translate.auto"
        static let haptics = "pref.haptics"
    }

    var appearance: Appearance {
        didSet { write(appearance.rawValue, forKey: Key.appearance) }
    }

    /// The chosen preset. `nil` means the user picked a custom colour, which is
    /// kept separately so the picker reopens on it.
    var accent: Accent? {
        didSet {
            // `UserDefaults` raises on a `nil` insert, so a cleared preset is a
            // removal. Picking a custom colour is the only path that clears it.
            if let accent {
                write(accent.rawValue, forKey: Key.accent)
            } else {
                remove(Key.accent)
            }
        }
    }

    var customAccent: Color {
        didSet { write(customAccent.hexString, forKey: Key.customAccent) }
    }

    var interfaceLanguage: InterfaceLanguage {
        didSet { write(interfaceLanguage.rawValue, forKey: Key.interfaceLanguage) }
    }

    /// Translate while typing (800 ms after the last keystroke) instead of on a
    /// button press.
    var autoTranslate: Bool {
        didSet { write(autoTranslate, forKey: Key.autoTranslate) }
    }

    var haptics: Bool {
        didSet { write(haptics, forKey: Key.haptics) }
    }

    private let defaults = UserDefaults.standard

    /// When false, changes stay in memory. Screenshot runs use it so forcing a
    /// theme or a language does not overwrite what the person chose.
    private var persists = true

    init() {
        let appearance = Appearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        let accentRaw = defaults.string(forKey: Key.accent)
        let custom = defaults.string(forKey: Key.customAccent).flatMap(Color.init(hex:))

        self.appearance = appearance
        self.accent = accentRaw.flatMap(Accent.init(rawValue:))
        self.customAccent = custom ?? .blue
        self.interfaceLanguage = InterfaceLanguage(rawValue: defaults.string(forKey: Key.interfaceLanguage) ?? "") ?? .english
        self.autoTranslate = defaults.object(forKey: Key.autoTranslate) as? Bool ?? true
        self.haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
    }

    /// Stores a value, unless the run asked for a scratch configuration.
    private func write(_ value: Any, forKey key: String) {
        guard persists else { return }
        defaults.set(value, forKey: key)
    }

    private func remove(_ key: String) {
        guard persists else { return }
        defaults.removeObject(forKey: key)
    }

    /// `false` keeps demo overrides in memory only. Used by `DemoFlags.apply`.
    func disablePersistence() { persists = false }

    /// The colour the whole app tints with.
    var tint: Color { accent?.color ?? customAccent }

    var strings: Strings { interfaceLanguage == .russian ? .ru : .en }

    /// Picking a preset clears the custom colour; picking a custom colour clears
    /// the preset so the row shows what is actually in use.
    func choose(_ preset: Accent) {
        accent = preset
    }

    func chooseCustom(_ color: Color) {
        accent = nil
        customAccent = color
    }
}

// MARK: - Colour <-> hex

extension Color {
    /// `ColorPicker` hands back a `Color` with no readable components, so it is
    /// round-tripped through sRGB to be storable.
    var hexString: String {
        #if canImport(UIKit)
        let resolved = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "007AFF" }
        #elseif canImport(AppKit)
        let resolved = NSColor(self).usingColorSpace(.sRGB) ?? .systemBlue
        let r = resolved.redComponent, g = resolved.greenComponent, b = resolved.blueComponent
        #else
        let (r, g, b) = (CGFloat(0), CGFloat(0.48), CGFloat(1))
        #endif
        // `Int()` truncates, so a mid-point channel stores 127 instead of 128 and
        // the colour drifts by one step on every round trip.
        func channel(_ value: CGFloat) -> Int {
            max(0, min(255, Int((value * 255).rounded())))
        }
        return String(format: "%02X%02X%02X", channel(r), channel(g), channel(b))
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
