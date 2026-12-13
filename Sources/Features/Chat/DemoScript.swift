import Foundation

/// 演示与自动化开关。
/// - offline：发送时不请求网络，直接播本地剧本（供 UI 测试在没有 Key 的环境里走真实链路）
/// - light：剧本用不含公式与代码围栏的轻量版本，避免模拟器里渲染耗时过长
enum DemoMode {
    static var offline: Bool { ProcessInfo.processInfo.environment["DS_DEMO_OFFLINE"] == "1" }
    static var light: Bool { ProcessInfo.processInfo.environment["DS_DEMO_LIGHT"] == "1" }
}

/// 模拟器演示剧本：只提供文本，渲染、思考框计时与收尾都走线上同一套代码。
enum DemoScript {
    static let question = "解方程 x² − 3x + 2 = 0，并说明判别式在这里起什么作用"

    static let thinking = """
    要求解的是一元二次方程，先用判别式判断根的情况。
    a = 1，b = −3，c = 2，代入 Δ = b² − 4ac 得 Δ = 9 − 8 = 1。
    Δ > 0，所以有两个不相等的实根，可以直接用求根公式。
    根为 (3 ± 1) / 2，也就是 x = 2 与 x = 1。
    判别式在这里起的作用是先筛掉无实根和重根的情况，避免白算求根公式。
    """

    static let answer = #"""
    这题用判别式最快：先看 Δ 的符号，再决定要不要展开求根公式。

    ## 判别式

    $$\Delta = b^2 - 4ac = (-3)^2 - 4 \cdot 1 \cdot 2 = 1$$

    $\Delta > 0$，说明有两个不相等的实根，直接代入求根公式：

    $$x = \frac{-b \pm \sqrt{\Delta}}{2a} = \frac{3 \pm 1}{2}$$

    ## 结果

    | 根 | 取值 | 验算 $x^2 - 3x + 2$ |
    |---|---|---|
    | $x_1$ | $2$ | $4 - 6 + 2 = 0$ |
    | $x_2$ | $1$ | $1 - 3 + 2 = 0$ |

    判别式的意义在于**先判后算**：

    - $\Delta > 0$：两个不等实根，放心用公式
    - $\Delta = 0$：重根，公式退化成 $-b / 2a$
    - $\Delta < 0$：无实根，无需继续

    需要通用验根的话，`numpy` 一行就够：

    ```python
    import numpy as np
    print(np.roots([1, -3, 2]))   # [2. 1.]
    ```
    """#

    static var thinkingChunks: [String] { chunks(thinking, size: 3) }
    static var answerChunks: [String] { chunks(answer, size: 2) }

    // MARK: - 手势测试用的轻量种子

    /// UI 测试只需要「有内容、布局稳定」，不需要公式与代码高亮。
    /// 这一段刻意避开 $…$ 与代码围栏：KaTeX 与 Prism 在模拟器里会把渲染时间拉到秒级，
    /// 而 XCTest 等待 App 进入静止状态有上限（实测约 24 秒），重渲染会直接超时。
    static let gestureQuestion = "这张表里的判别式结论怎么读？"

    static let gestureThinking = """
    先看表格三行分别对应 Δ 的三种情况。
    再看结论列，最后一列是验算，和前两列要能对上。
    """

    static let gestureAnswer = #"""
    表格按判别式的符号分了三种情况，从左到右依次是条件、结论与验算。

    | 条件 | 结论 | 验算 |
    |---|---|---|
    | 大于零 | 两个不等实根 | 结果不相等 |
    | 等于零 | 重根 | 两行合并 |
    | 小于零 | 无实根 | 不用继续 |

    读这张表的关键是**先判后算**：

    - 先把系数代入判别式
    - 再按符号选分支
    - 最后才展开求根公式

    表格本身可以横向滑动，窄屏下不会挤压文字。
    """#

    static func chunks(_ text: String, size: Int) -> [String] {
        guard size > 0 else { return [text] }
        var result: [String] = []
        var buffer = ""
        for character in text {
            buffer.append(character)
            if buffer.count >= size {
                result.append(buffer)
                buffer = ""
            }
        }
        if !buffer.isEmpty { result.append(buffer) }
        return result
    }
}
