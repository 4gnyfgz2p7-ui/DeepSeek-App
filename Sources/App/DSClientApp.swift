import Foundation
import SwiftUI

@main
struct DSClientApp: App {
    @State private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app

        ZStack(alignment: .leading) {
            Group {
                if let session = app.session {
                    ChatScreen(session: session)
                } else {
                    Color(Theme.background)
                }
            }

            if app.showSidebar {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { app.showSidebar = false }

                SidebarView()
                    .frame(width: 312)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy(duration: 0.22), value: app.showSidebar)
        .sheet(isPresented: $app.showSettings) {
            SettingsView()
        }
        .onAppear {
            NSLog(
                "[app] boot build=%@ demo=%@ top=%@",
                Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
                ProcessInfo.processInfo.environment["DS_DEMO"] ?? "-",
                ProcessInfo.processInfo.environment["DS_DEMO_TOP"] ?? "-"
            )
            // 模拟器演示：环境变量驱动，跳过密钥要求，用本地剧本走一遍真实渲染
            if ProcessInfo.processInfo.environment["DS_DEMO"] == "1" {
                guard !app.demoStarted else { return }
                app.demoStarted = true
                if app.session == nil { app.newConversation() }
                // 必须等渲染器就绪再开始：模拟器上 WKWebView 冷启动实测要 20 秒以上，
                // 提前开始会让全部增量堆在队列里，就绪那一刻一次性补发，屏幕直接跳到终态。
                Task { @MainActor in
                    let deadline = Date().addingTimeInterval(90)
                    while !app.transcript.isReady, Date() < deadline {
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    app.session?.runDemo()
                    // 验证用开关：DS_DEMO_TOP=1 时等回放收尾后把正文滚回顶部，
                    // 用来确认已收起的思考框与首段内容确实渲染在列表顶部
                    if ProcessInfo.processInfo.environment["DS_DEMO_TOP"] == "1" {
                        try? await Task.sleep(for: .seconds(12))
                        app.transcript.scrollToTop()
                    }
                }
                return
            }
            // 首次启动没有密钥时直接进入设置，避免落在首页后发送才发现缺 Key
            if app.apiKey.isEmpty {
                app.showSettings = true
            }
        }
    }
}
