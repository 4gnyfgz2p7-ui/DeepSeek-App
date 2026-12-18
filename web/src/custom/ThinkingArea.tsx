import { memo, useEffect, useLayoutEffect, useRef, useState } from 'react'
import clsx from 'clsx'
import { useTranslate } from '../official/i18n/index.js'
import { IconChevronDownOutline14 } from '../official/components/base/icons.js'
import { Markdown } from '../official/components/markdown/Markdown.js'
import type { AssistantMessage } from '../official/services/chat/types.js'
import { getAreaTitle, type ReplyView } from '../official/services/chat/view.js'
import styles from '../official/components/messages/ReplyArea.module.css'
import './thinkingBox.css'

/**
 * 思考框：按官方 App 实测重造。
 *
 * 官方 chat-demo 的 ReplyArea 会把整段思考正文原样铺开，官方 App 不是这样：
 * 1. 流式时是一个固定 5 行的框，内容贴底自动滚动，旧行从上方滚出；
 * 2. 上下都有渐隐：滚出的一行淡出，最新一行在底部淡入；
 * 3. 标题只有文字与箭头，没有图标；左侧只有一条竖线，没有圆点；
 * 4. 正文首字到达后自动收成一行「已思考（用时 N 秒）」，点标题重新展开完整过程，
 *    箭头在两种状态间做约 0.3 秒的旋转过渡。
 *
 * Markdown 渲染、图标、标题文案与字体仍然用官方组件与官方变量。
 */

const useTicker = (active: boolean) => {
  const [, setTick] = useState(0)
  useEffect(() => {
    if (!active) return
    const timer = setInterval(() => setTick((value) => value + 1), 1000)
    return () => clearInterval(timer)
  }, [active])
}

export const ThinkingArea = memo(function ThinkingArea({
  message,
  view,
  streaming,
  hasResponse,
}: {
  message: AssistantMessage
  view: ReplyView
  streaming: boolean
  hasResponse: boolean
}) {
  useTranslate()
  const steps = view.steps.filter((step) => step.type === 'thinking')
  const [open, setOpen] = useState(true)
  const [fade, setFade] = useState({ top: false, bottom: false })
  const boxRef = useRef<HTMLDivElement>(null)

  const titleActive = streaming && !hasResponse
  useTicker(titleActive)

  // 正文开始后自动收成一行
  useEffect(() => {
    if (hasResponse) setOpen(false)
  }, [hasResponse])

  const lastBlock = steps.at(-1)?.blocks.at(-1)
  // 只有「思考还在进行、正文还没开始」时才是固定高度的滚动窗口；
  // 正文一旦开始，展开就要放出完整过程，不能再当成窗口
  const thinking =
    streaming &&
    !hasResponse &&
    lastBlock?.startedAt !== undefined &&
    lastBlock.endedAt === undefined
  const content = steps.flatMap((step) => step.blocks.map((block) => block.thinking)).join('')
  const title = getAreaTitle(view, streaming, Date.now(), hasResponse)

  const syncFade = () => {
    const box = boxRef.current
    if (!box) return
    const top = box.scrollTop > 2
    // 流式时底部始终渐隐：最新一行在框底淡入，官方 App 就是这样
    const bottom = thinking || box.scrollHeight - box.clientHeight - box.scrollTop > 2
    setFade((prev) => (prev.top === top && prev.bottom === bottom ? prev : { top, bottom }))
  }

  // 流式时贴底：新的思考行始终出现在框底
  useLayoutEffect(() => {
    const box = boxRef.current
    if (!box || !open) return
    if (thinking) box.scrollTop = box.scrollHeight
    syncFade()
  }, [content, thinking, open])

  if (steps.length === 0 && !(message.thinking && streaming)) {
    return null
  }

  const mask = `linear-gradient(180deg, ${fade.top ? 'transparent 0, #000 16%' : '#000 0'}, ${
    fade.bottom ? '#000 72%, transparent 100%' : '#000 100%'
  })`

  return (
    <div className={styles.area}>
      <div
        className={clsx(styles.title, 'ds-think-title')}
        onClick={() => setOpen((value) => !value)}
      >
        <span className={clsx(styles.titleText, titleActive && styles.shimmer)}>{title}</span>
        <span className={clsx('ds-think-chevron', open && 'is-open')}>
          <IconChevronDownOutline14 />
        </span>
      </div>
      {open ? (
        <div className={clsx(styles.content, 'ds-think-content', styles.lastItem)}>
          <div
            ref={boxRef}
            className={clsx('ds-think-box', thinking && 'is-streaming')}
            style={{ WebkitMaskImage: mask, maskImage: mask }}
            onScroll={syncFade}
          >
            <Markdown
              content={content}
              loading={thinking}
              cacheKey={`${message.id}-thinking`}
              disableLink
            />
          </div>
        </div>
      ) : null}
    </div>
  )
})
