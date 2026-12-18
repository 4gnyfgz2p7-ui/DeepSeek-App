import Foundation
import Observation

@MainActor
@Observable
final class ChatSession {
    private(set) var conversation: Conversation

    var isStreaming = false
    var streamText = ""
    var streamThinking = ""
    var streamTraces: [ToolTrace] = []
    var streamCitations: [Citation] = []
    var lastUsage: Usage?
    var lastError: String?
    /// 本轮流式回答的临时 id：正文还没落库时，渲染器靠它增量更新
    var streamingID: UUID?
    /// 上一轮的临时 id：兜住「没有任何产出就结束」的情况，用来清掉占位
    var lastStreamingID: UUID?

    private let store: ConversationStore
    private let settings: AppSettings
    private let keyProvider: () -> String
    private var task: Task<Void, Never>?
    private var thinkingStartedAt: Date?
    private var pendingStopReason: String?

    init(
        conversation: Conversation,
        store: ConversationStore,
        settings: AppSettings,
        keyProvider: @escaping () -> String
    ) {
        self.conversation = conversation
        self.store = store
        self.settings = settings
        self.keyProvider = keyProvider
        self.lastUsage = conversation.activePath.last(where: { $0.role == .assistant })?.usage
    }

    var path: [ChatNode] { conversation.activePath }
    var isEmpty: Bool { conversation.activePath.isEmpty && !isStreaming }

    /// 本轮请求是否开启深度思考：渲染器据此决定等待期是否显示「正在思考」
    var deepThinkingEnabled: Bool { settings.deepThinking }

    var contextUsage: Usage? {
        lastUsage ?? conversation.activePath.last(where: { $0.role == .assistant })?.usage
    }

    // MARK: - 发送

    func send(_ raw: String, location: String? = nil) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }

        // 离线演示：不碰网络与 Key，直接走本地剧本。
        // 这条分支让 UI 测试能在启动之后才产生内容，从而避开 XCTest 的启动空闲窗口限制。
        if DemoMode.offline {
            runDemo(loops: 1, question: text)
            return
        }

        guard !keyProvider().isEmpty else {
            lastError = "尚未填写 API Key，请到设置中填入"
            return
        }

        var node = ChatNode(parentID: conversation.activeLeafID, role: .user, text: text)
        node.reminder = RequestBuilder.reminder(location: location)
        conversation.nodes.append(node)
        conversation.activeLeafID = node.id
        conversation.updatedAt = Date()
        store.save(conversation)

        runTurn(leaf: node.id)
    }

    /// 重新生成：把活动叶回退到最后一个用户节点后重发，旧回答作为分支保留在 nodes 中
    func regenerate() {
        guard !isStreaming else { return }
        guard let lastUser = conversation.activePath.last(where: { $0.role == .user }) else { return }
        conversation.activeLeafID = lastUser.id
        conversation.updatedAt = Date()
        store.save(conversation)
        runTurn(leaf: lastUser.id)
    }

    func stop() {
        task?.cancel()
    }

    // MARK: - 演示回放（模拟器专用）

    /// 只铺一份完整的问答，不做流式。
    /// UI 测试要的是稳定布局：流式回放会让主线程持续被唤醒，
    /// XCTest 的 launch 等不到 idle，会直接报 app is not running。
    func seedDemo() {
        guard conversation.nodes.isEmpty else { return }
        let user = ChatNode(parentID: nil, role: .user, text: DemoScript.gestureQuestion)
        var assistant = ChatNode(parentID: user.id, role: .assistant, text: DemoScript.gestureAnswer)
        assistant.thinking = DemoScript.gestureThinking
        assistant.thinkingSeconds = 12
        assistant.usage = Usage(inputTokens: 396, outputTokens: 1473)
        conversation.nodes = [user, assistant]
        conversation.activeLeafID = assistant.id
        conversation.updatedAt = Date()
        store.save(conversation)
    }

    /// 与线上完全相同的观察属性与收尾路径，只有文本来源换成本地剧本。
    /// 用于在没有 API Key 的模拟器里验证真实渲染，不是另做一套界面。
    ///
    /// `loops` 用于自动化截图：CI 上录屏进程初始化要二十多秒，
    /// 单次回放很容易整段落在捕获窗口之外，循环若干次后任意时刻截图都能抓到流式中段。
    func runDemo(loops: Int = 1, question: String? = nil) {
        guard !isStreaming else { return }

        task = Task { [weak self] in
            guard let self else { return }
            for round in 0..<max(1, loops) {
                await self.demoTurn(round: round, question: question)
                guard round + 1 < max(1, loops) else { return }
                // 每轮之间清回空态，让下一轮从「正在思考」重新开始
                try? await Task.sleep(for: .seconds(2))
                self.resetForDemo()
            }
        }
    }

    /// 单轮回放：每轮自建用户消息，节奏贴近真实网络，等待可被取消
    private func demoTurn(round: Int, question: String? = nil) async {
        let turns = DemoMode.light
            ? (think: DemoScript.gestureThinking, answer: DemoScript.gestureAnswer)
            : (think: DemoScript.thinking, answer: DemoScript.answer)
        let userText = question ?? (DemoMode.light ? DemoScript.gestureQuestion : DemoScript.question)

        let node = ChatNode(parentID: conversation.activeLeafID, role: .user, text: userText)
        conversation.nodes.append(node)
        conversation.activeLeafID = node.id
        conversation.updatedAt = Date()
        store.save(conversation)

        streamText = ""
        streamThinking = ""
        streamTraces = []
        streamCitations = []
        lastError = nil
        pendingStopReason = "end_turn"
        thinkingStartedAt = Date()
        isStreaming = true
        let turnID = UUID()
        streamingID = turnID
        lastStreamingID = turnID

        // 节奏贴近真实网络：首 token 有延迟、增量以「肉眼可辨」的速度到达。
        // 之前 15~20ms/块会把整个流式过程压进一个渲染帧，等于没验证流式路径。
        let t0 = Date()
        NSLog("[demo] round %d start", round)
        let thinkingChunks = DemoScript.chunks(turns.think, size: 3)
        let answerChunks = DemoScript.chunks(turns.answer, size: 2)
        try? await Task.sleep(for: .milliseconds(900))
        for chunk in thinkingChunks {
            if Task.isCancelled { return }
            streamThinking += chunk
            try? await Task.sleep(for: .milliseconds(35))
        }
        NSLog("[demo] thinking done at %.2fs", Date().timeIntervalSince(t0))
        try? await Task.sleep(for: .milliseconds(500))
        for chunk in answerChunks {
            if Task.isCancelled { return }
            streamText += chunk
            try? await Task.sleep(for: .milliseconds(22))
        }
        // 演示用用量：与参考截图同一组数字（输入 396、输出 1473），便于逐像素对照
        lastUsage = Usage(inputTokens: 396, outputTokens: 1473)
        finalize(leaf: node.id)
        NSLog("[demo] round %d finalized at %.2fs", round, Date().timeIntervalSince(t0))
    }

    /// 清掉演示轮次，回到空会话
    private func resetForDemo() {
        conversation.nodes.removeAll()
        conversation.activeLeafID = nil
        conversation.updatedAt = Date()
        store.save(conversation)
        streamText = ""
        streamThinking = ""
        streamTraces = []
        streamCitations = []
        streamingID = nil
        lastStreamingID = nil
        isStreaming = false
    }

    // MARK: - 流式处理

    private func runTurn(leaf: UUID) {
        let config = RequestConfig(
            model: settings.model,
            deepThinking: settings.deepThinking,
            effort: settings.effort.rawValue,
            webSearch: settings.webSearch
        )
        let body = RequestBuilder.body(path: conversation.path(to: leaf), config: config)
        let client = ChatStreamClient(
            baseURL: settings.resolvedBaseURL,
            apiKey: keyProvider(),
            relayToken: settings.relayToken
        )

        streamText = ""
        streamThinking = ""
        streamTraces = []
        streamCitations = []
        thinkingStartedAt = nil
        pendingStopReason = nil
        lastError = nil
        isStreaming = true
        let turnID = UUID()
        streamingID = turnID
        lastStreamingID = turnID

        task = Task { [weak self] in
            guard let self else { return }
            do {
                for try await event in client.stream(body: body) {
                    if Task.isCancelled { break }
                    self.apply(event)
                }
            } catch {
                self.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            self.finalize(leaf: leaf)
        }
    }

    private func apply(_ event: StreamEvent) {
        switch event {
        case .messageStart(let usage):
            if let usage { lastUsage = usage }

        case .thinkingDelta(let chunk):
            if thinkingStartedAt == nil { thinkingStartedAt = Date() }
            streamThinking += chunk

        case .textDelta(let chunk):
            streamText += chunk

        case .toolUse(let trace):
            streamTraces.append(trace)

        case .toolResult(let id, let hits, let errorCode):
            guard let index = streamTraces.firstIndex(where: { $0.id == id }) else { return }
            streamTraces[index].results = hits
            streamTraces[index].errorCode = errorCode

        case .citation(let citation):
            if !streamCitations.contains(where: { $0.url == citation.url }) {
                streamCitations.append(citation)
            }

        case .finished(let stopReason, let title, let usage):
            if let usage { lastUsage = usage }
            if let title, !title.isEmpty {
                conversation.title = title
                conversation.updatedAt = Date()
            }
            pendingStopReason = stopReason

        case .failure(let message):
            lastError = message

        case .blockStart, .blockStop, .signatureDelta, .messageStop:
            break
        }
    }

    private func finalize(leaf: UUID) {
        isStreaming = false

        let stopReason = pendingStopReason ?? (lastError == nil ? nil : "error")
        let hasContent = !streamText.isEmpty || !streamThinking.isEmpty || !streamTraces.isEmpty

        if hasContent {
            var node = ChatNode(parentID: leaf, role: .assistant, text: streamText)
            node.thinking = streamThinking
            node.traces = streamTraces
            node.citations = streamCitations
            node.usage = lastUsage
            node.stopReason = stopReason
            if let started = thinkingStartedAt {
                node.thinkingSeconds = Date().timeIntervalSince(started)
            }
            conversation.nodes.append(node)
            conversation.activeLeafID = node.id
            conversation.updatedAt = Date()
            store.save(conversation)
        } else if let error = lastError {
            // 完全没有内容时不留空节点，仅保留错误提示供重试
            conversation.updatedAt = Date()
            lastError = error
        }

        streamText = ""
        streamThinking = ""
        streamTraces = []
        streamCitations = []
        thinkingStartedAt = nil
        pendingStopReason = nil
        streamingID = nil
        task = nil
    }
}
