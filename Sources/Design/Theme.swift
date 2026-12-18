import SwiftUI

enum Theme {
    /// 纯黑背景（按你的要求）
    static let background = Color(hex: 0x000000)
    static let surface = Color(hex: 0x161619)
    static let surfaceRaised = Color(hex: 0x232327)
    static let bubble = Color(hex: 0x2A2A2E)
    static let accent = Color(hex: 0x4D6BFE)
    static let text = Color(hex: 0xEDEDF0)
    static let secondaryText = Color(hex: 0x8B8B92)
    static let tertiaryText = Color(hex: 0x61616A)
    static let danger = Color(hex: 0xFF6B6B)
    static let hairline = Color.white.opacity(0.07)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

extension View {
    /// 液态玻璃的统一入口。
    /// 参数集中在这里：后续要换成 clear / 调整 tint 强度，只改这一处，
    /// 不会散落到每个调用点。iOS 26 起为系统原生材质，无需自己模拟反光。
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        if let tint {
            self.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            self.glassEffect(.regular.interactive(), in: shape)
        }
    }
}

struct CircleIconButton: View {
    var systemName: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.text)
                .frame(width: 38, height: 38)
                .liquidGlass(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(systemName)
    }
}

struct ToggleChip: View {
    var title: String
    var systemName: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { isOn.toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemName)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(isOn ? Theme.accent : Theme.secondaryText)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .liquidGlass(in: Capsule(), tint: isOn ? Theme.accent.opacity(0.32) : nil)
        }
        .buttonStyle(.plain)
    }
}
