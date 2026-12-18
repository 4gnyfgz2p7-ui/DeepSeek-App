import { memo, useMemo, useRef, useState } from 'react'
import clsx from 'clsx'
import { useTranslate } from '../official/i18n/index.js'
import type { AssistantMessage as AssistantMessageType } from '../official/services/chat/types.js'
import { ReplyArea } from '../official/components/messages/ReplyArea.js'
import { useReplyView } from '../official/components/messages/useReplyView.js'
import { Markdown } from '../official/components/markdown/Markdown.js'
import { IconButton } from '../official/components/base/IconButton.js'
import {
  IconCheckOutline16,
  IconCopyOutline16,
  IconRefreshOutline16,
} from '../official/components/base/icons.js'
import { BranchSwitcher } from '../official/components/messages/BranchSwitcher.js'
import { IconUsageOutline16 } from './icons.js'
import { toClipboardPayload } from './richCopy.js'
import { ThinkingArea } from './ThinkingArea.js'
import { post } from '../bridge.js'
import styles from '../official/components/messages/AssistantMessage.module.css'
import custom from './custom.module.css'

/**
 * 助手消息：思考区、正文与操作行都复用官方组件与样式。
 *
 * 与官方的差异只有三处，都来自需求：
 * 1. 去掉朗读按钮；赞、踩、分享本就不在官方代码里，同样不做。
 * 2. 左侧最后一个按钮换成「用量」，点击后由原生侧弹出用量面板。
 * 3. 复制改为富文本（同时写入 HTML 与纯文本），官方只复制纯文本。
 */
export const AssistantMessage = memo(function AssistantMessage({
  message,
  streaming,
  isLast,
  busy,
}: {
  message: AssistantMessageType
  streaming: boolean
  isLast: boolean
  busy: boolean
}) {
  const t = useTranslate()
  const view = useReplyView(message, streaming)
  const answerRef = useRef<HTMLDivElement>(null)
  const [copied, setCopied] = useState(false)

  const answer = view.answer
  const responseText = answer?.text ?? ''
  const waiting = streaming && view.steps.length === 0 && !answer && !message.thinking

  // 思考步骤交给重造的思考框；工具步骤（搜索 / 打开网页等）仍用官方 ReplyArea，
  // 传一份去掉思考步骤的视图，并关掉标题，避免出现两个标题行。
  const toolView = useMemo(
    () => ({ ...view, steps: view.steps.filter((step) => step.type !== 'thinking') }),
    [view]
  )
  const toolMessage = useMemo(() => ({ ...message, thinking: false }), [message])

  const copy = () => {
    if (copied || !answerRef.current) return
    const payload = toClipboardPayload(answerRef.current)
    if (!payload.text) return
    post({ type: 'copy', text: payload.text, html: payload.html })
    setCopied(true)
    window.setTimeout(() => setCopied(false), 1000)
  }

  return (
    <div className={styles.message}>
      <ThinkingArea
        message={message}
        view={view}
        streaming={streaming}
        hasResponse={!!responseText}
      />
      {toolView.steps.length > 0 ? (
        <ReplyArea
          message={toolMessage}
          view={toolView}
          streaming={streaming}
          hasResponse={!!responseText}
        />
      ) : null}
      {answer ? (
        <div ref={answerRef}>
          <Markdown
            className="ds-assistant-message-main-content"
            content={answer.markdown}
            loading={streaming}
            cacheKey={message.id}
            disableLink={false}
            sources={view.sources}
          />
        </div>
      ) : null}
      {waiting ? (
        <div className={styles.waiting}>
          {[0, 1, 2].map((index) => (
            <span key={index} className={styles.waitingDot} />
          ))}
        </div>
      ) : null}
      {streaming ? null : (
        <div className={clsx(styles.bottom, custom.bottom)}>
          <BranchSwitcher
            versions={{ ids: [message.id], index: 0 }}
            disabled={busy}
            onSelect={() => {}}
          />
          <div className={clsx(styles.actions, custom.actions, isLast && styles.alwaysShow)}>
            <IconButton
              icon={copied ? <IconCheckOutline16 /> : <IconCopyOutline16 />}
              tooltip={t('copy')}
              tooltipPlacement="bottom"
              data-action="copy-message"
              onClick={copy}
            />
            <IconButton
              icon={<IconUsageOutline16 />}
              tooltip="本轮用量"
              tooltipPlacement="bottom"
              data-action="usage"
              onClick={() => post({ type: 'usage', id: message.id })}
            />
          </div>
          <div className={custom.actionsRight}>
            <IconButton
              icon={<IconRefreshOutline16 />}
              tooltip={t('regenerate')}
              tooltipPlacement="bottom"
              data-action="regenerate"
              disabled={busy}
              onClick={() => post({ type: 'regenerate' })}
            />
          </div>
        </div>
      )}
    </div>
  )
})
