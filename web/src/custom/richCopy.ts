// 富文本复制：把已渲染的正文 DOM 转成可粘贴的 HTML 与纯文本。
//
// 公式不复制 KaTeX 的排版结果（贴到微信、备忘录、Word 里会变成一堆无语义的 span），
// 而是回落到 LaTeX 源码；纯文本同样用源码，保证两处一致。
// 样式全部内联：多数富文本编辑器会丢弃 <style>。

export type ClipboardPayload = { html: string; text: string }

const CODE_FONT = "Menlo,Consolas,'Courier New',monospace"
const BODY_FONT = "-apple-system,'PingFang SC','Helvetica Neue',Arial,sans-serif"

const escapeHtml = (value: string) =>
  value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')

const BLOCK_TAGS = new Set([
  'P',
  'DIV',
  'H1',
  'H2',
  'H3',
  'H4',
  'H5',
  'H6',
  'UL',
  'OL',
  'LI',
  'BLOCKQUOTE',
  'PRE',
  'TABLE',
  'TR',
  'HR',
])

const inlineCode = (value: string) =>
  `<code style="font-family:${CODE_FONT};font-size:0.92em;background:#f2f3f5;padding:1px 4px;border-radius:4px">${escapeHtml(
    value
  )}</code>`

const latexOf = (element: Element): string => {
  const annotation = element.querySelector('annotation')
  const source = annotation?.textContent?.trim()
  return source && source.length > 0 ? source : (element.textContent ?? '').trim()
}

const walk = (node: Node, out: ClipboardPayload): void => {
  if (node.nodeType === Node.TEXT_NODE) {
    const value = node.nodeValue ?? ''
    out.html += escapeHtml(value)
    out.text += value
    return
  }
  if (node.nodeType !== Node.ELEMENT_NODE) return

  const element = node as HTMLElement
  const tag = element.tagName

  // KaTeX：整块替换成 LaTeX 源码，不进入子节点
  if (element.classList.contains('katex')) {
    const source = latexOf(element)
    const display = element.closest('.katex-display') !== null
    if (display) {
      out.html += `<p style="margin:12px 0;text-align:center">${inlineCode(source)}</p>`
      out.text += `\n${source}\n`
    } else {
      out.html += inlineCode(source)
      out.text += source
    }
    return
  }

  // 代码块：只取 <pre>，丢掉标题栏与复制按钮
  if (element.classList.contains('md-code-block')) {
    const pre = element.querySelector('pre')
    if (pre) walk(pre, out)
    return
  }

  // Mermaid 图：SVG 无法作为富文本粘贴，保留源码
  if (element.classList.contains('md-mermaid-diagram')) {
    out.html += `<p style="margin:12px 0;color:#666">[图表]</p>`
    out.text += '\n[图表]\n'
    return
  }

  const isBlock = BLOCK_TAGS.has(tag)
  if (isBlock && out.text.length > 0 && !out.text.endsWith('\n')) out.text += '\n'

  switch (tag) {
    case 'BR':
      out.html += '<br>'
      out.text += '\n'
      return
    case 'HR':
      out.html += '<hr style="border:none;border-top:1px solid #dcdfe6;margin:16px 0">'
      out.text += '\n'
      return
    case 'STRONG':
    case 'B':
      out.html += '<strong>'
      break
    case 'EM':
    case 'I':
      out.html += '<em>'
      break
    case 'DEL':
    case 'S':
      out.html += '<del>'
      break
    case 'CODE':
      out.html += `<code style="font-family:${CODE_FONT};font-size:0.92em;background:#f2f3f5;padding:1px 4px;border-radius:4px">`
      break
    case 'A': {
      const href = element.getAttribute('href') ?? ''
      out.html += `<a href="${escapeHtml(href)}" style="color:#4D6BFE;text-decoration:none">`
      break
    }
    case 'H1':
    case 'H2':
    case 'H3':
    case 'H4':
    case 'H5':
    case 'H6': {
      const size = { H1: 24, H2: 20, H3: 18, H4: 16, H5: 15, H6: 14 }[tag]
      out.html += `<${tag.toLowerCase()} style="margin:18px 0 8px;font-size:${size}px;font-weight:600;line-height:1.4">`
      break
    }
    case 'P':
      out.html += '<p style="margin:0 0 12px">'
      break
    case 'UL':
      out.html += '<ul style="margin:0 0 12px;padding-left:22px">'
      break
    case 'OL':
      out.html += '<ol style="margin:0 0 12px;padding-left:22px">'
      break
    case 'LI':
      out.html += '<li style="margin:4px 0">'
      break
    case 'BLOCKQUOTE':
      out.html +=
        '<blockquote style="margin:0 0 12px;padding:2px 0 2px 12px;border-left:3px solid #dcdfe6;color:#555">'
      break
    case 'PRE':
      out.html += `<pre style="margin:0 0 12px;padding:12px 14px;border-radius:8px;background:#f6f7f9;font-family:${CODE_FONT};font-size:13px;line-height:1.55;white-space:pre-wrap;word-break:break-word">`
      break
    case 'TABLE':
      out.html += '<table style="border-collapse:collapse;width:100%;margin:0 0 12px">'
      break
    case 'THEAD':
      out.html += '<thead>'
      break
    case 'TBODY':
      out.html += '<tbody>'
      break
    case 'TR':
      out.html += '<tr>'
      break
    case 'TH':
      out.html +=
        '<th style="border:1px solid #dcdfe6;padding:6px 10px;text-align:left;font-weight:600;background:#f6f7f9">'
      break
    case 'TD':
      out.html += '<td style="border:1px solid #dcdfe6;padding:6px 10px;vertical-align:top">'
      break
    case 'IMG': {
      const src = element.getAttribute('src') ?? ''
      out.html += `<img src="${escapeHtml(src)}" style="max-width:100%">`
      out.text += src
      return
    }
    default:
      break
  }

  for (const child of Array.from(element.childNodes)) walk(child, out)

  const closing = {
    STRONG: '</strong>',
    B: '</strong>',
    EM: '</em>',
    I: '</em>',
    DEL: '</del>',
    S: '</del>',
    CODE: '</code>',
    A: '</a>',
    H1: '</h1>',
    H2: '</h2>',
    H3: '</h3>',
    H4: '</h4>',
    H5: '</h5>',
    H6: '</h6>',
    P: '</p>',
    UL: '</ul>',
    OL: '</ol>',
    LI: '</li>',
    BLOCKQUOTE: '</blockquote>',
    PRE: '</pre>',
    TABLE: '</table>',
    THEAD: '</thead>',
    TBODY: '</tbody>',
    TR: '</tr>',
    TH: '</th>',
    TD: '</td>',
  }[tag]
  if (closing) out.html += closing
  if (isBlock && !out.text.endsWith('\n')) out.text += '\n'
}

/** 把渲染后的正文节点转成剪贴板内容；传入的是整条回答的容器。 */
export const toClipboardPayload = (root: HTMLElement): ClipboardPayload => {
  const out: ClipboardPayload = { html: '', text: '' }
  walk(root, out)
  const html = `<div style="font-family:${BODY_FONT};font-size:16px;line-height:1.6;color:#111">${out.html}</div>`
  return { html, text: out.text.replace(/\n{3,}/g, '\n\n').trim() }
}
