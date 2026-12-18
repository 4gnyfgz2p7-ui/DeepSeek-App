import XCTest

/// 手势巡检：在真实模拟器上用真实触摸输入走一遍点击、滑动、长按、横向拖拽与键盘。
///
/// 拆成两个用例是为了定位问题：
/// - testLaunchOnly 不跑回放，只验证 App 在测试宿主下能否稳定运行；
/// - testGestureTour 跑回放（渲染器就有内容）后逐项执行手势并留证。
/// 截图通过 XCTAttachment 带出，CI 侧用 xcresulttool 导出成 png。
final class GestureTourTests: XCTestCase {

    private var app: XCUIApplication!
    private var issues: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    /// 纯启动：不注入回放，排除渲染负载的影响
    func testLaunchOnly() throws {
        app.launchEnvironment["DS_DEMO"] = "0"
        app.launch()
        pause(6)
        shot("launch-01-after-6s")
        if app.state != .runningForeground {
            issues.append("启动后 6 秒 App 不处于前台，state=\(app.state.rawValue)")
        }
        pause(8)
        shot("launch-02-after-14s")
        if !issues.isEmpty {
            XCTFail(issues.joined(separator: " / "))
        }
    }

    func testGestureTour() throws {
        // 关键：以空态启动（这一路径已验证能过 XCTest 的启动空闲检查），
        // 内容由测试自己打字发送触发，回放在测试运行期发生，不再与启动窗口抢时间。
        app.launchEnvironment["DS_DEMO_OFFLINE"] = "1"
        app.launchEnvironment["DS_DEMO_LIGHT"] = "1"
        app.launchEnvironment["DS_RESET_STATE"] = "1"
        app.launch()

        // 0. 输入并发送（本身就是一次点击 + 键盘 + 按钮验证）
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 90) else {
            shot("00-no-field")
            XCTFail("输入框未出现")
            return
        }
        field.tap()
        pause(1.2)
        shot("00a-keyboard-up")
        // 用 ASCII 键入：中文走输入法候选，模拟器里 typeText 可能不落字
        field.typeText("gesture test")
        pause(0.8)
        shot("00b-typed")

        let send = app.buttons.matching(identifier: "composer.send").firstMatch
        var tapped = false
        for _ in 0..<12 {
            if send.exists && send.isHittable {
                send.tap()
                tapped = true
                break
            }
            pause(0.5)
        }
        if !tapped {
            issues.append("发送按钮不可点（输入可能没进输入框）")
            shot("00b2-no-send-button")
            // 键盘弹起时输入区上移，发送钮大约在屏幕 58% 高度、右侧 90% 处
            center(dx: 0.9, dy: 0.58).tap()
        }
        pause(2.0)
        shot("00c-sent")

        // 发送后键盘通常仍在：下滑让交互式收起生效，后续手势在完整视口下进行
        if app.keyboards.firstMatch.exists {
            app.swipeDown()
            pause(1.0)
            shot("00e-after-keyboard-dismiss")
        }

        guard waitForThinkingHeader(timeout: 90) else {
            shot("00d-no-content")
            XCTFail("发送后未出现思考框：" + issues.joined(separator: " / "))
            return
        }
        pause(8)
        shot("01-final-at-bottom")

        // 1. 纵向滑动到顶部：顶部内容是否被顶栏裁切、顶部渐隐是否出现
        app.swipeDown()
        app.swipeDown()
        pause(1.0)
        shot("02-scrolled-to-top")

        // 2. 点击思考框标题：展开 → 再点：收起（验证点击与高度过渡）
        let header = thinkingTitle()
        if header.exists && header.isHittable {
            header.tap()
            pause(1.2)
            shot("03-thinking-expanded")
            header.tap()
            pause(1.2)
            shot("04-thinking-collapsed")
        } else {
            issues.append("思考框标题在可访问性树中不可点，改用坐标")
            center(dx: 0.12, dy: 0.30).tap()
            pause(1.2)
            shot("03-thinking-expanded-coord")
            center(dx: 0.12, dy: 0.30).tap()
            pause(1.2)
            shot("04-thinking-collapsed-coord")
        }

        // 3. 长按正文：应出现文字选择与系统菜单
        center(dx: 0.5, dy: 0.45).press(forDuration: 1.3)
        pause(1.2)
        shot("05-long-press")
        center(dx: 0.5, dy: 0.20).tap()
        pause(0.6)

        // 4. 横向拖拽（表格与公式是横向可滚容器）
        center(dx: 0.78, dy: 0.42).press(forDuration: 0.05, thenDragTo: center(dx: 0.22, dy: 0.42))
        pause(1.0)
        shot("06-horizontal-drag")

        // 5. 滑到底部
        app.swipeUp()
        app.swipeUp()
        pause(1.2)
        shot("07-back-at-bottom")

        // 6. 点击消息「复制」
        let copy = element(label: "复制")
        if copy.exists && copy.isHittable {
            copy.tap()
            pause(0.8)
            shot("08-copy-tapped")
        } else {
            issues.append("消息复制按钮不可点")
        }

        // 7. 点击「深度思考」胶囊
        let chip = app.buttons["深度思考"]
        if chip.waitForExistence(timeout: 5) {
            chip.tap()
            pause(0.8)
            shot("09-chip-toggled")
            chip.tap()
            pause(0.6)
        } else {
            issues.append("深度思考胶囊在可访问性树中找不到")
        }

        // 8. 点击输入区「＋」：应弹出提示条而不是无反应
        let composerPlus = app.buttons.matching(identifier: "composer.plus").firstMatch
        if composerPlus.exists {
            composerPlus.tap()
            pause(0.8)
            shot("10-composer-plus-hint")
        } else {
            issues.append("输入区＋按钮找不到")
        }

        // 9. 键盘：再点输入框弹起，下滑交互式收起（keyboardDismissMode = .interactive）
        field.tap()
        pause(1.4)
        shot("11-keyboard-up")
        if app.keyboards.firstMatch.exists {
            app.swipeDown()
            pause(1.0)
            shot("12-keyboard-dismissed")
            if app.keyboards.firstMatch.exists {
                issues.append("下滑后键盘仍未收起（交互式收起未生效）")
            }
        } else {
            issues.append("点输入框后键盘未弹起")
        }

        // 10. 长按语音钮：按住 1.4 秒（进入录音态），松手后辉光淡出
        let mic = app.descendants(matching: .any)
            .matching(identifier: "composer.mic").firstMatch
        if mic.exists && mic.isHittable {
            mic.press(forDuration: 1.4)
            pause(0.35)
            shot("15-voice-after-hold")
            pause(0.8)
            shot("16-voice-faded-out")
        } else {
            issues.append("语音钮找不到或不可点")
        }

        // 11. 侧栏：汉堡打开，点遮罩关闭
        let menu = app.buttons.matching(identifier: "line.3.horizontal").firstMatch
        if menu.exists {
            menu.tap()
            pause(0.9)
            shot("13-sidebar-open")
            center(dx: 0.9, dy: 0.5).tap()
            pause(0.8)
            shot("14-sidebar-closed")
        } else {
            issues.append("顶栏菜单按钮找不到")
        }

        if !issues.isEmpty {
            XCTFail("手势巡检发现问题：" + issues.joined(separator: " / "))
        }
    }

    // MARK: - 工具

    private func waitForThinkingHeader(timeout: TimeInterval = 180) -> Bool {
        let header = thinkingTitle()
        let ready = header.waitForExistence(timeout: timeout)
        if !ready {
            issues.append("等待 \(Int(timeout))s 仍未见思考框标题")
        }
        return ready
    }

    /// 思考区标题：官方组件不带无障碍标签，按文案定位。
    /// 必须用「已思考 / 正在思考」开头，否则会先命中输入区的「深度思考」胶囊。
    private func thinkingTitle() -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
                "已思考", "正在思考"
            ))
            .firstMatch
    }

    private func element(label: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label))
            .firstMatch
    }

    private func center(dx: CGFloat, dy: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy))
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
