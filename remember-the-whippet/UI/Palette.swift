import SwiftUI

/// The app's one palette (see Visual design in the spec). Tags can use any entry.
nonisolated enum PaletteColour: String, CaseIterable, Identifiable, Sendable {
    case red, orange, amber, green, teal, blue, indigo, purple, pink, brown, grey

    var id: String { rawValue }

    var hex: UInt32 {
        switch self {
        case .red: 0xE5484D
        case .orange: 0xF07A2B
        case .amber: 0xE8B000
        case .green: 0x3BA55C
        case .teal: 0x12A5A0
        case .blue: 0x3478F6
        case .indigo: 0x5B5BD6
        case .purple: 0x9B51E0
        case .pink: 0xE0569B
        case .brown: 0xA07050
        case .grey: 0x8E8E93
        }
    }

    var color: Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }

    /// A darker shade for tag names written on white, so they stay readable.
    var textColor: Color {
        switch self {
        case .amber: Color(red: 0.54, green: 0.40, blue: 0)
        case .green: Color(red: 0.13, green: 0.45, blue: 0.23)
        case .teal: Color(red: 11 / 255, green: 124 / 255, blue: 120 / 255)
        case .blue: Color(red: 0.12, green: 0.37, blue: 0.80)
        case .orange: Color(red: 0.70, green: 0.36, blue: 0.08)
        case .red: Color(red: 0.71, green: 0.14, blue: 0.09)
        case .pink: Color(red: 0.70, green: 0.20, blue: 0.47)
        case .purple: Color(red: 0.48, green: 0.21, blue: 0.75)
        case .indigo: Color(red: 0.30, green: 0.30, blue: 0.74)
        case .brown: Color(red: 0.48, green: 0.32, blue: 0.20)
        case .grey: .secondary
        }
    }

    var displayName: String { rawValue.capitalized }

    init(named name: String) {
        self = PaletteColour(rawValue: name) ?? .grey
    }
}

enum Theme {
    /// Teal, darkened so text and buttons on white stay readable (#0B7C78).
    static let accent = Color(red: 11 / 255, green: 124 / 255, blue: 120 / 255)
    /// For errors only. Dates are never red: a past due date isn't treated as late.
    static let warning = PaletteColour.red.color
    static let complete = accent
    static let postpone = PaletteColour.blue.color
    /// A grey circle for tasks with no priority.
    static let noPriority = Color.secondary.opacity(0.6)

    /// Priority 1 red, 2 amber, 3 blue; nil for no priority. Amber is far lighter than red,
    /// so the two can't be confused even as a thin stripe.
    static func priorityColour(_ priority: Int) -> Color? {
        switch priority {
        case 1: PaletteColour.red.color
        case 2: PaletteColour.amber.color
        case 3: PaletteColour.blue.color
        default: nil
        }
    }

    static var background: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var card: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}
