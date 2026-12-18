// 长按语音的辉光
//
// 形状与色阶都不是设计出来的，而是从官方录屏逐帧实测出来的（见 Docs/glow-data.json）：
// · 整片连续场，铺满到底边与左右两侧，顶部是一道随机游走的穹顶边界；
// · 竖向衰减按实测拟合，内部只有低对比的弧线；
// · 不跟随手指：亮度重心自行缓慢漂移，手指只决定是否进入取消态；
// · 取消态换用官方红态帧实测的另一张网格，形状比蓝态更矮。
//
// 渲染方式：辉光本身是平滑场，用 96×93 逐像素算好再由 SwiftUI 插值放大，
// 每帧约 9 千像素、每像素三次 fbm，足够跑满 60fps，也不需要 Metal。

import CoreGraphics
import Foundation
import simd

final class VoiceGlowRenderer {
    private let width = 96
    private let height = 93
    private var pixels: [UInt8]
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    init() {
        pixels = [UInt8](repeating: 0, count: width * height * 4)
    }

    func image(time: Double, level: Double, cancel: Double, active: Double) -> CGImage? {
        let blue = VoiceGlowData.blue
        let red = VoiceGlowData.red
        let blueLUT = VoiceGlowData.blueLUT
        let redLUT = VoiceGlowData.redLUT
        let aspect = Double(width) / Double(height)
        let drift = 0.05 * sin(time * 0.23) + 0.025 * sin(time * 0.61 + 1.7)
        let lift = 0.02 * sin(time * 0.35) + 0.012 * sin(time * 0.83 + 0.6)
        let gain = (0.95 + 0.10 * level) * active

        var index = 0
        for y in 0..<height {
            let uvY = 1 - (Double(y) + 0.5) / Double(height)
            let py = uvY - 0.5
            for x in 0..<width {
                let uvX = (Double(x) + 0.5) / Double(width)
                let px = (uvX - 0.5) * aspect

                // 域扭曲：让边界与内部弧线变成随机起伏的波
                let wx = Self.fbm(px * 1.15, py * 1.15 + time * 0.16) - 0.5
                let wy = Self.fbm(px * 1.15 + 3.7, py * 1.15 - time * 0.14) - 0.5
                let ux = Self.clamp01(uvX + wx * 0.085 + drift)
                let uy = Self.clamp01(uvY + wy * 0.15 + lift)

                var field = Self.grid(blue, ux, uy) * (1 - cancel) + Self.grid(red, ux, uy) * cancel
                field *= 1 + (Self.fbm(px * 2.1, py * 2.1 - time * 0.28) - 0.5) * 0.10
                field = Self.clamp01(field * gain)

                let blue8 = Self.ramp(blueLUT, field)
                let red8 = Self.ramp(redLUT, field)
                let r = blue8.x * (1 - cancel) + red8.x * cancel
                let g = blue8.y * (1 - cancel) + red8.y * cancel
                let b = blue8.z * (1 - cancel) + red8.z * cancel

                // 场强为 0 处透明：辉光上方的聊天内容要能透出来
                let alpha = min(1, field * 4)
                pixels[index] = UInt8(min(255, r * alpha))
                pixels[index + 1] = UInt8(min(255, g * alpha))
                pixels[index + 2] = UInt8(min(255, b * alpha))
                pixels[index + 3] = UInt8(alpha * 255)
                index += 4
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    // MARK: - 噪声与查表

    @inline(__always)
    private static func clamp01(_ value: Double) -> Double {
        value < 0 ? 0 : (value > 1 ? 1 : value)
    }

    @inline(__always)
    private static func hash(_ x: Double, _ y: Double) -> Double {
        let value = sin(x * 127.1 + y * 311.7) * 43758.5453
        return value - floor(value)
    }

    @inline(__always)
    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = floor(x), iy = floor(y)
        let fx = x - ix, fy = y - iy
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash(ix, iy), b = hash(ix + 1, iy)
        let c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        let top = a + (b - a) * ux
        let bottom = c + (d - c) * ux
        return top + (bottom - top) * uy
    }

    @inline(__always)
    private static func fbm(_ x: Double, _ y: Double) -> Double {
        var amplitude = 0.5
        var sum = 0.0
        var px = x, py = y
        for _ in 0..<4 {
            sum += amplitude * noise(px, py)
            px = px * 2.03 + 13.7
            py = py * 2.03 + 7.9
            amplitude *= 0.5
        }
        return sum
    }

    /// 实测网格的双线性取值：行 0 是画布底部
    @inline(__always)
    private static func grid(_ values: [Float], _ u: Double, _ v: Double) -> Double {
        let nx = VoiceGlowData.nx, ny = VoiceGlowData.ny
        let fx = clamp01(u) * Double(nx - 1)
        let fy = clamp01(v) * Double(ny - 1)
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(x0 + 1, nx - 1), y1 = min(y0 + 1, ny - 1)
        let tx = fx - Double(x0), ty = fy - Double(y0)
        let a = Double(values[y0 * nx + x0]), b = Double(values[y0 * nx + x1])
        let c = Double(values[y1 * nx + x0]), d = Double(values[y1 * nx + x1])
        let top = a + (b - a) * tx
        let bottom = c + (d - c) * tx
        return top + (bottom - top) * ty
    }

    /// 实测色阶的分段线性取值，返回 0...255
    @inline(__always)
    private static func ramp(_ lut: [SIMD3<Float>], _ field: Double) -> SIMD3<Double> {
        let x = clamp01(field) * 7
        let i = min(Int(x), 6)
        let t = x - Double(i)
        let a = lut[i], b = lut[i + 1]
        return SIMD3<Double>(
            Double(a.x) + (Double(b.x) - Double(a.x)) * t,
            Double(a.y) + (Double(b.y) - Double(a.y)) * t,
            Double(a.z) + (Double(b.z) - Double(a.z)) * t
        )
    }
}
