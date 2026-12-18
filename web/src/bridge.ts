// 与原生壳通信：网页只发事件，不直接碰剪贴板或网络。

export function post(payload: Record<string, unknown>) {
  const handler = (window as any).webkit?.messageHandlers?.ds
  if (handler) handler.postMessage(payload)
}
