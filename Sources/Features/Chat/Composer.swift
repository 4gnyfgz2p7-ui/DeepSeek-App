import SwiftUI

struct Composer: View {
    @Binding var text: String
    var session: ChatSession
    @Bindable var settings: AppSettings
    var focused: FocusState<Bool>.Binding
    var voice: VoiceSession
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
                .opacity(voice.isVisible ? 0 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    /// 输入区是一整张玻璃卡片：正文行与工具行同卡，和参考界面的结构一致
    private var glassCard: some View {
        VStack(spacing: 9) {
            TextField("发消息", text: $text, axis: .vertical)
                .focused(focused)
                .lineLimit(1...6)
                .font(.system(size: 17))
                .foregroundStyle(Theme.text)
                .tint(Theme.accent)
                .padding(.top, 11)
                .padding(.bottom, 1)

            HStack(spacing: 8) {
                ToggleChip(title: "深度思考", systemName: "brain", isOn: $settings.deepThinking)
                ToggleChip(title: "智能搜索", systemName: "globe", isOn: $settings.webSearch)

                Spacer(minLength: 2)

                CircleIconButton(systemName: "plus") {
                    show(hint: "图片与文件入口将在附件阶段接入")
                }
                .accessibilityIdentifier("composer.plus")

                CircleIconButton(systemName: "keyboard") {
                    focused.wrappedValue.toggle()
                }

                primaryButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 10)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        // 录音期间整片辉光盖住输入区：卡片与免责声明都隐藏
        .opacity(voice.isVisible ? 0 : 1)
        .animation(.snappy(duration: 0.22), value: session.isStreaming)
        .animation(.snappy(duration: 0.22), value: text.isEmpty)
    }

    /// 空输入时是蓝色语音钮，有内容时变发送，流式时统一显示停止
    @ViewBuilder
    private var primaryButton: some View {
        if session.isStreaming {
            Button {
                session.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            MicButton(
                voice: voice,
                onBegin: { focused.wrappedValue = false },
                onFinish: { cancelled in
                    guard !cancelled else { return }
                    // 端侧语音识别还没接：先明确告诉用户，而不是假装发出了一条消息
                    self.show(hint: "语音识别将在后续阶段接入")
                }
            )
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
            .accessibilityIdentifier("composer.send")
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
