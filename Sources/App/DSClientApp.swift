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
        .overlay {
            if let model = app.usageSheet {
                UsagePanel(model: model) {
                    withAnimation(.snappy(duration: 0.28)) { app.usageSheet = nil }
                }
            }
        }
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
            // 静态种子：只铺内容、不做流式，供 UI 测试在稳定布局下检查手势
            if ProcessInfo.processInfo.environment["DS_DEMO_SEED"] == "1" {
                guard !app.demoStarted else { return }
                app.demoStarted = true
                if app.session == nil { app.newConversation() }
                app.session?.seedDemo()
                return
            }
            // 模拟器演示：环境变量驱动，跳过密钥要求，用本地剧本走一遍真实渲染
            if ProcessInfo.processInfo.environment["DS_DEMO"] == "1" {
                guard !app.demoStarted else { return }
                app.demoStarted = true
                if app.session == nil { app.newConversation() }
                // 必须等渲染器就绪再开始：模拟器上 WKWebView 冷启动实测要 5~21 秒，
                // 提前开始会让全部增量堆在队列里，就绪那一刻一次性补发，屏幕直接跳到终态。
                Task { @MainActor in
                    let deadline = Date().addingTimeInterval(90)
                    while !app.transcript.isReady, Date() < deadline {
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    // 回放延后：CI 的录屏与截图要等就绪才开始取样，
                    // 不延后的话整段回放会落在取样窗口之外，只剩终态
                    let delay = Double(ProcessInfo.processInfo.environment["DS_DEMO_DELAY"] ?? "") ?? 0
                    if delay > 0 {
                        try? await Task.sleep(for: .seconds(delay))
                    }
                    // 循环回放：CI 的录屏与截图窗口相对启动有二十秒级抖动，
                    // 单次回放会整段落在窗口之外，循环后任意时刻都能抓到流式中段
                    let loops = Int(ProcessInfo.processInfo.environment["DS_DEMO_LOOPS"] ?? "") ?? 4
                    app.session?.runDemo(loops: loops)
                    // 验证用：回放收尾后自动弹出用量面板，再按需收起，
                    // 让录屏与连续截图能覆盖出现与收起两段动画
                    if ProcessInfo.processInfo.environment["DS_DEMO_USAGE"] == "1" {
                        try? await Task.sleep(for: .seconds(13))
                        if let usage = app.session?.contextUsage {
                            withAnimation(.snappy(duration: 0.28)) {
                                app.usageSheet = UsageSheetModel(
                                    usage: usage,
                                    contextLimit: app.settings.contextTier.tokens
                                )
                            }
                        }
                        if ProcessInfo.processInfo.environment["DS_DEMO_USAGE_CLOSE"] == "1" {
                            try? await Task.sleep(for: .seconds(4))
                            withAnimation(.snappy(duration: 0.28)) { app.usageSheet = nil }
                        }
                    }
                }
                return
            }
            // 离线演示：发送走本地剧本，不需要密钥，也不要弹设置页
            // （否则 UI 测试的点击与输入会落到设置页上）
            if DemoMode.offline {
                if app.session == nil { app.newConversation() }
                return
            }
            // 首次启动没有密钥时直接进入设置，避免落在首页后发送才发现缺 Key
            if app.apiKey.isEmpty {
                app.showSettings = true
            }
        }
    }
}
