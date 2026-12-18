#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 Sources/Features/Chat/VoiceGlowData.swift。

数据来自官方录屏实测（Docs/glow-data.json）：
- grid / gridRed：17×17 归一亮度网格，行 0 为画布底部；
- blueLut / redLut：8 档实测颜色（0...255）。

App 背景是纯黑，官方录屏的背景是 rgb(27,27,27)，所以色阶整体减去这一层，
并逐通道保证单调（峰值采样有噪声，避免色阶回落）。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "Docs" / "glow-data.json"
OUT = ROOT / "Sources" / "Features" / "Chat" / "VoiceGlowData.swift"
BG = 27


def fix(lut):
    out = [[max(0, v - BG) for v in stop] for stop in lut]
    for channel in range(3):
        for i in range(1, len(out)):
            if out[i][channel] < out[i - 1][channel]:
                out[i][channel] = out[i - 1][channel]
    return out


def fmt_grid(values, nx, ny):
    rows = []
    for j in range(ny):
        row = values[j * nx:(j + 1) * nx]
        rows.append("        " + ", ".join(f"{v:.4f}" for v in row))
    return ",\n".join(rows)


def fmt_lut(lut):
    return ",\n".join("        SIMD3<Float>(%d, %d, %d)" % tuple(stop) for stop in lut)


def main():
    data = json.loads(DATA.read_text(encoding="utf-8"))
    nx, ny = data["nx"], data["ny"]
    blue = fix(data["blueLut"])
    red = fix(data["redLut"])

    swift = f"""// 自动生成，请勿手改：tools/gen_glow_data.py
// 数据来源：官方录屏实测（Docs/glow-data.json），形状为 {nx}×{ny} 归一亮度网格，
// 色阶为 8 档实测颜色。App 背景为纯黑，色阶已减去官方背景 rgb(27,27,27)。

import simd

enum VoiceGlowData {{
    static let nx = {nx}
    static let ny = {ny}

    /// 蓝态形状：行 0 为画布底部
    static let blue: [Float] = [
{fmt_grid(data['grid'], nx, ny)}
    ]

    /// 取消态形状：官方红态帧实测，边界比蓝态更低
    static let red: [Float] = [
{fmt_grid(data['gridRed'], nx, ny)}
    ]

    /// 蓝态色阶（0...255），下标对应 field 0...1 的 8 档
    static let blueLUT: [SIMD3<Float>] = [
{fmt_lut(blue)}
    ]

    static let redLUT: [SIMD3<Float>] = [
{fmt_lut(red)}
    ]
}}
"""
    OUT.write_text(swift, encoding="utf-8")
    print("写入", OUT)


if __name__ == "__main__":
    main()
