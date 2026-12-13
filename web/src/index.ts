// 内嵌渲染器的页面逻辑与原生桥
//
// 状态留在 JS 侧：Swift 只发增量（setText / setThinking），
// 避免每来一个 token 就把整段历史通过桥传一遍。
//
// 关键设计：DOM 节点按消息 id 复用，只改动变化的局部。
// 早期版本每 80ms 整段 innerHTML 重绘，CSS 过渡全部失效，
// 思考框的展开/收起与流式淡入没有任何动画可言。

import { renderMarkdown } from './render'
import { renderMermaid } from './markdown/mermaid'

type Role = 'user' | 'assistant'

interface Msg {
  id: string
  role: Role
  text: string
  thinking?: string
  seconds?: number | null
  streaming?: boolean
}

const state: { messages: Msg[]; dark: boolean; stick: boolean } = {
  messages: [],
  dark: true,
  stick: true,
}

const ui = { expanded: new Set<string>() }

const root = document.getElementById('root') as HTMLElement
const messagesById = new Map<string, Msg>()

function find(id: string): Msg | undefined {
  return messagesById.get(id)
}

// 增量可能早于 addMessage 到达（快节奏回放里状态会被合并成一帧），
// 之前直接 return 会让正文静默丢失。这里就地补建，随后的 reset 会整体覆盖。
function ensureMessage(id: string): Msg {
  const existing = find(id)
  if (existing) return existing
  const created: Msg = { id, role: 'assistant', text: '', streaming: true }
  state.messages.push(created)
  messagesById.set(id, created)
  render()
  return created
}

// ---------- DOM 复用 ----------

interface Slot {
  root: HTMLElement
  bubble?: HTMLElement
  thinking?: HTMLElement
  label?: HTMLElement
  chev?: HTMLElement
  inner?: HTMLElement
  md?: HTMLElement
  typing?: HTMLElement
  actions?: HTMLElement
  // 上次提交的值：用来判断哪一块需要重排（KaTeX 重排代价高）
  lastText: string | null
  lastThinking: string | null
  lastHeader: string | null
  lastOpen: boolean | null
  lastStreaming: boolean | null
}

const slots = new Map<string, Slot>()

const SVG_COPY =
  '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M9 3h9a2 2 0 0 1 2 2v9" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/><rect x="4" y="7" width="11" height="13" rx="2" fill="none" stroke="currentColor" stroke-width="1.7"/></svg>'
const SVG_REGEN =
  '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M20 12a8 8 0 1 1-2.3-5.6M20 4v5h-5" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>'

function el(tag: string, className?: string): HTMLElement {
  const node = document.createElement(tag)
  if (className) node.className = className
  return node
}

function makeSlot(m: Msg): Slot {
  if (m.role === 'user') {
    const rootEl = el('div', 'msg user')
    const bubble = el('div', 'bubble')
    rootEl.append(bubble)
    return { root: rootEl, bubble, lastText: null, lastThinking: null, lastHeader: null, lastOpen: null, lastStreaming: null }
  }

  const rootEl = el('div', 'msg assistant')
  rootEl.dataset.id = m.id

  const thinking = el('div', 'thinking')
  const head = el('button', 'thinking-head')
  head.dataset.action = 'toggle-thinking'
  head.dataset.id = m.id
  // 语义标签供 UI 测试定位；点击区域不变
  head.setAttribute('aria-label', '思考过程')
  head.setAttribute('role', 'button')
  const label = el('span', 'label')
  const chev = el('span', 'chev')
  head.append(label, chev)

  // 用 grid-template-rows 0fr/1fr 做高度过渡：比 max-height 更贴合内容
  const swap = el('div', 'thinking-swap')
  const body = el('div', 'thinking-body')
  const inner = el('div', 'thinking-inner')
  body.append(inner)
  swap.append(body)
  thinking.append(head, swap)

  const md = el('div', 'md')

  const typing = el('div', 'typing')
  typing.append(el('i'), el('i'), el('i'))

  const actions = el('div', 'actions')
  const copyBtn = el('button', '') as HTMLButtonElement
  copyBtn.dataset.action = 'copy-message'
  copyBtn.dataset.id = m.id
  copyBtn.setAttribute('aria-label', '复制')
  copyBtn.innerHTML = SVG_COPY
  const regenBtn = el('button', '') as HTMLButtonElement
  regenBtn.dataset.action = 'regenerate'
  regenBtn.setAttribute('aria-label', '重新生成')
  regenBtn.innerHTML = SVG_REGEN
  actions.append(copyBtn, regenBtn)

  rootEl.append(thinking, md, typing, actions)

  return {
    root: rootEl,
    thinking,
    label,
    chev,
    inner,
    md,
    typing,
    actions,
    lastText: null,
    lastThinking: null,
    lastHeader: null,
    lastOpen: null,
    lastStreaming: null,
  }
}

function syncMessage(m: Msg): void {
  let slot = slots.get(m.id)
  if (!slot) {
    slot = makeSlot(m)
    slots.set(m.id, slot)
  }

  if (m.role === 'user') {
    if (slot.bubble && slot.lastText !== m.text) {
      slot.bubble.textContent = m.text
      slot.lastText = m.text
    }
    return
  }

  const streaming = !!m.streaming
  const hasThinking = !!m.thinking && m.thinking.length > 0
  const open = hasThinking && (streaming || ui.expanded.has(m.id))
  const seconds = Math.max(1, Math.round(m.seconds ?? 1))
  const header = streaming ? '正在思考' : `已思考（用时 ${seconds} 秒）`

  if (slot.thinking) {
    slot.thinking.classList.toggle('hidden', !hasThinking)
    slot.thinking.classList.toggle('open', open)
    slot.thinking.classList.toggle('live', streaming)
  }
  if (hasThinking && slot.label && slot.lastHeader !== header) {
    slot.label.textContent = header
    slot.lastHeader = header
  }
  if (slot.chev) slot.chev.textContent = open ? '⌄' : '›'

  // 思考正文只改文本节点，保住节点的连续性，渐隐遮罩与过渡才不会被打断
  if (hasThinking && slot.inner && slot.lastThinking !== m.thinking) {
    slot.inner.textContent = m.thinking ?? ''
    slot.lastThinking = m.thinking ?? ''
    if (streaming) slot.inner.scrollTop = slot.inner.scrollHeight
  }

  const text = m.text ?? ''
  if (slot.md && slot.lastText !== text) {
    slot.md.innerHTML = text ? renderMarkdown(text, { streaming }) : ''
    slot.lastText = text
    void hydrateMermaid(slot.md)
  }

  if (slot.typing) slot.typing.classList.toggle('hidden', streaming ? text.length > 0 : true)
  if (slot.md) slot.md.classList.toggle('hidden', text.length === 0)
  if (slot.actions) slot.actions.classList.toggle('hidden', streaming)
  if (slot.lastStreaming !== streaming) {
    slot.root.classList.toggle('streaming', streaming)
    slot.lastStreaming = streaming
  }
}

// ---------- 渲染入口 ----------

function render() {
  messagesById.clear()
  for (const message of state.messages) messagesById.set(message.id, message)

  const wanted = new Set(state.messages.map((m) => m.id))
  for (const [id, slot] of slots) {
    if (!wanted.has(id)) {
      slot.root.remove()
      slots.delete(id)
    }
  }

  // 按期望顺序铺开；已存在的节点被移动而不是重建，展开状态与滚动位置得以保留
  let cursor: ChildNode | null = root.firstChild
  for (const message of state.messages) {
    syncMessage(message)
    const node = slots.get(message.id)!.root
    if (node === cursor) {
      cursor = cursor.nextSibling
    } else {
      root.insertBefore(node, cursor)
    }
  }

  if (state.stick) scrollToBottom()
  // 内容刚变高时同步读 scrollHeight 拿到的是上一帧的布局，等一帧再判断是否要显示回底按钮
  requestAnimationFrame(updateToBottom)
}

let scheduled = false
function schedule() {
  if (scheduled) return
  scheduled = true
  window.setTimeout(() => {
    scheduled = false
    render()
  }, 80)
}

async function hydrateMermaid(scope: ParentNode = document) {
  const nodes = Array.from(scope.querySelectorAll('.mermaid-block')) as HTMLElement[]
  for (const node of nodes) {
    const code = node.dataset.mermaid ?? ''
    if (!code) continue
    if (node.querySelector('svg')) continue
    try {
      const svg = await renderMermaid(code, state.dark)
      if (svg) node.innerHTML = svg
    } catch {
      node.innerHTML = '<div class="mermaid-error">图表渲染失败</div>'
    }
  }
}

// ---------- 滚动 ----------

const toBottom = document.getElementById('to-bottom') as HTMLElement | null

function scrollToBottom() {
  window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'auto' })
}

function isNearBottom(): boolean {
  const distance = document.documentElement.scrollHeight - window.scrollY - window.innerHeight
  return distance < 160
}

function updateToBottom() {
  if (!toBottom) return
  const away = !isNearBottom()
  toBottom.classList.toggle('show', away)
  document.documentElement.classList.toggle('scrolled', window.scrollY > 8)
}

window.addEventListener(
  'scroll',
  () => {
    state.stick = isNearBottom()
    updateToBottom()
  },
  { passive: true }
)

toBottom?.addEventListener('click', () => {
  state.stick = true
  window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'smooth' })
  updateToBottom()
})

function post(payload: Record<string, unknown>) {
  const handler = (window as any).webkit?.messageHandlers?.ds
  if (handler) handler.postMessage(payload)
}

document.addEventListener('click', (event) => {
  const target = (event.target as HTMLElement | null)?.closest('[data-action]') as HTMLElement | null
  if (!target) return

  switch (target.dataset.action) {
    case 'copy-code': {
      const pre = target.closest('.code-block')?.querySelector('pre')
      post({ type: 'copy', text: pre?.textContent ?? '' })
      break
    }
    case 'copy-message': {
      const id = target.dataset.id ?? ''
      post({ type: 'copy', text: find(id)?.text ?? '' })
      break
    }
    case 'regenerate':
      post({ type: 'regenerate' })
      break
    case 'toggle-thinking': {
      const id = target.dataset.id ?? ''
      if (ui.expanded.has(id)) ui.expanded.delete(id)
      else ui.expanded.add(id)
      render()
      break
    }
    default:
      break
  }
})

const DS = {
  reset(history: Msg[] = []) {
    state.messages = history
    ui.expanded.clear()
    for (const [id, slot] of slots) {
      if (!history.some((m) => m.id === id)) {
        slot.root.remove()
        slots.delete(id)
      }
    }
    render()
    scrollToBottom()
  },

  addMessage(message: Msg) {
    if (!find(message.id)) state.messages.push(message)
    render()
  },

  setText(id: string, text: string) {
    const message = ensureMessage(id)
    message.text = text
    schedule()
  },

  appendText(id: string, chunk: string) {
    const message = ensureMessage(id)
    message.text += chunk
    schedule()
  },

  setThinking(id: string, text: string) {
    const message = ensureMessage(id)
    message.thinking = text
    schedule()
  },

  markDone(id: string, seconds: number) {
    const message = find(id)
    if (!message) return
    message.streaming = false
    message.seconds = seconds
    render()
  },

  removeMessage(id: string) {
    const index = state.messages.findIndex((message) => message.id === id)
    if (index < 0) return
    state.messages.splice(index, 1)
    const slot = slots.get(id)
    if (slot) {
      slot.root.remove()
      slots.delete(id)
    }
    render()
  },

  scrollToBottom,

  setTheme(dark: boolean) {
    state.dark = dark
    document.documentElement.dataset.theme = dark ? 'dark' : 'light'
    for (const slot of slots.values()) {
      slot.lastText = null
      slot.lastThinking = null
    }
    render()
  },

  clear() {
    state.messages = []
    ui.expanded.clear()
    for (const slot of slots.values()) slot.root.remove()
    slots.clear()
    render()
  },
}

;(window as any).DS = DS
render()
