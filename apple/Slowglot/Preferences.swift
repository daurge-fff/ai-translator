import SwiftUI
import Observation

/// Appearance and accent — the settings the Profile screen owns and every
/// screen reads.
///
/// The interface language is deliberately **not** here. It lives in
/// `Settings → Slowglot → Language`, which iOS owns, and the app follows it.
/// A second switcher inside the app would fight the system one and is the sort
/// of thing that makes an app feel like a guest on the platform.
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

    /// Shortcuts for the common choices. The picker below them opens the full
    /// system colour panel, and that is the real control.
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

    private enum Key {
        static let appearance = "pref.appearance"
        static let accent = "pref.accent"
        static let customAccent = "pref.accent.custom"
        static let haptics = "pref.haptics"
        static let shareAsImage = "pref.share.image"
        static let sourceLang = "pref.lang.source"
        static let targetLang = "pref.lang.target"
    }

    var appearance: Appearance {
        didSet { write(appearance.rawValue, forKey: Key.appearance) }
    }

    /// The chosen preset. `nil` means the user picked a custom colour, which is
    /// kept separately so the picker reopens on it.
    var accent: Accent? {
        didSet {
            // `UserDefaults` raises on a `nil` insert, so a cleared preset is a
            // removal. A custom colour is the only path that clears it.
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

    /// The app's own switch over every generator. `Haptics` reads it before it
    /// fires, so turning it off actually means silence rather than silence on
    /// the one path that remembered to check.
    /// Share a translation as a picture instead of a block of text. On by
    /// default; the toggle is for people who want plain text in a chat.
    var shareAsImage: Bool {
        didSet { write(shareAsImage, forKey: Key.shareAsImage) }
    }

    var haptics: Bool {
        didSet {
            write(haptics, forKey: Key.haptics)
            Haptics.isEnabled = haptics
        }
    }

    private let defaults = UserDefaults.standard

    /// The language pair, kept between launches. Stored as codes so a renamed
    /// catalogue entry cannot break the saved choice.
    var sourceLangCode: String? {
        didSet { write(sourceLangCode ?? "", forKey: Key.sourceLang) }
    }

    var targetLangCode: String? {
        didSet { write(targetLangCode ?? "", forKey: Key.targetLang) }
    }

    /// When false, changes stay in memory. Screenshot runs use it so forcing a
    /// theme or an accent does not overwrite what the person chose.
    private var persists = true

    init() {
        let appearance = Appearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        let accentRaw = defaults.string(forKey: Key.accent)
        let custom = defaults.string(forKey: Key.customAccent).flatMap(Color.init(hex:))

        self.appearance = appearance
        self.accent = accentRaw.flatMap(Accent.init(rawValue:))
        self.customAccent = custom ?? .blue
        self.haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
        self.shareAsImage = defaults.object(forKey: Key.shareAsImage) as? Bool ?? true
        Haptics.isEnabled = self.haptics
        self.sourceLangCode = defaults.string(forKey: Key.sourceLang).flatMap { $0.isEmpty ? nil : $0 }
        self.targetLangCode = defaults.string(forKey: Key.targetLang).flatMap { $0.isEmpty ? nil : $0 }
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
