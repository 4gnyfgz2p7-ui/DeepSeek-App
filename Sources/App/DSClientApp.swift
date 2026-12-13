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
                app.session?.runDemo()
                // 验证用开关：DS_DEMO_TOP=1 时在收尾后把正文滚回顶部，
                // 用来确认已收起的思考框与首段内容确实渲染在列表顶部
                if ProcessInfo.processInfo.environment["DS_DEMO_TOP"] == "1" {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(11))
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
