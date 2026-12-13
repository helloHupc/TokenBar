import AppKit
import SwiftUI

enum TokenBarTheme {
    /// Refined Soft Graphite Studio palette (softer charcoal tones, zero harsh jet-black).

    /// Primary surface for active tabs, active pills, and primary buttons.
    static let primaryFill = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.910, green: 0.918, blue: 0.940, alpha: 1.0) // #E8EAF0 Soft Silver-White
        } else {
            return NSColor(red: 0.335, green: 0.358, blue: 0.412, alpha: 1.0) // #555B69 Airy Medium Graphite
        }
    })

    /// Contrasting foreground text/icon on top of `primaryFill`.
    static let primaryForeground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.155, green: 0.168, blue: 0.200, alpha: 1.0) // #272B33
        } else {
            return NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        }
    })

    static let accent = primaryFill
    static let accentSecondary = primaryFill

    /// Harmonized semantic data colors (reserved for charts, metrics, and status dots only).
    static let dataBlue = Color(red: 0.24, green: 0.51, blue: 0.96)
    static let sage = Color(red: 0.13, green: 0.68, blue: 0.52)
    static let ochre = Color(red: 0.90, green: 0.55, blue: 0.14)
    static let plum = Color(red: 0.55, green: 0.36, blue: 0.88)
    static let stone = Color(red: 0.54, green: 0.55, blue: 0.58)

    static let emerald = sage
    static let amber = ochre

    static let accentGradient = LinearGradient(
        colors: [primaryFill, primaryFill],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Clean neutral canvas (alabaster in Light mode; airy slate in Dark mode).
    static let canvasBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.145, green: 0.157, blue: 0.184, alpha: 1.0) // #25282F Airy Space Slate
        } else {
            return NSColor(red: 0.968, green: 0.971, blue: 0.978, alpha: 1.0) // #F7F8FA
        }
    })

    /// Crisp elevated card surface.
    static let cardBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.184, green: 0.198, blue: 0.232, alpha: 1.0) // #2F323B Elevated Airy Slate
        } else {
            return NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
        }
    })

    /// Clean neutral track for segmented controls & inset tags.
    static let controlTrack = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.224, green: 0.240, blue: 0.280, alpha: 1.0) // #393D47
        } else {
            return NSColor(red: 0.926, green: 0.931, blue: 0.944, alpha: 1.0) // #ECEEF1
        }
    })

    /// Clean header & footer chrome surface.
    static let chromeBackground = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 0.162, green: 0.175, blue: 0.205, alpha: 1.0) // #292D34
        } else {
            return NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
        }
    })

    static let cardBorder = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor.white.withAlphaComponent(0.095)
        } else {
            return NSColor.black.withAlphaComponent(0.075)
        }
    })

    static let cardShadow = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor.black.withAlphaComponent(0.24)
        } else {
            return NSColor.black.withAlphaComponent(0.04)
        }
    })
}

/// Refined graphite-charcoal segmented tab control.
struct AccentSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let titleProvider: (Option) -> String
    var fontSize: CGFloat = 11.5
    var verticalPadding: CGFloat = 5

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = (selection == option)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selection = option
                    }
                } label: {
                    Text(titleProvider(option))
                        .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? TokenBarTheme.primaryForeground : Color.primary.opacity(0.68))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, verticalPadding)
                        .padding(.horizontal, 6)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(TokenBarTheme.primaryFill)
                                    .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

extension View {
    func tokenBarCard(cornerRadius: CGFloat = 11) -> some View {
        self
            .background(TokenBarTheme.cardBackground, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(TokenBarTheme.cardBorder, lineWidth: 0.75)
            )
            .shadow(color: TokenBarTheme.cardShadow, radius: 4, x: 0, y: 1.5)
    }
}
