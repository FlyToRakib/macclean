import AppKit
import SwiftUI

extension Color {
    /// Orange for warning text. The system orange is too faint for small text on a light
    /// background (about 2.5:1), so light mode uses a darker shade (about 4.6:1 on white).
    static let warningText = Color(nsColor: NSColor(name: "warningText") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .systemOrange
            : NSColor(srgbRed: 0.72, green: 0.35, blue: 0.0, alpha: 1)
    })
}
