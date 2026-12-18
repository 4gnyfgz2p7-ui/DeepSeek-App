import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ChatScreen: View {
    @Environment(AppState.self) private var app
    var session: ChatSession

    @State private var draft = ""
    @FocusState private var focused: Bool
    @State private var voice = VoiceSession()

    private var bridge: TranscriptBridge { app.transcript }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                TopBar(
                    title: session.conversation.title,
                    isEmpty: session.isEmpty,
                    onMenu: { app.showSidebar = true },
                    onNew: { app.newConversation() }
                )

                // 网页视图常驻层级，而不是等非空才挂载：
                // WKWebView 从创建到能绘制需要约 2.5 秒，按需挂载会让首条消息落地时对话区一片空白。
                ZStack {
                    TranscriptView(bridge: bridge)
                        .background(Theme.background)

                    if !bridge.isReady {
                        TranscriptPending()
                    } else if session.isEmpty {
                        EmptyState()
                    }
                }
                // 点对话区收起键盘：内容已经在顶部时，下滑不会触发交互式收起，
                // 这时只有「点空白处」能把键盘收掉
                .simultaneousGesture(
                    TapGesture().onEnded { focused = false }
                )

                if let error = session.lastError {
                    ErrorBar(message: error) {
                        session.lastError = nil
                        session.regenerate()
                    }
                }

                Composer(
                    text: $draft,
                    session: session,
                    settings: app.settings,
                    focused: $focused,
                    voice: voice,
                    onSend: send
                )
            }

            // 长按语音：辉光盖住屏幕底部 45%，输入区整体让位
            if voice.isVisible {
                VoiceOverlay(voice: voice)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            // 验证用：模拟器自动进入长按语音态，让连续截图能覆盖辉光与取消态。
            // 真实手势路径由 UI 测试的长按覆盖。
            if ProcessInfo.processInfo.environment["DS_VOICE_DEMO"] == "1" {
                let delay = Double(ProcessInfo.processInfo.environment["DS_VOICE_DELAY"] ?? "") ?? 6
                try? await Task.sleep(for: .seconds(delay))
                voice.begin()
                if ProcessInfo.processInfo.environment["DS_VOICE_CANCEL"] == "1" {
                    try? await Task.sleep(for: .seconds(8))
                    voice.willCancel = true
                    try? await Task.sleep(for: .seconds(8))
                    voice.end(cancelled: true)
                } else {
                    try? await Task.sleep(for: .seconds(12))
                    voice.end(cancelled: false)
                }
            }
        }
        .task {
            // 富文本复制：同时写入纯文本与 HTML，粘贴到备忘录、微信、Word 都保留格式
            bridge.onCopy = { text, html in
                if let html, !html.isEmpty {
                    UIPasteboard.general.setItems([
                        [
                            UTType.utf8PlainText.identifier: text,
                            UTType.html.identifier: html
                        ]
                    ])
                } else {
                    UIPasteboard.general.string = text
                }
            }
            bridge.onRegenerate = { session.regenerate() }
            bridge.onUsage = { id in
                let usage = session.conversation.nodes.first(where: { $0.id.uuidString == id })?.usage
                    ?? session.contextUsage
                    ?? Usage()
                withAnimation(.snappy(duration: 0.28)) {
                    app.usageSheet = UsageSheetModel(
                        usage: usage,
                        contextLimit: app.settings.contextTier.tokens
                    )
                }
            }
            bridge.reset(session.path)
        }
        .onChange(of: session.conversation.id) { _, _ in
            bridge.reset(session.path)
        }
        .onChange(of: session.path.count) { _, _ in
            // 用户消息落库、回答落库都会走到这里：整段重建一次即可，
            // 流式期间的临时消息随之被正式节点替换
            bridge.reset(session.path)
        }
        .onChange(of: session.streamingID) { _, id in
            guard let id else { return }
            bridge.beginStreaming(id: id.uuidString, thinking: session.deepThinkingEnabled)
        }
        .onChange(of: session.streamText) { _, text in
            guard let id = session.streamingID else { return }
            bridge.setText(id: id.uuidString, text: text)
        }
        .onChange(of: session.streamThinking) { _, text in
            guard let id = session.streamingID else { return }
            bridge.setThinking(id: id.uuidString, text: text)
        }
        .onChange(of: session.isStreaming) { _, streaming in
            guard !streaming, let id = session.lastStreamingID else { return }
            bridge.removeStreamingMessage(id: id.uuidString)
        }
    }

    private func send() {
        let text = draft
        draft = ""
        session.send(text)
    }
}

struct TopBar: View {
    var title: String
    var isEmpty: Bool
    var onMenu: () -> Void
    var onNew: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CircleIconButton(systemName: "line.3.horizontal", action: onMenu)

            Spacer(minLength: 4)

            if !isEmpty {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            CircleIconButton(systemName: "plus", action: onNew)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }
}

/// 网页渲染器就绪前的原生占位：三个呼吸点，避免冷启动时对话区纯灰一块
struct TranscriptPending: View {
    @State private var phase = 0.0

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(Theme.secondaryText)
                        .frame(width: 7, height: 7)
                        .opacity(opacity(for: index))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 24)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }

    private func opacity(for index: Int) -> Double {
        // 用相位错开三个点，形成呼吸感
        let shifted = (phase + Double(index) * 0.33).truncatingRemainder(dividingBy: 1)
        return 0.25 + 0.6 * abs(0.5 - shifted)
    }
}

struct EmptyState: View {    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Brand.whale
            Text("你好，让我们开始聊天吧")
                .font(.system(size: 17))
                .foregroundStyle(Theme.text)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// 官方鲸鱼 logo：按颜色从参考截图抠出，背景纯黑，保持原生像素（128×99 @3x）。
/// 用 `scale: 3` 载入，3x 机型上 1:1 呈现，不做任何重采样。
enum Brand {
    @ViewBuilder
    static var whale: some View {
        if let url = Bundle.main.url(forResource: "whale", withExtension: "png", subdirectory: "brand"),
           let data = try? Data(contentsOf: url),
           let image = UIImage(data: data, scale: 3) {
            Image(uiImage: image)
        } else {
            Image(systemName: "fish.fill")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Theme.accent)
        }
    }
}

struct ErrorBar: View {
    var message: String
    var onRetry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.danger)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(3)
            Spacer(minLength: 0)
            Button("重试", action: onRetry)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.danger.opacity(0.08))
    }
}
