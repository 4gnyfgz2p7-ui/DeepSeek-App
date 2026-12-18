// 类型桩：只保留 chat/types.ts 需要的 ApiErrorKind。
// 官方 services/api/client.ts 会带上整套请求实现，这里不发起任何网络请求，
// 因此只保留类型定义，运行时零体积。

export type ApiErrorKind =
  /** 非 2xx 响应 */
  | 'http'
  /** 流中返回的错误帧（如等待生成超时），随后连接关闭 */
  | 'stream'
  /** 请求没有到达服务端（断网、跨域被拦截等） */
  | 'network'
  /** 流在 message_stop 之前结束 */
  | 'interrupted'
  /** 响应不符合协议（如非 SSE 响应） */
  | 'protocol'
