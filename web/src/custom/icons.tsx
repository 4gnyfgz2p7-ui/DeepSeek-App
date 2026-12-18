// 自定义图标：官方 icons.tsx 里没有「用量」，按同一套规格（16px、currentColor）补一个。
// 造型取自 App 端：三层叠放的圆盘。

export const IconUsageOutline16 = () => (
  <svg width={16} height={16} viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">
    <ellipse
      cx="8"
      cy="3.4"
      rx="6.1"
      ry="2.3"
      stroke="currentColor"
      strokeWidth="1.25"
    />
    <path
      d="M1.9 3.4v9.2c0 1.27 2.73 2.3 6.1 2.3s6.1-1.03 6.1-2.3V3.4"
      stroke="currentColor"
      strokeWidth="1.25"
      strokeLinecap="round"
    />
    <path
      d="M1.9 8c0 1.27 2.73 2.3 6.1 2.3s6.1-1.03 6.1-2.3"
      stroke="currentColor"
      strokeWidth="1.25"
    />
  </svg>
)
