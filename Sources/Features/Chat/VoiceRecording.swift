// 长按语音：手势、状态与覆盖层
//
// 官方实测（Docs/UI-notes.md 2026-12-18 段）：
// · 按住后输入区整片换成辉光，输入卡隐藏；
// · 文案「松手发送，上滑取消」中心在 0.806H，取消态变「松手取消」；
// · 波形 44 条，中心在 0.878H，只有中间 2~3 条明显抬高；
// · 辉光不跟随手指，手指只决定是否进入取消区。

import SwiftUI

@MainActor
@Observable
final class VoiceSession {
    /// 上滑超过这个距离进入取消区
    static let cancelThreshold: CGFloat = 72

    var isRecording = false
    var willCancel = false
    /// 覆盖层是否还在（淡出期间仍为真）
    var isVisible = false
    /// 辉光强度：0 淡出，1 完全显示
    var active = 0.0
    /// 当前音量，0...1
    var level = 0.0

    private var task: Task<Void, Never>?

    func begin() {
        guard !isRecording else { return }
        isRecording = true
        isVisible = true
        willCancel = false
        task?.cancel()
        task = Task { @MainActor [weak self] in
            let start = Date()
            while !Task.isCancelled {
                guard let self else { return }
                let t = Date().timeIntervalSince(start)
                active = min(1, active + 0.09)
                // 音量先用模拟包络；接上麦克风电平后这里换成真实读数
                let value = 0.5 + 0.30 * sin(t * 2.1) + 0.18 * sin(t * 3.7 + 1.1) + 0.08 * sin(t * 6.3 + 0.4)
                level = min(1, max(0.06, value))
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func update(translation: CGSize) {
        guard isRecording else { return }
        willCancel = translation.height < -Self.cancelThreshold
    }

    func end(cancelled: Bool) {
        guard isRecording else { return }
        isRecording = false
        task?.cancel()
        task = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            while active > 0.02 {
                active = max(0, active - 0.12)
                try? await Task.sleep(for: .milliseconds(16))
            }
            active = 0
            level = 0
            willCancel = false
            isVisible = false
        }
    }
}

/// 覆盖层：辉光 + 文案 + 波形，铺在屏幕底部 45%
struct VoiceOverlay: View {
    var voice: VoiceSession

    var body: some View {
        GeometryReader { geo in
            // 官方参考机型宽 440pt，其余尺寸按宽度等比换算
            let k = geo.size.width / 440
            ZStack(alignment: .topLeading) {
                VoiceGlowView(level: voice.level, cancel: voice.willCancel ? 1 : 0, active: voice.active)
                    .frame(width: geo.size.width, height: geo.size.height * 0.45)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.775)

                Text(voice.willCancel ? "松手取消" : "松手发送，上滑取消")
                    .font(.system(size: 13.7 * k))
                    .foregroundStyle(voice.willCancel ? VoicePalette.cancelText : VoicePalette.hintText)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.806)

                VoiceWaveform(level: voice.level, cancel: voice.willCancel ? 1 : 0, scale: k)
                    .frame(width: 248 * k, height: 24 * k)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.878)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

enum VoicePalette {
    static let hintText = Color(red: 222 / 255, green: 238 / 255, blue: 1)
    static let cancelText = Color(red: 217 / 255, green: 103 / 255, blue: 103 / 255)
    static let wave = Color(red: 226 / 255, green: 238 / 255, blue: 1)
    static let waveCancel = Color(red: 1, green: 138 / 255, blue: 138 / 255)
}

struct VoiceGlowView: View {
    var level: Double
    var cancel: Double
    var active: Double

    @State private var renderer = VoiceGlowRenderer()

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            if let image = renderer.image(time: time, level: level, cancel: cancel, active: active) {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable()
                    .interpolation(.high)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// 波形：44 条竖线，底高 6pt，只有中间 2~3 条明显抬高，两端透明度衰减
struct VoiceWaveform: View {
    var level: Double
    var cancel: Double
    var scale: Double

    private let bars = 44

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let gap = size.width / CGFloat(bars)
                let barWidth = 2.4 * scale
                let color = cancel > 0.5 ? VoicePalette.waveCancel : VoicePalette.wave
                for index in 0..<bars {
                    let u = Double(index) / Double(bars - 1)
                    let peak = exp(-pow((u - 0.5) / 0.08, 2))
                    let wide = exp(-pow((u - 0.5) / 0.35, 2))
                    // 相邻条一起动，不逐条抖
                    let wobble = 0.78 + 0.22 * sin(time * 4.2 + Double(index) * 0.35)
                    let height = (6 + (12.6 * peak + 2.4 * wide) * level * wobble) * scale
                    let opacity = 0.45 + 0.50 * wide
                    let rect = CGRect(
                        x: CGFloat(index) * gap + gap / 2 - barWidth / 2,
                        y: size.height / 2 - height / 2,
                        width: barWidth,
                        height: height
                    )
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(color.opacity(opacity))
                    )
                }
            }
        }
    }
}

/// 语音钮：按住开始录音，上滑进入取消区，松手结束
struct MicButton: View {
    var voice: VoiceSession
    /// 开始录音前先收起键盘：辉光要盖住屏幕底部 45%，键盘不能留在里面
    var onBegin: () -> Void
    var onFinish: (Bool) -> Void

    @State private var pressTask: Task<Void, Never>?

    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Theme.accent))
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if voice.isRecording {
                            voice.update(translation: value.translation)
                        } else if pressTask == nil {
                            // 按住 0.22 秒才进入录音，避免误触
                            pressTask = Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(220))
                                guard !Task.isCancelled else { return }
                                onBegin()
                                voice.begin()
                            }
                        }
                    }
                    .onEnded { value in
                        pressTask?.cancel()
                        pressTask = nil
                        guard voice.isRecording else { return }
                        let cancelled = value.translation.height < -VoiceSession.cancelThreshold
                        voice.end(cancelled: cancelled)
                        onFinish(cancelled)
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("按住说话")
            .accessibilityIdentifier("composer.mic")
    }
}
