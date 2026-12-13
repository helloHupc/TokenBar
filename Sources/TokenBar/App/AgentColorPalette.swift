import SwiftUI

enum AgentColorPalette {
    /// Clean, fresh instrumentation palette harmonized with the Emerald Pine canvas.
    private static let knownColors: [String: Color] = [
        "codex": Color(red: 0.06, green: 0.62, blue: 0.46),       // Emerald Jade
        "dsh": Color(red: 0.08, green: 0.54, blue: 0.72),         // Cerulean Teal
        "antigravity": Color(red: 0.09, green: 0.68, blue: 0.63), // Mint Cyan
        "pi": Color(red: 0.44, green: 0.38, blue: 0.80),          // Crisp Violet
        "claude": Color(red: 0.84, green: 0.45, blue: 0.25),      // Warm Coral
        "opencode": Color(red: 0.24, green: 0.56, blue: 0.42),    // Forest Pine
        "hermes": Color(red: 0.86, green: 0.58, blue: 0.16),      // Amber Gold
        "gemini": Color(red: 0.22, green: 0.48, blue: 0.84),      // Cobalt
        "kilo": Color(red: 0.82, green: 0.33, blue: 0.47),        // Rose
        "zcode": Color(red: 0.40, green: 0.66, blue: 0.26),       // Fresh Moss
        "cline": Color(red: 0.56, green: 0.42, blue: 0.74),       // Lavender Slate
        "cursor": Color(red: 0.33, green: 0.44, blue: 0.47),      // Petrol Grey
        "copilot": Color(red: 0.16, green: 0.52, blue: 0.64),     // Harbor Teal
        "amp": Color(red: 0.88, green: 0.42, blue: 0.28)          // Tangerine
    ]

    private static let fallbackPalette: [Color] = [
        Color(red: 0.06, green: 0.62, blue: 0.46),
        Color(red: 0.08, green: 0.54, blue: 0.72),
        Color(red: 0.44, green: 0.38, blue: 0.80),
        Color(red: 0.86, green: 0.58, blue: 0.16),
        Color(red: 0.09, green: 0.68, blue: 0.63),
        Color(red: 0.82, green: 0.33, blue: 0.47),
        Color(red: 0.40, green: 0.66, blue: 0.26),
        Color(red: 0.84, green: 0.45, blue: 0.25)
    ]

    static func color(for agent: String) -> Color {
        let key = agent.lowercased()
        if let fixed = knownColors[key] {
            return fixed
        }
        var hash = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        let idx = abs(hash) % fallbackPalette.count
        return fallbackPalette[idx]
    }
}
