import SwiftUI

extension Color {
    init(hex: String) {
        let value = UInt32(hex.drop { $0 == "#" }, radix: 16) ?? 0xFFFFFF
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    var hex: String {
        var (red, green, blue, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        #if os(macOS)
        (NSColor(self).usingColorSpace(.sRGB) ?? .white).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        func byte(_ part: CGFloat) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(red), byte(green), byte(blue))
    }
}

extension SettingsStore {
    func color(_ category: SegmentCategory) -> Color { Color(hex: values.sponsorBlock[category].color) }
}

func timestamp(_ seconds: Double) -> String {
    let total = Int(max(0, seconds))
    let tail = String(format: "%02d:%02d", total / 60 % 60, total % 60)
    return total >= 3600 ? "\(total / 3600):\(tail)" : tail
}
