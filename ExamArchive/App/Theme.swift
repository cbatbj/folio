import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct RGBA: Equatable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat = 1

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

enum Theme {
    private static let paperLight = RGBA(r: 0.953, g: 0.937, b: 0.902)
    private static let paperDark = RGBA(r: 0.071, g: 0.090, b: 0.106)
    private static let inkLight = RGBA(r: 0.110, g: 0.141, b: 0.188)
    private static let inkDark = RGBA(r: 0.957, g: 0.941, b: 0.906)
    private static let cardLight = RGBA(r: 1, g: 0.988, b: 0.973)
    private static let cardDark = RGBA(r: 0.110, g: 0.141, b: 0.173)
    private static let accentLight = RGBA(r: 0.055, g: 0.420, b: 0.400)
    private static let accentDark = RGBA(r: 0.235, g: 0.733, b: 0.702)
    private static let dangerLight = RGBA(r: 0.706, g: 0.137, b: 0.094)
    private static let dangerDark = RGBA(r: 1, g: 0.478, b: 0.439)
    private static let goodLight = RGBA(r: 0.122, g: 0.478, b: 0.302)
    private static let goodDark = RGBA(r: 0.435, g: 0.796, b: 0.604)
    private static let mutedLight = RGBA(r: 0.369, g: 0.416, b: 0.471)
    private static let mutedDark = RGBA(r: 0.659, g: 0.698, b: 0.741)
    private static let lineLight = RGBA(r: 0.894, g: 0.867, b: 0.824)
    private static let lineDark = RGBA(r: 0.173, g: 0.212, b: 0.251)

    static let paper = adaptive(paperLight, paperDark)
    static let ink = adaptive(inkLight, inkDark)
    static let card = adaptive(cardLight, cardDark)
    static let accent = adaptive(accentLight, accentDark)
    static let danger = adaptive(dangerLight, dangerDark)
    static let good = adaptive(goodLight, goodDark)
    static let muted = adaptive(mutedLight, mutedDark)
    static let line = adaptive(lineLight, lineDark)

    static func adaptive(_ light: RGBA, _ dark: RGBA) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark.uiColor : light.uiColor
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let darkMode = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return darkMode ? dark.nsColor : light.nsColor
        })
        #endif
    }
}

#if os(iOS)
extension RGBA {
    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
}
#else
extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}
#endif

struct ArchiveCardModifier: ViewModifier {
    var elevated = false

    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            }
            .shadow(color: elevated ? Theme.ink.opacity(0.06) : .clear, radius: elevated ? 10 : 0, y: elevated ? 4 : 0)
    }
}

extension View {
    func archiveCard(elevated: Bool = false) -> some View {
        modifier(ArchiveCardModifier(elevated: elevated))
    }
}

private struct MacPaneActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var macPaneActive: Bool {
        get { self[MacPaneActiveKey.self] }
        set { self[MacPaneActiveKey.self] = newValue }
    }
}
