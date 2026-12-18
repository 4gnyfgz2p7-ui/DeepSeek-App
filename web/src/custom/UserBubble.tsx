import { memo } from 'react'
import clsx from 'clsx'
import styles from '../official/components/messages/UserMessage.module.css'

/** 用户气泡：沿用官方样式；App 端没有编辑与复制入口，这里只保留气泡本身。 */
export const UserBubble = memo(function UserBubble({
  text,
  isFirst,
}: {
  text: string
  isFirst: boolean
}) {
  return (
    <div className={clsx(styles.container, isFirst && styles.isFirst)}>
      {text ? <div className={styles.bubble}>{text}</div> : null}
    </div>
  )
})
