import XCTest

/// 手势巡检：在真实模拟器上用真实触摸输入走一遍点击、滑动、长按、横向拖拽与键盘。
///
/// 只做「执行 + 留证」，不做脆弱的断言：Web 内容的可访问性树在不同系统版本上不稳定，
/// 因此元素找不到时回退到坐标操作，并把每一处异常记进 issues，最后统一报告。
/// 截图通过 XCTAttachment 带出，CI 侧用 xcresulttool 导出成 png。
final class GestureTourTests: XCTestCase {

    private var app: XCUIApplication!
    private var issues: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchEnvironment["DS_DEMO"] = "1"
        app.launchEnvironment["DS_DEMO_LOOPS"] = "1"
        app.launch()
    }

    func testGestureTour() throws {
        guard waitForThinkingHeader() else {
            shot("00-no-content")
            XCTFail("渲染器始终未就绪：" + issues.joined(separator: " / "))
            return
        }
        pause(2.5)
        shot("01-final-at-bottom")

        // 1. 纵向滑动到顶部：顶部内容是否被顶栏裁切、顶部渐隐是否出现
        app.swipeDown()
        app.swipeDown()
        pause(1.0)
        shot("02-scrolled-to-top")

        // 2. 点击思考框标题：展开 → 再点：收起（验证点击与高度过渡）
        let header = element(label: "思考过程")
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

        // 5. 滑到底部：回底按钮应先出现再消失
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

        // 9. 键盘：点输入框弹起，上滑收起（keyboardDismissMode = .interactive）
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            pause(1.4)
            shot("11-keyboard-up")
            app.swipeUp()
            pause(1.0)
            shot("12-keyboard-dismissed")
        } else {
            issues.append("输入框在可访问性树中找不到")
        }

        // 10. 侧栏：汉堡打开，点遮罩关闭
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
        // 渲染器在模拟器冷启动可能要二十秒，回放还要十秒，给足余量
        let header = element(label: "思考过程")
        let ready = header.waitForExistence(timeout: timeout)
        if !ready {
            issues.append("等待 \(Int(timeout))s 仍未见思考框标题")
        }
        return ready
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
