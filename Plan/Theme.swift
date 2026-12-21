import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    static let appBg = Color(hex: 0x0b0b12)
    static let appBg2 = Color(hex: 0x12121c)
    static let card = Color(hex: 0x1b1b27)
    static let card2 = Color(hex: 0x232333)
    static let card3 = Color(hex: 0x2b2b3f)
    static let appText = Color(hex: 0xf4f4f8)
    static let appText2 = Color(hex: 0xf4f4f8, opacity: 0.64)
    static let appText3 = Color(hex: 0xf4f4f8, opacity: 0.40)
    static let accent = Color(hex: 0x5e8bff)
    static let accent2 = Color(hex: 0x8d6bff)
    static let danger = Color(hex: 0xff453a)
    static let ok = Color(hex: 0x32d74b)
    static let warn = Color(hex: 0xffb454)
    static let line = Color.white.opacity(0.09)
    static let line2 = Color.white.opacity(0.16)
}

extension View {
    /// 卡片底：圆角 + 卡片色 + 细描边
    func cardStyle(radius: CGFloat = 16, fill: Color = .card) -> some View {
        self.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.line, lineWidth: 1)
        )
    }

    func appBackground() -> some View {
        self.background(
            ZStack {
                Color.appBg.ignoresSafeArea()
                LinearGradient(
                    colors: [Color.accent.opacity(0.16), Color.accent2.opacity(0.08), Color.clear],
                    startPoint: .topTrailing, endPoint: .center
                )
                .ignoresSafeArea()
            }
        )
    }
}

/// 屏幕顶部的小日期 + 大标题 + 副标题
struct ScreenHeader: View {
    let title: String
    let subtitle: String
    var trailing: AnyView? = nil

    var body: some View {
        let now = Date()
        let c = DateUtil.cal.dateComponents([.month, .day, .weekday], from: now)
        let wd = DateUtil.weekNames[((c.weekday ?? 1) - 1) % 7]
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(c.month ?? 1)月\(c.day ?? 1)日 \(wd)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appText2)
                Text(title)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundStyle(Color.appText)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appText2)
                    .lineLimit(1)
            }
            Spacer()
            if let trailing { trailing }
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
}
