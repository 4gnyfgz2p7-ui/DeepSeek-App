// 正文渲染载体：内嵌 WKWebView + 与网页渲染器的桥
//
// 为什么不用原生渲染：官方 chat-demo 的渲染栈是 KaTeX + Prism + Mermaid，
// 这套组合在 SwiftUI 侧没有等价替代（MarkdownUI 不支持 LaTeX）。
// 这里直接把同一套渲染器打包进 App，公式、代码高亮、图表与网页端保持一致。
//
// 状态留在 JS 侧，Swift 只发增量：每来一个 token 都把整段历史过一遍桥会明显拖慢。

import SwiftUI
import WebKit

@MainActor
@Observable
final class TranscriptBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView

    /// 富文本复制：text 是纯文本兜底，html 存在时同时写入剪贴板
    var onCopy: ((String, String?) -> Void)?
    var onRegenerate: (() -> Void)?
    /// 点击「用量」按钮：带上消息 id，由原生侧决定弹出哪一轮的用量
    var onUsage: ((String) -> Void)?

    /// 网页视图是否已就绪。UI 靠它决定是否显示原生占位，
    /// 否则从启动到首次加载完成这段（实测约 2.5 秒）对话区是纯空白。
    private(set) var isReady = false
    private var queued: [String] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        configuration.userContentController = controller
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        controller.add(self, name: "ds")
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .interactive
        // 关掉「延迟触摸」：网页内的按钮（思考框、复制）立即响应，不必等滚动识别；
        // 同时避开 UIKit 在延迟派发路径上的手势识别器记账问题（合成快速触摸会触发越界崩溃）
        webView.scrollView.delaysContentTouches = false
        webView.allowsBackForwardNavigationGestures = false

        load()
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
            #if DEBUG
            print("[TranscriptBridge] 未找到 web/index.html，检查 Resources 是否以文件夹引用加入")
            #endif
            return
        }
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    // MARK: - 对外接口

    func reset(_ path: [ChatNode]) {
        let items: [[String: Any]] = path.map { node in
            var dict: [String: Any] = [
                "id": node.id.uuidString,
                "role": node.role.rawValue,
                "text": node.text,
                "streaming": false
            ]
            if !node.thinking.isEmpty { dict["thinking"] = node.thinking }
            if let seconds = node.thinkingSeconds { dict["seconds"] = seconds }
            return dict
        }
        guard let data = try? JSONSerialization.data(withJSONObject: items),
              let json = String(data: data, encoding: .utf8) else { return }
        run("DS.reset(\(json))")
    }

    func beginStreaming(id: String, thinking: Bool) {
        let payload: [String: Any] = [
            "id": id,
            "role": "assistant",
            "text": "",
            "streaming": true,
            "thinkingEnabled": thinking
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        run("DS.addMessage(\(json))")
    }

    func setText(id: String, text: String) {
        run("DS.setText(\(quote(id)), \(quote(text)))")
    }

    func setThinking(id: String, text: String) {
        run("DS.setThinking(\(quote(id)), \(quote(text)))")
    }

    func markDone(id: String, seconds: Double) {
        run("DS.markDone(\(quote(id)), \(seconds))")
    }

    /// 本轮没有任何产出就结束时，清掉占位消息，避免一直显示三个点
    func removeStreamingMessage(id: String) {
        run("DS.removeMessage(\(quote(id)))")
    }

    /// 仅用于验证与调试：把正文滚回顶部，便于确认思考框与首段内容的位置
    func scrollToTop() {
        run("window.scrollTo({ top: 0, behavior: 'auto' })")
    }

    // MARK: - 内部

    private func run(_ script: String) {
        guard isReady else {
            enqueue(script)
            return
        }
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// 未就绪时缓冲；同一条消息的 setText / setThinking 只保留最后一次。
    /// 否则渲染器加载慢的时候队列会堆到几百条，就绪瞬间连发，反而更卡。
    private func enqueue(_ script: String) {
        for prefix in ["DS.setText(", "DS.setThinking("] where script.hasPrefix(prefix) {
            if let index = queued.lastIndex(where: { $0.hasPrefix(prefix) && sameFirstArgument($0, script) }) {
                queued[index] = script
                return
            }
        }
        queued.append(script)
    }

    /// 粗略比较第一个实参（消息 id）是否相同，足够区分不同消息
    private func sameFirstArgument(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.prefix(80)
        let right = rhs.prefix(80)
        guard let leftID = left.split(separator: ",").first,
              let rightID = right.split(separator: ",").first
        else { return false }
        return leftID == rightID
    }

    /// 安全地把 Swift 字符串变成 JS 字符串字面量
    private func quote(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let array = String(data: data, encoding: .utf8),
              array.count >= 2 else { return "\"\"" }
        return String(array.dropFirst().dropLast())
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        NSLog("[bridge] ready at %.2f, flushing %d queued scripts", Date().timeIntervalSince1970, queued.count)
        let pending = queued
        queued.removeAll()
        for script in pending {
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "copy":
            if let text = body["text"] as? String, !text.isEmpty {
                onCopy?(text, body["html"] as? String)
            }
        case "regenerate":
            onRegenerate?()
        case "usage":
            if let id = body["id"] as? String {
                onUsage?(id)
            }
        default:
            break
        }
    }
}

struct TranscriptView: UIViewRepresentable {
    let bridge: TranscriptBridge

    func makeUIView(context: Context) -> WKWebView {
        bridge.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
