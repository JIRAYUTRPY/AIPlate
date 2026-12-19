import AppKit
import SwiftUI

enum Theme {
    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
              blue: Double(v & 0xFF) / 255, opacity: a)
    }

    static let bg = hex(0x0A0A0D)
    static let panel = hex(0x0F0F14)
    static let card = hex(0x15151C)
    static let cardHover = hex(0x1B1B24)
    static let elevated = hex(0x1E1E28)
    static let border = Color.white.opacity(0.07)
    static let borderStrong = Color.white.opacity(0.13)

    static let text = hex(0xEDEDF3)
    static let textDim = hex(0xA0A0B4)
    static let textFaint = hex(0x62627A)

    static let accent = hex(0x8B5CF6)
    static let accentSoft = hex(0xA78BFA)
    static let accentGradient = LinearGradient(colors: [hex(0x9F7AEA), hex(0x6D4AE0)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let green = hex(0x34D399)
    static let red = hex(0xF87171)
    static let amber = hex(0xFBBF24)
    static let blue = hex(0x60A5FA)

    static let mono = Font.system(size: 12, design: .monospaced)

    private static let tagColors: [UInt32] = [0xA78BFA, 0x60A5FA, 0x34D399, 0xFBBF24, 0xF472B6, 0x22D3EE, 0xFB923C, 0xC084FC]

    /// Stable per-name color (Swift's hashValue is randomized per launch).
    static func tag(_ name: String) -> Color {
        var h: UInt32 = 5381
        for b in name.utf8 { h = (h &* 33) &+ UInt32(b) }
        return hex(tagColors[Int(h % UInt32(tagColors.count))])
    }
}

// MARK: - Reusable pieces

struct IconButtonStyle: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? Theme.accentSoft : Theme.textDim)
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(active ? Theme.accent.opacity(0.18) : (configuration.isPressed ? Theme.elevated : Theme.card)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(active ? Theme.accent.opacity(0.5) : Theme.border))
            .contentShape(Rectangle())
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Theme.text)
            .padding(.horizontal, 12).frame(height: 30)
            .background {
                if prominent {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.accentGradient)
                        .shadow(color: Theme.accent.opacity(0.35), radius: 8, y: 2)
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.card)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(prominent ? Color.white.opacity(0.15) : Theme.borderStrong))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct Tag: View {
    let text: String
    var icon: String?
    var color: Color = Theme.textDim

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 7).frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 5).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(0.18)))
    }
}

struct Kbd: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.textFaint)
            .padding(.horizontal, 5).frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.border))
    }
}

struct StatusDot: View {
    var color: Color = Theme.green
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .shadow(color: color.opacity(0.8), radius: 4)
    }
}

/// Makes the hidden-title-bar window draggable from empty background areas.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.isMovableByWindowBackground = true
            w.titlebarAppearsTransparent = true
            w.backgroundColor = NSColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1)
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
