// 内嵌渲染器的页面与原生桥
//
// 渲染层直接使用官方 chat-demo 的组件（React）：思考区、正文、代码块、公式、图表、
// 图标与主题变量都来自官方代码，这里只负责三件事：
// 1. 把原生侧发来的消息状态接到官方组件上（增量、收尾、清场）；
// 2. 维持「贴底滚动 / 回到底部 / 顶部渐隐」这几个壳层交互；
// 3. 暴露 DS.* 供原生侧调用。

import { createRoot } from 'react-dom/client'
import { useMemo, useSyncExternalStore } from 'react'
import { ScrollToBottomContext } from './official/components/messages/scrollContext.js'
import { useSettings } from './official/services/settings.js'
import { setupTheme } from './official/app/theme.js'
import type { AssistantMessage as AssistantMessageType } from './official/services/chat/types.js'
import { AssistantMessage } from './custom/AssistantMessage.js'
import { UserBubble } from './custom/UserBubble.js'
import './official/app/theme.css'
import './official/app/global.css'
import './style.css'

type Msg = {
  id: string
  role: 'user' | 'assistant'
  text: string
  thinking?: string
  seconds?: number | null
  streaming?: boolean
  /** 本轮请求是否开启深度思考；决定等待期是否显示「正在思考」 */
  thinkingEnabled?: boolean
  createdAt: number
  thinkingStartedAt?: number
}

// ---------- 状态 ----------

let messages: Msg[] = []
const listeners = new Set<() => void>()
const notify = () => {
  for (const listener of listeners) listener()
}
const setMessages = (next: Msg[]) => {
  messages = next
  notify()
}
const find = (id: string) => messages.find((message) => message.id === id)
const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => listeners.delete(listener)
}
const getSnapshot = () => messages

const normalize = (raw: Partial<Msg> & { id: string; role: Msg['role'] }): Msg => ({
  createdAt: Date.now(),
  text: '',
  ...raw,
})

// 增量按 60ms 合并：原生侧每个 token 都会推送，逐条 setState 会让 React 反复重排整条消息。
const pending = new Map<string, Partial<Msg>>()
let flushTimer = 0
const flush = () => {
  flushTimer = 0
  if (pending.size === 0) return
  const next = messages.slice()
  for (const [id, patch] of pending) {
    const index = next.findIndex((message) => message.id === id)
    if (index >= 0) next[index] = { ...next[index], ...patch }
  }
  pending.clear()
  setMessages(next)
}
const schedule = () => {
  if (flushTimer) return
  flushTimer = window.setTimeout(flush, 60)
}
const patch = (id: string, value: Partial<Msg>) => {
  pending.set(id, { ...pending.get(id), ...value })
  schedule()
}

// 增量可能早于 addMessage 到达：就地补建，随后的 reset 会整体覆盖。
const ensure = (id: string): Msg => {
  const existing = find(id)
  if (existing) return existing
  const created = normalize({ id, role: 'assistant', text: '', streaming: true })
  setMessages([...messages, created])
  return created
}

const toAssistant = (message: Msg): AssistantMessageType => {
  const blocks: AssistantMessageType['blocks'] = []
  if (message.thinking) {
    blocks.push(
      message.streaming
        ? { type: 'thinking', thinking: message.thinking, startedAt: message.thinkingStartedAt }
        : {
            type: 'thinking',
            thinking: message.thinking,
            elapsedSeconds: Math.max(1, Math.round(message.seconds ?? 1)),
          }
    )
  }
  if (message.text) blocks.push({ type: 'text', text: message.text })
  return {
    id: message.id,
    role: 'assistant',
    createdAt: message.createdAt,
    model: null,
    thinking: message.thinkingEnabled ?? !!message.thinking,
    prefix: false,
    status: message.streaming ? 'streaming' : 'done',
    blocks,
  }
}

// ---------- 滚动 ----------

const toBottom = document.getElementById('to-bottom')

const scrollToBottom = () => {
  window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'auto' })
}

const distanceToBottom = () =>
  document.documentElement.scrollHeight - window.scrollY - window.innerHeight

let stick = true

const updateChrome = () => {
  const away = distanceToBottom() > 160
  toBottom?.classList.toggle('show', away)
  document.documentElement.classList.toggle('scrolled', window.scrollY > 8)
}

window.addEventListener(
  'scroll',
  () => {
    stick = distanceToBottom() < 160
    updateChrome()
  },
  { passive: true }
)

toBottom?.addEventListener('click', () => {
  stick = true
  window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'smooth' })
  updateChrome()
})

const stickToBottom = () => {
  if (stick) scrollToBottom()
  // 内容刚变高时同步读到的仍是上一帧布局，等一帧再判断回底按钮
  requestAnimationFrame(updateChrome)
}

// ---------- 视图 ----------

const AssistantRow = ({ message, isLast, busy }: { message: Msg; isLast: boolean; busy: boolean }) => {
  const assistant = useMemo(() => toAssistant(message), [message])
  return (
    <AssistantMessage
      message={assistant}
      streaming={!!message.streaming}
      isLast={isLast}
      busy={busy}
    />
  )
}

const App = () => {
  const list = useSyncExternalStore(subscribe, getSnapshot)
  const busy = list.some((message) => message.streaming)
  return (
    <ScrollToBottomContext.Provider value={stickToBottom}>
      <div className="column">
        {list.map((message, index) =>
          message.role === 'user' ? (
            <UserBubble key={message.id} text={message.text} isFirst={index === 0} />
          ) : (
            <AssistantRow
              key={message.id}
              message={message}
              isLast={index === list.length - 1}
              busy={busy}
            />
          )
        )}
      </div>
    </ScrollToBottomContext.Provider>
  )
}

// ---------- 原生桥 ----------

const DS = {
  reset(history: Partial<Msg>[] = []) {
    pending.clear()
    setMessages(history.map((item) => normalize(item as Msg)))
    stick = true
    scrollToBottom()
    updateChrome()
  },

  addMessage(raw: Partial<Msg> & { id: string }) {
    if (find(raw.id)) return
    setMessages([...messages, normalize(raw as Msg)])
    stickToBottom()
  },

  setText(id: string, text: string) {
    ensure(id)
    patch(id, { text })
  },

  appendText(id: string, chunk: string) {
    const message = ensure(id)
    patch(id, { text: (pending.get(id)?.text ?? message.text) + chunk })
  },

  setThinking(id: string, text: string) {
    const message = ensure(id)
    patch(id, {
      thinking: text,
      thinkingStartedAt: message.thinkingStartedAt ?? Date.now(),
    })
  },

  markDone(id: string, seconds: number) {
    if (!find(id)) return
    flush()
    const next = messages.map((message) =>
      message.id === id ? { ...message, streaming: false, seconds } : message
    )
    setMessages(next)
    stickToBottom()
  },

  removeMessage(id: string) {
    pending.delete(id)
    setMessages(messages.filter((message) => message.id !== id))
    stickToBottom()
  },

  scrollToBottom,

  setTheme(dark: boolean) {
    useSettings.setState({ themePreference: dark ? 'dark' : 'light' })
  },

  clear() {
    pending.clear()
    setMessages([])
    updateChrome()
  },
}

;(window as any).DS = DS

// App 固定深色；语言固定简体中文（原生壳不提供语言切换）
useSettings.setState({ themePreference: 'dark', locale: 'zh-CN' })
setupTheme()

createRoot(document.getElementById('root')!).render(<App />)
