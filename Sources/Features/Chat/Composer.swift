import SwiftUI

struct Composer: View {
    @Binding var text: String
    var session: ChatSession
    @Bindable var settings: AppSettings
    var focused: FocusState<Bool>.Binding
    var onSend: () -> Void

    @State private var hint: String?

    var body: some View {
        VStack(spacing: 8) {
            if let hint {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .liquidGlass(in: Capsule())
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            glassCard

            Text("回答由 AI 生成，仅供参考")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiaryText.opacity(0.75))
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    /// 输入区是一整张玻璃卡片：正文行与工具行同卡，和参考界面的结构一致
    private var glassCard: some View {
        VStack(spacing: 9) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("按住说话", text: $text, axis: .vertical)
                    .focused(focused)
                    .lineLimit(1...6)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.text)
                    .tint(Theme.accent)
                    .padding(.top, 11)
                    .padding(.bottom, 1)

                if session.isStreaming {
                    Button {
                        session.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.background)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.text))
                    }
                    .buttonStyle(.plain)
                    .transition(.scale.combined(with: .opacity))
                }
            }

            HStack(spacing: 8) {
                ToggleChip(title: "深度思考", systemName: "brain", isOn: $settings.deepThinking)
                ToggleChip(title: "智能搜索", systemName: "globe", isOn: $settings.webSearch)

                Spacer(minLength: 2)

                CircleIconButton(systemName: "plus") {
                    show(hint: "图片与文件入口将在附件阶段接入")
                }

                CircleIconButton(systemName: focused.wrappedValue ? "mic" : "keyboard") {
                    if focused.wrappedValue {
                        show(hint: "按住说话将在语音阶段接入")
                    } else {
                        focused.wrappedValue = true
                    }
                }

                primaryButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 10)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .animation(.snappy(duration: 0.22), value: session.isStreaming)
        .animation(.snappy(duration: 0.22), value: text.isEmpty)
    }

    /// 空输入时是蓝色语音钮，有内容时变发送，流式时统一显示停止
    @ViewBuilder
    private var primaryButton: some View {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isStreaming {
            Button {
                if session.isStreaming {
                    session.stop()
                } else {
                    show(hint: "按住说话将在语音阶段接入")
                }
            } label: {
                Image(systemName: session.isStreaming ? "stop.fill" : "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        } else {
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent))
                    .transition(.scale.combined(with: .opacity))
            }
            .buttonStyle(.plain)
        }
    }

    private func show(hint message: String) {
        withAnimation(.snappy(duration: 0.2)) { hint = message }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.snappy(duration: 0.2)) { hint = nil }
        }
    }
}

struct ContextBadge: View {
    var usage: Usage?
    var tier: ContextTier

    var body: some View {
        let used = usage?.contextTotal ?? 0
        Text("\(Self.format(used)) / \(tier.label)")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Theme.tertiaryText)
    }

    static func format(_ value: Int) -> String {
        if value >= 1000 {
            return String(format: "%.1fK", Double(value) / 1000)
        }
        return "\(value)"
    }
}
