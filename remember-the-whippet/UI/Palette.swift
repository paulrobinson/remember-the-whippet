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

    var displayName: String { rawValue.capitalized }

    init(named name: String) {
        self = PaletteColour(rawValue: name) ?? .grey
    }
}

enum Theme {
    static let accent = PaletteColour.teal.color
    static let overdue = PaletteColour.red.color
    static let complete = PaletteColour.green.color

    /// Priority 1 red, 2 orange, 3 blue; nil for no priority.
    static func priorityColour(_ priority: Int) -> Color? {
        switch priority {
        case 1: PaletteColour.red.color
        case 2: PaletteColour.orange.color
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
