import Foundation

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
