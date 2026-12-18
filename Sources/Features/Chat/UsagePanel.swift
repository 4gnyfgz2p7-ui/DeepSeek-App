import SwiftUI

/// 用量面板的数据：一轮回答的 token 用量 + 当前会话的上下文上限。
/// 计价按「空闲时段」单价，与 App 端截图一致（输入未命中 1 元/百万，输出 4 元/百万）。
struct UsageSheetModel: Identifiable, Equatable {
    let id = UUID()
    var usage: Usage
    var contextLimit: Int

    /// 输入（缓存未命中）单价，元 / 百万 tokens
    static let inputPrice: Double = 1
    /// 输出单价，元 / 百万 tokens
    static let outputPrice: Double = 4
    /// 缓存命中单价。上游响应只给 token 数、不给单价，这里按空闲时段 0.5 元/百万估算。
    static let cacheHitPrice: Double = 0.5

    var inputCost: Double { Double(usage.inputTokens) * Self.inputPrice / 1_000_000 }
    var cacheHitCost: Double { Double(usage.cacheReadTokens) * Self.cacheHitPrice / 1_000_000 }
    var outputCost: Double { Double(usage.outputTokens) * Self.outputPrice / 1_000_000 }
    var totalCost: Double { inputCost + cacheHitCost + outputCost }

    /// 对话长度占用比例，向下取整：截图里 1869 / 300K 显示 0%。
    var contextPercent: Int {
        guard contextLimit > 0 else { return 0 }
        let used = usage.inputTokens + usage.cacheReadTokens + usage.outputTokens
        return used * 100 / contextLimit
    }

    static func money(_ value: Double) -> String {
        String(format: "%.6f", value)
    }

    static func tokens(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

/// 三层叠放的圆盘：与 App 端用量图标一致。
struct StackedDiscsIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let rx = rect.width / 2
        let ry = rect.height * 0.155
        let cx = rect.midX
        let ys = [rect.minY + ry, rect.midY, rect.maxY - ry]
        for y in ys {
            path.addEllipse(in: CGRect(x: cx - rx, y: y - ry, width: rx * 2, height: ry * 2))
        }
        path.move(to: CGPoint(x: cx - rx, y: ys[0]))
        path.addLine(to: CGPoint(x: cx - rx, y: ys[2]))
        path.move(to: CGPoint(x: cx + rx, y: ys[0]))
        path.addLine(to: CGPoint(x: cx + rx, y: ys[2]))
        return path
    }
}

private enum UsagePalette {
    static let primary = Color(hex: 0xFAFAFA)
    static let secondary = Color(hex: 0xBABBBB)
    static let value = Color(hex: 0xE6E6E6)
    static let footer = Color(hex: 0x8F9094)
}

/// 本轮用量面板。尺寸按参考截图逐项实测（3x 截图换算为 pt）：
/// 面板左右与底部各留 8pt、圆角 38pt；标题行中心距面板顶 60.7pt；
/// 明细卡内边距 26pt、行距 28pt、分隔线上下各约 15pt。
struct UsagePanel: View {
    let model: UsageSheetModel
    var onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 36, height: 5)
                    .padding(.top, 6)

                header
                    .padding(.top, 35)
                    .padding(.horizontal, 32)

                Text("按「空闲时段」价格计算")
                    .font(.system(size: 14))
                    .foregroundStyle(UsagePalette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                    .padding(.horizontal, 32)

                card
                    .padding(.top, 9)
                    .padding(.horizontal, 19)

                footer
                    .padding(.top, 24)
                    .padding(.bottom, 26)
            }
            // 与输入卡、胶囊、圆钮同一套原生液态玻璃；tint 只负责把亮度压到参考图的深色
            .liquidGlass(
                in: RoundedRectangle(cornerRadius: 38, style: .continuous),
                tint: Color(hex: 0x1C1C1E).opacity(0.55)
            )
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .offset(y: max(0, dragOffset))
            .gesture(
                DragGesture()
                    .onChanged { dragOffset = $0.translation.height }
                    .onEnded { value in
                        if value.translation.height > 80 {
                            onDismiss()
                        } else {
                            withAnimation(.snappy(duration: 0.2)) { dragOffset = 0 }
                        }
                    }
            )
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var header: some View {
        HStack(spacing: 6) {
            StackedDiscsIcon()
                .stroke(UsagePalette.primary, lineWidth: 1.5)
                .frame(width: 14, height: 16)

            Text("本轮消耗额度")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(UsagePalette.primary)

            Text("免费")
                .font(.system(size: 13))
                .foregroundStyle(UsagePalette.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.1)))

            Spacer(minLength: 8)

            Text("\(UsageSheetModel.money(model.totalCost)) 元")
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .foregroundStyle(UsagePalette.primary)
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            block(
                title: "输入",
                subtitles: model.usage.cacheReadTokens > 0 ? ["缓存未命中", "缓存命中"] : ["缓存未命中"],
                rows: inputRows
            )

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
                .padding(.top, 15)

            block(title: "输出", subtitles: nil, rows: outputRows)
                .padding(.top, 16)
        }
        .padding(.top, 32)
        .padding(.bottom, 16)
        .padding(.horizontal, 26)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black.opacity(0.22)))
    }

    private var inputRows: [UsageRow] {
        var rows = [
            UsageRow(label: "单价", value: "\(Self.priceText(UsageSheetModel.inputPrice)) / 百万 tokens"),
            UsageRow(label: "用量", value: "\(UsageSheetModel.tokens(model.usage.inputTokens)) tokens"),
            UsageRow(label: "金额", value: "\(UsageSheetModel.money(model.inputCost)) 元", isMoney: true)
        ]
        if model.usage.cacheReadTokens > 0 {
            rows = [
                UsageRow(label: "单价", value: "\(Self.priceText(UsageSheetModel.inputPrice)) / 百万 tokens"),
                UsageRow(label: "用量", value: "\(UsageSheetModel.tokens(model.usage.inputTokens)) tokens"),
                UsageRow(label: "金额", value: "\(UsageSheetModel.money(model.inputCost)) 元", isMoney: true),
                UsageRow(label: "命中单价", value: "\(Self.priceText(UsageSheetModel.cacheHitPrice)) / 百万 tokens"),
                UsageRow(label: "命中用量", value: "\(UsageSheetModel.tokens(model.usage.cacheReadTokens)) tokens"),
                UsageRow(label: "命中金额", value: "\(UsageSheetModel.money(model.cacheHitCost)) 元", isMoney: true)
            ]
        }
        return rows
    }

    private var outputRows: [UsageRow] {
        [
            UsageRow(label: "单价", value: "\(Self.priceText(UsageSheetModel.outputPrice)) / 百万 tokens"),
            UsageRow(label: "用量", value: "\(UsageSheetModel.tokens(model.usage.outputTokens)) tokens"),
            UsageRow(label: "金额", value: "\(UsageSheetModel.money(model.outputCost)) 元", isMoney: true)
        ]
    }

    private static func priceText(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
    }

    private func block(title: String, subtitles: [String]?, rows: [UsageRow]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(UsagePalette.primary)
                ForEach(subtitles ?? [], id: \.self) { subtitle in
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(UsagePalette.secondary)
                }
            }
            .frame(width: 115, alignment: .leading)

            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        Text(row.label)
                            .font(.system(size: 15))
                            .foregroundStyle(UsagePalette.secondary)
                            .frame(width: 76, alignment: .leading)
                        Text(row.value)
                            .font(
                                row.isMoney
                                    ? .system(size: 15, design: .monospaced)
                                    : .system(size: 15)
                            )
                            .foregroundStyle(UsagePalette.value)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(height: 28)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Circle()
                .stroke(UsagePalette.footer, lineWidth: 1.5)
                .frame(width: 11, height: 11)
            Text("截至本轮，对话长度已用 \(model.contextPercent)%")
                .font(.system(size: 13))
                .foregroundStyle(UsagePalette.footer)
        }
    }
}

private struct UsageRow: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    var isMoney = false
}
