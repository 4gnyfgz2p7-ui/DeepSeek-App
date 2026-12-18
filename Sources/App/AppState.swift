import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    let store = ConversationStore()
    let settings = AppSettings()

    var apiKey: String = ""
    var session: ChatSession?
    var showSidebar = false
    var showSettings = false
    /// 用量面板：为 nil 时收起
    var usageSheet: UsageSheetModel?
    /// 演示回放只启动一次，避免 onAppear 重入时重复插入提问
    var demoStarted = false

    /// 整个 App 共用一块 WKWebView：切换会话时重置内容，避免每条消息一个 webview 把内存撑爆
    let transcript = TranscriptBridge()

    init() {
        apiKey = Keychain.read() ?? ""
        // 自动化场景需要一个干净的起点：清掉上一轮留下的会话，避免启动即带内容
        if ProcessInfo.processInfo.environment["DS_RESET_STATE"] == "1" {
            for conversation in store.conversations {
                store.delete(conversation.id)
            }
        }
        if let latest = store.conversations.first {
            session = makeSession(for: latest)
        }
    }

    func makeSession(for conversation: Conversation) -> ChatSession {
        ChatSession(
            conversation: conversation,
            store: store,
            settings: settings,
            keyProvider: { [weak self] in self?.apiKey ?? "" }
        )
    }

    func open(_ conversation: Conversation) {
        session = makeSession(for: conversation)
        showSidebar = false
    }

    func newConversation() {
        open(store.create())
    }

    func delete(_ conversation: Conversation) {
        let wasCurrent = session?.conversation.id == conversation.id
        store.delete(conversation.id)
        guard wasCurrent else { return }
        if let next = store.conversations.first {
            open(next)
        } else {
            newConversation()
        }
    }

    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmed
        if trimmed.isEmpty {
            Keychain.delete()
        } else {
            Keychain.save(trimmed)
        }
    }
}
